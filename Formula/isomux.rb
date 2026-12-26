# The tap's bump workflow rewrites the url, the sha256 lines, COMMIT and the
# bun resource from the latest isomux release (.github/scripts/bump.py).
class Isomux < Formula
  desc "Office for AI coding agents: Claude Code, Codex and OpenCode"
  homepage "https://isomux.com"
  url "https://github.com/nmamano/isomux/archive/refs/tags/v2026.12.25.tar.gz"
  sha256 "8560bb4f73fa7f255f96f456ed4cedd443fafe6dc934d8ff662953402ae4c124"
  license "BUSL-1.1"

  # The release tag's commit. The office reports it with the version.
  COMMIT = "c350547ea73a0674216392c9c0d6ea0bff8fde14".freeze

  depends_on :macos

  # The bun version the release pins in package.json (packageManager).
  resource "bun" do
    on_arm do
      url "https://github.com/oven-sh/bun/releases/download/bun-v1.5.0/bun-darwin-aarch64.zip"
      sha256 "f194c2c97c18cf3b1e55b5be86bcc6f31d8fb614e196da266986df44027e6e67"
    end
    on_intel do
      url "https://github.com/oven-sh/bun/releases/download/bun-v1.5.0/bun-darwin-x64.zip"
      sha256 "02fc11bf84ae4fc0ff8b63e744f4e25599a277109e144f65b0e2f491bc9e29d5"
    end
  end

  # node_modules holds signed agent binaries (claude, codex) and the office
  # tree must stay as the release built it.
  skip_clean "libexec"

  def install
    resource("bun").stage { (libexec/"bin").install "bun" }
    bun = libexec/"bin/bun"
    app = libexec/"isomux"
    app.install Dir["*", ".*"].reject { |f| [".", ".."].include?(File.basename(f)) }
    cd app do
      system bun, "install", "--frozen-lockfile"
      system bun, "run", "build:ui"
      tag = "v#{version}"
      (app/"version-info.json").write({ version: tag, commit: COMMIT, release: tag }.to_json)
    end
    (bin/"isomux").write launcher
    chmod 0755, bin/"isomux"
  end

  # brew services starts the office under launchd, whose PATH lacks the user's
  # tools (gh, node, python3). The launcher takes PATH from the login shell,
  # which reads ~/.zprofile but not ~/.zshrc.
  def launcher
    <<~SH
      #!/bin/bash
      # The office prints its setup key to the log, which launchd has already
      # opened in a directory other accounts can read.
      umask 077
      chmod 600 "#{var}/log/isomux.log" 2>/dev/null
      app="#{libexec}/isomux"
      fallback="#{HOMEBREW_PREFIX}/bin:#{HOMEBREW_PREFIX}/sbin:/usr/bin:/bin:/usr/sbin:/sbin"
      shell="${SHELL:-/bin/zsh}"
      out="$(mktemp -t isomux-path)" || out=""
      login_path=""
      if [ -n "$out" ]; then
        "$shell" -lc 'printf "__ISOMUX_PATH__%s__ISOMUX_PATH__" "$PATH"' </dev/null >"$out" 2>/dev/null &
        pid=$!
        ( sleep 10; kill -9 "$pid" 2>/dev/null ) >/dev/null 2>&1 &
        watchdog=$!
        wait "$pid" && login_path="$(cat "$out")"
        kill "$watchdog" 2>/dev/null
        wait "$watchdog" 2>/dev/null
        rm -f "$out"
      fi
      case "$login_path" in
        *__ISOMUX_PATH__*__ISOMUX_PATH__*)
          login_path="${login_path#*__ISOMUX_PATH__}"
          login_path="${login_path%%__ISOMUX_PATH__*}"
          ;;
        *) login_path="" ;;
      esac
      if [ -z "$login_path" ]; then
        echo "isomux: could not read PATH from the login shell $shell; using $fallback" >&2
        login_path="$fallback"
      fi
      export PATH="$login_path:#{libexec}/bin"
      cd "$app" || exit 1
      exec "#{libexec}/bin/bun" run server/isomux-office.ts "$@"
    SH
  end

  service do
    run opt_bin/"isomux"
    keep_alive true
    log_path var/"log/isomux.log"
    error_log_path var/"log/isomux.log"
  end

  def caveats
    <<~EOS
      Start the office now and at every login:
        brew services start isomux
      The setup link is in #{var}/log/isomux.log.
      To update: brew upgrade isomux, then brew services restart isomux.
    EOS
  end

  test do
    assert_equal "v#{version}", JSON.parse((libexec/"isomux/version-info.json").read)["release"]
    system libexec/"bin/bun", "--version"
  end
end

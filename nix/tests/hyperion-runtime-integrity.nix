{ pkgs, quickshell, desktopData, oldQuickshell, oldDesktopData, fullBundle, niriBundle }:
let
  busConfig = pkgs.writeText "ryoku-watcher-test-bus.conf" ''
    <busconfig><type>session</type><listen>unix:tmpdir=/tmp</listen><auth>EXTERNAL</auth><policy context="default"><allow send_destination="*"/><allow receive_sender="*"/><allow own="*"/></policy></busconfig>
  '';
  fullClosure = pkgs.closureInfo { rootPaths = [ fullBundle ]; };
  slimClosure = pkgs.closureInfo { rootPaths = [ niriBundle ]; };
in
pkgs.runCommand "ryoku-hyperion-runtime-integrity" {
  nativeBuildInputs = [ pkgs.python3 pkgs.dbus ];
} ''
  for paths in ${fullClosure}/store-paths ${slimClosure}/store-paths; do
    grep -Fxq '${quickshell}' "$paths"
    grep -Fxq '${desktopData}' "$paths"
    if grep -Fxq '${builtins.unsafeDiscardStringContext (toString oldQuickshell)}' "$paths" ||
       grep -Fxq '${builtins.unsafeDiscardStringContext (toString oldDesktopData)}' "$paths"; then
      echo "Hyperion closure contains a duplicate runtime or desktop data" >&2
      exit 1
    fi
  done

  # The standalone NixOS page must ship with its own schema and guidance API.
  hub=${desktopData}/share/ryoku/config/quickshell/hub
  cmp ${../../ryoku/hub/quickshell/pages/OniHelper.qml} "$hub/pages/OniHelper.qml"
  cmp ${../../ryoku/hub/quickshell/pages/oni-helper-guidance.js} "$hub/pages/oni-helper-guidance.js"
  cmp ${../../ryoku/hub/quickshell/schema/oni-helper.js} "$hub/schema/oni-helper.js"
  export HOME="$TMPDIR/home"
  export XDG_CONFIG_HOME="$HOME/.config"
  export XDG_CACHE_HOME="$HOME/.cache"
  export XDG_RUNTIME_DIR="$TMPDIR/run"
  export WATCH_TEST_DIR="$TMPDIR/files"
  export QT_QPA_PLATFORM=offscreen
  mkdir -m 700 -p "$HOME" "$XDG_RUNTIME_DIR" "$WATCH_TEST_DIR"

  # Store launchers can call DesktopEntry.execute() instead of Spawn.runApp.
  # Record the scope request without requiring a systemd user manager in CI.
  export XDG_DATA_HOME="$HOME/.local/share"
  mkdir -p "$XDG_DATA_HOME/applications"
  cat > "$XDG_DATA_HOME/applications/ryoku-scope-test.desktop" <<EOF
  [Desktop Entry]
  Type=Application
  Name=Scope test
  Path=$HOME
  Exec=scope-probe "two words"
  EOF
  cat > "$TMPDIR/runner" <<'EOF'
  #!${pkgs.runtimeShell}
  printf '%s\n' "$PWD" "$@" > "$HOME/launch"
  EOF
  chmod +x "$TMPDIR/runner"
  cat > "$TMPDIR/launch.qml" <<'EOF'
  import QtQuick
  import Quickshell
  ShellRoot {
      Timer {
          running: true; repeat: true; interval: 100
          onTriggered: {
              const entry = DesktopEntries.byId("ryoku-scope-test");
              if (!entry) return;
              stop();
              entry.execute();
              finish.start();
          }
      }
      Timer { id: finish; interval: 500; onTriggered: Qt.quit() }
  }
  EOF
  RYOKU_SYSTEMD_RUN="$TMPDIR/runner" timeout 20 dbus-run-session --config-file=${busConfig} -- \
    ${quickshell}/bin/qs -p "$TMPDIR/launch.qml"
  printf '%s\n' "$HOME" --user --scope --quiet --collect --slice=app.slice --expand-environment=no \
    -- scope-probe 'two words' | cmp - "$HOME/launch"

  python3 ${./quickshell-watcher-stress.py} &
  writer=$!
  trap 'kill "$writer" 2>/dev/null || true; wait "$writer" 2>/dev/null || true' EXIT
  if ! timeout 90 dbus-run-session --config-file=${busConfig} -- ${quickshell}/bin/qs -p ${./quickshell-watcher-stress.qml} > watcher.log 2>&1; then
    tail -n 30 watcher.log >&2
    exit 1
  fi
  grep WATCHER-STRESS-PASS watcher.log
  touch "$out"
''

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

  export HOME="$TMPDIR/home"
  export XDG_CONFIG_HOME="$HOME/.config"
  export XDG_CACHE_HOME="$HOME/.cache"
  export XDG_RUNTIME_DIR="$TMPDIR/run"
  export WATCH_TEST_DIR="$TMPDIR/files"
  export QT_QPA_PLATFORM=offscreen
  mkdir -m 700 -p "$HOME" "$XDG_RUNTIME_DIR" "$WATCH_TEST_DIR"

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

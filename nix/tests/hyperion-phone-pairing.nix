{ pkgs, quickshell, desktopData, qmlRuntime, hub }:
pkgs.runCommand "ryoku-hyperion-phone-pairing-check" {
  nativeBuildInputs = [ pkgs.jq ];
} ''
  export HOME="$TMPDIR/home" XDG_RUNTIME_DIR="$TMPDIR/run"
  export XDG_CONFIG_HOME="$HOME/.config" XDG_CACHE_HOME="$HOME/.cache"
  export XDG_STATE_HOME="$HOME/.local/state"
  mkdir -pm700 "$HOME" "$XDG_RUNTIME_DIR"
  export QT_QPA_PLATFORM=offscreen QML_XHR_ALLOW_FILE_READ=1
  export QML2_IMPORT_PATH=${qmlRuntime}/lib/qt-6/qml
  export PHONE_PANEL_DIR=${desktopData}/share/ryoku/config/quickshell/shell/modules/kit/sections/phone

  # The public Hub command must dispatch mobile to the backend used by the unit.
  ${hub}/bin/ryoku-hub mobile status --kit | jq -e '.running == false'
  ${hub}/bin/ryoku-hub mobile serve --listen 127.0.0.1:0 >server.log 2>&1 &
  server=$!
  trap 'kill "$server" 2>/dev/null || true; wait "$server" 2>/dev/null || true' EXIT
  for attempt in $(seq 1 50); do
    if ${hub}/bin/ryoku-hub mobile status --kit | jq -e '.running == true' >/dev/null; then
      break
    fi
    sleep 0.1
  done
  ${hub}/bin/ryoku-hub mobile pair --qr 127.0.0.1 >invite.json
  jq -e '.png | startswith("iVBORw0KGgo")' invite.json
  export PHONE_PAIR_PNG=$(jq -r .png invite.json)

  # Instantiate the packaged Phone page against its compiled QML dependencies.
  # The Source stays inactive, so the probe never starts sharing or pairs a device.
  timeout 30 ${quickshell}/bin/qs -p ${./hyperion-phone-pairing.qml} > probe.log 2>&1 || {
    cat probe.log
    exit 1
  }
  cat probe.log
  grep -q PHONE-PAIRING-PASS probe.log
  if grep -Eq 'PHONE-FAIL|TypeError:|ReferenceError:|is not a type|Cannot assign to' probe.log; then
    exit 1
  fi
  touch "$out"
''

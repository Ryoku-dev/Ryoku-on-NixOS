# Both desktop bundles use the same picker. A rebuild can take much longer
# than the upstream timedatectl deadline; let the authenticated job finish.
file: let
  # Reuse the page's existing busy indicator and double-submit guard. Only
  # poll while reconnecting to a rebuild started by an earlier Hub process.
  reconnect = ''
    property Timer rebuildCheck: Timer {
        interval: 1000
        onTriggered: root.checkRebuild()
    }

    function readZone() {
        if (!root.busy && !root.reading)
            root.checkRebuild();
    }

    function checkRebuild() {
        root.reading = true;
        Changes.run(["systemctl", "is-active", "--quiet", "ryoku-nix-timezone.service"], function(active) {
            root.reading = false;
            if (root.writing)
                return;
            root.busy = active;
            if (active)
                root.rebuildCheck.restart();
            else
                root.readCurrentZone();
        }, { timeout: 5000 });
    }

    function readCurrentZone() {
  '';
in ''
  substituteInPlace "${file}" \
    --replace-fail 'property bool busy: false' 'property bool busy: false
    property bool writing: false' \
    --replace-fail 'root.busy = true;' 'root.writing = root.busy = true;' \
    --replace-fail 'root.busy = false;' 'root.writing = root.busy = false;' \
    --replace-fail 'function readZone() {' '${reconnect}' \
    --replace-fail '["ryoku-host", "time", "set-zone", String(value)]' '["ryoku-nix-timezone", String(value)]' \
    --replace-fail '}, { timeout: 15000 });' '});' \
    --replace-fail 'The system did not take the new time zone. Press Retry, and if it still fails, update Ryoku from Updates.' 'Could not update the time zone in /etc/nixos or rebuild NixOS. Check the configuration before retrying.'
''

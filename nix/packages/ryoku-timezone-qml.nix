# Both desktop bundles use the same picker. A rebuild can take much longer
# than the upstream timedatectl deadline; let the authenticated job finish.
file: ''
  substituteInPlace "${file}" \
    --replace-fail '["ryoku-host", "time", "set-zone", String(value)]' '["ryoku-nix-timezone", String(value)]' \
    --replace-fail '}, { timeout: 15000 });' '});' \
    --replace-fail 'The system did not take the new time zone. Press Retry, and if it still fails, update Ryoku from Updates.' 'Could not update the time zone in /etc/nixos or rebuild NixOS. Check the configuration before retrying.'
''

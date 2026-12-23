#!/usr/bin/env bash
set -euo pipefail

# Ubuntu 24.04 restricts capabilities in unprivileged user namespaces. Its
# /usr/bin/bwrap profile does not cover the Hub's pinned Nix executable.
pkgs='(builtins.getFlake (toString ./.)).inputs.ryokuHyperion.inputs.nixpkgs.legacyPackages.x86_64-linux'
if [[ $(cat /proc/sys/kernel/apparmor_restrict_unprivileged_userns 2>/dev/null || :) == 1 ]]; then
  bwrap=$(nix build --impure --no-link --print-out-paths --expr "$pkgs.bubblewrap")/bin/bwrap
  [[ $bwrap =~ ^/nix/store/[a-z0-9]{32}-bubblewrap-[0-9.]+/bin/bwrap$ ]]
  sudo apparmor_parser -r <<PROFILE
abi <abi/4.0>,
include <tunables/global>
profile ryoku-ci-bwrap $bwrap flags=(unconfined) {
  userns,
}
PROFILE
fi

# Fail early inside the Nix builder, using the media worker's namespace flags.
# shellcheck disable=SC2016 # Nix interpolates the store paths, not Bash.
nix build --impure --no-link --expr "let p = $pkgs; in "'
  p.runCommand "ryoku-ci-bubblewrap-probe" {} "
    ${p.bubblewrap}/bin/bwrap --unshare-all --unshare-user --disable-userns --cap-drop ALL --clearenv --ro-bind ${p.pkgsStatic.busybox}/bin/busybox /busybox -- /busybox true
    touch $out
  "'

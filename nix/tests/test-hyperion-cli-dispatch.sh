#!/usr/bin/env bash
set -euo pipefail
source_file=${RYOKU_HYPERION_CLI_DISPATCH:?}
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
for backend in native hyperion; do
    printf '#!%s\nprintf "%%s\\n" %s "$@"\n' "$BASH" "$backend" > "$work/$backend"
    chmod +x "$work/$backend"
done
sed -e "s|@bash@|$BASH|g" -e "s|@native@|$work/native|g" \
    -e "s|@hyperion@|$work/hyperion|g" "$source_file" > "$work/ryoku"
chmod +x "$work/ryoku"
for cmd in doctor update status track rollback recovery snapshots boot-guard boot-menu version --version -v; do
    [ "$("$work/ryoku" "$cmd" 'test argument')" = "$(printf 'native\n%s\ntest argument' "$cmd")" ]
done
[ "$("$work/ryoku" browser status zen)" = $'native\nbrowser\nstatus\nzen' ]
[ "$("$work/ryoku" browser install zen)" = $'hyperion\nbrowser\ninstall\nzen' ]
for cmd in wm materialize reload; do
    [ "$("$work/ryoku" "$cmd" 'test argument')" = "$(printf 'hyperion\n%s\ntest argument' "$cmd")" ]
done
[ "$("$work/ryoku" channel)" = NixOS ]
[ "$("$work/ryoku" channel --json)" = '{"channel":"main","display":"NixOS","stable":false}' ]
printf 'Hyperion CLI dispatch: PASS\n'

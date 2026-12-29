#!/usr/bin/env bash
# usage: test-login-cover.sh <ryoku-login-cover source> <packaged ryoku-reload-cover> <reload-cover QML dir>
set -euo pipefail
source=$1 packaged=$2 qml=$3
fail() { echo "login cover: $*" >&2; exit 1; }

# The cover must find every module it imports with no help from its caller.
mapfile -t roots < <(grep -oE '/nix/store/[^:'"'"' ]+/lib/qt-6/qml' "$packaged" | sort -u)
(( ${#roots[@]} )) || fail 'the packaged cover sets no QML path'
for module in $(sed -nE 's/^import (Ryoku\.[A-Za-z.]+|Qt5Compat\.[A-Za-z.]+|QtMultimedia).*/\1/p' "$qml"/*.qml | sort -u); do
  found=
  for root in "${roots[@]}"; do [[ -f $root/${module//.//}/qmldir ]] && found=1; done
  [[ $found ]] || fail "$module is not on the cover's QML path"
done

tmp=$(mktemp -d)
trap 'kill $(jobs -p) 2>/dev/null || true; rm -rf "$tmp"' EXIT
export XDG_RUNTIME_DIR=$tmp/run STUB_LOG=$tmp/log
state=$XDG_RUNTIME_DIR/ryoku-reload-cover.json
mkdir "$XDG_RUNTIME_DIR"
cat > "$tmp/cover" <<STUB
#!$BASH
echo "\$*" >> "\$STUB_LOG"
[[ \$1 == begin ]] || { rm -f "$state"; exit 0; }
[[ -z \${STUB_FAIL:-} ]] || exit 1
sleep 0.3
echo '{"token":"new"}' > "$state"
sleep 0.5
echo new
STUB
chmod +x "$tmp/cover"
sed "s|@cover@|$tmp/cover|" "$source" > "$tmp/hook"

# A token left by the last login must not be mistaken for this one's.
echo '{"token":"old"}' > "$state"
bash "$tmp/hook"
grep -q new "$state" || fail 'returned before the shell could read the token'
grep -qx 'begin boot' "$STUB_LOG" || fail 'cover not started'

# A desktop that replaces the shell releases the cover, but a dead one does not.
echo 99999999 > "$XDG_RUNTIME_DIR/ryoku-shell-runtime-ready-dead"
sleep 1.5
[[ -e $state ]] || fail 'a dead desktop released the cover'
echo $$ > "$XDG_RUNTIME_DIR/ryoku-shell-runtime-ready-live"
for _ in {1..50}; do [[ -e $state ]] || break; sleep 0.1; done
grep -qx 'finish new' "$STUB_LOG" || fail 'a running desktop did not release the cover'

# A cover that cannot start must not hold up or fail the login.
STUB_FAIL=1 timeout 5 bash "$tmp/hook" || fail 'a broken cover failed the login'

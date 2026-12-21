#!/usr/bin/env bash
set -euo pipefail
script=${RYOKU_ONI_UPGRADE:?}
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export HOME="$work/home" XDG_STATE_HOME="$work/state" LOG="$work/log" PID=$$
local_bin="$HOME/.local/bin/oni-helper"
receipt="$HOME/.local/share/oni-helper/.install.json"
target="$work/system/oni-helper"
mkdir -p "$work/bin" "${target%/*}" "${local_bin%/*}" "${receipt%/*}"
ln -s "$BASH" "$target"
printf '#!%s\n' "$BASH" > "$work/bin/systemctl"
cat >> "$work/bin/systemctl" <<'SH'
case "$*" in
  '--user is-active --quiet ryoku-session.target') test "${LIVE:-0}" = 1 ;;
  '--user show -p MainPID --value oni-helper.service') echo "$PID" ;;
  *) echo "$*" >> "$LOG" ;;
esac
SH
chmod +x "$work/bin/systemctl"
run() { : > "$LOG"; PATH="$work/bin:$PATH" bash "$script" "$target"; }

# Fresh login: the session target handles startup. No user install to migrate.
run
test ! -e "$local_bin" && test ! -L "$local_bin"
test ! -s "$LOG"
printf 'custom' > "$local_bin"
run
test "$(cat "$local_bin")" = custom
printf 'invalid' > "$receipt"
run
test "$(cat "$local_bin")" = custom
hash=$(printf 'legacy' | sha256sum | cut -d' ' -f1)
printf '{"files":{".local/bin/oni-helper":"%s"}}\n' "$hash" > "$receipt"
run
test "$(cat "$local_bin")" = custom
printf 'legacy' > "$work/external"
ln -sf "$work/external" "$local_bin"
run
test "$(readlink "$local_bin")" = "$work/external"
rm "$local_bin"
cp "$work/external" "$local_bin"
export LIVE=1
run
test "$(readlink "$local_bin")" = "$target"
grep -Fxq -- '--user --no-block start oni-helper-shortcuts.service' "$LOG"
! grep -q 'restart oni-helper.service' "$LOG" || exit 1
# A second refresh preserves the backup and skips an already seeded shortcut set.
touch "${receipt%/*}/.nixos-shortcuts.json"
run
test ! -s "$LOG"
mapfile -t copies < <(find "$XDG_STATE_HOME" -type f -name oni-helper)
test "${#copies[@]}" = 1
cmp "$work/external" "${copies[0]}"
# Different store executable: old peers reject the new client until restarted.
ln -sfn "$(command -v cat)" "$target"
run
grep -Fxq -- '--user --no-block restart oni-helper.service' "$LOG"
PID=0 run
grep -Fxq -- "--user reset-failed oni-helper.service" "$LOG"
grep -Fxq -- '--user --no-block start oni-helper.service' "$LOG"
echo 'Oni Helper upgrade: PASS'

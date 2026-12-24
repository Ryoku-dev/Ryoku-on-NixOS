#!/usr/bin/env bash
set -euo pipefail
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export XDG_CONFIG_HOME="$work/config" LOG="$work/log" PATH="$work:$PATH"
unit=ryoku-keysounds.service
user=$XDG_CONFIG_HOME/systemd/user
want=$user/ryoku-session.target.wants/$unit
old=/nix/store/aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa-unit-$unit/$unit
# shellcheck disable=SC2016 # Expand arguments only in the fake systemctl.
printf '#!%s\necho "$*" >> "$LOG"\n' "$BASH" > "$work/systemctl"
chmod +x "$work/systemctl"
bash "$1" migrate
[[ ! -e $LOG && ! -L $want ]]
mkdir -p "${want%/*}"
ln -s "$old" "$user/$unit"
ln -s "$old" "$want"
bash "$1" migrate
[[ ! -L $user/$unit && $(readlink "$want") == /etc/systemd/user/$unit ]]
[[ $(cat "$LOG") == "--user daemon-reload
--user --no-block restart $unit" ]]
: > "$LOG"
bash "$1" migrate
[[ ! -s $LOG ]]
rm "$want"
ln -s "$old" "$user/$unit"
bash "$1" migrate
[[ ! -L $want && ! -L $user/$unit && $(cat "$LOG") == '--user daemon-reload' ]]
bash "$1" enable
[[ $(readlink "$want") == /etc/systemd/user/$unit && $(tail -1 "$LOG") == "--user start $unit" ]]
ln -s /dev/null "$user/$unit"
ln -sfn /custom "$want"
: > "$LOG"
bash "$1" migrate
[[ $(readlink "$user/$unit") == /dev/null && $(readlink "$want") == /custom && ! -s $LOG ]]

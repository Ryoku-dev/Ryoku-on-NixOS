#!/usr/bin/env bash
# A terminal opened from a session with an old SHELL must run the account's
# current login shell. Usage: test-login-shell-launch.sh RYOKU_APP
set -euo pipefail

app=$1
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/bin" "$work/config"
sh=$(command -v sh)

stub() { printf '#!%s\n%s\n' "$sh" "$2" >"$work/bin/$1"; chmod +x "$work/bin/$1"; }
stub fish 'echo fish'
stub bash-login 'echo bash'
# Like the real one, this terminal starts $SHELL.
# shellcheck disable=SC2016 # The stubs expand these themselves.
stub kitty 'exec "$SHELL"'
# shellcheck disable=SC2016
stub getent 'echo "me:x:$2:100::/home/me:$(cat "$ACCOUNT_SHELL")"'

export ACCOUNT_SHELL=$work/account XDG_CONFIG_HOME=$work/config PATH=$work/bin:$PATH

# opens WANT ACCOUNT-SHELL INHERITED-SHELL
opens() {
  printf '%s' "$work/bin/$2" >"$ACCOUNT_SHELL"
  got=$(SHELL="$work/bin/$3" "$app" terminal)
  [[ $got == "$1" ]] || { echo "account $2, session $3: terminal ran $got, not $1" >&2; exit 1; }
}
opens fish fish bash-login
opens bash bash-login fish
opens fish fish fish
# An account shell that cannot run must not break the terminal.
opens bash missing bash-login

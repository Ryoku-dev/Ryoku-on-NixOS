#!/usr/bin/env bash
set -euo pipefail

helper=${RYOKU_NIX_UPDATE_TEST_HELPER:?}
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/flake" "$work/bin" "$work/runtime"
export RYOKU_NIX_FLAKE="$work/flake" RYOKU_NIX_HOST=testhost RYOKU_NIX_VERSION=2.0.0
export RYOKU_NIX_SUDO="$work/bin/sudo" XDG_RUNTIME_DIR="$work/runtime"
export RYOKU_NIX_INPUT=ryoku RYOKU_NIX_INTEGRATION="$work/manifest"
export TEST_WORK="$work" OLD_REV=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa NEW_REV=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
export PATH="$work/bin:$PATH"

make_lock() {
    jq -n --arg rev "$1" --arg ref "${2:-main}" '
        {root:"root",version:7,nodes:{root:{inputs:{ryoku:"ryoku"}},ryoku:{
          original:{type:"github",owner:"Ryoku-dev",repo:"Ryoku-on-NixOS",ref:$ref},
          locked:{type:"github",owner:"Ryoku-dev",repo:"Ryoku-on-NixOS",rev:$rev,narHash:"sha256-test"}
        }}}'
}
make_lock "$OLD_REV" > "$work/original"
make_lock "$NEW_REV" > "$work/verified"
make_lock "$NEW_REV" unstable-dev > "$work/wrong-branch"
cp "$work/original" "$work/flake/flake.lock"
printf '{ outputs = _: {}; }\n' > "$work/flake/flake.nix"

bash_bin=$(command -v bash)
for tool in sudo git curl nix nixos-rebuild systemctl pkill; do
    printf '#!%s\n' "$bash_bin" > "$work/bin/$tool"
done
printf 'exec "$@"\n' >> "$work/bin/sudo"
cat >> "$work/bin/git" <<'SH'
[ "$1" = ls-remote ] || exit 1
case "$MODE" in
    offline) exit 1 ;;
    current) printf '%s\trefs/heads/main\n' "$OLD_REV" ;;
    *) printf '%s\trefs/heads/main\n' "$NEW_REV" ;;
esac
SH
cat >> "$work/bin/curl" <<'SH'
if [ "$MODE" = oldmain ]; then printf '1.0.7\n'; else printf '2.0.0\n'; fi
SH
cat >> "$work/bin/nix" <<'SH'
case "$1 $2" in
    'flake lock')
        [ "$4" = --override-input ] && [ "$5" = ryoku ] || exit 10
        [ "$6" = "github:Ryoku-dev/Ryoku-on-NixOS/$NEW_REV" ] || exit 11
        [ "$7" = --output-lock-file ] || exit 12
        case "$MODE" in
            cached) cp "$TEST_WORK/original" "$8" ;;
            wrong) cp "$TEST_WORK/wrong-branch" "$8" ;;
            fetchfail) exit 44 ;;
            *) cp "$TEST_WORK/verified" "$8" ;;
        esac
        ;;
    'build --max-jobs'|build\ *)
        : > "$TEST_WORK/build"
        exit 42
        ;;
    *) exit 99 ;;
esac
SH
printf ': > "$TEST_WORK/activated"\nexit 98\n' >> "$work/bin/nixos-rebuild"
printf 'exit 1\n' >> "$work/bin/systemctl"
printf 'exit 0\n' >> "$work/bin/pkill"
chmod +x "$work/bin/"*

MODE=offline bash "$helper" status | jq -e '.revisionVerified == false and .available == false' >/dev/null
MODE=current bash "$helper" status | jq -e '.revisionVerified == true and .available == false' >/dev/null
jq -n --arg flake "$RYOKU_NIX_FLAKE" --arg rev "$NEW_REV" '{flake:$flake,input:"ryoku",portRevision:$rev}' > "$RYOKU_NIX_INTEGRATION"
MODE=current bash "$helper" status | jq -e '.revisionVerified == false and .available == true' >/dev/null
rm -f "$RYOKU_NIX_INTEGRATION"
MODE=cached bash "$helper" status | jq -e '.revisionVerified == false and .available == true' >/dev/null

for mode in offline cached wrong fetchfail; do
    if MODE="$mode" bash "$helper" update > "$work/output" 2>&1; then
        printf 'unexpected successful update in %s mode\n' "$mode" >&2
        exit 1
    fi
    test ! -e "$work/build"
    test ! -e "$work/activated"
    cmp "$work/original" "$work/flake/flake.lock"
    if grep -Fq 'update complete' "$work/output"; then exit 1; fi
done

if MODE=verified bash "$helper" update > "$work/output" 2>&1; then
    printf 'simulated build failure unexpectedly succeeded\n' >&2
    exit 1
fi
test -e "$work/build"
test ! -e "$work/activated"
grep -Fq 'Verified Ryoku revision: bbbbbbbbb' "$work/output"
cmp "$work/original" "$work/flake/flake.lock"
# An old installation must reach main even after its former ref disappears.
if [ -n "${RYOKU_NIX_FLAKE_EDITOR:-}" ]; then
    for legacy in unstable-dev feature/hyperion-v2-nixos migration/single-branch; do
        make_lock "$OLD_REV" "$legacy" > "$work/flake/flake.lock"
        cat > "$work/flake/flake.nix" <<EOF
{
  inputs.ryoku.url = "github:Ryoku-dev/Ryoku-on-NixOS/$legacy";
  outputs = _: {};
}
EOF
        printf '%s\n' '    hyperionNiriOnly.enable = true; # ryoku-v2-slim' > "$work/flake/ryoku.nix"
        cp "$work/flake/flake.lock" "$work/before.lock"
        cp "$work/flake/flake.nix" "$work/before.nix"
        cp "$work/flake/ryoku.nix" "$work/before-module"
        rm -f "$work/build"
        if MODE=oldmain bash "$helper" update > "$work/output" 2>&1; then
            exit 1
        fi
        grep -q 'migration is not available yet' "$work/output"
        test ! -e "$work/build"
        cmp "$work/before.lock" "$work/flake/flake.lock"
        MODE=verified bash "$helper" status | jq -e '.available and (.source | endswith("/main"))' >/dev/null
        if MODE=verified bash "$helper" update > "$work/output" 2>&1; then
            exit 1
        fi
        test -e "$work/build" || { cat "$work/output"; exit 1; }
        cmp "$work/before.lock" "$work/flake/flake.lock"
        cmp "$work/before.nix" "$work/flake/flake.nix"
        cmp "$work/before-module" "$work/flake/ryoku.nix"

        # The user may have changed the input since the last lock update.
        sed -i "s|/$legacy|/my-pin|" "$work/flake/flake.nix"
        rm -f "$work/build"
        if MODE=verified bash "$helper" update > "$work/output" 2>&1; then
            exit 1
        fi
        grep -q 'no longer matches' "$work/output"
        test ! -e "$work/build"
        grep -q '/my-pin' "$work/flake/flake.nix"
    done
fi
printf 'nix-update-verified-revision: PASS\n'

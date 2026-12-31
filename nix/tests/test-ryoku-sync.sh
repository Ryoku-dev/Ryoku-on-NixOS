#!/usr/bin/env bash
set -euo pipefail

script_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")/../sync" && pwd)
script="$script_dir/ryoku-sync"
markers_script="$script_dir/ryoku-sync-markers"
root=$(mktemp -d "${TMPDIR:-/tmp}/test-ryoku-sync.XXXXXX")
trap 'rm -rf "$root"' EXIT

upstream="$root/upstream"
fork_seed="$root/fork-seed"
fork_bare="$root/fork.git"
runner="$root/runner"
gh_log="$root/gh.log"
output="$root/output"
gh_state="$root/gh-state"
conflict_body_out=${RYOKU_SYNC_TEST_PR_BODY_OUT:-}

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

assert_eq() {
  local want=$1 got=$2 message=$3
  [[ $got == "$want" ]] || fail "$message (want '$want', got '$got')"
}

assert_file_at() {
  local repo=$1 commit=$2 path=$3 want=$4 got
  got=$(git -C "$repo" show "$commit:$path") || fail "$path missing at $commit"
  assert_eq "$want" "$got" "$path content"
}

assert_absent_at() {
  local repo=$1 commit=$2 path=$3
  ! git -C "$repo" cat-file -e "$commit:$path" 2>/dev/null \
    || fail "$path should be absent at $commit"
}

commit_all() {
  local repo=$1 subject=$2 author=${3:-Test Maintainer}
  git -C "$repo" add -A
  GIT_AUTHOR_NAME=$author GIT_AUTHOR_EMAIL=test@example.com \
    GIT_COMMITTER_NAME=$author GIT_COMMITTER_EMAIL=test@example.com \
    git -C "$repo" commit -q -m "$subject"
}

# Records the newest upstream commit whose Testing gate run succeeded.
write_checked() {
  printf '%s\n' "$1" >"$gh_state/passed"
}

run_sync() {
  local lane=$1
  shift
  : >"$output"
  : >"$root/outputs"
  : >"$root/summary"
  (
    cd "$runner"
    GITHUB_OUTPUT="$root/outputs" GITHUB_STEP_SUMMARY="$root/summary" RYOKU_SYNC_GH="$root/gh-stub" \
      GITHUB_REPOSITORY=Ryoku-dev/Ryoku-on-NixOS RYOKU_SYNC_BASE=main \
      "$script" --lane "$lane" --upstream "$upstream" --fork-remote origin "$@"
  ) >"$output"
}

# The sync integration suite is offline. Simulate Nix locking the requested revision.
mkdir -p "$root/bin"
cat >"$root/bin/nix" <<'NIX'
#!/usr/bin/env bash
set -eu
if [[ $1 == build ]]; then
  [[ $* == *--no-update-lock-file* && $* == *--no-link* ]]
  [[ $* == *'#checks.x86_64-linux.ryoku-sync-preflight'* ]]
  [[ $* == *'#checks.x86_64-linux.ryoku-hyperion-bundle-provenance'* ]]
  printf '%s\n' "$*" >"$GH_STATE_DIR/build"
  [[ ${FAIL_BUILD:-0} == 0 ]] || { echo 'test patch failure' >&2; exit 1; }
  exit 0
fi
[[ "$*" == 'flake lock' ]]
[[ ${STALE_LOCK:-0} == 0 ]] || exit 0
rev=$(grep -oE '[0-9a-f]{40}' flake.nix)
jq --arg rev "$rev" '.nodes.ryokuHyperion |=(.original.rev=$rev | .locked.rev=$rev)' flake.lock > new.lock
mv new.lock flake.lock
if [[ ${DRIFT:-0} == 1 ]]; then
  jq '.nodes.root.inputs.extra="extra" | .nodes.extra.locked.rev="oops"' flake.lock > new.lock
  mv new.lock flake.lock
fi
NIX
chmod +x "$root/bin/nix"
export PATH="$root/bin:$PATH"

mkdir -p "$gh_state"
cat >"$root/gh-stub" <<'GH'
#!/usr/bin/env bash
set -euo pipefail
printf '%q ' "$@" >>"${GH_LOG:?}"
printf '\n' >>"$GH_LOG"

endpoint=${2:-}
method=GET
body=""
input=""
head=""
while (($#)); do
  case "$1" in
    --method)
      method=$2
      shift 2
      ;;
    --input)
      input=$2
      shift 2
      ;;
    -f)
      field=$2
      case "$field" in
        body=*) body=${field#body=} ;;
        head=*) head=${field#head=} ;;
      esac
      shift 2
      ;;
    *)
      shift
      ;;
  esac
done

case "$endpoint" in
  repos/*/actions/workflows/testing-gate.yml/runs*)
    cat "$GH_STATE_DIR/passed"
    ;;
  repos/*/commits/*/statuses*)
    if [[ -f $GH_STATE_DIR/statuses ]]; then
      cat "$GH_STATE_DIR/statuses"
    else
      echo '[{"context":"ryoku-sync/checks","state":"success"}]'
    fi
    ;;
  repos/*/commits/*/pulls)
    if [[ -f $GH_STATE_DIR/merged ]]; then cat "$GH_STATE_DIR/merged"; else echo '[]'; fi
    ;;
  repos/*/pulls)
    [[ ${FAIL_LOOKUP:-0} == 0 ]] || exit 1
    lane=${head##*/}
    if [[ $method == POST ]]; then
      if [[ $lane == unstable ]]; then number=17; else number=18; fi
      printf '%s\n' "$number" >"$GH_STATE_DIR/$lane.number"
      printf '%s' "$body" >"$GH_STATE_DIR/$lane.body"
      printf '%s\n' "$number"
    elif [[ -f $GH_STATE_DIR/$lane.number ]]; then
      cat "$GH_STATE_DIR/$lane.number"
    else
      printf '\n'
    fi
    ;;
  repos/*/pulls/*)
    number=${endpoint##*/}
    if [[ $number == 17 ]]; then lane=unstable; else lane=stable; fi
    if [[ $method == PATCH ]]; then
      printf '%s' "$body" >"$GH_STATE_DIR/$lane.body"
    elif [[ -f $GH_STATE_DIR/$lane.body ]]; then
      cat "$GH_STATE_DIR/$lane.body"
    fi
    ;;
  repos/*/check-runs)
    [[ $method == POST && -n $input ]] || exit 2
    cp "$input" "$GH_STATE_DIR/check-run.json"
    ;;
esac
GH
chmod +x "$root/gh-stub"
export GH_LOG="$gh_log"
export GH_STATE_DIR="$gh_state"

mkdir -p "$upstream"
git -C "$upstream" init -q -b unstable-dev
git -C "$upstream" config user.name 'Test Maintainer'
git -C "$upstream" config user.email test@example.com
mkdir -p "$upstream/nix" "$upstream/.github" "$upstream/.githooks" "$upstream/gone" "$upstream/elsewhere" \
  "$upstream/installation/recovery" "$upstream/component" "$upstream/ryoku/rashin/wiki" \
  "$upstream/retiring"
printf '1.0.0\n' >"$upstream/VERSION"
printf 'Upstream\n' >"$upstream/CODENAME"
printf 'upstream changelog\n' >"$upstream/CHANGELOG.md"
printf 'base\n' >"$upstream/shared.txt"
printf 'base conflict\n' >"$upstream/conflict.txt"
printf 'base deleted\n' >"$upstream/remove-me.txt"
printf 'old directory file\n' >"$upstream/gone/existing.txt"
printf 'upstream nix base\n' >"$upstream/nix/upstream.txt"
printf 'upstream flake base\n' >"$upstream/flake.nix"
printf 'upstream workflow base\n' >"$upstream/.github/workflow.yml"
echo base >"$upstream/.githooks/pre-push"
printf 'base stale installer\n' >"$upstream/installation/stale.txt"
printf 'base recovery\n' >"$upstream/installation/recovery/keep.txt"
printf 'base component changelog\n' >"$upstream/component/CHANGELOG.md"
printf 'old upstream copy\n' >"$upstream/stale-copy.txt"
printf 'base custom copy\n' >"$upstream/custom-copy.txt"
printf 'dropped later by upstream\n' >"$upstream/upstream-drops.txt"
printf 'retired upstream provider\n' >"$upstream/retired.txt"
printf 'base guide\n' >"$upstream/guide.md"
printf 'base wiki\n' >"$upstream/ryoku/rashin/wiki/page.md"
printf 'retiring docs\n' >"$upstream/retiring/README.md"
printf 'retiring code\n' >"$upstream/retiring/code.txt"
catalog=ryoku/i18n/catalog/en.json
locale=ryoku/i18n/catalog/pt_BR.json
oni=ryoku/hub/quickshell/pages/OniHelper.qml
mkdir -p "$upstream/${catalog%/*}" "$upstream/${oni%/*}"
echo '{"a":"base","b":"base","drop":"gone"}' >"$upstream/$catalog"
cp "$upstream/$catalog" "$upstream/$locale"
echo original >"$upstream/$oni"
printf '%s\n' 1 2 3 4 5 6 7 8 >"$upstream/carried.txt"
unshipped=ryoku/wm/niri/act.go
mkdir -p "$upstream/ryoku/wm/niri"
printf '%s\n' 1 2 3 4 5 6 7 8 >"$upstream/$unshipped"
echo base >"$upstream/ryoku/wm/old_test.go"
commit_all "$upstream" 'feat: initial upstream history'
git -C "$upstream" rm -q retired.txt
printf 'current upstream copy\n' >"$upstream/stale-copy.txt"
commit_all "$upstream" 'feat: base'
base=$(git -C "$upstream" rev-parse HEAD)

# Build the fork from the common upstream base, then make its NixOS adaptations.
git clone -q "$upstream" "$fork_seed"
git -C "$fork_seed" switch -q -c main
mkdir -p "$fork_seed/nix/sync"
printf '%s\n' "$base" >"$fork_seed/nix/sync/ryoku-commit"
printf 'fork nix\n' >"$fork_seed/nix/upstream.txt"
printf '2.0.0\n' >"$fork_seed/VERSION"
printf 'Hyperion\n' >"$fork_seed/CODENAME"
printf 'NixOS release notes\n' >"$fork_seed/CHANGELOG.md"
printf 'fork flake\n    ryokuHyperion.url = "github:Ryoku-dev/ryoku/%s";\n' "$base" >"$fork_seed/flake.nix"
printf '{"root":"root","nodes":{"root":{"inputs":{"ryokuHyperion":"ryokuHyperion"}},"ryokuHyperion":{"locked":{"owner":"Ryoku-dev","repo":"ryoku","type":"github","rev":"%s"},"original":{"owner":"Ryoku-dev","repo":"ryoku","type":"github","rev":"%s"}}}}\n' "$base" "$base" >"$fork_seed/flake.lock"
printf 'fork workflow\n' >"$fork_seed/.github/workflow.yml"
echo nixos >"$fork_seed/.githooks/pre-push"
printf 'fork only\n' >"$fork_seed/fork.txt"
sed -i '1s/.*/port one/' "$fork_seed/carried.txt"
sed -i '1s/.*/port one/; 8s/.*/port eight/' "$fork_seed/$unshipped"
echo port >"$fork_seed/ryoku/wm/old_test.go"
mkdir -p "$fork_seed/docs/readme/assets" "$fork_seed/tests"
echo showcase > "$fork_seed/docs/readme/assets/hero.png"
echo installer > "$fork_seed/nix/installer.sh"
echo overview > "$fork_seed/README.md"
printf 'fork-only test helper\n' >"$fork_seed/tests/fork-only-helper.py"
printf 'old upstream copy\n' >"$fork_seed/stale-copy.txt"
printf 'fork custom copy\n' >"$fork_seed/custom-copy.txt"
printf 'retired upstream provider\n' >"$fork_seed/retired.txt"
rm "$fork_seed/remove-me.txt" "$fork_seed/gone/existing.txt"
echo '{"a":"port","b":"base","drop":"gone"}' >"$fork_seed/$catalog"
cp "$fork_seed/$catalog" "$fork_seed/$locale"
echo standalone >"$fork_seed/$oni"
commit_all "$fork_seed" 'feat(nix): initial port'
fork_base=$(git -C "$fork_seed" rev-parse HEAD)
git init -q --bare "$fork_bare"
git -C "$fork_seed" remote add fork "$fork_bare"
git -C "$fork_seed" push -q fork main
git --git-dir="$fork_bare" symbolic-ref HEAD refs/heads/main
git clone -q "$fork_bare" "$runner"
git -C "$runner" config user.name 'Test Maintainer'
git -C "$runner" config user.email test@example.com
git -C "$runner" config merge.conflictStyle diff3

# No gate query or history download when the remote tip is already pinned.
run_sync unstable --dry-run
[[ $(<"$output") == *'already at upstream tip'* ]] || fail 'missed unchanged tip'
# Packaging-only updates should not refresh unrelated stale source copies.
printf '1.0.1\n' >"$upstream/VERSION"
echo packaging >"$upstream/nix/upstream.txt"
commit_all "$upstream" 'feat: upstream packaging only'
run_sync unstable --dry-run --rev "$(git -C "$upstream" rev-parse HEAD)"
[[ $(<"$output") == *'Changed files: 4'* ]] || fail 'expected a pin-only update'
assert_file_at "$runner" "$(sed -n 's/^Commit: //p' "$output")" VERSION '1.0.1'

# A clean target exercises owned paths, VERSION, deletes and upstream additions.
printf '1.1.0\n' >"$upstream/VERSION"
printf 'Upstream next\n' >"$upstream/CODENAME"
printf 'new upstream changelog\n' >"$upstream/CHANGELOG.md"
printf 'upstream changed\n' >"$upstream/shared.txt"
sed -i '8s/.*/upstream eight/' "$upstream/carried.txt"
sed -i '8s/.*/upstream eight/' "$upstream/$unshipped"
git -C "$upstream" rm -q ryoku/wm/old_test.go
printf 'upstream changed deleted file\n' >"$upstream/remove-me.txt"
printf 'upstream nix changed\n' >"$upstream/nix/upstream.txt"
printf 'upstream flake changed\n' >"$upstream/flake.nix"
printf 'upstream workflow changed\n' >"$upstream/.github/workflow.yml"
echo upstream >"$upstream/.githooks/pre-push"
printf 'new in removed directory\n' >"$upstream/gone/new.txt"
printf 'new elsewhere\n' >"$upstream/elsewhere/new.txt"
printf 'upstream guide\n' >"$upstream/guide.md"
printf 'new upstream doc\n' >"$upstream/elsewhere/new.md"
printf 'upstream wiki\n' >"$upstream/ryoku/rashin/wiki/page.md"
mkdir -p "$upstream/ryoku/vault/skills/ryoku-styles"
printf 'style skill\n' >"$upstream/ryoku/vault/skills/ryoku-styles/SKILL.md"
git -C "$upstream" rm -q -r retiring
git -C "$upstream" rm -q upstream-drops.txt
mkdir -p "$upstream/docs/readme/assets"
echo changed > "$upstream/docs/readme/assets/hero.png"
echo changed > "$upstream/nix/installer.sh"
echo changed > "$upstream/README.md"
echo '{"a":"base","b":"upstream","new":""}' >"$upstream/$catalog"
cp "$upstream/$catalog" "$upstream/$locale"
echo ryoni >"$upstream/$oni"
commit_all "$upstream" 'feat: clean upstream changes'
target_clean=$(git -C "$upstream" rev-parse HEAD)
write_checked "$target_clean"
run_sync unstable --status
grep -q "$base" "$output" || fail 'missing current pin'
printf '%s\n' "$target_clean" >"$runner/nix/sync/ryoku-commit"
if run_sync unstable --status 2>/dev/null; then fail 'accepted mismatched marker'; fi
printf '%s\n' "$base" >"$runner/nix/sync/ryoku-commit"
if DRIFT=1 run_sync unstable --dry-run 2>"$root/drift"; then
  fail 'unexpected new input accepted'
fi
grep -q extra "$root/drift" || fail 'missing name of unrelated input'
if run_sync unstable --publish --rev "$target_clean" 2>/dev/null; then
  fail 'explicit revision must require local mode'
fi
run_sync unstable
[[ $(<"$output") != *'PR body:'* ]] || fail 'default preview should be concise'
[[ $(<"$output") == *'2.0.0 → 1.1.0'* ]] || fail 'missing version summary'
if git --git-dir="$fork_bare" show-ref --verify --quiet refs/heads/sync/unstable; then
  fail 'default invocation published a branch'
fi
[[ ! -e $gh_state/build ]] || fail 'ordinary preview ran a build'
if FAIL_BUILD=1 run_sync unstable --apply --rev "$target_clean" 2>"$root/preflight-error"; then
  fail 'staged an update that failed preflight'
fi
grep -q 'test patch failure' "$root/preflight-error" || fail 'lost patch failure diagnostics'
assert_eq '' "$(git -C "$runner" status --porcelain)" 'failed preflight changed checkout'
run_sync unstable --dry-run --preflight
preview_head=$(sed -n 's/^Commit: //p' "$output")
grep -Fq "rev=$preview_head" "$gh_state/build" || fail 'preflight checked the wrong commit'
assert_eq '' "$(git -C "$runner" status --porcelain)" 'preview staged changes'
run_sync unstable --apply --rev "$target_clean"
assert_eq "$(sed -n 's/^Tree: //p' "$output")" "$(git -C "$runner" write-tree)" 'staged tree differs from tested tree'
assert_eq "$target_clean" "$(cat "$runner/nix/sync/ryoku-commit")" 'local revision'
assert_eq "$fork_base" "$(git -C "$runner" rev-parse HEAD)" 'apply committed changes'
assert_eq '1.1.0' "$(cat "$runner/VERSION")" 'local version'
if run_sync unstable --apply 2>/dev/null; then fail 'accepted dirty checkout'; fi
git -C "$runner" restore --staged --worktree --source=HEAD .
if STALE_LOCK=1 run_sync unstable --publish 2>"$root/lock-error"; then
  fail 'a stale desktop lock must stop the sync'
fi
grep -q 'desktop lock does not match' "$root/lock-error" || fail 'unexpected lock failure'
! git --git-dir="$fork_bare" show-ref --verify --quiet refs/heads/sync/unstable || fail 'published a mismatched desktop'
run_sync unstable --publish

git -C "$runner" fetch -q origin
clean_sync=$(git -C "$runner" rev-parse origin/sync/unstable)
grep -Fxq "check_head=$clean_sync" "$root/outputs" || fail 'clean PR did not request checks on its exact head'
clean_parents=$(git -C "$runner" show -s --format=%P "$clean_sync")
assert_eq "$fork_base" "$clean_parents" 'clean sync must have one fork parent'
assert_file_at "$runner" "$clean_sync" docs/readme/assets/hero.png showcase
assert_file_at "$runner" "$clean_sync" nix/installer.sh installer
assert_file_at "$runner" "$clean_sync" README.md overview
assert_file_at "$runner" "$clean_sync" "$oni" standalone
assert_eq "$(git -C "$runner" rev-parse "$clean_sync:$catalog")" "$(git -C "$runner" rev-parse "$clean_sync:$locale")" 'regional catalog merge'
body=$(<"$gh_state/unstable.body")
[[ $body == *'Review first'*"$catalog"*"$locale"* ]] || fail 'missing port-specific review paths'
[[ $body != *'`shared.txt`'* ]] || fail 'verbatim import in review list'
[[ $body == *"1 files keep the port's edits unchanged"*'`carried.txt`'* ]] || fail 'unchanged port edit not set apart from the review list'
assert_eq $'port one\n2\n3\n4\n5\n6\n7\nupstream eight' "$(git -C "$runner" show "$clean_sync:carried.txt")" 'both edits to one file'
# Conflicts in tests and unshipped copies settle themselves, but stay listed.
assert_eq $'port one\n2\n3\n4\n5\n6\n7\nupstream eight' "$(git -C "$runner" show "$clean_sync:$unshipped")" 'settled conflict'
assert_absent_at "$runner" "$clean_sync" ryoku/wm/old_test.go
[[ $body == *"Conflicts settled with upstream's lines"*"\`$unshipped\`"*'`ryoku/wm/old_test.go`'* ]] || fail 'settled conflicts not listed'
assert_eq 4 "$(git -C "$runner" show -s --format='%(trailers:key=Ryoku-Review,valueonly,separator=)' "$clean_sync")" 'settled conflicts must count as needing a look'
[[ $body != *'Port edits this sync replaces'* ]] || fail 'reported a port edit that was not replaced'
[[ $(<"$root/summary") == *'#17'* ]] || fail 'missing workflow summary'
git -C "$runner" show "$clean_sync:$catalog" | jq -e '. == {a:"port", b:"upstream", new:""}' >/dev/null || fail 'catalog merge lost edits'
assert_file_at "$runner" "$clean_sync" shared.txt 'upstream changed'
assert_file_at "$runner" "$clean_sync" nix/sync/ryoku-commit "$target_clean"
assert_file_at "$runner" "$clean_sync" nix/upstream.txt 'fork nix'
assert_file_at "$runner" "$clean_sync" flake.nix "$(printf 'fork flake\n    ryokuHyperion.url = "github:Ryoku-dev/ryoku/%s";' "$target_clean")"
assert_eq "$target_clean" "$(git -C "$runner" show "$clean_sync:flake.lock" | jq -r .nodes.ryokuHyperion.locked.rev)" 'desktop lock'
assert_file_at "$runner" "$clean_sync" .github/workflow.yml 'fork workflow'
assert_file_at "$runner" "$clean_sync" .githooks/pre-push nixos
[[ $(<"$gh_state/unstable.body") == *'Upstream changed files the port owns'*'`flake.nix`'*'`nix/upstream.txt`'* ]] \
  || fail 'upstream changes to port-owned files missing from pull request body'
[[ $(<"$gh_state/unstable.body") == '**What to do:** merge once the ryoku-sync/checks status is green.'* ]] \
  || fail 'clean pull request body has no maintainer action'
assert_file_at "$runner" "$clean_sync" VERSION '1.1.0'
assert_file_at "$runner" "$clean_sync" CODENAME Hyperion
assert_file_at "$runner" "$clean_sync" CHANGELOG.md 'NixOS release notes'
assert_file_at "$runner" "$clean_sync" elsewhere/new.txt 'new elsewhere'
assert_file_at "$runner" "$clean_sync" tests/fork-only-helper.py 'fork-only test helper'
assert_absent_at "$runner" "$clean_sync" remove-me.txt
assert_absent_at "$runner" "$clean_sync" gone/new.txt
[[ $(<"$output") == *'Conflicts: none'* ]] || fail 'clean sync reported conflicts'
assert_file_at "$runner" "$clean_sync" stale-copy.txt 'current upstream copy'
assert_file_at "$runner" "$clean_sync" custom-copy.txt 'fork custom copy'
assert_file_at "$runner" "$clean_sync" retired.txt 'retired upstream provider'
# Markdown stays the port's copy, except what the packages ship and what goes
# with a directory upstream removed.
assert_file_at "$runner" "$clean_sync" guide.md 'base guide'
assert_absent_at "$runner" "$clean_sync" elsewhere/new.md
assert_file_at "$runner" "$clean_sync" ryoku/rashin/wiki/page.md 'upstream wiki'
assert_file_at "$runner" "$clean_sync" ryoku/vault/skills/ryoku-styles/SKILL.md 'style skill'
assert_absent_at "$runner" "$clean_sync" retiring/README.md
assert_absent_at "$runner" "$clean_sync" retiring/code.txt
[[ $(<"$gh_state/unstable.body") == *'Left out: 2 upstream changes to paths in `nix/sync/ignore`'* ]] \
  || fail 'ignored upstream changes missing from pull request body'
[[ $(<"$gh_state/unstable.body") == *'Removed because upstream removed them'*'`retiring/README.md`'* ]] \
  || fail 'docs of a removed directory were not removed with it'
[[ $(<"$gh_state/unstable.body") == *'`stale-copy.txt`'* ]] \
  || fail 'stale-copy refresh missing from pull request body'
[[ $(<"$gh_state/unstable.body") == *'Removed because upstream removed them'*'`upstream-drops.txt`'* ]] \
  || fail 'upstream removal missing from pull request body'
[[ $(<"$gh_state/unstable.body") == *"<!-- ryoku-sync-head: $clean_sync -->"* ]] \
  || fail 'pull request body did not record the bot branch head'
[[ ! -e $gh_state/check-run.json ]] || fail 'clean sync created a conflict check run'
git -C "$runner" switch -q --detach "$clean_sync"
clean_marker_output=$(cd "$runner" && "$markers_script" --base "$fork_base")
assert_eq "" "$clean_marker_output" 'clean marker scan output'
git -C "$runner" switch -q main

# Files flake.nix copies into the shipped desktop must stay a person's decision.
(
  upstream_wins_file=$script_dir/upstream-wins ignore_file=$script_dir/ignore
  conflict_rules_file=$script_dir/upstream-on-conflict
  # shellcheck source=nix/sync/lib-source.sh
  source "$script_dir/lib-source.sh"
  mapfile -t shipped < <(grep -oE 'cp (-[a-z]+ )?\$\{\./ryoku/[^}]+' "$script_dir/../../flake.nix" | sed 's/.*{\.\///')
  ((${#shipped[@]} > 5)) || fail 'found no shipped copies in flake.nix'
  mapfile -t owned < <(sed -n '/^FORK_OWNED_PATHS=(/,/^)/p' "$script")
  for path in "${shipped[@]}"; do
    [[ " ${owned[*]} " == *" $path "* ]] && continue
    ! path_matches "$path" "${conflict_rules[@]}" || fail "$path ships but its conflicts would settle themselves"
  done
)

# Re-running with nothing new leaves the branch and its checks alone.
run_sync unstable --publish
if grep -q '^check_head=' "$root/outputs"; then fail 'unchanged poll scheduled checks'; fi
assert_eq "$clean_sync" "$(git --git-dir="$fork_bare" rev-parse refs/heads/sync/unstable)" \
  'unchanged sync was force-pushed again'
[[ $(<"$output") == *'already up to date'* ]] || fail 'idempotent run notice missing'

# Requeue only missing or interrupted checks, without a new commit or a retry loop.
for state in missing error stale pending failure exhausted; do
  case $state in
    missing) statuses='[]' ;;
    stale) statuses='[{"state":"pending","created_at":"2020-01-01T00:00:00Z"}]' ;;
    pending) statuses=$(jq -nc '[{state:"pending",created_at:(now|todate)}]') ;;
    exhausted) statuses='[{"state":"error"},{"state":"pending"},{"state":"error"},{"state":"pending"}]' ;;
    *) statuses=$(jq -nc --arg state "$state" '[{state:$state}]') ;;
  esac
  jq 'map(.context="ryoku-sync/checks")' <<<"$statuses" >"$gh_state/statuses"
  run_sync unstable --publish
  case $state in
    missing|error|failure|stale) grep -Fxq "check_head=$clean_sync" "$root/outputs" || fail "no recovery for $state" ;;
    *) if grep -q '^check_head=' "$root/outputs"; then fail "unexpected retry for $state"; fi ;;
  esac
done
rm "$gh_state/statuses"
assert_eq "$clean_sync" "$(git --git-dir="$fork_bare" rev-parse refs/heads/sync/unstable)" 'retry replaced bot branch'

# A running check finishes before a newer target replaces it, unless a
# maintainer asks. A finished or stuck check does not hold the sync back.
printf 'mid-check\n' >"$upstream/mid-check.txt"
commit_all "$upstream" 'feat: land during a check run'
write_checked "$(git -C "$upstream" rev-parse HEAD)"
fresh=$(jq -nc '[{context:"ryoku-sync/checks",state:"pending",created_at:(now|todate)}]')
printf '%s\n' "$fresh" >"$gh_state/statuses"
GITHUB_EVENT_NAME=schedule run_sync unstable --publish
[[ $(<"$output") == *'still being checked'* ]] || fail 'missing deferral notice'
if grep -q '^check_head=' "$root/outputs"; then fail 'deferred sync scheduled checks'; fi
assert_eq "$clean_sync" "$(git --git-dir="$fork_bare" rev-parse refs/heads/sync/unstable)" 'interrupted a running check'
GITHUB_EVENT_NAME=workflow_dispatch run_sync unstable --publish
manual_sync=$(git --git-dir="$fork_bare" rev-parse refs/heads/sync/unstable)
[[ $manual_sync != "$clean_sync" ]] || fail 'manual run did not replace the checked commit'
for state in success stale; do
  printf '%s\n' "$state" >>"$upstream/mid-check.txt"
  commit_all "$upstream" "feat: after a $state check"
  write_checked "$(git -C "$upstream" rev-parse HEAD)"
  jq --arg state "$state" 'if $state == "stale" then .[0].created_at="2020-01-01T00:00:00Z" else .[0].state=$state end' \
    <<<"$fresh" >"$gh_state/statuses"
  GITHUB_EVENT_NAME=schedule run_sync unstable --publish
  grep -q '^check_head=' "$root/outputs" || fail "a $state check blocked the next sync"
done
rm "$gh_state/statuses"
clean_sync=$(git --git-dir="$fork_bare" rev-parse refs/heads/sync/unstable)

# Automatic merging: only a bot commit with nothing to review, tested on the current dev.
cat >"$root/merge-gh" <<'GH'
#!/usr/bin/env bash
case "$2 $*" in
  *' --method '*) echo "$2" >>"$GH_STATE_DIR/merge-log" ;;
  */pulls\ *) jq -n --arg h "$HEAD" --argjson d "${DRAFT:-false}" '[{number:17,state:"open",draft:$d,base:{ref:"dev"},head:{sha:$h}}]' ;;
  */git/ref/*) jq -n --arg s "$MAIN" '{object:{sha:$s}}' ;;
  *) jq -n --arg m "$MESSAGE" --arg l "${LOGIN:-github-actions[bot]}" --arg p "$PARENT" '{commit:{message:$m},author:{login:$l},parents:[{sha:$p}]}' ;;
esac
GH
chmod +x "$root/merge-gh"
clean_message=$'sync: Ryoku\n\nRyoku-Conflicts: 0\nRyoku-Review: 0'
try_merge() {
  rm -f "$gh_state/merge-log"
  env RYOKU_SYNC_GH="$root/merge-gh" GITHUB_REPOSITORY=o/r HEAD=h MAIN=m PARENT=m MESSAGE="$clean_message" "$@" \
    "$script_dir/auto-merge" h >"$root/merge-output"
}
try_merge
assert_eq $'repos/o/r/pulls/17/merge\nrepos/o/r/actions/workflows/nix-cache.yml/dispatches' \
  "$(<"$gh_state/merge-log")" 'automatic merge calls'
for refusal in PARENT=old LOGIN=someone DRAFT=true MESSAGE=none \
  MESSAGE=$'x\n\nRyoku-Conflicts: 1\nRyoku-Review: 0' MESSAGE=$'x\n\nRyoku-Conflicts: 0\nRyoku-Review: 1'; do
  try_merge "$refusal"
  [[ ! -e $gh_state/merge-log ]] || fail "merged despite $refusal"
  [[ $(<"$root/merge-output") == 'Left for a maintainer: '* ]] || fail "no reason given for $refusal"
done
[[ $(git -C "$runner" show -s --format='%(trailers:key=Ryoku-Review,valueonly)' "$clean_sync") =~ ^[0-9]+$ ]] \
  || fail 'sync commit does not record its review count'

# main only fast-forwards. Commits pushed to it directly go back into dev first.
cat >"$root/promote-gh" <<'GH'
#!/usr/bin/env bash
case "$*" in
  *' --method '*) echo "$*" >>"$GH_STATE_DIR/promote-log"; [[ "$*" != *"${REFUSE:-nothing}"* ]] ;;
  */git/ref/*) echo '{"object":{"sha":"old"}}' ;;
  *) jq -n --arg s "$RELATION" '{status:$s}' ;;
esac
GH
chmod +x "$root/promote-gh"
try_promote() {
  rm -f "$gh_state/promote-log"
  env RYOKU_SYNC_GH="$root/promote-gh" GITHUB_REPOSITORY=o/r "$@" "$script_dir/promote-main" new >"$root/promote-output"
}
try_promote RELATION=ahead
assert_eq 'api repos/o/r/git/refs/heads/main --method PATCH -f sha=new -F force=false
api repos/o/r/actions/workflows/release-notes.yml/dispatches --method POST -f ref=main -f inputs[mode]=rolling -f inputs[from]=old
api repos/o/r/actions/workflows/pages.yml/dispatches --method POST -f ref=main
api repos/o/r/actions/workflows/commit-notifications.yml/dispatches --method POST -f ref=main' "$(<"$gh_state/promote-log")" 'promotion calls'
try_promote RELATION=identical
[[ ! -e $gh_state/promote-log ]] || fail 'promoted a commit main already has'
try_promote RELATION=diverged
assert_eq 'api repos/o/r/merges --method POST -f base=dev -f head=main -f commit_message=Merge main into dev
api repos/o/r/actions/workflows/nix-cache.yml/dispatches --method POST -f ref=dev' "$(<"$gh_state/promote-log")" 'calls when main moved'
if try_promote RELATION=ahead REFUSE=PATCH; then fail 'a refused promotion passed'; fi
grep -q 'git push origin new:main' "$root/promote-output" || fail 'a refused promotion does not say what to run'
if try_promote RELATION=diverged REFUSE=merges; then fail 'a conflicting main passed'; fi

# A real content conflict remains marked in the generated commit and is listed.
git -C "$fork_seed" switch -q main
printf 'fork conflict\n' >"$fork_seed/conflict.txt"
chmod 755 "$fork_seed/conflict.txt"
printf 'fork stale installer\n' >"$fork_seed/installation/stale.txt"
printf 'fork recovery\n' >"$fork_seed/installation/recovery/keep.txt"
printf 'fork component changelog\n' >"$fork_seed/component/CHANGELOG.md"
commit_all "$fork_seed" 'fix(nix): adapt conflicting file'
fork_conflict_base=$(git -C "$fork_seed" rev-parse HEAD)
git -C "$fork_seed" push -q fork main
printf 'upstream conflict\n' >"$upstream/conflict.txt"
printf 'upstream stale installer\n' >"$upstream/installation/stale.txt"
printf 'upstream recovery\n' >"$upstream/installation/recovery/keep.txt"
printf 'upstream component changelog\n' >"$upstream/component/CHANGELOG.md"
commit_all "$upstream" 'feat: conflict upstream file'
target_conflict=$(git -C "$upstream" rev-parse HEAD)
write_checked "$target_conflict"
git -C "$runner" fetch -q origin
git -C "$runner" switch -q --detach "$fork_conflict_base"
if run_sync unstable --apply 2>"$root/conflicts"; then fail 'applied unresolved conflicts'; fi
grep -q 'conflicts detected' "$root/conflicts" || fail 'missing conflict warning'
assert_eq '' "$(git -C "$runner" status --porcelain)" 'conflict modified checkout'
git -C "$runner" switch -q main
if FAIL_LOOKUP=1 run_sync unstable --publish 2>"$root/api-error"; then fail 'ignored PR lookup failure'; fi
assert_eq "$clean_sync" "$(git --git-dir="$fork_bare" rev-parse refs/heads/sync/unstable)" 'pushed before confirming ownership'
run_sync unstable --publish
git -C "$runner" fetch -q origin
conflict_sync=$(git -C "$runner" rev-parse origin/sync/unstable)
if grep -q '^check_head=' "$root/outputs"; then fail 'conflicted branch scheduled checks'; fi
assert_eq "$fork_conflict_base" "$(git -C "$runner" show -s --format=%P "$conflict_sync")" \
  'conflict sync must have one fork parent'
read -r conflict_mode _ < <(git -C "$runner" ls-tree "$conflict_sync" -- conflict.txt)
assert_eq 100755 "$conflict_mode" 'conflict marker rewrite changed the file mode'
conflict_text=$(git -C "$runner" show "$conflict_sync:conflict.txt")
[[ $conflict_text == *'<<<<<<< port (main)'* \
  && $conflict_text == *"||||||| last sync (${base:0:7})"* \
  && $conflict_text == *'======='* \
  && $conflict_text == *">>>>>>> upstream Ryoku 1.1.0 (${target_conflict:0:7})"* ]] \
  || fail 'readable content conflict markers missing'
[[ $(<"$output") == *'conflict.txt'* ]] || fail 'conflict path not listed'
assert_file_at "$runner" "$conflict_sync" installation/stale.txt 'upstream stale installer'
assert_file_at "$runner" "$conflict_sync" component/CHANGELOG.md 'fork component changelog'
recovery_text=$(git -C "$runner" show "$conflict_sync:installation/recovery/keep.txt")
[[ $recovery_text == *'<<<<<<<'* && $recovery_text == *'======='* && $recovery_text == *'>>>>>>>'* ]] \
  || fail 'upstream-wins exception did not stay conflicted'
[[ $(<"$output") == *'installation/recovery/keep.txt'* ]] \
  || fail 'upstream-wins exception path not listed'
[[ $(sed -n '/^Conflicts/,$p' "$output") != *'installation/stale.txt'* ]] \
  || fail 'upstream-wins path remained conflicted'
[[ $(<"$gh_state/unstable.body") == *'Port edits this sync replaces'*'`installation/stale.txt`'* ]] \
  || fail 'dropped port edit not reported'
[[ $(<"$output") != *'component/CHANGELOG.md'* ]] \
  || fail 'ignored Markdown path remained conflicted'
conflict_body=$(<"$gh_state/unstable.body")
[[ $conflict_body == '**What to do:** 2 files need a decision'* ]] \
  || fail 'conflict pull request body has no maintainer action'
[[ $conflict_body == *'### Needs a decision: 2 files'*'#### `conflict.txt`'* ]] \
  || fail 'per-file conflict report missing'
[[ $conflict_body =~ /blob/$conflict_sync/conflict.txt#L[0-9]+-L[0-9]+ ]] \
  || fail 'conflict report has no blob line link'
[[ $conflict_body == *'feat: conflict upstream file'* ]] \
  || fail 'conflict report has no upstream commit subject'
[[ -f $gh_state/check-run.json ]] || fail 'conflict sync created no check run'
assert_eq 'Sync conflicts' "$(jq -r '.name' "$gh_state/check-run.json")" \
  'conflict check name'
assert_eq "$conflict_sync" "$(jq -r '.head_sha' "$gh_state/check-run.json")" \
  'conflict check head'
assert_eq 'action_required' "$(jq -r '.conclusion' "$gh_state/check-run.json")" \
  'conflict check conclusion'
jq -e '.output.annotations[]
  | select(.path == "conflict.txt" and .annotation_level == "failure")' \
  "$gh_state/check-run.json" >/dev/null \
  || fail 'conflict check annotation missing'

git -C "$runner" switch -q --detach "$conflict_sync"
summary="$root/marker-summary"
set +e
marker_output=$(cd "$runner" && GITHUB_STEP_SUMMARY="$summary" \
  "$markers_script" --base "$fork_conflict_base" --annotate)
marker_status=$?
set -e
assert_eq 1 "$marker_status" 'conflict marker scan status'
[[ $marker_output =~ conflict.txt:[0-9]+-[0-9]+ ]] \
  || fail 'conflict marker scan range missing'
[[ $marker_output == *'::error file=conflict.txt,'* ]] \
  || fail 'conflict marker workflow annotation missing'
[[ $(<"$summary") == *'| `conflict.txt` |'* ]] \
  || fail 'conflict marker summary missing'
git -C "$runner" switch -q main

echo '[]' >"$gh_state/statuses"
run_sync unstable --publish
if grep -q '^check_head=' "$root/outputs"; then fail 'retried a conflicted branch'; fi
rm "$gh_state/statuses"

body_cap=1800
RYOKU_SYNC_BODY_CAP=$body_cap run_sync unstable --dry-run --verbose
capped_body=$(<"$output")
capped_body=${capped_body#*PR body:$'\n'}
((${#capped_body} <= body_cap)) || fail 'pull request body exceeded configured cap'
[[ $capped_body == *'Conflict excerpts omitted'* ]] \
  || fail 'capped pull request body did not omit conflict excerpts'

# Even the path lists can overflow GitHub's limit without any excerpts.
RYOKU_SYNC_BODY_CAP=700 run_sync unstable --dry-run --verbose
compact=$(<"$output")
compact=${compact#*PR body:$'\n'}
((${#compact} <= 700)) || fail 'compact sync report exceeded its limit'
[[ $compact == *'ryoku-sync-markers'*'<!-- ryoku-sync-head: '* ]] || fail 'compact report lost recovery instructions or bot marker'

if [[ -n $conflict_body_out ]]; then
  printf '%s\n' "$conflict_body" >"$conflict_body_out"
fi

# A checked target advances through release bump commits only.
printf 'bump one\n' >"$upstream/bump-one.txt"
commit_all "$upstream" 'release: bump unstable to 1.1.1' 'github-actions[bot]'
printf 'bump two\n' >"$upstream/bump-two.txt"
commit_all "$upstream" 'release: bump unstable to 1.1.2' 'github-actions[bot]'
bot_tip=$(git -C "$upstream" rev-parse HEAD)
write_checked "$target_conflict"
run_sync unstable --dry-run
[[ $(<"$output") == *"Target: $bot_tip"* ]] || fail 'bot-only bump range did not resolve to tip'

# Any human-authored upstream commit keeps the checked target P.
printf 'human\n' >"$upstream/human.txt"
commit_all "$upstream" 'fix: human change'
run_sync unstable --dry-run
[[ $(<"$output") == *"Target: $target_conflict"* ]] || fail 'human range did not keep passed target'

# The port has no stable lane or secondary base branch.
if run_sync stable --dry-run 2>/dev/null; then
  fail 'retired stable lane was accepted'
fi

# A bot branch without an open PR is reusable after its head was merged.
current_base=$(git --git-dir="$fork_bare" rev-parse refs/heads/main)
sync_tree=$(git --git-dir="$fork_bare" show -s --format=%T "$conflict_sync")
merged_base=$(printf 'merge sync fixture\n' \
  | GIT_AUTHOR_NAME='Test Maintainer' GIT_AUTHOR_EMAIL=test@example.com \
    GIT_COMMITTER_NAME='Test Maintainer' GIT_COMMITTER_EMAIL=test@example.com \
    git --git-dir="$fork_bare" commit-tree "$sync_tree" -p "$current_base" -p "$conflict_sync")
git --git-dir="$fork_bare" update-ref refs/heads/main "$merged_base" "$current_base"
rm "$gh_state/unstable.number" "$gh_state/unstable.body"
printf 'later upstream\n' >"$upstream/later.txt"
commit_all "$upstream" 'fix: later upstream change'
later_target=$(git -C "$upstream" rev-parse HEAD)
write_checked "$later_target"
run_sync unstable --publish
merged_reuse=$(git --git-dir="$fork_bare" rev-parse refs/heads/sync/unstable)
[[ $merged_reuse != "$conflict_sync" ]] || fail 'merged bot branch was not reused'
[[ $(<"$gh_state/unstable.body") == *"<!-- ryoku-sync-head: $merged_reuse -->"* ]] \
  || fail 'updated pull request marker does not match pushed head'

# Once a maintainer commits on the marked branch, the bot leaves it alone.
protector="$root/protector"
git clone -q "$fork_bare" "$protector"
git -C "$protector" switch -q --track origin/sync/unstable
printf 'maintainer\n' >"$protector/maintainer.txt"
commit_all "$protector" 'fix(nix): resolve sync locally'
git -C "$protector" push -q origin HEAD:sync/unstable
protected_before=$(git --git-dir="$fork_bare" rev-parse refs/heads/sync/unstable)
printf 'latest upstream\n' >"$upstream/latest.txt"
commit_all "$upstream" 'fix: latest upstream change'
write_checked "$(git -C "$upstream" rev-parse HEAD)"
run_sync unstable --publish
protected_after=$(git --git-dir="$fork_bare" rev-parse refs/heads/sync/unstable)
assert_eq "$protected_before" "$protected_after" 'maintainer-owned sync branch was rewritten'
[[ $(<"$output") == *'has a maintainer commit'* ]] || fail 'protected branch notice missing'
[[ $(<"$gh_state/unstable.body") == *'Newer Ryoku waiting: '* ]] || fail 'waiting note missing from PR body'
log_size=$(wc -l <"$gh_log")
run_sync unstable --publish
if tail -n "+$((log_size + 1))" "$gh_log" | grep -q 'PATCH'; then fail 'repeated the same PR update'; fi
[[ $(grep -c 'Newer Ryoku waiting: ' "$gh_state/unstable.body") == 1 ]] || fail 'waiting note repeated'
[[ $(<"$gh_state/unstable.body") == *"<!-- ryoku-sync-head: "* ]] || fail 'waiting note dropped the head marker'

# A closed PR is not permission to erase unmerged maintainer work.
rm "$gh_state/unstable.number" "$gh_state/unstable.body"
run_sync unstable --publish
assert_eq "$protected_before" "$(git --git-dir="$fork_bare" rev-parse refs/heads/sync/unstable)" 'overwrote unpublished maintainer work'

# A squash merge does not put the PR head in main's ancestry. The merged PR
# must identify this exact head, the destination and the source branch.
jq -n --arg sha "$protected_before" '[{merged_at:"2026-01-01T00:00:00Z",base:{ref:"main"},head:{sha:$sha,ref:"sync/unstable",repo:{full_name:"Ryoku-dev/Ryoku-on-NixOS"}}}]' >"$gh_state/merged"
run_sync unstable --publish
[[ $(git --git-dir="$fork_bare" rev-parse refs/heads/sync/unstable) != "$protected_before" ]] || fail 'squash merge left sync blocked'

# A target whose last trailer is not Note: (Signed-off-by, git-subtree-split)
# still syncs, and Note: trailers before it are still collected.
printf 'trailer\n' >"$upstream/trailer.txt"
git -C "$upstream" add trailer.txt
git -C "$upstream" commit -q -m 'fix: trailer change' \
  -m $'Note: Fixed: a visible thing\nSigned-off-by: Test Maintainer <test@example.com>'
trailer_target=$(git -C "$upstream" rev-parse HEAD)
write_checked "$trailer_target"
run_sync unstable --dry-run --verbose || fail 'sync stopped on a commit whose last trailer is not Note:'
[[ $(<"$output") == *"Target: $trailer_target"* ]] || fail 'trailer commit was not the target'
[[ $(<"$output") == *'Fixed: a visible thing'* ]] || fail 'Note: trailer was not collected'

# First-party apps upstream under a top-level apps/ never enter the port, but
# ryoku/apps/ (the shipped config apps) still syncs. Upstream imports apps with
# a no-squash subtree add, so the rule must also hold across that merge.
mkdir -p "$upstream/apps/plain" "$upstream/ryoku/apps/plain"
printf 'upstream-only app\n' >"$upstream/apps/plain/file.txt"
printf 'shipped config app\n' >"$upstream/ryoku/apps/plain/file.txt"
commit_all "$upstream" 'feat: add an app and a config app'
write_checked "$(git -C "$upstream" rev-parse HEAD)"
run_sync unstable --dry-run
apps_sync=$(sed -n 's/^Commit: //p' "$output")
[[ -n $apps_sync ]] || fail 'apps dry run printed no commit'
assert_absent_at "$runner" "$apps_sync" apps/plain/file.txt
assert_file_at "$runner" "$apps_sync" ryoku/apps/plain/file.txt 'shipped config app'

app_repo="$root/app"
git init -q -b unstable-dev "$app_repo"
mkdir -p "$app_repo/.github/workflows"
printf 'app source\n' >"$app_repo/main.go"
printf 'app release\n' >"$app_repo/.github/workflows/release.yml"
commit_all "$app_repo" 'feat: app history'
GIT_AUTHOR_NAME='Test Maintainer' GIT_AUTHOR_EMAIL=test@example.com \
  GIT_COMMITTER_NAME='Test Maintainer' GIT_COMMITTER_EMAIL=test@example.com \
  git -C "$upstream" subtree add -q --prefix=apps/imported "$app_repo" unstable-dev \
    >/dev/null 2>&1 || fail 'git subtree add failed'
subtree_merge=$(git -C "$upstream" rev-parse HEAD)
git -C "$upstream" rev-parse -q --verify "$subtree_merge^2" >/dev/null \
  || fail 'subtree add did not make a merge'
write_checked "$subtree_merge"
run_sync unstable --dry-run
apps_sync=$(sed -n 's/^Commit: //p' "$output")
[[ $(<"$output") == *"Target: $subtree_merge"* ]] || fail 'subtree merge was not the target'
assert_absent_at "$runner" "$apps_sync" apps/imported/main.go
assert_absent_at "$runner" "$apps_sync" apps/imported/.github/workflows/release.yml
assert_absent_at "$runner" "$apps_sync" apps/plain/file.txt
assert_file_at "$runner" "$apps_sync" ryoku/apps/plain/file.txt 'shipped config app'
[[ -z $(git -C "$runner" ls-tree -r --name-only "$apps_sync" -- apps) ]] \
  || fail 'top-level apps/ reached the sync tree'

echo '{"a":"rival","b":"base"}' >"$upstream/$catalog"
commit_all "$upstream" 'feat: competing translation'
run_sync unstable --dry-run --rev "$(git -C "$upstream" rev-parse HEAD)"
grep -Fxq "  $catalog" "$output" || fail 'same-key catalog conflict hidden'

printf 'ok: ryoku sync reporting, merge rules, lane targets and branch protection\n'

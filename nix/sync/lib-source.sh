#!/usr/bin/env bash
# Shared source fallback for ryoku-sync. Pin-only updates bypass the merge.
# ryoku-sync sources this file and assigns the globals it reads.
# shellcheck disable=SC2154

# The same parent directories are queried for many additions in a sync.
declare -A path_cache=()
path_exists() {
  local tree=$1 path=$2
  local key="$tree:$path"
  if [[ ! -v path_cache[$key] ]]; then
    if git cat-file -e "$key" 2>/dev/null; then path_cache[$key]=yes; else path_cache[$key]=no; fi
  fi
  [[ ${path_cache[$key]} == yes ]]
}

is_fork_owned() {
  local path=$1 owned
  for owned in "${FORK_OWNED_PATHS[@]}"; do
    if [[ $path == "$owned" || $path == "$owned/"* ]]; then
      return 0
    fi
  done
  return 1
}
# Rules files read like .gitignore: "dir/" covers everything below it, a rule
# without "/" matches the file name, any other rule the whole path. Rules are
# shell globs, "!" re-includes, and the last matching rule wins.
rules_from() {
  local rule
  while IFS= read -r rule || [[ -n $rule ]]; do
    rule=${rule%$'\r'}
    rule=${rule#"${rule%%[![:space:]]*}"}
    rule=${rule%"${rule##*[![:space:]]}"}
    [[ -n $rule && $rule != \#* ]] || continue
    printf '%s\n' "$rule"
  done <"$1"
}

path_matches() {
  local path=$1 rule include result=1
  shift
  for rule in "$@"; do
    include=1
    if [[ $rule == '!'* ]]; then
      include=0
      rule=${rule#!}
    fi
    if [[ $rule == */ ]]; then
      [[ $path == "${rule%/}" || $path == "${rule%/}/"* ]] || continue
    elif [[ $rule != */* ]]; then
      # shellcheck disable=SC2053 # rules are globs
      [[ ${path##*/} == $rule ]] || continue
    else
      # shellcheck disable=SC2053 # rules are globs
      [[ $path == $rule ]] || continue
    fi
    result=$((1 - include))
  done
  return "$result"
}

mapfile -t upstream_wins_rules < <(rules_from "$upstream_wins_file")
mapfile -t ignore_rules < <(rules_from "$ignore_file")
mapfile -t conflict_rules < <(rules_from "$conflict_rules_file")

is_upstream_wins() {
  path_matches "$1" "${upstream_wins_rules[@]}"
}

# Upstream changes to these never enter a sync: the port keeps its copy.
is_ignored() {
  path_matches "$1" "${ignore_rules[@]}"
}
declare -A STALE_COPY_SET=()
stale_copies=()

collect_stale_copies() {
  local base=$1 ours_tree=$2 path blob mode metadata history_path
  local old_blob new_blob candidate offset
  local -a candidate_paths=() chunk
  local -A candidate_blobs=() seen=()

  # One raw diff gives us both existence and blob IDs. Added files have no
  # upstream base and deleted files must stay deleted. Never infer renames.
  git diff-tree --raw -r -z --no-commit-id --no-abbrev --no-renames \
    --diff-filter=MT "$base" "$ours_tree" >"$tmp_dir/port-edits"
  while IFS= read -r -d '' metadata && IFS= read -r -d '' path; do
    read -r _ mode _ blob _ <<<"$metadata"
    [[ $mode != 160000 ]] || continue
    is_fork_owned "$path" && continue
    is_ignored "$path" && continue
    candidate_paths+=("$path")
    candidate_blobs["$path"]=$blob
  done <"$tmp_dir/port-edits"

  for ((offset = 0; offset < ${#candidate_paths[@]}; offset += 128)); do
    chunk=("${candidate_paths[@]:offset:128}")
    while IFS= read -r -d '' metadata && IFS= read -r -d '' history_path; do
      metadata=${metadata#:}
      read -r _ _ old_blob new_blob _ <<<"$metadata"
      candidate=${candidate_blobs["$history_path"]-}
      [[ -n $candidate ]] || continue
      if [[ $candidate == "$old_blob" || $candidate == "$new_blob" ]]; then
        seen["$history_path"]=1
      fi
    done < <(git --literal-pathspecs log --raw -z --no-abbrev --no-renames --format= \
      "$base" -- "${chunk[@]}")
  done

  STALE_COPY_SET=()
  stale_copies=()
  for path in "${candidate_paths[@]}"; do
    [[ -n ${seen["$path"]-} ]] || continue
    STALE_COPY_SET["$path"]=1
    stale_copies+=("$path")
  done
}

under_removed_directory() {
  local path=$1 base=$2 ours=$3 prefix="" component depth=0
  local directory=${path%/*}
  [[ $directory != "$path" ]] || return 1
  IFS='/' read -r -a components <<<"$directory"
  for component in "${components[@]}"; do
    ((depth += 1))
    ((depth <= 2)) || break
    if [[ -z $prefix ]]; then
      prefix=$component
    else
      prefix="$prefix/$component"
    fi
    if path_exists "$base" "$prefix" && ! path_exists "$ours" "$prefix"; then
      return 0
    fi
  done
  return 1
}

# True when the directory holding path existed at base and upstream dropped it.
upstream_removed_directory() {
  local path=$1 base=$2 upstream_tree=$3 directory=${1%/*}
  [[ $directory != "$path" ]] || return 1
  path_exists "$base" "$directory" && ! path_exists "$upstream_tree" "$directory"
}

remove_index_paths() {
  local index=$1
  shift
  GIT_INDEX_FILE=$index git --literal-pathspecs rm -r -q -f --cached --ignore-unmatch -- "$@"
}

restore_index_paths() {
  local index=$1 source=$2
  shift 2
  git --literal-pathspecs ls-tree -r -z "$source" -- "$@" \
    | GIT_INDEX_FILE=$index git update-index -z --index-info
}

set_index_file() {
  local index=$1 source=$2 path=$3
  remove_index_paths "$index" "$path"
  restore_index_paths "$index" "$source" "$path"
}

# Only resolve content conflicts between three regular non-executable files.
merge_catalog() {
  local path=$1 ref blob
  for ref in "$merge_base" "$ours" "$target"; do
    [[ $(git ls-tree "$ref" -- "$path") == '100644 blob '* ]] || return 1
  done
  python3 "$script_dir/merge-catalog.py" "$merge_base:$path" "$ours:$path" "$target:$path" \
    >"$tmp_dir/catalog" || return 1
  blob=$(git hash-object -w "$tmp_dir/catalog") || return 1
  GIT_INDEX_FILE=$index git update-index --add --cacheinfo "100644,$blob,$path"
}

# Settle a conflict with upstream's side of the clashing lines. Every other port
# edit in the file stays. A file that cannot be merged as text follows upstream.
take_upstream_lines() {
  local path=$1 ref mode blob
  if ! path_exists "$target" "$path"; then
    remove_index_paths "$index" "$path"
    return
  fi
  for ref in "$ours" "$target"; do
    [[ $(git ls-tree "$ref" -- "$path") == 100* ]] || return 1
  done
  read -r mode _ < <(git ls-tree "$target" -- "$path")
  : >"$tmp_dir/settle-base"
  if path_exists "$merge_base" "$path"; then
    git cat-file blob "$merge_base:$path" >"$tmp_dir/settle-base"
  fi
  git cat-file blob "$ours:$path" >"$tmp_dir/settle"
  git cat-file blob "$target:$path" >"$tmp_dir/settle-upstream"
  if git merge-file -q --theirs "$tmp_dir/settle" "$tmp_dir/settle-base" "$tmp_dir/settle-upstream" 2>/dev/null; then
    blob=$(git hash-object -w "$tmp_dir/settle")
    remove_index_paths "$index" "$path"
    GIT_INDEX_FILE=$index git update-index --add --cacheinfo "$mode,$blob,$path"
  else
    set_index_file "$index" "$target" "$path"
  fi
}

# Populate the temporary index and the conflict/settled/ignored/stale/replaced report arrays.
merge_shared_sources() {
  local merge_output merge_status merged_tree path
  local -a merge_records initial_conflicts omitted=() batch
  local offset
  merge_output="$tmp_dir/merge-output"
  set +e
  git merge-tree --write-tree --merge-base="$merge_base" --name-only --no-messages -z \
    "$ours" "$target" >"$merge_output"
  merge_status=$?
  set -e
  ((merge_status <= 1)) || die "git merge-tree failed"
  mapfile -d '' -t merge_records <"$merge_output"
  ((${#merge_records[@]} >= 1)) || die "git merge-tree produced no tree"
  merged_tree=${merge_records[0]}
  initial_conflicts=("${merge_records[@]:1}")
  collect_stale_copies "$merge_base" "$ours"

  GIT_INDEX_FILE=$index git read-tree "$merged_tree"
  remove_index_paths "$index" "${FORK_OWNED_PATHS[@]}"
  restore_index_paths "$index" "$ours" "${FORK_OWNED_PATHS[@]}"
  for path in "${stale_copies[@]}"; do
    set_index_file "$index" "$target" "$path"
  done

  conflicts=() settled_conflicts=()
  for path in "${initial_conflicts[@]}"; do
    if is_fork_owned "$path" || is_ignored "$path"; then
      continue
    fi
    if [[ -n ${STALE_COPY_SET["$path"]-} ]]; then
      continue
    fi
    if ! path_exists "$ours" "$path" && path_exists "$merge_base" "$path"; then
      remove_index_paths "$index" "$path"
      continue
    fi
    if is_upstream_wins "$path"; then
      set_index_file "$index" "$target" "$path"
      continue
    fi

    if ! path_exists "$merge_base" "$path" && path_exists "$target" "$path" \
      && under_removed_directory "$path" "$merge_base" "$ours"; then
      remove_index_paths "$index" "$path"
      continue
    fi
    if [[ $path =~ ^ryoku/i18n/catalog/[a-z]{2,3}(_[A-Z]{2})?\.json$ ]] && merge_catalog "$path"; then
      merged_catalogs+=("${path##*/}")
      continue
    fi
    if path_matches "$path" "${conflict_rules[@]}" && take_upstream_lines "$path"; then
      settled_conflicts+=("$path")
      continue
    fi
    conflicts+=("$path")
  done

  while IFS= read -r -d '' path; do
    is_fork_owned "$path" && continue
    if under_removed_directory "$path" "$merge_base" "$ours"; then
      omitted+=("$path")
    fi
  done < <(git diff-tree --no-commit-id --name-only --diff-filter=A -r -z "$merge_base" "$target")
  for ((offset = 0; offset < ${#omitted[@]}; offset += 128)); do
    remove_index_paths "$index" "${omitted[@]:offset:128}"
  done
  replaced_edits=()
  while IFS= read -r -d '' path; do
    is_fork_owned "$path" && continue
    is_ignored "$path" && continue
    if is_upstream_wins "$path" && path_exists "$merge_base" "$path" \
      && path_exists "$ours" "$path"; then
      # Taking upstream's copy discards the port's edit, so the report names it.
      if [[ -z ${STALE_COPY_SET["$path"]-} && $(git rev-parse "$ours:$path") != \
        "$(git rev-parse -q --verify "$target:$path" || true)" ]]; then
        replaced_edits+=("$path")
      fi
      set_index_file "$index" "$target" "$path"
    fi
  done < <(git diff-tree --no-commit-id --name-only -r -z "$merge_base" "$ours")
  # Paths in nix/sync/ignore keep the port's copy. Only a directory upstream
  # removed takes its ignored files with it, so a retired component leaves no
  # orphan docs behind.
  ignored_paths=()
  while IFS= read -r -d '' path; do
    is_fork_owned "$path" && continue
    is_ignored "$path" || continue
    if ! path_exists "$target" "$path" \
      && upstream_removed_directory "$path" "$merge_base" "$target"; then
      remove_index_paths "$index" "$path"
      continue
    fi
    ignored_paths+=("$path")
  done < <(git diff-tree --no-commit-id --name-only -r -z "$merge_base" "$target")
  # ls-tree emits only existing entries, so new ignored files stay removed.
  for ((offset = 0; offset < ${#ignored_paths[@]}; offset += 128)); do
    batch=("${ignored_paths[@]:offset:128}")
    remove_index_paths "$index" "${batch[@]}"
    restore_index_paths "$index" "$ours" "${batch[@]}"
  done
}

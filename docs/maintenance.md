# Maintaining the NixOS port

Ryoku on NixOS tracks the Ryoku desktop closely while replacing the parts that
are specific to Arch Linux with Nix-native equivalents.

The important distinction is ownership. This repository does not need a second
copy of every desktop feature just because the host distribution is different.
It needs a clear platform boundary and a repeatable way to review upstream
changes.

## Source boundaries

The repository has three practical ownership classes.

| Area | Owner | Rule |
| --- | --- | --- |
| `ryoku/` | Shared Ryoku desktop | Keep behavior aligned with upstream unless the host platform genuinely changes it |
| `nix/` | NixOS port | Package ownership, NixOS modules, installer integration, system bridges and Nix-specific compatibility |
| `installation/`, `system/`, `release/` | Upstream Arch reference | Useful for parity work, but not the NixOS implementation |

A NixOS fix should not be buried in shared desktop code if the same behavior can
be expressed at the package/module boundary. Conversely, a real desktop bug
should not be hidden behind a Nix-only workaround when upstream has the same
problem.

## Upstream sync workflow

When upstream Ryoku moves:

1. Identify the upstream commit/range and the user-visible changes it contains.
2. Classify each change as shared desktop behavior, Arch-only integration or a
   cross-platform bug fix.
3. Bring shared desktop changes across with the smallest practical divergence.
4. Replace Arch package/service/filesystem assumptions with Nix-native
   equivalents under `nix/`.
5. Build the narrowest affected Nix outputs first.
6. Run the relevant unit/parser/lint checks.
7. Test user-visible runtime behavior on NixOS.
8. If a bug is also present upstream and the fix is portable, send the fix
   upstream rather than maintaining two independent patches.

The goal is not zero divergence. The goal is deliberate divergence with a clear
reason.

### The `dev` and `main` branches

Users follow `main`, so `main` must only hold commits that are already in the
binary cache. Push and merge to `dev`. The **Nix binary cache** workflow then
builds and uploads the default system and the optional apps, runs the NixOS
checks, and fast-forwards `main` to that commit. A push during a run waits for
it to finish. A failed run leaves `main` where it was, and a rerun continues
from what was uploaded.

Do not push to `main`. If it happens, those users may compile, and the next
`dev` run merges `main` back into `dev` before it moves `main` again. Pull
requests opened against `main` are pointed at `dev` automatically.

If GitHub refuses to let the workflow move `main`, which can happen when the
commit changes `.github/workflows/`, the job fails and prints the `git push`
command that finishes the move.

Cachix removes old uploads when the cache is over its storage limit. If users
compile a commit that did reach `main` this way, check that limit first.

To run the sync manually, open **Actions → Sync Ryoku → Run workflow** on a
branch containing the workflow, then set **Branch to sync into** to the target
branch. The workflow opens or updates a `sync/unstable` pull request for `dev`;
other targets get a separate `sync/unstable-<branch>` pull request, with `/`
replaced by `-` in the sync branch name. The scheduled run continues to target
`dev`. The sync selects the newest upstream `unstable-dev` commit whose Testing
gate has passed. If only automated release bumps follow that commit, it takes
the tip. See [local sync commands](nixos.md#syncing-with-ryoku).

The schedule asks for a run every 20 minutes, but GitHub delays or drops many of
them, so gaps of several hours are normal. Merging a sync, or changing anything
in `nix/sync/`, also starts a run. Scheduled and merge-triggered runs compare
the upstream tip with the marker on `dev` before checking out history or
installing Nix. This is a skip-only optimization: it never selects a new
revision. Only clean, published heads enter the check queue. A poll with no work
cannot cancel a build, and different targets have separate queues.

Upstream often passes its gate several times during one of our check runs. An
automatic run lets a running check finish and picks up the newer commit later.
**Run workflow** replaces it immediately.

GitHub holds `pull_request` workflows on bot commits for approval. There is no
need to approve them. **Sync Ryoku** runs the Nix checks and calls ShellCheck,
the shell unit tests, Go unit tests, IPC parity, QML lint and the delivery check
on the exact sync commit. The one `ryoku-sync/checks` status covers them all and
names the jobs that failed. To add a source test, give its workflow a
`workflow_call` trigger with a `ref` input, call it from `sync-ryoku.yml`, list
it in the `report` job and in `nix/tests/test-ci-check-coverage.py`.

### Automatic merging

Set the repository variable `RYOKU_SYNC_AUTO_MERGE` to `true` under **Settings >
Secrets and variables > Actions > Variables** to let the bot merge its own syncs
into `dev`. It merges only when every check passed, there are no conflicts, no
port edit was altered or dropped, none was settled with upstream's lines, and `dev` has not moved since the checks
started. Anything else stays open and the run summary says why. Merging then
starts the binary cache workflow, which moves `main` when it succeeds. Convert the pull request
to a draft to hold one sync back. Delete the variable to turn it off.

This ships updates to everyone on `main` with no one having run the desktop.
CI cannot prove runtime behavior such as suspend, displays or audio.

### Diagnosing a blocked sync

- **Failed or interrupted checks:** the next poll requeues a clean bot commit
  once if its status is missing, failed, interrupted, or pending for more than
  150 minutes (checks time out after 120). After two recorded starts it stops
  retrying, so a second failure is a real one and needs investigation. No retry rewrites the PR branch. This recovery needs the
  `Ryoku-Conflicts: 0` trailer written by the new workflow.
- **Maintainer edits:** the bot respects the head recorded in the PR, preserves
  unmerged work even if the PR closes, and recognizes a squash merge by its
  exact PR head and destination. A failed ownership lookup stops publication.
- **Unexpected lock changes:** `nix/sync/check-lock.py` compares inputs by their
  logical paths, not generated node IDs. A change reachable independently of
  Hyperion must be reviewed separately. Do not refresh the whole lock to fix it.
- **Patch failure:** run `nix/sync/ryoku-sync --preflight` on the PR branch.
  The `ryoku-patch-check-<component>` log names the failing patch. Check for an
  upstream equivalent before refreshing it. Preflight uses the actual source,
  prePatch and ordered patches; postPatch substitutions and runtime behavior
  still require the full checks and desktop testing.
- **Source conflicts:** resolve the marked paths on the PR branch. Merge policy
  lives in `nix/sync/lib-source.sh`, `ignore`, `upstream-wins` and
  `upstream-on-conflict`. A pin-only
  update is not safe for arbitrary source changes: native packages use the
  checkout, as do the mobile Hub, local CLI additions and desktop overlays.

A preview prints a local commit ID for inspection (`git show --stat <id>`).
It does not create a branch. Add `--preflight` to test that candidate, or
`--verbose` for the full proposed PR. The bot always prepares the report for
publication, and sorts the port's edits to changed shared files into four
groups:

- **Review first:** the merge altered the port's edit, or Git cannot show it as
  text. Read these.
- **Conflicts settled with upstream's lines:** both sides changed the same lines
  in a test or in a copy that is not shipped, listed in
  `nix/sync/upstream-on-conflict`. The sync takes upstream's lines there and
  keeps the port's other edits. The checks still run. When `flake.nix` starts
  copying such a file into the desktop, add a `!path` rule; the sync test fails
  until you do.
- **Port edits this sync replaces:** the path is in `nix/sync/upstream-wins`, so
  the edit is dropped. Add a `!path` rule there to keep it.
- **Keep the port's edits unchanged:** the same lines are added and removed on
  top of the new upstream file. Upstream may still have changed code around
  them, which is what the tests are for.

Also check upstream edits to port-owned files and review runtime-sensitive
changes even if imported verbatim.

The standalone Oni page, schema, guidance and their tests are port-owned as a
unit, and so is the credits page with its music. Upstream changes to those paths
appear in the PR for review. For content
conflicts in locale catalogs such as `ryoku/i18n/catalog/en.json` or `pt_BR.json`,
the sync compares flat string entries against the last upstream revision.
Independent changes and identical edits merge. Competing edits (including edit
versus deletion), duplicate keys and unsupported formats need review.
Nested override files and unrelated JSON use normal Git merge rules.

Run `bash nix/tests/test-ryoku-sync.sh` after changing sync behavior. It uses
local Git repositories and substitutes for GitHub and Nix locking. Run the real
preflight separately; it requires Nix and access to the pinned inputs.

## Ryoku app updates

**Update Ryoku apps** runs daily and on demand. It moves Ryoni, Ryotunes,
Ryoport, RyoManager, Hikari, RyoFiles and the Ryostore app to their newest
releases, builds each one that changed, and opens or refreshes one PR for them.
Review and merge it.

Each app stands alone. One that fails twice keeps its old version and the PR
carries the rest. The run then ends red, and both the PR and the run summary
say which app was held back and why. The next run tries it again.

To refresh apps on your own machine, with `gh` signed in:

```bash
python3 nix/scripts/update-apps.py            # all seven
python3 nix/scripts/update-apps.py ryofiles   # only the ones you name
```

## Compositor updates

**Update compositors** runs every Monday and on demand, and opens one PR.

- **niri and Hyprland** come from the `ryokuPackagesNixpkgs` pin, which also
  supplies Qt and Quickshell. It moves to the newest `nixos-unstable` only when
  that has a newer niri or Hyprland. The onboarding flake in `nix/bootstrap`
  moves with it.
- **Umbriel** and its portal move to the newest full release.
- **Ryoku's own files for all three** come from the synced upstream commit, so
  every Ryoku sync updates them.

Each source is built, then has to pass `nix/sync/run-checks`. One that fails
keeps its old pin and the run ends red with the reason. That includes the niri
patch in `nix/patches` no longer applying: check whether niri merged the fix, and
drop the patch if so. CI cannot log in to a session, so try the compositors you
use before merging.

```bash
python3 nix/scripts/update-apps.py nixpkgs umbriel
```

## NixOS-specific seams

Examples of work that belongs to the port include:

- package ownership and immutable store paths;
- Home Manager and materialized config ownership;
- NixOS services, portals and systemd integration;
- installer edits to an existing flake;
- NixOS generations, update channels and rollback;
- host/runtime bridges where an upstream component expects an Arch-specific
  command, path or package manager;
- ABI pinning for compositor/plugin combinations that must move together.

Keep these seams narrow enough that an upstream sync does not require
reimplementing the desktop.

## Validation ladder

Use the smallest useful check while developing, then widen validation before a
release.

### 1. Static and focused checks

Examples:

```bash
bash -n path/to/script
qmllint path/to/file.qml
python3 nix/tests/test-ryoku-install-edit.py
```

The repository also carries focused CI for shell, QML, Go, installer and
integration behavior. The NixOS port owns `.github/` and `.githooks/`.
Keep shared desktop tests that cover shipped code. Use Nix checks for package
delivery, installer and boot behavior. Upstream image builders, package
publishers and release-branch gates belong in the upstream repository.

### 2. Nix evaluation and package builds

The root flake is the canonical Nix interface:

```bash
nix flake check
```

For iterative work, build the affected output directly instead of rebuilding the
entire desktop after every edit.

### 3. Runtime verification

Runtime evidence matters for changes that CI cannot prove, especially:

- compositor/window-manager behavior;
- multi-monitor and display configuration;
- GPU and suspend/resume behavior;
- audio/Bluetooth integration;
- portals and desktop-session startup;
- installer/update/rollback flows.

Record what was tested in the pull request. "Builds successfully" and "works on
a running system" are different claims.

## Publishing an offline ISO

Anyone with write access to this repository can put a new offline ISO on
iso.ryoku.dev:

1. Push the change to `dev` and wait for CI to move `main` to it.
2. Open Actions, choose **NixOS ISO**, then **Run workflow** with branch `main`
   and variant `offline`. From a terminal:
   `gh workflow run nix-iso.yml -R Ryoku-dev/Ryoku-on-NixOS --ref main -f variant=offline`
3. Wait for a green run. It keeps the ISO as an artifact named
   `ryoku-nixos-offline-<commit>`.

Nothing else is needed. `publish-nixos-iso.yml` in Ryoku-dev/ryoku looks for a
new offline ISO several times a day, signs it with the release key and uploads
it. <https://iso.ryoku.dev/stable/latest-nixos.json> then names the new commit,
and ryoku.dev offers that ISO. Runs from another branch are never published.
A Ryoku-dev/ryoku maintainer can start the upload at once with
`gh workflow run publish-nixos-iso.yml -R Ryoku-dev/ryoku`.

## Pull-request evidence

A useful pull request should answer four questions without making the reviewer
reverse-engineer the patch:

1. Why was this change needed?
2. Which ownership boundary does it touch?
3. How was it verified?
4. Does the same issue or change belong upstream too?

That context is more valuable than a long generated-looking summary.

## Tool-assisted development

Editors, linters, code generators and code-assistance tools are all just tools.
The project does not use them as evidence that a patch is correct.

The person submitting a change is responsible for understanding it, keeping the
diff focused, removing placeholder/chat residue, and providing real validation.
There is no project-specific ban on code-assistance tools or their attribution;
review quality is based on the patch and its evidence.

## Release discipline

Prefer one logical change per commit. Current commits use conventional subjects
such as:

```text
fix(installer): preserve imported multi-host flakes
feat(hub): expose NixOS update channels
docs: explain compositor ownership
release: bump stable channel to 0.63.3-beta.19
```

Legacy impact prefixes such as `[ryoku]` remain accepted while history converges
on the simpler format.

For user-visible changes, keep the existing `Note: New|Fixed|Removed: ...`
release trailer so release automation can harvest the plain-language result.

# Ryoku on NixOS

Ryoku on NixOS is the NixOS implementation of the Ryoku desktop.

The desktop experience is shared with Ryoku on Arch: Hyprland or niri, the
Ryoku shell, Hub, Ryostore, theming, launcher, lockscreen, media surfaces and
the wider Ryoku UI all remain Ryoku. The difference is how the operating system
underneath is managed.

On NixOS, Ryoku uses Nix packages, NixOS modules and normal NixOS generations
instead of Pacman, the AUR, mkinitcpio or an Arch-specific boot stack.

## Oni Helper

Ryoku starts the standalone selection assistant by default. No Ryoni install
or setup script is needed. On first login it asks the Hub to register
**Super + Alt + Space** (toggle) and **Super + Shift + O** (open) without
replacing occupied shortcuts. Press **Esc** to dismiss. Check with
`oni-helper shortcuts status` or run `oni-helper shortcuts repair` to retry.
Set `programs.ryoku.oniHelper.enable = false;` to opt out of the system
package and startup. Existing user-installed units and shortcuts are separate.

For answers without Ryoni, configure a running OpenAI-compatible model in
`~/.config/oni-helper/model.env` (mode `0600`) and restart `oni-helper.service`
with `systemctl --user restart oni-helper.service`. For example:

```ini
ONI_HELPER_MODEL=my-model
ONI_HELPER_BASE_URL=http://127.0.0.1:11434/v1
```

Use the actual model ID and server address. The model picker and Ember, Pi
and OMP integrations use the optional Ryoni engine. An explicit model chosen
there takes precedence over the standalone endpoint. Browser integration is
opt-in under **Ryoku Hub → Apps → Oni Helper**. For Helium, enable Developer
mode on the extensions page and choose **Load unpacked** with the copied
folder. For Zen, approve the signed `.xpi` when prompted. Firefox, Zen and
LibreWolf share native messaging registration, but each needs the add-on.
Sandboxed browser packages may restrict access to the native host.

## Optional applications

All system-wide apps are opt-in, including on fresh ISO installs:

```nix
programs.ryoku = {
  enable = true;
  apps = {
    ryomanager.enable = false;
    ryoni.enable = false;
    ryotunes.enable = false;
    ryoport.enable = false;
    ryofiles.enable = false;
    hikari.enable = false;
  };
};
```

Use **Ryoku Hub → Apps → Ryoku apps** or edit these flags manually. In the Hub,
choose any combination and press **Save** to authenticate and rebuild once.
**Discard** drops pending changes without touching disk. **Sync** replaces the
switches (including unsaved choices) with the settings evaluated from `/etc/nixos`.
It does not rebuild or change files. Saves run outside the desktop session so a
shell restart cannot interrupt the rebuild. The Hub asks Nix which
modules under `/etc/nixos` define the active host's options. It edits literal
switches in place, adding missing ones to an existing apps module or the module
that enables Ryoku. A shared module also affects other hosts importing it.
Edit computed or ambiguous definitions manually instead.

Enabled apps come from the same
Ryoku flake revision as the desktop, so `ryoku update` and system rollbacks
cover them too. No separate Ryostore install is needed. Enabling Ryoport does
not grant VM permissions or configure GPU passthrough.

**Migrating from a user profile:** After a successful rebuild, Save also removes
`ryoport`, `ryomanager`, `ryoni` and `ryotunes` from your Nix profile, even if
you changed only one switch. Enable any apps you want to keep system-wide.
If only profile copies need removal, Save does that without a rebuild. Other
users' profiles and application data are untouched. Login and manual rebuilds
do not perform this cleanup.

## Requirements

Ryoku on NixOS currently targets:

- `x86_64-linux`
- an existing flake-based NixOS installation
- Hyprland or niri on Wayland
- a reasonably recent NixOS package set

The installer integrates Ryoku into the system you already have. It does **not**
repartition disks, replace the bootloader, choose a kernel, or take ownership of
the host's graphics-driver configuration.

## Recommended installation

Run the installer as your normal user:

```bash
nix run github:Ryoku-dev/Ryoku-on-NixOS/main#install
```

The installer requests elevated privileges only when it needs to write system
configuration or build/switch the NixOS generation.

For a preview first:

```bash
nix run github:Ryoku-dev/Ryoku-on-NixOS/main#install -- \
```

A dry run prints the proposed `flake.nix` changes and generated `ryoku.nix`
without modifying the system.

The live ISO can install next to Windows in unallocated space, use partitions
you choose, or erase the whole disk. See the
[partitioning guide](../nix/iso/README.md#partitioning) for the requirements.

The ISO and existing-system installers set Nix build parallelism automatically.
They read the available logical CPUs and available RAM at startup, reserve
1 GiB for the session, and budget about 2 GiB per compiler worker. Smaller
machines build one package at a time. For example, with 6 GiB available and
eight logical CPUs, the installer requests one job with two cores. The build
plan appears in the backend output and applies only to the installation.

### Installer logs

Both interactive installers show live backend output. The result screen gives
the full log path. The CLI prints that path to stderr. Each installation or
dry run gets a separate, owner-readable log under
`$XDG_STATE_HOME/ryoku/installer/` (normally `~/.local/state/ryoku/installer/`).
If that directory is unavailable, the installer uses the temporary directory.

The log includes timestamps, build limits, backend stages, command output and
the outcome. It can include configuration diffs and local paths. On the live
ISO, copy the log to persistent storage before rebooting if you need it later.

### Custom flake path or host

The installer defaults to `/etc/nixos` and automatically selects the current
host when it can.

For another flake location or a multi-host configuration:

```bash
nix run github:Ryoku-dev/Ryoku-on-NixOS/main#install -- \
  --flake /path/to/nixos#hostname
```

Useful installer options:

```text
--flake PATH[#HOST]   NixOS flake to configure
--source REF          Ryoku flake reference
--compositor NAME     Initial compositor: hyprland or niri
--browser NAME        Browser: chromium or firefox
--dry-run             Show proposed changes without writing them
-y, --yes             Skip confirmation
-h, --help            Show help
```

## What the installer changes

The installer adds Ryoku as a flake input, imports the Ryoku NixOS module, and
creates an installer-managed `ryoku.nix` containing:

```nix
{ ... }:

{
  programs.ryoku = {
    enable = true;
    defaultCompositor = "hyprland";
    browser = "chromium";
  };
}
```

Before changing the live configuration it stores backups under:

```text
/var/backups/ryoku-nixos/
```

It then:

1. updates the flake lock,
2. builds the new NixOS generation,
3. switches only after the build succeeds,
4. materializes the user-facing Ryoku configuration.

If locking, building, or switching fails, the installer restores the backed-up
configuration files.

## Manual flake integration

The installer is the recommended route, but Ryoku can also be added manually.

Add the NixOS port as an input:

```nix
{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

    ryoku = {
      url = "github:Ryoku-dev/Ryoku-on-NixOS";
    };
  };
}
```

Ryoku keeps its own runtime package set pinned independently from the host.
Do not override that package pin: host `nixpkgs` updates must not change
Ryoku's fixed-output dependency derivations.

Then import the module in the target NixOS configuration:

```nix
{
  outputs = { nixpkgs, ryoku, ... }: {
    nixosConfigurations.my-host = nixpkgs.lib.nixosSystem {
      system = "x86_64-linux";

      modules = [
        ryoku.nixosModules.default

        {
          programs.ryoku.enable = true;
        }
      ];
    };
  };
}
```

Replace `my-host` with the host name used by your own flake.

Build and switch normally:

```bash
sudo nixos-rebuild switch --flake .#my-host
```

For a manual integration, the packaged materializer is also exposed as:

```bash
nix run github:Ryoku-dev/Ryoku-on-NixOS/main#ryoku-materialize
```

Normal installer-managed systems run materialization automatically after a
successful switch.

## What the NixOS module owns

The NixOS module provides the machine-facing integration needed by the Ryoku
desktop, including:

- Ryoku packages and runtime dependencies
- the Ryoku Hyprland and niri provider/session package sets
- PipeWire and WirePlumber integration
- NetworkManager and Bluetooth integration
- polkit and keyring support
- power and hardware-information helpers
- required fonts and desktop assets
- Ryoku user services
- NixOS-native system bridges
- user configuration materialization

Ryoku-owned services are expressed declaratively rather than copied into a
user-local systemd tree.

Both compositor sessions and their Ryoku providers come from Ryoku's locked
package set. ABI-sensitive Hyprland plugins therefore remain compatible with
the Hyprland build in the same generation.

At the display manager, choose **Hyprland** or **niri**. Both
sessions use the same Ryoku shell and neutral desktop settings. The installer's
`defaultCompositor` choice only preselects the initial session; every provider
remains deployed, so Hub switching never needs a mutable package transaction.

`browser` is similarly declarative. The installer can choose Chromium or
Firefox, and the selected package becomes Ryoku's fallback browser role while a
Hub Default Apps override still wins. Other optional applications remain owned
by the host NixOS configuration rather than a second mutable provisioning ledger.

## Materialized user configuration

NixOS owns the packaged source of truth, while Ryoku materializes the
user-facing configuration that the desktop expects at runtime.

Initial user data that needs preserving is backed up under:

```text
~/.local/state/ryoku/nix/backups/
```

The original backup location is recorded in:

```text
~/.local/state/ryoku/nix/initial-backup-path
```

User-owned overrides remain separate from the packaged base so normal updates do
not require editing files in the Nix store.

## Session environment

The NixOS deployment imports the active compositor environment into the
systemd user manager.

Values such as:

```text
WAYLAND_DISPLAY
HYPRLAND_INSTANCE_SIGNATURE
NIRI_SOCKET
```

come from the live compositor session.

Do not add a second manual Ryoku shell `exec-once` when the NixOS module already
manages `ryoku-shell.service`.

### Without the login screen

You can also start the desktop from a text console (`Ctrl+Alt+F3`): log in and
run `niri`, `start-hyprland` or `start-umbriel`. The first login there sets up
the configuration for your account. If the login screen is missing,
`journalctl -b -t ryoku-greeter -t ryoku-greeter-guard` shows why.

## Updating

Systems following the retired `unstable-dev`, `migration/single-branch` or
`feature/hyperion-v2-nixos` branches can use the [public migration command](hyperion-testers.md#update-an-existing-hyperion-installation)
even when their installed updater predates the branch change.

### Binary cache

Ryoku enables `https://ryotunes.cachix.org` alongside the host's existing
substituters. Despite its name, this cache is also the publication target for
the Ryoku NixOS default system closure; enabling it does not install Ryotunes.
The public signing key is
`ryotunes.cachix.org-1:QNocajCsVm/IAMb8LPOWJi72XwqiexW9ec0UqeXLpGs=`.
Set `programs.ryoku.binaryCache.enable = false;` to opt out of the module's
cache settings.

The installer supplies the cache for its first system build, before the new
generation's `nix.settings` are active. On an existing installation whose
daemon does not trust this cache yet, preview with temporary command options:

```bash
sudo nix build /etc/nixos#nixosConfigurations.my-host.config.system.build.toplevel \
  --dry-run --no-write-lock-file --max-jobs 0 --builders '' \
  --option extra-substituters https://ryotunes.cachix.org \
  --option extra-trusted-public-keys 'ryotunes.cachix.org-1:QNocajCsVm/IAMb8LPOWJi72XwqiexW9ec0UqeXLpGs='
```

Replace `my-host` with the host's flake output name. These flags affect this
command only. An untrusted user's extra substituters/keys may be ignored by
the daemon. `--dry-run` can still need source inputs during evaluation;
`--max-jobs 0 --builders ''` prevents local and remote compilation.

Substitution requires the exact derivation to have been published. The cache
workflow needs `CACHIX_AUTH_TOKEN` with write access to `ryotunes`, builds the
default system and the optional apps, and uploads them. `main` moves only after
that and the checks succeed. An unpublished local change, or a different package variant can still require
a build. Blobs, Ryogami and its Livewall/Palette Bridge dependencies hash their
own source trees so unrelated checkout changes do not invalidate these native
packages. Package sources also exclude the root `.git` metadata and the
installer's `nix/apps/__pycache__` from local `path:` inputs, matching the tree
layout used by CI. Other packages may still
depend on the complete checkout and on uncommitted or untracked files in a
local path input.

Not every entry under “derivations will be built” compiles an application:
NixOS also generates units, wrappers, symlink trees and Fish completions.
Some of these explicitly disable substitution. Keep the compositor, plugin and
Qt package pins together; changing versions or removing runtime patches merely
to find a cached output can break the desktop.

### Updating the generation

Use the normal Ryoku command:

```bash
ryoku update
```

On NixOS, this uses Ryoku's Nix-specific update backend. It advances the
configured Ryoku flake input, builds the resulting NixOS generation, and then
switches to it.

It does **not** run Pacman or the AUR.

Systems using a local `path:` Ryoku input are intentionally not mutated by the
updater. Update the checkout yourself and rebuild the host flake normally.

Because updates produce ordinary NixOS generations, standard NixOS rollback
mechanisms remain available.

## Package reporting

The Hub reports NixOS packages as:

```text
SYSTEM · USER · TOTAL
```

`SYSTEM` is based on direct packages declared for the system.

`USER` represents packages installed through the user's imperative Nix profile.

The complete Nix store closure is intentionally not shown because it contains
transitive dependencies that the user did not directly select.

## Ryostore

Most Ryostore content is desktop-level content and is shared between the Arch and
NixOS implementations: themes, bar styles, shell components, Fastfetch presets,
lockscreen content and similar products do not need separate catalogues.

App/package bundles are the main exception because package installation is
platform-specific. Those need Nix-native definitions before they can provide the
same experience on NixOS.

Ryoku therefore keeps one shared Ryostore catalogue rather than maintaining a
separate NixOS store.

## Arch and NixOS

The goal is **desktop parity, not package-manager parity**.

The same Ryoku desktop can sit on top of two different system-management models:

| Ryoku on Arch | Ryoku on NixOS |
| --- | --- |
| Pacman / AUR | Nix / NixOS modules |
| Arch package transactions | NixOS generations |
| Arch service/package integration | Declarative NixOS integration |
| Arch boot/initramfs tooling | Host NixOS boot policy |
| Snapshot/update flow from Arch | Standard NixOS rollback generations |

The UI and desktop product remain Ryoku; the operating-system integration follows
the conventions of the host platform.

## Syncing with Ryoku

The NixOS port ships one rolling branch, `main`. Several times a day, and
after each merged sync, **Sync Ryoku** checks the latest successful Testing gate
on upstream `unstable-dev`. The bot
opens or refreshes a single `sync/unstable` pull request against NixOS `dev`.
A maintainer reviews and merges it. The cache workflow then builds and uploads
the result, and moves `main` to it for users running `ryoku update`.

### Single-branch cutover

Before promoting the migration, preserve the original branch tips as
`main-old` and `unstable-old`. Keep those archives unchanged.

Review the migration against both old branches and require the NixOS checks and
a real upgrade from both channels before promoting it to `main`. Keep the old
main history reachable in the promotion merge, even though the migration tree
is the release content. Do not force-push either archive.

Once `main` publishes the release, fast-forward `unstable-dev` to the same
reviewed release commit. It is a frozen compatibility ref, not a development
branch. Older installed updaters still fetch that exact ref to receive the
migration-capable updater. Keep the migration tester ref available until its
users have moved as well. New installs and future releases use only `main`.

NixOS uses the testing RyoStore catalogue because the rolling release tracks
upstream unstable. This does not change any other distribution's store track.

The sync bot updates `nix/sync/ryoku-commit`, `ryokuHyperion.url` and
`flake.lock` together. It runs `nix flake lock` in a temporary directory using
the port's flake, and stops before publishing if the desktop revision differs.
The sync checks reject lock changes, verify bundle provenance, launch packaged
Card Studio offscreen and import two Arch card editions through a simulated
clipboard. Review the NixOS patches and test the desktop before merging.
Each sync sets the NixOS `VERSION` to the version at that same upstream commit.

How the merge works:

- `nix/sync/ryoku-commit` records the upstream commit the branch is synced to.
  If only port-owned paths changed upstream, the bot updates the pin and
  version without merging source. Otherwise it runs a three-way merge from
  that revision. Native packages and local adaptations still consume shared files.
- `nix/`, `flake.nix`, `flake.lock`, `.github/`, `website/`, `README.md` and
  this file belong to the port. Upstream edits to them never come in.
- The port keeps its own `CODENAME` and root `CHANGELOG.md`.
- Paths listed in `nix/sync/upstream-wins` take upstream's copy. Paths in
  `nix/sync/ignore` retain the port's copy, including most Markdown docs.
- A file that is still byte-identical to an older upstream version takes
  upstream's newest version. Folders the port deleted stay deleted.
- When both sides changed the same lines in a test or an unshipped copy
  (`nix/sync/upstream-on-conflict`), upstream's lines win and the pull request
  lists the file.
- Anything else that both sides changed is committed with conflict markers and
  listed in the pull request.

CLI output:

- Interactive NixOS status, version and help use the active desktop palette.
- Updates resolve the branch via Git and lock the exact commit with Nix.
  A failed revision check stops the update before building or activating.
- `ryoku status --verbose` shows the full source and configuration path.
- `ryoku version --raw` returns the machine-readable version in a terminal.
- `NO_COLOR=1` disables colour, and `RYOKU_CLI_PLAIN=1` restores the
  traditional layout. Pipes and JSON retain the original output format.

Maintaining release notes:

- Add user-facing changes to the root changelog's Unreleased section as they
  land. Keep component-specific implementation details in their own changelogs.
- Include `Note: New:`, `Note: Fixed:` or `Note: Removed:` commit trailers
  for notable changes so the rolling GitHub release can publish them.
- When cutting a release, move Unreleased notes into a dated version section
  matching `VERSION`. Keep previous release entries.

Merging a sync:

- Start with the **What to do** line at the top of the pull request. It says
  whether the sync is ready for checks or needs a maintainer's decision.
  **Review first** lists only the files where the merge altered the port's own
  edits. **Port edits this sync replaces** lists edits it drops.
- Conflicts appear under **Needs a decision**, one file at a time, with the
  marked line ranges and recent changes from Ryoku and the port. The same
  ranges have red marks in **Files changed**.
- For a conflict, check out `sync/unstable`, fix every marked range, commit and
  push. The bot then leaves that branch alone.
- Merge only when no markers remain and the Nix checks are green. Clean bot
  syncs report `ryoku-sync/checks`, which includes the source tests, so
  workflows waiting for approval can be ignored. Maintainer pushes report
  **Sync PR: no conflict markers left** and **Sync PR: Nix checks**.

For a normal update, use **Actions > Sync Ryoku > Run workflow**. For local
review, use `nix/sync/ryoku-sync` from the repository root:

| Command option | Result |
| --- | --- |
| `--status` | Show local VERSION and check the marker, URL and lock offline. |
| `--dry-run` (default) | Show the version transition, strategy, file counts and conflicts against `origin/dev` or `--base-branch NAME`. Add `--verbose` for the full PR body. No push. |
| `--apply` | Test the proposed sync against **local HEAD** before staging. A dirty checkout, conflicts or failed preflight stop it. No commit or push. |
| `--preflight` | Check the current pin, VERSION, six patch sets and bundle provenance. Combine with `--dry-run` to check the **proposed** revision instead. |
| `--check` | Run preflight and the same Nix checks as a clean sync PR. |

To test an update without switching branches, run
`nix/sync/ryoku-sync --dry-run --preflight --verbose`. This builds checks from
the preview commit, not your working tree. Use `--base-branch NAME` to test a
remote development branch that contains these checks instead of `dev`.

To stage it on a clean development branch, run `nix/sync/ryoku-sync --apply`,
review `git diff --cached`, then run `nix/sync/ryoku-sync --check`. Use a
separate worktree if you already have edits. Preview and apply normally query
upstream's Testing gate using `gh`. To reproduce a specific newer commit on
`unstable-dev` without querying the gate, add `--rev FULL_SHA` to either.
This override cannot publish. Only `--publish` pushes a branch and updates a PR;
the scheduled workflow sets it explicitly. External callers that previously
relied on implicit publishing must now opt in.

## Development

From a local checkout:

```bash
nix develop
```

Run the development environment with:

```bash
nix run .#ryoku-dev
```

Useful flake outputs include:

```text
.#install
.#ryoku-dev
.#ryoku-materialize
```

The flake also exposes the individual Ryoku packages and checks used to build and
validate the NixOS port.

## Related documentation

- [`README.md`](../README.md): project overview and installation entry point
- [`structure.md`](structure.md): repository layout
- [`development.md`](development.md): development conventions
- [`store.md`](store.md): Ryostore architecture
- [`plugins.md`](plugins.md): plugin system
- [`barstyles.md`](barstyles.md): bar-style architecture

# Hyperion on NixOS

Hyperion is the default desktop on `main`. See the [installation guide](nixos.md)
for a new installation.

## Desktop profiles

For the Niri-only desktop, run this single command as your normal user:

```bash
nix run 'github:Ryoku-dev/Ryoku-on-NixOS/main?dir=nix/bootstrap' -- slim
```

Use `-- enter` instead of `-- slim` to keep the other compositors. The command
updates the Ryoku flake input and sets Hyperion options for the selected host.
It supports Ryoku configured in an imported NixOS module. Existing configuration
is backed up and restored if the build or activation fails. Switching requires
sudo authorization and can download or build substantial dependencies.

Preview the exact file edits without switching by using `-- plan` instead.

The `?dir=nix/bootstrap` flake evaluates only the onboarding command and one
pinned nixpkgs, never the desktop. It is the same command as `#ryoku-v2` of
the main flake.

## Umbriel

Full Hyperion includes the **Umbriel (Ryoku)** login session. Select it in SDDM
or use the Hub compositor switcher. The Niri-only profile excludes it.
To preselect Umbriel declaratively, set `programs.ryoku.defaultCompositor`
to `"umbriel"` with `programs.ryoku.hyperionPackages.enable = true`.

Keep personal overrides in `~/.config/umbriel/user.toml`. Keyboard, GPU and
monitor files are seeded on first use. The materializer regenerates
`settings.toml` and `rebinds.toml` from Ryoku preferences. Validate changes
with `umbriel config validate -c ~/.config/umbriel/config.toml`.

## Apps

The desktop, Ryogami, Niri, RyoStore and Rashin are part of the system. The
apps Arch Hyperion treats as optional are in your own Nix profile, managed by
RyoMarket's Hyperion edition: Ryotunes 2.0, Ryoport, RyoManager, waifu2x and
QMK HID. The first Hyperion login installs Ryotunes, Ryoport, RyoManager and
waifu2x once; remove any of them in RyoMarket and they stay removed. Older
Ryotunes copies (RyoMarket profiles, `~/.local/bin` links, stale menu entries)
are moved to `~/.local/state/ryoku/nix/backups/<time>/ryotunes-legacy`, and
your library, settings and sign-ins carry over.

## Update an existing Hyperion installation

If your system already follows `main`, run `ryoku update`. For older installations
following `unstable-dev`, `migration/single-branch` or
`feature/hyperion-v2-nixos`, run the current updater
directly from `main` once. This works even after the old branch disappears.

```bash
nix run 'github:Ryoku-dev/Ryoku-on-NixOS/main?dir=nix/bootstrap' -- update
```

After the rolling release is published on `main`, legacy installations can
also use `ryoku update` to receive the migration. Older updaters may need to run
it twice: first to receive the new updater, then to move the flake input.

After migration, use `ryoku update` or `ryoku-v2 update` as usual.
`ryoku-nix-update update` also works if it is already installed.

The updater moves the official GitHub input to `main`, preserves your desktop
profile and verifies the target revision before building. Local and pinned
inputs are outside this migration. For a custom flake directory, set
`RYOKU_NIX_FLAKE` to that directory.

## Recovery

Keep the previous boot generation until you have tested the desktop. If the
new session fails, select that generation at boot. A failed migration build or
activation triggers restoration of the previous flake files. Check the command
output for any restoration errors.

## Low-memory updates and graphics recovery

Updates and migrations limit Nix to one build job and one core per job
on machines with up to 16 GiB of RAM. Machines below 24 GiB use two jobs
and two cores. This reduces memory pressure but does not guarantee that every
individual derivation fits in RAM. Existing swap settings are left unchanged.

The shell tries hardware rendering first. If its startup log reports a fatal
OpenGL or QRhi initialization failure, it retries with software rendering for
that daemon session. To explicitly use software rendering for the shell,
Ryogami and direct Ryoku Qt surfaces, set this in your NixOS configuration:

```nix
programs.ryoku.softwareRendering = true;
```

## Battery and suspend

The default UPower thresholds are 25% low, 10% critical and 5% action.
These defaults respect explicit host configuration. A suspended computer cannot
run a userspace battery action until it wakes. If battery drains while sleeping,
collect these diagnostics before changing suspend or hibernation settings:

```bash
journalctl -b -1 -u systemd-suspend.service -u systemd-logind.service -u upower.service --no-pager
journalctl -b -1 -k -g 'PM: suspend|PM: resume' --no-pager
cat /sys/power/mem_sleep
systemd-inhibit --list
```

Use `-b` instead of `-b -1` if the incident happened during the current boot.
Hibernation requires a working resume configuration and sufficient swap.
Do not change the sleep mode or force power-off without checking these first.

## Errors

| Message | Meaning |
|---|---|
| `cannot identify exactly one modules list` | Your flake uses a custom host layout. No files were changed. Add the Hyperion option to that host's module manually. |
| `channel switch build failed; previous flake files restored` | Nothing changed. Report the build log above the message. |

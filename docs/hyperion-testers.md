# Hyperion on NixOS

Hyperion is the desktop on the unstable-dev channel for flake-based Ryoku on NixOS.
No invitation code, GitHub account, or organisation membership is needed.

## Enter

For an existing Ryoku system, `ryoku track unstable` selects Hyperion.
Systems already tracking unstable-dev receive Hyperion with their next update.

For the Niri-only desktop, run this single command as your normal user:

```bash
nix run 'github:Ryoku-dev/Ryoku-on-NixOS/unstable-dev?dir=nix/bootstrap' -- slim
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

For installations still tracking the old Hyperion branch, use
the **public bootstrap** command. This also works when an older installation
still has an invitation-gated `ryoku-v2` or lacks the `update` subcommand:

```bash
nix run 'github:Ryoku-dev/Ryoku-on-NixOS/unstable-dev?dir=nix/bootstrap' -- update
```

After migration, use `ryoku update` or `ryoku-v2 update` as usual.
`ryoku-nix-update update` also works if it is already installed.

`update` refuses to switch channels. On a machine not yet tracking Hyperion,
use `enter` or `slim` instead. `enter` does nothing when the system already
tracks Hyperion, rather than rebuilding the current configuration.

**Old invitation error:** No invitation or organisation membership is needed.
If an old `ryoku-v2 enter` prints an `authorize` instruction, use the public
bootstrap command above to update your existing Hyperion installation. Running
the current bootstrap with `-- authorize` prints migration guidance instead
of prompting for a code. Check the tracked channel with `ryoku-v2 status`.

If `ryoku update` on an older Hyperion build still launches the Arch updater,
use the explicit public bootstrap command above.

This migrates the old Hyperion branch to unstable-dev, preserving the Niri-only
choice and building the NixOS generation transactionally. On subsequent updates
it follows unstable-dev. The previous configuration and active generation are
restored if activation fails. Keep the previous NixOS boot generation
available until the updated desktop has been tested after login.

## Leave or recover

- `ryoku-v2 leave` (installed with Hyperion) switches back to stable (main).
- If a build or switch fails, the previous `flake.nix`, `flake.lock` and
  `ryoku.nix` are restored automatically and the running system is unchanged.
- If the new desktop does not start, pick the previous generation in the boot
  menu, then run `ryoku-v2 leave`.

## Low-memory updates and graphics recovery

Updates and channel switches limit Nix to one build job and one core per job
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

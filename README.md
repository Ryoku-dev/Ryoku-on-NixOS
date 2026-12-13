<div align="center">

<img src="docs/readme/assets/brand/ryoku-logo.png" alt="Ryoku" width="140" />

# Ryoku on NixOS

**力と美のために** · *For the sake of power and beauty.*

An expressive Linux desktop, built on the system you already own.

[![NixOS](https://img.shields.io/badge/NixOS-5277C3?style=flat-square&logo=nixos&logoColor=white)](#install)
[![Amaterasu](https://img.shields.io/badge/stable-Amaterasu-5277C3?style=flat-square)](https://github.com/Ryoku-dev/Ryoku-on-NixOS/tree/main)
[![Hyperion](https://img.shields.io/badge/unstable-Hyperion-A68A63?style=flat-square)](https://github.com/Ryoku-dev/Ryoku-on-NixOS/tree/unstable-dev)
[![GPL-3.0](https://img.shields.io/badge/license-GPL--3.0-555555?style=flat-square)](LICENSE)

[Install](#install) · [Hyperion](#hyperion) · [Showroom](#showroom) · [Documentation](docs/README.md) · [Discord](https://discord.gg/8KjBmUEyKA)

</div>

## Showroom

<p align="center">
  <img src="docs/readme/assets/showroom/hyperion-arcane.png" alt="Arcane desktop with tarot-inspired widgets, a music player and desktop lyrics" width="100%" />
  <sub>Arcane · Hyperion</sub>
</p>

<p align="center">
  <img src="docs/readme/assets/showroom/hyperion-windows.png" alt="Windows-inspired Ryoku desktop with a centred taskbar, media controls and keyboard shortcuts" width="100%" />
  <sub>Windows-inspired subshell · Hyperion</sub>
</p>

<sub>Captured on Ryoku on NixOS. The showroom includes optional desktop content on the unstable channel.</sub>

## The desktop

Ryoku on NixOS brings the [Ryoku desktop](https://github.com/Ryoku-dev/ryoku) to NixOS through native packages, modules and system integration. Quickshell provides a cohesive interface across the launcher, bar, widgets, lockscreen and system controls. Wallpaper-driven palettes and interchangeable desktop components let you shape the experience without starting from an empty configuration.

NixOS still owns the system underneath. Your flake, hardware configuration, kernel and bootloader remain yours.

## Hyperion

The second generation of Ryoku on NixOS is available on the unstable channel. Hyperion introduces Lithic, a redesigned Hub and a more extensible desktop experience.

| | |
| :--- | :--- |
| **Desktop customization** | Themes, subshells, docks, bars, launchers, widgets and wallpaper-driven colour. |
| **Lithic & the Hub** | A redesigned interface for personalization, system settings and compositor selection. |
| **Card Studio & progression** | Personal cards, collectible achievements, rarity progression, an archive and keepsakes. |
| **Ryostore** | A unified catalogue for desktop content and optional applications, with application updates. |
| **Compositors** | Hyprland, niri and Umbriel in the full desktop, with a separate niri-only profile. |
| **Ryoku applications** | Ryogami, Rashin and optional applications including Ryotunes, RyoManager and Ryoport. |

Hyperion is an active development release. New catalogue content and desktop updates can arrive independently of the base system. The NixOS port pins and validates its own desktop runtime rather than assuming every upstream change is immediately compatible.

## Install

An existing **flake-based NixOS installation** on `x86_64-linux` is required. Ryoku is installed on top of NixOS, not as a separate operating system or ISO.

### Amaterasu · Stable

Run as your normal user:

```bash
nix run github:Ryoku-dev/Ryoku-on-NixOS/main#install
```

The installer integrates the Ryoku module into your existing flake, backs up the affected configuration, updates the lockfile and builds a new NixOS generation before switching. It does not repartition disks or replace your bootloader.

For a dry run, append `-- --dry-run`. For custom flake paths, multi-host configurations and manual module integration, see the [NixOS installation guide](docs/nixos.md).

### Hyperion · Unstable

For an existing Ryoku on NixOS installation, select the full Hyperion desktop:

```bash
nix run 'github:Ryoku-dev/Ryoku-on-NixOS/unstable-dev?dir=nix/bootstrap' -- enter
```

Replace `enter` with `slim` for the niri-only profile or `plan` to preview configuration changes. No invitation or GitHub membership is required.

Already on the current unstable channel? Use `ryoku update`. Older Hyperion preview installations can use the bootstrap with `update` to migrate.

> [!NOTE]
> Hyperion is not the stable release. Keep a known-good NixOS generation available when testing a new desktop.

[Hyperion installation and recovery guide](https://github.com/Ryoku-dev/Ryoku-on-NixOS/blob/unstable-dev/docs/hyperion-testers.md)

## Built for NixOS

- **Declarative integration.** A NixOS module manages packages, session services and the system-facing desktop integration.
- **Reproducible runtime.** Ryoku pins its package set and compositor dependencies together.
- **Personal configuration.** User overrides remain separate from packaged defaults. The desktop materializer prepares the runtime configuration.
- **Native updates.** Ryoku updates advance the configured flake input and build and activate a NixOS generation, not a Pacman or AUR transaction.
- **Recovery.** Previous NixOS generations remain available through the usual NixOS rollback mechanisms.

```bash
ryoku update
```

On Hyperion, `ryoku status` reports the current system and channel, while `ryoku track stable` and `ryoku track unstable` select the release channel. See the Hyperion guide for migration and recovery details.

## Documentation

| | |
| :--- | :--- |
| [NixOS guide](docs/nixos.md) | Installation, module options, configuration and updates |
| [Hyperion guide](https://github.com/Ryoku-dev/Ryoku-on-NixOS/blob/unstable-dev/docs/hyperion-testers.md) | Channel migration, Umbriel, niri-only and recovery |
| [Changelog](CHANGELOG.md) · [Hyperion changelog](https://github.com/Ryoku-dev/Ryoku-on-NixOS/blob/unstable-dev/CHANGELOG.md) | Release history |
| [Development & maintenance](docs/maintenance.md) | Source ownership, upstream synchronization and validation |
| [Repository structure](docs/structure.md) | Shared desktop code and NixOS packaging |
| [All documentation](docs/README.md) | Further desktop and platform references |

## Credits

Ryoku was created by [Neur0map](https://github.com/neur0map) and is developed with the [Ryoku community](https://github.com/Ryoku-dev). This repository maintains the NixOS implementation, following the shared desktop while adapting integration to NixOS.

Full attribution is available in [NOTICE](NOTICE). Released under the [GNU GPL v3](LICENSE).

<div align="center">

**力と美のために**

[ryoku.dev](https://ryoku.dev) · [Upstream Ryoku](https://github.com/Ryoku-dev/ryoku) · [Community](https://discord.gg/8KjBmUEyKA)

</div>

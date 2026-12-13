<div align="center">

<img src="docs/readme/assets/brand/ryoku-logo.png" alt="Ryoku" width="220" />

# Ryoku on NixOS

### 力と美のために

**For the sake of power and beauty.**

A complete, expressive Linux desktop on a declarative foundation.<br />
The freedom to shape your desktop. The confidence to rebuild it.

[![NixOS](https://img.shields.io/badge/NixOS-5277C3?style=flat-square&logo=nixos&logoColor=white)](https://nixos.org)
[![Quickshell](https://img.shields.io/badge/Quickshell-242424?style=flat-square)](https://quickshell.org)
[![License](https://img.shields.io/badge/license-GPL--3.0-555555?style=flat-square)](LICENSE)
[![Discord](https://img.shields.io/badge/Discord-5865F2?style=flat-square&logo=discord&logoColor=white)](https://discord.gg/8KjBmUEyKA)

[![Amaterasu](https://img.shields.io/badge/Stable-Amaterasu_1.0-5277C3?style=flat-square)](https://github.com/Ryoku-dev/Ryoku-on-NixOS/tree/main)
[![Hyperion](https://img.shields.io/badge/Unstable-Hyperion_2.0-A68A63?style=flat-square)](https://github.com/Ryoku-dev/Ryoku-on-NixOS/tree/unstable-dev)

[**Install**](#install) · [**The desktop**](#the-desktop) · [**Hyperion**](#hyperion) · [**Showroom**](#showroom) · [**Documentation**](#documentation)

<br />

<a href="docs/readme/assets/showcase/hyperion-tour.mp4"><img src="docs/readme/assets/showcase/hyperion-preview.gif" alt="Animated preview of Hyperion, from the wallpaper carousel to Card Studio and Ryostore" width="100%" /></a>

<sub>Hyperion on NixOS · <a href="docs/readme/assets/showcase/hyperion-tour.mp4">Watch the complete desktop tour (2:52)</a></sub>

</div>

## A desktop with its own identity

Ryoku on NixOS is the maintained NixOS implementation of [Ryoku](https://github.com/Ryoku-dev/ryoku). It brings the shared desktop, its applications and visual language to NixOS without asking you to give up the system you have built.

The desktop is more than a collection of dotfiles. Quickshell brings its bars, panels, launcher, widgets and session controls together, while Ryoku's compositor providers connect the interface to the window manager underneath. Colours, typography, motion and wallpaper integration are part of the same experience. You can change the way the desktop looks and works without replacing the entire system.

Two generations of Ryoku are available today: **Amaterasu**, the established stable desktop, and **Hyperion**, the next generation currently available on the unstable channel.

<table>
  <tr>
    <td width="50%" valign="top" align="center">
      <img src="docs/readme/assets/art/power.png" alt="Ryoku Power artwork" width="72%" />
      <h3>Power</h3>
      <p>Declarative modules, pinned dependencies, native system services and recoverable NixOS generations. The system remains under your control.</p>
    </td>
    <td width="50%" valign="top" align="center">
      <img src="docs/readme/assets/art/beauty.png" alt="Ryoku Beauty artwork" width="72%" />
      <h3>Beauty</h3>
      <p>Wallpaper-driven palettes, expressive widgets, fluid surfaces and interchangeable desktop components. The desktop can become something distinctly yours.</p>
    </td>
  </tr>
</table>

## The desktop

Everything from opening an application to changing the appearance of your desktop is designed around the same shell. The stock Ryoku experience provides a foundation, not a restriction.

<table>
  <tr>
    <td width="50%" valign="top">
      <img src="docs/readme/assets/ui/launcher.webp" alt="Amaterasu application launcher" width="100%" />
      <br /><b>One place to search</b><br />
      <sub>Open applications, run commands, find files and use integrated launcher tools without leaving your desktop.</sub>
    </td>
    <td width="50%" valign="top">
      <img src="docs/readme/assets/ui/controls.webp" alt="Amaterasu control sidebar" width="100%" />
      <br /><b>System controls</b><br />
      <sub>Connectivity, volume, brightness, playback, session controls and power management in one interface.</sub>
    </td>
  </tr>
  <tr>
    <td valign="top">
      <img src="docs/readme/assets/showcase/wallpaper.webp" alt="Hyperion wallpaper discovery interface" width="100%" />
      <br /><b>Wallpaper and colour</b><br />
      <sub>Explore wallpaper sources, browse your collection and let the visual palette follow your chosen background.</sub>
    </td>
    <td valign="top">
      <img src="docs/readme/assets/showcase/profile.webp" alt="Hyperion Hub profile alongside a NixOS terminal" width="100%" />
      <br /><b>Ryoku Hub</b><br />
      <sub>Desktop preferences, system information, personalization and profile features in a dedicated control centre.</sub>
    </td>
  </tr>
</table>

<sub>Examples from Amaterasu and Hyperion. Individual surfaces and available settings differ between release channels and subshells.</sub>

### Make it your own

Ryoku separates the appearance and interaction of its desktop from the operating system beneath it. Choose a bar style, arrange desktop widgets, select a wallpaper, install a new launcher or dock, and personalize your lockscreen and terminal. Community-created content extends those choices through Ryostore.

Hyperion takes this further with downloadable subshells. A subshell can change the visual identity and interaction of the desktop rather than simply recolouring the stock shell. From a tarot-inspired desktop to a familiar Windows-style layout, each can provide its own arrangement of surfaces while remaining part of Ryoku.

### Choose how windows behave

| Compositor | Desktop experience |
| :--- | :--- |
| **[Hyprland](https://hypr.land)** | Dynamic tiling, expressive animations and extensive window customization. |
| **[niri](https://github.com/YaLTeR/niri)** | Scrollable tiling with a continuous horizontal workspace. |
| **Umbriel** | An additional compositor integrated into full Hyperion on NixOS. |
| **MangoWM** | Available on Amaterasu, but not included in Hyperion. |

Amaterasu currently ships Hyprland, niri and MangoWM. MangoWM is not part of Hyperion. Full Hyperion adds Umbriel and provides a compositor switcher in the Hub. Deployed sessions can also be selected at login. A separate niri-only Hyperion profile is available for those who prefer to install only one compositor.

Ryoku uses its own provider interface so that desktop components can work across compositors, while settings that depend on a particular compositor remain specific to it. Not every compositor offers identical capabilities.

---

<div align="center">

<h2>H Y P E R I O N</h2>

**第二世代 · The second generation**

<img src="docs/readme/assets/showcase/hyperion-desktop.webp" alt="Hyperion desktop with a monochrome landscape, clock, widgets and desktop lyrics" width="100%" />

<sub>Ryoku on NixOS 2.0 · Unstable development channel</sub>

</div>

## Hyperion

Hyperion is the next generation of Ryoku on NixOS. It is now the default desktop on `unstable-dev`, rather than a separate invitation-only preview. Its changes reach beyond the appearance of the shell: the Hub, application ecosystem, personalization and NixOS integration have all evolved.

### Lithic

Lithic introduces a new visual language for Hyperion. A redesigned Hub, more cohesive application icons and a refined command-line interface bring the desktop and its supporting tools closer together.

The Hub is where desktop settings, system information, window behaviour and the personal side of Ryoku meet. Hyperion's NixOS CLI also adopts compact typography, grouped commands and palette-aware accents while retaining machine-readable output for scripts.

### Card Studio and progression

<table>
  <tr>
    <td width="50%" valign="top">
      <img src="docs/readme/assets/showcase/card-studio.webp" alt="Card Studio with a customized collectible profile card" width="100%" />
      <br /><b>Card Studio</b><br />
      <sub>Build a personal card with artwork, frames, decorations and identity.</sub>
    </td>
    <td width="50%" valign="top">
      <img src="docs/readme/assets/showcase/hub-profile.webp" alt="Ryoku profile showing a personalized card" width="100%" />
      <br /><b>Your profile</b><br />
      <sub>A personal space for your card, progression and collected rewards.</sub>
    </td>
  </tr>
</table>

Hyperion brings collectible achievements, rarity-based progression, keepsakes and an archive into the desktop. Card Studio gives that progression a visual identity, letting you create and customize a card that represents your experience with Ryoku. The NixOS implementation includes its own restored progression assets and Hub integration.

These are desktop features, not a requirement for using NixOS. The underlying system continues to work independently of the personal collection.

### The unified Ryostore

<img src="docs/readme/assets/showcase/ryostore.webp" alt="Unified Ryostore discovery page with featured subshells" width="100%" />

The new Ryostore brings desktop customization and optional applications into one experience. Discover new subshells and themes, browse community work, explore creator pages and install supported content directly from the store. The Hyperion edition also includes application update integration.

<table>
  <tr>
    <td width="50%" valign="top"><b>Desktop content</b><br /><br />Subshells, themes, docks, bar styles, launchers, widgets and other supported visual content.</td>
    <td width="50%" valign="top"><b>Applications</b><br /><br />Optional Ryoku applications are managed through the store instead of requiring every application to be included in the system closure.</td>
  </tr>
  <tr>
    <td valign="top"><b>Community creators</b><br /><br />Discover catalogues and the people behind the desktop content.</td>
    <td valign="top"><b>NixOS integration</b><br /><br />Supported application packages use Nix profiles. System-level packages and services remain the responsibility of the NixOS configuration.</td>
  </tr>
</table>

Availability depends on the catalogue, release channel and platform support. Not every application or bundle from another Ryoku edition can be installed on NixOS unchanged.

[Explore Ryostore](https://github.com/Ryoku-dev/ryostore-app)

---

## Showroom

One desktop, very different identities.

<table>
  <tr>
    <td width="50%" valign="top">
      <a href="docs/readme/assets/showroom/hyperion-arcane.png"><img src="docs/readme/assets/showroom/hyperion-arcane.png" alt="Arcane, a tarot-inspired subshell with desktop lyrics and media controls" width="100%" /></a>
      <br /><b>Arcane</b><br />
      <sub>Tarot cards, illustrated surfaces and a warm, muted palette.</sub>
    </td>
    <td width="50%" valign="top">
      <a href="docs/readme/assets/showroom/hyperion-windows.png"><img src="docs/readme/assets/showroom/hyperion-windows.png" alt="A Windows-inspired Ryoku desktop with a centred taskbar and depth-aware wallpaper" width="100%" /></a>
      <br /><b>Windows-inspired</b><br />
      <sub>A familiar taskbar and controls, with Ryoku's own desktop surfaces.</sub>
    </td>
  </tr>
</table>

<div align="center"><sub>Real Hyperion desktops on NixOS. Select an image to view its original resolution.</sub></div>

<details>
<summary><b>From the Amaterasu-era showroom</b></summary>
<br />
<table>
  <tr>
    <td width="33%"><img src="docs/readme/assets/showroom/blue-hour.webp" alt="Blue Hour" width="100%" /><br /><sub>Blue Hour</sub></td>
    <td width="33%"><img src="docs/readme/assets/showroom/chrome.webp" alt="Chrome" width="100%" /><br /><sub>Chrome</sub></td>
    <td width="33%"><img src="docs/readme/assets/showroom/forest.webp" alt="Forest" width="100%" /><br /><sub>Forest</sub></td>
  </tr>
  <tr>
    <td><img src="docs/readme/assets/showroom/red-august.webp" alt="Red August" width="100%" /><br /><sub>Red August</sub></td>
    <td><img src="docs/readme/assets/showroom/rose.webp" alt="Rose" width="100%" /><br /><sub>Rose</sub></td>
    <td><img src="docs/readme/assets/showroom/teal.webp" alt="Teal" width="100%" /><br /><sub>Teal</sub></td>
  </tr>
</table>
</details>

---

<div align="center">

<img src="docs/readme/assets/art/torii.png" alt="Ryoku ecosystem artwork" width="100%" />

</div>

## The Ryoku ecosystem

Ryoku extends beyond the shell with a collection of independent applications and tools. Each has a distinct purpose and can evolve alongside the desktop.

<img src="docs/readme/assets/showcase/applications.webp" alt="Ryotunes beside a game library on Hyperion" width="100%" />

<table>
  <tr>
    <td width="33%" valign="top">
      <h3>Ryostore</h3>
      Discover community-created desktop content, install supported applications and manage application updates.
    </td>
    <td width="33%" valign="top">
      <h3>Ryotunes</h3>
      Ryoku's music experience, with its own application, playback integration and daemon in Hyperion.
    </td>
    <td width="33%" valign="top">
      <h3>Ryogami</h3>
      Wallpaper browsing, visual customization and palette integration for the desktop.
    </td>
  </tr>
  <tr>
    <td valign="top">
      <h3>RyoManager</h3>
      System monitoring and resource information, available as an optional Hyperion application.
    </td>
    <td valign="top">
      <h3>Ryoport</h3>
      A fleet dashboard for virtual machines, SSH servers and remote consoles, packaged as an optional Hyperion application.
    </td>
    <td valign="top">
      <h3>Rashin</h3>
      Ryoku's assistant and terminal-facing intelligence tools.
    </td>
  </tr>
</table>

Hyperion keeps optional applications separate from its base system packages. Its first-login provisioning installs selected applications once; removing them through the marketplace does not require removing the desktop. The NixOS module owns the system integration, and the user retains control over personal applications.

## Built for NixOS

The defining difference between this port and Ryoku's other editions is not the design of the desktop. It is how the system is assembled, updated and recovered.

<table>
  <tr>
    <td width="50%" valign="top">
      <h3>Declarative by design</h3>
      Packages, session services, audio, networking, portals and desktop integration are expressed through the NixOS module. The system is still described by your flake.
    </td>
    <td width="50%" valign="top">
      <h3>A pinned runtime</h3>
      Ryoku keeps its own package set and compatible compositor dependencies pinned. Host package updates do not need to silently change the desktop's runtime.
    </td>
  </tr>
  <tr>
    <td valign="top">
      <h3>Configuration ownership</h3>
      The packaged base and materialized user configuration serve different purposes. Personal overrides remain separate so you do not need to edit the Nix store to customize the desktop.
    </td>
    <td valign="top">
      <h3>Recoverable updates</h3>
      Updates build normal NixOS generations. Installer and channel-switch tooling backs up affected configuration and preserves a recovery path if activation fails.
    </td>
  </tr>
</table>

| Ryoku on Arch | Ryoku on NixOS |
| :--- | :--- |
| Pacman and AUR | Nix packages and modules |
| Mutable package transactions | Locked flake inputs and NixOS generations |
| Distribution-native service integration | Declarative system and user service integration |
| Distribution-specific recovery | Standard NixOS rollback and boot generations |

The NixOS port does not repartition disks, replace your bootloader, select your kernel or take ownership of hardware-specific graphics configuration. You keep your NixOS installation and its existing hardware policy.

---

## Install

<div align="center">
  <img src="docs/readme/assets/art/hero.png" alt="Ryoku installation artwork" width="38%" />
</div>

Ryoku installs onto an existing **flake-based NixOS system** on `x86_64-linux`. You do not need a separate Ryoku ISO. Make sure you have a working Wayland-capable graphics setup and keep a known-good NixOS generation available.

### 1. Amaterasu · Stable

The recommended starting point for a new installation. Run the installer as your normal user:

```bash
nix run github:Ryoku-dev/Ryoku-on-NixOS/main#install
```

To inspect the proposed changes without applying them:

```bash
nix run github:Ryoku-dev/Ryoku-on-NixOS/main#install -- --dry-run
```

The installer integrates Ryoku into your existing flake, generates its managed module configuration, backs up affected files, updates the lockfile and builds the new NixOS generation before switching. It requests elevated privileges when required.

For a custom flake path or host:

```bash
nix run github:Ryoku-dev/Ryoku-on-NixOS/main#install -- --flake /path/to/nixos#hostname
```

See the [NixOS installation guide](docs/nixos.md) for manual integration and configuration options.

### 2. Hyperion · Unstable

For an existing Ryoku on NixOS installation, the public bootstrap provides entry to Hyperion:

```bash
nix run 'github:Ryoku-dev/Ryoku-on-NixOS/unstable-dev?dir=nix/bootstrap' -- enter
```

| Bootstrap option | What it does |
| :--- | :--- |
| `enter` | Enter full Hyperion with Hyprland, niri and Umbriel. |
| `slim` | Enter the smaller niri-only profile. |
| `plan` | Preview the configuration changes. |
| `update` | Migrate an older Hyperion preview installation to the current unstable channel. |

No invitation code, GitHub account or organization membership is required. Machines already tracking the current unstable channel can use the regular updater.

> [!IMPORTANT]
> Hyperion is under active development. It is not the stable channel, and some features and catalogue content may change. Keep your previous boot generation until you have tested the new desktop after login.

[**Hyperion installation, migration and recovery guide**](https://github.com/Ryoku-dev/Ryoku-on-NixOS/blob/unstable-dev/docs/hyperion-testers.md)

### Release channels

| | Amaterasu | Hyperion |
| :--- | :--- | :--- |
| Branch | [`main`](https://github.com/Ryoku-dev/Ryoku-on-NixOS/tree/main) | [`unstable-dev`](https://github.com/Ryoku-dev/Ryoku-on-NixOS/tree/unstable-dev) |
| Release family | 1.0 | 2.0 |
| Status | Stable | Unstable |
| Compositors | Hyprland, niri, MangoWM | Hyprland, niri, Umbriel |
| Desktop | Established Ryoku interface | Lithic, redesigned Hub, Card Studio and unified Ryostore |

## Day to day

Ryoku on NixOS uses the host's generation model for desktop updates instead of a mutable Arch package transaction.

```bash
ryoku update
```

The native updater advances the configured Ryoku flake input, builds the resulting NixOS generation and switches to it. On Hyperion, the updater verifies the resolved Git revision against the resulting lockfile before building. Local `path:` inputs remain under the owner's control.

Hyperion also provides native channel and status commands:

```bash
ryoku status
ryoku status --verbose
ryoku track unstable
ryoku track stable
```

Switching channels may require a substantial build or download. The regular NixOS generation recovery mechanisms remain available, including choosing a previous generation from your boot menu.

Ryoku's binary cache can reduce rebuild time where matching outputs are published. The cache, host flake ownership, personal configuration backups and recovery details are documented in the [NixOS guide](docs/nixos.md) and [Hyperion guide](https://github.com/Ryoku-dev/Ryoku-on-NixOS/blob/unstable-dev/docs/hyperion-testers.md).

## Under the surface

| Path | Responsibility |
| :--- | :--- |
| [`ryoku/`](ryoku/) | Shared desktop, shell, applications and assets. |
| [`nix/`](nix/) | Native packaging, NixOS modules, installer, materializer and system bridges. |
| [`flake.nix`](flake.nix) | Public module, package, application, development and check outputs. |
| [`docs/`](docs/) | Desktop documentation, NixOS guides and upstream references. |
| [`tests/`](tests/) | Focused validation for desktop and port behaviour. |

The project maintains a clear boundary between the shared desktop and its platform implementation. Features that belong to Ryoku itself can remain shared, while Nix-specific compatibility, package ownership and service integration are maintained here. Hyperion pins a validated upstream snapshot so changes can be reviewed and ported deliberately.

For development, enter the repository's environment with `nix develop`, run the desktop from a checkout with `nix run .#ryoku-dev`, or validate the flake with `nix flake check`. Build success is not a substitute for testing compositor, audio, display or session behaviour on a real NixOS machine.

## Documentation

| Guide | Description |
| :--- | :--- |
| [NixOS integration](docs/nixos.md) | Installer, module options, updates and system ownership. |
| [Hyperion](https://github.com/Ryoku-dev/Ryoku-on-NixOS/blob/unstable-dev/docs/hyperion-testers.md) | Channel migration, Umbriel, niri-only installations and recovery. |
| [Stable changelog](CHANGELOG.md) · [Hyperion changelog](https://github.com/Ryoku-dev/Ryoku-on-NixOS/blob/unstable-dev/CHANGELOG.md) | Release notes and changes. |
| [Compositors](docs/compositors.md) · [Bar styles](docs/barstyles.md) | Shared window-manager and bar architecture. |
| [Launcher](docs/launcher.md) · [Plugins](docs/plugins.md) | Shared desktop extensibility. |
| [Maintenance](docs/maintenance.md) · [Structure](docs/structure.md) | Upstream synchronization, development and repository ownership. |
| [Documentation index](docs/README.md) | All guides and platform-specific reference material. |

Some inherited documentation describes Arch-specific tooling. Follow the NixOS guides for system-level operations.

## Credits

Ryoku was created by [**Neur0map**](https://github.com/neur0map) and is developed alongside its community. Ryoku on NixOS maintains the desktop on a declarative foundation, with platform-specific integration and ongoing compatibility work.

Full attribution is available in [NOTICE](NOTICE). Ryoku is released under the [GNU GPL v3](LICENSE).

<div align="center">

<br />

### 力と美のために

**Power in the system. Beauty in the surface.**

[ryoku.dev](https://ryoku.dev) · [Upstream Ryoku](https://github.com/Ryoku-dev/ryoku) · [Discord](https://discord.gg/8KjBmUEyKA) · [Reddit](https://www.reddit.com/r/RyokuArch/)

</div>

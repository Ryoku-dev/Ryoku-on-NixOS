<div align="center">

<img src="docs/readme/assets/brand/ryoku-logo.png" alt="Ryoku" width="220" />

# Ryoku on NixOS

### 力と美のために

**For the sake of power and beauty.**

A complete, polished and expressive "shellstro" built for NixOS<br />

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

Ryoku on NixOS is the maintained NixOS implementation of [Ryoku](https://github.com/Ryoku-dev/ryoku) created by [aethctl](https://github.com/aethctl). It brings the entire desktop, applications and visual language to NixOS declaritively. 

Ryoku is more than a dotfile installer. The main desktop components are made with Quickshell while Ryoku's first party apps are made with Go + Gio. Ryoku's compositor providers connect the interface to the window manager underneath. Colours, typography, motion and wallpaper integration are part of the same experience. You can change the way the desktop looks and works without replacing the entire system.

Two generations of Ryoku are currently avaliable: **Amaterasu**, the established stable desktop, and **Hyperion**, the next generation currently available on the unstable channel.

<table>
  <tr>
    <td width="50%" valign="top" align="center">
      <img src="docs/readme/assets/art/power.png" alt="Ryoku Power artwork" width="72%" />
      <h3>Power</h3>
      <p>Declarative modules, pinned dependencies, default system services and easy generation rollback.</p>
    </td>
    <td width="50%" valign="top" align="center">
      <img src="docs/readme/assets/art/beauty.png" alt="Ryoku Beauty artwork" width="72%" />
      <h3>Beauty</h3>
      <p>Wallpaper palettes, expressive widgets, fluid surfaces and interchangeable desktop components.</p>
    </td>
  </tr>
</table>

## The desktop

Everything from opening an application to changing the appearance of your desktop is designed around the same shell. 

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
| **[Hyprland](https://hypr.land)** | Dynamic tiling, animations and extensive window customization. |
| **[Niri](https://github.com/YaLTeR/niri)** | Scrollable tiling with a continuous horizontal workspace. |
| **[Umbriel](https://github.com/noctalia-dev/umbriel)** | An additional compositor integrated into Hyperion. |

Amaterasu currently ships Hyprland and Niri. Hyperion adds Umbriel and provides a compositor switcher in the Hub. Deployed sessions can also be selected at login. A separate niri only Hyperion profile is available for those who prefer to install only one compositor.
Ryoku uses its own provider interface so that desktop components can work across compositors.

---

<div align="center">

<h2>H Y P E R I O N</h2>

**第二世代 · Ryoku v2**

<img src="docs/readme/assets/showcase/hyperion-desktop.webp" alt="Hyperion desktop with a monochrome landscape, clock, widgets and desktop lyrics" width="100%" />

<sub>Ryoku on NixOS 2.0 · Unstable channel</sub>

</div>

## Hyperion

Hyperion is the next generation of Ryoku on NixOS. It is now the default desktop on `unstable-dev`. Its changes are more than just the appearance of the shell, the Hub, application ecosystem, personalization and NixOS integration have all evolved.

### Lithic

Lithic is the new visual language for Hyperion. Every single Ryoku application was rebuilt from the ground up around the Lithic design language this meand there is more cohesion between applications, cli tools and its ecosystem.
The Hub is where desktop settings, system information, personalisation, card system and the window behaviour are kept. 

### Card Studio and progression

<table>
  <tr>
    <td width="50%" valign="top">
      <img src="docs/readme/assets/showcase/card-studio.webp" alt="Card Studio with a customized collectible profile card" width="100%" />
      <br /><b>Card Studio</b><br />
      <sub>Build a personal card with artwork, frames, decorations and identity.</sub>
    </td>
    <td width="50%" valign="top">
      <img width="2560" height="1440" alt="image" src="https://github.com/user-attachments/assets/1d09f244-5ff5-4767-b452-9e64aecd5d4a" />
      <br /><b>Your profile</b><br />
      <sub>A personal space for your card, progression and collected rewards.</sub>
    </td>
  </tr>
</table>

Hyperion brings collectible achievements, badges and "points" which can be spent on cosmetic items in the "points shop" (all items are purely cosmetic and just change the appearance of your Ryoku profile). Card Studio gives that progression a visual identity, letting you create and customize a card that can be shared with others and traded like pokemon cards.

These are all just features, not a requirement for using Ryoku. 

### The unified Ryostore

<img src="docs/readme/assets/showcase/ryostore.webp" alt="Unified Ryostore discovery page with featured subshells" width="100%" />

The new Ryostore brings desktop customization and optional applications into one experience using the nix package manager. Browse through new subshells and themes, browse community work and install supported content directly from the store. The Hyperion edition also includes application update integration.

<table>
  <tr>
    <td width="50%" valign="top"><b>Desktop content</b><br /><br />Subshells, themes, docks, bar styles, launchers, widgets and other supported visual content.</td>
    <td width="50%" valign="top"><b>Applications</b><br /><br />Optional Ryoku applications are managed through the store.</td>
  </tr>
  <tr>
    <td valign="top"><b>Community creators</b><br /><br />Discover catalogues and filter through creators and see other peoples work.</td>
    <td valign="top"><b>NixOS integration</b><br /><br />Supported application packages use Nix profiles + Nix flakes. System level packages and services remain the responsibility of configuration.nix</td>
  </tr>
</table>

[Explore Ryostore](https://github.com/Ryoku-dev/ryostore-app)

---

## Showroom

One desktop, very different identities.

<table>
  <tr>
    <td width="50%" valign="top">
      <a href="docs/readme/assets/showroom/hyperion-arcane.png"><img src="docs/readme/assets/showroom/hyperion-arcane.png" alt="Arcane, a tarot-inspired subshell with desktop lyrics and media controls" width="100%" /></a>
      <br /><b>Arcane</b><br />
      <sub>Tarot cards, antiquity art, muted palette.</sub>
    </td>
    <td width="50%" valign="top">
      <a href="docs/readme/assets/showroom/hyperion-windows.png"><img src="docs/readme/assets/showroom/hyperion-windows.png" alt="A Windows-inspired Ryoku desktop with a centred taskbar and depth-aware wallpaper" width="100%" /></a>
      <br /><b>Glasspane</b><br />
      <sub>A W11 style taskbar and controls, with Ryoku's own desktop surfaces built for beginners</sub>
    </td>
  </tr>
</table>

<table>
  <tr>
    <td width="50%" valign="top">
     <img width="2560" height="1440" alt="image" src="https://github.com/user-attachments/assets/f2bae9c8-c189-4134-8f68-43b004520cb1" />
      <br /><b>Tansu</b><br />
      <sub>Vibrant, SekaiPop and Anime themed</sub>
    </td>
    <td width="50%" valign="top">
    <img width="2560" height="1437" alt="image" src="https://github.com/user-attachments/assets/d3bc2ca4-21b7-448a-8a09-bfaea97598a9" />
      <br /><b>Python</b><br />
      <sub>Based off Serpantanium with extra tweaks</sub>
    </td>
  </tr>
</table>


<img width="2560" height="1440" alt="image" src="https://github.com/user-attachments/assets/f2bae9c8-c189-4134-8f68-43b004520cb1" />



<div align="center"><sub>Select an image to view its original resolution.</sub></div>

<details>
<summary><b>Amaterasu (v1) era showroom</b></summary>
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
      Discover community created desktop content, install supported applications and manage application updates.
    </td>
    <td width="33%" valign="top">
      <h3>Ryotunes</h3>
      Ryokus music player app with its own playlists, music downloader, playback integration and daemon in Hyperion.
    </td>
    <td width="33%" valign="top">
      <h3>Ryogami</h3>
      Wallpaper browsing, visual customization and palette integration for the desktop now with Wallpaper Engine support.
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
      Ryoku's assistant and terminal facing intelligence tools (also entirely optional).
    </td>
  </tr>
</table>

Hyperion keeps optional applications separate from its base system packages. Its first login installs selected applications once. Removing them through the marketplace does not require removing the desktop. 

---

## Install

<div align="center">
  <img src="docs/readme/assets/art/hero.png" alt="Ryoku installation artwork" width="38%" />
</div>

Ryoku installs onto an existing **flake based NixOS system** on `x86_64-linux`. You do not need a dedicated Ryoku ISO if you dont want to install via .iso. Make sure you have a working Wayland apable graphics setup and keep a known good NixOS generation available.

### 1. Amaterasu · Stable

The recommended starting point for a new installation. Run the installer as your normal user:

```bash
nix run github:Ryoku-dev/Ryoku-on-NixOS/main#install
```

The installer integrates Ryoku into your existing flake, generates its managed module configuration, backs up affected files, updates the lockfile and builds the new NixOS generation before switching.

For a custom flake path or host:

```bash
nix run github:Ryoku-dev/Ryoku-on-NixOS/main#install -- --flake /path/to/nixos#hostname
```

See the [NixOS installation guide](docs/nixos.md) for manual integration and configuration options.

### 2. Hyperion · Unstable

For an existing Ryoku on NixOS installation, the public bootstrap provides entry to Hyperion:

```bash
ryoku track unstable
```

> [!IMPORTANT]
> Hyperion is under active development. It is not the stable channel, and some features and catalogue content may change. Keep your previous boot generation until you have tested the new desktop after login.

[**Hyperion installation, migration and recovery guide**](https://github.com/Ryoku-dev/Ryoku-on-NixOS/blob/unstable-dev/docs/hyperion-testers.md)

## Documentation

| Guide | Description |
| :--- | :--- |
| [NixOS integration](docs/nixos.md) | Installer, module options, updates and system ownership. |
| [Hyperion](https://github.com/Ryoku-dev/Ryoku-on-NixOS/blob/unstable-dev/docs/hyperion-testers.md) | Channel migration, Umbriel, niri only installations and recovery. |
| [Stable changelog](CHANGELOG.md) · [Hyperion changelog](https://github.com/Ryoku-dev/Ryoku-on-NixOS/blob/unstable-dev/CHANGELOG.md) | Release notes and changes. |
| [Compositors](docs/compositors.md) · [Bar styles](docs/barstyles.md) | Shared window manager and bar architecture. |
| [Launcher](docs/launcher.md) · [Plugins](docs/plugins.md) | Shared desktop extensibility. |
| [Maintenance](docs/maintenance.md) · [Structure](docs/structure.md) | Upstream synchronization, development and repository ownership. |
| [Documentation index](docs/README.md) | All guides and platform specific reference material. |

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

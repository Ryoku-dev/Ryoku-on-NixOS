# Ryoku on NixOS ISO

The Ryoku ISO is a bootable NixOS installer image that carries the exact Ryoku
source revision used to build it and launches `ryoku-install --iso` on the first
local TTY1 login.

## Live environment

The live image provides:

- current Nix with flakes enabled;
- NetworkManager and SSH for recovery/testing;
- the guided Ryoku terminal installer;
- the exact Ryoku source tree embedded at `/etc/ryoku/source`;
- the standard NixOS installation/recovery toolbox.

Closing the installer returns to the live shell. Run `ryoku-install --iso` to
open it again.

## Booting

The image boots from a DVD or from a USB stick written with `dd`, in UEFI
mode (GRUB) or in legacy BIOS mode (isolinux).

- **Disable Secure Boot.** The image's boot loader is unsigned. Firmware that
  enforces Secure Boot refuses to start it, often with an "Access Denied" boot
  error and no Ryoku output at all.
- **Black screen or garbled display:** open **Options** in the boot menu and
  pick **No modesetting**. The live system and installer are text-only and then
  run on the firmware framebuffer, or on the 80x25 VGA text console in BIOS
  mode.
- **Serial console:** **Options → Serial console=ttyS0,115200n8** adds an
  auto-logged-in shell on the serial port. The installer starts by itself only
  on the first local console (tty1); run `ryoku-install --iso` from the serial
  shell to use it there.
- **Copy ISO Files to RAM** loads the whole image into memory so the boot
  medium can be removed. It costs as much RAM as the ISO file is large, on top
  of what the installation itself needs.

Networking uses NetworkManager with the redistributable firmware set. Wi-Fi
adapters that need an unfree driver, such as Broadcom `wl`, have no driver in
the live image; use Ethernet or USB tethering for them.

## Guided installation

Both ISOs open the same wizard, styled after the Arch installer. Nothing is
written until you confirm on the review screen. When it finishes you can
restart, power off or open a shell.

The offline ISO needs no network. It asks for the timezone, kernel (latest or
Zen), window manager, disk, hostname, username and password. The rest is fixed
in the prebuilt system: ext4, `en_US.UTF-8`, a US keyboard, Firefox and Fish.
`/etc/nixos/install-values.nix` records your choices. Change the language or
keyboard there and run `rebuild` once you are online. The NVIDIA driver is not
on the offline ISO either. The installer records your GPU, and that same first
rebuild installs the driver.

The installer also writes a `hardware-configuration.nix` for the machine. The
first rebuild uses it in place of the generic prebuilt profile.

Older offline ISOs left the generic profile in `/etc/nixos`, which turns off
32-bit graphics and EFI boot entry updates. If `hardware-configuration.nix`
starts with `# Generic UEFI profile`, replace it and rebuild:

```bash
sudo nixos-generate-config
sudo nixos-rebuild switch --flake /etc/nixos#ryoku
```

The backend receives a fully validated non-interactive install plan; it does not
fall back to shell prompts halfway through the installation. The online wizard
covers:

- HTTPS connectivity to `cache.nixos.org`, with NetworkManager `nmtui` recovery;
- target disk and ext4/Btrfs filesystem;
- hostname, username and a masked/confirmed password;
- timezone, locale and keyboard layout, each from a searchable list. The
  keyboard also applies to the live console, so the password types the same;
- kernel policy: NixOS default, latest, or Zen from the pinned nixpkgs;
- Ryoku compositor: niri, Hyprland or Umbriel;
- browser, shell and optional Ryoku apps/tools;
- generated Ryoku configuration, or advanced input-only import of an existing
  NixOS flake;
- final review. If a disk or partition will be erased, you also type its name.

GPU vendors and UEFI/BIOS mode are still detected by the backend. Password
plaintext never enters backend argv, a temporary file, or installer logs: the
TUI sends only its yescrypt hash through the backend environment.

### Partitioning

Select an unmounted writable disk of at least 40 GiB. The live medium is
excluded. Back up important files first. The storage step draws the disk and
marks what stays and what goes.

- **Install next to Windows** (or another system) uses unallocated space and is
  preselected when there is enough. It needs a GPT disk, UEFI mode and 40 GiB of
  free space in one piece. To make room, shrink `C:` in Windows Disk Management
  and leave the new space unallocated. The installer adds a 1 GiB boot partition
  and a root partition there. It never changes, moves or formats the partitions
  that already exist, and it stops if the disk changed since you chose.
- **Choose partitions myself** lets you select existing GPT partitions or press
  **E** to open `cfdisk`. On an empty disk choose GPT. Use **New** on free
  space and **Type** to assign the types below. **Write** saves immediately,
  even if you cancel the wizard later. **Quit** returns to partition selection.
  Changing partition boundaries does not resize the filesystem inside them.
- **Erase the whole disk** creates a new GPT layout and erases all partitions.
  It is never preselected on a disk with Windows or other data. Unattended
  wipes require matching `--disk` and `--confirm-disk` arguments.

For your own partitions, the rules are:

Select a Linux filesystem partition of at least 38 GiB for `/`. The installer
formats it as ext4 or Btrfs after you confirm its full partition path. Choose
a boot partition on the same disk according to the live system's boot mode.

- UEFI requires an EFI System partition of at least 512 MiB (1 GiB recommended).
  The installer adds boot files to an existing FAT filesystem or formats a
  blank EFI partition as FAT32. Leave space for kernels and future updates.
- BIOS requires an unformatted BIOS boot partition of at least 1 MiB. GRUB
  writes to this partition and the disk boot sector.

The installer rechecks the layout before formatting. It leaves other partitions
alone.

Ryoku starts first after the installation, and Windows is in its boot menu. If
Windows uses BitLocker, there is no such entry, because starting it that way
asks for the recovery key. Use the boot menu of your PC instead. Other Linux
systems on the disk stay installed but are not listed.

The live image also
enables compressed zram and automatically limits Nix build parallelism on
lower-memory machines; 8 GiB RAM is the tested minimum for the default full
desktop installation.

### Import existing NixOS flake

Import mode is deliberately conservative. It copies the selected flake into the
new system, adds only the `ryoku` flake input, and leaves the imported modules,
users, packages, desktop policy and nixpkgs input under the user's ownership.
The source directory is never edited in place.

For disk safety, the imported tree must contain a root
`hardware-configuration.nix`; the installer replaces that file with hardware
configuration generated for the new machine. Filesystem/disk declarations
outside that file are rejected instead of guessing whether old UUIDs are safe.
If the flake exposes more than one `nixosConfiguration`, the host must be chosen
explicitly.

## Installed `/etc/nixos`

The canonical installed config comes from [`../iso-configs`](../iso-configs):

```text
/etc/nixos/
├── flake.nix
├── configuration.nix
├── hardware-configuration.nix
├── install-values.nix
├── pkgs.nix
├── ryoku.nix
├── hardware/
│   └── gpu/
│       ├── common.nix
│       ├── nvidia.nix
│       ├── amd.nix
│       └── intel.nix
└── modules/
    └── module-example.nix
```

Only `install-values.nix` and `hardware-configuration.nix` are machine-specific.
The other files stay clean and user-editable. The installed `flake.nix` keeps
moving branch URLs for Nixpkgs (`nixos-unstable`) and Ryoku (`main`).
The generated `flake.lock` pins the revisions tested in the release image.
Use `ryoku update` after installation.

Rebuild an installed system with:

```bash
sudo nixos-rebuild switch --flake /etc/nixos#ryoku
```

## Build

From the repository root:

```bash
nix build .#ryoku-iso
```
or
```bash
nix build .#ryoku-iso-offline
```

The resulting local ISO is under `result/iso/`. Its name carries the channel and the
source revision, for example
`ryoku-nixos-0.103.5-beta.20-main-586140e-x86_64-linux.iso`.
`.#ryoku-iso-stable` is a compatibility alias for the same image.

To test an installation next to Windows from the first key press to booting both
systems, on a virtual disk (needs KVM, takes a few minutes):

```bash
nix build .#ryoku-installer-vm-test
```

To build the newest `main` without a checkout:

```bash
nix build github:Ryoku-dev/Ryoku-on-NixOS/main#ryoku-iso
```

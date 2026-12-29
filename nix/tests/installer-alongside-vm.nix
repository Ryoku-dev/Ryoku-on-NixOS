# Installs through the real wizard next to a stand-in Windows, on a virtual
# disk, and boots both systems from the result. Needs KVM, so it is a package
# instead of a flake check:
#   nix build .#ryoku-installer-vm-test
{ pkgs, nixpkgs, ryokuInstall }:

let
  inherit (pkgs) lib;
  profiles = [ "niri" "niri-zen" "hyprland" "hyprland-zen" "umbriel" "umbriel-zen" ];

  # The installed system: the offline disk layout without the desktop.
  target = (nixpkgs.lib.nixosSystem {
    system = pkgs.stdenv.hostPlatform.system;
    modules = [
      ../iso/offline-hardware.nix
      "${nixpkgs}/nixos/modules/testing/test-instrumentation.nix"
      "${nixpkgs}/nixos/modules/profiles/minimal.nix"
      {
        boot.loader.systemd-boot.enable = true;
        boot.loader.timeout = 5;
        networking.hostName = "";
        hardware.enableRedistributableFirmware = lib.mkForce false;
        system.stateVersion = "26.11";
      }
    ];
  }).config.system.build.toplevel;

  # Prints a line when started, so the test can tell that "Windows" booted.
  windowsScript = pkgs.writeText "startup.nsh" ''
    @echo -off
    echo STAND-IN WINDOWS STARTED
    stall 30000000
  '';
  windowsTable = pkgs.writeText "windows.sfdisk" ''
    label: gpt
    1 : start=2048, size=204800, type=C12A7328-F81F-11D2-BA4B-00A0C93EC93B, name="EFI system partition"
    2 : start=206848, size=32768, type=E3C9E316-0B5C-4DB8-817D-F92DF00215AE, name="Microsoft reserved partition"
    4 : start=107472896, size=1433600, type=DE94BBA4-06D1-4D40-A16A-BFD50179D6AC, attrs="RequiredPartition GUID:63"
    3 : start=239616, size=8388601, type=EBD0A0A2-B9E5-4433-87C0-68B6B72699C7, name="Basic data partition"
  '';
in
pkgs.testers.runNixOSTest {
  name = "ryoku-installer-alongside";

  nodes.live = { ... }: {
    imports = [ ../iso/profile.nix ];
    virtualisation = {
      useBootLoader = true;
      useEFIBoot = true;
      memorySize = 3072;
      cores = 4;
      diskSize = 6144;
      emptyDiskImages = [ (52 * 1024) ];
      resolution = { x = 1280; y = 800; };
      # The defaults without bootindex, which makes the virtual firmware forget
      # every boot entry an operating system adds.
      qemu.drives = lib.mkForce [
        {
          name = "root";
          file = ''"$NIX_DISK_IMAGE"'';
          deviceExtraOpts.serial = "root";
        }
        { name = "windows"; file = "$(pwd)/empty0.qcow2"; }
      ];
    };
    boot.loader.systemd-boot.enable = true;
    boot.loader.timeout = 0;
    boot.supportedFilesystems.ntfs = true;
    nix.settings.experimental-features = [ "nix-command" "flakes" ];
    nix.settings.substituters = lib.mkForce [ ];
    users.users.nixos = {
      isNormalUser = true;
      extraGroups = [ "wheel" ];
      initialHashedPassword = "";
    };
    security.sudo.wheelNeedsPassword = false;
    services.getty.autologinUser = "nixos";
    environment.systemPackages = [ ryokuInstall pkgs.dosfstools pkgs.ntfs3g pkgs.jq pkgs.efibootmgr ];
    environment.etc = {
      "windows/table".source = windowsTable;
      "windows/startup.nsh".source = windowsScript;
      "windows/shell.efi".source = "${pkgs.edk2-uefi-shell}/shell.efi";
      "ryoku/source".source = pkgs.emptyDirectory;
      "ryoku/offline/flake.lock".text = "{}";
    } // lib.concatMapAttrs (_: name: {
      "ryoku/offline/profiles/${name}/system".source = target;
      "ryoku/offline/profiles/${name}/reserved-users".text = "root\n";
    }) (lib.genAttrs profiles lib.id);
  };

  testScript = ''
    import time
    from datetime import timedelta

    DISK = "/dev/vdb"

    def press(*keys):
        for key in keys:
            live.send_key(key)
            time.sleep(0.4)

    def shot(name):
        time.sleep(1)
        live.screenshot(name)

    def windows_untouched(where):
        live.succeed("udevadm settle")
        now = live.succeed(f"sfdisk --dump {DISK} | grep '^/dev/'").splitlines()
        for entry in entries:
            assert entry in now, f"{where}: partition entry changed: {entry}"
        assert len(now) == len(entries) + 2, now
        assert live.succeed(hash_command) == hashes, f"{where}: Windows data changed"

    live.start()
    live.wait_for_unit("multi-user.target")

    with subtest("Prepare a Windows disk with free space before recovery"):
        # Entries are out of disk order and C: ends off the 1 MiB grid.
        live.succeed(
            f"sfdisk {DISK} < /etc/windows/table",
            "udevadm settle",
            f"mkfs.vfat -F 32 -n SYSTEM {DISK}1",
            f"dd if=/dev/urandom of={DISK}2 bs=1M count=16",
            f"mkfs.ntfs -Q -L Windows {DISK}3",
            f"mkfs.ntfs -Q -L Recovery {DISK}4",
            f"mkdir -p /esp /win && mount {DISK}1 /esp && mkdir -p /esp/EFI/Microsoft/Boot",
            "cp /etc/windows/shell.efi /esp/EFI/Microsoft/Boot/bootmgfw.efi",
            "cp /etc/windows/startup.nsh /esp/EFI/Microsoft/Boot/startup.nsh",
            f"umount /esp && mount -t ntfs3 {DISK}3 /win",
            "dd if=/dev/urandom of=/win/photos.bin bs=1M count=300 && umount /win",
            "sync && udevadm trigger --settle",
        )
        hash_command = f"sha256sum {DISK}1 {DISK}2 {DISK}3 {DISK}4"
        hashes = live.succeed(hash_command)
        entries = live.succeed(f"sfdisk --dump {DISK} | grep '^/dev/'").splitlines()
        assert len(entries) == 4, entries

    with subtest("Go through the wizard with the keyboard"):
        # It opened before the disk was ready, so open it again.
        live.succeed("rm -f /tmp/.ryoku-iso-installer-started; systemctl restart getty@tty1")
        live.wait_until_succeeds("pgrep -u nixos -f ryoku-install")
        time.sleep(4)
        shot("01-welcome")
        press("ret")
        live.send_chars("tokyo", delay=timedelta(seconds=0.1))
        shot("02-timezone")
        press("ret")
        shot("03-kernel")
        press("ret", "ret")
        shot("04-disk")
        press("ret")
        shot("05-storage")
        press("ret", "ret", "ret")
        live.send_chars("hunter22", delay=timedelta(seconds=0.1))
        press("ret")
        live.send_chars("hunter22", delay=timedelta(seconds=0.1))
        press("ret")
        time.sleep(3)
        shot("06-review")
        press("left", "ret")
        time.sleep(3)
        shot("07-install")
        journal = "/home/nixos/.local/state/ryoku/installer/ryoku-iso-*.log"
        live.wait_until_succeeds(f"grep -qE '@@RYOKU_DONE|failed' {journal}", timeout=timedelta(minutes=5))
        print(live.succeed(f"tail -n 60 {journal}"))
        live.succeed(f"grep -q @@RYOKU_DONE {journal}")
        time.sleep(3)
        shot("08-done")
        windows_untouched("after the installation")
        print(live.succeed("efibootmgr"))

    with subtest("The firmware starts Ryoku, now and later"):
        for boot in ("first", "second"):
            live.shutdown()
            live.start()
            live.wait_for_unit("multi-user.target")
            assert "RYOKU_ROOT" in live.succeed("findmnt -no LABEL /"), boot
        live.succeed("findmnt /boot")
        assert "Tokyo" in live.succeed("readlink /etc/localtime")
        windows_untouched("after booting Ryoku")
        print(live.succeed("bootctl list --no-pager"))

    with subtest("The boot menu starts Windows"):
        live.succeed("bootctl set-oneshot windows.conf")
        live.shutdown()
        live.start()
        live.wait_for_console_text("STAND-IN WINDOWS STARTED", timeout=timedelta(minutes=2))
  '';
}

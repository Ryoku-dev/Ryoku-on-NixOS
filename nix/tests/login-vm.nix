# Boots the real Ryoku desktop in a VM whose GPU driver arrives late, as it can
# on a laptop with two GPUs, and checks the login screen and sessions started
# from a text console. Needs KVM, so it is a package instead of a flake check:
#   nix build .#ryoku-login-vm-test
{ pkgs, ryokuNixosModule }:

let
  inherit (pkgs) lib;
in
pkgs.testers.runNixOSTest {
  name = "ryoku-login";
  node.pkgsReadOnly = false;
  node.specialArgs = {
    inputs = { };
    install = import ../iso/offline-values.nix // {
      hostname = "ryoku";
      compositor = "niri";
      kernel = "latest";
    };
  };

  nodes.machine = { config, ... }: {
    imports = [
      ryokuNixosModule
      ../iso-configs/ryoku.nix
      ../iso-configs/configuration.nix
    ];
    disabledModules = [ ../iso-configs/hardware-configuration.nix ];

    virtualisation = {
      memorySize = 6144;
      cores = 6;
      diskSize = 4096;
      resolution = { x = 1280; y = 800; };
      # Plain firmware graphics first, as on a PC.
      qemu.options = [
        "-vga none"
        "-device virtio-vga"
        "-drive if=pflash,format=raw,unit=0,readonly=on,file=${pkgs.OVMF.fd}/FV/OVMF_CODE.fd"
      ];
    };
    boot.loader.systemd-boot.enable = lib.mkForce false;
    boot.loader.grub.enable = lib.mkForce false;
    # The test loads the GPU driver itself, after the login screen started.
    boot.blacklistedKernelModules = [ "virtio_gpu" ];
    boot.initrd.availableKernelModules = lib.mkForce [
      "virtio_pci" "virtio_blk" "virtio_net" "9p" "9pnet_virtio" "virtiofs" "overlay" "ext4"
    ];
    users.users.ryoku = {
      hashedPasswordFile = lib.mkForce null;
      password = "ryoku";
    };
  };

  testScript = ''
    def user(command):
        return (
            "su -s /bin/sh ryoku -c 'export HOME=/home/ryoku XDG_RUNTIME_DIR=/run/user/1000 "
            "DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus; " + command + "'"
        )

    greeter = "pgrep -x weston && pgrep -f '/bin/sddm-greeter-qt[6] '"

    machine.start()

    with subtest("the login screen runs in Ryoku's greeter"):
        machine.wait_until_succeeds(greeter, timeout=60)
        machine.succeed("pgrep -af weston | grep -- '--config=/tmp/ryoku-greeter'")

    with subtest("a GPU driver that arrives late does not lose the login screen"):
        machine.succeed("modprobe virtio_gpu")
        machine.sleep(5)
        machine.wait_until_succeeds(greeter, timeout=60)

    with subtest("a console login sets up the desktop"):
        machine.send_key("ctrl-alt-f3")
        machine.wait_until_succeeds("pgrep -x agetty -a | grep tty3", timeout=30)
        machine.sleep(2)
        machine.send_chars("ryoku\n")
        machine.wait_until_succeeds("pgrep -x login", timeout=30)
        machine.sleep(2)
        machine.send_chars("ryoku\n")
        for path in ["niri/config.kdl", "hypr/hyprland.lua", "umbriel/config.toml"]:
            machine.wait_until_succeeds(f"test -s /home/ryoku/.config/{path}", timeout=60)

    with subtest("a lost login screen does not take the console away"):
        machine.succeed("pkill -x weston")
        machine.wait_until_succeeds("journalctl -b -t ryoku-greeter-guard | grep restarting", timeout=60)
        machine.sleep(5)
        machine.succeed("grep -qx tty3 /sys/class/tty/tty0/active")
        machine.fail("pgrep -x weston")

    with subtest("a session from the console replaces old compositor handles"):
        machine.wait_until_succeeds("pgrep -u ryoku -x fish", timeout=30)
        machine.succeed(user("systemctl --user set-environment UMBRIEL_SOCKET=/old RYOKU_WM=umbriel"))
        machine.send_chars("NIRI_SOCKET=/new WAYLAND_DISPLAY=wayland-9 ryoku-nix-session-start\n")
        machine.wait_until_succeeds(user("systemctl --user is-active ryoku-session.target"), timeout=90)
        environment = machine.succeed(user("systemctl --user show-environment"))
        for line in ["NIRI_SOCKET=/new", "XDG_CURRENT_DESKTOP=niri", "XDG_SESSION_TYPE=wayland"]:
            assert line in environment.splitlines(), f"{line} missing in:\n{environment}"
        assert "UMBRIEL_SOCKET" not in environment and "RYOKU_WM=" not in environment, environment

    with subtest("leaving the console brings the login screen back"):
        machine.succeed("chvt 1")
        machine.wait_until_succeeds(greeter, timeout=60)

    with subtest("a session that crashes returns to the login screen"):
        machine.sleep(10)
        machine.send_chars("ryoku\n")
        machine.wait_until_succeeds("journalctl -b | grep 'session opened for user ryoku' | grep sddm", timeout=30)
        machine.wait_until_succeeds("pgrep -x niri", timeout=60)
        machine.succeed("pkill -KILL -x niri")
        machine.wait_until_succeeds(greeter, timeout=60)
  '';
}

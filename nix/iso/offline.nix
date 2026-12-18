{ self, pkgs, lib, offlineSystem, ... }:
{
  boot.kernelPackages = pkgs.linuxPackages_latest;
  system.installer.channel.enable = false;
  boot.supportedFilesystems.zfs = false;
  isoImage.squashfsCompression = "zstd -Xcompression-level 12";
  environment.systemPackages = [ pkgs.fastfetch ];
  environment.etc = {
    "ryoku/offline/system".source = offlineSystem;
    "ryoku/offline/flake.lock".text = builtins.toJSON (import ./offline-lock.nix { inherit self lib; });
    "ryoku/offline/install-values.nix".source = ./offline-values.nix;
    "ryoku/offline/hardware-configuration.nix".source = ./offline-hardware.nix;
  };
}

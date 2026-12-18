{ self, pkgs, lib, offlineProfiles, ... }:
{
  boot.kernelPackages = pkgs.linuxPackages_latest;
  system.installer.channel.enable = false;
  boot.supportedFilesystems.zfs = false;
  isoImage.squashfsCompression = "zstd -Xcompression-level 12";
  environment.systemPackages = [ pkgs.fastfetch ];
  environment.etc =
    {
      "ryoku/offline/flake.lock".text = builtins.toJSON (import ./offline-lock.nix { inherit self lib; });
      "ryoku/offline/hardware-configuration.nix".source = ./offline-hardware.nix;
    }
    // lib.concatMapAttrs (compositor: profile: {
      "ryoku/offline/profiles/${compositor}/system".source = profile.system;
      "ryoku/offline/profiles/${compositor}/install-values.nix".text =
        lib.generators.toPretty { multiline = true; } profile.values;
    }) offlineProfiles;
}

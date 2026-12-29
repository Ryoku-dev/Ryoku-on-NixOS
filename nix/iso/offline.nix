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
    }
    // lib.concatMapAttrs (name: profile: {
      "ryoku/offline/profiles/${name}/system".source = profile.system;
      "ryoku/offline/profiles/${name}/reserved-users".text =
        lib.concatLines profile.reservedUsers;
    }) offlineProfiles;
}

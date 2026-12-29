# Generic UEFI profile for the prebuilt offline generation.
# Build input only: never install this as /etc/nixos/hardware-configuration.nix.
# Its overrides would stay active after the first rebuild.
{ lib, pkgs, ... }:
{
  boot.initrd.availableKernelModules = [
    "ahci" "nvme" "vmd" "xhci_pci" "usb_storage" "uas" "sd_mod"
    "virtio_pci" "virtio_blk" "virtio_scsi" "virtio_ring" "virtio"
  ];
  boot.loader.efi.canTouchEfiVariables = lib.mkForce false;
  fileSystems."/" = {
    device = "/dev/disk/by-label/RYOKU_ROOT";
    fsType = "ext4";
  };
  # A shared ESP must keep its existing filesystem label. Resolve the selected
  # GPT ID at boot without rebuilding this generation on the live system.
  services.udev.extraRules = ''
    SUBSYSTEM=="block", ENV{DEVTYPE}=="partition", ENV{ID_PART_ENTRY_UUID}=="?*", PROGRAM=="${pkgs.gnugrep}/bin/grep -Fxiq $env{ID_PART_ENTRY_UUID} /etc/ryoku/esp-partuuid", SYMLINK+="ryoku-esp"
  '';
  fileSystems."/boot" = {
    device = "/dev/ryoku-esp";
    fsType = "vfat";
    options = [ "umask=0077" ];
  };
  # The installer links /etc/localtime to the zone chosen there. The first
  # rebuild takes over with the value it wrote to install-values.nix.
  time.timeZone = lib.mkForce null;
  hardware.enableRedistributableFirmware = true;
  hardware.graphics.enable32Bit = lib.mkForce false;

  # Keep screenshot OCR without shipping a gigabyte of language models.
  nixpkgs.overlays = [ (_: prev: {
    tesseract = prev.tesseract.override { enableLanguages = [ "eng" "osd" ]; };
  }) ];
}

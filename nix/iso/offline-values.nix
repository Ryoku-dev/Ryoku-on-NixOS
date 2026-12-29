{
  hostname = ""; # The installer supplies /etc/hostname for the prebuilt generation.
  username = "ryoku";
  firmware = "uefi";
  gpuVendors = [ ];
  timeZone = "UTC";
  locale = "en_US.UTF-8";
  keyboardLayout = "us";
  browser = "firefox";
  shell = "fish";
  optionalApps = [ "prompt" "fastfetch" ];
}

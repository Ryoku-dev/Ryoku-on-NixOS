# Managed defaults for Ryoku on NixOS.
# Desktop choices made by the installer live in install-values.nix.
{ install, lib, ... }:

{
  programs.ryoku = {
    enable = true;
    hyperionPackages.enable = lib.mkIf (install.compositor == "umbriel") true;
    defaultCompositor = install.compositor;
    browser = install.browser;
    shell = install.shell;
    optionalApps = install.optionalApps;
    updateFlake = "/etc/nixos";
  };
}

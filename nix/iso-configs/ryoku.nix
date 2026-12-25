# Managed defaults for Ryoku on NixOS.
# Desktop choices made by the installer live in install-values.nix.
{ install, ... }:

{
  programs.ryoku = {
    enable = true;
    defaultCompositor = install.compositor;
    browser = install.browser;
    shell = install.shell;
    optionalApps = install.optionalApps;
    updateFlake = "/etc/nixos";

    # All system-wide Ryoku applications are opt-in.
    apps = {
      ryomanager.enable = false;
      ryoni.enable = false;
      ryotunes.enable = false;
      ryoport.enable = false;
      ryofiles.enable = false;
      hikari.enable = false;
    };
  };
}

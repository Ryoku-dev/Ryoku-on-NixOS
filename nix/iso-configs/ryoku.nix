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

    # Ryoku applications shipped system-wide. RyoManager is the only one
    # enabled by default; the rest stay opt-in until the user enables them.
    apps = {
      ryomanager.enable = true;
      ryoni.enable = false;
      ryotunes.enable = false;
      ryoport.enable = false;
    };
  };
}

{ pkgs, ryofilesSrc, ryokuQmlRuntime, quickshell }:

# Use the same Quickshell and QML modules as the desktop.
pkgs.callPackage (ryofilesSrc + "/nix/package.nix") {
  inherit ryokuQmlRuntime quickshell;
}

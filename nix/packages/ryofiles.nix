{ pkgs, ryofilesSrc, ryokuQmlRuntime, quickshell }:

# Use the same Quickshell and QML modules as the desktop.
(pkgs.callPackage (ryofilesSrc + "/nix/package.nix") {
  inherit ryokuQmlRuntime quickshell;
}).overrideAttrs (old: {
  # The pinned Qt lacks Accessible.expanded. Either binding prevents the
  # asynchronous MainWindow component from compiling, leaving a blank shell.
  postPatch = old.postPatch + ''
    substituteInPlace quickshell/RecipeStep.qml \
      --replace-fail 'Accessible.expanded: root.opened' ""
    substituteInPlace quickshell/RecipePane.qml \
      --replace-fail 'Accessible.expanded: root._adding' ""
  '';
})

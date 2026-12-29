{ pkgs, ryofilesSrc, ryokuQmlRuntime, quickshell }:

# Use the same Quickshell and QML modules as the desktop.
(pkgs.callPackage (ryofilesSrc + "/nix/package.nix") {
  inherit ryokuQmlRuntime quickshell;
}).overrideAttrs (old: {
  # The pinned Qt lacks Accessible.expanded. A binding to it prevents
  # the asynchronous MainWindow component from compiling, leaving a blank shell.
  postPatch = old.postPatch + ''
    find quickshell -name '*.qml' -exec \
      sed -i '/^ *Accessible\.expanded: /d' {} +

    # Nix refuses access lists in every build, so skip the tests that set one.
    # Upstream runs them on its own CI.
    sed -i 's|^\(\t*\)t\.Fatalf("setxattr |\1if err == unix.EOPNOTSUPP {\n\1\tt.Skip("no access lists here")\n\1}\n&|' \
      backend/*_test.go
    # The build sandbox has no /usr/bin.
    sed -i 's|/usr/bin/cat |${pkgs.coreutils}/bin/cat |g' backend/*_test.go
  '';
})

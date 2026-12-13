{ pkgs, src, upstreamQml, lithic, ui }:

let
  qmlRoot = "lib/qt-6/qml";

  blobsWithText = (import (src + "/nix/packages/ryoku-blobs.nix") {
    inherit pkgs src qmlRoot;
  }).overrideAttrs (old: {
    installPhase = old.installPhase + ''
      cp -a qml/Ryoku/Text "$out/${qmlRoot}/Ryoku/"
      rm -f "$out/${qmlRoot}/Ryoku/Text/"*.qrc
    '';
  });
in
pkgs.runCommand "ryoku-hyperion-qml-runtime" { } ''
  cp -a ${upstreamQml}/. "$out/"
  chmod u+w "$out/${qmlRoot}"
  chmod -R u+w "$out/${qmlRoot}/Lithic"
  rm -rf "$out/${qmlRoot}/Lithic"
  cp -a ${lithic}/${qmlRoot}/Lithic "$out/${qmlRoot}/Lithic"
  chmod -R u+w "$out/${qmlRoot}/Ryoku/Ui"
  chmod u+w "$out/${qmlRoot}/Ryoku"
  rm -rf "$out/${qmlRoot}/Ryoku/Ui"
  cp -a ${ui}/${qmlRoot}/Ryoku/Ui "$out/${qmlRoot}/Ryoku/Ui"
  chmod u+w "$out/${qmlRoot}/Ryoku/Ui" "$out/${qmlRoot}/Ryoku/Ui/Singletons"

  mkdir -p "$out/${qmlRoot}/Ryoku/Ui/lib"
  cp -a ${src}/ryoku/ui/lib/*.js "$out/${qmlRoot}/Ryoku/Ui/lib/"
  cp -a ${src}/ryoku/ui/Singletons/*.js "$out/${qmlRoot}/Ryoku/Ui/Singletons/"

  cp -a ${blobsWithText}/${qmlRoot}/Ryoku/Text "$out/${qmlRoot}/Ryoku/"

  test -f "$out/${qmlRoot}/Ryoku/Ui/lib/spectrum.js"
  test -f "$out/${qmlRoot}/Ryoku/Ui/Singletons/buspath.js"
  test -f "$out/${qmlRoot}/Ryoku/Text/qmldir"
''

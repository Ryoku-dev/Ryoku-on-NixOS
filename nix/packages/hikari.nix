{ pkgs, hikari }:

let
  inherit (pkgs) lib;
in
pkgs.buildGo127Module {
  pname = "hikari";
  inherit (hikari.packages.${pkgs.stdenv.hostPlatform.system}.hikari) version;
  src = hikari.outPath;
  vendorHash = null;
  subPackages = [ "cmd/hikari" "cmd/hikarid" ];

  nativeBuildInputs = [ pkgs.pkg-config pkgs.qt6.wrapQtAppsHook ];
  buildInputs = [ pkgs.qt6.qtbase pkgs.qt6.qtdeclarative ];
  nativeCheckInputs = [ pkgs.python3 ];
  dontWrapQtApps = true;

  # The window is a separate Go module and embeds artwork from ../packaging.
  postBuild = ''
    make -C window build
  '';

  postInstall = ''
    install -Dm755 window/build/hikari-ui scripts/hikari-app scripts/hikari-update -t "$out/bin"
    install -Dm644 packaging/hikari.svg "$out/share/icons/hicolor/scalable/apps/hikari.svg"
    install -Dm644 packaging/hikari.desktop "$out/share/applications/hikari.desktop"
    substituteInPlace "$out/share/applications/hikari.desktop" \
      --replace-fail 'Exec=hikari-ui' "Exec=$out/bin/hikari-app"
    install -Dm644 packaging/hikarid.service "$out/lib/systemd/user/hikarid.service"
    substituteInPlace "$out/lib/systemd/user/hikarid.service" \
      --replace-fail /usr/bin/hikarid "$out/bin/hikarid"
    substituteInPlace "$out/bin/hikari-app" "$out/bin/hikari-update" \
      --replace-fail '#!/usr/bin/env bash' '#!${pkgs.runtimeShell}'
    # wrapQtApp/makeCWrapper exports NIXPKGS_QT6_QML_IMPORT_PATH, but Qt6 reads QML2_IMPORT_PATH.
    wrapQtApp "$out/bin/hikari-ui" \
      --prefix QML2_IMPORT_PATH : "${pkgs.qt6.qtdeclarative}/lib/qt-6/qml"
    wrapProgram "$out/bin/hikarid" --prefix PATH : ${lib.makeBinPath [ pkgs.python3 ]}
    wrapProgram "$out/bin/hikari-app" --prefix PATH : ${lib.makeBinPath [ pkgs.coreutils pkgs.systemd pkgs.procps pkgs.util-linux ]}
  '';

  meta = {
    description = "Native game launcher with a Go daemon and Qt Quick window";
    homepage = "https://github.com/Ryoku-dev/hikari";
    license = lib.licenses.gpl3Plus;
    mainProgram = "hikari-app";
    platforms = lib.platforms.linux;
  };
}

{ pkgs }:

let
  inherit (pkgs) lib;
  version = "0.10.5";
  src = pkgs.fetchFromGitHub {
    owner = "Ryoku-dev";
    repo = "hikari";
    tag = "v${version}";
    hash = "sha256-j2d01jWdrKADEulkj4rhjxd4mPymiItfTtx/z3lVMU0=";
  };

  # build.rs needs the Python rules next to the native crate.
  filegraph = pkgs.rustPlatform.buildRustPackage rec {
    pname = "amethyst-filegraph";
    inherit src version;
    cargoRoot = "internal/mods/backend/native/amethyst_filegraph";
    buildAndTestSubdir = cargoRoot;
    cargoHash = "sha256-PGyUuwwU44/0lHfHEipgi5TxGyXbdDPar/mDqHLFsgM=";
    nativeBuildInputs = [ pkgs.python3 ];
    # nixpkgs makes rusqlite link the system SQLite instead of its bundled copy.
    buildInputs = [ pkgs.sqlite ];
    installPhase = ''
      install -Dm755 target/*/release/libamethyst_filegraph.so "$out/lib/amethyst_filegraph.abi3.so"
    '';
  };
  modPython = pkgs.python3.withPackages (ps: with ps; [
    py7zr pillow lz4 zstandard requests pyyaml keyring jeepney msgpack bsdiff4
    cryptography secretstorage certifi xxhash
  ]);
in
pkgs.buildGo127Module {
  pname = "hikari";
  inherit src version;
  passthru.cargoDeps = filegraph.cargoDeps;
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
    wrapProgram "$out/bin/hikarid" --prefix PATH : ${lib.makeBinPath [ modPython ]} \
      --set-default HIKARI_FILEGRAPH "${filegraph}/lib/amethyst_filegraph.abi3.so"
    wrapProgram "$out/bin/hikari-app" --prefix PATH : ${lib.makeBinPath [ pkgs.coreutils pkgs.systemd pkgs.procps pkgs.util-linux ]}
  '';

  doInstallCheck = true;
  installCheckPhase = ''
    export HOME="$TMPDIR" HIKARI_BACKEND_SRC="$PWD/internal/mods/backend/src"
    export HIKARI_BACKEND_EXT="${filegraph}/lib/amethyst_filegraph.abi3.so"
    ${modPython}/bin/python3 -B - <<'PY'
    import runpy
    bridge = runpy.run_path('internal/mods/bridge/modbridge.py')
    report = bridge['cmd_doctor']({})
    assert report['available'], report
    from Utils.filegraph.native import require_native
    require_native()
    PY
  '';

  meta = {
    description = "Native game launcher with a Go daemon and Qt Quick window";
    homepage = "https://github.com/Ryoku-dev/hikari";
    license = lib.licenses.gpl3Plus;
    mainProgram = "hikari-app";
    platforms = lib.platforms.linux;
  };
}

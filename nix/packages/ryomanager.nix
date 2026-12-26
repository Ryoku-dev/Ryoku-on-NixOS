{ pkgs }:

let
  version = "0.6.31";
in
pkgs.buildGoModule {
  pname = "ryomanager";
  inherit version;
  src = pkgs.fetchFromGitHub {
    owner = "Ryoku-dev";
    repo = "ryomanager";
    tag = "v${version}";
    hash = "sha256-xE9Ip7mw+MURo9Sf47vUvr0H5GSuWq7DCKStQR4B5YM=";
  };

  vendorHash = "sha256-Jjb2/ob4HZ95UT2ohVlDsIIjfkZvK1xd5nmiDdfUzlg=";
  subPackages = [ "." ];

  nativeBuildInputs = [
    pkgs.pkg-config
    pkgs.qt6.qtbase
    pkgs.qt6.wrapQtAppsHook
  ];

  buildInputs = [
    pkgs.qt6.qtbase
    pkgs.qt6.qtdeclarative
    pkgs.qt6.qtsvg
    pkgs.qt6.qtwayland
  ];

  # Only the application needs moc and the embedded QML resources.
  overrideModAttrs = _: { preBuild = ""; };
  preBuild = ''
    # updates.go embeds VERSION, which can lag behind the release tag.
    echo '${version}' > VERSION
    make generate
  '';

  doCheck = false;

  postInstall = ''
    ln -s ryomanager "$out/bin/ryoku-manager"
    install -Dm644 build/appicon.png "$out/share/icons/hicolor/512x512/apps/ryomanager.png"
    install -Dm644 packaging/ryomanager.desktop "$out/share/applications/ryomanager.desktop"
    install -Dm644 LICENSE "$out/share/licenses/ryomanager/LICENSE"
  '';

  meta = {
    description = "Ryoku-native system task manager";
    homepage = "https://github.com/Ryoku-dev/ryomanager";
    license = pkgs.lib.licenses.gpl3Plus;
    platforms = [ "x86_64-linux" ];
    mainProgram = "ryomanager";
  };
}

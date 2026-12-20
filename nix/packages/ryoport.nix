{ pkgs }:

let
  version = "2.0.6";
in
pkgs.buildGoModule {
  pname = "ryoport";
  inherit version;
  src = pkgs.fetchFromGitHub {
    owner = "Ryoku-dev";
    repo = "ryoport";
    tag = "v${version}";
    hash = "sha256-At7UGaHb28E+xEiceS3uYnNjdJeTRgKHsMPri8Tb3PA=";
  };
  vendorHash = null;

  nativeBuildInputs = with pkgs; [
    pkg-config
    makeWrapper
  ];

  buildInputs = with pkgs; [
    wayland
    libxkbcommon
    libGL
    libglvnd
    vulkan-headers
    vulkan-loader
    libx11
    libxcursor
    libxfixes
    libxi
    libxrandr
    libxcb
  ];

  buildPhase = ''
    runHook preBuild
    make build RYOPORT_VERSION="${version}" RYOPORT_PRERELEASE=false
    runHook postBuild
  '';

  # buildGoModule's own check phase relies on helpers from the build
  # phase replaced above, so run the suite the way the Makefile does.
  checkPhase = ''
    runHook preCheck
    HOME="$TMPDIR" make test
    runHook postCheck
  '';

  installPhase = ''
    runHook preInstall
    make SKIP_BUILD=1 DESTDIR="$out" PREFIX= install
    mv "$out/bin/ryoport" "$out/bin/.ryoport-unwrapped"
    rm "$out/bin/ryovm" "$out/bin/ryossh" "$out/bin/ryovm-mon" "$out/bin/ryovm-fetch"
    for command in ryoport ryovm ryossh ryovm-mon ryovm-fetch; do
      makeWrapper "$out/bin/.ryoport-unwrapped" "$out/bin/$command" \
        --argv0 "$command" \
        --prefix PATH : ${pkgs.lib.makeBinPath [ pkgs.openssh pkgs.libsecret pkgs.xdg-utils pkgs.xdg-terminal-exec ]}
    done
    runHook postInstall
  '';

  meta = {
    description = "Fleet dashboard for machines, servers and consoles";
    homepage = "https://github.com/ryoku-dev/ryoport";
    license = pkgs.lib.licenses.gpl3Plus;
    mainProgram = "ryoport";
    platforms = [ "x86_64-linux" ];
  };
}

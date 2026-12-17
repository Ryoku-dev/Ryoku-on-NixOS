{ pkgs, src }:
pkgs.stdenv.mkDerivation {
  pname = "ryoku-hub-helpers";
  version = "unstable";
  src = src + "/ryoku";

  nativeBuildInputs = [ pkgs.pkg-config pkgs.wayland-scanner ];
  buildInputs = [ pkgs.wayland pkgs.libxkbcommon pkgs.pipewire pkgs.ffmpeg pkgs.libdrm ];

  dontBuild = true;
  installPhase = ''
    sh hub/input/build.sh "$out/bin/ryoku-hub-input"
    sh hub/stream/build.sh "$out/bin/ryoku-hub-stream"
  '';
}

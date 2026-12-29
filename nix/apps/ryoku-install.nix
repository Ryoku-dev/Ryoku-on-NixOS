{ pkgs, backend }:

let
  # Names only. The full locale archive would add over 200 MB to the image.
  locales = pkgs.runCommand "ryoku-install-locales" { } ''
    sed -n 's|^\([^/ ]*\.UTF-8\)/UTF-8.*|\1|p' ${pkgs.glibcLocales}/share/i18n/SUPPORTED > "$out"
    grep -Fxq en_US.UTF-8 "$out"
  '';
in
pkgs.buildGo126Module {
  pname = "ryoku-install";
  version = "unstable";

  src = ../installer/tui;

  vendorHash = "sha256-a19DqwmKl8Cjkh+2oEsxtyqsr1adofnNz0mv0SYvCAg=";

  nativeBuildInputs = [ pkgs.makeWrapper ];

  postInstall = ''
    if [ -x "$out/bin/ryoku-nix-installer" ]; then
      mv "$out/bin/ryoku-nix-installer" "$out/bin/ryoku-install"
    elif [ ! -x "$out/bin/ryoku-install" ]; then
      echo "ryoku-install: Go build did not produce the expected installer binary" >&2
      exit 1
    fi

    wrapProgram "$out/bin/ryoku-install" \
      --set RYOKU_INSTALL_BACKEND "${backend}/bin/ryoku-install-backend" \
      --set RYOKU_ZONEINFO_DIR "${pkgs.tzdata}/share/zoneinfo" \
      --set RYOKU_XKB_RULES "${pkgs.xkeyboard_config}/share/X11/xkb/rules/base.lst" \
      --set RYOKU_LOCALES "${locales}" \
      --prefix PATH : "${pkgs.lib.makeBinPath [ pkgs.ckbcomp pkgs.coreutils pkgs.curl pkgs.kbd pkgs.networkmanager pkgs.util-linux pkgs.whois ]}"
  '';

  meta = {
    description = "Ryoku's interactive NixOS installer";
    mainProgram = "ryoku-install";
    platforms = pkgs.lib.platforms.linux;
  };
}

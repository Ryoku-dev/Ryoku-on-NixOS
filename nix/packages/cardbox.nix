# Generate separate read-only mount lists. Never expose a package closure, the
# whole store, or Qt's unfiltered import tree to a received card.
{ pkgs, desktopData, backend }:
let
  inherit (pkgs) weston mesa qt6;
  fonts = pkgs.writeText "cardbox-fonts.conf" ''
    <fontconfig><dir>/fonts</dir><cachedir>/tmp/font-cache</cachedir></fontconfig>
  '';
  runtime = pkgs.runCommand "ryoku-cardbox-runtime" { } ''
    set -euo pipefail
    mkdir -p "$out"/{qml,plugins}
    # Resolve only trusted build inputs, including the plugins loaded via dlopen.
    libraries() {
      ${pkgs.glibc.bin}/bin/ldd "$@" > deps
      if grep 'not found' deps >&2; then exit 1; fi
      awk '$2 == "=>" && $3 ~ /^\/nix\/store\// {print $3}
           $1 ~ /^\/nix\/store\// && (NF == 2 || $2 == "=>") {print $1}' deps | sort -u
    }
    w=${weston}/lib
    modules=( "$w"/libweston-*/{headless,wayland}-backend.so "$w"/weston/kiosk-shell.so )
    printf '%s\n' "''${modules[@]}" > "$out/weston.libs"
    libraries ${weston}/bin/weston "''${modules[@]}" >> "$out/weston.libs"

    # Only the direct files of each permitted module, never child imports.
    for mod in $(sed -n '/^var cardboxModules = /,/^$/p' ${backend}/cardbox.go | grep -oE '"[A-Za-z0-9./]+"' | tr -d '"'); do
      case "$mod" in
        Qt5Compat*) root=${qt6.qt5compat} ;;
        QtQuick3D*) root=${qt6.qtquick3d} ;;
        QtMultimedia) root=${qt6.qtmultimedia} ;;
        *) root=${qt6.qtdeclarative} ;;
      esac
      dir="$root/lib/qt-6/qml/$mod"
      if test -f "$dir"; then
        install -Dm444 "$dir" "$out/qml/$mod"
        continue
      fi
      echo "Preparing $mod"
      test -f "$dir/qmldir"
      mkdir -p "$out/qml/$mod"
      find "$dir" -maxdepth 1 -type f -exec cp -t "$out/qml/$mod" {} +
    done
    test -f "$out/qml/QtQuick/qmldir"
    cd ${qt6.qtbase}/lib/qt-6/plugins
    for plugin in platforms/libqwayland.so wayland-shell-integration/libxdg-shell.so \
      wayland-graphics-integration-client/libqt-plugin-wayland-egl.so \
      imageformats/{libqjpeg,libqgif}.so; do
      install -Dm555 "$plugin" "$out/plugins/$plugin"
    done
    cd - >/dev/null
    cp ${qt6.qtimageformats}/lib/qt-6/plugins/imageformats/libqwebp.so "$out/plugins/imageformats"
    mesa=( ${mesa}/lib/{libEGL_mesa.so.0,dri/swrast_dri.so} )
    printf '%s\n' "''${mesa[@]}" > "$out/qt.libs"
    libraries ${qt6.qtdeclarative}/bin/qml "''${mesa[@]}" $(find "$out" -name '*.so') >> "$out/qt.libs"
  '';
in ''
  cp ${../tests/cardbox_test.go} nix_cardbox_test.go
  patch -p1 < ${../patches/cardbox-nixos.patch}
  substituteInPlace cardbox.go cardboxrun.go nix_cardbox_test.go \
    --replace-quiet '{{bwrapBin}}' '${pkgs.bubblewrap}/bin' \
    --replace-quiet '{{runtime}}' '${runtime}' \
    --replace-quiet '{{weston}}' '${weston}/bin/weston' \
    --replace-quiet '{{qml}}' '${qt6.qtdeclarative}/bin/qml' \
    --replace-quiet '{{host}}' '${desktopData}/share/ryoku/config/quickshell/hub/cardbox' \
    --replace-quiet '{{xkb}}' '${pkgs.xkeyboard_config}/share/X11/xkb' \
    --replace-quiet '{{fonts}}' '${pkgs.dejavu_fonts}/share/fonts' \
    --replace-quiet '{{config}}' '${fonts}' \
    --replace-quiet '{{mesa}}' '${mesa}'
''

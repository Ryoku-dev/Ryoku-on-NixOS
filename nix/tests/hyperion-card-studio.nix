{ pkgs, desktopData }:

pkgs.runCommand "ryoku-hyperion-card-studio-check" {
  nativeBuildInputs = [ pkgs.nodejs ];
} ''
  set -euo pipefail
  hub="${desktopData}/share/ryoku/config/quickshell/hub"
  test -s "$hub/studio/shell.qml"
  test -s "$hub/studio/StudioBody.qml"
  test -s "$hub/pages/RyokuAccount.qml"
  test -s "$hub/pages/KeepsakePage.qml"
  test -s "$hub/components/about/TradingCard.qml"
  test -s "$hub/art/maintainers/aethctl.png"
  test -s "${desktopData}/share/applications/ryoku-card-studio.desktop"
  test -s "${desktopData}/share/ryoku/config/starship/layouts/pill.toml"
  grep -Fq 'Exec=ryoku-shell studio open' "${desktopData}/share/applications/ryoku-card-studio.desktop"
  node --test "$hub"/registry/rarity*.test.mjs "$hub"/KeepsakeSequence.test.mjs
  touch "$out"
''

{ pkgs, desktopData }:

pkgs.runCommand "ryoku-hyperion-card-studio-check" {
  nativeBuildInputs = [ pkgs.nodejs ];
} ''
  set -euo pipefail
  hub="${desktopData}/share/ryoku/config/quickshell/hub"
  test -s "$hub/studio/shell.qml"
  test -s "$hub/studio/StudioBody.qml"
  test -s "$hub/pages/RyokuAccount.qml"
  if grep -Fq 'OniStore {' "$hub/pages/RyokuAccount.qml"; then
    echo "The account page depends on a removed QML type" >&2
    exit 1
  fi
  editor="$hub/components/about/CardEditor.qml"
  test "$(grep -c '^    Component.onCompleted:' "$editor")" -eq 1
  grep -A1 '^    Component.onCompleted:' "$editor" | grep -Fq 'Changes.ensureStore("card", Qt.resolvedUrl("CardStore.qml"))'
  grep -Fq 'return c.id === root.selectedBar;' "$hub/components/shells/ShellCatalog.qml"
  node --test "$hub"/components/shells/{gallery,media,components,split-picks}.test.mjs
  test -s "$hub/pages/KeepsakePage.qml"
  test -s "$hub/components/about/TradingCard.qml"
  test -s "$hub/art/maintainers/aethctl.png"
  test -s "${desktopData}/share/applications/ryoku-card-studio.desktop"
  test -s "${desktopData}/share/ryoku/config/starship/layouts/pill.toml"
  grep -Fq 'Exec=ryoku-shell studio open' "${desktopData}/share/applications/ryoku-card-studio.desktop"
  test -s "$hub/pages/Achievements.qml"
  test -s "$hub/pages/PointsShop.qml"
  test -s "$hub/art/maintainers/key-c418.mp3"
  test -s "$hub/pages/KeepsakeSoundtrack.qml"
  test -s "$hub/assets/rewards/black-prism.gif"
  grep -Fq 'singleton Progression Progression.qml' "$hub/Singletons/qmldir"
  grep -Fq '"points-shop"' "$hub/registry/registry.js"
  node --test "$hub"/registry/rarity*.test.mjs "$hub"/registry/progression*.test.mjs "$hub"/KeepsakeSequence.test.mjs
  touch "$out"
''

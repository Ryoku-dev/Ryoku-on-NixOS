{ pkgs, desktopData, upstreamBackend, hubBackend, quickshell, qmlRuntime }:

pkgs.runCommand "ryoku-hyperion-card-studio-check" {
  nativeBuildInputs = [ pkgs.nodejs pkgs.jq pkgs.go pkgs.stdenv.cc ];
} ''
  set -euo pipefail
  hub="${desktopData}/share/ryoku/config/quickshell/hub"
  # Exercise the actual Hub dispatcher and clipboard path, not the host clipboard.
  export HOME="$TMPDIR/home" XDG_DATA_HOME="$TMPDIR/data" XDG_CONFIG_HOME="$TMPDIR/config"
  mkdir -p "$HOME" bin
  # Generate both prints with the pinned upstream encoder, not the packaged Hub.
  cp -r --no-preserve=mode ${upstreamBackend} encoder
  cat >encoder/clipboard_fixture_test.go <<'EOF'
  package main
  import ("os"; "testing")
  func TestClipboardFixtures(t *testing.T) {
      author := codedDesign{kind: 2, cardID: [8]byte{15, 19}, threads: 24, name: "Arch208"}
      for i, scene := range []string{"pond", "city"} {
          data, err := os.ReadFile(savedEdition(t, author, byte(i)))
          if err != nil { t.Fatal(err) }
          if err := os.WriteFile("../"+scene+".png", data, 0600); err != nil { t.Fatal(err) }
      }
  }
  EOF
  (cd encoder && go test -mod=vendor -run '^TestClipboardFixtures$' .)
  cat >bin/wl-paste <<'EOF'
  #!${pkgs.runtimeShell}
  [[ "$*" == *image/png ]] || exit 1
  cat "$CARD"
  EOF
  chmod +x bin/wl-paste
  export PATH="$PWD/bin:$PATH"
  cli=${hubBackend}/bin/ryoku-hub
  CARD="$PWD/pond.png" "$cli" cards add --clipboard | jq -e '.name == "Arch208" and .scene.preset == "pond"'
  CARD="$PWD/city.png" "$cli" cards add --clipboard | jq -e '.scene.preset == "city" and (.editions | length) == 2'
  # Nested QML loaders can fail even when QuickShell says Configuration Loaded.
  export XDG_RUNTIME_DIR="$TMPDIR/runtime" QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software
  mkdir -m 700 "$XDG_RUNTIME_DIR"
  export QML_IMPORT_PATH="${pkgs.lib.makeSearchPath "lib/qt-6/qml" (with pkgs.qt6; [ qmlRuntime qtdeclarative qtquick3d qtmultimedia qtwayland qt5compat ])}"
  export QML2_IMPORT_PATH="$QML_IMPORT_PATH"
  export QT_PLUGIN_PATH="${pkgs.qt6.qtimageformats}/lib/qt-6/plugins:${pkgs.qt6.qtbase}/lib/qt-6/plugins"
  # A busy CI builder took more than ten seconds to load the Studio.
  status=0
  PATH="${hubBackend}/bin:$PATH" timeout 60 ${quickshell}/bin/qs -p "$hub/studio/shell.qml" >studio.log 2>&1 || status=$?
  if [[ $status != 124 ]] || ! grep -q 'Configuration Loaded' studio.log ||
      grep -Eq 'is not a type|Type .* unavailable|ReferenceError|TypeError|Unsupported image format|is not installed' studio.log; then
    cat studio.log >&2
    exit 1
  fi
  test -s "$hub/cardbox/Host.qml"
  test -s "$hub/shaders/scene.frag.qsb"
  # Some tests also read the backend and the translations, next to the Hub in
  # the source tree.
  mkdir -p tree/hub tree/i18n
  cp -r --no-preserve=mode "$hub" tree/hub/quickshell
  ln -s ${upstreamBackend} tree/hub/backend
  ln -s ${upstreamBackend}/../../i18n/catalog tree/i18n/catalog
  source="$PWD/tree/hub/quickshell"
  node --test "$source"/schema/card-sharing.test.mjs "$source"/components/about/*.test.mjs \
    "$source"/studio/editor/*.test.mjs "$source"/studio/panels/{MusicDialog,StudioImport,VideoDialog}.test.mjs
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
  # Exercise the packaged bar gallery, including a split install without its bar.
  export XDG_STATE_HOME="$TMPDIR/state"
  mkdir -p "$XDG_STATE_HOME/ryoku/store"
  cat >"$XDG_STATE_HOME/ryoku/store/shells.json" <<'EOF'
  {"schema":1,"fallback":"orpheus","items":[
    {"category":"subshells","id":"orpheus","source":"shipped"},
    {"category":"subshells","id":"standalone","standaloneBar":true,"componentsOnly":true},
    {"category":"subshells","id":"partial","standaloneBar":true,"parts":["dock"]}
  ]}
  EOF
  cat >bars.qml <<EOF
  import QtQuick
  import Quickshell
  ShellRoot {
      Loader {
          id: catalog
          source: "file://$hub/components/shells/ShellCatalog.qml"
      }
      Timer {
          running: true; repeat: true; interval: 100
          onTriggered: {
              const tiles = catalog.item?.tiles || [];
              if (tiles.length === 2 && tiles.some(t => t.id === "orpheus")
                      && tiles.some(t => t.id === "standalone" && t.action === "use"))
                  Qt.quit();
          }
      }
  }
  EOF
  timeout 60 ${quickshell}/bin/qs -p "$PWD/bars.qml" >bars.log 2>&1 || { cat bars.log >&2; exit 1; }
  node --test "$hub"/components/shells/{gallery,media,components,split-picks}.test.mjs
  test -s "$hub/pages/KeepsakePage.qml"
  test -s "$hub/components/about/TradingCard.qml"
  test -s "$hub/art/maintainers/aethctl.png"
  test -s "${desktopData}/share/applications/ryoku-card-studio.desktop"
  test -s "${desktopData}/share/ryoku/config/starship/layouts/pill.toml"
  grep -Fq 'Exec=ryoku-shell studio open' "${desktopData}/share/applications/ryoku-card-studio.desktop"
  test -s "$hub/art/maintainers/key-c418.mp3"
  test -s "$hub/pages/KeepsakeSoundtrack.qml"
  node --test "$hub"/registry/rarity*.test.mjs "$hub"/KeepsakeSequence.test.mjs
  touch "$out"
''

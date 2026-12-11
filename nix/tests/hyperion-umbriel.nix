{ pkgs, compositor, materializer, slimMaterializer, provider, hyprlandProvider, niriProvider, cli }:

pkgs.runCommand "ryoku-hyperion-umbriel-check" {
  nativeBuildInputs = [ compositor materializer provider hyprlandProvider niriProvider cli pkgs.jq ];
} ''
  export HOME="$TMPDIR/home" XDG_RUNTIME_DIR="$TMPDIR/run"
  export XDG_CONFIG_HOME="$HOME/.config"
  mkdir -pm700 "$HOME" "$XDG_RUNTIME_DIR"

  for wm in hyprland niri umbriel; do
    ryoku-wm-$wm caps | jq -e --arg wm "$wm" '
      (.supports | index("windowPlace") != null) == ($wm != "umbriel") and
      (.supports | index("stackingLayout") != null) == ($wm == "umbriel")
    '
  done
  ryoku-materialize
  config="$XDG_CONFIG_HOME/umbriel"
  validate() {
    umbriel config validate -c "$config/config.toml" --json | jq -e '.valid == true'
  }
  validate
  for leaf in settings rebinds; do test -s "$config/$leaf.toml"; done

  for leaf in user monitors keyboard gpu; do
    echo "# personal $leaf" >> "$config/$leaf.toml"
    cp "$config/$leaf.toml" "$TMPDIR/$leaf.toml"
  done
  ryoku-materialize
  validate
  for leaf in user monitors keyboard gpu; do
    cmp "$TMPDIR/$leaf.toml" "$config/$leaf.toml"
  done

  chmod 400 "$config/user.toml"
  ryoku-materialize
  test "$(stat -c %a "$config/user.toml")" = 400
  RYOKU_WM_EXPERIMENTAL=1 ryoku materialize
  validate
  ${slimMaterializer}/bin/ryoku-materialize
  validate
  cmp "$TMPDIR/user.toml" "$config/user.toml"
  (
    export HOME="$TMPDIR/slim-home" XDG_CONFIG_HOME="$TMPDIR/slim-home/.config"
    mkdir -p "$HOME"
    ${slimMaterializer}/bin/ryoku-materialize
    test ! -e "$XDG_CONFIG_HOME/umbriel"
  )
  cp "$config/rebinds.toml" "$TMPDIR/rebinds.toml"
  echo 'null' > "$TMPDIR/broken.json"
  if ryoku-wm-umbriel apply "$TMPDIR/broken.json"; then exit 1; fi
  cmp "$TMPDIR/rebinds.toml" "$config/rebinds.toml"
  touch "$out"
''

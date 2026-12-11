{ pkgs, compositor, materializer, provider }:

pkgs.runCommand "ryoku-hyperion-umbriel-check" {
  nativeBuildInputs = [ compositor materializer provider pkgs.jq ];
} ''
  export HOME="$TMPDIR/home" XDG_RUNTIME_DIR="$TMPDIR/run"
  export XDG_CONFIG_HOME="$HOME/.config"
  mkdir -pm700 "$HOME" "$XDG_RUNTIME_DIR"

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

  cp "$config/rebinds.toml" "$TMPDIR/rebinds.toml"
  echo 'null' > "$TMPDIR/broken.json"
  if ryoku-wm-umbriel apply "$TMPDIR/broken.json"; then exit 1; fi
  cmp "$TMPDIR/rebinds.toml" "$config/rebinds.toml"
  touch "$out"
''

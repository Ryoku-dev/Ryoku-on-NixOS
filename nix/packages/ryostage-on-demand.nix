# Apply the same runtime policy to the local and pinned Hyperion helper recipes.
{ pkgs, nixpkgs }:
let
  source = {
    type = "github";
    owner = "NixOS";
    repo = "nixpkgs";
    inherit (nixpkgs) rev narHash;
  };
  runtime = pkgs.writeText "ryostage-runtime.nix" ''
    let
      source = builtins.fetchTree (builtins.fromJSON ${builtins.toJSON (builtins.toJSON source)});
      pkgs = import source { system = "${pkgs.stdenv.hostPlatform.system}"; };
    in pkgs.python3.withPackages (ps: [ ps.rembg ps.numpy ps.pillow ps.scipy ])
  '';
  setup = ''
    state="''${XDG_STATE_HOME:-$HOME/.local/state}/ryoku/ryostage"
    runtime="$state/nix-runtime"
    runtime_ready() {
      [[ -x "$runtime/bin/python3" && -f "$state/runtime-version" &&
         "$(<"$state/runtime-version")" == "${runtime}" ]]
    }
    case "''${1:-}" in
      install|depth-install|cut|depth|inpaint)
        if ! runtime_ready; then
          mkdir -p "$state"
          (
            "${pkgs.util-linux}/bin/flock" 9
            if ! runtime_ready; then
              echo "Preparing Ryostage runtime..." >&2
              nix --extra-experimental-features 'nix-command flakes' build --file "${runtime}" --out-link "$runtime"
              echo "${runtime}" > "$state/runtime-version"
            fi
          ) 9>"$state/runtime.lock"
        fi
        ;;
    esac
    python="$runtime/bin/python3"
  '';
in
helperPkgs: phase:
let
  # Nix preserves string dependencies even when a substitution removes the
  # last reference. Drop only the old Stage environment from the build inputs.
  oldPython = helperPkgs.python3.withPackages (ps: [ ps.rembg ps.numpy ps.pillow ps.scipy ]);
  oldPath = builtins.unsafeDiscardStringContext (toString oldPython);
  context = removeAttrs (builtins.getContext phase) (builtins.attrNames (builtins.getContext (toString oldPython)));
  lines = pkgs.lib.splitString "\n" (builtins.unsafeDiscardStringContext phase);
  stripped = pkgs.lib.concatStringsSep "\n" (builtins.filter
    (line: !(pkgs.lib.hasInfix "--replace-fail '@PYTHON@'" line ||
             pkgs.lib.hasInfix "--replace-fail '@STAGE_BIN@'" line))
    lines);
in
assert pkgs.lib.assertMsg (pkgs.lib.hasInfix ''python="@PYTHON@"'' phase
  && pkgs.lib.hasInfix ''export PATH="@STAGE_BIN@:'' phase
  && pkgs.lib.hasInfix oldPath phase && !(pkgs.lib.hasInfix oldPath stripped))
  "Ryostage wrapper changed upstream";
builtins.replaceStrings
  [ ''python="@PYTHON@"'' ''export PATH="@STAGE_BIN@:'' ]
  [ setup ''export PATH="$runtime/bin:'' ]
  (builtins.appendContext stripped context)

# Nest this checkout's locked graph under the installed host's ryoku input.
# A relative path input needs no hash; clean releases use the tested commit.
{ self, lib }:
let
  lock = builtins.fromJSON (builtins.readFile ../../flake.lock);
  rebase = _: node: node // lib.optionalAttrs (node ? inputs) {
    inputs = lib.mapAttrs (_: ref:
      if builtins.isList ref then [ "ryoku" ] ++ ref else ref
    ) node.inputs;
  };
  nodes = lib.mapAttrs rebase lock.nodes;
  github = { type = "github"; owner = "Ryoku-dev"; repo = "Ryoku-on-NixOS"; };
  local = { type = "path"; path = "./ryoku-source"; };
  source = if self ? rev then {
    original = github // { ref = "main"; };
    locked = github // { inherit (self) rev narHash lastModified; };
  } else {
    original = local;
    locked = local;
    parent = [ ];
  };
in
assert lock.version == 7 && !(nodes ? ryoku);
lock // {
  nodes = nodes // {
    ryoku = nodes.${lock.root} // source;
    ${lock.root}.inputs = {
      ryoku = "ryoku";
      nixpkgs = [ "ryoku" "nixpkgs" ];
    };
  };
}

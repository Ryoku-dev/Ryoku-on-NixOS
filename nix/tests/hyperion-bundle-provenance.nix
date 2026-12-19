# Evaluation-only checks of the Hyperion bundles. Store paths are compared
# instead of package names, so a renamed or rebuilt derivation cannot pass.
{
  pkgs,
  hyperionRyoku,
  hyperionShell,
  hyperionRyogami,
  hyperionHelpers,
  hyperionHub,
  hyperionRyoget,
  hyperionDesktopData,
  hyperionQmlRuntime,
  hyperionWmHyprland,
  hyperionWmNiri,
  hyperionCli,
  hyperionRyostore,
  hyperionOptionalApps,
  hyperionRetired,
  hyperionModuleApps,
  hyperionPackages,
  bridges,
  fullBundle,
  niriBundle,
}:
let
  inherit (pkgs) lib;

  out = p: if builtins.isAttrs p then p.outPath else toString p;
  outs = map out;
  sorted = list: lib.sort builtins.lessThan (outs list);
  has = list: p: lib.elem (out p) (outs list);

  # The imported attrset must reproduce the pinned flake's outputs exactly.
  reproduced = {
    shell = "ryoku-shell";
    cli = "ryoku-cli";
    hub = "ryoku-hub";
    desktopData = "ryoku-desktop-data";
    qml = "ryoku-qml";
    wmHyprland = "ryoku-wm-hyprland";
    wmNiri = "ryoku-wm-niri";
    ryostore = "ryoku-ryostore";
    ryogami = "ryoku-ryogami";
    ryoport = "ryoport";
    bundle = "ryoku-desktop";
  };

  mismatched = lib.filter
    (attr: hyperionRyoku.${attr}.outPath != hyperionPackages.${reproduced.${attr}}.outPath)
    (lib.attrNames reproduced);

  bridgeCount = lib.length bridges;
  niriPaths = niriBundle.paths;
  niriComponents = lib.drop bridgeCount niriPaths;
  fullComponents = lib.drop bridgeCount fullBundle.paths;
  upstreamPaths = hyperionRyoku.bundle.paths;
  without = drop: lib.filter (p: !(lib.elem (out p) (outs drop)));

  # Upstream's bundle without the apps RyoMarket manages and retired ones.
  expectedFull = map
    (p: if out p == out hyperionRyoku.shell then hyperionShell
        else if out p == out hyperionRyoku.ryogami then hyperionRyogami
        else if out p == out hyperionRyoku.helpers then hyperionHelpers
        else if out p == out hyperionRyoku.cli then hyperionCli
        else if out p == out hyperionRyoku.ryostore then hyperionRyostore
        else if out p == out hyperionRyoku.hub then hyperionHub
        else if out p == out hyperionRyoku.ryoget then hyperionRyoget
        else if out p == out hyperionRyoku.desktopData then hyperionDesktopData
        else if out p == out hyperionRyoku.qml then hyperionQmlRuntime
        else if out p == out hyperionRyoku.wmHyprland then hyperionWmHyprland
        else if out p == out hyperionRyoku.wmNiri then hyperionWmNiri else p)
    (without (hyperionOptionalApps ++ hyperionRetired ++ hyperionModuleApps) upstreamPaths);

  # Core shell, CLI, Hub, Ryogami, Niri and the core v2 apps.
  required = with hyperionRyoku; [
    paletteBridge
    livewall
    skwdPaper
  ] ++ [ hyperionRyoget hyperionDesktopData hyperionShell hyperionHelpers hyperionQmlRuntime hyperionWmNiri ];
in

assert lib.assertMsg (mismatched == [ ])
  "Hyperion attrset diverges from the pinned flake outputs: ${toString mismatched}";

# The NixOS bridges come first in both bundles.
assert outs (lib.take bridgeCount niriPaths) == outs bridges;
assert outs (lib.take bridgeCount fullBundle.paths) == outs bridges;

assert lib.assertMsg (sorted fullComponents == sorted expectedFull)
  "full Hyperion bundle no longer matches upstream's bundle without the optional apps";
assert has fullComponents hyperionWmHyprland;
assert out hyperionWmHyprland == out hyperionRyoku.wmHyprland;
assert out hyperionWmNiri == out hyperionRyoku.wmNiri;
assert !(has fullComponents hyperionRyoku.qml);

# Niri-only is exactly that minus wmHyprland.
assert lib.assertMsg
  (sorted niriComponents == sorted (without [ hyperionWmHyprland ] expectedFull))
  "Niri-only Hyperion bundle no longer matches upstream's bundle without wmHyprland";

# Optional and retired apps are never part of the system.
assert lib.all (p: !(has fullComponents p) && !(has niriComponents p))
  (hyperionOptionalApps ++ hyperionRetired ++ hyperionModuleApps);

assert !(has niriPaths hyperionRyoku.wmHyprland);
assert !(has niriPaths hyperionWmHyprland);
assert !(has niriPaths hyperionRyoku.hyprPlugins);
assert lib.all (has niriComponents) required;
assert has niriComponents hyperionRyogami;
assert !(has niriComponents hyperionRyoku.ryogami);
assert has fullComponents hyperionRyogami;
assert !(has fullComponents hyperionRyoku.ryogami);
assert has fullComponents hyperionHelpers && has niriComponents hyperionHelpers;
assert !(has fullComponents hyperionRyoku.helpers) && !(has niriComponents hyperionRyoku.helpers);
assert has fullComponents hyperionShell && has niriComponents hyperionShell;
assert !(has fullComponents hyperionRyoku.shell) && !(has niriComponents hyperionRyoku.shell);
assert has fullComponents hyperionRyoget && has niriComponents hyperionRyoget;
assert !(has fullComponents hyperionRyoku.ryoget) && !(has niriComponents hyperionRyoku.ryoget);
assert has fullComponents hyperionHub && has niriComponents hyperionHub;
assert !(has fullComponents hyperionRyoku.hub) && !(has niriComponents hyperionRyoku.hub);
assert has fullComponents hyperionDesktopData && has niriComponents hyperionDesktopData;
assert !(has fullComponents hyperionRyoku.desktopData) && !(has niriComponents hyperionRyoku.desktopData);
assert has fullComponents hyperionCli && has niriComponents hyperionCli;
assert !(has fullComponents hyperionRyoku.cli) && !(has niriComponents hyperionRyoku.cli);
assert has fullComponents hyperionRyostore && has niriComponents hyperionRyostore;
assert !(has fullComponents hyperionRyoku.ryostore) && !(has niriComponents hyperionRyoku.ryostore);

pkgs.writeText "ryoku-hyperion-bundle-provenance-check" "ok\n"

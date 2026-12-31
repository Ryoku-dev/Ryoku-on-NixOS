{
  description = "Nix packaging for the Ryoku desktop";

  inputs = {
    ryokuUpstream.follows = "ryokuHyperion";
    # Updated with nix/sync/ryoku-commit by nix/sync/ryoku-sync.
    ryokuHyperion.url = "github:Ryoku-dev/ryoku/f90d8e5e4d2c63d9a2b6b2da69ac4b2ee80c9b7e";
    # One package set, so the shell, its QML plugins and ryoku-qs share a Qt.
    ryokuHyperion.inputs.nixpkgs.follows = "ryokuPackagesNixpkgs";
    ryokuHyperion.inputs.bibataMaterialSrc.follows = "bibataMaterialSrc";
    ryokuHyperion.inputs.skwdWall.inputs.nixpkgs.follows = "ryokuHyperion/nixpkgs";
    umbriel = {
      url = "github:noctalia-dev/umbriel/7bf60c5823f2bde80ea5878352dd399c1addbd62";
      inputs.nixpkgs.follows = "ryokuPackagesNixpkgs";
    };
    umbrielRyokuSrc = {
      url = "github:Ryoku-dev/ryoku/7561099c2c518c8796adaad7f321ff2bd993d270";
      flake = false;
    };
    ryofilesSrc = {
      url = "github:Ryoku-dev/ryofiles/0cf3af8bf8505d7a159fcfea0b8fe3a296778b76";
      flake = false;
    };
    ryomarket = {
      url = "github:Ryoku-dev/ryomarket/feature/hyperion-v2";
      inputs.nixpkgs.follows = "ryokuHyperion/nixpkgs";
      inputs.ryoku.follows = "ryokuHyperion";
    };
    ryostoreUnified = {
      url = "github:Ryoku-dev/ryostore-app/a4dc72d4520a9dabe627ac754c802008aed4bc38";
      flake = false;
    };

    # Compatibility input for existing consumers which follow their host
    # nixpkgs. Ryoku-owned packages deliberately do not build from this input.
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

    # Fixed package universe for Ryoku itself. Keeping this independent of the
    # host prevents fetchPnpmDeps and other fixed-output builders from changing
    # underneath a Ryoku release when the host updates nixos-unstable.
    ryokuPackagesNixpkgs.url =
      "github:NixOS/nixpkgs/1c89083e451e891152365b799595cf7790a43325";

    inirSrc = {
      url = "github:snowarch/iNiR/48cdcecb0f6089cfbb7019054602eab28e154b3b";
      flake = false;
    };

    # Both desktops use the same standalone skwd-paper binary.
    skwdWall.follows = "ryokuHyperion/skwdWall";

    hyprglassSrc = {
      url = "github:hyprnux/hyprglass/v1.1.1";
      flake = false;
    };

    bibataMaterialSrc = {
      url = "github:rtgiskard/bibata_cursor/f4ccfe8abb63fddc7b3ce51a866fd8378395cb3d";
      flake = false;
    };

    imgbordersSrc = {
      url = "github:feelyourwarmth/imgborders/master";
      flake = false;
    };
  };

  outputs = { self, umbriel, umbrielRyokuSrc, ryokuUpstream, ryokuHyperion, ryofilesSrc, ryomarket, ryostoreUnified, nixpkgs, ryokuPackagesNixpkgs, skwdWall, hyprglassSrc, bibataMaterialSrc, imgbordersSrc, inirSrc, ... }:
    let
      version =
        builtins.replaceStrings
          [ "\n" "\r" ]
          [ "" "" ]
          (builtins.readFile ./VERSION);

      system = "x86_64-linux";

      quickshellScreencopyFixOverlay = import ./nix/packages/quickshell-screencopy-overlay.nix;

      hyprDynamicCursorsOverlay = final: prev: {
        hyprlandPlugins = prev.hyprlandPlugins // {
          hypr-dynamic-cursors =
            prev.hyprlandPlugins.hypr-dynamic-cursors.overrideAttrs (_old: {
              version = "0-unstable-2026-10-05";

              src = final.fetchFromGitHub {
                owner = "VirtCode";
                repo = "hypr-dynamic-cursors";
                rev = "2a8d0b735328d874a78ca93b2f201649f712a74a";
                hash = "sha256-PSt/SRtemvsoGYNFJ7YLiXGxT8EJe3AhmGwt5Vt79aA=";
              };
            });
        };
      };

      pkgs = import ryokuPackagesNixpkgs {
        inherit system;
        overlays = [
          quickshellScreencopyFixOverlay
          hyprDynamicCursorsOverlay
        ];
      };

      skwdPaper = skwdWall.packages.${system}.skwd-paper;

      stageOnDemand = import ./nix/packages/ryostage-on-demand.nix {
        pkgs = hyperionPkgs;
        nixpkgs = ryokuHyperion.inputs.nixpkgs;
      };

      ryoku = import ./nix/packages {
        stageOnDemand = stageOnDemand pkgs;
        # The shared bridges ship in Hyperion too. Reuse its Python and system
        # libraries while keeping a single helper path for polkit and the CLI.
        bridgePkgs = hyperionPkgs;
        inherit
          pkgs
          hyprglassSrc
          bibataMaterialSrc
          imgbordersSrc
          skwdPaper
          version
          ;

        # A path: input includes .git, unlike the Git source used by CI.
        # Repository metadata and the installer's local Python bytecode cache
        # must not change package hashes or enter outputs.
        src = builtins.path {
          path = self;
          name = "source";
          filter = path: _type:
            path != "${self}/.git"
            && path != "${self}/nix/apps/__pycache__";
        };
      };

      ryokuDev = import ./nix/apps/ryoku-dev.nix {
        inherit pkgs ryoku;
        src = self;
      };

      ryokuMaterialize = import ./nix/apps/ryoku-materialize.nix {
        inherit pkgs ryoku;
      };

      # Hyperion onboarding. Also published as its own flake under
      # nix/bootstrap; both evaluate to this derivation.
      ryokuV2 = import ./nix/bootstrap/package.nix { inherit pkgs; };

      ryokuInstallBackend = import ./nix/apps/ryoku-install-backend.nix {
        inherit pkgs;
      };

      ryokuInstall = import ./nix/apps/ryoku-install.nix {
        inherit pkgs;
        backend = ryokuInstallBackend;
      };

      # Temporary composition test for the cross-repository migration.
      # The active NixOS module continues using the existing package set.
      ryokuUpstreamNixosBundle = pkgs.symlinkJoin {
        name = "ryoku-upstream-nixos-bundle";

        # The NixOS bridge must take precedence over upstream
        # helpers with the same executable names.
        paths = [
          ryoku.nixosSystemBridge
          ryoku.nixUpdate
          ryokuUpstream.packages.${system}.ryoku-desktop
        ];
      };

      # Hyperion's package universe: Ryoku's locked nixpkgs plus the quickshell
      # overlay its flake applies (identical to ours), so the derivations
      # imported below are the same ones the Hyperion flake exports.
      hyperionPkgs = import ryokuHyperion.inputs.nixpkgs {
        inherit system;
        overlays = [ quickshellScreencopyFixOverlay ];
      };

      hyperionRyoku = import ./nix/packages/hyperion-upstream.nix {
        inherit ryokuHyperion system;
        pkgs = hyperionPkgs;
      };

      # The upstream providers now include the window-placement contract.
      hyperionWmHyprland = hyperionRyoku.wmHyprland;
      hyperionWmNiri = hyperionRyoku.wmNiri;

      hyperionQuickshell = hyperionPkgs.quickshell.overrideAttrs (old: {
        patches = (old.patches or [ ]) ++ [ ./nix/patches/quickshell-desktop-scope.patch ];
      });
      hyperionQuickshellPath = builtins.replaceStrings
        [ (toString hyperionPkgs.quickshell) ] [ (toString hyperionQuickshell) ];
      hyperionCoverQml = hyperionPkgs.lib.makeSearchPath "lib/qt-6/qml" [
        hyperionQmlRuntime
        hyperionPkgs.qt6.qt5compat
        hyperionPkgs.qt6.qtmultimedia
      ];
      hyperionHelpers = hyperionRyoku.helpers.overrideAttrs (old: {
        # A compositor or a terminal can start the cover, and neither has the
        # shell unit's QML paths.
        installPhase = stageOnDemand hyperionPkgs (hyperionQuickshellPath old.installPhase) + ''
          wrapProgram "$out/bin/ryoku-reload-cover" \
            --prefix QML_IMPORT_PATH : "${hyperionCoverQml}" \
            --prefix QML2_IMPORT_PATH : "${hyperionCoverQml}" \
            --prefix QT_PLUGIN_PATH : "${hyperionPkgs.qt6.qtimageformats}/lib/qt-6/plugins"
        '';
        patches = (old.patches or [ ]) ++ [ ./nix/patches/hyperion-login-shell.patch ];
      });
      # nixpkgs' patchelf 0.19 corrupts some prebuilt binaries when it adds a
      # runpath: waifu2x and Ryoni's Node segfault at startup.
      patchelf015 = hyperionPkgs.patchelf.overrideAttrs {
        version = "0.15.2";
        src = hyperionPkgs.fetchurl {
          url = "https://github.com/NixOS/patchelf/releases/download/0.15.2/patchelf-0.15.2.tar.bz2";
          hash = "sha256-F3RfVkFZyOIo/EEtplogSLhGxLa0Igt3y/IkFuAvLXw=";
        };
      };
      hyperionWaifu2xFixed = hyperionRyoku.waifu2x.overrideAttrs (old: {
        nativeBuildInputs = [ patchelf015 ] ++ old.nativeBuildInputs;
      });
      # Swap it into Ryogami, dropping the build dependency on the broken one.
      hyperionWaifu2xPath = text: builtins.appendContext
        (builtins.replaceStrings [ (toString hyperionRyoku.waifu2x) ] [ (toString hyperionWaifu2xFixed) ]
          (builtins.unsafeDiscardStringContext text))
        (removeAttrs (builtins.getContext text)
          [ (builtins.unsafeDiscardStringContext hyperionRyoku.waifu2x.drvPath) ]);
      # Ryogami's tests race wall-clock timeouts, so a busy machine can fail them
      # at random. CI runs them (hyperionRyogamiTests); a user's rebuild must not.
      hyperionRyogamiTestCommand = "go test -skip '^TestE2E' ./...";
      hyperionRyogami = hyperionRyoku.ryogami.overrideAttrs (old: {
        installPhase = hyperionWaifu2xPath (hyperionQuickshellPath old.installPhase);
        postPatch = hyperionWaifu2xPath (old.postPatch or "") + ''
          substituteInPlace web/build.sh \
            --replace-fail '--libs gtk+-3.0' '--libs gio-unix-2.0 gtk+-3.0'
          patchShebangs web/build.sh
          mkdir -p ../quickshell/shell/modules
          ln -s ${ryokuHyperion}/ryoku/shell/quickshell/shell/modules/wallpaper \
            ../quickshell/shell/modules/wallpaper
        '';
        buildPhase =
          assert hyperionPkgs.lib.assertMsg
            (hyperionPkgs.lib.hasInfix hyperionRyogamiTestCommand old.buildPhase)
            "Hyperion Ryogami test invocation changed upstream";
          hyperionWaifu2xPath (builtins.replaceStrings [ hyperionRyogamiTestCommand ] [ "" ] old.buildPhase);
      });
      # The same source and test environment as the package, without its build.
      # A real bug fails every attempt; a lost race does not.
      hyperionRyogamiTests = hyperionRyogami.overrideAttrs (old: {
        pname = "ryoku-ryogami-tests";
        postPatch = old.postPatch + ''
          substituteInPlace daemon/web_test.go daemon/web_audio_test.go \
            --replace-fail '/bin/cat' '${hyperionPkgs.coreutils}/bin/cat'
          substituteInPlace daemon/library_import_test.go \
            --replace-fail 'filepath.Join("..", "..", "..", "apps", "dolphin"' \
              'filepath.Join("${ryokuHyperion}/ryoku/apps/dolphin"'
        '';
        buildPhase = hyperionWaifu2xPath (builtins.head (hyperionPkgs.lib.splitString hyperionRyogamiTestCommand hyperionRyoku.ryogami.buildPhase)) + ''
          passed=
          for attempt in 1 2 3; do
            if go test -p 1 -parallel 1 -skip '^(TestE2E.*|TestScanGeneratesThumb|TestScanSkipsFreshThumb|TestGenerateWeThumbReadsGIFFrame|TestWorkshopWatchCoalescesWriteBurst)$' ./...; then
              passed=1
              break
            fi
            echo "Ryogami tests failed on attempt $attempt of 3" >&2
          done
          [[ -n $passed ]]
        '';
        installPhase = "touch $out";
        dontFixup = true;
      });

      # Keep optional packages out of the upstream bundle. The NixOS module
      # selects desktop apps individually through programs.ryoku.apps.
      hyperionOptionalApps = with hyperionRyoku; [ ryotunes ryoport ryomanager waifu2x qmkHid ];
      # Deliver the standalone store through the existing module. The shell
      # still uses the legacy CLI for its internal runtime commands.
      hyperionRetired = [ hyperionRyoku.ryomotion ];
      hyperionModuleApps = [ ];
      lithicAppIcons = ./nix/assets/lithic-app-icons;
      # Replace package icons without rebuilding or changing the app binaries.
      withLithicIcon = package: name: iconID: sizes:
        hyperionPkgs.symlinkJoin {
          inherit (package) name meta;
          paths = [ package ];
          passthru = (package.passthru or { }) // hyperionPkgs.lib.optionalAttrs (package ? version) {
            inherit (package) version;
          };
          postBuild = ''
            destination="$out/share/icons/hicolor/scalable/apps/${iconID}.svg"
            rm -f "$destination"
            install -Dm644 "${lithicAppIcons}/${name}.svg" "$destination"
          '' + hyperionPkgs.lib.concatMapStringsSep "\n" (size: ''
            destination="$out/share/icons/hicolor/${toString size}x${toString size}/apps/${iconID}.png"
            rm -f "$destination"
            install -Dm644 "${lithicAppIcons}/${name}-${toString size}.png" "$destination"
          '') sizes;
        };
      hyperionRyoManager = import ./nix/packages/ryomanager.nix { pkgs = hyperionPkgs; };
      hyperionWaifu2x = withLithicIcon hyperionWaifu2xFixed "waifu2x-ncnn-vulkan" "waifu2x-ncnn-vulkan" [ ];
      hyperionQmkHid = withLithicIcon hyperionRyoku.qmkHid "qmk-hid" "qmk-hid" [ ];

      hyperionRyoMarket = (hyperionPkgs.callPackage "${ryostoreUnified}/nix/package.nix" {
        appsFlakeRef = "github:Ryoku-dev/Ryoku-on-NixOS/main";
        hyperionEdition = true;
        sourceRevision = ryostoreUnified.rev;
      }).overrideAttrs (old: {
        postInstall = (old.postInstall or "") + ''
          install -Dm644 "${lithicAppIcons}/ryostore.svg" "$out/share/icons/hicolor/scalable/apps/dev.ryoku.Ryomarket.svg"
        '';
      });
      hyperionRyoportPackage = import ./nix/packages/ryoport.nix { pkgs = hyperionPkgs; };

      # Upstream's bundle (Hyperion nix/packages/default.nix) without those.
      # The Niri-only bundle also drops wmHyprland.
      # ryoku-hyperion-bundle-provenance checks both against upstream.
      # Upstream's bundle lists store path strings, so compare by path.
      withoutPaths = drop: builtins.filter
        (p: !(builtins.elem (toString p) (map toString drop)));

      # Port af621bd5's deployed-provider switch and NixOS session discovery
      # into the pinned Hyperion binaries, including their vendored WM seam.
      hyperionChannelCli = ryoku.cli.overrideAttrs (old: {
        installPhase = builtins.replaceStrings
          [ (toString ryoku.desktopData) ]
          [ (toString hyperionDesktopData) ]
          old.installPhase;
      });

      hyperionCli = hyperionRyoku.cli.overrideAttrs (old: {
        postInstall = (old.postInstall or "") + ''
          mv "$out/bin/ryoku" "$out/bin/.ryoku-hyperion-entry"
          substitute ${./nix/scripts/ryoku-hyperion-cli} "$out/bin/ryoku" \
            --replace-fail '@bash@' "${hyperionPkgs.runtimeShell}" \
            --replace-fail '@native@' "${hyperionChannelCli}/bin/ryoku" \
            --replace-fail '@hyperion@' "$out/bin/.ryoku-hyperion-entry"
          chmod +x "$out/bin/ryoku"

          # Hyperion's host helper does not know about the NixOS phone module.
          # Route only phone actions through the NixOS-aware host CLI; keep
          # Hyperion's host implementation for the rest of its commands.
          mv "$out/bin/ryoku-host" "$out/bin/.ryoku-hyperion-host"
          substitute ${./nix/scripts/ryoku-hyperion-host} "$out/bin/ryoku-host" \
            --replace-fail '@bash@' "${hyperionPkgs.runtimeShell}" \
            --replace-fail '@native@' "${hyperionChannelCli}/bin/ryoku-host" \
            --replace-fail '@hyperion@' "$out/bin/.ryoku-hyperion-host"
          chmod +x "$out/bin/ryoku-host"
        '';
        postPatch = (old.postPatch or "") + ''
          cp ${./ryoku/cli/internal/sys/lithic.go} internal/sys/lithic.go
          substituteInPlace internal/keyboard/xkbrules.go \
            --replace-fail '/usr/share/X11/xkb' '${hyperionPkgs.xkeyboard_config}/share/X11/xkb'
        '';
        installPhase = builtins.replaceStrings
          [ (toString hyperionRyoku.desktopData) ]
          [ (toString hyperionDesktopData) ]
          old.installPhase;
        patches = (old.patches or [ ]) ++ [
          ./nix/patches/hyperion-cli-nixos.patch
          ./nix/patches/declarative-services.patch
        ];
        doCheck = true;
        checkPhase = ''
          runHook preCheck
          RYOKU_TEST_CLI="$PWD/ryoku" \
            bash ${./nix/tests/test-hyperion-wm-switch.sh}
          runHook postCheck
        '';
      });

      # NixOS follows the rolling catalogue and activates preset widget rosters.
      hyperionRyostore = hyperionRyoku.ryostore.overrideAttrs (old: {
        patches = (old.patches or [ ]) ++ [
          ./nix/patches/hyperion-ryostore-license.patch
          ./nix/patches/hyperion-ryostore-rolling-catalogue.patch
          ./nix/patches/hyperion-ryostore-widget-presets.patch
        ];
        postPatch = (old.postPatch or "") + ''
          substituteInPlace shell_kinds_test.go \
            --replace-fail 'filepath.Join("..", "..", "..", "shell", "quickshell", "shell", "components.json")' \
              '"${ryokuHyperion}/ryoku/shell/quickshell/shell/components.json"'
        '';
        doCheck = true;
        checkPhase = ''
          runHook preCheck
          go test -mod=vendor -run 'Test(NixOSRollingCatalogue|PresetEnablesWidgetRoster|ShellsApplyPresetNamingDesktopWidgetsAppliesTheRest|ShellCatalog|Legacy|ModifiedLegacy|ShellsRequire|ProductEntry|Unified|ExpiredSnapshot|RetainedLegacy|WarmCannot|ExplicitLegacy)' .
          runHook postCheck
        '';
      });

      # Mobile needs the synced Go backend, but can share Hyperion's runtime
      # and assets instead of pulling in a second complete desktop data tree.
      hyperionMobileHub = import ./nix/packages/ryoku-hub.nix {
        pkgs = hyperionPkgs;
        src = self;
        paletteBridge = hyperionRyoku.paletteBridge;
        desktopData = hyperionDesktopData;
      };

      # Keep Hyperion's prompt/cancellation behavior, but activate SDDM through
      # the NixOS helper instead of re-executing the mutable-host installer.
      hyperionHub = hyperionRyoku.hub.overrideAttrs (old: {
        postInstall = (old.postInstall or "") + ''
          mv "$out/bin/ryoku-hub" "$out/bin/ryoku-hub-hyperion"
          cat > "$out/bin/ryoku-hub" <<'EOF'
#!${hyperionPkgs.runtimeShell}
export PATH="${hyperionPkgs.lib.makeBinPath (with hyperionPkgs; [ glib qrencode zbar qt6.qtbase util-linux ])}:$PATH:${hyperionPkgs.wl-clipboard}/bin"
export GSETTINGS_SCHEMA_DIR="${hyperionPkgs.gsettings-desktop-schemas}/share/gsettings-schemas/${hyperionPkgs.gsettings-desktop-schemas.name}/glib-2.0/schemas"
case "$1" in
  mobile|phone) exec ${hyperionMobileHub}/bin/ryoku-hub "$@" ;;
  *) exec "''${0%/*}/ryoku-hub-hyperion" "$@" ;;
esac
EOF
          chmod +x "$out/bin/ryoku-hub"
        '';
        installPhase = builtins.replaceStrings
          [ (toString hyperionRyoku.desktopData) ]
          [ (toString hyperionDesktopData) ]
          old.installPhase;
        patches = (old.patches or [ ]) ++ [
          ./nix/patches/hyperion-hub-nixos.patch
          ./nix/patches/hyperion-hub-go-security.patch
          ./nix/patches/hyperion-hub-login-shell.patch
          ./nix/patches/hyperion-media-runtime-test.patch
        ];
        postPatch = (old.postPatch or "") + ''
          ${import ./nix/packages/cardbox.nix {
            pkgs = hyperionPkgs;
            desktopData = hyperionDesktopData;
            backend = ryokuHyperion + "/ryoku/hub/backend";
          }}
          substituteInPlace studiocardfile.go \
            --replace-fail '/usr/lib/qt6/bin/qsb' '${hyperionPkgs.qt6.qtshadertools}/bin/qsb'
          substituteInPlace studiorender.go \
            --replace-fail 'var tried []string' 'tried := []string{"${hyperionDesktopData}/share/ryoku/config/quickshell/hub/studio"}'
          substituteInPlace desktop_enum.go \
            --replace-fail '/usr/share/X11/xkb' '${hyperionPkgs.xkeyboard_config}/share/X11/xkb'
          substituteInPlace lock.go \
            --replace-fail 'exec.Command("pkexec", selfExe(), "lock", "apply-greeter", slug, strconv.FormatBool(clock24h))' \
              'exec.Command("pkexec", "/run/current-system/sw/bin/ryoku-sddm-theme-apply", slug, strconv.FormatBool(clock24h))'
          substituteInPlace lock_test.go \
            --replace-fail '#!/bin/sh' '#!${hyperionPkgs.runtimeShell}' \
            --replace-fail 'lock apply-greeter clockwork/tape false' \
              '/run/current-system/sw/bin/ryoku-sddm-theme-apply clockwork/tape false'
        '';
        doCheck = true;
        checkPhase = ''
          runHook preCheck
          go test -mod=vendor -run '^(TestSetLockSkin|TestMediaRuntimeResolvesOwnExecutable|TestNixCardboxRuntime|TestCardboxArgumentsAreLocked|TestCardboxModulesMatchTheCheck|TestShellSetEscalates)' .
          # Without the XKB rules, the pickers offer eight bare codes and no variants.
          ./ryoku-hub desktop layouts | grep -F '"name":"Portuguese (Brazil)"' >/dev/null
          ./ryoku-hub desktop variants us | grep -F '"code":"dvorak"' >/dev/null
          RYOKU_TEST_CLI=${hyperionCli}/bin/.ryoku-wrapped \
            RYOKU_TEST_HUB="$PWD/ryoku-hub" \
            bash ${./nix/tests/test-hyperion-wm-switch.sh}
          runHook postCheck
        '';
      });

      # Start from the NixOS Home page, which carries the computer facts component.
      hyperionDesktopData = hyperionRyoku.desktopData.overrideAttrs (old: {
        prePatch = (old.prePatch or "") + ''
          cp ${./ryoku/hub/quickshell/components/Home.qml} ryoku/hub/quickshell/components/Home.qml
          # 2.1 completes missing-store writes itself. Keep its one-shot callback;
          # older pins need the completion as well as the user-facing error.
          changes=ryoku/hub/quickshell/Singletons/Changes.qml
          error='root.setError(bind, "The settings store is not ready. Try reopening this page.", v, label, page);'
          if grep -Fq 'var ended = function (ok)' "$changes"; then
            substituteInPlace "$changes" --replace-fail \
              $'if (!h) {\n                ended(false);' \
              "if (!h) { $error ended(false);"
          else
            substituteInPlace "$changes" --replace-fail \
              $'if (!h)\n                break;\n            h.write(bind.key,' \
              "if (!h) { $error if (settled) settled(false); break; }"$'\n            h.write(bind.key,'
          fi
        '';
        patches = (old.patches or [ ]) ++ [
          ./nix/patches/hyperion-desktop-nixos.patch
          ./nix/patches/hyperion-tools-preview.patch
        ];
        postPatch = (old.postPatch or "") + ''
          # Retain the NixOS Qylock render-loop and DPMS fixes.
          lock=ryoku/lockscreen/qylock/quickshell-lockscreen/lock.sh
          cp "${self}/$lock" "$lock"

          phone=ryoku/shell/quickshell/shell/modules/kit/sections/phone
          # NixOS owns the unit declaratively. Start it on demand without
          # trying to enable a mutable upstream user unit.
          substituteInPlace "$phone/HubStore.qml" \
            --replace-fail '"enable", "--now", "ryoku-hub-mobile.service"' '"start", "ryoku-hub-mobile.service"'

          for file in \
            ryoku/hub/quickshell/pages/WindowBehaviour.qml \
            ryoku/hub/quickshell/registry/provider-map.js \
            ryoku/hub/quickshell/schema/window-behaviour.js \
            ryoku/shell/quickshell/shell/modules/bar/framebars/menus/MenuLayoutSwitcher.qml \
            ryoku/shell/quickshell/shell/modules/bar/framebars/widgets/LayoutControl.qml; do
            cp "${umbrielRyokuSrc}/$file" "$file"
          done
          hub=ryoku/hub/quickshell
          ${import ./nix/packages/ryoku-timezone-qml.nix "$hub/components/time-language/TimeZoneStore.qml"}
          cp -f ${./ryoku/hub/quickshell/pages/OniHelper.qml} "$hub/pages/OniHelper.qml"
          cp -f ${./ryoku/hub/quickshell/pages/oni-helper-guidance.js} "$hub/pages/oni-helper-guidance.js"
          cp -f ${./ryoku/hub/quickshell/schema/oni-helper.js} "$hub/schema/oni-helper.js"
          cp -f ${./nix/hub/RyokuApps.qml} "$hub/pages/RyokuApps.qml"
          cp -f ${./nix/hub/ryoku-apps.js} "$hub/schema/ryoku-apps.js"
          cp ${./ryoku/hub/quickshell/components/ComputerFacts.qml} "$hub/components/ComputerFacts.qml"
          cp ${./ryoku/hub/quickshell/art/maintainers/key-c418.mp3} "$hub/art/maintainers/key-c418.mp3"
        '';
        postInstall = (old.postInstall or "") + ''
          cfg="$out/share/ryoku/config"
          cp -r ${umbrielRyokuSrc}/ryoku/umbriel "$cfg/umbriel"
          cp -r ${./ryoku/vault/skills}/. "$out/share/ryoku/vault/skills/"
          install -Dm644 ${ryokuHyperion}/ryoku/apps/xfce4/helpers.rc "$cfg/xfce4/helpers.rc"
          for collector in claude-usage codex-usage opencode-usage; do
            install -Dm755 "${./ryoku/rashin/usage}/$collector" "$out/bin/$collector"
            substituteInPlace "$out/bin/$collector" \
              --replace-fail '#!/usr/bin/env python3' '#!${hyperionPkgs.python3}/bin/python3'
          done
          install -Dm644 ${ryokuHyperion}/ryoku/apps/xfce4/helpers/ryoku-terminal.desktop \
            "$out/share/xfce4/helpers/ryoku-terminal.desktop"
          mkdir -p "$cfg/starship/layouts"
          cp ryoku/apps/starship/layouts/*.toml "$cfg/starship/layouts/"
          iconDir="$out/share/icons/hicolor/scalable/apps"
          for icon in ryoku-settings ryoku-hub ryostore; do
            install -Dm644 "${lithicAppIcons}/$icon.svg" "$iconDir/$icon.svg"
          done
          sed -i 's/^Icon=.*/Icon=ryoku-settings/' "$out/share/applications/ryoku-hub.desktop"

          # Retain the legacy desktop ID for pinned shortcuts without a duplicate menu item.
          if [ -f "$out/share/applications/ryostore.desktop" ]; then
            sed -i '/^Name=/c\Name=Ryostore' "$out/share/applications/ryostore.desktop"
            sed -i '/^NoDisplay=/d' "$out/share/applications/ryostore.desktop"
            printf '\nNoDisplay=true\n' >> "$out/share/applications/ryostore.desktop"
          fi
        '';
      });

      hyperionShell = hyperionRyoku.shell.overrideAttrs (old: {
        buildPhase = builtins.replaceStrings
          [ (toString hyperionRyoku.desktopData) ] [ (toString hyperionDesktopData) ]
          old.buildPhase;
        postPatch = (old.postPatch or "") + ''
          # The shell daemon runs from the Nix store, so its resolver bridge
          # must use the packaged NixOS helper instead of an FHS fallback.
          substituteInPlace ryoku/shell/ipc/folders.go \
            --replace-fail '"/usr/share/icons/Papirus"' '"${hyperionPkgs.papirus-icon-theme}/share/icons/Papirus"' \
            --replace-fail 'func selectFolderTheme(cur string) {' \
              'func selectFolderTheme(cur string) {
                if os.Getenv("RYOKU_GENERATE_FOLDERS_ONLY") == "1" { return }
                if b, err := os.ReadFile(filepath.Join(ryokuConfigDir(), "icon-theme")); err == nil && strings.TrimSpace(string(b)) != "" { return }'
          substituteInPlace ryoku/shell/ipc/network.go \
            --replace-fail \
              'var dnsPackagedHelper = "/usr/bin/ryoku-dns"' \
              'var dnsPackagedHelper = "${ryoku.nixosSystemBridge}/bin/ryoku-dns"'
        '';
        patches = (old.patches or [ ]) ++ [
          ./nix/patches/hyperion-settings-provider.patch
          ./nix/patches/hyperion-renderer-fallback.patch
          ./nix/patches/hyperion-login-shell.patch
        ];
        doCheck = true;
        checkPhase = ''
          runHook preCheck
          (cd ryoku/shell/ipc && go test -mod=vendor -run '^TestLoginShell' .)
          runHook postCheck
        '';
      });

      hyperionRyoget = hyperionRyoku.ryoget.overrideAttrs (old: {
        patches = (old.patches or [ ]) ++ [
          ./nix/patches/hyperion-ryoget-go-security.patch
        ];
      });

      hyperionComponents = map
        (p: if toString p == toString hyperionRyoku.shell then hyperionShell
            else if toString p == toString hyperionRyoku.ryogami then hyperionRyogami
            else if toString p == toString hyperionRyoku.helpers then hyperionHelpers
            else if toString p == toString hyperionRyoku.cli then hyperionCli
            else if toString p == toString hyperionRyoku.ryostore then hyperionRyostore
            else if toString p == toString hyperionRyoku.hub then hyperionHub
            else if toString p == toString hyperionRyoku.ryoget then hyperionRyoget
            else if toString p == toString hyperionRyoku.desktopData then hyperionDesktopData
            else if toString p == toString hyperionRyoku.qml then hyperionQmlRuntime
            else if toString p == toString hyperionRyoku.wmHyprland then hyperionWmHyprland
            else if toString p == toString hyperionRyoku.wmNiri then hyperionWmNiri else p)
        (withoutPaths (hyperionOptionalApps ++ hyperionRetired ++ hyperionModuleApps) hyperionRyoku.bundle.paths);
      hyperionNiriOnlyComponents =
        withoutPaths [ hyperionWmHyprland ] hyperionComponents;

      # Keep the compositor-free cursor recipe on Hyperion's sources too.
      hyperionCursorMaterial = import ./nix/packages/ryoku-cursor-material.nix {
        pkgs = hyperionPkgs;
        ryokuSrc = hyperionRyoku.cursorMaterial.src;
        bibataSrc = ryokuHyperion.inputs.bibataMaterialSrc;
      };

      # The NixOS bridge must take precedence over upstream helpers with the
      # same executable names.
      hyperionNixosBridges = [
        ryoku.nixosSystemBridge
        ryoku.nixUpdate
      ];

      # The synced Phone panel requires the matching Lithic controls and tokens.
      # Keep Hyperion's Qt toolchain and its accessibility compatibility fix.
      hyperionLithic = hyperionRyoku.lithic.overrideAttrs (old: {
        postPatch = (old.postPatch or "") + ''
          cp -r ${./docs/lithic/library/qml/Lithic}/. qml/Lithic/
          cp ${./docs/lithic/library/qml/CMakeLists.txt} qml/CMakeLists.txt

        '';
        postInstall = (old.postInstall or "") + ''
          # Ui imports spatial.js through a filesystem-relative URL.
          cp ${./docs/lithic/library/qml/Lithic}/*.js "$out/lib/qt-6/qml/Lithic/"
        '';
      });

      hyperionUi = hyperionRyoku.ui.overrideAttrs (old: {
        postPatch = (old.postPatch or "") + ''
          cp "${umbrielRyokuSrc}/ryoku/ui/Singletons/Wm.qml" Singletons/Wm.qml
        '';
      });

      hyperionQmlRuntime = import ./nix/packages/hyperion-qml-runtime.nix {
        pkgs = hyperionPkgs;
        src = ryokuHyperion;
        upstreamQml = ryokuHyperion.packages.${system}.ryoku-qml;
        lithic = hyperionLithic;
        ui = hyperionUi;
      };

      hyperionRyotunes = import ./nix/packages/ryotunes.nix { inherit pkgs; };

      # The QML tree compositor-spawned surfaces see (upstream's binds set
      # QML_IMPORT_PATH to ~/.local/lib/qt6/qml, where Arch also has
      # /usr/lib/qt6/qml as fallback): Hyperion's Ryoku modules, Ryogami's
      # and the Qt add-on modules of Hyperion's own Qt. qtdeclarative and
      # Quickshell's modules are built into qs.
      hyperionUserQml = hyperionPkgs.buildEnv {
        name = "ryoku-hyperion-user-qml";
        paths = [
          hyperionQmlRuntime
          hyperionRyogami
          hyperionPkgs.qt6.qtmultimedia
          hyperionPkgs.qt6.qtquick3d
          hyperionPkgs.qt6.qtwayland
          hyperionPkgs.qt6.qt5compat
          hyperionPkgs.kdePackages.kirigami.unwrapped
          hyperionPkgs.kdePackages.syntax-highlighting
        ];
        pathsToLink = [ "/lib/qt-6/qml" ];
      };

      mkHyperionMaterializer = niriOnly:
        import ./nix/apps/ryoku-materialize.nix {
          inherit pkgs niriOnly;
          umbrielProvider = if niriOnly then null else self.packages.${system}.ryoku-wm-umbriel;
          hyperion = true;
          userQml = hyperionUserQml;
          ryoku = ryoku // {
            cli = hyperionCli;
            ryostore = hyperionRyostore;
            hub = hyperionHub;
            shell = hyperionShell;
            desktopData = hyperionDesktopData;
            qml = hyperionQmlRuntime;
            wmNiri = hyperionWmNiri;
            wmHyprland = hyperionWmHyprland;
          };
        };

      hyperionMaterializer = mkHyperionMaterializer false;
      hyperionNiriMaterializer = mkHyperionMaterializer true;

      # Hyperion is the default desktop on main.
      ryokuHyperionNixosBundle = pkgs.symlinkJoin {
        name = "ryoku-hyperion-nixos-bundle";
        paths = hyperionNixosBridges ++ hyperionComponents;
      };

      # Isolated Niri-only v2 composition for programs.ryoku.hyperionNiriOnly.
      ryokuHyperionNiriNixosBundle = pkgs.symlinkJoin {
        name = "ryoku-hyperion-niri-nixos-bundle";
        paths = hyperionNixosBridges ++ hyperionNiriOnlyComponents;
      };

      ryokuShima = import ./nix/packages/ryoku-shima.nix { inherit pkgs; src = inirSrc; };

      ryokuNixosModule =
        import ./nix/modules/ryoku.nix {
          inherit self ryokuUpstream ryokuHyperion ryomarket;
          ryokuNixpkgs = pkgs;
          ryokuHyperionNixpkgs = hyperionPkgs;
          ryokuHyperionPackages = hyperionRyoku // {
            desktopData = hyperionDesktopData;
            shell = hyperionShell;
            ryogami = hyperionRyogami;
            helpers = hyperionHelpers;
            quickshell = hyperionQuickshell;
            cursorMaterial = hyperionCursorMaterial;
            wmHyprland = hyperionWmHyprland;
            wmNiri = hyperionWmNiri;
          };
        };

      ryokuRepo = "github:Ryoku-dev/Ryoku-on-NixOS";

      # Bootable Ryoku-on-NixOS live/install image. The live environment tracks
      # the flake's nixos-unstable input; Ryoku-owned packages remain pinned to
      # Ryoku's separate package universe. Both are locked by flake.lock.
      # `channel` is the branch installed systems follow afterwards.
      mkRyokuIso = channel: nixpkgs.lib.nixosSystem {
        inherit system;
        specialArgs = {
          inherit self ryokuInstall ryokuRepo;
          ryokuIsoChannel = channel;
          ryokuIsoNixpkgsRev = nixpkgs.rev or "";
          ryokuIsoRyokuRev = self.rev or "";
        };
        modules = [ ./nix/iso ];
      };

      offlineValues = import ./nix/iso/offline-values.nix;

      # One prebuilt system per compositor and kernel. The backend looks for
      # the plain compositor name, or the name with "-zen".
      offlineTargets = nixpkgs.lib.mapAttrs (_: choice:
        nixpkgs.lib.nixosSystem {
          inherit system;
          specialArgs = {
            inputs = { };
            install = offlineValues // choice // { prebuilt = true; };
          };
          modules = [
            ryokuNixosModule
            ./nix/iso-configs/ryoku.nix
            ./nix/iso-configs/configuration.nix
            ./nix/iso/offline-hardware.nix
            ({ lib, pkgs, ... }: {
              disabledModules = [ ./nix/iso-configs/hardware-configuration.nix ];
              # The prebuilt initrd has no hostname. Use the installer-written
              # file rather than /etc/static/hostname or a DHCP-provided name.
              systemd.services.systemd-hostnamed.environment.SYSTEMD_ETC_HOSTNAME = lib.mkForce "/etc/hostname";
              networking.networkmanager.settings.main.hostname-mode = "none";
              systemd.services.ryoku-offline-hostname = {
                wantedBy = [ "multi-user.target" ];
                before = [ "NetworkManager.service" "display-manager.service" ];
                serviceConfig = {
                  Type = "oneshot";
                  ExecStart = "${pkgs.hostname}/bin/hostname -F /etc/hostname";
                };
              };
            })
          ];
        }) (nixpkgs.lib.concatMapAttrs (compositor: _: {
          ${compositor} = { inherit compositor; kernel = "latest"; };
          "${compositor}-zen" = { inherit compositor; kernel = "zen"; };
        }) { niri = null; hyprland = null; umbriel = null; });

      mkIsoConfigSystem = {
        gpuVendors ? [ ],
        firmware ? "uefi",
        nvidiaBranch ? "stable",
        nvidiaOpen ? true,
        kernel ? "default",
      }:
        nixpkgs.lib.nixosSystem {
          inherit system;
          specialArgs = {
            inputs = { };
            install = {
              hostname = "ryoku-ci";
              username = "ryoku";
              passwordHash = "*";
              inherit firmware gpuVendors nvidiaBranch nvidiaOpen;
              installDisk = "/dev/vda";
              timeZone = "UTC";
              locale = "en_US.UTF-8";
              keyboardLayout = "us";
              inherit kernel;
              compositor = "hyprland";
              browser = "chromium";
              shell = "fish";
              optionalApps = [ "prompt" ];
              ryokuSource = "${ryokuRepo}/main";
              nixpkgsSource = "github:NixOS/nixpkgs/nixos-unstable";
            };
          };
          modules = [
            ryokuNixosModule
            ./nix/iso-configs/ryoku.nix
            ./nix/iso-configs/configuration.nix
          ];
        };
    in
    {
      lib.version = version;

      nixosModules.default = ryokuNixosModule;

      # Keep the previous ISO output as an alias for existing build scripts.
      nixosConfigurations.ryoku-iso = mkRyokuIso "main";
      nixosConfigurations.ryoku-iso-offline = (mkRyokuIso "main").extendModules {
        specialArgs.offlineProfiles = nixpkgs.lib.mapAttrs (_: target: {
          system = target.config.system.build.toplevel;
          reservedUsers = builtins.attrNames target.config.users.users;
        }) offlineTargets;
        modules = [ ./nix/iso/offline.nix ];
      };
      nixosConfigurations.ryoku-iso-stable = self.nixosConfigurations.ryoku-iso;

      # Evaluation-only configuration: never activated by the installer.
      nixosConfigurations.ryoku-iso-upstream-validation =
        (mkIsoConfigSystem { }).extendModules {
          modules = [
            { programs.ryoku.upstreamPackages.enable = true; }
          ];
        };

      # Evaluation-only configuration for the Hyperion desktop.
      nixosConfigurations.ryoku-iso-hyperion-validation =
        (mkIsoConfigSystem { }).extendModules {
          modules = [
            { programs.ryoku.hyperionPackages.enable = true; }
          ];
        };

      packages.${system} = {
        umbriel = umbriel.packages.${system}.default;
        inherit (umbriel.packages.${system}) xdg-desktop-portal-umbriel;
        ryoku-wm-umbriel = (import ./nix/packages/ryoku-wm-provider.nix {
          pkgs = hyperionPkgs;
          src = umbrielRyokuSrc;
          provider = "umbriel";
        }).overrideAttrs {
          postPatch = ''
            substituteInPlace ryoku/wm/umbriel/wayland_session.go \
              --replace-fail 'Exec=/usr/bin/start-umbriel' 'Exec=ryoku-umbriel-session'
            # As upstream does now: the chosen terminal, in the account's shell.
            substituteInPlace ryoku/wm/umbriel/binds.toml \
              --replace-fail '"spawn kitty"' '"spawn ryoku-app terminal"'
          '';
        };
        ryoku-shima = ryokuShima;
        ryoku-v2 = ryokuV2;
        ryoku-hyperion-ryogami = hyperionRyogami;
        ryoku-hyperion-quickshell = hyperionQuickshell;
        ryoku-hyperion-cursor-material = hyperionCursorMaterial;
        ryoku-hyperion-hub = hyperionHub;
        ryoku-hyperion-ryoget = hyperionRyoget;
        ryoku-hyperion-shell = hyperionShell;
        ryoku-hyperion-wm-hyprland = hyperionWmHyprland;
        ryoku-hyperion-wm-niri = hyperionWmNiri;
        ryoku-hyperion-desktop-data = hyperionDesktopData;
        ryoku-hyperion-cli = hyperionCli;
        ryoku-hyperion-ryostore = hyperionRyostore;
        ryoku-hyperion-qml-runtime = hyperionQmlRuntime;
        ryoku-hyperion-user-qml = hyperionUserQml;
        ryoku-hyperion-materialize = hyperionMaterializer;
        ryoku-hyperion-niri-materialize = hyperionNiriMaterializer;
        ryomarket-hyperion = hyperionRyoMarket;
        ryostore-unified = hyperionRyoMarket;
        ryotunes = hyperionRyotunes;
        hikari = import ./nix/packages/hikari.nix { inherit pkgs; };
        ryofiles = import ./nix/packages/ryofiles.nix {
          pkgs = hyperionPkgs;
          inherit ryofilesSrc;
          ryokuQmlRuntime = hyperionQmlRuntime;
          quickshell = hyperionQuickshell;
        };
        oni-helper = pkgs.callPackage ./nix/packages/oni-helper.nix { };
        ryoni = hyperionPkgs.callPackage ./nix/packages/ryoni.nix { patchelf = patchelf015; };
        ryostore = hyperionRyostore;
        ryoport = hyperionRyoportPackage;
        ryomanager = hyperionRyoManager;
        waifu2x-ncnn-vulkan = hyperionWaifu2x;
        qmk-hid = hyperionQmkHid;
        ryoku-hyperion-desktop = ryokuHyperion.packages.${system}.ryoku-desktop;
        ryoku-hyperion-nixos-bundle = ryokuHyperionNixosBundle;
        ryoku-hyperion-niri-nixos-bundle = ryokuHyperionNiriNixosBundle;
        ryoku-upstream-desktop = ryokuUpstream.packages.${system}.ryoku-desktop;
        ryoku-upstream-nixos-bundle = ryokuUpstreamNixosBundle;
        ryoku-install = ryokuInstall;
        ryoku-install-backend = ryokuInstallBackend;
        ryoku-installer-vm-test = import ./nix/tests/installer-alongside-vm.nix {
          inherit pkgs nixpkgs ryokuInstall;
        };
        ryoku-login-vm-test = import ./nix/tests/login-vm.nix {
          inherit pkgs ryokuNixosModule;
        };
        ryoku-iso = self.nixosConfigurations.ryoku-iso.config.system.build.isoImage;
        ryoku-iso-offline = let
          live = self.nixosConfigurations.ryoku-iso-offline.config;
          isoName = "${live.image.baseName}-offline.iso";
        in live.system.build.isoImage.overrideAttrs (old: {
          inherit isoName;
          name = isoName;
          buildCommandPath = pkgs.writeText "make-offline-iso.sh" ''
            source ${old.buildCommandPath}
            bytes=$(stat -c %s "$out/iso/$isoName")
            echo "Offline ISO: $bytes bytes"
            if (( bytes > 7000000000 )); then
              echo "Offline ISO exceeds 7 GB" >&2
              exit 1
            fi
          '';
        });
        ryoku-iso-stable = self.nixosConfigurations.ryoku-iso-stable.config.system.build.isoImage;
        # The system a default install builds; nix-cache.yml pushes it to the
        # binary cache so installs and updates download Ryoku instead of
        # compiling it.
        ryoku-default-system = (mkIsoConfigSystem { }).config.system.build.toplevel;
        ryoku-shell = ryoku.shell;
        ryoku-ui = ryoku.ui;
        ryoku-plugin-kit = ryoku.pluginKit;
        ryoku-framebars = ryoku.frameBars;
        ryoku-wm-hyprland-qml = ryoku.wmHyprlandQml;
        ryoku-blobs = ryoku.blobs;

        ryoku-qml = ryoku.qml;

        ryoku-cli = ryoku.cli;
        ryoku-nix-update = ryoku.nixUpdate;
        ryoku-hub = ryoku.hub;
        ryoku-palette-bridge = ryoku.paletteBridge;
        ryoku-ryostore = ryoku.ryostore;
        ryoku-livewall = ryoku.livewall;
        ryoku-ryogami = ryoku.ryogami;
        ryoku-skwd-paper = ryoku.skwdPaper;
        ryoku-keysounds-engine = import ./nix/packages/ryoku-keysounds.nix {
          inherit pkgs;
          src = self;
          standalone = true;
        };
        ryoku-keysounds = ryoku.keysounds;
        ryoku-qmk-hid = ryoku.qmkHid;
        ryoku-waifu2x = ryoku.waifu2x;
        ryoku-helpers = ryoku.helpers;
        ryoku-nixos-system-bridge = ryoku.nixosSystemBridge;
        ryoku-desktop-data = ryoku.desktopData;
        ryoku-wm-hyprland = ryoku.wmHyprland;
        ryoku-wm-niri = ryoku.wmNiri;
        ryoku-niri = ryoku.niri;
        ryoku-xwayland-satellite = ryoku.xwaylandSatellite;

        # Ryoku owns its compositor ABI. These come from Ryoku's
        # locked nixpkgs rather than the host's package set.
        ryoku-hyprland = pkgs.hyprland.override {
          makeBinaryWrapper = pkgs.makeBinaryWrapper;
        };
        ryoku-xdg-desktop-portal-hyprland = pkgs.xdg-desktop-portal-hyprland;
        ryoku-matugen = pkgs.matugen;

        ryoku-hyprglass = ryoku.hyprglass;
        ryoku-imgborders = ryoku.imgborders;
        ryoku-hypr-plugins = ryoku.hyprPlugins;
        ryoku-cursor-material = ryoku.cursorMaterial;
        ryoku-maple-mono-nf = ryoku.mapleMonoNF;

        ryoku-bundle = ryoku.bundle;

        ryoku-dev = ryokuDev;
        ryoku-materialize = ryokuMaterialize;

        default = ryoku.bundle;
      };

      apps.${system} = {
        ryoku-v2 = {
          type = "app";
          program = "${ryokuV2}/bin/ryoku-v2";
        };

        install = {
          type = "app";
          program = "${ryokuInstall}/bin/ryoku-install";
          meta.description = "Install Ryoku on an existing flake-based NixOS system";
        };

        ryoku-dev = {
          type = "app";
          program = "${ryokuDev}/bin/ryoku-dev";
          meta.description = "Run Ryoku directly from a development checkout";
        };

        ryoku-materialize = {
          type = "app";
          program = "${ryokuMaterialize}/bin/ryoku-materialize";
          meta.description = "Materialize the packaged Ryoku desktop into the user configuration";
        };

        default = {
          type = "app";
          program = "${ryokuDev}/bin/ryoku-dev";
          meta.description = "Run the Ryoku development environment";
        };
      };

      checks.${system} = {
        ryoku-hyperion-phone-pairing = import ./nix/tests/hyperion-phone-pairing.nix {
          inherit pkgs;
          quickshell = hyperionQuickshell;
          desktopData = hyperionDesktopData;
          qmlRuntime = hyperionQmlRuntime;
          hub = hyperionHub;
        };

        ryoku-hyperion-umbriel = import ./nix/tests/hyperion-umbriel.nix {
          inherit pkgs;
          compositor = self.packages.${system}.umbriel;
          provider = self.packages.${system}.ryoku-wm-umbriel;
          materializer = hyperionMaterializer;
          slimMaterializer = hyperionNiriMaterializer;
          hyprlandProvider = hyperionWmHyprland;
          niriProvider = hyperionWmNiri;
          cli = hyperionCli;
        };

        ryoku-hyperion-runtime-integrity = import ./nix/tests/hyperion-runtime-integrity.nix {
          inherit pkgs;
          quickshell = hyperionQuickshell;
          desktopData = hyperionDesktopData;
          oldQuickshell = hyperionPkgs.quickshell;
          oldDesktopData = hyperionRyoku.desktopData;
          fullBundle = ryokuHyperionNixosBundle;
          niriBundle = ryokuHyperionNiriNixosBundle;
        };

        ryoku-shima-store-universe = pkgs.runCommand "ryoku-shima-store-universe-check"
          { nativeBuildInputs = [ pkgs.python3 ]; } ''
            python3 ${./nix/tests/test-shima-install-source.py} \
              --project-lock ${./flake.lock} \
              --install-source ${import ./nix/packages/shima-install-source.nix { inherit pkgs; src = self; }} \
              --overlay ${./nix/packages/quickshell-screencopy-overlay.nix} \
              --tokens ${./ryoku/ui/Singletons/Tokens.qml}
            touch "$out"
          '';

        ryoku-shima-appearance = pkgs.runCommand "ryoku-shima-appearance-check"
          { nativeBuildInputs = [ pkgs.python3 pkgs.bash ]; } ''
            python3 ${./nix/tests/test-shima-appearance.py} --runtime ${ryokuShima}
            touch "$out"
          '';

        ryoku-shima-layout = pkgs.runCommand "ryoku-shima-layout" {} ''
          test -x ${ryokuShima}/bin/ryoku-shima
          test ! -e ${ryokuShima}/bin/inir
          test -f ${ryokuShima}/share/quickshell/inir/LICENSE
          for family in Iris Ii Waffle; do
            test -f ${ryokuShima}/share/quickshell/inir/Shell''${family}Panels.qml
          done
          ${ryokuShima}/bin/ryoku-shima --version | grep -F '2.33.0'
          touch "$out"
        '';

        # RyoStore builds Shima from the generated install source with a pure
        # flake evaluation. It must evaluate on its own, to the same derivation
        # the flake ships.
        ryoku-subshell-store-source = pkgs.runCommand "ryoku-subshell-store-source-check"
          { nativeBuildInputs = [ pkgs.python3 pkgs.nix ]; } ''
            python3 ${./nix/tests/test-subshell-store-source.py} \
              --install-source ${import ./nix/packages/shima-install-source.nix { inherit pkgs; src = self; }} \
              --nixpkgs ${ryokuPackagesNixpkgs} \
              --inir ${inirSrc} \
              --expected-drv ${builtins.unsafeDiscardStringContext ryokuShima.drvPath}
            touch "$out"
          '';

        # The packaged runtime is the only Shima on a NixOS PATH. The models
        # mirror system-path (package order, first command wins), restricted
        # to Ryoku's own packages like ryoku-bridge-command-ownership.
        ryoku-subshell-nix-ownership =
          let
            systemPathModel = name: host: pkgs.buildEnv {
              inherit name;
              paths = builtins.filter
                (pkg: pkgs.lib.hasPrefix "ryoku" (pkgs.lib.getName pkg))
                host.config.environment.systemPackages;
              pathsToLink = [ "/bin" ];
              ignoreCollisions = true;
            };
            host = mkIsoConfigSystem { };
            shimaHost = host.extendModules {
              modules = [ { programs.ryoku.shima.enable = true; } ];
            };
          in
          pkgs.runCommand "ryoku-subshell-nix-ownership-check"
            { nativeBuildInputs = [ pkgs.python3 ]; } ''
              python3 ${./nix/tests/test-subshell-nix-ownership.py} \
                --shima ${ryokuShima} \
                --system-path ${systemPathModel "ryoku-shima-system-path-model" shimaHost} \
                --system-path-without-shima ${systemPathModel "ryoku-system-path-model" host} \
                --desktop-data ${ryoku.desktopData}
              touch "$out"
            '';

        # Every host patch reaches the built runtime, and the injected bridge
        # routes surfaces to Ryoku's tools the same way as the Arch runtime.
        ryoku-subshell-runtime = pkgs.runCommand "ryoku-subshell-runtime-check"
          { nativeBuildInputs = [ pkgs.python3 pkgs.git pkgs.nodejs ]; } ''
            python3 ${./nix/tests/test-subshell-runtime.py} \
              --runtime ${ryokuShima} \
              --patch-dir ${./nix/packages/shima} \
              --patch-dir ${./ryoku/shell/quickshell/inir/patches} \
              --arch-overlay-patch ${./ryoku/shell/quickshell/shima-overlay/runtime.patch}
            touch "$out"
          '';

        # The Python subshell's weather refresh does not start a refresh chain
        # while the shell daemon cannot persist the location.
        ryoku-subshell-python-weather = pkgs.runCommand "ryoku-subshell-python-weather-check"
          {
            nativeBuildInputs = with pkgs; [ bash coreutils gnugrep gnused jq procps util-linux ];
          } ''
            # The scripts call each other through /usr/bin/env, which the
            # build sandbox lacks.
            cp -r ${./ryoku/shell/quickshell/shell/modules/bar/barstyles/python/scripts} scripts
            chmod -R u+w scripts
            patchShebangs scripts
            RYOKU_PYTHON_SCRIPTS="$PWD/scripts" \
              bash ${./tests/subshell-python-weather-recursion.sh}
            touch "$out"
          '';

        ryoku-installer-options = import ./nix/tests/installer-options.nix {
          inherit pkgs;
          module = self.nixosModules.default;
        };

        ryoku-installer-transaction = pkgs.runCommand "ryoku-installer-transaction-check"
          { nativeBuildInputs = [ pkgs.python3 ]; }
          ''
            RYOKU_INSTALL_TEST_BACKEND=${ryokuInstallBackend}/bin/ryoku-install-backend \
              python3 ${./nix/tests/test-installer-transaction.py}
            touch "$out"
          '';

        # Verify the packaged installer and backend through a PTY dry run.
        ryoku-installer-tui = pkgs.runCommand "ryoku-installer-tui-check"
          { nativeBuildInputs = [ pkgs.python3 ]; }
          ''
            RYOKU_INSTALL_TEST_BINARY=${ryokuInstall}/bin/ryoku-install \
              python3 ${./nix/tests/test-installer-tui.py}
            touch "$out"
          '';

        ryoku-installer-disk-identity = pkgs.runCommand "ryoku-installer-disk-identity-check"
          {
            nativeBuildInputs = with pkgs; [
              bash
              coreutils
              gawk
              gnugrep
              gnused
              python3
            ];
          }
          ''
            RYOKU_INSTALL_BACKEND_SOURCE=${./nix/apps/ryoku-install-backend.sh} \
              bash ${./nix/tests/test-installer-disk-identity.sh}
            touch "$out"
          '';

        ryoku-installer-iso = pkgs.runCommand "ryoku-installer-iso-check"
          { nativeBuildInputs = [ pkgs.python3 pkgs.gnugrep ]; }
          ''
            RYOKU_INSTALL_TEST_BACKEND=${ryokuInstallBackend}/bin/ryoku-install-backend \
            RYOKU_INSTALL_BACKEND_SOURCE=${./nix/apps/ryoku-install-backend.sh} \
            RYOKU_INSTALL_PACKAGES=${./nix/iso-configs/pkgs.nix} \
              python3 ${./nix/tests/test-installer-iso.py}

            backend=${./nix/apps/ryoku-install-backend.sh}
            grep -Fq -- '--confirm-disk' "$backend"
            grep -Fq 'nixos-install' "$backend"
            grep -Fq 'Type the exact disk path' "$backend"
            grep -Fq 'refusing to erase the disk backing the live installer' "$backend"
            grep -Fq 'iso_work/ryoku-source' "$backend"
            grep -Fq 'path:./ryoku-source' "$backend"
            grep -Fq 'detect_gpu_vendors' "$backend"
            grep -Fq 'nixos-generate-config --root "$target_root" --show-hardware-config' "$backend"
            grep -Fq 'chown -R root:root "$target_root/etc/nixos"' "$backend"
            grep -Fq 'cp -a "$iso_config_templates/."' "$backend"
            grep -Fq 'user-password.hash' "$backend"
            grep -Fq 'install -m 0600 -o root -g root' "$backend"
            grep -Fq 'local install_host="ryoku"' "$backend"
            grep -Fq -- '--flake "path:$target_root/etc/nixos#$install_host"' "$backend"
            grep -Fq -- '--override-input nixpkgs "$target_nixpkgs_ref"' "$backend"
            grep -Fq -- '--override-input ryoku "$target_source_ref"' "$backend"
            grep -Fq 'choose_install_parallelism' "$backend"
            grep -Fq -- '--max-jobs "$jobs"' "$backend"
            grep -Fq -- '--cores "$cores"' "$backend"
            touch "$out"
          '';

        ryoku-iso-configs =
          let
            generic = mkIsoConfigSystem { };
            offline = offlineTargets.niri.config;
            nvidia = mkIsoConfigSystem { gpuVendors = [ "nvidia" ]; };
            nvidiaLegacy580 = mkIsoConfigSystem {
              gpuVendors = [ "nvidia" ];
              nvidiaBranch = "legacy_580";
              nvidiaOpen = false;
            };
            nvidiaLegacy470 = mkIsoConfigSystem {
              gpuVendors = [ "nvidia" ];
              nvidiaBranch = "legacy_470";
              nvidiaOpen = false;
            };
            amd = mkIsoConfigSystem { gpuVendors = [ "amd" ]; };
            intel = mkIsoConfigSystem { gpuVendors = [ "intel" ]; };
            hybrid = mkIsoConfigSystem { gpuVendors = [ "nvidia" "intel" ]; };
            bios = mkIsoConfigSystem { firmware = "bios"; };
            latestKernel = mkIsoConfigSystem { kernel = "latest"; };
            zenKernel = mkIsoConfigSystem { kernel = "zen"; };
          in
          assert generic.config.networking.hostName == "ryoku-ci";
          assert builtins.all (host:
            let defaults = import ./nix/iso-configs/pkgs.nix { inherit (host) pkgs; inputs = { }; };
            in builtins.all (pkg: builtins.elem pkg host.config.environment.systemPackages)
              defaults.environment.systemPackages
          ) (builtins.attrValues offlineTargets);
          assert generic.config.users.users.ryoku.isNormalUser;
          assert offline.networking.hostName == "" && !(offline.environment.etc ? hostname);
          assert offline.systemd.services.systemd-hostnamed.environment.SYSTEMD_ETC_HOSTNAME == "/etc/hostname";
          assert offline.networking.networkmanager.settings.main.hostname-mode == "none";
          assert offline.users.mutableUsers && !(offline.users.users ? ryoku);
          assert offline.system.activationScripts ? offlineAccount;
          assert offline.time.timeZone == null && !(offline.environment.etc ? localtime);
          assert builtins.attrNames offlineTargets ==
            [ "hyprland" "hyprland-zen" "niri" "niri-zen" "umbriel" "umbriel-zen" ];
          assert offline.boot.kernelPackages.kernel.version == nixpkgs.legacyPackages.${system}.linuxPackages_latest.kernel.version;
          assert offlineTargets.niri-zen.config.boot.kernelPackages.kernel.version == nixpkgs.legacyPackages.${system}.linuxPackages_zen.kernel.version;
          assert generic.config.console.useXkbConfig;
          assert builtins.all (group: builtins.hasAttr group offline.users.groups)
            [ "users" "audio" "input" "networkmanager" "video" "wheel" ];
          assert generic.config.programs.ryoku.enable;
          assert !generic.config.programs.ryoku.apps.ryomanager.enable;
          assert !generic.config.programs.ryoku.apps.ryoni.enable;
          assert !generic.config.programs.ryoku.apps.ryotunes.enable;
          assert !generic.config.programs.ryoku.apps.ryoport.enable;
          assert !generic.config.programs.ryoku.apps.ryofiles.enable;
          assert !generic.config.programs.ryoku.apps.hikari.enable;
          assert builtins.elem "/share/ryoku/vault" generic.config.environment.pathsToLink;
          assert generic.config.environment.sessionVariables.RYOKU_VAULT_SHARE == "/run/current-system/sw/share/ryoku/vault";
          assert generic.config.nix.package == nixpkgs.legacyPackages.${system}.nixVersions.latest;
          assert nvidia.config.services.xserver.videoDrivers == [ "nvidia" ];
          assert nvidia.config.hardware.nvidia.modesetting.enable;
          assert nvidia.config.hardware.nvidia.branch == "stable";
          assert nvidia.config.hardware.nvidia.open;
          assert nvidiaLegacy580.config.hardware.nvidia.branch == "legacy_580";
          assert !nvidiaLegacy580.config.hardware.nvidia.open;
          assert nvidiaLegacy470.config.hardware.nvidia.branch == "legacy_470";
          assert !nvidiaLegacy470.config.hardware.nvidia.open;
          assert builtins.elem "amdgpu" amd.config.boot.initrd.kernelModules;
          assert builtins.elem "i915" intel.config.boot.initrd.kernelModules;
          assert builtins.length intel.config.hardware.graphics.extraPackages >= 2;
          assert hybrid.config.services.xserver.videoDrivers == [ "nvidia" ];
          assert builtins.elem "i915" hybrid.config.boot.initrd.kernelModules;
          assert bios.config.boot.loader.grub.enable;
          assert bios.config.boot.loader.grub.devices == [ "/dev/vda" ];
          assert !bios.config.boot.loader.systemd-boot.enable;
          assert latestKernel.config.boot.kernelPackages.kernel.version == nixpkgs.legacyPackages.${system}.linuxPackages_latest.kernel.version;
          assert zenKernel.config.boot.kernelPackages.kernel.version == nixpkgs.legacyPackages.${system}.linuxPackages_zen.kernel.version;
          pkgs.runCommand "ryoku-iso-configs-check" { } ''
            touch "$out"
          '';

        ryoku-bridge-command-ownership =
          let
            host = (mkIsoConfigSystem { }).config;
          in
          import ./nix/tests/bridge-command-ownership.nix {
            inherit pkgs;
            bridge = ryoku.nixosSystemBridge;
            helpers = ryoku.helpers;
            bundle = ryoku.bundle;
            shell = ryoku.shell;
            cli = ryoku.cli;
            systemPackages = host.environment.systemPackages;
            polkitRules = host.security.polkit.extraConfig;
          };

        ryoku-installer-wrapper = import ./nix/tests/installer-wrapper.nix {
          inherit pkgs;
          installer = ryokuInstall;
        };

        ryoku-phone = import ./nix/tests/phone.nix {
          inherit pkgs;
          module = self.nixosModules.default;
        };

        # Hosts evaluate the module with their nixpkgs input, whose NixOS
        # display-manager modules are what Ryoku's defaults interact with.
        ryoku-display-manager = import ./nix/tests/display-manager.nix {
          pkgs = nixpkgs.legacyPackages.${system};
          module = self.nixosModules.default;
        };

        ryostore-unified-layout = pkgs.runCommand "ryostore-unified-layout" { } ''
          test -x ${hyperionRyoMarket}/bin/ryomarket
          test -x ${hyperionRyoMarket}/bin/ryostore-content
          test -x ${hyperionRyostore}/bin/ryostore
          test -f ${hyperionRyoMarket.content}/share/ryostore/subshells/registry.json
          test -f ${hyperionRyoMarket.content}/share/ryostore/media/glasspane/widgets-dark.png
          grep -q '^Name=Ryostore$' ${hyperionRyoMarket}/share/applications/dev.ryoku.Ryostore.desktop
          grep -q 'RYOSTORE_CONTENT_ROOT' ${hyperionRyoMarket}/bin/ryomarket
          test "$(${hyperionRyoMarket}/bin/ryomarket --verify-update)" = "${ryostoreUnified.rev}"
          touch "$out"
        '';

        ryoku-hyperion-niri-only = import ./nix/tests/hyperion-niri-only.nix {
          pkgs = nixpkgs.legacyPackages.${system};
          module = self.nixosModules.default;
          hyperionPackages = ryokuHyperion.packages.${system};
          ryokuPackages = self.packages.${system};
        };

        ryoku-hyperion-lithic-settings = pkgs.runCommand "ryoku-hyperion-lithic-settings-check" { } ''
          module=lib/qt-6/qml/Lithic/liblithic.so
          test -s ${hyperionQmlRuntime}/"$module"
          test -s ${hyperionLithic}/"$module"
          cmp ${hyperionQmlRuntime}/"$module" ${hyperionLithic}/"$module"
          if cmp -s ${ryokuHyperion.packages.${system}.ryoku-qml}/"$module" ${hyperionQmlRuntime}/"$module"; then
            echo "Hyperion runtime still contains the unpatched Lithic module" >&2
            exit 1
          fi
          touch "$out"
        '';

        # Run only unpack + patch, using the real package inputs in build order.
        # No compiler, Go dependency build or desktop closure is needed here.
        ryoku-sync-preflight =
          assert pkgs.lib.assertMsg (builtins.readFile ./VERSION == builtins.readFile (ryokuHyperion + "/VERSION"))
            "VERSION must match the pinned Hyperion VERSION";
          let
            check = name: package: hyperionPkgs.stdenvNoCC.mkDerivation {
              name = "ryoku-patch-check-${name}";
              inherit (package) src patches;
              prePatch = package.prePatch or "";
              phases = [ "unpackPhase" "patchPhase" "installPhase" ];
              installPhase = "touch $out";
            };
          in pkgs.linkFarm "ryoku-sync-preflight" (builtins.mapAttrs check {
            cli = hyperionCli;
            hub = hyperionHub;
            desktopData = hyperionDesktopData;
            shell = hyperionShell;
            helpers = hyperionHelpers;
            ryoget = hyperionRyoget;
            ryostore = hyperionRyostore;
          });

        ryoku-hyperion-ryogami-tests = hyperionRyogamiTests;

        ryoku-login-shell = pkgs.runCommand "ryoku-login-shell-check" { nativeBuildInputs = [ pkgs.jq ]; } ''
          bash ${./nix/tests/test-login-shell-launch.sh} ${hyperionHelpers}/bin/ryoku-app
          touch "$out"
        '';

        ryoku-hyperion-bundle-provenance =
          assert pkgs.lib.assertMsg ((ryokuHyperion.rev or null) == pkgs.lib.removeSuffix "\n" (builtins.readFile ./nix/sync/ryoku-commit))
            "The packaged Ryoku desktop differs from nix/sync/ryoku-commit; update ryokuHyperion and flake.lock";
          import ./nix/tests/hyperion-bundle-provenance.nix {
          inherit pkgs hyperionRyoku hyperionShell hyperionRyogami hyperionHelpers hyperionHub hyperionRyoget hyperionCli hyperionRyostore hyperionDesktopData hyperionOptionalApps hyperionRetired hyperionModuleApps hyperionQmlRuntime hyperionWmHyprland hyperionWmNiri;
          hyperionPackages = ryokuHyperion.packages.${system};
          bridges = hyperionNixosBridges;
          fullBundle = ryokuHyperionNixosBundle;
          niriBundle = ryokuHyperionNiriNixosBundle;
        };

        ryoku-hyperion-cli-lithic = pkgs.runCommand "ryoku-hyperion-cli-lithic-check"
          { nativeBuildInputs = [ pkgs.python3 pkgs.bash ]; } ''
            python3 ${./nix/tests/test-hyperion-cli-lithic.py} ${hyperionCli}/bin/ryoku ${hyperionChannelCli.version}
            for cli in ${hyperionCli} ${hyperionChannelCli}; do
              "$cli/bin/ryoku-host" svc reconcile --user --check
              "$cli/bin/ryoku-host" svc reconcile --system --check
            done
            for collector in claude-usage codex-usage opencode-usage; do
              test -x "${hyperionDesktopData}/bin/$collector"
            done

            # Agent links must keep the profile path across generation switches.
            export HOME="$TMPDIR/home"
            export RYOKU_VAULT_SHARE="$TMPDIR/profile/share/ryoku/vault"
            ln -s ${hyperionDesktopData} "$TMPDIR/profile"
            mkdir -p "$HOME"/{.agents,.claude,.hermes}
            ${hyperionCli}/bin/ryoku vault wire
            for agent in .agents .claude .hermes; do
              for skill in ryoku ryoku-styles; do
                link="$HOME/$agent/skills/$skill"
                test -s "$link/SKILL.md"
                test "$(readlink "$link")" = "$RYOKU_VAULT_SHARE/skills/$skill"
              done
            done
            touch "$out"
          '';

        ryoku-hyperion-card-studio = import ./nix/tests/hyperion-card-studio.nix {
          upstreamBackend = ryokuHyperion + "/ryoku/hub/backend";
          hubBackend = hyperionHub;
          quickshell = hyperionQuickshell;
          qmlRuntime = hyperionQmlRuntime;
          pkgs = hyperionPkgs;
          desktopData = hyperionDesktopData;
        };

        # The default install's login sessions, read from its evaluated config.
        ryoku-firstboot-session = import ./nix/tests/firstboot-session.nix {
          pkgs = nixpkgs.legacyPackages.${system};
          config = (mkIsoConfigSystem { }).config;
        };

        # Runs the default install's greeter guard unit as systemd starts it.
        ryoku-firstboot-greeter-guard =
          let
            unit = (mkIsoConfigSystem { }).config.systemd.services.ryoku-greeter-guard;
          in
          pkgs.runCommand "ryoku-firstboot-greeter-guard-check" { } ''
            GUARD=${unit.serviceConfig.ExecStart} \
            SERVICE_PATH=${unit.environment.PATH} \
              ${pkgs.bash}/bin/bash ${./nix/tests/test-firstboot-greeter-guard.sh}
            touch "$out"
          '';

        # Third-party QML imports of the shell against the default install's
        # ryoku-shell.service import path. Keep Hyperion's runtime in the check because
        # it supplies the Lithic module imported by the shell.
        ryoku-firstboot-qml-imports =
          let
            qmlPath = (mkIsoConfigSystem { }).config.systemd.user.services.ryoku-shell.environment.QML2_IMPORT_PATH;
            thirdParty = builtins.appendContext
              (builtins.unsafeDiscardStringContext qmlPath)
              (nixpkgs.lib.filterAttrs (drv: _: (!(nixpkgs.lib.hasInfix "-ryoku-" drv) || nixpkgs.lib.hasInfix "-ryoku-hyperion-qml-runtime" drv))
                (builtins.getContext qmlPath));
          in
          pkgs.runCommand "ryoku-firstboot-qml-imports-check"
            { nativeBuildInputs = [ pkgs.python3 ]; }
            ''
              python3 ${./nix/tests/test-firstboot-qml-imports.py} "${thirdParty}" \
                ${./ryoku/shell/quickshell} ${./ryoku/ui}
              touch "$out"
            '';

        # Core runtime
        ryoku-shell = ryoku.shell;

        # Python is a bar style, not a second eagerly preloaded shell. Keep its
        # panel stack demand-loaded and consume Ryoku's live settings stream
        # instead of spawning a parallel inotify loop at idle.
        ryoku-python-idle-contract = pkgs.runCommand
          "ryoku-python-idle-contract-check"
          { nativeBuildInputs = [ pkgs.gnugrep ]; }
          ''
            main=${./ryoku/shell/quickshell/shell/modules/bar/barstyles/python/Main.qml}

            grep -Fq 'let cachedItem = ensureWidgetItem(newWidget, t);' "$main"
            grep -Fq 'function syncLiveSettings()' "$main"
            grep -Fq 'onSettingsLoaded() { masterWindow.syncLiveSettings(); }' "$main"

            ! grep -Fq 'preloadStaggerTimer' "$main"
            ! grep -Fq 'settingsWatcher' "$main"
            ! grep -Fq 'inotifywait' "$main"

            touch "$out"
          '';
        ryoku-cli = ryoku.cli;
        ryoku-hub = ryoku.hub;
        ryoku-palette-bridge = ryoku.paletteBridge;
        ryoku-ryostore = ryoku.ryostore;
        ryoku-livewall = ryoku.livewall;
        ryoku-ryogami = ryoku.ryogami;
        ryoku-skwd-paper = ryoku.skwdPaper;
        ryoku-keysounds = ryoku.keysounds;
        ryoku-qmk-hid = ryoku.qmkHid;
        ryoku-waifu2x = ryoku.waifu2x;

        ryoku-waifu2x-models = pkgs.runCommand
          "ryoku-waifu2x-models-check"
          { }
          ''
            test -d               "${ryoku.waifu2x}/share/waifu2x-ncnn-vulkan/models-cunet"

            test -n "$(
              find                 "${ryoku.waifu2x}/share/waifu2x-ncnn-vulkan/models-cunet"                 -maxdepth 1                 -type f                 -print                 -quit
            )"

            touch "$out"
          '';

        # QML modules
        ryoku-ui = ryoku.ui;
        ryoku-plugin-kit = ryoku.pluginKit;
        ryoku-framebars = ryoku.frameBars;
        ryoku-wm-hyprland-qml = ryoku.wmHyprlandQml;
        ryoku-blobs = ryoku.blobs;
        ryoku-qml = ryoku.qml;

        # Desktop integration
        ryoku-desktop-data = ryoku.desktopData;
        ryoku-wm-hyprland = ryoku.wmHyprland;
        ryoku-wm-niri = ryoku.wmNiri;
        ryoku-niri = ryoku.niri;
        ryoku-xwayland-satellite = ryoku.xwaylandSatellite;
        ryoku-helpers = ryoku.helpers;
        ryoku-nixos-system-bridge = ryoku.nixosSystemBridge;
        ryoku-bundle = ryoku.bundle;

        # GPU/MUX policy
        #
        # These are upstream's hermetic hardware-policy regressions. They use
        # synthetic DRM/sysfs trees and never touch the host GPU or firmware.
        ryoku-gpu-mux-policy = pkgs.runCommand
          "ryoku-gpu-mux-policy-check"
          {
            nativeBuildInputs = with pkgs; [
              bash
              coreutils
              gawk
              gnugrep
              gnused
              jq
              pciutils
              procps
            ];
          }
          ''
            work="$TMPDIR/ryoku-gpu-mux"

            mkdir -p "$work/tests" "$work/system/hardware"

            cp ${self}/tests/gpu-mux.sh "$work/tests/"
            cp -R ${self}/system/hardware/gpu "$work/system/hardware/"

            mkdir -p "$work/system/hardware/power"
            cp ${self}/system/hardware/power/ryoku-hw-laptop               "$work/system/hardware/power/"

            chmod -R u+w "$work"
            patchShebangs "$work"

            bash "$work/tests/gpu-mux.sh"
            touch "$out"
          '';

        ryoku-gpu-pin-policy = pkgs.runCommand
          "ryoku-gpu-pin-policy-check"
          {
            nativeBuildInputs = with pkgs; [
              bash
              coreutils
              gawk
              gnugrep
              gnused
              jq
              pciutils
              procps
            ];
          }
          ''
            work="$TMPDIR/ryoku-gpu-pin"

            mkdir -p "$work/tests" "$work/system/hardware"

            cp ${self}/tests/gpu-pin-policy.sh "$work/tests/"
            cp -R ${self}/system/hardware/gpu "$work/system/hardware/"

            mkdir -p "$work/system/hardware/power"
            cp ${self}/system/hardware/power/ryoku-hw-laptop               "$work/system/hardware/power/"

            chmod -R u+w "$work"
            patchShebangs "$work"

            bash "$work/tests/gpu-pin-policy.sh"
            touch "$out"
          '';

        # The outer shell can load even when the asynchronous file view fails.
        ryofiles-window = let app = self.packages.${system}.ryofiles; in
          pkgs.runCommand "ryofiles-window-check" { } ''
            export HOME="$TMPDIR/home" XDG_RUNTIME_DIR="$TMPDIR/runtime"
            export QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software
            mkdir -m 700 "$HOME" "$XDG_RUNTIME_DIR"
            cp -r --no-preserve=mode ${app}/share/ryofiles/quickshell ui
            ln -s ${app}/share/ryofiles/backend backend
            substituteInPlace ui/shell.qml --replace-fail 'stage.main = item;' \
              'stage.main = item; console.log("Ryofiles view ready"); Qt.quit();'
            timeout 60 ${app.qsWrapper}/bin/ryofiles-qs -p "$PWD/ui" >window.log 2>&1 || {
              cat window.log >&2; exit 1;
            }
            grep -F 'Ryofiles view ready' window.log || { cat window.log >&2; exit 1; }
            touch "$out"
          '';

        # Nix update helper serialization
        ryoku-nix-apps = pkgs.runCommand "ryoku-nix-apps-check" {
          nativeBuildInputs = [ (pkgs.python3.withPackages (ps: [ ps.tree-sitter ps.tree-sitter-grammars.tree-sitter-nix ])) ];
        } ''
          mkdir tests
          cp ${./nix/tests/test-nix-apps.py} tests/test-nix-apps.py
          ln -s ${./nix/scripts} scripts
          python3 tests/test-nix-apps.py
          touch "$out"
        '';

        ryoku-nix-timezone = pkgs.runCommand "ryoku-nix-timezone-check"
          { nativeBuildInputs = [ pkgs.python3 ]; } ''
            RYOKU_TIMEZONE=${./nix/scripts/ryoku-nix-timezone.py} \
              python3 ${./nix/tests/test-nix-timezone.py}
            touch "$out"
          '';

        ryoku-nix-track-edit = pkgs.runCommand "ryoku-nix-track-edit-check"
          { nativeBuildInputs = [ pkgs.python3 ]; } ''
            cp -r ${./nix/scripts} scripts
            cp -r ${./nix/tests} tests
            mkdir -p bootstrap iso-configs
            cp ${./nix/bootstrap/package.nix} bootstrap/package.nix
            cp ${./nix/iso-configs/ryoku.nix} iso-configs/ryoku.nix
            python3 tests/test-ryoku-nix-track-edit.py
            python3 tests/test-hyperion-bootstrap-recovery.py
            RYOKU_HYPERION_CLI_DISPATCH="$PWD/scripts/ryoku-hyperion-cli" bash tests/test-hyperion-cli-dispatch.sh
            touch "$out"
          '';

        # Onboarding must not drag in gh (gnupg, pcsclite), a second Nix,
        # or anything of the desktop, and the bootstrap flake must produce
        # the same command as this flake.
        ryoku-v2-bootstrap = pkgs.runCommand "ryoku-v2-bootstrap-check"
          {
            closure = pkgs.closureInfo { rootPaths = [ ryokuV2 ]; };
            bootstrapLock = ./nix/bootstrap/flake.lock;
            projectLock = ./flake.lock;
            nativeBuildInputs = [ pkgs.jq ];
          } ''
            for forbidden in '-gh-[0-9]' '-gnupg-' '-pcsclite-' '-nix-[0-9]' '-nixos-rebuild' \
                '-systemd-[0-9]' '-quickshell-' '-ryoku-shell' '-ryoku-qml' '-hyprland-' '-niri-'; do
              if grep -E -- "$forbidden" "$closure/store-paths"; then
                echo "ryoku-v2 closure contains $forbidden" >&2
                exit 1
              fi
            done
            test "$(jq -r .nodes.nixpkgs.locked.rev "$bootstrapLock")" = \
                 "$(jq -r .nodes.ryokuPackagesNixpkgs.locked.rev "$projectLock")"
            test "$(jq -r .nodes.nixpkgs.locked.narHash "$bootstrapLock")" = \
                 "$(jq -r .nodes.ryokuPackagesNixpkgs.locked.narHash "$projectLock")"
            touch "$out"
          '';

        ryoku-declarative-apps =
          let
            host = mkIsoConfigSystem { };
            apps = [ "ryomanager" "ryoni" "ryotunes" "ryoport" "ryofiles" "hikari" ];
            check = config: expected:
              let
                installed = map toString config.environment.systemPackages;
                delivery = config.systemd.user.services.ryoku-hyperion-apps.serviceConfig.ExecStart;
                tunes = builtins.elem "ryotunes" expected;
                ryoni = self.packages.${system}.ryoni;
                runtime = user.services.ryoni-runtime or null;
                oni = self.packages.${system}.oni-helper;
                user = config.systemd.user;
              in
              builtins.all (name:
                (builtins.elem (toString self.packages.${system}.${name}) installed == builtins.elem name expected)
                && !(pkgs.lib.hasInfix name delivery)
              ) apps && pkgs.lib.hasInfix "waifu2x-ncnn-vulkan" delivery
              && (builtins.elem ryoni config.systemd.packages == builtins.elem "ryoni" expected)
              && (if builtins.elem "ryoni" expected then
                runtime.overrideStrategy == "asDropin" && runtime.wantedBy == [ ]
                && runtime.serviceConfig.ExecStart == [ "" "${ryoni}/bin/ryoku-ryoni-engine serve" ]
              else runtime == null)
              && builtins.elem (toString oni) installed
              && builtins.elem "ryoku-session.target" user.services.oni-helper.wantedBy
              && user.services.oni-helper.serviceConfig.ExecStart == [ "" "${oni}/bin/oni-helper serve" ]
              && builtins.elem "ryoku-session.target" user.services.oni-helper-shortcuts.wantedBy
              && user.units ? "ryoku-keysounds.service"
              && (builtins.elem self.packages.${system}.hikari config.systemd.packages == builtins.elem "hikari" expected)
              && (builtins.elem "sockets.target" (user.sockets.ryotunesd.wantedBy or [ ]) == tunes)
              && (builtins.elem "graphical-session.target" (user.services.ryotunesd.wantedBy or [ ]) == tunes);
            withApps = enabled: (host.extendModules {
              modules = [ { programs.ryoku.apps = pkgs.lib.genAttrs apps (name: {
                enable = pkgs.lib.mkForce (builtins.elem name enabled);
              }); } ];
            }).config;
            withoutOni = (host.extendModules {
              modules = [ { programs.ryoku.oniHelper.enable = false; } ];
            }).config;
          in
          assert !(builtins.elem (toString self.packages.${system}.oni-helper)
            (map toString withoutOni.environment.systemPackages));
          assert withoutOni.systemd.user.services.oni-helper.wantedBy == [ ];
          assert !(withoutOni.systemd.user.services ? oni-helper-shortcuts);
          assert check host.config [ ];
          assert check (withApps [ ]) [ ];
          assert check (withApps apps) apps;
          assert check (withApps [ "ryofiles" ]) [ "ryofiles" ];
          assert check (withApps [ "hikari" ]) [ "hikari" ];
          assert check (withApps [ "ryoni" "ryoport" ]) [ "ryoni" "ryoport" ];
          pkgs.runCommand "ryoku-declarative-apps-check" { } ''
            bash ${./nix/tests/test-keysounds-enable.sh} ${./nix/scripts/ryoku-keysounds-enable}
            touch "$out"
          '';

        ryoku-hyperion-shipped-apps = pkgs.runCommand "ryoku-hyperion-shipped-apps-check"
          { nativeBuildInputs = with pkgs; [ bash coreutils gnugrep jq ]; } ''
            RYOKU_SHIPPED_APPS=${./nix/scripts/ryoku-hyperion-shipped-apps} \
              bash ${./nix/tests/test-hyperion-shipped-apps.sh}
            touch "$out"
          '';

        # Every app RyoMarket's Hyperion edition offers is a package here.
        ryoku-hyperion-optional-apps = pkgs.runCommand "ryoku-hyperion-optional-apps-check" { } ''
          test -x ${hyperionRyotunes}/bin/ryotunes
          test "$(${hyperionRyoportPackage}/bin/ryoport version)" = "${hyperionRyoportPackage.version}"
          test -x ${hyperionRyoManager}/bin/ryomanager
          test -x ${hyperionWaifu2x}/bin/waifu2x-ncnn-vulkan
          test -x ${hyperionQmkHid}/bin/qmk_hid
          cmp ${hyperionRyotunes.src}/assets/icons/ryotunes.svg ${hyperionRyotunes}/share/icons/hicolor/scalable/apps/ryotunes.svg
          cmp ${hyperionRyoportPackage.src}/packaging/linux/dev.ryoku.ryoport.svg ${hyperionRyoportPackage}/share/icons/hicolor/scalable/apps/dev.ryoku.ryoport.svg
          cmp ${hyperionRyoManager.src}/build/appicon.png ${hyperionRyoManager}/share/icons/hicolor/512x512/apps/ryomanager.png
          cmp ${lithicAppIcons}/waifu2x-ncnn-vulkan.svg ${hyperionWaifu2x}/share/icons/hicolor/scalable/apps/waifu2x-ncnn-vulkan.svg
          cmp ${lithicAppIcons}/qmk-hid.svg ${hyperionQmkHid}/share/icons/hicolor/scalable/apps/qmk-hid.svg
          cmp ${lithicAppIcons}/ryoku-settings.svg ${hyperionDesktopData}/share/icons/hicolor/scalable/apps/ryoku-settings.svg
          cmp ${lithicAppIcons}/ryoku-hub.svg ${hyperionDesktopData}/share/icons/hicolor/scalable/apps/ryoku-hub.svg
          cmp ${lithicAppIcons}/ryostore.svg ${hyperionRyoMarket}/share/icons/hicolor/scalable/apps/dev.ryoku.Ryomarket.svg
          grep -Fx 'Icon=ryoku-settings' ${hyperionDesktopData}/share/applications/ryoku-hub.desktop
          touch "$out"
        '';

        ryoku-oni-upgrade = pkgs.runCommand "ryoku-oni-upgrade-check"
          { nativeBuildInputs = with pkgs; [ bash coreutils diffutils findutils gnugrep jq ]; } ''
            RYOKU_ONI_UPGRADE=${./nix/scripts/ryoku-oni-upgrade} \
              bash ${./nix/tests/test-oni-upgrade.sh}
            touch "$out"
          '';

        ryoku-hyperion-retire-ryotunes = pkgs.runCommand "ryoku-hyperion-retire-ryotunes-check"
          { nativeBuildInputs = with pkgs; [ bash coreutils gnugrep procps ]; } ''
            RYOKU_RETIRE_RYOTUNES=${./nix/scripts/ryoku-hyperion-retire-ryotunes} \
              bash ${./nix/tests/test-retire-ryotunes.sh}
            touch "$out"
          '';

        ryoku-nix-update-track-build-rollback = pkgs.runCommand
          "ryoku-nix-update-track-build-rollback-check"
          { nativeBuildInputs = with pkgs; [ bash coreutils gnugrep gnused jq python3 util-linux ]; }
          ''
            export RYOKU_NIX_UPDATE_TEST_HELPER=${./nix/scripts/ryoku-nix-update}
            bash ${./nix/tests/test-nix-update-track-build-rollback.sh}
            export RYOKU_NIX_FLAKE_EDITOR=${./nix/scripts/ryoku-nix-track-edit.py}
            bash ${./nix/tests/test-nix-update-verified-revision.sh}
            touch "$out"
          '';

        ryoku-nix-update-lock = pkgs.runCommand
          "ryoku-nix-update-lock-check"
          {
            nativeBuildInputs = with pkgs; [
              bash
              coreutils
              gnugrep
              util-linux
            ];
          }
          ''
            RYOKU_NIX_UPDATE_TEST_HELPER=${./nix/scripts/ryoku-nix-update} \
              bash ${./nix/tests/test-nix-update-lock.sh}
            touch "$out"
          '';

        ryoku-nix-update-local-rollback = pkgs.runCommand
          "ryoku-nix-update-local-rollback-check"
          {
            nativeBuildInputs = with pkgs; [
              bash
              coreutils
              git
              jq
              util-linux
            ];
          }
          ''
            RYOKU_NIX_UPDATE_TEST_HELPER=${./nix/scripts/ryoku-nix-update} \
              bash ${./nix/tests/test-nix-update-local-rollback.sh}
            touch "$out"
          '';

        # Nix update failed-activation rollback
        ryoku-nix-update-activation-rollback = pkgs.runCommand
          "ryoku-nix-update-activation-rollback-check"
          {
            nativeBuildInputs = with pkgs; [
              bash
              coreutils
              git
              gnugrep
              jq
              util-linux
            ];
          }
          ''
            RYOKU_NIX_UPDATE_TEST_HELPER=${./nix/scripts/ryoku-nix-update} \
              bash ${./nix/tests/test-nix-update-activation-rollback.sh}
            touch "$out"
          '';

        # Interrupted update / channel switch must stop and restore state
        ryoku-nix-update-interrupt = pkgs.runCommand
          "ryoku-nix-update-interrupt-check"
          {
            nativeBuildInputs = with pkgs; [
              bash
              coreutils
              git
              gnugrep
              jq
              python3
              util-linux
            ];
          }
          ''
            RYOKU_NIX_UPDATE_TEST_HELPER=${./nix/scripts/ryoku-nix-update} \
              bash ${./nix/tests/test-nix-update-interrupt.sh}
            touch "$out"
          '';

        ryoku-nix-update-refresh = pkgs.runCommand
          "ryoku-nix-update-refresh-check"
          {
            nativeBuildInputs = with pkgs; [
              bash
              coreutils
              gawk
              gnugrep
            ];
          }
          ''
            RYOKU_NIX_UPDATE_TEST_HELPER=${./nix/scripts/ryoku-nix-update} \
              bash ${./nix/tests/test-nix-update-refresh.sh}
            touch "$out"
          '';

        # CLI integration
        ryoku-cli-config-base = pkgs.runCommand
          "ryoku-cli-config-base-check"
          { }
          ''
            output="$(${ryoku.cli}/bin/ryoku status)"

            printf '%s\n' "$output" |
              ${pkgs.gnugrep}/bin/grep -Fq \
                "config base:   ${ryoku.desktopData}/share/ryoku/config"

            touch "$out"
          '';

        # Installer
        ryoku-install = ryokuInstall;
        ryoku-install-backend = ryokuInstallBackend;

        ryoku-barstyle-source-integrity = pkgs.runCommand
          "ryoku-barstyle-source-integrity-check"
          {
            nativeBuildInputs = [ pkgs.python3 ];
          }
          ''
            RYOKU_QSBAR_VARIANT=${./ryoku/shell/quickshell/shell/modules/bar/barstyles/qsbar/VariantRoot.qml} \
            RYOKU_BAR_PRODUCTS=${./ryoku/shell/quickshell/shell/services/BarProducts.qml} \
            RYOKU_PYTHON_BARSTYLE=${./ryoku/shell/quickshell/shell/modules/bar/barstyles/python} \
              python3 ${./nix/tests/test-barstyle-source-integrity.py}

            touch "$out"
          '';

        ryoku-session-bootstrap = pkgs.runCommand
          "ryoku-session-bootstrap-check"
          {
            nativeBuildInputs = [ pkgs.gnugrep ];
          }
          ''
            for autostart in ${ryoku.desktopData}/share/ryoku/config/hypr/modules/autostart.lua \
                             ${ryoku.desktopData}/share/ryoku/config/niri/autostart.kdl
            do
              grep -Fq 'ryoku-nix-session-start' "$autostart"
            done

            session_module=${./nix/modules/ryoku.nix}
            grep -Fq 'dbus-update-activation-environment --systemd --all' "$session_module"
            grep -Fq '    ''${materializeBestEffort}' "$session_module"
            grep -Fq 'systemctl --user restart ryoku-session.target' "$session_module"
            # The cover has to be up before the shell starts and reads its token.
            sed -n '/ryokuNixSessionStart = /,/restart ryoku-session.target/p' "$session_module" |
              grep -Fq "''${ryokuLoginCover}"
            bash ${./nix/tests/test-login-cover.sh} ${./nix/scripts/ryoku-login-cover} \
              ${hyperionHelpers}/bin/ryoku-reload-cover ${ryokuHyperion}/ryoku/shell/quickshell/reload-cover

            niri_module=${./nix/modules/ryoku.nix}
            niri_wrapper="$TMPDIR/niri-session-wrapper-source"
            sed -n '/cat > "$out\/bin\/ryoku-niri-session"/,/chmod 0755/p' "$niri_module" > "$niri_wrapper"
            grep -Fq "''${materializeBestEffort}" "$niri_wrapper"
            grep -Fq 'exec ''${ryokuNiri}/bin/niri-session' "$niri_wrapper"
            if grep -Fq '[ ! -f "$config_home/niri/config.kdl" ]' "$niri_wrapper"; then
              echo 'Niri session wrapper still conditionally skips generation materialization' >&2
              exit 1
            fi

            touch "$out"
          '';

        ryoku-notification-ownership = pkgs.runCommand
          "ryoku-notification-ownership-check"
          {
            nativeBuildInputs = [ pkgs.python3 ];
          }
          ''
            RYOKU_NIX_MODULE=${./nix/modules/ryoku.nix} \
            RYOKU_SHELL_QML=${./ryoku/shell/quickshell/shell/shell.qml} \
            RYOKU_NOTIFS_QML=${./ryoku/shell/quickshell/shell/services/Notifs.qml} \
            RYOKU_SCHEME_QML=${./ryoku/shell/quickshell/shell/services/Scheme.qml} \
            RYOKU_NOTIFICATION_CARD_QML=${./ryoku/shell/quickshell/shell/modules/notifications/NotificationCard.qml} \
            RYOKU_IRIS_THEME_QML=${./ryoku/shell/quickshell/inir/services/MaterialThemeLoader.qml} \
              python3 ${./nix/tests/test-notification-ownership.py}

            touch "$out"
          '';

        ryoku-bt-audio-watch-singleton = pkgs.runCommand
          "ryoku-bt-audio-watch-singleton-check"
          {
            nativeBuildInputs = with pkgs; [
              bash
              coreutils
              gawk
              python3
              util-linux
            ];
          }
          ''
            RYOKU_BT_AUDIO_TEST_HELPER=${./system/hardware/audio/ryoku-bt-audio} \
              python3 ${./nix/tests/test-bt-audio-watch-singleton.py}

            touch "$out"
          '';

        ryoku-qylock-staging-cleanup = pkgs.runCommand
          "ryoku-qylock-staging-cleanup-check"
          {
            nativeBuildInputs = with pkgs; [
              bash
              coreutils
              findutils
              gnugrep
              procps
              python3
              util-linux
            ];
          }
          ''
            RYOKU_QYLOCK_TEST_INSTALLER=${./ryoku/lockscreen/install-qylock} \
              python3 ${./nix/tests/test-qylock-staging-cleanup.py}

            touch "$out"
          '';

        ryoku-qylock-pam-materialization = pkgs.runCommand
          "ryoku-qylock-pam-materialization-check"
          { nativeBuildInputs = [ pkgs.python3 ]; }
          ''
            # Nix rewrites the shebang; the rest must match the local lock runtime.
            lock=${hyperionDesktopData}/share/ryoku/lockscreen/qylock/quickshell-lockscreen/lock.sh
            test -x "$lock"
            cmp <(tail -n +2 ${./ryoku/lockscreen/qylock/quickshell-lockscreen/lock.sh}) <(tail -n +2 "$lock")

            RYOKU_QYLOCK_NIX_MODULE=${./nix/modules/ryoku.nix} \
              python3 ${./nix/tests/test-qylock-pam-materialization.py}

            check_pam() {
              local qs="$1" pam="$2" libc="$3" ldd="$4"
              local links
              links=$("$ldd" "$qs/bin/.quickshell-wrapped")
              if grep -q 'not found' <<< "$links"; then
                printf '%s\n' "$links" >&2
                return 1
              fi
              grep -F "libpam.so.0 => $pam/lib/libpam.so.0 " <<< "$links"
              grep -F "libc.so.6 => $libc/lib/libc.so.6 " <<< "$links"
              for module in pam_unix pam_deny; do
                test -f "$pam/lib/security/$module.so"
                links=$("$ldd" "$pam/lib/security/$module.so")
                if grep -q 'not found' <<< "$links"; then
                  printf '%s\n' "$links" >&2
                  return 1
                fi
              done
              links=$("$ldd" "$pam/lib/security/pam_unix.so")
              grep -F "libpam.so.0 => $pam/lib/libpam.so.0 " <<< "$links"
              grep -F "libc.so.6 => $libc/lib/libc.so.6 " <<< "$links"
            }
            check_pam ${pkgs.quickshell} ${pkgs.linux-pam} ${pkgs.glibc} ${pkgs.glibc.bin}/bin/ldd
            check_pam ${hyperionQuickshell} ${hyperionPkgs.linux-pam} ${hyperionPkgs.glibc} ${hyperionPkgs.glibc.bin}/bin/ldd

            touch "$out"
          '';

        ryoku-materialize-session = import ./nix/tests/materialize-session.nix {
          inherit pkgs self;
        };
        ryoku-sddm-theme-apply = pkgs.runCommand
          "ryoku-sddm-theme-apply-check"
          { nativeBuildInputs = [ pkgs.coreutils pkgs.findutils pkgs.gawk ]; }
          ''
            RYOKU_PATH=${self} bash ${./nix/tests/test-sddm-theme-apply.sh}

            touch "$out"
          '';

        ryoku-ci-check-coverage = pkgs.runCommand
          "ryoku-ci-check-coverage"
          { nativeBuildInputs = [ pkgs.python3 ]; }
          ''
            RYOKU_CI_ROOT=${self} python3 ${./nix/tests/test-ci-check-coverage.py}
            touch "$out"
          '';

        ryoku-install-parser = pkgs.runCommand
          "ryoku-install-parser-check"
          {
            nativeBuildInputs = [
              pkgs.python3
              pkgs.nix
            ];
          }
          ''
            # nix-instantiate --parse still initialises Nix's state directory.
            # Builds cannot write /nix/var/nix, so keep the parser check's
            # otherwise-unused state inside the writable build directory.
            export NIX_STATE_DIR="$TMPDIR/nix-state"
            export NIX_LOG_DIR="$TMPDIR/nix-log"
            mkdir -p "$NIX_STATE_DIR" "$NIX_LOG_DIR"

            RYOKU_INSTALL_PARSER=${./nix/apps/ryoku-install-edit.py} \
              python3 ${./nix/tests/test-ryoku-install-edit.py}

            touch "$out"
          '';

        # User-facing deployment utility
        ryoku-materialize = ryokuMaterialize;
      };

      devShells.${system}.default = pkgs.mkShell {
        packages = with pkgs; [
          go
          cmake
          ninja
          pkg-config

          qt6.qtbase
          qt6.qtdeclarative
          qt6.qtmultimedia
          qt6.qtshadertools

          quickshell
        ];

        shellHook = ''
          export GOTOOLCHAIN=local
        '';
      };
    };
}

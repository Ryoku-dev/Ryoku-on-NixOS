{ buildGoModule, fetchFromGitHub, python3, coreutils, gnugrep, lib }:

buildGoModule {
  pname = "oni-helper";
  version = "unstable-2026-12-20";
  src = fetchFromGitHub {
    owner = "Ryoku-dev";
    repo = "oni-helper";
    rev = "f96dfcfb4ca3fe8fda85e9cb4a0b68999e4a168d";
    hash = "sha256-iD4d1qAyJW4wNljK6LDsyVWklgvNW0yxi4T4ExwBqI4=";
  };
  vendorHash = "sha256-uAukmNy/viNZciqt7ZaYQcGQVPilqGzfmMjoi6KZwzg=";
  patches = [ ../patches/oni-browser-nixos.patch ];
  subPackages = [ "cmd/oni-helper" ];
  ldflags = [ "-s" "-w" ];

  # The UI and integration tools belong to the generation, not the installer.
  preBuild = ''
    substituteInPlace cmd/oni-helper/main.go \
      --replace-fail 'script := filepath.Join(home, ".local/share/oni-helper", name)' \
        'script := filepath.Join(filepath.Dir(exe), "../share/oni-helper", name)' \
      --replace-fail 'ui := filepath.Join(home, ".local/share/oni-helper/ui")' \
        'ui := "'"$out"'/share/oni-helper/ui"' \
      --replace-fail 'exec.LookPath("python3")' 'exec.LookPath("${python3}/bin/python3")'
    sed -i '/^func setupTool(/,/^}/s/home, err := os.UserHomeDir()/exe, err := os.Executable()/' cmd/oni-helper/main.go
  '';

  # The upstream test runner intentionally restricts its fake harness PATH.
  preCheck = ''
    substituteInPlace cmd/oni-helper/oni_helper_test.go \
      --replace-fail '/usr/bin:/bin' '${lib.makeBinPath [ coreutils gnugrep ]}' \
      --replace-fail '/bin/sleep' '${coreutils}/bin/sleep'
  '';

  doInstallCheck = true;
  installCheckPhase = ''
    ${python3}/bin/python3 -I ${../tests/test-oni-browsers.py} "$out"
  '';

  postInstall = ''
    share="$out/share/oni-helper"
    mkdir -p "$share/browser/dist"
    cp -r ui "$share/"
    cp -r browser/{packages,register.py} "$share/browser/"
    for family in chromium firefox; do
      mkdir -p "$share/browser/dist/$family"
      cp browser/manifest.$family.json "$share/browser/dist/$family/manifest.json"
      cp -r browser/src "$share/browser/dist/$family/"
    done
    # Keep mutable connection markers in the user's profile; verify the
    # immutable extension packages against upstream's digests and store owner.
    substituteInPlace "$share/browser/register.py" \
      --replace-fail 'Path.home() / ".local/bin/oni-helper"' 'Path("/run/current-system/sw/bin/oni-helper")' \
      --replace-fail 'DIST = Path.home() / ".local/share/oni-helper/browser/dist"' \
        'STATE = Path.home() / ".local/share/oni-helper/browser"
DIST = Path(__file__).parent / "dist"' \
      --replace-fail 'def write(path, data, mode):' 'def write(path, data, mode):
    if path.parent == STATE:
        STATE.mkdir(parents=True, exist_ok=True, mode=0o700)' \
      --replace-fail 'DIST.parent / (".' 'STATE / (".' \
      --replace-fail 'BUNDLED_CRX, os.getuid(),' 'BUNDLED_CRX, 0,' \
      --replace-fail 'verified(XPI, os.getuid(),' 'verified(XPI, 0,'

    cp packaging/shortcuts.py "$share/"
    # Separate marker from the mutable installer's file ownership receipt.
    substituteInPlace "$share/shortcuts.py" \
      --replace-fail 'HOME / ".local/bin/oni-helper"' 'Path("/run/current-system/sw/bin/oni-helper")' \
      --replace-fail 'SHARE / ".install.json"' 'SHARE / ".nixos-shortcuts.json"' \
      --replace-fail 'if SHARE.is_symlink() or not RECEIPT.is_file():' 'if SHARE.is_symlink():' \
      --replace-fail 'record = json.loads(RECEIPT.read_text())' 'record = json.loads(RECEIPT.read_text()) if RECEIPT.exists() else {}' \
      --replace-fail '        drop_legacy_block()' '        # Do not edit legacy user configuration.' \
      --replace-fail '    moving = record.get("shortcuts") is True' '    if live is None:
        raise SystemExit("Ryoku Hub is not ready for shortcut registration")
    moving = record.get("shortcuts") is True'
    install -Dm644 packaging/dev.ryoku.OniHelper.desktop "$out/share/applications/dev.ryoku.OniHelper.desktop"
    install -Dm644 packaging/dev.ryoku.OniHelper.svg "$out/share/icons/hicolor/scalable/apps/dev.ryoku.OniHelper.svg"
    install -Dm644 packaging/oni-helper.service "$out/lib/systemd/user/oni-helper.service"
    substituteInPlace "$out/lib/systemd/user/oni-helper.service" --replace-fail '%h/.local/bin/oni-helper' "$out/bin/oni-helper"
    install -Dm644 LICENSE "$out/share/licenses/oni-helper/LICENSE"
    install -Dm644 NOTICE "$out/share/licenses/oni-helper/NOTICE"
  '';
}

{ lib, stdenv, fetchurl, patchelf, autoPatchelfHook, alsa-lib, at-spi2-core, cairo
, cups, dbus, expat, glib, gtk3, libgbm, nspr, nss, pango, systemd
, libxkbcommon, libX11, libxcb, libXcomposite, libXdamage, libXext
, libXfixes, libXrandr, libGL, wayland }:

stdenv.mkDerivation (finalAttrs: {
  pname = "ryoni";
  version = "0.8.16";
  src = fetchurl {
    url = "https://github.com/Ryoku-dev/ryoni/releases/download/ryoni-v${finalAttrs.version}/ryoni-linux-x86_64.tar.gz";
    hash = "sha256-CoC+D40B3fvQNKr0KVHMvMtJQWxvtnBJR0YVzMfxlzU=";
  };

  nativeBuildInputs = [ patchelf autoPatchelfHook ];
  buildInputs = [
    stdenv.cc.cc.lib alsa-lib at-spi2-core cairo cups dbus expat glib gtk3
    libgbm nspr nss pango systemd libxkbcommon libX11 libxcb libXcomposite
    libXdamage libXext libXfixes libXrandr
  ];
  runtimeDependencies = [ libGL wayland ];
  # The standalone OMP executable carries its application in the binary.
  dontStrip = true;

  installPhase = ''
    runHook preInstall
    root=$out/lib/ryoni
    mkdir -p "$root" "$out/bin"
    cp -a bin desktop electron engine oni-helper runtime skills units LICENSE "$root/"
    # Host audio libraries can require a newer glibc than the pinned runtime.
    substituteInPlace "$root/bin/ryoku-ryoni" \
      --replace-fail 'unset ELECTRON_RUN_AS_NODE' 'unset LD_LIBRARY_PATH ELECTRON_RUN_AS_NODE'
    # Prefer the desktop helper. Retain the bundled installer outside Ryoku.
    substituteInPlace "$root/desktop/dist-electron/oni-helper.mjs" \
      --replace-fail 'const installed = join(homedir(), ".local/bin/oni-helper");' \
        'const systemHelper = "/run/current-system/sw/bin/oni-helper";
    const installed = existsSync(systemHelper) ? systemHelper : join(homedir(), ".local/bin/oni-helper");'
    substituteInPlace "$root/units/ryoni-runtime.service" \
      --replace-fail '/usr/bin/env ryoku-ryoni-engine' "$out/bin/ryoku-ryoni-engine" \
      --replace-fail '%h/.local/bin:/usr/local/bin:/usr/bin' '%h/.local/bin:%h/.nix-profile/bin:/etc/profiles/per-user/%u/bin:/run/current-system/sw/bin'
    install -Dm644 "$root/units/ryoni-runtime.service" "$out/lib/systemd/user/ryoni-runtime.service"
    ln -s "$root"/bin/ryoku-ryoni{,-engine} "$out/bin/"
    ln -s ryoku-ryoni "$out/bin/ryoni"
    install -Dm644 ryoku-ryoni.desktop "$out/share/applications/ryoku-ryoni.desktop"
    install -Dm644 ryoni.png "$out/share/icons/hicolor/256x256/apps/ryoni.png"
    runHook postInstall
  '';

  # Adding an RPATH breaks the embedded Bun executable. OMP only needs glibc.
  dontAutoPatchelf = true;
  postFixup = ''
    mv "$out/lib/ryoni/runtime/omp" "$TMPDIR/omp"
    # Adding the Electron RUNPATH to this Go executable crashes ld.so before main.
    helper="$out/lib/ryoni/oni-helper/bin/oni-helper"
    mv "$helper" "$TMPDIR/oni-helper"
    autoPatchelf "$out"
    patchelf --set-interpreter "$(cat "$NIX_CC/nix-support/dynamic-linker")" \
      --output "$helper" "$TMPDIR/oni-helper"
    # ANGLE loads native EGL from a shared library, outside Electron's RUNPATH.
    for library in "$out"/lib/ryoni/electron/{libEGL,libGLESv2}.so; do
      patchelf --add-rpath "${lib.makeLibraryPath [ libGL wayland ]}" "$library"
    done
    patchelf --set-interpreter "$(cat "$NIX_CC/nix-support/dynamic-linker")" \
      --output "$out/lib/ryoni/runtime/omp" "$TMPDIR/omp"
  '';
  doInstallCheck = true;
  installCheckPhase = ''
    test -x "$out/bin/ryoku-ryoni-engine"
    grep -Fx "ExecStart=$out/bin/ryoku-ryoni-engine serve" "$out/lib/systemd/user/ryoni-runtime.service"
    HOME="$TMPDIR" "$out/lib/ryoni/oni-helper/bin/oni-helper" --help
    HOME="$TMPDIR" "$out/lib/ryoni/runtime/omp" --version
    "$out/lib/ryoni/runtime/node" --version
    ELECTRON_RUN_AS_NODE=1 "$out/lib/ryoni/electron/electron" -p process.versions.electron
  '';

  meta = {
    mainProgram = "ryoni";
    platforms = [ "x86_64-linux" ];
    homepage = "https://github.com/Ryoku-dev/ryoni";
  };
})

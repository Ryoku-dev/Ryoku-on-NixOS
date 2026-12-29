{ pkgs }:

let
  trustedRootPath = pkgs.lib.makeBinPath (with pkgs; [
    coreutils
    diffutils
    git
    gnugrep
    gnused
    gawk
    jq
    nix
    nixos-install-tools
    parted
    pciutils
    util-linux
    dosfstools
    efibootmgr
    e2fsprogs
    btrfs-progs
    systemd
    whois
  ]);

  backendScript = builtins.replaceStrings
    [
      "@TRUSTED_ROOT_PATH@"
      "@COREUTILS_ENV@"
      "@INSTALL_EDIT@"
      "@ISO_CONFIGS@"
      "@ZONEINFO_ROOT@"
      "@EDK2_SHELL@"
    ]
    [
      trustedRootPath
      "${pkgs.coreutils}/bin/env"
      "${./ryoku-install-edit.py}"
      "${../iso-configs}"
      "${pkgs.tzdata}/share/zoneinfo"
      "${pkgs.edk2-uefi-shell}/shell.efi"
    ]
    (builtins.readFile ./ryoku-install-backend.sh);
in
pkgs.writeShellApplication {
  name = "ryoku-install-backend";

  runtimeInputs = with pkgs; [
    coreutils
    curl
    diffutils
    git
    gnugrep
    gnused
    gawk
    jq
    nix
    nixos-install-tools
    parted
    pciutils
    util-linux
    dosfstools
    efibootmgr
    e2fsprogs
    btrfs-progs
    python3
    systemd
    whois
  ];

  text = backendScript;
}

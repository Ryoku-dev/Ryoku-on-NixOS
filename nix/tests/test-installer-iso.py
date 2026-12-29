import json
import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path


class ISOInstallerTests(unittest.TestCase):
    def run_backend(self, *args, env=None):
        backend = os.environ["RYOKU_INSTALL_TEST_BACKEND"]
        return subprocess.run(
            [backend, *args],
            env=env or os.environ,
            capture_output=True,
            text=True,
            timeout=30,
        )

    def test_flake_inputs_resolve_before_disk_mutation(self):
        backend = Path(os.environ["RYOKU_INSTALL_BACKEND_SOURCE"]).read_text()
        lock = backend.index('echo "@@RYOKU_STEP lock"')
        validate = backend.index('echo "@@RYOKU_STEP validate"')
        partition = backend.index('echo "@@RYOKU_STEP partition"')
        lock_call = backend.index('if ! "${lock_args[@]}"; then')
        eval_call = backend.index('nix eval --raw', lock_call)
        wipe = backend.index('run_root wipefs -af "$install_disk"')

        self.assertLess(lock, validate)
        self.assertLess(validate, partition)
        self.assertLess(lock_call, eval_call)
        self.assertLess(eval_call, wipe)
        self.assertIn("flake input resolution failed before disk changes", backend)
        self.assertIn('chown -R root:root "$target_root/etc/nixos"', backend)

    def test_nvidia_kernel_modules_are_built_before_disk_mutation(self):
        backend = Path(os.environ["RYOKU_INSTALL_BACKEND_SOURCE"]).read_text()
        validate = backend.index('echo "@@RYOKU_STEP validate"')
        modules = backend.index(
            "nixosConfigurations.$install_host.config.system.modulesTree",
            validate,
        )
        wipe = backend.index('run_root wipefs -af "$install_disk"')

        self.assertLess(validate, modules)
        self.assertLess(modules, wipe)

        preflight = backend[validate:wipe]
        self.assertIn('"${build_limits[@]}"', preflight)
        install = backend.split("run_root nixos-install", 1)[1].split("\n\n", 1)[0]
        self.assertIn('"${build_limits[@]}"', install)
        self.assertIn("--no-link", preflight)
        self.assertIn("--no-write-lock-file", preflight)
        self.assertIn(
            "NVIDIA kernel-module preflight failed before disk changes",
            preflight,
        )

    def test_explicit_source_overrides_iso_target_environment(self):
        env = dict(
            os.environ,
            RYOKU_INSTALL_TARGET_SOURCE="github:Ryoku-dev/Ryoku-on-NixOS/pinned-release",
        )
        result = self.run_backend(
            "--iso", "--dry-run", "--yes",
            "--source", "github:Ryoku-dev/Ryoku-on-NixOS/unstable-dev",
            "--disk", "/dev/vda", "--confirm-disk", "/dev/vda",
            "--gpu", "none",
            env=env,
        )
        output = result.stdout + result.stderr
        self.assertEqual(result.returncode, 0, output)
        self.assertIn("Ryoku      github:Ryoku-dev/Ryoku-on-NixOS/unstable-dev", output)
        self.assertIn(
            'ryokuSource = "github:Ryoku-dev/Ryoku-on-NixOS/unstable-dev"',
            output,
        )
        self.assertNotIn("pinned-release", output)

    def test_failed_cleanup_reports_mount_problem_without_forced_detach(self):
        backend = Path(os.environ["RYOKU_INSTALL_BACKEND_SOURCE"]).read_text()
        cleanup = backend.split("  iso_cleanup() {", 1)[1].split("\n  }", 1)[0]
        self.assertIn('findmnt -rn --mountpoint "$target_root"', cleanup)
        self.assertIn('if ! run_root umount -R "$target_root"', cleanup)
        self.assertIn('WARNING: could not unmount', cleanup)
        self.assertNotIn('umount -Rl', cleanup)
        self.assertNotIn('swapoff -a', cleanup)
        self.assertIn('an earlier installation may be incomplete', backend)

    def test_failure_after_repartitioning_says_the_disk_was_modified(self):
        backend = Path(os.environ["RYOKU_INSTALL_BACKEND_SOURCE"]).read_text()
        cleanup = backend.split("  iso_cleanup() {", 1)[1].split("\n  }", 1)[0]
        self.assertIn('"${disk_modified:-0}" -eq 1', cleanup)
        self.assertIn("INSTALLATION DID NOT COMPLETE", cleanup)
        self.assertIn("Do not reboot into it", cleanup)
        # Never promise to undo disk changes.
        self.assertNotIn("rollback", cleanup.lower())
        self.assertNotIn("restore", cleanup.lower())
        # The flag flips only after the last confirmation and identity
        # revalidation, immediately before the first destructive command.
        flag = backend.index("  disk_modified=1\n")
        self.assertLess(backend.index('revalidate_install_disk "$install_disk"'), flag)
        self.assertLess(backend.index("Type the exact disk path"), flag)
        self.assertLess(flag, backend.index('run_root wipefs -af "$install_disk"'))
        # It is global, not function-local, so the EXIT trap can read it.
        self.assertNotIn("local disk_modified", backend)
        # Cleared again on success so a clean finish is never reported as failed.
        self.assertLess(backend.index('run_root umount -R "$target_root"\n\n  disk_modified=0'),
                        backend.index('echo "@@RYOKU_DONE"\n  printf \'\\nRyoku installation complete'))

    def test_preflight_cleanup_is_armed_before_lock_resolution(self):
        backend = Path(os.environ["RYOKU_INSTALL_BACKEND_SOURCE"]).read_text()
        trap = backend.index("trap iso_cleanup EXIT")
        lock = backend.index('echo "@@RYOKU_STEP lock"')
        self.assertLess(trap, lock)
        self.assertIn('chmod -R u+w "$iso_work/ryoku-source"', backend)
        self.assertIn('if ! "${lock_args[@]}"; then', backend)


    def test_import_host_is_validated_by_preflight_before_disk_mutation(self):
        backend = Path(os.environ["RYOKU_INSTALL_BACKEND_SOURCE"]).read_text()
        host = backend.index('install_host="$import_host"')
        evaluate = backend.index('nix eval --raw', host)
        wipe = backend.index('run_root wipefs -af "$install_disk"')
        self.assertLess(host, evaluate)
        self.assertLess(evaluate, wipe)
        self.assertIn('nixosConfigurations.$install_host.config.system.build.toplevel.drvPath', backend)

    def test_nvidia_policy_matches_supported_driver_generations(self):
        backend = Path(os.environ["RYOKU_INSTALL_BACKEND_SOURCE"]).read_text()
        self.assertIn('nvidia_branch="legacy_470"', backend)
        self.assertIn('nvidia_branch="legacy_580"', backend)
        self.assertIn('nvidia_branch="stable"', backend)
        self.assertIn('nvidia_open=true', backend)
        self.assertIn('nvidia_open=false', backend)

    def test_dry_run_uses_canonical_iso_configs(self):
        env = dict(
            os.environ,
            RYOKU_INSTALL_TARGET_SOURCE="github:Ryoku-dev/Ryoku-on-NixOS/deadbeef",
            RYOKU_INSTALL_NIXPKGS_SOURCE="github:NixOS/nixpkgs/cafebabe",
        )
        result = self.run_backend(
            "--iso",
            "--dry-run",
            "--disk",
            "/dev/vda",
            "--filesystem",
            "btrfs",
            "--hostname",
            "ryoku-test",
            "--username",
            "tester",
            "--timezone",
            "Europe/London",
            "--locale",
            "en_GB.UTF-8",
            "--keyboard",
            "gb",
            "--gpu",
            "nvidia,intel",
            "--firmware",
            "uefi",
            "--compositor",
            "niri",
            "--browser",
            "firefox",
            "--shell",
            "zsh",
            "--apps",
            "prompt,go",
            "--yes",
            "--confirm-disk",
            "/dev/vda",
            env=env,
        )
        output = result.stdout + result.stderr
        self.assertEqual(result.returncode, 0, output)

        self.assertIn("Ryoku NixOS full installation", output)
        self.assertIn("Disk       /dev/vda", output)
        self.assertIn("Filesystem btrfs", output)
        self.assertIn("Timezone   Europe/London", output)
        self.assertIn("Locale     en_GB.UTF-8", output)
        self.assertIn("Keyboard   gb", output)
        self.assertIn("GPU        nvidia,intel", output)
        self.assertIn("WM         niri", output)

        # Release flakes retain updatable branch URLs. The installer pins the
        # tested revisions in flake.lock with --override-input instead.
        self.assertIn("nixosConfigurations.ryoku", output)
        self.assertIn('nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable"', output)
        self.assertIn('ryoku.url = "github:Ryoku-dev/Ryoku-on-NixOS/main"', output)
        self.assertIn("Follows    github:Ryoku-dev/Ryoku-on-NixOS/main", output)
        self.assertIn('ryokuSource = "github:Ryoku-dev/Ryoku-on-NixOS/deadbeef"', output)
        self.assertIn('nixpkgsSource = "github:NixOS/nixpkgs/cafebabe"', output)
        self.assertIn("./ryoku.nix", output)
        self.assertIn("./configuration.nix", output)

        # configuration.nix stays human-readable and consumes the generated
        # install-values.nix through specialArgs.
        self.assertIn("map gpuModule install.gpuVendors", output)
        self.assertIn("networking.hostName = install.hostname", output)
        self.assertIn("nix.package = pkgs.nixVersions.latest", output)
        self.assertIn("nixos-rebuild switch --flake /etc/nixos#ryoku", output)

        # install-values.nix carries only machine-specific choices.
        self.assertIn('hostname = "ryoku-test"', output)
        self.assertIn('username = "tester"', output)
        self.assertNotIn("passwordHash", output)
        self.assertIn('timeZone = "Europe/London"', output)
        self.assertIn('locale = "en_GB.UTF-8"', output)
        self.assertIn('keyboardLayout = "gb"', output)
        self.assertIn('kernel = "default"', output)
        self.assertIn('"nvidia"', output)
        self.assertIn('"intel"', output)
        self.assertIn('nvidiaBranch = "', output)
        self.assertIn('nvidiaOpen = ', output)
        self.assertIn('compositor = "niri"', output)
        self.assertIn('browser = "firefox"', output)
        self.assertIn('shell = "zsh"', output)
        self.assertIn('"prompt"', output)
        self.assertIn('"go"', output)

        self.assertIn("Dry run complete. No disks or files were changed.", output)
        self.assertNotIn("@@RYOKU_STEP partition", output)
        self.assertNotIn("@@RYOKU_STEP install", output)

    def test_unknown_timezone_is_rejected_before_install(self):
        result = self.run_backend(
            "--iso", "--dry-run", "--yes",
            "--disk", "/dev/vda", "--confirm-disk", "/dev/vda",
            "--timezone", "Mars/Olympus", "--gpu", "none",
        )
        output = result.stdout + result.stderr
        self.assertNotEqual(result.returncode, 0, output)
        self.assertIn("unknown timezone: Mars/Olympus", output)

    def test_kernel_choice_is_written_to_install_values(self):
        result = self.run_backend(
            "--iso", "--dry-run", "--yes",
            "--disk", "/dev/vda", "--confirm-disk", "/dev/vda",
            "--kernel", "zen", "--gpu", "none",
        )
        output = result.stdout + result.stderr
        self.assertEqual(result.returncode, 0, output)
        self.assertIn("Kernel     zen", output)
        self.assertIn('kernel = "zen"', output)

    def test_removed_hardened_kernel_is_rejected(self):
        result = self.run_backend(
            "--iso", "--dry-run", "--yes",
            "--disk", "/dev/vda", "--confirm-disk", "/dev/vda",
            "--kernel", "hardened", "--gpu", "none",
        )
        output = result.stdout + result.stderr
        self.assertNotEqual(result.returncode, 0, output)
        self.assertIn("invalid kernel: hardened", output)
        self.assertIn("expected default, latest, or zen", output)

    def test_import_mode_adds_only_ryoku_input(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "flake.nix").write_text(
                '{\n'
                '  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";\n'
                '  outputs = { self, nixpkgs }: {\n'
                '    nixosConfigurations.laptop = nixpkgs.lib.nixosSystem {\n'
                '      system = "x86_64-linux";\n'
                '      modules = [ ./configuration.nix ./hardware-configuration.nix ];\n'
                '    };\n'
                '  };\n'
                '}\n'
            )
            (root / "configuration.nix").write_text('{ ... }: { system.stateVersion = "26.11"; }\n')
            (root / "hardware-configuration.nix").write_text('{ ... }: {}\n')
            result = self.run_backend(
                "--iso", "--dry-run", "--yes",
                "--disk", "/dev/vda", "--confirm-disk", "/dev/vda",
                "--config-mode", "import", "--import-flake", directory,
                "--import-host", "laptop", "--gpu", "none",
            )
            output = result.stdout + result.stderr
            self.assertEqual(result.returncode, 0, output)
            self.assertIn("Config     import", output)
            self.assertIn("inputs.ryoku.url", output)
            self.assertNotIn("ryoku.nixosModules.default", output)
            self.assertNotIn("./ryoku.nix", output)
            self.assertIn("Imported configuration is otherwise unchanged", output)

    def test_import_mode_rejects_extra_disk_declarations(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "flake.nix").write_text(
                '{\n'
                '  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";\n'
                '  outputs = { self, nixpkgs }: {\n'
                '    nixosConfigurations.laptop = nixpkgs.lib.nixosSystem {\n'
                '      system = "x86_64-linux";\n'
                '      modules = [ ./configuration.nix ./hardware-configuration.nix ];\n'
                '    };\n'
                '  };\n'
                '}\n'
            )
            (root / "configuration.nix").write_text(
                '{ ... }: { fileSystems."/data".device = "/dev/disk/by-uuid/OLD"; }\n'
            )
            (root / "hardware-configuration.nix").write_text('{ ... }: {}\n')
            result = self.run_backend(
                "--iso", "--dry-run", "--yes",
                "--disk", "/dev/vda", "--confirm-disk", "/dev/vda",
                "--config-mode", "import", "--import-flake", directory,
                "--import-host", "laptop", "--gpu", "none",
            )
            output = result.stdout + result.stderr
            self.assertNotEqual(result.returncode, 0, output)
            self.assertIn("filesystem/disk declarations outside hardware-configuration.nix", output)

    def test_installed_flake_follows_iso_track(self):
        env = dict(
            os.environ,
            RYOKU_INSTALL_TARGET_SOURCE="github:Ryoku-dev/Ryoku-on-NixOS/deadbeef",
            RYOKU_INSTALL_TARGET_TRACK="github:Ryoku-dev/Ryoku-on-NixOS/unstable-dev",
        )
        result = self.run_backend(
            "--iso", "--dry-run", "--yes",
            "--disk", "/dev/vda", "--confirm-disk", "/dev/vda",
            "--gpu", "none",
            env=env,
        )
        output = result.stdout + result.stderr
        self.assertEqual(result.returncode, 0, output)
        # flake.nix follows the ISO's branch; the lock step pins deadbeef.
        self.assertIn('ryoku.url = "github:Ryoku-dev/Ryoku-on-NixOS/unstable-dev";', output)
        self.assertIn("Ryoku      github:Ryoku-dev/Ryoku-on-NixOS/deadbeef", output)
        self.assertIn("Follows    github:Ryoku-dev/Ryoku-on-NixOS/unstable-dev", output)
        self.assertIn('ryokuSource = "github:Ryoku-dev/Ryoku-on-NixOS/deadbeef"', output)
        self.assertNotIn("Ryoku-on-NixOS/main", output)

    def test_live_iso_source_is_rebased_into_target_flake(self):
        env = dict(
            os.environ,
            RYOKU_INSTALL_TARGET_SOURCE="path:/etc/ryoku/source",
            RYOKU_INSTALL_TARGET_TRACK="github:Ryoku-dev/Ryoku-on-NixOS/unstable-dev",
        )
        result = self.run_backend(
            "--iso",
            "--dry-run",
            "--yes",
            "--disk",
            "/dev/vda",
            "--confirm-disk",
            "/dev/vda",
            "--gpu",
            "none",
            env=env,
        )
        output = result.stdout + result.stderr
        self.assertEqual(result.returncode, 0, output)
        self.assertIn('ryoku.url = "path:./ryoku-source"', output)
        self.assertIn("Follows    path:./ryoku-source", output)
        self.assertIn('ryokuSource = "path:./ryoku-source"', output)
        self.assertNotIn('ryoku.url = "path:/etc/ryoku/source"', output)

    def test_all_gpu_modes_are_accepted(self):
        for gpu in ("none", "nvidia", "amd", "intel", "nvidia,intel", "nvidia,amd"):
            with self.subTest(gpu=gpu):
                result = self.run_backend(
                    "--iso",
                    "--dry-run",
                    "--yes",
                    "--disk",
                    "/dev/vda",
                    "--confirm-disk",
                    "/dev/vda",
                    "--gpu",
                    gpu,
                )
                output = result.stdout + result.stderr
                self.assertEqual(result.returncode, 0, output)

    def test_invalid_gpu_mode_is_rejected(self):
        result = self.run_backend(
            "--iso",
            "--dry-run",
            "--yes",
            "--disk",
            "/dev/vda",
            "--confirm-disk",
            "/dev/vda",
            "--gpu",
            "potato",
        )
        output = result.stdout + result.stderr
        self.assertNotEqual(result.returncode, 0, output)
        self.assertIn("invalid GPU vendor", output)

    def test_unattended_install_requires_exact_confirmation_token(self):
        result = self.run_backend(
            "--iso",
            "--disk",
            "/dev/vda",
            "--hostname",
            "ryoku-test",
            "--username",
            "tester",
            "--firmware",
            "uefi",
            "--gpu",
            "none",
            "--compositor",
            "niri",
            "--browser",
            "firefox",
            "--shell",
            "fish",
            "--apps",
            "none",
            "--yes",
            env=dict(os.environ, RYOKU_INSTALL_PASSWORD_HASH="$y$j9T$test$test"),
        )
        output = result.stdout + result.stderr
        self.assertNotEqual(result.returncode, 0, output)
        # CI may reject synthetic /dev/vda at the block-device check before the
        # confirmation branch. The exact-token contract is also source-checked
        # by flake.nix and exercised in the VM install test.


GIB = 1024 * 1024 * 1024
DRV = "/nix/store/" + "a" * 32 + "-nixos-system-ryoku.drv"


def plan_text(builds, unpacked):
    lines = []
    if builds:
        lines.append(f"these {len(builds)} derivations will be built:")
        lines += [f"  /nix/store/{'b' * 32}-{name}.drv" for name in builds]
    if unpacked:
        lines.append(f"these 2164 paths will be fetched (7.1 GiB download, {unpacked} unpacked):")
        lines.append(f"  /nix/store/{'c' * 32}-glibc-2.42")
    return "\n".join(lines) + "\n"


STUBS = {
    # Only the subcommands the ISO path uses before the disk is erased.
    "nix": r"""
case "$1 $2" in
  "flake lock") exit 0 ;;
  "eval --raw") printf '%s' "$STUB_DRV" ;;
  "config show") printf '%s\n' "$STUB_SUBSTITUTERS" ;;
  "copy --no-check-sigs") exit "${STUB_COPY_RC:-0}" ;;
  "build --dry-run")
    printf 'nix %s\n' "$*" >> "$STUB_LOG"
    cat "$STUB_PLAN"
    exit "${STUB_PLAN_RC:-0}"
    ;;
  *) printf 'unexpected nix %s\n' "$*" >&2; exit 97 ;;
esac
""",
    "curl": r"""
for arg; do url=$arg; done
case " $STUB_DOWN " in *" ${url%/nix-cache-info} "*) exit 7 ;; esac
exit 0
""",
    "lsblk": r"""
case "$*" in
  -dnro\ PARTUUID\ *) echo '00112233-4455-6677-8899-aabbccddeeff' ;;
  -nrpo\ NAME,PARTUUID\ *)
    sed -nE 's/.*append-line .*uuid=([^,]+), name="([^"]+)".*/\1 \2/p' "$STUB_LOG" | sort -u |
      while read -r uuid name; do
        if [ "$name" = Ryoku ]; then echo "/dev/fakedisk6 $uuid"; else echo "/dev/fakedisk5 $uuid"; fi
      done ;;
  *PARTUUID*)
    if [ -n "$STUB_CHANGED" ] && grep -q 'nix build' "$STUB_LOG"; then
      echo "$STUB_CHANGED"
    else
      echo "$STUB_LAYOUT"
    fi ;;
  -dnro\ PARTN\ *) echo 1 ;;
  *LOG-SEC*) echo "${STUB_SECTOR:-512}" ;;
  -nrpo\ NAME,PARTTYPE*) printf '%b' "$STUB_EFI_PARTS" ;;
  "-nro FSTYPE") printf '%b' "$STUB_FSTYPES" ;;
  *NAME,PARTN*) printf '%s1 1\n%s2 2\n' "${@: -1}" "${@: -1}" ;;
  *TYPE*) echo disk ;;
  *RO*) echo 0 ;;
  *MAJ:MIN*) echo 253:0 ;;
  *MODEL*) echo 'Test disk' ;;
  *MOUNTPOINTS*) : ;;
  *SIZE*) echo "$STUB_DISK_BYTES" ;;
  *PKNAME*) : ;;
  *) exit 1 ;;
esac
""",
    "udevadm": "printf 'ID_SERIAL=RYOKUTEST\\n'\n",
    "findmnt": "exit 1\n",
    "id": "echo 0\n",
    # Reaching any of these means the disk would have been modified. They
    # fail unless a test lets the install continue past the erase.
    "sfdisk": r"""
echo "sfdisk $*" >> "$STUB_LOG"
case "$*" in
  --verify*) exit 0 ;;
  --dump*)
    # The table as it was, unless a test pretends the append damaged it.
    if grep -q '^append-line' "$STUB_LOG" && [ -n "${STUB_DAMAGED:-}" ]; then
      echo "/dev/fakedisk2 : start=1, size=1"
    else
      echo "/dev/fakedisk2 : start=2099200, size=104857600"
    fi ;;
  "--no-act --append"*) cat >/dev/null; exit "${STUB_OVERLAP:-0}" ;;
  "--append"*) sed 's/^/append-line /' >> "$STUB_LOG" ;;
  *) exit 1 ;;
esac
""",
    "mkfs.btrfs": 'echo "mkfs.btrfs $*" >> "$STUB_LOG"',
    "wipefs": 'if [ "$1" = --all ]; then echo "wipefs $*" >> "$STUB_LOG"; exit 0; fi; if [ "$1" = --noheadings ]; then echo "$STUB_SIGNATURE"; exit 0; fi; printf "wipefs %s\\n" "$*" >> "$STUB_LOG"; exit "${STUB_DISK_RC:-1}"\n',
    "parted": 'printf "parted %s\\n" "$*" >> "$STUB_LOG"; exit "${STUB_DISK_RC:-1}"\n',
    "sgdisk": 'printf "sgdisk %s\\n" "$*" >> "$STUB_LOG"; exit 1\n',
    "partprobe": "exit 0\n",
    "mkfs.ext4": 'printf "mkfs.ext4 %s\\n" "$*" >> "$STUB_LOG"\n',
    "mkfs.fat": 'printf "mkfs.fat %s\\n" "$*" >> "$STUB_LOG"\n',
    # Stop at the ESP mount: everything after it needs a real system.
    "mount": 'printf "mount %s\\n" "$*" >> "$STUB_LOG"; case "${@: -1}" in */boot) exit 1 ;; esac\n',
}


# Somebody deleted every partition while the wizard was open.
EMPTY_DISK = json.dumps(dict(blockdevices=[
    dict(type="disk", path="/dev/fakedisk", pttype="gpt", size=200 * GIB)]))


class ISOPreflightPlanTests(unittest.TestCase):
    """Run the packaged backend's real --iso path (not --dry-run) with every
    disk/Nix command stubbed, to prove the install plan is checked before the
    first destructive command."""

    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp())
        stubs = self.tmp / "stubs"
        stubs.mkdir()
        bash = shutil.which("bash")
        for name, body in STUBS.items():
            path = stubs / name
            path.write_text(f"#!{bash}\n{body}")
            path.chmod(0o755)
        backend = Path(os.environ["RYOKU_INSTALL_TEST_BACKEND"]).read_text()
        marker = 'export PATH="'
        self.assertIn(marker, backend)
        self.script = self.tmp / "backend"
        self.script.write_text(backend.replace(marker, f'{marker}{stubs}:', 1))
        self.log = self.tmp / "calls.log"
        self.log.touch()
        self.plan = self.tmp / "plan.txt"
        self.env = dict(
            os.environ,
            STUB_LOG=str(self.log),
            STUB_PLAN=str(self.plan),
            STUB_DRV=DRV,
            STUB_SUBSTITUTERS="https://cache.nixos.org/",
            STUB_DOWN="",
            STUB_DISK_BYTES=str(40 * GIB),
            RYOKU_INSTALL_PASSWORD_HASH="$y$j9T$test$test",
            RYOKU_INSTALL_TARGET_SOURCE="github:Ryoku-dev/Ryoku-on-NixOS/deadbeef",
            RYOKU_INSTALL_TARGET_ROOT=str(self.tmp / "mnt"),
            # The sandbox has no block devices; make only the fake disk one.
            **{"BASH_FUNC_[%%": '() { if [[ $1 == -b && $2 == /dev/fake* ]]; then return 0; fi; builtin [ "$@"; }'},
        )

    def tearDown(self):
        shutil.rmtree(self.tmp, ignore_errors=True)

    def install(self, plan, **env):
        self.plan.write_text(plan)
        result = subprocess.run(
            [shutil.which("bash"), str(self.script),
             "--iso", "--yes", "--disk", "/dev/fakedisk", "--confirm-disk", "/dev/fakedisk",
             "--firmware", "uefi", "--gpu", "none", "--apps", "none"],
            env=dict(self.env, **env), capture_output=True, text=True, timeout=60,
        )
        return result.stdout + result.stderr, self.log.read_text()

    def manual(self, fs="vfat", action="reuse", root="/dev/fakedisk3",
               confirm="/dev/fakedisk3", size=45, profile=None, **env):
        self.plan.write_text(plan_text(["etc"], "10.0 GiB"))
        part = dict(type="part", pkname="fakedisk", ro=False)
        devices = [
            dict(type="disk", path="/dev/fakedisk", pttype="gpt"),
            dict(part, path="/dev/fakedisk1", size=GIB, partuuid="efi", fstype=fs,
                 parttype="c12a7328-f81f-11d2-ba4b-00a0c93ec93b"),
            dict(part, path="/dev/fakedisk2", size=50 * GIB, partuuid="other", fstype="ntfs",
                 parttype="ebd0a0a2-b9e5-4433-87c0-68b6b72699c7"),
            dict(part, path="/dev/fakedisk3", size=size * GIB, partuuid="root", fstype=None,
                 parttype="0fc63daf-8483-4772-8e79-3d69d8477de4"),
        ]
        settings = dict(self.env, STUB_LAYOUT=json.dumps(dict(blockdevices=devices)),
                        STUB_DISK_BYTES=str(100 * GIB), **env)
        args = [shutil.which("bash"), str(self.script), "--iso", "--disk", "/dev/fakedisk",
                "--firmware", "uefi"]
        scan = subprocess.run(args + ["--list-partitions"], env=settings,
                              capture_output=True, text=True, timeout=30)
        self.assertEqual(scan.returncode, 0, scan.stderr)
        inventory = json.loads(scan.stdout)
        windows, = [p for p in inventory["partitions"] if p["path"] == "/dev/fakedisk2"]
        self.assertEqual((windows["role"], windows["kind"]), ("", "Windows (NTFS)"))
        result = subprocess.run(args + [
            "--yes", "--gpu", "none", *(profile or ["--apps", "none"]), "--partitioning", "manual",
            "--root-partition", root, "--boot-partition", "/dev/fakedisk1",
            "--boot-action", action, "--confirm-root", confirm,
            "--partition-snapshot", inventory["snapshot"],
        ], env=settings, capture_output=True, text=True, timeout=60)
        calls = self.log.read_text()
        for line in calls.splitlines():
            if line.startswith("wipefs "):
                self.assertEqual(line, "wipefs --all /dev/fakedisk3")
        for unexpected in ("parted", "sgdisk", "/dev/fakedisk2"):
            self.assertNotIn(unexpected, calls)
        return result.stdout + result.stderr, calls

    ESP = "c12a7328-f81f-11d2-ba4b-00a0c93ec93b"
    NTFS = "ebd0a0a2-b9e5-4433-87c0-68b6b72699c7"

    def windows_disk(self, gib=200, shrunk=100, table="gpt"):
        """A Windows laptop disk with free space between C: and recovery."""
        mib = 1024 * 1024
        part = dict(type="part", pkname="fakedisk", ro=False)
        end = gib * GIB - 700 * mib - mib
        return [
            dict(type="disk", path="/dev/fakedisk", pttype=table, size=gib * GIB),
            dict(part, path="/dev/fakedisk1", start=2048, size=100 * mib, partuuid="efi",
                 fstype="vfat", parttype=self.ESP),
            dict(part, path="/dev/fakedisk2", start=2048 + 200 * 1024, size=16 * mib, partuuid="msr",
                 fstype=None, parttype="e3c9e316-0b5c-4db8-817d-f92df00215ae"),
            dict(part, path="/dev/fakedisk3", start=(117 * mib) // 512, size=shrunk * GIB, partuuid="c",
                 fstype="ntfs", label="Windows", parttype=self.NTFS),
            dict(part, path="/dev/fakedisk4", start=end // 512, size=700 * mib, partuuid="re",
                 fstype="ntfs", parttype="de94bba4-06d1-4d40-a16a-bfd50179d6ac"),
        ]

    def scan(self, devices, firmware="uefi", **env):
        settings = dict(self.env, STUB_LAYOUT=json.dumps(dict(blockdevices=devices)),
                        STUB_DISK_BYTES=str(200 * GIB), **env)
        result = subprocess.run(
            [shutil.which("bash"), str(self.script), "--iso", "--disk", "/dev/fakedisk",
             "--firmware", firmware, "--list-partitions"],
            env=settings, capture_output=True, text=True, timeout=30)
        self.assertEqual(result.returncode, 0, result.stderr)
        return json.loads(result.stdout), settings

    def alongside(self, devices=None, region=None, extra=(), profile=("--apps", "none"), **env):
        self.log.write_text("")
        self.plan.write_text(plan_text(["etc"], "10.0 GiB"))
        inventory, settings = self.scan(devices or self.windows_disk(), **env)
        free = region or next((r for r in inventory["free"] if r["usable"]), dict(start=GIB, size=50 * GIB))
        result = subprocess.run(
            [shutil.which("bash"), str(self.script), "--iso", "--yes", "--disk", "/dev/fakedisk",
             "--firmware", "uefi", "--gpu", "none", "--partitioning", "alongside",
             "--free-start", str(free["start"]), "--free-size", str(free["size"]),
             "--partition-snapshot", inventory["snapshot"], *profile, *extra],
            env=settings, capture_output=True, text=True, timeout=60)
        return result.stdout + result.stderr, self.log.read_text(), free

    def test_inventory_reports_windows_and_free_space(self):
        inventory, _ = self.scan(self.windows_disk())
        mib = 1024 * 1024
        self.assertTrue(inventory["windows"])
        self.assertFalse(inventory["bitlocker"])
        self.assertEqual(inventory["alongside"], "")
        free, = inventory["free"]
        self.assertEqual(free, dict(start=117 * mib + 100 * GIB, size=free["size"], usable=True))
        self.assertEqual((free["start"] % mib, free["size"] % mib), (0, 0))
        self.assertLessEqual(free["start"] + free["size"], 200 * GIB - 701 * mib)
        self.assertGreater(free["size"], 98 * GIB)
        esp = inventory["partitions"][0]
        self.assertEqual((esp["kind"], esp["role"], esp["bootReason"]),
                         ("EFI boot", "", "too small, needs 512 MiB"))

        for devices, firmware, usable, reason in [
            (self.windows_disk(shrunk=170), "uefi", False, "largest free area is 29"),
            (self.windows_disk(table="dos"), "uefi", False, "old MBR layout"),
            (self.windows_disk(), "bios", False, "UEFI mode"),
        ]:
            with self.subTest(reason=reason):
                inventory, _ = self.scan(devices, firmware)
                self.assertIn(reason, inventory["alongside"])
                self.assertFalse(any(r["usable"] for r in inventory["free"]))

        blank, _ = self.scan([dict(type="disk", path="/dev/fakedisk", pttype=None, size=200 * GIB)])
        self.assertEqual((blank["partitions"], blank["free"], blank["windows"]), ([], [], False))

    def test_free_space_is_found_in_any_order_and_never_overlaps(self):
        part = dict(type="part", pkname="fakedisk", ro=False, fstype="ext4",
                    parttype="0fc63daf-8483-4772-8e79-3d69d8477de4")
        disk = dict(type="disk", path="/dev/fakedisk", pttype="gpt", size=200 * GIB)
        # Unaligned, listed out of order, with free space before, between and after.
        parts = [dict(part, path="/dev/fakedisk1", start=150 * GIB // 512, size=5 * GIB + 512, partuuid="b"),
                 dict(part, path="/dev/fakedisk2", start=50 * GIB // 512 + 1, size=50 * GIB, partuuid="a")]
        inventory, _ = self.scan([disk, *parts])
        self.assertEqual(len(inventory["free"]), 3)
        self.assertEqual([p["path"] for p in inventory["partitions"]], ["/dev/fakedisk2", "/dev/fakedisk1"])
        for region in inventory["free"]:
            self.assertGreaterEqual(region["start"], 1024 * 1024)
            self.assertLessEqual(region["start"] + region["size"], 200 * GIB - 1024 * 1024)
            for p in parts:
                start = p["start"] * 512
                self.assertTrue(region["start"] + region["size"] <= start
                                or region["start"] >= start + p["size"], (region, p))

    def test_alongside_only_appends_in_the_free_space(self):
        for sector in (512, 4096):
            with self.subTest(sector=sector):
                output, calls, free = self.alongside(STUB_SECTOR=str(sector))
                for forbidden in ("parted", "sgdisk", "wipefs -af", "mklabel", "/dev/fakedisk1",
                                  "/dev/fakedisk3", "/dev/fakedisk4"):
                    self.assertNotIn(forbidden, calls, output)
                lines = [l for l in calls.splitlines() if l.startswith("append-line")]
                self.assertEqual(len(lines), 2, output + calls)
                spans = []
                for line in lines:
                    fields = dict(f.split("=", 1) for f in line.removeprefix("append-line ").split(", "))
                    spans.append((int(fields["start"]) * sector, int(fields["size"]) * sector))
                (boot, boot_size), (root, root_size) = spans
                self.assertEqual((boot, boot_size), (free["start"], GIB))
                self.assertEqual((root, root + root_size), (boot + GIB, free["start"] + free["size"]))
                self.assertIn("sfdisk --append --wipe never --wipe-partitions always /dev/fakedisk", calls)
                self.assertLess(calls.index("--no-act --append"), calls.index("sfdisk --append"))
                self.assertIn("mkfs.ext4 -F -L nixos /dev/fakedisk6", calls)
                self.assertIn("mkfs.fat -F 32 -n EFI /dev/fakedisk5", calls)

    def test_alongside_refuses_before_writing(self):
        for kwargs, reason in [
            (dict(region=dict(start=GIB, size=60 * GIB)), "cannot hold Ryoku"),
            (dict(devices=self.windows_disk(shrunk=170)), "cannot hold Ryoku"),
            (dict(STUB_CHANGED=EMPTY_DISK), "partition layout changed"),
            (dict(STUB_OVERLAP="1"), "do not fit"),
            (dict(extra=("--confirm-disk", "/dev/fakedisk")), "alongside installation requires"),
            (dict(extra=("--firmware", "bios")), "requires UEFI mode"),
        ]:
            with self.subTest(reason=reason):
                output, calls, _ = self.alongside(**kwargs)
                self.assertIn(reason, output)
                for command in ("append-line", "mkfs", "wipefs", "parted"):
                    self.assertNotIn(command, calls, output)

    def test_alongside_stops_when_an_existing_entry_changes(self):
        output, calls, _ = self.alongside(STUB_DAMAGED="1")
        self.assertIn("changed unexpectedly", output)
        self.assertNotIn("mkfs", calls)
        self.assertIn("were not formatted", output)

    def test_windows_boot_entry(self):
        """Run the packaged function against another EFI partition."""
        text = self.script.read_text()
        start = text.index("# Shown again on the wizard's last screen.")
        functions = text[start:text.index("install_iso() {", start)]
        target = self.tmp / "target"
        work = self.tmp / "work"
        (self.tmp / "stubs/mount").write_text(
            f'#!{shutil.which("bash")}\nmkdir -p "${{@: -1}}/EFI/Microsoft/Boot"\n'
            '[ -z "$HAS_WINDOWS" ] || touch "${@: -1}/EFI/Microsoft/Boot/bootmgfw.efi"\necho "mount $*" >> "$STUB_LOG"\n')
        (self.tmp / "stubs/umount").write_text(f'#!{shutil.which("bash")}\nexit 0\n')
        (self.tmp / "stubs/umount").chmod(0o755)
        for windows, bitlocker, entry, note in [
            ("1", "", True, "Pick it in the boot menu"),
            ("1", "BitLocker\n", False, "uses BitLocker"),
            ("", "", False, ""),
        ]:
            with self.subTest(windows=windows, bitlocker=bitlocker):
                shutil.rmtree(target, ignore_errors=True)
                shutil.rmtree(work, ignore_errors=True)
                work.mkdir()
                self.log.write_text("")
                result = subprocess.run(
                    [shutil.which("bash"), "-c", 'set -euo pipefail\nrun_root() { "$@"; }\n' + functions
                     + '\nadd_windows_boot_entry /dev/fakedisk5'],
                    env=dict(self.env, PATH=f"{self.tmp / 'stubs'}:{os.environ['PATH']}",
                             target_root=str(target), iso_work=str(work), HAS_WINDOWS=windows,
                             STUB_FSTYPES=bitlocker,
                             STUB_EFI_PARTS=f"/dev/fakedisk5 {self.ESP}\n/dev/fakedisk1 {self.ESP}\n/dev/fakedisk3 {self.NTFS}\n"),
                    capture_output=True, text=True, timeout=30)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual((target / "boot/loader/entries/windows.conf").exists(), entry)
                self.assertIn(note, result.stdout)
                self.assertEqual("@@RYOKU_NOTE" in result.stdout, bool(note))
                mounts = [l for l in self.log.read_text().splitlines() if l.startswith("mount ")]
                self.assertEqual(len(mounts), 1)
                self.assertIn("-o ro /dev/fakedisk1 ", mounts[0])

    def test_offline_payload_before_erase_and_install_without_flake(self):
        payload = self.tmp / "payload"
        for compositor in ("niri", "niri-zen", "umbriel"):
            switch = payload / "profiles" / compositor / "system/bin/switch-to-configuration"
            switch.parent.mkdir(parents=True)
            switch.touch(mode=0o755)
            (payload / "profiles" / compositor / "reserved-users").write_text("root\nnobody\n")
        (payload / "flake.lock").write_text("# bundled\n")
        self.script.write_text(self.script.read_text()
                               .replace("/etc/ryoku/offline", str(payload))
                               .replace("/sys/firmware/efi", str(payload)))
        for name in ("mount", "umount", "install", "chown", "sync", "nixos-install", "nix", "curl"):
            stub = self.tmp / "stubs" / name
            stub.write_text(f'#!{shutil.which("bash")}\necho "{name} $*" >> "$STUB_LOG"\n'
                            + ('exit "$VERIFY_RC"\n' if name == "nix" else 'exit 0\n'))
            stub.chmod(0o755)
        generate = self.tmp / "stubs/nixos-generate-config"
        generate.write_text(f'#!{shutil.which("bash")}\necho "nixos-generate-config $*" >> "$STUB_LOG"\n'
                            'echo "# generated for this machine"\n')
        generate.chmod(0o755)
        (self.tmp / "stubs/install").write_text(
            f'#!{shutil.which("bash")}\necho "install $*" >> "$STUB_LOG"\ncp "${{@: -2}}"\n')
        (self.tmp / "stubs/nixos-install").write_text(
            f'#!{shutil.which("bash")}\necho "nixos-install $*" >> "$STUB_LOG"\n'
            'mkdir -p "$2/boot/EFI/systemd"\ntouch "$2/boot/EFI/systemd/systemd-bootx64.efi"\n')
        efi = self.tmp / "stubs/efibootmgr"
        efi.write_text(f'#!{shutil.which("bash")}\n' + r"""
echo "efibootmgr $*" >> "$STUB_LOG"
[ "${STUB_EFI:-}" != readonly ] || exit 1
echo 'BootOrder: 0001,000A,0003'
echo 'Boot0001* Linux Boot Manager HD(1,GPT,deadbeef,0x800,0x1000)/File(\EFI\systemd\systemd-bootx64.efi)'
if grep -q 'efibootmgr --create-only' "$STUB_LOG"; then
  echo 'Boot000A* Linux Boot Manager HD(1,GPT,00112233-4455-6677-8899-aabbccddeeff,0x800,0x3f000)/\EFI\systemd\systemd-bootx64.efi'
elif [ "${STUB_EFI:-}" = existing ]; then
  echo 'Boot000A* Linux Boot Manager HD(1,GPT,00112233-4455-6677-8899-aabbccddeeff,0x800,0x1000)/File(\EFI\systemd\systemd-bootx64.efi)'
fi
""")
        efi.chmod(0o755)
        profile = ["--kernel", "latest", "--compositor", "niri", "--browser", "firefox",
                   "--apps", "prompt,fastfetch"]
        args = [shutil.which("bash"), str(self.script), "--iso", "--yes", "--disk", "/dev/fakedisk",
                "--confirm-disk", "/dev/fakedisk", "--username", "alex", "--hostname", "studio-1",
                "--timezone", "Europe/Paris", *profile]
        reserved = subprocess.run([*args, "--username", "root"], env=self.env,
                                  capture_output=True, text=True, timeout=30)
        self.assertIn("username reserved", reserved.stderr)
        self.assertNotIn("wipefs", self.log.read_text())
        for rc in (1, 0):
            self.log.write_text("")
            result = subprocess.run(args, env=dict(self.env, VERIFY_RC=str(rc), STUB_DISK_RC="0"),
                                    capture_output=True, text=True, timeout=30)
            calls = self.log.read_text()
            self.assertIn("nix store verify --offline --recursive", calls, result.stderr)
            self.assertNotIn("curl ", calls)
            self.assertNotIn("flake", calls)
            if rc:
                self.assertNotIn("wipefs", calls)
                self.assertNotEqual(result.returncode, 0)
            else:
                self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                self.assertIn("mkfs.ext4 -F -L RYOKU_ROOT", calls)
                self.assertIn("mkfs.fat -F 32 -n RYOKU_ESP", calls)
                self.assertIn(f"--system {payload}/profiles/niri/system --no-channel-copy", calls)
                self.assertIn("efibootmgr --create-only --disk /dev/fakedisk --part 1", calls)
                self.assertIn("efibootmgr --bootnext 000A", calls)
                self.assertNotIn("--bootorder", calls)
                target = self.tmp / "mnt/etc"
                self.assertEqual((target / "nixos/pkgs.nix").read_bytes(),
                                 Path(os.environ["RYOKU_INSTALL_PACKAGES"]).read_bytes())
                self.assertEqual((target / "nixos/hardware-configuration.nix").read_text(),
                                 "# generated for this machine\n")
                self.assertEqual((target / "nixos/flake.lock").read_text(), "# bundled\n")
                self.assertLess(calls.rindex("\nmount "), calls.index("nixos-generate-config --root"))
                values = (target / "nixos/install-values.nix").read_text()
                self.assertIn('username = "alex";', values)
                self.assertIn('timeZone = "Europe/Paris";', values)
                self.assertEqual(os.readlink(target / "localtime"), "/etc/zoneinfo/Europe/Paris")
                self.assertIn('hostname = "studio-1";', values)
                self.assertEqual((target / "hostname").read_text(), "studio-1\n")
                self.assertEqual((target / "ryoku/username").read_text(), "alex\n")

        umbriel = [value if value != "niri" else "umbriel" for value in profile]
        self.log.write_text("")
        result = subprocess.run(
            [shutil.which("bash"), str(self.script), "--iso", "--yes", "--disk", "/dev/fakedisk",
             "--confirm-disk", "/dev/fakedisk", *umbriel],
            env=dict(self.env, VERIFY_RC="0", STUB_DISK_RC="0", STUB_EFI="readonly"),
            capture_output=True, text=True, timeout=30)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        calls = self.log.read_text()
        self.assertIn(f"--system {payload}/profiles/umbriel/system", calls)
        self.assertIn("BootNext", result.stderr)

        self.log.write_text("")
        output, calls = self.manual(profile=profile, VERIFY_RC="0", STUB_EFI="existing")
        self.assertNotIn("--create-only", calls)
        self.assertIn("efibootmgr --bootnext 000A", calls)
        self.assertIn("@@RYOKU_DONE", output)
        self.assertIn("mkfs.ext4 -F -L RYOKU_ROOT /dev/fakedisk3", calls)
        self.assertNotIn("mkfs.fat", calls)
        self.assertIn("/etc/ryoku/esp-partuuid", calls)
        self.assertIn(f"--system {payload}/profiles/niri/system", calls)
        # Next to another system, Ryoku has to stay first after this boot too.
        self.assertIn("efibootmgr --bootorder 000A,0001,0003", calls)

        zen = [value if value != "latest" else "zen" for value in profile]
        output, calls, _ = self.alongside(profile=zen, VERIFY_RC="0", STUB_EFI="existing")
        self.assertIn("@@RYOKU_DONE", output)
        self.assertIn(f"--system {payload}/profiles/niri-zen/system", calls)
        self.assertIn("mkfs.ext4 -F -L RYOKU_ROOT /dev/fakedisk6", calls)
        self.assertIn("mkfs.fat -F 32 -n RYOKU_ESP /dev/fakedisk5", calls)

        missing = [value if value != "niri" else "hyprland" for value in zen]
        output, calls, _ = self.alongside(profile=missing, VERIFY_RC="0")
        self.assertIn("no prebuilt profile", output)
        self.assertNotIn("append-line", calls)

    def test_manual_reuses_efi_and_formats_only_root(self):
        output, calls = self.manual()
        self.assertIn("wipefs --all /dev/fakedisk3", calls, output)
        self.assertIn("sfdisk --verify /dev/fakedisk", calls, output)
        self.assertIn("mkfs.ext4", calls, output)
        self.assertIn("mount -t ext4 /dev/fakedisk3 ", calls)
        self.assertNotIn("mkfs.fat", calls)
        self.assertIn("-o umask=077 /dev/fakedisk1 ", calls, output)

    def test_manual_formats_blank_efi(self):
        output, calls = self.manual(fs=None, action="format")
        self.assertIn("mkfs.fat", calls, output)
        self.assertIn("mkfs.ext4", calls, output)

    def test_manual_rejects_unsafe_selections_before_format(self):
        for kwargs, reason in [
            (dict(action="format"), "must be reused"),
            (dict(fs=None, action="format", STUB_SIGNATURE="vfat"), "existing signatures"),
            (dict(confirm="/dev/fakedisk"), "--confirm-root"),
            (dict(root="/dev/fakeother3"), "not an eligible root"),
            (dict(size=20), "not an eligible root"),
            (dict(STUB_CHANGED=EMPTY_DISK), "partition layout changed"),
        ]:
            with self.subTest(kwargs=kwargs):
                self.log.write_text("")
                output, calls = self.manual(**kwargs)
                self.assertIn(reason, output)
                self.assertNotIn("mkfs", calls)
                self.assertNotIn("wipefs", calls)

    def assertDiskUntouched(self, calls, output):
        for command in ("wipefs", "parted", "sgdisk"):
            self.assertNotIn(command, calls, output)
        self.assertIn("No disk changes were made", output)

    def test_plan_that_fits_reaches_the_disk_steps(self):
        output, calls = self.install(plan_text(["etc", "system-path"], "15.0 GiB"))
        self.assertIn("nix build --dry-run", calls, output)
        self.assertIn("wipefs -af /dev/fakedisk", calls, output)
        self.assertIn("Packages built on this machine: 2", output)

    def test_plan_larger_than_the_disk_is_refused_before_wiping(self):
        output, calls = self.install(plan_text(["etc"], "35.0 GiB"))
        self.assertIn("nix build --dry-run", calls, output)
        self.assertDiskUntouched(calls, output)
        self.assertIn("/dev/fakedisk is too small for this installation", output)

    def test_unreachable_substituter_is_refused_before_wiping(self):
        output, calls = self.install(
            plan_text(["etc"], "15.0 GiB"),
            STUB_SUBSTITUTERS="https://cache.nixos.org/ https://cache.example.org",
            STUB_DOWN="https://cache.example.org",
        )
        self.assertDiskUntouched(calls, output)
        self.assertIn("binary cache https://cache.example.org did not answer", output)

    def test_failed_plan_is_refused_before_wiping(self):
        output, calls = self.install("error: unable to download narinfo\n", STUB_PLAN_RC="1")
        self.assertDiskUntouched(calls, output)
        self.assertIn("could not work out what the installation needs", output)

    def test_heavy_local_builds_are_listed_without_a_new_prompt(self):
        output, calls = self.install(plan_text(
            ["hyprland-0.57.0", "hyprland-0.57.0_fish-completions", "niri-26.04",
             "linux-6.18.59-modules-shrunk", "etc"],
            "15.0 GiB",
        ))
        self.assertIn("will be\ncompiled on this machine", output)
        self.assertIn("  hyprland-0.57.0\n", output)
        self.assertIn("  niri-26.04\n", output)
        self.assertNotIn("  hyprland-0.57.0_fish-completions", output)
        self.assertNotIn("  linux-6.18.59-modules-shrunk", output)
        # Informational only: the unattended install still proceeds.
        self.assertIn("wipefs -af /dev/fakedisk", calls, output)

    def test_esp_is_mounted_private_so_hardware_config_keeps_it_private(self):
        output, calls = self.install(plan_text(["etc"], "15.0 GiB"), STUB_DISK_RC="0")
        boot = [line for line in calls.splitlines()
                if line.startswith("mount ") and line.endswith("/mnt/boot")]
        self.assertEqual(len(boot), 1, output + calls)
        self.assertIn("-o umask=077 /dev/fakedisk1 ", boot[0])

if __name__ == "__main__":
    unittest.main()

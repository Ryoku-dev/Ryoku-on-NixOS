#!/usr/bin/env python3
"""CI must run the checks that guard install, update and session safety.

Several of these tests existed for a long time without any workflow building
them. This keeps the explicit lists in the workflows honest: every listed check
must exist, and the safety-critical ones must stay listed in both workflows.
"""
import os
import re
import unittest
from pathlib import Path

ROOT = Path(os.environ.get("RYOKU_CI_ROOT", Path(__file__).parents[2]))

# Failure scenarios whose regression tests must run in CI.
REQUIRED = {
    "ryoku-ci-check-coverage",
    "ryoku-installer-transaction",
    "ryoku-installer-iso",
    "ryoku-installer-disk-identity",
    "ryoku-install-parser",
    "ryoku-nix-update-lock",
    "ryoku-nix-update-local-rollback",
    "ryoku-nix-update-activation-rollback",
    "ryoku-nix-update-refresh",
    "ryoku-nix-update-interrupt",
    "ryoku-nix-track-edit",
    "ryoku-v2-bootstrap",
    "ryoku-nix-update-track-build-rollback",
    "ryoku-hyperion-niri-only",
    "ryoku-hyperion-bundle-provenance",
    "ryoku-materialize-session",
    "ryoku-hyperion-umbriel",
    "ryoku-hyperion-runtime-integrity",
    "ryoku-hyperion-cli-lithic",
    "ryoku-hyperion-card-studio",
    "ryoku-sddm-theme-apply",
    "ryoku-bridge-command-ownership",
    "ryoku-installer-tui",
    "ryoku-display-manager",
    "ryoku-session-bootstrap",
    "ryoku-firstboot-session",
    "ryoku-firstboot-greeter-guard",
    "ryoku-firstboot-qml-imports",
}
# Checks a QML-only change must run; nix-iso.yml does not trigger on QML.
FIRSTBOOT = {
    "ryoku-firstboot-session",
    "ryoku-firstboot-greeter-guard",
    "ryoku-firstboot-qml-imports",
}
FIRSTBOOT_WORKFLOW = ".github/workflows/nix-firstboot.yml"
# Source tests that a bot sync must pass, because they run on main after a merge.
SOURCE_WORKFLOWS = {"shellcheck", "shell-unit-tests", "go-unit-tests", "shell-ipc-parity", "qmllint", "delivery-check"}
WORKFLOWS = [".github/workflows/nix-cache.yml", ".github/workflows/nix-iso.yml"]


def listed(text):
    return set(re.findall(r"checks\.x86_64-linux\.([A-Za-z0-9_-]+)", text))


class CiCoverageTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        flake = (ROOT / "flake.nix").read_text()
        cls.defined = set(re.findall(r"^ {8}([A-Za-z0-9_-]+) =", flake, re.M))

    def test_required_checks_exist(self):
        self.assertFalse(REQUIRED - self.defined, REQUIRED - self.defined)

    def test_every_listed_check_exists(self):
        for path in WORKFLOWS + ["nix/sync/run-checks"]:
            with self.subTest(path=path):
                names = listed((ROOT / path).read_text())
                self.assertFalse(names - self.defined, names - self.defined)

    def test_required_checks_run_in_every_workflow(self):
        for path in WORKFLOWS + ["nix/sync/run-checks"]:
            with self.subTest(path=path):
                missing = REQUIRED - listed((ROOT / path).read_text())
                self.assertFalse(missing, f"{path} does not run {sorted(missing)}")

    def test_idle_schedule_skips_checkout_and_nix(self):
        publish = (ROOT / ".github/workflows/sync-ryoku.yml").read_text().split("\n  checks:\n", 1)[0]
        self.assertIn("if: github.event_name != 'workflow_dispatch'", publish)
        self.assertIn("statuses: read", publish)
        for step in ("Checkout", "Install Nix for the desktop lock", "Sync Ryoku"):
            body = publish.split(f"- name: {step}\n", 1)[1].split("- name:", 1)[0]
            self.assertIn("if: steps.tip.outputs.current != 'true'", body)

    def test_only_eligible_heads_enter_the_sync_check_queue(self):
        text = (ROOT / ".github/workflows/sync-ryoku.yml").read_text()
        publish, checks = text.split("\n  checks:\n", 1)
        self.assertIn("check_head: ${{ steps.sync.outputs.check_head }}", publish)
        self.assertIn("    if: needs.sync.outputs.check_head != ''", checks.split("    steps:", 1)[0])
        self.assertIn("ref: ${{ needs.sync.outputs.check_head }}", checks)
        self.assertIn("persist-credentials: false", checks)

    def test_sync_status_covers_the_source_tests(self):
        text = (ROOT / ".github/workflows/sync-ryoku.yml").read_text()
        report = text.split("\n  report:\n", 1)[1]
        needs = set(re.search(r"needs: \[(.+)\]", report).group(1).split(", "))
        self.assertEqual(needs, {"sync", "checks", *SOURCE_WORKFLOWS})
        for name in SOURCE_WORKFLOWS:
            with self.subTest(name=name):
                job = text.split(f"\n  {name}:\n", 1)[1].split("uses:", 1)
                self.assertIn("if: needs.sync.outputs.check_head != ''", job[0])
                self.assertTrue(job[1].startswith(f" ./.github/workflows/{name}.yml\n    with:\n"
                                                  "      ref: ${{ needs.sync.outputs.check_head }}\n"))
                called = (ROOT / f".github/workflows/{name}.yml").read_text()
                self.assertIn("\n  workflow_call:\n", called)
                # Without this the suite tests main and reports it as the sync.
                self.assertEqual(called.count("uses: actions/checkout@"), called.count("ref: ${{ inputs.ref }}"))

    def test_card_studio_runner_setup(self):
        for path in WORKFLOWS + [".github/workflows/sync-ryoku.yml", ".github/workflows/sync-pr.yml"]:
            with self.subTest(path=path):
                text = (ROOT / path).read_text()
                check = "run: nix/sync/run-checks" if "/sync-" in path else "checks.x86_64-linux.ryoku-hyperion-card-studio"
                self.assertIn(check, text)
                self.assertIn("run: bash nix/tests/ci-bubblewrap.sh", text.split(check, 1)[0])

    def test_pull_request_filter_covers_updater_inputs(self):
        text = (ROOT / ".github/workflows/nix-iso.yml").read_text()
        for section in text.split("pull_request:", 1)[1].split("concurrency:", 1)[0:1]:
            for needed in ("nix/scripts/ryoku-nix-update", "nix/tests/test-nix-update-*",
                           "nix/scripts/ryoku-sddm-theme-apply", "nix/tests/test-ci-check-coverage.py",
                           "nix/modules/**", "nix/tests/firstboot-*", "nix/tests/test-firstboot-*",
                           "ryoku/lockscreen/sddm/ryoku-greeter-guard"):
                self.assertIn(needed, section)

    def test_both_iso_variants_evaluate(self):
        for path in (".github/workflows/nix-iso.yml", "nix/sync/run-checks"):
            with self.subTest(path=path):
                text = (ROOT / path).read_text()
                self.assertIn("--dry-run", text)
                self.assertIn(".#ryoku-iso", text)
                self.assertIn("nixosConfigurations.ryoku-iso-stable.config.system.build.isoImage.drvPath", text)

    def test_optional_apps_are_cached(self):
        module = (ROOT / "nix/modules/ryoku.nix").read_text().split("desktopApps = ", 1)[1].split(";", 2)[1]
        apps = set(re.findall(r"cfg\.apps\.\w+\.enable (\w+)", module)) - {"ryoni"}
        self.assertTrue(apps)
        cache = (ROOT / ".github/workflows/nix-cache.yml").read_text()
        built = set(re.findall(r"^ +\.#([\w-]+)", cache, re.M))
        self.assertFalse(apps - built, apps - built)
        self.assertIn("run: bash nix/tests/ci-bubblewrap.sh", cache.split(".#ryofiles", 1)[0])

    def test_offline_iso_needs_no_keys(self):
        # The desktop repository signs and uploads the artifact this run keeps.
        text = (ROOT / ".github/workflows/nix-iso.yml").read_text()
        self.assertNotIn("secrets.", text)
        self.assertIn("name: ryoku-nixos-${{ inputs.variant || 'online' }}-${{ github.sha }}", text)

    def test_qml_changes_run_firstboot_checks(self):
        text = (ROOT / FIRSTBOOT_WORKFLOW).read_text()
        self.assertFalse(FIRSTBOOT - listed(text), FIRSTBOOT - listed(text))
        self.assertFalse(listed(text) - self.defined, listed(text) - self.defined)
        section = text.split("pull_request:", 1)[1].split("concurrency:", 1)[0]
        for needed in ("'**/*.qml'", "'**/qmldir'", "nix/tests/test-firstboot-*"):
            self.assertIn(needed, section)


if __name__ == "__main__":
    unittest.main()

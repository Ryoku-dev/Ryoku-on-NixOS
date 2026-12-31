import json
import os
from pathlib import Path
import runpy
import unittest
from tempfile import TemporaryDirectory
from unittest.mock import patch

up = runpy.run_path(str(Path(__file__).parents[1] / 'scripts/update-apps.py'))


class Updates(unittest.TestCase):
    def test_release(self):
        rows = [{'tag_name': tag, 'draft': draft, 'prerelease': pre} for tag, draft, pre in [
            ('v2.1.9', False, False), ('v2.1.10', False, True), ('v3.0.0', True, False),
            ('ryoni-v0.6.7', False, True), ('v99.0.0-invalid', False, True)]]
        self.assertEqual(up['latest']('ryotunes', rows)['tag_name'], 'v2.1.10')
        self.assertEqual(up['latest']('ryoni', rows)['tag_name'], 'ryoni-v0.6.7')
        with self.assertRaises(ValueError):
            up['latest']('ryoni', rows[:1])

    def test_ryofiles_revision_order(self):
        rows = [{'tag_name': t, 'draft': False} for t in ('v0.36.1.r99', 'v0.36.1.r231', 'v0.36.1')]
        self.assertEqual(up['latest']('ryofiles', rows)['tag_name'], 'v0.36.1.r231')
        self.assertEqual(up['latest']('hikari', rows)['tag_name'], 'v0.36.1')

    def test_ryostore_newest_commit(self):
        rows = [{'tag_name': tag, 'draft': draft, 'created_at': made, 'published_at': out} for tag, draft, made, out in [
            ('ryostore-' + 'a' * 40, False, '2026-12-29', '2026-12-30'),
            ('ryostore-' + 'b' * 40, False, '2026-12-29', '2026-12-31'),
            ('ryostore-' + 'c' * 40, False, '2026-12-28', '2027-01-01'),
            ('ryostore-' + 'd' * 40, True, '2027-01-01', '2027-01-01'), ('v9.0.0', False, '2027-01-01', '2027-01-01')]]
        self.assertEqual(up['latest']('ryostore-app', rows)['tag_name'], 'ryostore-' + 'b' * 40)

    def test_inputs_only_move_forward(self):
        for app in up['INPUTS']:
            for status in ('behind', 'identical', 'ahead', 'diverged'):
                with self.subTest(app=app, status=status), TemporaryDirectory() as tmp, \
                        patch.dict(up['update'].__globals__, ROOT=Path(tmp)), \
                        patch('subprocess.check_output', return_value=status), patch('subprocess.run') as lock:
                    path = Path(tmp) / 'flake.nix'
                    pins = {name: f'github:Ryoku-dev/{name}/' + 'a' * 40 + '"\n' for name in up['INPUTS']}
                    path.write_text(''.join(pins.values()))
                    if status == 'diverged':
                        with self.assertRaisesRegex(ValueError, 'diverged'):
                            up['update_input'](app, 'b' * 40, 'v1')
                    else:
                        self.assertEqual(up['update_input'](app, 'b' * 40, 'v1'),
                                         'aaaaaaaaa to v1' if status == 'ahead' else None)
                    if status == 'ahead':
                        pins[app] = pins[app].replace('a' * 40, 'b' * 40)
                    self.assertEqual(lock.called, status == 'ahead')
                    self.assertEqual(path.read_text(), ''.join(pins.values()))

    def test_every_app_is_pinned_and_in_the_pr(self):
        root = Path(__file__).parents[2]
        flake = (root / 'flake.nix').read_text()
        workflow = (root / '.github/workflows/update-apps.yml').read_text()
        for app in up['APPS']:
            if app in up['INPUTS']:
                self.assertRegex(flake, rf'github:Ryoku-dev/{app}/[0-9a-f]{{40}}"')
            else:
                self.assertTrue((root / f'nix/packages/{app}.nix').is_file())
                self.assertIn(f'nix/packages/{app}.nix\n', workflow)

    def test_only_one_pin(self):
        text = '  hash = "old";\n  vendorHash = null;\n'
        self.assertEqual(up['replace'](text, 'hash', 'new'), text.replace('old', 'new'))
        for invalid in ('', text + text):
            with self.assertRaises(ValueError):
                up['replace'](invalid, 'hash', 'new')

    def test_failed_vendor_build_restores_pins(self):
        with TemporaryDirectory() as tmp, patch.dict(up['update'].__globals__, ROOT=Path(tmp)):
            path = Path(tmp) / 'nix/packages/ryotunes.nix'
            path.parent.mkdir(parents=True)
            original = '  version = "1.0.0";\n  hash = "source";\n  vendorHash = "modules";\n'
            path.write_text(original)
            responses = ['[{"tag_name":"v1.0.1","draft":false}]', '{"hash":"new"}']
            with patch('subprocess.check_output', side_effect=responses), patch('subprocess.run') as build:
                build.return_value.stderr = 'network error'
                with self.assertRaisesRegex(ValueError, 'network error'):
                    up['update']('ryotunes')
            self.assertEqual(path.read_text(), original)

    def test_only_accept_expected_hash_mismatch(self):
        digest = 'sha256-' + 'a' * 43 + '='
        log = f'error: hash mismatch in fixed-output derivation\n specified: {up["FAKE"]}\n got:    {digest}\n'
        self.assertEqual(up['vendor_digest'](log), digest)
        for invalid in (log.replace(up['FAKE'], 'other'), log + log, 'network error'):
            with self.assertRaises(ValueError):
                up['vendor_digest'](invalid)

    def test_one_failure_does_not_hold_back_the_rest(self):
        with TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / 'nix/packages').mkdir(parents=True)
            pins = {app: root / f'nix/packages/{app}.nix' for app in ('ryoni', 'ryotunes', 'hikari')}
            for path in (*pins.values(), root / 'flake.nix', root / 'flake.lock'):
                path.write_text('old')

            def update(app):
                if app == 'hikari':
                    return None
                for path in [pins[app]] if app in pins else [root / 'flake.nix', root / 'flake.lock']:
                    path.write_text('new')
                return '1 to 2'

            def build(app):
                if app in ('ryoni', 'ryofiles'):
                    raise RuntimeError('--- FAIL: TestX\n``` | sneaky')

            env = {'UPDATE_APPS_REPORT': tmp + '/report', 'GITHUB_OUTPUT': tmp + '/output'}
            cwd = os.getcwd()
            try:
                with patch.dict(up['main'].__globals__, ROOT=root, update=update, build=build), \
                        patch.dict(os.environ, env):
                    up['main'](['ryoni', 'ryotunes', 'hikari', 'ryofiles'])
            finally:
                os.chdir(cwd)
            self.assertEqual({app: path.read_text() for app, path in pins.items()},
                             {'ryoni': 'old', 'ryotunes': 'new', 'hikari': 'old'})
            self.assertEqual((root / 'flake.nix').read_text() + (root / 'flake.lock').read_text(), 'oldold')
            self.assertEqual((root / 'output').read_text(), 'held=ryoni ryofiles\n')
            text = (root / 'report').read_text()
            for line in ('| ryotunes | Updated, 1 to 2 |', '| hikari | Already current |', '    ``` | sneaky'):
                self.assertIn(line, text)

    def test_interrupted_update_restores_pins(self):
        with TemporaryDirectory() as tmp, patch.dict(up['refresh'].__globals__, ROOT=Path(tmp)):
            path = Path(tmp) / 'nix/packages/ryoni.nix'
            path.parent.mkdir(parents=True)
            path.write_text('old')

            def update(app):
                path.write_text('half')
                raise KeyboardInterrupt
            with patch.dict(up['refresh'].__globals__, update=update), self.assertRaises(KeyboardInterrupt):
                up['refresh']('ryoni')
            self.assertEqual(path.read_text(), 'old')

    def test_build_retries_once_and_explains(self):
        def tool(script):
            return patch.dict(up['build'].__globals__, BUILD=['sh', '-c', script])
        with TemporaryDirectory() as tmp:
            with tool(f'test -e {tmp}/again || {{ touch {tmp}/again; exit 1; }}'):
                up['build']('ryoni')
        with tool('echo "x> --- FAIL: TestA (0.1s)"; echo "x>     a_test.go:9: refused"; exit 1'):
            with self.assertRaisesRegex(RuntimeError, r'^--- FAIL: TestA \(0.1s\)\na_test.go:9: refused$'):
                up['build']('ryoni')
        with tool('echo "x> noise"; echo "x> panic: test timed out"; echo "x>   TestSlow (9m0s)"; exit 1'):
            with self.assertRaisesRegex(RuntimeError, r'^panic: test timed out\nTestSlow \(9m0s\)$'):
                up['build']('ryoni')

    def compositor(self, name, answers, versions=()):
        """Run one compositor update offline. Return its result and the pins left behind."""
        with TemporaryDirectory() as tmp, patch.dict(
                up['update_compositor'].__globals__, ROOT=Path(tmp), nixpkgs_versions=dict(versions).__getitem__), \
                patch('subprocess.check_output', side_effect=answers), patch('subprocess.run') as lock:
            root = Path(tmp)
            (root / 'nix/bootstrap').mkdir(parents=True)
            nixpkgs = 'github:NixOS/nixpkgs/' + 'a' * 40 + '"\n'
            (root / 'flake.nix').write_text(nixpkgs + 'github:noctalia-dev/umbriel/' + 'a' * 40 + '"\n')
            (root / 'nix/bootstrap/flake.nix').write_text(nixpkgs)
            result = up['update'](name)
            return (result, (root / 'flake.nix').read_text(), (root / 'nix/bootstrap/flake.nix').read_text(),
                    lock.call_count)

    def test_nixpkgs_moves_only_for_a_newer_compositor(self):
        new = 'b' * 40
        old = {'niri': '26.04', 'Hyprland': '0.57.0'}
        same = self.compositor('nixpkgs', [new], {'a' * 40: old, new: old})
        self.assertEqual((same[0], new in same[1], same[3]), (None, False, 0))
        result, flake, bootstrap, locks = self.compositor(
            'nixpkgs', [new], {'a' * 40: old, new: {'niri': '26.04', 'Hyprland': '0.57.2'}})
        self.assertEqual(result, 'Hyprland 0.57.0 to 0.57.2')
        self.assertIn('nixpkgs/' + new, flake)
        self.assertIn('umbriel/' + 'a' * 40, flake)
        self.assertIn(new, bootstrap)
        self.assertEqual(locks, 2)
        with self.assertRaisesRegex(ValueError, 'downgrade'):
            self.compositor('nixpkgs', [new], {'a' * 40: old, new: {'niri': '26.12', 'Hyprland': '0.56.9'}})

    def test_umbriel_follows_full_releases(self):
        new = 'b' * 40
        releases = json.dumps([{'tag_name': tag, 'draft': False, 'prerelease': pre}
                               for tag, pre in (('v1.0.0', False), ('v1.1.0', False), ('v2.0.0', True))])
        result, flake, bootstrap, locks = self.compositor('umbriel', [releases, new, 'ahead'])
        self.assertEqual((result, locks), ('aaaaaaaaa to v1.1.0', 1))
        self.assertIn('umbriel/' + new, flake)
        self.assertNotIn(new, bootstrap)
        self.assertIsNone(self.compositor('umbriel', [releases, new, 'behind'])[0])
        with self.assertRaisesRegex(ValueError, 'diverged'):
            self.compositor('umbriel', [releases, new, 'diverged'])

    def test_compositor_failure_restores_every_pin(self):
        with TemporaryDirectory() as tmp:
            pins = [Path(tmp) / name for name in up['PINS']]
            for path in pins:
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text('old')

            def update(app):
                for path in pins:
                    path.write_text('new')
                return '1 to 2'

            def build(app):
                raise RuntimeError('error: broken')
            with patch.dict(up['refresh'].__globals__, ROOT=Path(tmp), update=update, build=build):
                self.assertEqual(up['refresh']('nixpkgs'), ('held', 'error: broken'))
            self.assertEqual({path.read_text() for path in pins}, {'old'})

    def test_compositors_must_pass_the_sync_checks(self):
        cwd = os.getcwd()
        with TemporaryDirectory() as tmp, patch.dict(up['build'].__globals__, BUILD=['true']):
            checks = Path(tmp) / 'nix/sync/run-checks'
            checks.parent.mkdir(parents=True)
            checks.write_text('#!/usr/bin/env bash\necho "error: check failed"; exit 1\n')
            checks.chmod(0o755)
            try:
                os.chdir(tmp)
                up['build']('ryoni')
                with self.assertRaisesRegex(RuntimeError, 'error: check failed'):
                    up['build']('umbriel')
            finally:
                os.chdir(cwd)

    def test_compositors_have_their_own_pr(self):
        root = Path(__file__).parents[2]
        workflow = (root / '.github/workflows/update-compositors.yml').read_text()
        self.assertIn('update-apps.py ' + ' '.join(up['COMPOSITORS']) + '\n', workflow)
        for name in up['PINS']:
            self.assertTrue((root / name).is_file())
            self.assertIn(f'            {name}\n', workflow)
        self.assertFalse(set(up['APPS']) & set(up['COMPOSITORS']))
        text = up['report']({'nixpkgs': ('updated', 'niri 1 to 2'), 'umbriel': ('current', '')})
        self.assertIn('Update the niri, Hyprland and Umbriel compositors.', text)

    def test_unknown_app(self):
        with self.assertRaisesRegex(SystemExit, 'Unknown app: ryofoo'):
            up['main'](['ryofoo'])


if __name__ == '__main__':
    unittest.main()

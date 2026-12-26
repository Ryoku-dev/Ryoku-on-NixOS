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

    def test_ryofiles_only_moves_forward(self):
        with TemporaryDirectory() as tmp, patch.dict(up['update'].__globals__, ROOT=Path(tmp)):
            path = Path(tmp) / 'flake.nix'
            old = 'github:Ryoku-dev/ryofiles/' + 'a' * 40
            path.write_text(old + '"')
            for status in ('behind', 'identical', 'ahead'):
                with patch('subprocess.check_output', return_value=status), patch('subprocess.run') as lock:
                    up['update_ryofiles']('b' * 40)
                    self.assertEqual(lock.called, status == 'ahead')
                    self.assertEqual(path.read_text().rstrip('"'), old if status != 'ahead' else 'github:Ryoku-dev/ryofiles/' + 'b' * 40)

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


if __name__ == '__main__':
    unittest.main()

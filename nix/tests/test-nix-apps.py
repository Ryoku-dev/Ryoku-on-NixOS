from pathlib import Path
from tempfile import TemporaryDirectory
from unittest import TestCase, main
from unittest.mock import patch
import hashlib
import json
import subprocess
import runpy

api = runpy.run_path(str(Path(__file__).parents[1] / 'scripts/ryoku-nix-apps.py'))
edit = api['edit']


class Apps(TestCase):
    def test_save_git_trust_is_scoped_to_caller_owned_repo(self):
        import os
        with TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / '.git').mkdir()
            previous = os.environ.get('XDG_CONFIG_HOME')
            with api['save_git_config'](root, str(root.stat().st_uid + 1)):
                self.assertEqual(os.environ.get('XDG_CONFIG_HOME'), previous)
            with api['save_git_config'](root, str(root.stat().st_uid)):
                config = Path(os.environ['XDG_CONFIG_HOME']) / 'git/config'
                self.assertEqual(config.read_text(), f'[safe]\n\tdirectory = "{root}"\n')
            self.assertFalse(config.exists())
            self.assertEqual(os.environ.get('XDG_CONFIG_HOME'), previous)

    @patch('subprocess.run')
    def test_profile_cleanup(self, run):
        api['remove_profile_apps']('1001')
        cmd = run.call_args.args[0]
        self.assertIn('--uid=1001', cmd)
        self.assertEqual(cmd[cmd.index('profile'):],
                         ['profile', 'remove', 'ryomanager', 'ryoni', 'ryotunes', 'ryoport'])
        self.assertTrue(run.call_args.kwargs['check'])
        api['remove_profile_apps']()
        self.assertEqual(run.call_args.args[0][0], 'nix')

    @patch('subprocess.check_output')
    def test_profile_entries(self, output):
        output.return_value = b'{"elements":{"ryoni-extra":{},"ryofiles":{},"hikari":{}}}'
        self.assertFalse(api['has_profile_apps']())
        output.return_value = b'{"elements":{"ryoni":{}}}'
        self.assertTrue(api['has_profile_apps']())

    def test_existing(self):
        text = b'''{...}: {
  programs.ryoku = {
    apps = {
      # ryoni.enable = false;
      ryoni.enable = true; # keep
      ryotunes = { enable = lib.mkDefault false; };
    };
  };
  other.apps.ryoni.enable = true;
}'''
        result = edit(text, {'ryoni': False, 'ryotunes': True, 'ryomanager': False})
        self.assertEqual(result, text.replace(b'true; # keep', b'false; # keep')
                         .replace(b'mkDefault false', b'mkDefault true')
                         .replace(b'\n    };', b'\n      ryomanager.enable = false;\n    };'))

    def test_dotted_and_missing(self):
        text = b'{...}: let x = false; in { programs.ryoku.apps.ryoni.enable = true; }'
        self.assertEqual(edit(text, {'ryoni': False}), text.replace(b'true', b'false'))
        self.assertIn(b'programs.ryoku.apps.ryoport.enable = true;', edit(b'{}', {'ryoport': True}))

    def test_new_apps_on_existing_install(self):
        text = b'{ programs.ryoku.apps.ryoni.enable = true; }'
        result = edit(text, {'ryofiles': True, 'hikari': False})
        for setting in (b'ryoni.enable = true;', b'ryofiles.enable = true;', b'hikari.enable = false;'):
            self.assertIn(b'programs.ryoku.apps.' + setting, result)

    def test_refuse(self):
        for text in [b'{ programs.ryoku.apps.ryoni.enable = flag; }', b'{', b'lib.mkMerge []']:
            with self.assertRaises(ValueError):
                edit(text, {'ryoni': True})
        for changes in [{'other': True}, {'ryoni': 'false'}, {'ryoni': 1}, {}]:
            with self.assertRaises(ValueError):
                edit(b'{}', changes)

    def test_discovery(self):
        with TemporaryDirectory() as tmp:
            root = Path(tmp).resolve()
            module = root / 'modules/ryoku.nix'
            module.parent.mkdir()
            module.write_bytes(b'{ programs.ryoku.enable = true; }')
            source = {'file': '/nix/store/abc-source/modules/ryoku.nix',
                      'hash': hashlib.sha256(module.read_bytes()).hexdigest()}
            default = {'sources': []}
            options = {'enable': {'sources': [source]}, 'apps': {'ryoni': default, 'ryomanager': default}}
            changes = {'ryomanager': False}
            self.assertEqual(api['plan'](root, options, changes), {module: changes})
            options['apps']['ryoni'] = {'sources': [source]}
            self.assertEqual(api['plan'](root, options, changes), {module: changes})
            module.write_bytes(b'{}')
            with self.assertRaises(ValueError):
                api['plan'](root, options, changes)
            options['apps']['ryoni'] = {'sources': [source, source]}
            with self.assertRaises(ValueError):
                api['plan'](root, options, {'ryoni': False})

    def test_interrupted_client_after_switch(self):
        with TemporaryDirectory() as tmp:
            root = Path(tmp)
            module = root / 'apps.nix'
            module.write_bytes(b'{ programs.ryoku.apps.ryoni.enable = true; }')
            current = root / 'current-system'
            current.symlink_to(root / 'old')
            marker = root / 'new/etc/ryoku/nix-integration.json'
            marker.parent.mkdir(parents=True)
            marker.write_text(json.dumps({'apps': {'ryoni': False}}))

            def interrupted():
                current.unlink()
                current.symlink_to(root / 'new')
                raise subprocess.CalledProcessError(-9, 'nixos-rebuild')

            with self.assertRaises(subprocess.CalledProcessError):
                api['apply_changes']({module: {'ryoni': False}}, interrupted, current)
            self.assertIn(b'enable = false;', module.read_bytes())

    def test_batch_rollback(self):
        with TemporaryDirectory() as tmp:
            paths = [Path(tmp) / name for name in ('ryoku.nix', 'apps.nix')]
            for p in paths:
                p.write_bytes(b'{}')
            calls = []
            def fail():
                calls.append(1)
                self.assertTrue(all(b'enable' in p.read_bytes() for p in paths))
                raise RuntimeError()
            with self.assertRaises(RuntimeError):
                api['apply_changes']({paths[0]: {'ryoni': True}, paths[1]: {'ryotunes': True}}, fail)
            self.assertEqual(calls, [1])
            self.assertEqual([p.read_bytes() for p in paths], [b'{}', b'{}'])


if __name__ == '__main__':
    main()

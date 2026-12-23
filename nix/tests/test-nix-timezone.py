from pathlib import Path
from tempfile import TemporaryDirectory
from unittest import TestCase, main
import os
import runpy
import subprocess

api = runpy.run_path(os.environ.get('RYOKU_TIMEZONE') or str(Path(__file__).parents[1] / 'scripts/ryoku-nix-timezone.py'))


class Timezone(TestCase):
    def setUp(self):
        tmp = TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.config = self.root / 'configuration.nix'
        self.config.write_text('# time.timeZone = "UTC";\n  time.timeZone = "Europe/Paris"; # keep\n')

    def test_edit(self):
        api['change'](self.root, self.config, 'UTC', lambda: None)
        self.assertEqual(self.config.read_text(), '# time.timeZone = "UTC";\n  time.timeZone = "UTC"; # keep\n')

    def test_installer(self):
        self.config.write_text('time.timeZone = install.timeZone;')
        values = self.root / 'install-values.nix'
        values.write_text('  timeZone = "UTC";')
        api['change'](self.root, self.config, 'Europe/London', lambda: None)
        self.assertEqual(values.read_text(), '  timeZone = "Europe/London";')

    def test_module_and_rollback(self):
        module = self.root / 'locale.nix'
        original = 'time.timeZone = lib.mkDefault "UTC";'
        module.write_text(original)
        def fail():
            self.assertIn('Europe/London', module.read_text())
            raise subprocess.CalledProcessError(1, 'switch')
        with self.assertRaises(subprocess.CalledProcessError):
            api['change'](self.root, module, 'Europe/London', fail)
        self.assertEqual(module.read_text(), original)

    def test_refuse(self):
        for value in ['time.timeZone = vars.zone;', 'time.timeZone = "UTC";\ntime.timeZone = "UTC";']:
            self.config.write_text(value)
            with self.assertRaises(ValueError):
                api['change'](self.root, self.config, 'Europe/London', self.fail)
            self.assertEqual(self.config.read_text(), value)
        for zone in ['../UTC', '/etc/passwd', 'Foo/Bar', 'UTC";', '']:
            self.assertFalse(api['valid_zone'](zone))


if __name__ == '__main__':
    main()

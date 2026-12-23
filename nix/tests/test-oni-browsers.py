"""Exercise the installed browser tools without opening a real browser."""
import json
import os
from pathlib import Path
import runpy
import sys
import tempfile
from unittest.mock import patch

package = Path(sys.argv.pop()).resolve()
with tempfile.TemporaryDirectory() as tmp:
    home = Path(tmp)
    os.environ.update(HOME=tmp, XDG_CONFIG_HOME=str(home / '.config'), PATH=str(home / 'bin'),
                      XDG_DATA_HOME=str(home / '.local/share'), XDG_DATA_DIRS=tmp)
    reg = runpy.run_path(str(package / 'share/oni-helper/browser/register.py'))
    binary = package / 'bin/oni-helper'
    assert 'helium' in reg['BROWSERS']
    for name in ('helium', 'zen-beta'):
        path = home / '.nix-profile/bin' / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.touch(mode=0o755)
    for browser, name in [('helium', 'helium'), ('zen', 'zen-beta')]:
        assert reg['find_binary'](browser) == str(home / '.nix-profile/bin' / name)
        assert reg['status'](browser)['available']
        with patch('subprocess.Popen') as launch:
            launch.return_value.wait.return_value = 0
            reg['open_manager'](browser)
            argv = launch.call_args.args[0]
            assert argv[0].endswith('/' + name)
            if browser == 'helium':
                assert argv[1] == 'chrome://extensions/'
            else:
                assert argv[1].endswith('.xpi') or argv[1].startswith('about:debugging')
    reg['register']('install', 'helium', binary)
    hosts = home / '.config/net.imput.helium/NativeMessagingHosts'
    doc = json.loads((hosts / 'ryoku_theme.json').read_text())
    assert doc['allowed_origins'] == ['chrome-extension://' + reg['ID'] + '/']
    assert Path(doc['path']).is_file()
    assert not (home / '.config/chromium').exists()
    reg['register']('remove', 'helium', binary)
    assert not Path(doc['path']).exists()
    (home / '.nix-profile/bin/zen-beta').unlink()
    (home / '.zen').mkdir()
    with patch('shutil.which', return_value=None):
        assert not reg['status']('zen')['available']
    desktop = home / '.local/share/applications/app.zen_browser.zen.desktop'
    desktop.parent.mkdir(parents=True)
    desktop.touch()
    with patch('shutil.which', side_effect=lambda name, **kw: '/bin/gio' if name == 'gio' else None), \
            patch('subprocess.Popen') as launch:
        launch.return_value.wait.return_value = 0
        assert reg['status']('zen')['available']
        reg['open_manager']('zen')
        assert launch.call_args.args[0][:3] == ['/bin/gio', 'launch', str(desktop)]
    marker = reg['disconnected']('helium')
    reg['write'](marker, b'disconnected\n', 0o600)
    assert marker.is_file()
    assert reg['native_dir']('zen') == reg['native_dir']('firefox')

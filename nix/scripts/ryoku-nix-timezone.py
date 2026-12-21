"""Authenticated NixOS time zone change. No caller-supplied paths or commands."""
import fcntl
import hashlib
import json
import os
from pathlib import Path
import re
import socket
import subprocess
import sys
import tempfile


def valid_zone(zone):
    if not re.fullmatch(r'[A-Za-z0-9_+-]+(?:/[A-Za-z0-9_+-]+)*', zone):
        return False
    path = Path('/etc/zoneinfo') / zone
    return path.is_file() and path.read_bytes().startswith(b'TZif')


def evaluate(*args):
    return json.loads(subprocess.check_output(['nix', 'eval', '--json', '--no-write-lock-file', *args]))


def host_options(root, option):
    # Ask Nix which module actually wins, not which .nix file happens to
    # contain the first match. Other hosts may live in this same directory.
    if (root / 'flake.nix').is_file():
        hosts = evaluate(f'{root}#nixosConfigurations', '--apply', 'builtins.attrNames')
        if len(hosts) != 1:
            hosts = [h for h in hosts if evaluate(
                f'{root}#nixosConfigurations.{h}.config.networking.hostName') == socket.gethostname()]
        if len(hosts) != 1:
            raise ValueError('Cannot identify a unique NixOS host')
        host = hosts[0]
        args = [f'{root}#nixosConfigurations.{host}.options.{option}']
        switch = ['--flake', f'{root}#{host}', '--no-write-lock-file']
    else:
        args = ['--impure', '--expr', f'(import <nixpkgs/nixos> {{}}).options.{option}']
        switch = []
    return args, switch


def active_module(root):
    args, switch = host_options(root, 'time.timeZone.definitionsWithLocations')
    # Nix can evaluate a virtual flake snapshot without materializing it.
    definitions = evaluate(*args, '--apply',
                           'map (d: { inherit (d) file; hash = builtins.hashFile "sha256" d.file; })')
    if len(definitions) != 1:
        raise ValueError('Expected one time.timeZone definition')
    source = Path(definitions[0]['file'])
    if source.is_relative_to('/nix/store'):
        # Flakes report the path in their immutable source snapshot.
        path = root.joinpath(*source.parts[4:])
        if not path.is_file() or hashlib.sha256(path.read_bytes()).hexdigest() != definitions[0]['hash']:
            raise ValueError('The defining module does not match the local configuration')
    else:
        path = source
    return path, args, switch


def replace(path, before, after):
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as tmp:
        name = Path(tmp.name)
        try:
            info = path.stat()
            tmp.write(after)
            tmp.flush()
            os.fchown(tmp.fileno(), info.st_uid, info.st_gid)
            os.fchmod(tmp.fileno(), info.st_mode & 0o777)
            if path.is_symlink() or path.read_bytes() != before:
                raise ValueError('Configuration changed during the operation')
            os.replace(name, path)
        finally:
            name.unlink(missing_ok=True)


def change(root, path, zone, rebuild):
    key = r'time\.timeZone'
    for _ in range(2):
        if not path.resolve().is_relative_to(root.resolve()) or path.is_symlink() or path.suffix != '.nix':
            raise ValueError('Time zone is not defined in a regular module under /etc/nixos')
        old = path.read_bytes()
        text = old.decode()
        matches = list(re.finditer(rf'(?m)^[ \t]*{key}\s*=\s*(?:lib\.mk(?:Default|Force)\s+)?'
                                   r'("[A-Za-z0-9_+/-]+"|install\.timeZone)\s*;', text))
        if len(matches) != 1:
            raise ValueError('Expected a single literal time zone setting')
        match = matches[0]
        if match[1] != 'install.timeZone':
            break
        path, key = root / 'install-values.nix', 'timeZone'
    else:
        raise ValueError('Unsupported installer settings')
    new = (text[:match.start(1)] + json.dumps(zone) + text[match.end(1):]).encode()
    if old != new:
        replace(path, old, new)
    try:
        rebuild()
    except BaseException:
        if old != new:
            replace(path, new, old)
        raise


def main():
    if len(sys.argv) != 2 or not valid_zone(sys.argv[1]):
        return 2
    zone = sys.argv[1]
    root = Path('/etc/nixos').resolve()
    with open('/run/ryoku-nix-settings.lock', 'w') as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        path, args, switch = active_module(root)

        def rebuild():
            if [d['value'] for d in evaluate(*args)] != [zone]:
                raise ValueError('The edit did not change the effective NixOS time zone')
            subprocess.run(['nixos-rebuild', 'switch', *switch], check=True)

        change(root, path, zone, rebuild)
    return 0


if __name__ == '__main__':
    try:
        sys.exit(main())
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        print(f'ryoku-timezone: {error}', file=sys.stderr)
        sys.exit(1)

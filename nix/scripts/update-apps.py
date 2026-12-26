"""Refresh the six Nix packages, including GitHub prereleases."""
import json
import os
from pathlib import Path
import re
import subprocess

ROOT = Path(__file__).resolve().parents[2]
APPS = ('ryoni', 'ryotunes', 'ryoport', 'ryomanager', 'hikari', 'ryofiles')
FAKE = 'sha256-' + 'A' * 43 + '='
BUILD = ['nix', 'build', '--no-link', '--no-write-lock-file']


def version(tag):
    return tuple(map(int, tag.split('v')[-1].replace('.r', '.').split('.')))


def latest(app, releases):
    prefix = 'ryoni-v' if app == 'ryoni' else 'v'
    pattern = prefix + r'[0-9]+\.[0-9]+\.[0-9]+'
    if app == 'ryofiles':
        pattern += r'(?:\.r[0-9]+)?'
    return max((r for r in releases if not r['draft'] and
                re.fullmatch(pattern, r['tag_name'])),
               key=lambda r: version(r['tag_name']))


def replace(text, key, value):
    result, count = re.subn(rf'(?m)^( +{key} = )"[^"]+";', rf'\g<1>"{value}";', text)
    if count != 1:
        raise ValueError(f'Expected one {key} pin, found {count}')
    return result


def vendor_digest(log):
    hashes = re.findall(r'specified:\s*' + re.escape(FAKE) + r'\s+got:\s*(sha256-[A-Za-z0-9+/]{43}=)', log)
    if len(hashes) != 1 or 'hash mismatch in fixed-output derivation' not in log:
        raise ValueError(log)
    return hashes[0]


def update_ryofiles(rev):
    # The upstream Nix expression needs a flake input at evaluation time.
    path = ROOT / 'flake.nix'
    old = path.read_text()
    current, = re.findall(r'github:Ryoku-dev/ryofiles/([0-9a-f]{40})"', old)
    if not re.fullmatch('[0-9a-f]{40}', rev):
        raise ValueError('Invalid Ryofiles commit')
    status = subprocess.check_output(['gh', 'api', f'repos/Ryoku-dev/ryofiles/compare/{current}...{rev}',
                                      '--jq', '.status'], text=True).strip()
    print(f'ryofiles: release {rev[:9]} is {status} relative to {current[:9]}', flush=True)
    if status in ('identical', 'behind'):
        return
    if status != 'ahead':
        raise ValueError('Ryofiles history diverged; review the pin manually')
    prefix = 'github:Ryoku-dev/ryofiles/'
    path.write_text(old.replace(prefix + current, prefix + rev))
    try:
        subprocess.run(['nix', 'flake', 'lock'], check=True, cwd=ROOT)
    except subprocess.CalledProcessError:
        path.write_text(old)
        raise


def update(app):
    repo = f'Ryoku-dev/{app}'
    releases = json.loads(subprocess.check_output(['gh', 'api', f'repos/{repo}/releases?per_page=100']))
    release = latest(app, releases)
    tag = release['tag_name']
    if app == 'ryofiles':
        rev = subprocess.check_output(['gh', 'api', f'repos/{repo}/commits/{tag}', '--jq', '.sha'], text=True)
        return update_ryofiles(rev.strip())
    path = ROOT / 'nix/packages' / f'{app}.nix'
    old = path.read_text()
    current = re.search(r'(?m)^  version = "([0-9.]+)";', old)[1]
    new = tag.split('v')[-1]
    if version(new) < version(current):
        raise ValueError(f'{app}: refusing downgrade from {current} to {new}')
    print(f'{app}: {current} -> {new}', flush=True)
    text = replace(old, 'version', new)
    if app == 'ryoport':
        flag = str(release['prerelease']).lower()
        text, count = re.subn(r'RYOPORT_PRERELEASE=(true|false)', f'RYOPORT_PRERELEASE={flag}', text)
        if count != 1:
            raise ValueError('Missing Ryoport release flag')
    if current == new:
        if text != old:
            path.write_text(text)
        return

    base = f'https://github.com/{repo}'
    fetch = ['nix', 'store', 'prefetch-file', '--json']
    if app == 'ryoni':
        fetch.append(f'{base}/releases/download/{tag}/ryoni-linux-x86_64.tar.gz')
    else:
        fetch.extend(['--unpack', '--name', 'source', f'{base}/archive/refs/tags/{tag}.tar.gz'])
    digest = json.loads(subprocess.check_output(fetch))['hash']
    text = replace(text, 'hash', digest)
    for key, output in [('vendorHash', 'goModules'), ('cargoHash', 'cargoDeps')]:
        if f'{key} = "' not in text:
            continue
        # Force a fresh dependency fetch even if the previous hash is cached.
        try:
            path.write_text(replace(text, key, FAKE))
            probe = subprocess.run([*BUILD, f'.#{app}.{output}'], stderr=subprocess.PIPE, text=True)
            text = replace(text, key, vendor_digest(probe.stderr))
        finally:
            path.write_text(old)
    path.write_text(text)


if __name__ == '__main__':
    os.chdir(ROOT)
    for name in APPS:
        update(name)
    subprocess.run([*BUILD, '--print-out-paths', '--keep-going', '.#checks.x86_64-linux.ryofiles-window',
                    *['.#' + a for a in APPS]], check=True)

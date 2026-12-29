"""Refresh the seven Nix packages, including GitHub prereleases.

Each app is updated and built by itself. One that fails keeps its old pins, so
it never holds back the others. Pass app names to refresh only those.
"""
import json
import os
from pathlib import Path
import re
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[2]
APPS = ('ryoni', 'ryotunes', 'ryoport', 'ryomanager', 'hikari', 'ryofiles', 'ryostore-app')
# These are flake inputs, because their upstream Nix expression is needed at
# evaluation time. Each lists what to build after moving its pin.
INPUTS = {
    'ryofiles': ['ryofiles', 'checks.x86_64-linux.ryofiles-window'],
    'ryostore-app': ['ryostore-unified', 'checks.x86_64-linux.ryostore-unified-layout'],
}
FAKE = 'sha256-' + 'A' * 43 + '='
BUILD = ['nix', 'build', '--no-link', '--no-write-lock-file']
ATTEMPTS = 2


def version(tag):
    return tuple(map(int, tag.split('v')[-1].replace('.r', '.').split('.')))


def latest(app, releases):
    if app == 'ryostore-app':
        # Its tags name a commit, not a version. created_at is the commit date.
        return max((r for r in releases if not r['draft'] and
                    re.fullmatch('ryostore-[0-9a-f]{40}', r['tag_name'])),
                   key=lambda r: (r['created_at'], r['published_at']))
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


def update_input(app, rev, tag):
    path = ROOT / 'flake.nix'
    old = path.read_text()
    current, = re.findall(rf'github:Ryoku-dev/{app}/([0-9a-f]{{40}})"', old)
    if not re.fullmatch('[0-9a-f]{40}', rev):
        raise ValueError(f'Invalid {app} commit')
    status = subprocess.check_output(['gh', 'api', f'repos/Ryoku-dev/{app}/compare/{current}...{rev}',
                                      '--jq', '.status'], text=True).strip()
    print(f'{app}: release {rev[:9]} is {status} relative to {current[:9]}', flush=True)
    if status in ('identical', 'behind'):
        return None
    if status != 'ahead':
        raise ValueError(f'{app} history diverged; review the pin manually')
    prefix = f'github:Ryoku-dev/{app}/'
    path.write_text(old.replace(prefix + current, prefix + rev))
    try:
        subprocess.run(['nix', 'flake', 'lock'], check=True, cwd=ROOT)
    except subprocess.CalledProcessError:
        path.write_text(old)
        raise
    return f'{current[:9]} to ' + (rev[:9] if rev in tag else tag)


def update(app):
    """Write the newest pins. Return what changed, or None when current."""
    repo = f'Ryoku-dev/{app}'
    releases = json.loads(subprocess.check_output(['gh', 'api', f'repos/{repo}/releases?per_page=100']))
    release = latest(app, releases)
    tag = release['tag_name']
    if app in INPUTS:
        rev = subprocess.check_output(['gh', 'api', f'repos/{repo}/commits/{tag}', '--jq', '.sha'], text=True)
        return update_input(app, rev.strip(), tag)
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
        if text == old:
            return None
        path.write_text(text)
        return f'{current}, prerelease flag'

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
    return f'{current} to {new}'


def failure_reason(log):
    """The lines that say why a build failed, without the build name prefix."""
    lines = [re.sub(r'^\s*(?:\S*> ?)?\s*', '', line) for line in log.splitlines()]
    found = [line for line in lines if re.match(r'(--- FAIL|panic:|error:|Test\w+ \(|\w+_test\.go:\d+:)', line)]
    return '\n'.join(list(dict.fromkeys(found))[:8]) or '\n'.join(lines[-8:])


def build(app):
    targets = [f'.#{name}' for name in INPUTS.get(app, [app])]
    for attempt in range(1, ATTEMPTS + 1):
        # Stop a hung build while there is still time for the other apps.
        run = subprocess.Popen([*BUILD, '-L', '--timeout', '1500', *targets], text=True, errors='replace',
                               stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        log = ''
        for line in run.stdout:
            print(line, end='', flush=True)
            log += line
        if run.wait() == 0:
            return
        print(f'{app}: build attempt {attempt} of {ATTEMPTS} failed', flush=True)
    raise RuntimeError(failure_reason(log))


def refresh(app):
    """Update and build one app. Return its state and a detail for the report."""
    files = [ROOT / name for name in
             (['flake.nix', 'flake.lock'] if app in INPUTS else [f'nix/packages/{app}.nix'])]
    before = [path.read_text() for path in files]
    kept = False
    try:
        change = update(app)
        if change:
            build(app)
        kept = True
        return ('updated', change) if change else ('current', '')
    except Exception as error:
        return 'held', str(error).strip() or type(error).__name__
    finally:
        if not kept:
            for path, text in zip(files, before):
                path.write_text(text)


def report(results):
    text = 'Note: Changed: Refresh Ryoku app packages from upstream releases, including prereleases.\n\n'
    text += '| App | Result |\n| --- | --- |\n'
    for app, (state, detail) in results.items():
        text += f'| {app} | ' + {'updated': f'Updated, {detail}', 'current': 'Already current',
                                 'held': '**Held back**, still on its old version'}[state] + ' |\n'
    text += '\nEvery updated app was built here with the tests its package runs.\n'
    for app, (state, detail) in results.items():
        if state == 'held':
            # Indented code cannot be closed early by the log it quotes.
            quoted = '\n'.join('    ' + line for line in detail[-3000:].splitlines())
            text += f'\nWhy {app} was held back:\n\n{quoted}\n'
    return text


def main(names):
    unknown = set(names) - set(APPS)
    if unknown:
        sys.exit(f'Unknown app: {", ".join(sorted(unknown))}. Choose from {", ".join(APPS)}.')
    os.chdir(ROOT)
    results = {}
    for app in names or APPS:
        print(f'::group::{app}' if os.environ.get('GITHUB_ACTIONS') else f'== {app}', flush=True)
        results[app] = refresh(app)
        if os.environ.get('GITHUB_ACTIONS'):
            print('::endgroup::', flush=True)
        print(app + ': ' + ' '.join(results[app]).strip(), flush=True)
    text = report(results)
    if path := os.environ.get('UPDATE_APPS_REPORT'):
        Path(path).write_text(text)
    else:
        print('\n' + text)
    if path := os.environ.get('GITHUB_OUTPUT'):
        held = ' '.join(app for app, (state, _) in results.items() if state == 'held')
        with open(path, 'a') as output:
            output.write(f'held={held}\n')


if __name__ == '__main__':
    main(sys.argv[1:])

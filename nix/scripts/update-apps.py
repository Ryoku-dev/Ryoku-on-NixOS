"""Refresh the seven Nix packages, including GitHub prereleases.

Each app is updated and built by itself. One that fails keeps its old pins, so
it never holds back the others. Pass app names to refresh only those.

The compositors work the same way but only when named: "nixpkgs" (niri and
Hyprland, with everything built against them) and "umbriel".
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
# The compositors move the whole desktop, so they get their own pull request and
# must pass everything a Ryoku sync has to pass.
COMPOSITORS = {
    'nixpkgs': ['ryoku-niri', 'ryoku-hyprland', 'ryoku-hypr-plugins', 'ryoku-hyperion-nixos-bundle'],
    'umbriel': ['umbriel', 'xdg-desktop-portal-umbriel', 'ryoku-wm-umbriel'],
}
PINS = ['flake.nix', 'flake.lock', 'nix/bootstrap/flake.nix', 'nix/bootstrap/flake.lock']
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


def nixpkgs_versions(rev):
    names = 'p: { niri = p.niri.version; Hyprland = p.hyprland.version; }'
    return json.loads(subprocess.check_output(
        ['nix', 'eval', '--json', f'github:NixOS/nixpkgs/{rev}#legacyPackages.x86_64-linux', '--apply', names]))


def move_pin(prefix, rev, paths):
    """Point every flake in paths at rev and lock it."""
    for path in paths:
        text, count = re.subn(rf'({re.escape(prefix)})[0-9a-f]{{40}}"', rf'\g<1>{rev}"', path.read_text())
        if count != 1:
            raise ValueError(f'Expected one {prefix} pin in {path.name}, found {count}')
        path.write_text(text)
        subprocess.run(['nix', 'flake', 'lock'], check=True, cwd=path.parent)


def update_compositor(name):
    """Move one compositor source. refresh() puts the files back on failure."""
    flake = ROOT / 'flake.nix'
    repo, ref = {'nixpkgs': ('NixOS/nixpkgs', 'nixos-unstable'), 'umbriel': ('noctalia-dev/umbriel', None)}[name]
    prefix = f'github:{repo}/'
    current, = re.findall(rf'{prefix}([0-9a-f]{{40}})"', flake.read_text())
    if name == 'umbriel':
        releases = json.loads(subprocess.check_output(['gh', 'api', f'repos/{repo}/releases?per_page=100']))
        ref = latest(name, [release for release in releases if not release['prerelease']])['tag_name']
    rev = subprocess.check_output(['gh', 'api', f'repos/{repo}/commits/{ref}', '--jq', '.sha'], text=True).strip()
    if not re.fullmatch('[0-9a-f]{40}', rev):
        raise ValueError(f'Invalid {name} commit')
    if rev == current:
        return None
    if name == 'umbriel':
        status = subprocess.check_output(['gh', 'api', f'repos/{repo}/compare/{current}...{rev}',
                                          '--jq', '.status'], text=True).strip()
        if status == 'behind':
            return None
        if status != 'ahead':
            raise ValueError(f'{name} history diverged; review the pin manually')
        move_pin(prefix, rev, [flake])
        return f'{current[:9]} to {ref}'
    # nixos-unstable moves daily. Rebuild the desktop only for a newer compositor.
    old, new = nixpkgs_versions(current), nixpkgs_versions(rev)
    if any(version(new[key]) < version(old[key]) for key in old):
        raise ValueError(f'refusing downgrade from {old} to {new}')
    if new == old:
        return None
    # The onboarding flake must stay on the same package set.
    move_pin(prefix, rev, [flake, ROOT / 'nix/bootstrap/flake.nix'])
    return ', '.join(f'{key} {old[key]} to {new[key]}' for key in old if new[key] != old[key])


def update(app):
    """Write the newest pins. Return what changed, or None when current."""
    if app in COMPOSITORS:
        return update_compositor(app)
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
    targets = [f'.#{name}' for name in {**INPUTS, **COMPOSITORS}.get(app, [app])]
    # Stop a hung build while there is still time for the other apps.
    limit = '7200' if app in COMPOSITORS else '1500'
    command = [*BUILD, '-L', '--timeout', limit, *targets]
    if app in COMPOSITORS:
        command = ['bash', '-c', '"$@" && nix/sync/run-checks', 'build', *command]
    for attempt in range(1, ATTEMPTS + 1):
        run = subprocess.Popen(command, text=True, errors='replace',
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
             (PINS if app in COMPOSITORS else ['flake.nix', 'flake.lock'] if app in INPUTS
              else [f'nix/packages/{app}.nix'])]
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
    compositors = results.keys() <= COMPOSITORS.keys()
    text = 'Note: Changed: ' + (
        'Update the niri, Hyprland and Umbriel compositors.' if compositors else
        'Refresh Ryoku app packages from upstream releases, including prereleases.') + '\n\n'
    text += f'| {"Source" if compositors else "App"} | Result |\n| --- | --- |\n'
    for app, (state, detail) in results.items():
        text += f'| {app} | ' + {'updated': f'Updated, {detail}', 'current': 'Already current',
                                 'held': '**Held back**, still on its old version'}[state] + ' |\n'
    text += ('\nEverything here was built and passed the same NixOS checks as a Ryoku sync. '
             'No one has logged in to these sessions yet, so try the ones you use before merging.\n' if compositors else
             '\nEvery updated app was built here with the tests its package runs.\n')
    for app, (state, detail) in results.items():
        if state == 'held':
            # Indented code cannot be closed early by the log it quotes.
            quoted = '\n'.join('    ' + line for line in detail[-3000:].splitlines())
            text += f'\nWhy {app} was held back:\n\n{quoted}\n'
    return text


def main(names):
    known = [*APPS, *COMPOSITORS]
    unknown = set(names) - set(known)
    if unknown:
        sys.exit(f'Unknown app: {", ".join(sorted(unknown))}. Choose from {", ".join(known)}.')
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

"""Apply one batch of Hub choices to the active NixOS modules."""
from contextlib import ExitStack, contextmanager
import os
from tempfile import TemporaryDirectory
import fcntl
import hashlib
import json
from pathlib import Path
import runpy
import subprocess
import sys

import tree_sitter
import tree_sitter_nix

nix = runpy.run_path(str(Path(__file__).with_name('ryoku-nix-timezone.py')))
LEGACY_PROFILE_APPS = ('ryomanager', 'ryoni', 'ryotunes', 'ryoport')
APPS = LEGACY_PROFILE_APPS + ('ryofiles', 'hikari')


def validate(changes):
    if not isinstance(changes, dict) or not changes or any(
            k not in APPS or type(v) is not bool for k, v in changes.items()):
        raise ValueError('Expected Ryoku app names and boolean values')


def edit(text, changes):
    validate(changes)
    parser = tree_sitter.Parser(tree_sitter.Language(tree_sitter_nix.language()))
    node = parser.parse(text).root_node
    if node.has_error:
        raise ValueError('Cannot parse the Nix module')
    node = node.child_by_field_name('expression')
    while node and node.type in ('function_expression', 'let_expression', 'with_expression'):
        node = node.child_by_field_name('body')
    if not node or node.type != 'attrset_expression':
        raise ValueError('Expected a NixOS module attribute set')

    # Index only actual bindings, never comments, strings, or let variables.
    bindings = {(): node}
    def collect(parent, prefix):
        for group in parent.named_children:
            if group.type != 'binding_set':
                continue
            for binding in group.children_by_field_name('binding'):
                attrs = binding.child_by_field_name('attrpath').children_by_field_name('attr')
                key = prefix + tuple(a.text.decode().strip('"') for a in attrs)
                value = binding.child_by_field_name('expression')
                if key in bindings:
                    raise ValueError('Ambiguous Nix binding')
                bindings[key] = value
                if value.type == 'attrset_expression':
                    collect(value, key)
    collect(node, ())
    base = ('config',) if ('config',) in bindings else ()
    edits = []
    additions = {}
    for app, enabled in changes.items():
        key = base + ('programs', 'ryoku', 'apps', app, 'enable')
        literal = json.dumps(enabled).encode()
        if key in bindings:
            value = bindings[key]
            if value.type == 'apply_expression' and value.child_by_field_name('function').text in (
                    b'lib.mkDefault', b'lib.mkForce', b'mkDefault', b'mkForce'):
                value = value.child_by_field_name('argument')
            if value.text not in (b'true', b'false'):
                raise ValueError(f'{app} is computed, not a literal switch')
            edits.append((value.start_byte, value.end_byte, literal))
            continue
        prefix = key[:-1]
        while prefix not in bindings:
            prefix = prefix[:-1]
        parent = bindings[prefix]
        if parent.type != 'attrset_expression':
            raise ValueError('Cannot add to a computed setting')
        end = parent.end_byte - 1
        indent = text[text.rfind(b'\n', 0, end) + 1:end]
        name = '.'.join(key[len(prefix):]).encode()
        line = name + b' = ' + literal + b';'
        if indent.strip() or not end:
            line = b' ' + line + b' '
        else:
            line = b'  ' + line + b'\n' + indent
        additions[end] = additions.get(end, b'') + line
    edits.extend((pos, pos, lines) for pos, lines in additions.items())
    for start, end, content in sorted(edits, reverse=True):
        text = text[:start] + content + text[end:]
    return text


def apply_changes(files, rebuild, current=Path('/run/current-system')):
    previous = current.resolve()
    pending = []
    for path, changes in files.items():
        before = path.read_bytes()
        pending.append((path, before, edit(before, changes)))
    with ExitStack() as rollback:
        for path, before, after in pending:
            nix['replace'](path, before, after)
            rollback.callback(nix['replace'], path, after, before)
        try:
            rebuild()
        except subprocess.CalledProcessError:
            # The switch may have completed even if its client failed. Never
            # undo the source of a newly activated, matching generation.
            active = current.resolve()
            if active != previous:
                try:
                    state = json.loads((active / 'etc/ryoku/nix-integration.json').read_text())
                    apps = state.get('apps', {})
                    if all(apps.get(k) is v for group in files.values() for k, v in group.items()):
                        rollback.pop_all()
                except (OSError, ValueError):
                    pass
            raise
        rollback.pop_all()


# Nix identifies the winning definition, even for modules several imports deep.
# Option defaults (priority 1500) point into nixpkgs, not the user's source.
OPTIONS = '''r: let info = opt: {
  value = opt.value;
  sources = if opt.highestPrio == 1500 then [] else map (d: {
    inherit (d) file; hash = builtins.hashFile "sha256" d.file;
  }) opt.definitionsWithLocations;
}; in { enable = info r.enable; apps = builtins.mapAttrs (_: a: info a.enable) r.apps; }'''


def plan(root, options, changes):
    validate(changes)
    apps = options['apps']
    # For a missing option, extend an existing apps module or the module
    # enabling Ryoku. A new untracked file would be invisible to Git flakes.
    existing = [a for a in apps.values() if len(a['sources']) == 1]
    fallback = existing[0] if existing else options['enable']
    files = {}
    for app, value in changes.items():
        sources = apps[app]['sources'] or fallback['sources']
        if len(sources) != 1:
            raise ValueError(f'Cannot identify a unique module for {app}')
        source = Path(sources[0]['file'])
        path = root.joinpath(*source.parts[4:]) if source.is_relative_to('/nix/store') else source
        if (path.suffix != '.nix' or path.is_symlink() or not path.resolve().is_relative_to(root)
                or not path.is_file() or hashlib.sha256(path.read_bytes()).hexdigest() != sources[0]['hash']):
            raise ValueError(f'Cannot match {app} to a local module under /etc/nixos')
        files.setdefault(path, {})[app] = value
    return files


PROFILE = ['nix', '--extra-experimental-features', 'nix-command flakes', 'profile']


def has_profile_apps():
    try:
        profile = json.loads(subprocess.check_output([*PROFILE, 'list', '--json']))
        return any(app in profile.get('elements', {}) for app in LEGACY_PROFILE_APPS)
    except (OSError, ValueError, subprocess.CalledProcessError):
        # An unreadable profile must not block editing NixOS settings.
        return False


def remove_profile_apps(uid=None):
    command = [*PROFILE, 'remove', *LEGACY_PROFILE_APPS]
    if uid is not None:
        # pkexec supplies the invoking UID. Never run profile operations as
        # root on a user-controlled profile, or use the root service's HOME.
        if not uid.isdecimal() or int(uid) == 0:
            raise ValueError('Missing desktop user')
        command = ['systemd-run', '--quiet', '--wait', '--collect', f'--uid={uid}',
                   '--', '/run/current-system/sw/bin/nix', *command[1:]]
    subprocess.run(command, check=True)


@contextmanager
def save_git_config(root, uid):
    # The system service runs as root, unlike status. libgit2 reads the XDG
    # config for both nix eval and nixos-rebuild. Never persist this exception.
    git = root / '.git'
    if (not uid.isdecimal() or not int(uid) or not git.is_dir() or git.is_symlink()
            or root.stat().st_uid != int(uid) or git.stat().st_uid != int(uid)):
        yield
        return
    with TemporaryDirectory() as tmp:
        config = Path(tmp) / 'git/config'
        config.parent.mkdir()
        config.write_text(f'[safe]\n\tdirectory = {json.dumps(str(root), ensure_ascii=False)}\n')
        previous = os.environ.get('XDG_CONFIG_HOME')
        os.environ['XDG_CONFIG_HOME'] = tmp
        try:
            yield
        finally:
            if previous is None:
                del os.environ['XDG_CONFIG_HOME']
            else:
                os.environ['XDG_CONFIG_HOME'] = previous


def main():
    if sys.argv[1:] == ['cleanup']:
        remove_profile_apps()
        return
    root = Path('/etc/nixos').resolve()
    if len(sys.argv) == 4 and sys.argv[1] == 'save':
        with save_git_config(root, sys.argv[3]):
            return manage(root)
    return manage(root)


def manage(root):
    args, switch = nix['host_options'](root, 'programs.ryoku')
    def read():
        return nix['evaluate'](*args, '--apply', OPTIONS)
    if sys.argv[1:] == ['status']:
        apps = read()['apps']
        state = {k: apps[k]['value'] for k in APPS}
        print(json.dumps(dict(state, profileApps=has_profile_apps())))
        return
    if len(sys.argv) != 4 or sys.argv[1] != 'save':
        raise ValueError('Expected status or save')
    changes = json.loads(sys.argv[2])
    with open('/run/ryoku-nix-settings.lock', 'w') as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        files = plan(root, read(), changes)
        def rebuild():
            apps = read()['apps']
            if any(apps[k]['value'] != v for k, v in changes.items()):
                raise ValueError('Nix did not accept the requested app settings')
            subprocess.run(['nixos-rebuild', 'switch', *switch], check=True)
        apply_changes(files, rebuild)
        # A profile failure must not roll back an already activated generation.
        try:
            remove_profile_apps(sys.argv[3])
        except (OSError, ValueError, subprocess.CalledProcessError) as error:
            print(f'Profile cleanup failed: {error}', file=sys.stderr)
            sys.exit(3)


if __name__ == '__main__':
    try:
        main()
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        print(f'ryoku-nix-apps: {error}', file=sys.stderr)
        sys.exit(1)

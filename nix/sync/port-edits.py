"""Report how a sync treated the port's own edits to shared files.

Usage: port-edits.py BASE OURS TARGET RESULT < NUL-separated paths
Prints "carried" or "review", a tab and the path, NUL-terminated. An edit is
carried when RESULT adds and removes the same lines on top of TARGET that OURS
did on top of BASE. Anything Git cannot show as text needs review.
"""
import subprocess
import sys


def edit(old, new, path):
    diff = subprocess.check_output(
        ['git', '--literal-pathspecs', 'diff', '-U0', '--no-renames', '--no-color',
         '--no-ext-diff', '--no-textconv', '--src-prefix=a/', '--dst-prefix=b/', old, new, '--', path])
    lines, in_hunk = [], False
    for line in diff.split(b'\n'):
        if line.startswith(b'@@'):
            in_hunk = True
        elif in_hunk:
            lines.append(line)
        elif line.startswith((b'old mode', b'new mode', b'new file', b'deleted file')):
            lines.append(line)
        elif line.startswith(b'Binary files'):
            return None
    return lines


base, ours, target, result = sys.argv[1:]
for path in filter(None, sys.stdin.buffer.read().split(b'\0')):
    before, after = edit(base, ours, path), edit(target, result, path)
    state = b'carried' if before is not None and before == after else b'review'
    sys.stdout.buffer.write(state + b'\t' + path + b'\0')

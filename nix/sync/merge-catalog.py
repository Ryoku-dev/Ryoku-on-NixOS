"""Merge a flat translation catalog. On ambiguity keep Git's conflict for review."""
import json
import subprocess
import sys


def unique_strings(pairs):
    entries = dict(pairs)
    if len(entries) != len(pairs) or not all(isinstance(v, str) for v in entries.values()):
        raise ValueError('expected unique keys and string translations')
    return entries


def read(ref):
    raw = subprocess.check_output(['git', 'show', ref])
    data = json.loads(raw, object_pairs_hook=unique_strings)
    if not isinstance(data, dict):
        raise ValueError('expected a translation object')
    return data


try:
    base, ours, theirs = map(read, sys.argv[1:])
except ValueError as error:
    sys.exit(f'Catalog requires review: {error}')

result = {}
for key in base.keys() | ours.keys() | theirs.keys():
    # Only strings are valid values, so None represents an absent key.
    old, left, right = base.get(key), ours.get(key), theirs.get(key)
    if left != right and left != old and right != old:
        sys.exit(f'Catalog requires review: competing changes to {key!r}')
    value = right if left == old else left
    if value is not None:
        result[key] = value
print(json.dumps(result, ensure_ascii=False, indent=2, sort_keys=True))

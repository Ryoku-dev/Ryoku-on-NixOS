"""Compare the input graph by logical path, not Nix's generated node IDs."""
import json
import sys
from pathlib import Path


def independent_inputs(path):
    lock = json.loads(Path(path).read_text())
    nodes = lock['nodes']
    result = {}

    def visit(name, node):
        if isinstance(node, list):  # follows: its target is checked at its own path
            result[name] = node
            return
        data = nodes[node]
        result[name] = {k: v for k, v in data.items() if k != 'inputs'}
        for key, child in data.get('inputs', {}).items():
            visit(f'{name}/{key}', child)

    for key, node in nodes[lock['root']]['inputs'].items():
        if key != 'ryokuHyperion':
            visit(key, node)
    return result


before, after = map(independent_inputs, sys.argv[1:])
changed = sorted(k for k in before.keys() | after.keys() if before.get(k) != after.get(k))
if changed:
    sys.exit('Unexpected lock changes outside ryokuHyperion: ' + ', '.join(changed))

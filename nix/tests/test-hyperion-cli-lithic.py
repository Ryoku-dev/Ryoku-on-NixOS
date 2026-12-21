#!/usr/bin/env python3
import errno
import fcntl
import json
import os
import pty
import re
import select
import shutil
import struct
import subprocess
import sys
import tempfile
import termios
import time
from pathlib import Path

cli = str(Path(sys.argv[1]).resolve())
expected_version = f"v{sys.argv[2]}"
ansi = re.compile(r"\x1b\[[0-9;?]*[A-Za-z]")

def terminal(args, env, width=70):
    master, slave = pty.openpty()
    fcntl.ioctl(slave, termios.TIOCSWINSZ, struct.pack("HHHH", 24, width, 0, 0))
    proc = subprocess.Popen([cli, *args], stdin=slave, stdout=slave, stderr=slave, env=env)
    os.close(slave)
    chunks = []
    deadline = time.monotonic() + 25
    try:
        while time.monotonic() < deadline:
            if not select.select([master], [], [], 0.2)[0]:
                continue
            try:
                data = os.read(master, 8192)
            except OSError as exc:
                if exc.errno == errno.EIO:
                    break
                raise
            if not data:
                break
            chunks.append(data)
        else:
            raise AssertionError(f"terminal timed out: {args}")
        return proc.wait(timeout=5), b"".join(chunks).decode(errors="replace").replace("\r", "")
    finally:
        os.close(master)
        if proc.poll() is None:
            proc.kill()
            proc.wait()

def piped(args, env):
    proc = subprocess.run([cli, *args], capture_output=True, text=True, env=env, timeout=25)
    assert proc.returncode == 0, (args, proc.stderr)
    return proc.stdout

with tempfile.TemporaryDirectory() as temp:
    home = Path(temp)
    for name in ("bin", "config/ryoku", "cache/ryoku", "runtime", "flake", "state"):
        (home / name).mkdir(parents=True)
    (home / "config/ryoku/shell.json").write_text('{"themePalette":{"primary":"#123456"}}')
    (home / "cache/ryoku/colors.json").write_text('{"primary":"#abcdef"}')
    (home / "flake/flake.lock").write_text(json.dumps({
        "root": "root", "nodes": {
            "root": {"inputs": {"ryoku": "ryoku"}},
            "ryoku": {"original": {"ref": "main", "type": "github"}}
        }
    }))
    helper = home / "bin/ryoku-nix-update"
    helper.write_text(f"#!{shutil.which('bash')}\n" + r'''
case "$1" in
    status) printf '%s\n' '{"installedVersion":"2.0.0","latestVersion":"2.0.0","channel":"main","backend":"nix","canUpdate":true,"revisionVerified":true,"available":false,"pendingUpdates":0,"source":"github:Ryoku-dev/Ryoku-on-NixOS/main","updates":[],"recent":[],"packages":[]}' ;;
    update|track) printf '%s\n' "$*" >> "$RYOKU_TEST_LOG"; printf 'mock transaction completed\n' ;;
    *) exit 99 ;;
esac
''')
    helper.chmod(0o700)
    env = os.environ.copy()
    for key in ("NO_COLOR", "RYOKU_CLI_PLAIN", "RYOKU_CLI_LITHIC", "COLUMNS", "RYOKU_UPDATE_UI", "RYOKU_REPO"):
        env.pop(key, None)
    env.update({
        "HOME": str(home), "XDG_CONFIG_HOME": str(home / "config"),
        "XDG_CACHE_HOME": str(home / "cache"), "XDG_RUNTIME_DIR": str(home / "runtime"),
        "XDG_STATE_HOME": str(home / "state"), "RYOKU_NIX_FLAKE": str(home / "flake"),
        "PATH": str(home / "bin") + ":" + env.get("PATH", ""), "TERM": "xterm-256color",
        "RYOKU_UPDATE_BACKEND": "nix", "RYOKU_NIX_VERSION": "2.0.0",
        "RYOKU_TEST_LOG": str(home / "transactions")
    })

    # Same event stream as the Hub, even without a backend in the caller.
    doctor_env = env.copy()
    doctor_env.pop("RYOKU_UPDATE_BACKEND", None)
    events = piped(["doctor", "--events", "--check", "--only", "nvidia-modeset"], doctor_env)
    findings = [e["finding"] for e in map(json.loads, events.splitlines()) if e["event"] == "finding"]
    assert len(findings) == 1 and findings[0]["status"] == "ok" and "NixOS" in findings[0]["detail"], events

    plain = piped(["status"], env)
    assert "config base:" in plain and "installed:     2.0.0" in plain and not ansi.search(plain), plain
    report = json.loads(piped(["status", "--json"], env))
    assert report["installedVersion"] == "2.0.0" and report["backend"] == "nix"
    assert piped(["version"], env).strip() == expected_version
    assert "Usage:" in piped(["help"], env)
    rc, output = terminal(["status"], env)
    assert rc == 0 and "\x1b[38;2;18;52;86m" in output, output
    assert "You're up to date" in output and "config base:" not in output
    rc, output = terminal(["version"], env)
    assert rc == 0 and expected_version in output and "main" in output, output
    rc, output = terminal(["version", "--raw"], env)
    assert rc == 0 and output.strip() == expected_version, output
    rc, output = terminal(["status", "--json"], env)
    assert rc == 0 and json.loads(output) == report, output
    rc, output = terminal(["status", "--verbose"], env)
    assert rc == 0 and "config base:" in output, output
    rc, output = terminal(["status"], dict(env, NO_COLOR=""))
    assert rc == 0 and "You're up to date" in output and not ansi.search(output), output
    rc, output = terminal(["status"], dict(env, RYOKU_CLI_PLAIN="1"))
    assert rc == 0 and "config base:" in output and not ansi.search(output), output
    rc, output = terminal(["help"], env, width=44)
    assert rc == 0 and "Command reference" in output and "System" in output and "Desktop" in output, output
    assert all(len(line) <= 44 for line in ansi.sub("", output).splitlines()), output
    rc, output = terminal(["rollback"], env)
    assert rc != 0 and "No changes have been made." in output, output
    assert not (home / "transactions").exists()
    rc, output = terminal(["track", "unstable"], env)
    assert rc == 0 and "Switch channel" not in output and "mock transaction completed" in output, output
    rc, output = terminal(["update"], env)
    assert rc == 0 and "Update · NixOS" in output and "mock transaction completed" in output, output
    rc, output = terminal(["update", "--verbose"], env)
    assert rc == 0 and "Update · NixOS" not in output and "mock transaction completed" in output, output
    assert (home / "transactions").read_text().splitlines() == ["update", "update", "update"]
    print("Hyperion CLI terminal and machine-output contract: PASS")

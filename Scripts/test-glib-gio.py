#!/usr/bin/env python3
"""Check the x86_64 macOS gio utility on a disposable local directory."""

import argparse
from pathlib import Path
import stat
import subprocess
import tempfile


def check(perry, gio, root):
    def run(*args, expected=0):
        result = subprocess.run([perry, gio, *args], cwd=root, timeout=15,
                                stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        if result.returncode != expected:
            raise RuntimeError(f"gio {args[0]} exited {result.returncode}: "
                               f"{result.stderr.decode(errors='replace').strip()}")
        return result.stdout

    def verify(path):
        if path.is_symlink() or path.read_bytes() != payload:
            raise RuntimeError(f"Expected a regular copy of the payload in {path.name}")
        if stat.S_IMODE(path.stat().st_mode) != 0o751:
            raise RuntimeError(f"Incorrect permissions on {path.name}")

    print("GLib", run("version").decode().strip(), flush=True)
    payload = "Café\n".encode() + bytes(range(256))
    source = root / "source"
    source.write_bytes(payload)
    source.chmod(0o751)
    run("copy", "source", "copy")
    verify(root / "copy")
    print("PASS copy preserved all bytes and mode 0751")

    (root / "link").symlink_to("source")
    run("copy", "-P", "link", "duplicate")
    if (root / "duplicate").readlink() != Path("source"):
        raise RuntimeError("Copied link changed its relative target")
    run("copy", "link", "regular")
    verify(root / "regular")
    print("PASS copied both a relative link and its contents")

    # Linux cannot change the permissions of a symbolic link. The
    # failure must reach gio without applying the mode to the target.
    run("set", "-n", "-t", "uint32", "link", "unix::mode", "384", expected=1)
    verify(source)
    print("PASS unsupported link mode change left the target intact")

    run("move", "copy", "moved")
    if (root / "copy").exists() or run("cat", "moved") != payload:
        raise RuntimeError("Move or readback failed")
    verify(root / "moved")
    print("PASS move and binary readback")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("perry", type=Path)
    parser.add_argument("gio", type=Path)
    args = parser.parse_args()
    with tempfile.TemporaryDirectory() as directory:
        check(args.perry.resolve(), args.gio.resolve(), Path(directory))

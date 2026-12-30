#!/usr/bin/env python3
"""Exercise macOS e2fsprogs on a new regular file, without mounting it.

Run in an isolated environment with the x86_64 MacPorts package and its
dependencies installed. Pass the Perry executable and the sbin directory.
"""

import argparse
from pathlib import Path
import subprocess
import tempfile


def check(perry, sbin, root):
    def run(tool, *args, quiet=False):
        return subprocess.run(
            [perry, sbin / tool, *args], cwd=root, check=True, timeout=60,
            stdout=subprocess.PIPE if quiet else None,
        ).stdout

    image = root / "lab.img"
    with image.open("xb") as stream:
        stream.truncate(8 * 1024 * 1024)
    run("mke2fs", "-q", "-t", "ext2", "-L", "PERRY", image.name)

    # Force a multi-block directory and give every name a distinct payload.
    names = [f"note{i:03}" for i in range(300)]
    for name in names:
        (root / name).write_bytes(f"{name} Café\n".encode())
    (root / "populate").write_text("".join(f"write {n} /{n}\n" for n in names))
    run("debugfs", "-w", "-f", "populate", image.name, quiet=True)
    print("Optimizing a directory with 300 files", flush=True)
    run("e2fsck", "-fyD", image.name)
    run("e2fsck", "-fn", image.name)

    # debugfs can report command errors without a failing process status.
    (root / "out").mkdir()
    (root / "extract").write_text("".join(f"dump /{n} out/{n}\n" for n in names))
    run("debugfs", "-f", "extract", image.name, quiet=True)
    for name in names:
        if (root / "out" / name).read_bytes() != (root / name).read_bytes():
            raise RuntimeError(f"Contents changed for {name}")
    print("PASS all 300 files matched after optimization")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("perry", type=Path)
    parser.add_argument("sbin", type=Path)
    args = parser.parse_args()
    with tempfile.TemporaryDirectory() as directory:
        check(args.perry.resolve(), args.sbin.resolve(), Path(directory))

#!/usr/bin/env python3
"""Check FileManager1 arguments without opening a desktop window.

python3 Scripts/test-workspace-reveal.py .build/debug/perry /path/to/workspace_reveal
"""

import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
from urllib.parse import unquote, urlsplit


def record():
    log = Path(os.environ["REVEAL_LOG"])
    with log.open("a") as stream:
        print(json.dumps(sys.argv[1:]), file=stream)
    return int(len(log.read_text().splitlines()) == 4)


def check(perry, fixture):
    with tempfile.TemporaryDirectory() as directory:
        root = Path(directory).resolve()
        folder = root / "results"
        folder.mkdir()
        file = folder / "café, 'quoted' #1.txt"
        file.touch()
        log = root / "calls"
        (root / "busctl").symlink_to(Path(__file__).resolve())
        env = dict(os.environ, REVEAL_LOG=str(log), PATH=f"{root}:{os.environ['PATH']}")
        subprocess.run([perry, "--strict", fixture, folder, file], env=env, check=True, timeout=20)
        calls = [json.loads(line) for line in log.read_text().splitlines()]
        expected = [("ShowItems", [file]), ("ShowFolders", [folder]),
                    ("ShowItems", [file, folder]), ("ShowItems", [file])]
        service = "org.freedesktop.FileManager1"
        if len(calls) != len(expected):
            raise AssertionError(calls)
        for args, (method, paths) in zip(calls, expected):
            call = args[args.index("call") + 1:]
            if call[:6] != [service, "/org/freedesktop/FileManager1", service, method, "ass", str(len(paths))]:
                raise AssertionError(call)
            if call[-1] != "" or len(call) != 7 + len(paths):
                raise AssertionError(call)
            for uri, path in zip(call[6:-1], paths):
                parts = urlsplit(uri)
                if (parts.scheme != "file" or parts.netloc or parts.query or parts.fragment
                        or Path(unquote(parts.path)) != path):
                    raise AssertionError(uri)
        print("PASS file and folder requests, multiple local URLs and failure handling")


if __name__ == "__main__":
    if Path(sys.argv[0]).name == "busctl":
        sys.exit(record())
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    check(*sys.argv[1:])

#!/usr/bin/env python3
"""Check Keka's packaged archiver on Linux with an unmodified macOS app bundle.

    python3 Scripts/test-keka.py .build/debug/perry /path/to/Keka.app
"""

import argparse
from pathlib import Path
import plistlib
import subprocess
import tempfile
import zipfile


def check_archive(perry, archiver, kind):
    with tempfile.TemporaryDirectory() as directory:
        root = Path(directory)
        files = {
            "folder with spaces/café.txt": b"archive check\n",
            "folder with spaces/empty": b"",
            "binary.dat": bytes(range(256)) * 16,
        }
        for name, data in files.items():
            path = root / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(data)

        def run(*args):
            subprocess.run([perry, "--strict", archiver, *args], cwd=root,
                           check=True, timeout=30)

        archive = f"test.{kind}"
        run("a", "-t" + kind, archive, *files)
        if kind == "zip":
            with zipfile.ZipFile(root / archive) as result:
                for name, expected in files.items():
                    if result.read(name) != expected:
                        raise ValueError(f"Incorrect ZIP data for {name}")
        run("x", archive, "-oextracted")
        for name, expected in files.items():
            if (root / "extracted" / name).read_bytes() != expected:
                raise ValueError(f"Incorrect {kind} extraction for {name}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("perry", type=Path)
    parser.add_argument("app", type=Path)
    args = parser.parse_args()
    contents = args.app.resolve() / "Contents"
    with (contents / "Info.plist").open("rb") as stream:
        info = plistlib.load(stream)
    if info["CFBundleIdentifier"] != "com.aone.keka":
        parser.error("Expected Keka.app")
    for kind in ("zip", "7z"):
        check_archive(args.perry.resolve(), contents / "MacOS" / "keka7zz", kind)


if __name__ == "__main__":
    main()

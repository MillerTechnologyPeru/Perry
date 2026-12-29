#!/usr/bin/env python3
"""Exercise Bean's document types with a user-supplied Bean 3.7.8 bundle.

Run in Perry's build environment with the English menus enabled.
    python3 Scripts/test-bean.py .build/debug/perry /path/to/Bean.app
"""

import argparse
import os
from pathlib import Path
import subprocess
import tempfile


def edit(perry, app, home, path, prefix):
    env = os.environ.copy()
    for key in ("PERRY_OBJC_UNRECOGNIZED", "PERRY_UNIMPLEMENTED"):
        env.pop(key, None)
    env.update(PERRY_CONTAINER=str(home), PERRY_APPKIT_DISPLAY="0",
               PERRY_APPKIT_OPEN=str(path), PERRY_APPKIT_TYPE=prefix,
               PERRY_APPKIT_CLICKS="m:Save;m:Quit Bean")
    subprocess.run([perry, app], env=env, check=True, timeout=60)


def round_trip(perry, app, extension):
    with tempfile.TemporaryDirectory() as directory:
        root = Path(directory).resolve()
        path = root / ("sample." + extension)
        content = path
        if extension in ("bean", "rtfd"):
            path.mkdir()
            content = path / "TXT.rtf"
        if extension == "txt":
            expected = "Original Café — 日本語\n"
            content.write_text(expected, encoding="utf-8")
        else:
            expected = "Original line"
            content.write_bytes(rb"{\rtf1\ansi " + expected.encode() + b"}")

        for prefix in ("Edited ", "Reopened "):
            edit(perry, app, root / "home", path, prefix)
            expected = prefix + expected
            data = content.read_bytes()
            if extension == "txt":
                valid = data == expected.encode("utf-8")
            else:
                # Control words may separate text runs. Each edit and the
                # original must survive in order, including after reopening.
                valid = data.startswith(b"{\\rtf") and data.endswith(b"}")
                remaining = data
                for word in expected.split():
                    _, found, remaining = remaining.partition(word.encode())
                    valid = valid and bool(found)
            if not valid:
                raise AssertionError(f"{path.name} after {prefix.strip()!r}: {data[:500]!r}")
        print(f"PASS  .{extension}  open, edit, save, quit, reopen and edit again", flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("perry")
    parser.add_argument("app")
    args = parser.parse_args()
    for ext in ("txt", "rtfd", "bean", "rtf"):
        round_trip(args.perry, args.app, ext)

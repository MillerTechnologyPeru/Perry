#!/usr/bin/env python3
"""Exercise The Unarchiver 4.3.9 (site build, x86_64).

    python3 Scripts/test-unarchiver.py .build/debug/perry "/path/to/The Unarchiver.app"

For extraction add --container pointing to a test profile that has completed
first launch and uses the default extraction settings. Add --seven-zip /path/to/7z
to generate 7z and password-protected ZIP fixtures.
"""

import argparse
import json
import os
from pathlib import Path
import plistlib
import shutil
import subprocess
import tarfile
import tempfile
import unicodedata
import zipfile


def environment(root):
    env = os.environ.copy()
    for key in ("PERRY_OS_VERSION", "PERRY_OBJC_UNRECOGNIZED", "PERRY_UNIMPLEMENTED",
                "PERRY_APPKIT_OPEN", "PERRY_APPKIT_TYPE", "PERRY_DOCUMENTS", "PERRY_LIBRARY",
                "PERRY_CACHES", "PERRY_PREFERENCES", "PERRY_TMP", "PERRY_APPKIT_SNAPSHOT"):
        env.pop(key, None)
    # Draw without a desktop and keep the test's analytics requests local.
    env.update(PERRY_CONTAINER=str(root / "home"), LLVM_PROFILE_FILE=str(root / "test.profraw"),
               LC_ALL="C.UTF-8", LANGUAGE="en", DISPLAY=":0", SDL_VIDEO_DRIVER="dummy",
               SDL_RENDER_DRIVER="software", PERRY_APPKIT_DISPLAY="1", PERRY_URL_BLOCK_WRITES="https://,http://")
    return env


def check_launch(perry, app):
    with (app / "Contents/Info.plist").open("rb") as stream:
        info = plistlib.load(stream)
    if (info["CFBundleIdentifier"], info["CFBundleVersion"]) != ("com.macpaw.site.theunarchiver", "147"):
        raise ValueError("Expected The Unarchiver 4.3.9 site build 147")

    with tempfile.TemporaryDirectory() as directory:
        root = Path(directory).resolve()
        snapshot = root / "launch.png"
        env = environment(root)
        # The left button on the English first-run window is Quit App.
        env.update(PERRY_APPKIT_SNAPSHOT=str(snapshot), PERRY_APPKIT_CLICKS="k:130,418")
        report = json.loads(subprocess.check_output([perry, "--report=json", app], env=env, timeout=30))
        swift = next(image for image in report["images"] if image["path"].endswith("/libswiftCore.dylib"))
        if swift["imports"]["unresolved"]:
            raise AssertionError(swift["unresolved"])
        subprocess.run([perry, app], env=env, check=True, timeout=60)
        tree = (root / "launch.png.txt").read_text()
        if not snapshot.stat().st_size or "MPGDPRTintedButton:" not in tree or tree.count("<MPGDPRButton:") != 2:
            raise AssertionError(f"Expected the first-run window with both buttons, got {tree}")
        print("PASS  The Unarchiver 4.3.9  resolve Swift imports, draw first-run window and quit", flush=True)


def check_extraction(args):
    with tempfile.TemporaryDirectory() as directory:
        root = Path(directory).resolve()
        env = environment(root)
        prefs = Path("Library/Preferences/com.macpaw.site.theunarchiver.plist")
        (root / "home" / prefs.parent).mkdir(parents=True)
        shutil.copyfile(args.container / prefs, root / "home" / prefs)
        files = {"notes.txt": b"Some notes\n", "Nested/café.txt": "¡Hola, 世界!".encode(),
                 "Nested/bytes.bin": bytes(range(256)) * 513, "Nested/empty": b""}
        source = root / "source"
        (source / "Nested").mkdir(parents=True)
        for name, data in files.items():
            (source / name).write_bytes(data)

        def extract(stem, suffix, actions=""):
            archive = root / (stem + suffix)
            if suffix == ".tar.gz":
                with tarfile.open(archive, "w:gz", format=tarfile.GNU_FORMAT) as tar:
                    for name in files:
                        tar.add(source / name, name)
            elif stem == "plain":
                with zipfile.ZipFile(archive, "w", zipfile.ZIP_DEFLATED) as z:
                    for name in files:
                        z.write(source / name, name)
            else:
                password = ["-ptest123"] if stem == "protected" else []
                subprocess.run([args.seven_zip, "a", archive, *password, *files], cwd=source, check=True)
            env.update(PERRY_APPKIT_OPEN=str(archive), PERRY_APPKIT_CLICKS=actions + "m:Quit The Unarchiver")
            subprocess.run([args.perry, args.app], env=env, check=True, timeout=60)
            dest = root / stem
            actual = {unicodedata.normalize("NFC", str(p.relative_to(dest))): p.read_bytes()
                      for p in dest.rglob("*") if p.is_file()}
            if actual != files:
                raise AssertionError(f"{archive.name} extracted different names or contents: {list(actual)}")
            print(f"PASS  {archive.name}  extract, verify names and contents, quit", flush=True)

        extract("plain", ".zip")
        # Confirm the detected filename encoding, then continue extraction.
        extract("gnu", ".tar.gz", "k:406,144;")
        if args.seven_zip:
            extract("seven", ".7z")
            extract("protected", ".zip", "t:test123;k:408,149;")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("perry")
    parser.add_argument("app", type=Path)
    parser.add_argument("--container", type=Path)
    parser.add_argument("--seven-zip", type=Path)
    args = parser.parse_args()
    if args.seven_zip:
        if not args.container:
            parser.error("--seven-zip requires --container")
        args.seven_zip = args.seven_zip.resolve()
    check_launch(args.perry, args.app)
    if args.container:
        check_extraction(args)

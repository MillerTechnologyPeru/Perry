#!/usr/bin/env python3
"""Test VSCodium 1.143.17232 save conflicts on an isolated, offline display.

Run on Linux with bubblewrap, xvfb-run, xauth, xdotool, ImageMagick and Tesseract in PATH.
    xvfb-run -a -s "-screen 0 1600x900x24" python3 Scripts/test-vscodium.py .build/debug/perry /path/to/VSCodium.app
Use --reload to test external updates to a clean editor instead of a save conflict.
Use --screenshots DIR to keep the captured editor windows.
"""

import argparse
import json
import os
from pathlib import Path
import signal
import subprocess
import tempfile
import time


def check_editor(perry, app, root, screenshots, reload=False):
    profile = root / "profile"
    (profile / "User").mkdir(parents=True)
    (profile / "User/settings.json").write_text(json.dumps({
        "update.mode": "none", "telemetry.telemetryLevel": "off",
        "workbench.startupEditor": "none", "extensions.autoCheckUpdates": False,
        "extensions.autoUpdate": False,
    }))
    page = root / "index.html"
    original = "<h1>Plan</h1>\n<p>Café</p>".encode()
    page.write_bytes(original)
    home = root / "home"
    home.mkdir(mode=0o700)
    env = dict(os.environ, HOME=str(home), PERRY_CONTAINER=str(home),
               XDG_RUNTIME_DIR=str(home), PERRY_OS_VERSION="14.5",
               PERRY_URL_BLOCK_WRITES="https://,http://", SDL_VIDEO_DRIVER="x11",
               SDL_RENDER_DRIVER="software", PERRY_BITMAP_RENDERER="cairo",
               LANGUAGE="en", LC_ALL="C.UTF-8")
    for key in ("PERRY_UNIMPLEMENTED", "PERRY_OBJC_UNRECOGNIZED"):
        env.pop(key, None)

    def wait_for(description, condition, seconds=20):
        deadline = time.monotonic() + seconds
        while time.monotonic() < deadline:
            if process.poll() is not None:
                raise RuntimeError(f"Editor exited while waiting for {description}")
            if condition():
                return
            time.sleep(0.5)
        raise TimeoutError(description)

    def html_ready():
        return any("activationEvent: 'onLanguage:html'" in log.read_text(errors="replace")
                   for log in profile.glob("logs/*/window*/exthost/exthost.log"))

    def key(combo):
        subprocess.run(["xdotool", "key", combo], check=True, timeout=5)
        time.sleep(0.5)

    def capture(name):
        path = (screenshots or root) / (name + ".png")
        subprocess.run(["import", "-window", window, path], check=True, timeout=10)
        return path

    def screen_text(name):
        return subprocess.check_output([
            "tesseract", capture(name), "stdout", "--psm", "6",
        ], text=True, env=dict(os.environ, OMP_THREAD_LIMIT="1"), timeout=30).lower()

    def conflict_visible():
        actual = page.read_bytes()
        if actual != external:
            raise RuntimeError(f"Expected {external!r} on disk, found {actual!r}")
        result = screen_text("conflict")
        return "failed to save" in result and "newer" in result

    def append_line(text):
        key("Super_L+Down")
        key("Return")
        subprocess.run(["xdotool", "type", "--delay", "110", text], check=True, timeout=5)
        time.sleep(0.5)

    # Electron runs inside private PID and network namespaces.
    mounts = ["--tmpfs", "/tmp", "--ro-bind", "/tmp/.X11-unix", "/tmp/.X11-unix"]
    if env.get("XAUTHORITY"):
        mounts.extend(["--ro-bind", env["XAUTHORITY"], "/tmp/Xauthority"])
        env["XAUTHORITY"] = "/tmp/Xauthority"
    env["TMPDIR"] = "/tmp"
    process = subprocess.Popen([
        "bwrap", "--die-with-parent", "--unshare-net", "--unshare-pid", "--ro-bind", "/", "/",
        "--dev", "/dev", "--proc", "/proc", *mounts, "--bind", root, root,
        perry, app / "Contents/MacOS/VSCodium", "--disable-extensions",
        "--disable-gpu", "--disable-remote-core-animation", "--no-sandbox",
        f"--user-data-dir={profile}", "--skip-welcome", "--skip-release-notes", page,
    ], env=env, start_new_session=True)
    try:
        wait_for("HTML extension activation", html_ready, 120)
        window = subprocess.check_output([
            "xdotool", "search", "--onlyvisible", "--class", "^com.vscodium$",
        ], text=True, timeout=5).splitlines()[0]
        subprocess.run(["xdotool", "windowfocus", window], check=True, timeout=5)
        capture("open")
        append_line("Saved")
        key("Super_L+s")
        saved = original + b"\nSaved"
        wait_for("initial save", lambda: page.exists() and page.read_bytes() == saved)
        wait_for("saved line on screen", lambda: "saved" in screen_text("saved"))
        print("PASS initial UTF-8 save", flush=True)

        if reload:
            # An atomic save replaces the inode. Check that the next write
            # to its replacement also reaches the editor.
            for word, atomic in [("Rivers", False), ("Mountains", True), ("Forests", False)]:
                target = page.with_suffix(".tmp") if atomic else page
                expected = saved.replace(b"Plan", word.encode())
                target.write_bytes(expected)
                if atomic:
                    target.replace(page)

                def update_visible():
                    if page.read_bytes() != expected:
                        raise RuntimeError(f"Disk contents changed after the update to {word}")
                    return word.lower() in screen_text(word)

                wait_for(f"external update to {word}", update_visible)
                print(f"PASS external update to {word}", flush=True)
            return

        # Modify the disk copy only after the local buffer is dirty.
        append_line("Local")
        wait_for("local edit on screen", lambda: "local" in screen_text("local"))
        external = saved.replace(b"Plan", b"External version")
        page.write_bytes(external)
        key("Super_L+s")
        wait_for("newer file warning", conflict_visible, 60)
        if page.read_bytes() != external:
            raise RuntimeError("The editor overwrote the external version")
        print("PASS conflict warning and unchanged external bytes", flush=True)
    finally:
        if process.poll() is None:
            os.killpg(process.pid, signal.SIGKILL)
            process.wait()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("perry", type=Path)
    parser.add_argument("app", type=Path)
    parser.add_argument("--screenshots", type=Path)
    parser.add_argument("--reload", action="store_true", help="check in-place and atomic external saves")
    args = parser.parse_args()
    if args.screenshots:
        args.screenshots.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as directory:
        check_editor(args.perry.resolve(), args.app.resolve(), Path(directory), args.screenshots, args.reload)

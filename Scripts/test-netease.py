#!/usr/bin/env python3
"""Check NetEase Cloud Music 3.1.14 graphics startup on an isolated X11 display.

    xvfb-run -a -s "-screen 0 1100x720x24" python3 Scripts/test-netease.py \
        .build/debug/perry /path/to/NeteaseMusic.app --screenshot alert.png

Requires bubblewrap, xdotool, xwininfo, ImageMagick and X11 Chinese bitmap fonts.
This tests the helper while the verification alert is open, before playback.
"""

import argparse
import os
from pathlib import Path
import subprocess
import tempfile
import time


def check(args, work):
    (work / "home").mkdir(mode=0o700)
    env = dict(os.environ, HOME="/tmp/home", PERRY_CONTAINER="/tmp/home", TMPDIR="/tmp",
               XDG_RUNTIME_DIR="/tmp/home", PERRY_OS_VERSION="14.5", PERRY_APPKIT_TRACE="1",
               PERRY_URL_BLOCK_WRITES="https://,http://", SDL_VIDEO_DRIVER="x11", SDL_RENDER_DRIVER="software")
    mounts = ["--bind", work, "/tmp", "--ro-bind", "/tmp/.X11-unix", "/tmp/.X11-unix"]
    if env.get("XAUTHORITY"):
        mounts.extend(["--ro-bind", env["XAUTHORITY"], "/tmp/Xauthority"])
        env["XAUTHORITY"] = "/tmp/Xauthority"
    command = ["bwrap", "--die-with-parent", "--unshare-net", "--unshare-pid", "--ro-bind", "/", "/",
               "--proc", "/proc", "--dev", "/dev", *mounts, args.perry.resolve(),
               args.app.resolve() / "Contents/MacOS/NeteaseMusic"]

    def windows():
        # SDL's dialog has no WM_CLASS and can be missed by xdotool search.
        tree = subprocess.check_output(["xwininfo", "-root", "-tree"], text=True, timeout=5)
        alert = surface = None
        for line in tree.splitlines():
            if '"NetEaseMusic"' in line:
                alert = line.split()[0]
            if '"com.netease.163music.helper"' in line:
                surface = line.split()[0]
        return alert, surface

    log = work / "startup.log"
    with log.open("w") as output, subprocess.Popen(command, env=env, stdout=output, stderr=output) as process:
        try:
            deadline = time.monotonic() + 60
            while time.monotonic() < deadline:
                trace = log.read_text(errors="replace")
                if process.poll() is not None or "Exiting GPU process" in trace:
                    raise RuntimeError("Startup failed:\n" + trace[-1200:])
                if "客户端验证不通过" in trace and "OpenGL: context" in trace:
                    alert, surface = windows()
                    if alert and surface:
                        break
                time.sleep(0.5)
            else:
                raise TimeoutError("Expected an OpenGL helper window and the verification alert")

            time.sleep(5)
            if windows() != (alert, surface) or "Exiting GPU process" in log.read_text(errors="replace"):
                raise RuntimeError("Graphics helper did not survive startup")
            if args.screenshot:
                subprocess.run(["import", "-window", "root", args.screenshot], check=True, timeout=10)
            subprocess.run(["xdotool", "windowfocus", alert, "key", "Return"], check=True, timeout=5)
            if process.wait(timeout=15) != 0:
                raise RuntimeError("Unexpected exit after dismissing verification alert")
            print("PASS OpenGL helper window and clean exit after verification failure")
        finally:
            if process.poll() is None:
                process.kill()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("perry", type=Path)
    parser.add_argument("app", type=Path)
    parser.add_argument("--screenshot", type=Path)
    with tempfile.TemporaryDirectory() as directory:
        check(parser.parse_args(), Path(directory))

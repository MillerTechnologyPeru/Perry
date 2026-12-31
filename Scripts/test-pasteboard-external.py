#!/usr/bin/env python3
"""Run the Intel pasteboard_external fixture against a second X11 client.

Requires xvfb-run, xauth and Python tkinter.
    python3 Scripts/test-pasteboard-external.py .build/debug/perry /path/to/pasteboard_external
"""

import os
import select
import subprocess
import sys
import time
import tkinter


def check(perry, fixture):
    owner = tkinter.Tk()
    owner.withdraw()
    env = dict(os.environ, SDL_VIDEO_DRIVER="x11")
    with subprocess.Popen([perry, fixture], env=env, stdin=subprocess.PIPE, stdout=subprocess.PIPE) as child:
        try:
            if not select.select([child.stdout], [], [], 10)[0] or child.stdout.readline() != b"ready\n":
                raise RuntimeError("Fixture did not prepare the original pasteboard")
            owner.clipboard_clear()
            owner.clipboard_append("Tokyo 東京")
            owner.update()
            child.stdin.write(b"\n")
            child.stdin.flush()
            # X11 requests data from its owner while the fixture reads it.
            deadline = time.monotonic() + 10
            while child.poll() is None:
                if time.monotonic() >= deadline:
                    raise TimeoutError("Fixture did not finish reading the clipboard")
                owner.update()
                time.sleep(0.01)
            if child.returncode:
                raise SystemExit(child.returncode)
            print("PASS external text replaced stale formats and left the named pasteboard intact")
        finally:
            if child.poll() is None:
                child.kill()
            owner.destroy()


if __name__ == "__main__":
    if len(sys.argv) == 3:
        os.execvp("xvfb-run", ["xvfb-run", "-a", sys.executable, __file__, "--private", *sys.argv[1:]])
    if len(sys.argv) != 4 or sys.argv[1] != "--private":
        raise SystemExit(__doc__)
    check(*sys.argv[2:])

#!/usr/bin/env python3
"""Open Telegram 13.5.0's proxy editor offline on Linux.

python3 Scripts/test-telegram.py .build/debug/perry /path/to/Telegram.app [--secure-draft]
Requires the Intel macOS Swift runtime, bubblewrap, dbus-run-session, xvfb-run,
xauth, xfwm4, xwininfo, xdotool, ImageMagick and Tesseract with English data.
"""
import os
import re
import subprocess
import sys
import tempfile
import time
from pathlib import Path


def wait_for(process, label, check):
    deadline = time.monotonic() + 60
    while time.monotonic() < deadline:
        if process.poll() is not None:
            raise RuntimeError(f"Telegram exited with {process.returncode} waiting for {label}")
        result = check()
        if result:
            return result
        time.sleep(1)
    raise RuntimeError(f"Timed out waiting for {label}")


def window():
    # A transient window can disappear while xwininfo traverses the tree.
    result = subprocess.run(["xwininfo", "-root", "-tree"], text=True, capture_output=True, timeout=5)
    if result.returncode:
        if "Bad Window" in result.stderr or "Bad Drawable" in result.stderr:
            return None
        result.check_returncode()
    tree = result.stdout
    match = re.search(r'(0x[0-9a-f]+) "Telegram": .*380x550[+-]', tree)
    return match[1] if match else None


def password_dots(filename):
    # On the 380x550 login window, scroll to the end of the form first.
    # At the midline each bullet spans 3-4 dark pixels. Ignore the caret.
    pixels = subprocess.check_output(["convert", filename, "-crop", "110x32+46+356",
                                      "-depth", "8", "gray:-"], timeout=10)
    rows = (pixels[i:i + 110] for i in range(0, len(pixels), 110))
    return max(sum(3 <= len(run) <= 4 for run in re.findall(rb"[\x00-\x7f]+", row))
               for row in rows)


def exercise(process, secure_draft):
    win = wait_for(process, "login window", window)

    def screen(name, *labels, dots=None, absent=(), credentials=False):
        filename = name + ".png"

        def visible():
            subprocess.run(["import", "-window", win, filename], check=True, timeout=10)
            source = filename
            if credentials:
                # Empty drafts have no share button and scroll less. OCR
                # the faint placeholders separately from the header.
                source = "placeholders.png"
                subprocess.run(["convert", filename, "-crop", "300x90+40+405", "+repage",
                                "-resize", "200%", "-auto-level", source], check=True, timeout=10)
            text = subprocess.check_output(["tesseract", source, "stdout", "--psm", "6"],
                                           text=True, timeout=10)
            if any(label.lower() in text.lower() for label in absent):
                return False
            if dots is not None and password_dots(filename) != dots:
                return False
            return all(label.lower() in text.lower() for label in labels)

        wait_for(process, name, visible)
        print("PASS", name, flush=True)

    def click(x, y):
        subprocess.run(["xdotool", "windowfocus", win, "mousemove", "--window", win,
                        str(x), str(y), "click", "1"], check=True, timeout=5)

    screen("login", "phone number")
    click(173, 466)
    screen("phone", "Log in by QR Code")
    time.sleep(3)
    click(352, 54)
    screen("settings", "Proxy Settings", "Add Proxy")
    click(108, 217)
    screen("socks", "SOCKS", "MTPROTO", "WEB", "Done", "Username")
    # The label can appear before the server field takes focus.
    time.sleep(3)
    subprocess.run(["xdotool", "type", "--delay", "180", "example.invalid"], check=True, timeout=10)
    screen("server", "example.invalid")
    if secure_draft:
        def scroll_down():
            subprocess.run(["xdotool", "mousemove", "--window", win, "26", "425",
                            "click", "--repeat", "6", "--delay", "160", "5"], check=True, timeout=5)

        def keys(*names):
            subprocess.run(["xdotool", "key", "--delay", "180", *names], check=True, timeout=10)

        keys("Tab", *"8080", "Tab", *"demo")
        screen("username", "8080", "demo")
        keys("Tab", *"abcdef")
        scroll_down()
        screen("masked", "Share proxy link", "demo", dots=6)
        keys("BackSpace", "BackSpace")
        screen("shorter", "Share proxy link", "demo", dots=4)
        click(47, 99)
        screen("cancel", "Proxy Settings", "Add Proxy")
        click(108, 217)
        screen("reopen", "MTPROTO", "Port", "Username", absent=("example.invalid", "8080", "demo"))
        scroll_down()
        screen("empty", "Password", "Username", credentials=True)
        return

    subprocess.run(["xdotool", "key", "--delay", "200", "Super_L+a", "BackSpace"], check=True, timeout=5)
    click(76, 184)
    # The title can still say SOCKS5. Check the fields that actually changed.
    screen("mtproto", "MTPROTO", "Secret", "sponsored")
    click(47, 99)
    screen("back", "Proxy Settings", "Add Proxy")


def run(perry, app, secure_draft):
    Path("home").mkdir()
    Path("runtime").mkdir(mode=0o700)
    os.environ.update(HOME="/tmp/home", PERRY_CONTAINER="/tmp/home", XDG_RUNTIME_DIR="/tmp/runtime",
                      XDG_CONFIG_HOME="/tmp/home/.config", SDL_VIDEO_DRIVER="x11",
                      SDL_RENDER_DRIVER="software", PERRY_OS_VERSION="14.5", LANGUAGE="en",
                      LC_ALL="C.UTF-8", OMP_THREAD_LIMIT="1", PERRY_URL_BLOCK_WRITES="https://,http://")
    with open("telegram.log", "w") as log:
        manager = subprocess.Popen(["xfwm4", "--compositor=off"], stdout=log, stderr=log)
        try:
            time.sleep(1)
            process = subprocess.Popen([perry, app], stdout=log, stderr=log)
            try:
                exercise(process, secure_draft)
            finally:
                process.terminate()
                try:
                    process.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    process.kill()
                    process.wait()
        finally:
            manager.terminate()
            manager.wait(timeout=5)


if __name__ == "__main__":
    secure_draft = sys.argv[-1] == "--secure-draft"
    if secure_draft:
        sys.argv.pop()
    if len(sys.argv) == 3:
        work = tempfile.mkdtemp(prefix="telegram-")
        print(work, flush=True)
        perry = Path(sys.argv[1]).resolve()
        app = Path(sys.argv[2]).resolve()
        subprocess.run(["bwrap", "--die-with-parent", "--unshare-net", "--unshare-pid",
                        "--ro-bind", "/", "/", "--proc", "/proc", "--dev", "/dev",
                        "--bind", work, "/tmp", "--setenv", "HOME", "/tmp", "--unsetenv", "DISPLAY",
                        "--chdir", "/tmp", "--setenv", "TMPDIR", "/tmp",
                        "--ro-bind", str(Path(__file__).resolve()), "/tmp/test.py",
                        "--ro-bind", str(app), "/tmp/Telegram.app",
                        "dbus-run-session", "--", "xvfb-run", "-a", "-s",
                        "-screen 0 800x700x24 -nolisten tcp", sys.executable, "/tmp/test.py",
                        "--run", str(perry), "/tmp/Telegram.app/Contents/MacOS/Telegram",
                        *(["--secure-draft"] if secure_draft else [])],
                       check=True, timeout=420 if secure_draft else 300)
    elif len(sys.argv) == 4 and sys.argv[1] == "--run":
        run(*sys.argv[2:], secure_draft=secure_draft)
    else:
        sys.exit(__doc__)

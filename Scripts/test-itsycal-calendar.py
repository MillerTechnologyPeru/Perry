#!/usr/bin/env python3
"""Exercise Itsycal 0.15.15 on Linux with a fresh offline local calendar.

python3 Scripts/test-itsycal-calendar.py .build/debug/perry /path/to/Itsycal.app
Requires bubblewrap, xvfb-run, xauth, dbus-run-session, gdbus, xwininfo,
xdotool and ImageMagick. Logs and screenshots remain in the printed directory.
"""
import json
import os
import plistlib
import re
import subprocess
import sys
import tempfile
import time
from contextlib import contextmanager
from datetime import datetime, timedelta
from pathlib import Path


def wait_for(description, check):
    deadline = time.monotonic() + 45
    while time.monotonic() < deadline:
        result = check()
        if result:
            return result
        time.sleep(0.3)
    subprocess.run(["xwininfo", "-root", "-tree"], timeout=5)
    raise RuntimeError(f"Timed out waiting for {description}")


def window(size):
    tree = subprocess.check_output(["xwininfo", "-root", "-tree"], text=True, timeout=5)
    match = re.search(r"^\s*(0x[\da-f]+) .*?\s" + size + r"[+-]", tree, re.M)
    return match[1] if match else None


def activate():
    names = subprocess.check_output(["gdbus", "call", "--session", "--dest", "org.freedesktop.DBus",
        "--object-path", "/org/freedesktop/DBus", "--method", "org.freedesktop.DBus.ListNames"], text=True)
    for name in re.findall(r":1\.\d+", names):
        if subprocess.run(["gdbus", "call", "--session", "--dest", name,
                "--object-path", "/StatusNotifierItem", "--method", "org.kde.StatusNotifierItem.Activate",
                "1500", "0"], capture_output=True, timeout=5).returncode == 0:
            return True
    return False


def click(win, x, y):
    subprocess.run(["xdotool", "mousemove", "--window", win, str(x), str(y), "click", "1"], check=True)


def capture(name):
    time.sleep(2)
    subprocess.run(["import", "-window", "root", "-crop", "1050x510+550+0",
                    "+repage", f"{name}.png"], check=True, timeout=10)


@contextmanager
def calendar(perry, app, stage):
    with open(f"{stage}.log", "w") as log:
        process = subprocess.Popen([perry, app], stdout=log, stderr=log)
        try:
            wait_for("status item", activate)
            main = wait_for("calendar", lambda: window("179x[0-9]+"))
            time.sleep(2)
            yield main
        finally:
            process.terminate()
            try:
                process.wait(timeout=5)
            except subprocess.TimeoutExpired:
                process.kill()
                process.wait()


def exercise(perry, app):
    home = Path.cwd() / "home"
    preferences = home / "Library/Preferences"
    preferences.mkdir(parents=True)
    events = Path.cwd() / "events"
    events.mkdir()
    store = events / "perry-events-v1.json"
    settings = dict(PinItsycal=True, SelectedCalendars=["perry.local.events"],
                    SUEnableAutomaticChecks=False, SUHasLaunchedBefore=True)
    (preferences / "com.mowglii.ItsycalApp.plist").write_bytes(plistlib.dumps(settings, fmt=plistlib.FMT_BINARY))
    os.environ.pop("PERRY_EVENTKIT_ICS", None)
    os.environ.update(HOME=str(home), PERRY_CONTAINER=str(home), PERRY_EVENTKIT_LOCAL_DIR=str(events),
                      SDL_VIDEO_DRIVER="x11", SDL_RENDER_DRIVER="software", PERRY_OS_VERSION="14.5",
                      LC_ALL="C.UTF-8", LANGUAGE="en", TZ="America/New_York")
    time.tzset()
    today = datetime.now().date()
    with calendar(perry, app, "create") as main:
        click(main, 19, 230)
        editor = wait_for("editor", lambda: window("[0-9]+x376"))
        time.sleep(1)
        click(editor, 63, 43)
        subprocess.run(["xdotool", "type", "--delay", "100", "Break"], check=True)
        click(editor, 134, 101)
        wait_for("all-day editor", lambda: window("350x376"))
        capture("editor")
        click(editor, 265, 332)
        wait_for("saved event", lambda: store.exists() and store.stat().st_size > 2)
        saved = store.read_bytes()
        event, = json.loads(saved)
        start = datetime.fromtimestamp(event["start"])
        midnight = datetime.combine(today, datetime.min.time())
        if (event["title"] != "Break" or not event["allDay"] or start != midnight or
                datetime.fromtimestamp(event["end"]) != midnight + timedelta(days=1)):
            raise RuntimeError(f"Unexpected event {event}")
        wait_for("saved agenda", lambda: window("179x294"))
        capture("saved")
        print("PASS all-day save", flush=True)

    with calendar(perry, app, "restart") as main:
        wait_for("reloaded agenda", lambda: window("179x294"))
        capture("reopened")
        click(main, 44, 273)
        detail = wait_for("event popover", lambda: window("330x[0-9]+"))
        capture("details")
        for cancel in (True, False):
            click(detail, 290, 28)
            dialog = wait_for("confirmation", lambda: window("364x[0-9]+"))
            capture("cancel" if cancel else "confirm")
            click(dialog, 268 if cancel else 95, 172)
            wait_for("dialog dismissal", lambda: not window("364x[0-9]+"))
            if cancel and store.read_bytes() != saved:
                raise RuntimeError("Cancel changed the event file")
        wait_for("empty calendar", lambda: json.loads(store.read_bytes()) == [])
        wait_for("collapsed agenda", lambda: window("179x253"))
        capture("deleted")
        print("PASS reload, cancel and delete", flush=True)

    with calendar(perry, app, "verify"):
        wait_for("empty agenda after restart", lambda: window("179x253"))
        capture("empty")
        if json.loads(store.read_bytes()) or not window("179x253"):
            raise RuntimeError("Deleted event returned after restart")
        print("PASS deletion persisted", flush=True)


if __name__ == "__main__":
    if len(sys.argv) == 3:
        work = tempfile.mkdtemp(prefix="itsycal-")
        print(work, flush=True)
        # Present the bundle under /Applications, as required by Itsycal.
        # Keep the guest profile, X socket and session bus in a fresh /tmp.
        mounts = []
        for entry in Path("/").iterdir():
            if entry.name in {"proc", "dev", "tmp", "Applications"}:
                continue
            if entry.is_symlink():
                mounts.extend(["--symlink", os.readlink(entry), str(entry)])
            elif entry.is_dir():
                mounts.extend(["--ro-bind", str(entry), str(entry)])
        script = Path(__file__).resolve()
        perry = Path(sys.argv[1]).resolve()
        for path in {script, perry}:
            if path.is_relative_to("/tmp"):
                directory = Path("/tmp") / path.parts[2]
                mounts.extend(["--ro-bind", str(directory), str(directory)])
        subprocess.run(["bwrap", "--die-with-parent", "--unshare-net", "--unshare-pid",
            "--proc", "/proc", "--dev", "/dev",
            "--bind", work, "/tmp", *mounts,
            "--ro-bind", os.path.realpath(sys.argv[2]), "/Applications/Itsycal.app",
            "--chdir", "/tmp", "--setenv", "TMPDIR", "/tmp",
            "dbus-run-session", "--", "xvfb-run", "-a", "-s", "-screen 0 1600x900x24 -nolisten tcp",
            sys.executable, str(script), "--run", str(perry), "/Applications/Itsycal.app"],
            check=True, timeout=240)
    elif len(sys.argv) == 4 and sys.argv[1] == "--run":
        exercise(*sys.argv[2:])
    else:
        sys.exit(__doc__)

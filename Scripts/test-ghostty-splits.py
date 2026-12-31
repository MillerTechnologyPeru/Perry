#!/usr/bin/env python3
"""Test Ghostty 1.4.0 splits and clipboard on a private X11 display with the flat Intel Swift runtime.

    xvfb-run -a -s "-screen 0 1280x900x24" python3 Scripts/test-ghostty-splits.py \
        .build/debug/perry /path/to/Ghostty.app --screenshots /path/to/captures

Requires bubblewrap, xdotool, Bash, stty and ImageMagick. Uses the default
800x626 window with Perry's in-window menu. Pass --command to send actual
Command shortcuts via Super instead of relying on Control-to-Command mapping.
Use --clipboard with Python tkinter on a disposable display to test UTF-8 transfer between panes.
"""

import argparse
import os
from pathlib import Path
import subprocess
import tempfile
import time
from typing import NamedTuple


class Terminal(NamedTuple):
    pid: int
    rows: int
    columns: int


def exercise(process, work, screenshots, nested, direct_zoom, command, clipboard):
    modifier = "Super_L" if command else "ctrl"

    def wait_for(name, read):
        deadline = time.monotonic() + 40
        while time.monotonic() < deadline:
            if process.poll() is not None:
                raise RuntimeError(f"Ghostty exited while waiting for {name}")
            result = read()
            if result:
                return result
            time.sleep(0.25)
        raise TimeoutError(name)

    def find_window():
        result = subprocess.run(["xdotool", "search", "--onlyvisible", "--class", r"^com\.mitchellh\.ghostty$"],
                                text=True, capture_output=True, timeout=5)
        return result.stdout.strip().splitlines()[0] if result.stdout.strip() else None

    window = wait_for("terminal window", find_window)

    def mouse(*args):
        subprocess.run(["xdotool", *map(str, args)], check=True, timeout=10)

    def enter(text):
        mouse("windowfocus", window)
        mouse("type", "--delay", 50, text)
        mouse("key", "Return")

    def measure(label, x, y):
        mouse("mousemove", "--window", window, x, y, "click", 1)
        time.sleep(0.4)
        enter(". /tmp/probe " + label)
        path = work / label
        values = wait_for(label, lambda: path.read_text().split() if path.exists() else None)
        pid, rows, cols = map(int, values)
        print(f"{label}: shell {pid}, {rows} rows, {cols} columns", flush=True)
        return Terminal(pid, rows, cols)

    def capture(name):
        if screenshots:
            time.sleep(1)
            subprocess.run(["import", "-window", window, screenshots / (name + ".png")], check=True, timeout=10)

    def drag(start, end):
        mouse("mousemove", "--window", window, *start, "mousedown", 1)
        try:
            for step in range(1, 7):
                time.sleep(0.2)
                point = [a + (b - a) * step // 6 for a, b in zip(start, end)]
                mouse("mousemove", "--window", window, *point)
        finally:
            mouse("mouseup", 1)
        time.sleep(1)

    time.sleep(3)
    geometry = subprocess.check_output(["xdotool", "getwindowgeometry", "--shell", window], text=True)
    if not {"WIDTH=800", "HEIGHT=626"}.issubset(geometry.splitlines()):
        raise RuntimeError(f"Unexpected initial geometry: {geometry}")
    initial = measure("original", 150, 160)
    if clipboard:
        import tkinter as tk

        mouse("key", f"{modifier}+d")
        time.sleep(4)
        right = measure("right", 690, 535)
        left = measure("left", 150, 160)
        if left.pid != initial.pid or right.pid == left.pid:
            raise RuntimeError("Expected two independent shells")

        client = tk.Tk()
        client.withdraw()
        sample = "Café 42"

        def paste(label, pane):
            enter(f'read -r value; echo "$$ $value" > /tmp/{label}')
            time.sleep(2)
            mouse("key", f"{modifier}+v")
            # Tk must serve the terminal's X11 selection requests.
            deadline = time.monotonic() + 3
            while time.monotonic() < deadline:
                client.update()
                time.sleep(0.02)
            mouse("key", "Return")
            path = work / label
            actual = wait_for(label, lambda: path.read_bytes() if path.exists() else None)
            if actual != f"{pane.pid} {sample}\n".encode():
                raise RuntimeError(f"Unexpected paste into {label}: {actual!r}")
            enter('clear; echo "$value"')
            time.sleep(3)

        def copy(expected):
            mouse("key", f"{modifier}+c")

            def transferred():
                client.update()
                try:
                    return client.clipboard_get(type="UTF8_STRING") == expected
                except tk.TclError:
                    return False

            wait_for(f"external clipboard to contain {expected!r}", transferred)

        try:
            client.clipboard_clear()
            client.clipboard_append(sample)
            client.update()
            paste("from-x11", left)
            mouse("key", f"{modifier}+a")
            time.sleep(1)
            capture("selected")
            copy(sample + "\n>")
            print("PASS keyboard paste and copy with external X11 client", flush=True)

            # Select just the seven cells on the first line, excluding the prompt.
            drag((2, 36), (55, 36))
            capture("cells")
            copy(sample)
            mouse("mousemove", "--window", window, 690, 535, "click", 1)
            time.sleep(0.5)
            paste("from-left", right)
            capture("transferred")
            print("PASS UTF-8 mouse selection pasted into independent shell")
        finally:
            client.destroy()
        return

    if nested:
        def shortcut(keys):
            mouse("key", keys)
            time.sleep(3)

        shortcut(f"{modifier}+d")
        right = measure("side", 690, 535)
        shortcut(f"{modifier}+shift+d")
        top = measure("upper", 690, 160)
        bottom = measure("lower", 690, 535)
        left = measure("tall", 150, 160)
        if nested == "lower":
            if measure("selected", 690, 535) != bottom:
                raise RuntimeError("Could not select the lower shell")
        capture("nested")
        zoom_key = "F6" if direct_zoom and not command else f"{modifier}+shift+Return"
        shortcut(zoom_key)
        zoom = measure("zoomed", 690, 535)
        if screenshots:
            time.sleep(3)
        capture("zoom")
        shortcut(zoom_key)
        if (left.pid != initial.pid or top.pid != right.pid or
                len({left.pid, top.pid, bottom.pid}) != 3 or
                left.rows != initial.rows or left.columns >= initial.columns or
                top.columns != right.columns or bottom.columns != right.columns or
                max(top.rows, bottom.rows) >= right.rows):
            raise RuntimeError("Expected a full-height left shell and two stacked right shells")
        target = left if nested == "left" else bottom
        if zoom != Terminal(target.pid, initial.rows, initial.columns):
            raise RuntimeError(f"Expected {nested} shell {target.pid} in the original grid, got {zoom}")
        for name, x, y, expected in [
            ("left-back", 150, 160, left),
            ("top-back", 690, 160, top),
            ("bottom-back", 690, 535, bottom),
        ]:
            if measure(name, x, y) != expected:
                raise RuntimeError(f"{name} changed shell or size after zoom")
        capture("unzoom")
        enter("exit")
        time.sleep(3)
        if measure("side-back", 690, 535) != right:
            raise RuntimeError("Closing the lower shell did not restore the right shell")
        enter("exit")
        time.sleep(3)
        if measure("original-back", 150, 160) != initial:
            raise RuntimeError("Closing the right shell did not restore the original")
        if screenshots:
            time.sleep(5)
        capture("restored")
        print("PASS nested split, zoom and shell restoration")
        return

    for shortcut, first, second, start, end in [
        (f"{modifier}+d", "left", "right", (399, 300), (558, 300)),
        (f"{modifier}+shift+d", "top", "bottom", (350, 325), (350, 435)),
    ]:
        mouse("key", shortcut)
        time.sleep(4)
        before = measure(first, 150, 160)
        neighbor = measure(second, 690, 535)
        if before.pid != initial.pid or neighbor.pid == before.pid:
            raise RuntimeError(f"{shortcut} did not create an independent shell")
        capture(first + "-before")
        drag(start, end)
        after = measure(first + "-after", 150, 160)
        other = measure(second + "-after", 690, 535)
        capture(first + "-after")
        if (after.pid, other.pid) != (before.pid, neighbor.pid):
            raise RuntimeError("The drag changed the shell in a pane")
        if start[0] != end[0]:
            resized = after.columns > before.columns and other.columns < neighbor.columns
            unchanged = (after.rows, other.rows) == (before.rows, neighbor.rows)
        else:
            resized = after.rows > before.rows and other.rows < neighbor.rows
            unchanged = (after.columns, other.columns) == (before.columns, neighbor.columns)
        if not (resized and unchanged):
            raise RuntimeError(f"Unexpected resize of {first} and {second}")
        enter("exit")
        time.sleep(3)
        if measure(first + "-restored", 150, 160) != initial:
            raise RuntimeError("Original shell or size did not survive closing the split")
    # The shell writes its result before the compositor paints the final line.
    if screenshots:
        time.sleep(5)
    capture("restored")
    print("PASS both dividers, shell identity and size restoration")


def run(args, work):
    # Source the probe in each interactive shell so $$ identifies the live session.
    (work / "probe").write_text("""PS1='> '
clear
echo "$$ $(stty size)" > "/tmp/$1.tmp"
mv "/tmp/$1.tmp" "/tmp/$1"
echo "$1 shell $(cat /tmp/$1)"
""")
    (work / "home").mkdir(mode=0o700)
    if args.direct_zoom:
        # Keep the binding in the disposable home. Ghostty handles a
        # performable binding on the surface instead of invoking its menu.
        config = work / "home/.config/ghostty/config"
        config.parent.mkdir(parents=True)
        binding = "super+shift+enter" if args.command else "f6"
        config.write_text(f"keybind = performable:{binding}=toggle_split_zoom\n")
    env = dict(os.environ, HOME="/tmp/home", PERRY_CONTAINER="/tmp/home", TMPDIR="/tmp",
               XDG_RUNTIME_DIR="/tmp/home", XDG_CONFIG_HOME="/tmp/home/.config", SHELL="/bin/bash",
               PERRY_URL_BLOCK_WRITES="https://,http://", SDL_VIDEO_DRIVER="x11", SDL_RENDER_DRIVER="software",
               LC_ALL="C.UTF-8", LANGUAGE="en")
    mounts = ["--bind", work, "/tmp", "--ro-bind", "/tmp/.X11-unix", "/tmp/.X11-unix"]
    if env.get("XAUTHORITY"):
        mounts.extend(["--ro-bind", env["XAUTHORITY"], "/tmp/Xauthority"])
        env["XAUTHORITY"] = "/tmp/Xauthority"
    command = ["bwrap", "--die-with-parent", "--unshare-net", "--unshare-pid", "--ro-bind", "/", "/",
               "--proc", "/proc", "--dev", "/dev", *mounts, args.perry.resolve(),
               args.app.resolve() / "Contents/MacOS/ghostty"]
    with subprocess.Popen(command, env=env) as process:
        try:
            exercise(process, work, args.screenshots, args.nested, args.direct_zoom, args.command, args.clipboard)
        finally:
            process.terminate()
            try:
                process.wait(timeout=5)
            except subprocess.TimeoutExpired:
                process.kill()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("perry", type=Path)
    parser.add_argument("app", type=Path)
    parser.add_argument("--screenshots", type=Path)
    parser.add_argument("--command", action="store_true",
                        help="Send Command via Super for split and zoom shortcuts")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--clipboard", action="store_true", help="Copy text between independent shells via X11")
    mode.add_argument("--nested", choices=("left", "lower"),
                      help="Zoom the specified pane in a three-pane layout and check restoration")
    parser.add_argument("--direct-zoom", action="store_true",
                        help="Bind zoom directly to the pane using F6 or, with --command, Command-Shift-Return")
    args = parser.parse_args()
    if args.direct_zoom and not args.nested:
        parser.error("--direct-zoom requires --nested left or --nested lower")
    if args.screenshots:
        args.screenshots.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as directory:
        run(args, Path(directory))

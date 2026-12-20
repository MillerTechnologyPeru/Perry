#!/usr/bin/env python3
"""Draws in BitPaint (Scripts/build-bitpaint.sh) and checks what is shown.

BitPaint draws from its GetNextEvent loop, with no update event or flush, and
follows its menus with FindWindow and MenuSelect. What is checked is what it
does on Mac OS X 10.3.

Runs the command given, which is to start BitPaint on $DISPLAY, on an Xvfb of
its own: in a container, share /tmp/.X11-unix with it and pass DISPLAY on.
Needs Xvfb, xwd, libX11 and libXtst. Screenshots, as xwd files, go in the
directory BITPAINT_SHOTS names.

usage: test-bitpaint.py command [argument ...]
"""
import ctypes
import os
import struct
import subprocess
import sys
import time

CELL = 20
COMMAND, RETURN, DOWN, UP = 0xFFEB, 0xFF0D, 0xFF54, 0xFF52


class Failure(Exception):
    pass


class Screen:
    """A picture of the display."""

    def __init__(self, display):
        data = subprocess.run(["xwd", "-root", "-silent", "-display", display], capture_output=True, check=True).stdout
        header = struct.unpack(">25I", data[:100])
        self.data, self.width, self.height, self.stride = data, header[4], header[5], header[12]
        self.size = header[11] // 8     # bytes a pixel, after the header and the colors
        self.pixels = data[header[0] + header[19] * 12:]

    def color(self, x, y):
        at = y * self.stride + x * self.size
        return self.pixels[at + 2], self.pixels[at + 1], self.pixels[at]


class Display:
    def __init__(self):
        read, write = os.pipe()
        self.server = subprocess.Popen(
            ["Xvfb", "-displayfd", str(write), "-screen", "0", "800x600x24", "-nolisten", "tcp", "-ac", "-extension", "MIT-SHM"],
            pass_fds=[write], stderr=subprocess.DEVNULL)
        os.close(write)
        with os.fdopen(read) as number:
            self.name = ":" + number.readline().strip()
        self.x11, self.xtst = ctypes.CDLL("libX11.so.6"), ctypes.CDLL("libXtst.so.6")
        self.x11.XOpenDisplay.restype = ctypes.c_void_p
        self.connection = ctypes.c_void_p(self.x11.XOpenDisplay(self.name.encode()))
        self.x11.XKeysymToKeycode.argtypes = [ctypes.c_void_p, ctypes.c_ulong]

    def settle(self):
        self.x11.XSync(self.connection, 0)
        time.sleep(0.06)    # longer than a frame, as a person takes

    def move(self, x, y):
        self.xtst.XTestFakeMotionEvent(self.connection, -1, int(x), int(y), 0)
        self.settle()

    def button(self, down):
        self.xtst.XTestFakeButtonEvent(self.connection, 1, down, 0)
        self.settle()

    def click(self, x, y):
        self.move(x, y)
        self.button(1)
        self.button(0)

    def key(self, *symbols):
        codes = [self.x11.XKeysymToKeycode(self.connection, symbol) for symbol in symbols]
        for code in codes:
            self.xtst.XTestFakeKeyEvent(self.connection, code, 1, 0)
            self.settle()
        for code in reversed(codes):
            self.xtst.XTestFakeKeyEvent(self.connection, code, 0, 0)
            self.settle()

    def windows(self):
        """The sizes and places of the windows on the display: (width, height, x, y)."""
        root = ctypes.c_ulong(self.x11.XDefaultRootWindow(self.connection))
        parent, children, count = ctypes.c_ulong(), ctypes.POINTER(ctypes.c_ulong)(), ctypes.c_uint()
        self.x11.XQueryTree(self.connection, root, ctypes.byref(ctypes.c_ulong()), ctypes.byref(parent),
                            ctypes.byref(children), ctypes.byref(count))
        found = []
        for index in range(count.value):
            window = children[index]
            x, y = ctypes.c_int(), ctypes.c_int()
            width, height, border, depth = (ctypes.c_uint() for _ in range(4))
            self.x11.XGetGeometry(self.connection, ctypes.c_ulong(window), ctypes.byref(ctypes.c_ulong()), ctypes.byref(x),
                                  ctypes.byref(y), ctypes.byref(width), ctypes.byref(height), ctypes.byref(border), ctypes.byref(depth))
            found.append((window, width.value, height.value, x.value, y.value))
        if count.value:
            self.x11.XFree(children)
        return found

    def focus(self, window):
        """Gives a window the keyboard, as a window manager would."""
        self.x11.XSetInputFocus(self.connection, ctypes.c_ulong(window), 1, ctypes.c_ulong(0))
        self.settle()


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    display = Display()
    shots = os.environ.get("BITPAINT_SHOTS")
    program = None
    number = 0

    def wait(what, check, seconds=10):
        """Waits for a check of the screen to hold, and says so."""
        nonlocal number
        end = time.monotonic() + seconds
        while True:
            screen = Screen(display.name)
            held = check(screen)
            if held or time.monotonic() > end or program.poll() is not None:
                break
            time.sleep(0.05)
        if shots:
            with open(os.path.join(shots, "%02d-%s.xwd" % (number, what.replace(" ", "-"))), "wb") as file:
                file.write(screen.data)
        number += 1
        if not held:
            raise Failure(what + (": BitPaint ended" if program.poll() is not None else ""))
        print("ok", what, flush=True)

    try:
        program = subprocess.Popen(sys.argv[1:], env=dict(os.environ, DISPLAY=display.name))
        # The window: its content, 320 by 320, below the menu bar it carries.
        place = []

        def opened(screen):
            for _, width, height, x, y in display.windows():
                if width == 320 and height >= 320:
                    place[:] = [x, y + height - 320, height - 320]
                    return screen.color(x + 160, place[1] + 160) == (255, 255, 255)
            return False

        wait("window", opened, 60)
        left, top, bar = place
        if not bar:
            raise Failure("no menu bar in the window")

        def cell(x, y):
            return left + x * CELL + CELL // 2, top + y * CELL + CELL // 2

        def shows(*black):
            expected = {(x, y): (0, 0, 0) if (x, y) in black else (255, 255, 255) for x in range(16) for y in range(16)}
            return lambda screen: all(screen.color(*cell(*at)) == color for at, color in expected.items())

        def title(x):
            return left + x, top - bar // 2

        drawn = []
        for at in [(2, 2), (13, 2), (2, 13)]:
            display.click(*cell(*at))
            drawn.append(at)
            wait("click", shows(*drawn))
        # BitPaint paints where the mouse is each time round its loop, which
        # redraws the window: each cell is waited for, as a slow machine may
        # go round less often than the mouse crosses a cell.
        line = []
        display.move(*cell(4, 7))
        display.button(1)
        for x in range(4, 11):
            display.move(*cell(x, 7))
            line.append((x, 7))
            wait("drag", shows(*drawn, *line))
        display.button(0)
        display.click(*cell(7, 7))
        line.remove((7, 7))
        wait("erase", shows(*drawn, *line))

        # The menus: BitPaint's, with About, then File, with Reset.
        def open_menu(x):
            before = Screen(display.name)
            display.click(*title(x))
            wait("menu", lambda screen: screen.color(left + x, top + 8) != before.color(left + x, top + 8)
                 or any(screen.color(left + at, top + 12) != before.color(left + at, top + 12) for at in range(4, 160)))

        open_menu(90)
        display.key(DOWN)
        display.key(RETURN)
        wait("Reset in the File menu", shows())
        display.click(*cell(5, 5))
        wait("click after a menu", shows((5, 5)))
        display.key(COMMAND, ord("r"))
        wait("Command-R", shows())

        def alert(screen):
            return [window for window, width, height, *_ in display.windows() if width != 320]

        open_menu(20)
        display.key(DOWN)
        display.key(RETURN)
        wait("About", alert)
        display.focus(alert(None)[0])
        display.key(RETURN)
        wait("About closed", lambda screen: not alert(screen))
        display.focus(display.windows()[0][0])

        # BitPaint takes its own Quit out of File, as the application menu
        # has one on Mac OS X. Perry shows that one last in File.
        open_menu(90)
        display.key(UP)
        display.key(RETURN)
        try:
            program.wait(10)    # main returns nothing, so its status says nothing
        except subprocess.TimeoutExpired:
            raise Failure("Quit") from None
        print("ok Quit")
    except Failure as failure:
        sys.exit("FAILED " + str(failure))
    finally:
        if program and program.poll() is None:
            program.terminate()
            program.wait()
        display.server.terminate()
        display.server.wait()


main()

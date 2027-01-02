#!/bin/bash
# Exercise the original BitPaint's Carbon drawing, menus, and event loop.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
perry="$root/.build/i386/bin/perry32"
app="$root/.build/bitpaint-fixture/BitPaint.app/Contents/MacOS/BitPaint"
sysroot="$root/.toolchains/i386-sdk/sysroot/usr/lib"

for path in "$perry" "$app"; do
    test -x "$path" || { echo "Missing executable: $path" >&2; exit 1; }
done
test -f "$root/.build/i386/bin/libPerryCarbon.so"
for tool in Xvfb xdotool xwd python3; do command -v "$tool" >/dev/null; done

work=$(mktemp -d)
server=
application=
cleanup() {
    status=$?
    if [ "$status" -ne 0 ]; then
        cat "$work/perry.log" "$work/xvfb.log" >&2
    fi
    if [ -n "$application" ]; then kill "$application" 2>/dev/null || true; fi
    if [ -n "$server" ]; then kill "$server" 2>/dev/null || true; fi
    rm -rf "$work"
}
trap cleanup EXIT
# A command that fails without a message of its own still says where.
trap 'echo "run-bitpaint-fixture.sh: line $LINENO failed" >&2' ERR
Xvfb -displayfd 3 -screen 0 1024x768x24 -nolisten tcp -ac 3>"$work/display" >"$work/xvfb.log" 2>&1 &
server=$!
for attempt in {1..100}; do
    if [ -s "$work/display" ]; then break; fi
    kill -0 "$server"
    sleep 0.1
done
test -s "$work/display"
export DISPLAY=":$(cat "$work/display")"
LD_LIBRARY_PATH="$sysroot/swift/linux:$sysroot/i386-linux-gnu:$sysroot/i386-linux-gnu/pulseaudio" \
    SDL_VIDEODRIVER=x11 "$perry" "$app" >"$work/perry.log" 2>&1 &
application=$!

window=
for attempt in {1..200}; do
    kill -0 "$application" || { echo "BitPaint exited before opening its window" >&2; exit 1; }
    window=$(xdotool search --onlyvisible --name '^BitPaint$' 2>/dev/null | head -1) || true
    if [ -n "$window" ]; then break; fi
    sleep 0.1
done
test -n "$window" || { echo "BitPaint window did not appear" >&2; exit 1; }
xdotool windowfocus --sync "$window"
# The pointer's place in the window, which is in a cell of the canvas.
spot=70
xdotool mousemove --window "$window" "$spot" "$spot"
snapshot() { xwd -silent -id "$window" -out "$1"; }
# The color a snapshot has under the pointer, as hexadecimal blue, green and
# red: ffffff in the empty canvas, and 000000 in a painted cell.
pointer_color() {
    python3 -I - "$1" "$spot" <<'PY'
import struct
import sys
data = open(sys.argv[1], "rb").read()
spot = int(sys.argv[2])
header = struct.unpack(">25I", data[:100])
# The pixels follow the header and the colors, a row after another.
at = header[0] + header[19] * 12 + spot * header[12] + spot * header[11] // 8
print(data[at:at + 3].hex())
PY
}
# Where two snapshots differ: how many pixels, and the rectangle around them
# in the window.
difference() {
    python3 -I - "$1" "$2" <<'PY'
import struct
import sys
images = []
for path in sys.argv[1:3]:
    data = open(path, "rb").read()
    header = struct.unpack(">25I", data[:100])
    width, height, depth, row = header[4], header[5], header[11] // 8, header[12]
    images.append((width, height, depth, row, data[header[0] + header[19] * 12:]))
(width, height, depth, row, before), after = images[0], images[1]
if (width, height, depth, row) != after[:4]:
    print("the window went from %dx%d to %dx%d" % (width, height, after[0], after[1]))
    sys.exit()
after = after[4]
count, left, top, right, bottom = 0, width, height, -1, -1
for y in range(height):
    start = y * row
    if before[start:start + row] == after[start:start + row]:
        continue
    for x in range(width):
        at = start + x * depth
        if before[at:at + depth] != after[at:at + depth]:
            count += 1
            left, right = min(left, x), max(right, x)
            top, bottom = min(top, y), max(bottom, y)
print("%d pixels differ, from (%d, %d) to (%d, %d)" % (count, left, top, right, bottom))
PY
}
# The window is on the display before BitPaint has drawn in it, and stays as
# it is until then. Wait for the first drawing pass, which leaves the canvas
# white under the pointer, before capturing the initial canvas.
snapshot "$work/before.xwd"
for attempt in {1..50}; do
    sleep 0.2
    snapshot "$work/current.xwd"
    if cmp -s "$work/before.xwd" "$work/current.xwd" && [ "$(pointer_color "$work/current.xwd")" = ffffff ]; then break; fi
    mv "$work/current.xwd" "$work/before.xwd"
done
test -f "$work/current.xwd" || {
    echo "Canvas did not stabilize: $(pointer_color "$work/before.xwd") under the pointer" >&2
    exit 1
}

xdotool mousedown 1
sleep 0.3
xdotool mouseup 1
for attempt in {1..100}; do
    snapshot "$work/painted.xwd"
    if ! cmp -s "$work/before.xwd" "$work/painted.xwd"; then break; fi
    sleep 0.1
done
if cmp -s "$work/before.xwd" "$work/painted.xwd"; then
    echo "Drawing did not change the canvas" >&2
    exit 1
fi
xdotool key --clearmodifiers Super_L+r
for attempt in {1..100}; do
    snapshot "$work/reset.xwd"
    if cmp -s "$work/before.xwd" "$work/reset.xwd"; then break; fi
    sleep 0.1
done
cmp -s "$work/before.xwd" "$work/reset.xwd" || {
    echo "Reset did not restore the canvas: $(pointer_color "$work/reset.xwd") under the pointer," \
        "$(pointer_color "$work/painted.xwd") once painted;" \
        "$(difference "$work/before.xwd" "$work/reset.xwd")" >&2
    exit 1
}

xdotool key --clearmodifiers Super_L+q
for attempt in {1..100}; do
    if ! kill -0 "$application" 2>/dev/null; then break; fi
    sleep 0.1
done
if kill -0 "$application" 2>/dev/null; then
    echo "BitPaint did not quit" >&2
    exit 1
fi
# BitPaint has a historical void main, so the status it ends with is whatever
# was left in the return register: any value from 0 to 255. After the complete
# window, drawing, reset and quit sequence, only a signal is an error, which
# the shell reports as 128 plus the signal's number, from 1 to 64.
status=0
wait "$application" || status=$?
application=
if [ "$status" -gt 128 ] && [ "$status" -le 192 ]; then
    echo "BitPaint was ended by signal $((status - 128))" >&2
    exit 1
fi
printf '%s\n' 'BitPaint i386 Carbon regression passed'

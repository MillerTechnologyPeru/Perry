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
for tool in Xvfb xdotool xwd; do command -v "$tool" >/dev/null; done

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
xdotool mousemove --window "$window" 70 70
# Wait for the first drawing pass before capturing the initial canvas.
snapshot() { xwd -silent -id "$window" -out "$1"; }
snapshot "$work/before.xwd"
for attempt in {1..50}; do
    sleep 0.2
    snapshot "$work/current.xwd"
    if cmp -s "$work/before.xwd" "$work/current.xwd"; then break; fi
    mv "$work/current.xwd" "$work/before.xwd"
done
test -f "$work/current.xwd" || { echo "Canvas did not stabilize" >&2; exit 1; }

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
cmp -s "$work/before.xwd" "$work/reset.xwd" || { echo "Reset did not restore the canvas" >&2; exit 1; }

xdotool key --clearmodifiers Super_L+q
for attempt in {1..100}; do
    if ! kill -0 "$application" 2>/dev/null; then break; fi
    sleep 0.1
done
if kill -0 "$application" 2>/dev/null; then
    echo "BitPaint did not quit" >&2
    exit 1
fi
# BitPaint has a historical void main, so only signal termination is an error
# after observing the complete window, drawing, reset and quit sequence.
status=0
wait "$application" || status=$?
application=
test "$status" -lt 128
printf '%s\n' 'BitPaint i386 Carbon regression passed'

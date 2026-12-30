#!/bin/sh
# Exercise the macOS x86_64 Discord installer without contacting its update
# service. Requires bubblewrap, xvfb-run, xauth, xdotool and GNU timeout.
# Usage: Scripts/test-discord-setup.sh /path/to/Discord.app
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
app=$(realpath "${1:?expected Discord.app}")
perry=$(realpath "${PERRY:-$root/.build/debug/perry}")
test -x "$perry"
test "$(uname -m)" = x86_64
for executable in MacOS/Discord Helpers/updater_bootstrap; do
    test -x "$app/Contents/$executable"
    file -b "$app/Contents/$executable" | grep -q 'Mach-O.*x86_64'
done

# Keep all window input on a private display. All test data lives
# in the temporary mount, including the installer log.
exec timeout -k 3 45 bwrap --die-with-parent --unshare-net --unshare-pid \
    --ro-bind / / --proc /proc --dev /dev \
    --tmpfs /tmp --ro-bind "$app" /tmp/Discord.app --chdir /tmp --setenv HOME /tmp/home \
    --setenv PERRY_CONTAINER /tmp/home --setenv XDG_RUNTIME_DIR /tmp/runtime \
    --setenv PERRY_OS_VERSION 15.6 --setenv SDL_VIDEO_DRIVER x11 \
    --setenv SDL_RENDER_DRIVER software --unsetenv PERRY_UNIMPLEMENTED \
    --unsetenv PERRY_OBJC_UNRECOGNIZED \
    xvfb-run -a -s "-screen 0 1100x720x24" sh -eu -s "$perry" <<'TEST'
mkdir -m 700 "$HOME" "$XDG_RUNTIME_DIR"
"$1" /tmp/Discord.app/Contents/MacOS/Discord >setup.log 2>&1 &
pid=$!

wait_for_pause() {
    for step in $(seq 1 100); do
        if [ "$(grep -c 'Installation failed:.*updates[.]discord[.]com/distributions/app/manifests/.*Connect' setup.log || true)" -ge "$1" ]; then
            return 0
        fi
        kill -0 "$pid" || break
        sleep 0.1
    done
    echo "Missing offline installer failure $1" >&2
    exit 1
}

wait_for_pause 1
window=$(xdotool search --sync --onlyvisible --name '^Discord Setup$' | head -n 1)
test -n "$window"
xdotool windowfocus "$window"
xdotool mousemove --window "$window" 235 340
sleep 0.5
xdotool click 1
wait_for_pause 2
# Retry has focus after clicking. Tab cycles through Cancel and Retry.
sleep 0.5
xdotool key --delay 150 Tab Tab Return
wait_for_pause 3
sleep 0.5
xdotool key --delay 150 Tab Return
status=0
wait "$pid" || status=$?
if [ "$status" -ne 130 ]; then
    echo "Unexpected Cancel status $status" >&2
    exit 1
fi
echo "PASS Discord Setup opened offline, retried by mouse and keyboard, and cancelled"
TEST

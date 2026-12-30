#!/bin/bash
# Exercise the Intel Mac DDLC 1.1.1 launch on Linux with bubblewrap,
# xvfb-run, xauth, xdotool, ImageMagick and English Tesseract data.
# Usage: bash Scripts/test-ddlc.sh .build/debug/perry /path/to/DDLC.app
set -euo pipefail
perry=$(realpath "${1:?expected Perry executable}")
app=$(realpath "${2:?expected DDLC.app}")
[[ $(uname -m) == x86_64 && -x "$app/Contents/MacOS/lib/darwin-x86_64/DDLC" ]]
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -m 700 "$work/home" "$work/runtime"
# The game can write to its own install directory as well as the profile.
# Keep all changes in a temporary overlay, including the first-run flag.
bwrap --die-with-parent --unshare-net --unshare-pid --ro-bind / / \
    --dev /dev --proc /proc --bind "$work" /tmp \
    --overlay-src "$app" --tmp-overlay /tmp/DDLC.app \
    --chdir /tmp/DDLC.app/Contents/Resources/autorun --unsetenv DISPLAY \
    --setenv HOME /tmp/home --setenv PERRY_CONTAINER /tmp/home \
    --setenv XDG_RUNTIME_DIR /tmp/runtime --setenv TMPDIR /tmp \
    --setenv SDL_VIDEO_DRIVER x11 --setenv SDL_RENDER_DRIVER software \
    --setenv RENPY_RENDERER sw --setenv RENPY_DISABLE_SOUND 1 \
    --setenv SDL_AUDIODRIVER dummy --setenv LIBGL_ALWAYS_SOFTWARE 1 \
    --setenv LP_NUM_THREADS 2 --setenv PERRY_OS_VERSION 14.5 \
    xvfb-run -a -s '-screen 0 1600x1000x24 -nolisten tcp' bash -euc '
        # Mirror the Darwin branch of Contents/MacOS/DDLC, a shell script.
        "$1" /tmp/DDLC.app/Contents/MacOS/lib/darwin-x86_64/DDLC \
            -EO "$PWD/DDLC.py" &
        pid=$!
        trap "kill $pid 2>/dev/null || true" EXIT
        advanced=0
        for i in {1..45}; do
            kill -0 "$pid"
            sleep 1
            # Isolate the white letters in the dialogue box on the 1x display.
            import -window root -crop 770x105+420+752 /tmp/box.png
            convert /tmp/box.png +repage -channel G -separate -threshold 85% -negate -bordercolor white -border 10 /tmp/screen.png
            OMP_THREAD_LIMIT=1 tesseract /tmp/screen.png /tmp/screen --psm 6 2>/dev/null
            if [[ $advanced == 0 ]] && grep -qi "disturbed" /tmp/screen.txt; then
                echo "PASS first-run warning"
                xdotool key --delay 100 Return
                advanced=1
            elif [[ $advanced == 1 ]] && grep -qi "content warnings" /tmp/screen.txt; then
                echo "PASS Return advanced to the next warning"
                exit 0
            fi
        done
        cat /tmp/screen.txt >&2
        exit 1
    ' _ "$perry"

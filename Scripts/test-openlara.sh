#!/bin/bash
# Check the stock OpenLara 0.1 engine without game data on x86_64 Linux.
# Usage: bash Scripts/test-openlara.sh .build/debug/perry /path/to/OpenLara.app
# Requires bubblewrap, Xvfb and software OpenGL.
set -euo pipefail
perry=$(realpath "${1:?expected Perry executable}")
app=$(realpath "${2:?expected stock OpenLara.app}")
[[ $(uname -m) == x86_64 && -x "$app/Contents/MacOS/OpenLara" ]]
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -m 700 "$work/home" "$work/runtime"
# Keep the host profile and display out of the launch. Mount an empty
# Resources directory so the check never needs a copy of any levels.
bwrap --die-with-parent --unshare-net --unshare-pid --ro-bind / / \
    --dev /dev --proc /proc --bind "$work" /tmp \
    --ro-bind "$app" /tmp/OpenLara.app --tmpfs /tmp/OpenLara.app/Contents/Resources \
    --chdir /tmp/OpenLara.app/Contents/Resources --unsetenv DISPLAY \
    --setenv HOME /tmp/home --setenv PERRY_CONTAINER /tmp/home \
    --setenv XDG_RUNTIME_DIR /tmp/runtime --setenv TMPDIR /tmp \
    --setenv PERRY_APPKIT_TRACE 1 --setenv SDL_VIDEO_DRIVER x11 \
    --setenv SDL_RENDER_DRIVER software --setenv LIBGL_ALWAYS_SOFTWARE 1 \
    --setenv LP_NUM_THREADS 2 --setenv PERRY_OS_VERSION 14.5 \
    xvfb-run -a -s '-screen 0 1280x800x24 -nolisten tcp' bash -euc '
        engine=/tmp/OpenLara.app/Contents/MacOS/OpenLara
        timeout 30 "$1" --strict --report "$engine" > /tmp/imports
        grep "^imports" /tmp/imports
        timeout 30 "$1" --strict "$engine"
    ' _ "$perry" 2>&1 | tee "$work/launch.log"
for pattern in 'AppKit: OpenGL: context ' 'Renderer :' 'Version  :' 'error loading file "level/1/TITLE"'; do
    grep -Fq "$pattern" "$work/launch.log" || { echo "Missing $pattern" >&2; exit 1; }
done
echo 'PASS OpenLara initialized OpenGL and exited without title data'

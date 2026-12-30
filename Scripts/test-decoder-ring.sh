#!/bin/bash
# Intel Mac Decoder Ring 1.0.0. Run on a private X display at 1x:
# xvfb-run -a -s "-screen 0 1280x800x24" Scripts/test-decoder-ring.sh perry DecoderRing.app shots
# Requires bubblewrap, xdotool, ImageMagick and Tesseract.
set -euo pipefail
perry=$(realpath "${1:?expected path to perry}")
app=$(realpath "${2:?expected path to DecoderRing.app}")
shots=${3:?expected screenshot directory}
mkdir -p "$shots"
auth=()
if [[ -n ${XAUTHORITY:-} ]]; then
    auth=(--ro-bind "$XAUTHORITY" /tmp/Xauthority --setenv XAUTHORITY /tmp/Xauthority)
fi
# Keep the form offline and start with a disposable home. Only exercise
# the product popup, checkbox and name field. Never submit the form.
timeout -k 2 60 bwrap --die-with-parent --unshare-net --unshare-pid --ro-bind / / \
    --dev /dev --proc /proc --tmpfs /tmp --ro-bind /tmp/.X11-unix /tmp/.X11-unix \
    "${auth[@]}" --ro-bind "$app" /tmp/DecoderRing.app --dir /tmp/home \
    --setenv TMPDIR /tmp --setenv HOME /tmp/home --setenv PERRY_CONTAINER /tmp/home \
    --setenv SDL_VIDEO_DRIVER x11 --setenv SDL_RENDER_DRIVER software \
    --setenv PERRY_BITMAP_RENDERER cairo --setenv PERRY_OS_VERSION 14.5 \
    --chdir /tmp/DecoderRing.app/Contents/Resources \
    "$perry" /tmp/DecoderRing.app/Contents/MacOS/DecoderRing &
pid=$!
trap 'kill "$pid" 2>/dev/null || true' EXIT
window=$(timeout 20 xdotool search --sync --onlyvisible --limit 1 --name '^Decoder$')
xdotool windowfocus "$window"
capture() {
    sleep 0.6
    import -window "$window" "$shots/$1.png"
}
check_text() {
    local text
    text=$(convert "$shots/$1.png" -crop "$2" +repage -resize 300% -bordercolor white -border 10 png:- |
        OMP_THREAD_LIMIT=1 tesseract stdin stdout --psm 7 2>/dev/null)
    [[ $text == *"$3"* ]] || { echo "$1 expected '$3', read '$text'" >&2; exit 1; }
}
click() {
    xdotool mousemove --window "$window" "$1" "$2" click 1
    sleep 0.4
}

capture open
product=201x18+332+65
check_text open "$product" Aki
click 542 74
xdotool key End
capture bottom
xdotool key Return
capture last
check_text last "$product" 'WireTap Anywhere 2'
click 542 74
xdotool key Home
capture top
xdotool key Down Return
capture second
check_text second "$product" Apeiron
echo 'PASS keyboard navigation across the product menu'

click 256 391
click 405 99
xdotool type --delay 130 'Sample Name'
capture typed
check_text typed 204x16+332+91 'Sample Name'
convert "$shots/typed.png" -crop 15x15+249+384 +repage -format '%[fx:mean.b-mean.r]' info: |
    awk '{ ok = $1 > 0.3 } END { exit !ok }'
xdotool key Super_L+a
capture selected
convert "$shots/selected.png" -crop 62x14+334+92 +repage -format '%[fx:mean.b-mean.r]' info: |
    awk '{ ok = $1 > 0.15 } END { exit !ok }'
xdotool key BackSpace
capture cleared
# Skip the blinking insertion point at the left edge of the field.
convert "$shots/cleared.png" -crop 183x14+339+92 +repage -colorspace gray -format '%[fx:mean]' info: |
    awk '{ ok = $1 > 0.99 } END { exit !ok }'
echo 'PASS checkbox, name entry, selection and clearing'
xdotool key Super_L+q
wait "$pid"
trap - EXIT
echo 'PASS clean exit'

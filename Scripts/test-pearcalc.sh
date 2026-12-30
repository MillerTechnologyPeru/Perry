#!/bin/bash
# Intel pearCalc 0.6.5a on a private X display at 1x. Requires bubblewrap,
# xdotool, ImageMagick and Tesseract.
# xvfb-run -a -s "-screen 0 1280x800x24" Scripts/test-pearcalc.sh perry pearCalc.app shots
set -euo pipefail
perry=$(realpath "${1:?expected path to perry}")
app=$(realpath "${2:?expected path to pearCalc.app}")
shots=${3:?expected screenshot directory}
mkdir -p "$shots"
auth=()
if [[ -n ${XAUTHORITY:-} ]]; then
    auth=(--ro-bind "$XAUTHORITY" /tmp/Xauthority --setenv XAUTHORITY /tmp/Xauthority)
fi
sandbox=(bwrap --die-with-parent --unshare-net --unshare-pid --ro-bind / / --dev /dev --proc /proc
    --tmpfs /tmp --ro-bind /tmp/.X11-unix /tmp/.X11-unix "${auth[@]}" --ro-bind "$app" /tmp/pearCalc.app
    --dir /tmp/home --setenv TMPDIR /tmp --setenv HOME /tmp/home --setenv PERRY_CONTAINER /tmp/home
    --setenv SDL_VIDEO_DRIVER x11 --setenv SDL_RENDER_DRIVER software --setenv PERRY_BITMAP_RENDERER cairo
    --setenv PERRY_OS_VERSION 14.5 --chdir /tmp/pearCalc.app/Contents/Resources "$perry")

expressions=('2+3*4' '(2+3)*4' 'sqrt(144)' '2^10' 'cos(0)' '15/4')
answers=(14 20 12 1024 1 3.75)
printf '%s\n' "${expressions[@]}" | timeout 15 "${sandbox[@]}" /tmp/pearCalc.app/Contents/MacOS/pearEval >"$shots/helper.txt"
diff -u <(printf '%s\n' "${answers[@]}") "$shots/helper.txt"
echo "PASS pearEval"

timeout -k 2 80 "${sandbox[@]}" /tmp/pearCalc.app/Contents/MacOS/pearCalc &
pid=$!
trap 'kill "$pid" 2>/dev/null || true' EXIT
window=$(timeout 20 xdotool search --sync --onlyvisible --limit 1 --name '^pearCalc$')
xdotool windowfocus "$window"
capture() {
    sleep 0.5
    import -window "$window" "$shots/$1.png"
}
check_number() {
    local actual
    capture "$1"
    actual=$(convert "$shots/$1.png" -crop 170x22+1+14 +repage -resize 400% -bordercolor white -border 12 png:- |
        OMP_THREAD_LIMIT=1 tesseract stdin stdout --psm 7 -c tessedit_char_whitelist=0123456789.- 2>/dev/null)
    [[ $actual == "$2" ]] || { echo "$1 expected '$2', read '$actual'" >&2; exit 1; }
}
for i in "${!expressions[@]}"; do
    xdotool key Super_L+a
    xdotool type --delay 100 "${expressions[i]}"
    capture "expression-$i"
    xdotool key Return
    check_number "answer-$i" "${answers[i]}"
    echo "PASS ${expressions[i]} = ${answers[i]}"
done

# Browsing the built-in commands must not invoke them or close the app.
check_choice() {
    local actual
    xdotool key "$1"
    capture "$2"
    actual=$(convert "$shots/$2.png" -crop 170x22+1+14 +repage -resize 400% -bordercolor white -border 12 png:- |
        OMP_THREAD_LIMIT=1 tesseract stdin stdout --psm 7 2>/dev/null)
    [[ $actual == "$3" ]] || { echo "$2 expected '$3', read '$actual'" >&2; exit 1; }
}
check_choice Up last quote
check_choice Up previous quit
check_choice Down next quote
xdotool type --delay 100 '12+30'
xdotool key Return
check_number replacement 42
echo 'PASS command browsing and replacement'
xdotool key Super_L+q
wait "$pid"
trap - EXIT
echo 'PASS clean exit'

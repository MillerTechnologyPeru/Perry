#!/usr/bin/env bash
# Run on an isolated Xvfb display without a window manager, with the
# English NetNewsWire 7.2.1 reader focused. Requires xdotool.
set -eu

reader=$(xdotool getwindowfocus -f)
is_reader_window() {
    xdotool search --onlyvisible --class '^com\.ranchero\.NetNewsWire-Evergreen$' | grep -Fxq "$1"
}
if ! is_reader_window "$reader" || [[ $(xdotool getwindowname "$reader") == "Add Feed" ]]; then
    echo "Focus the NetNewsWire reader before running this check" >&2
    exit 1
fi

wait_for_focus() {
    local target=$1 focused
    for ((i=0; i<100; i++)); do
        focused=$(xdotool getwindowfocus -f)
        if [[ $target == reader ]]; then
            if [[ $focused == "$reader" ]]; then return 0; fi
        elif [[ $focused != "$reader" ]] && is_reader_window "$focused" &&
             [[ $(xdotool getwindowname "$focused") == 'Add Feed' ]]; then
            return 0
        fi
        sleep 0.1
    done
    echo "Expected focus on $target, got window $focused" >&2
    return 1
}

# No clicks or windowfocus commands between cycles.
for cycle in 1 2; do
    xdotool key Super_L+n
    wait_for_focus 'Add Feed'
    xdotool key Escape
    wait_for_focus reader
    echo "PASS Add Feed keyboard cycle $cycle"
done

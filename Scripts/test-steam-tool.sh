#!/bin/bash
# Check launch dispatch from the extracted Steam tool, inside its runtime.
set -euo pipefail
mode=i386
if [ "${1:-}" = --native ]; then
    mode=native
    shift
fi
tool=$(realpath "$1")
fixtures=$(realpath "$2")
export STEAM_COMPAT_DATA_PATH=$(mktemp -d)
trap 'rm -rf "$STEAM_COMPAT_DATA_PATH"' EXIT
export SDL_AUDIODRIVER=dummy
if [ "$mode" = i386 ]; then
    export SDL_VIDEODRIVER=dummy DISPLAY=:99
else
    unset DISPLAY WAYLAND_DISPLAY SDL_VIDEODRIVER
    export LIBGL_ALWAYS_SOFTWARE=1
fi
unset WEBKIT_DISABLE_SANDBOX_THIS_IS_DANGEROUS
run_fixture() {
    local expected=$1 status=0 name=$2
    shift 2
    timeout 120 "$tool/perry-steam" run "$fixtures/$name" "$@" || status=$?
    if [ "$status" != "$expected" ]; then
        cat "$STEAM_COMPAT_DATA_PATH/perry.log" >&2
        echo "$name: exit $status, expected $expected" >&2
        exit 1
    fi
}
if [ "$mode" = native ]; then
    run_fixture 0 Menagerie.app
    grep -Fx 'Dog +load' "$STEAM_COMPAT_DATA_PATH/perry.log"
    run_fixture 0 Gossamer.app
    grep -Fx 'did finish navigation' "$STEAM_COMPAT_DATA_PATH/perry.log"
    grep -Fx 'snapshot center is red 1' "$STEAM_COMPAT_DATA_PATH/perry.log"
    exit 0
fi
run_fixture 7 hello 'a b' c
grep -Fx 'arg[1]=a b' "$STEAM_COMPAT_DATA_PATH/perry.log"
run_fixture 0 system
run_fixture 0 legacy_runtime
run_fixture 0 legacy_audio
run_fixture 0 legacy_window

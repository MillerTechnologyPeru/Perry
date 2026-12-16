#!/bin/sh
# Exercise the Linux PerryAudioToolbox shared library with C callers.
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
if [ "$#" -lt 1 ] || [ "$#" -gt 2 ]; then
    echo "usage: $0 /path/to/libPerryAudioToolbox.so [path/to/libPerryCoreMIDI.so]" >&2
    exit 2
fi
library=$(CDPATH= cd -- "$(dirname -- "$1")" && pwd)/$(basename -- "$1")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
tests="unit_graph unit_process queue_runloop music file converter session listener file_component"
if [ "$#" -eq 2 ]; then tests="$tests midi"; fi
for test in $tests; do
    "${CC:-cc}" -rdynamic -I "$root/Sources/PerryAudioToolbox/include" \
        -I "$root/Sources/PerryInterface/include" \
        "$root/Tests/AudioToolboxIntegration/$test.c" -ldl -pthread -o "$tmp/$test"
    if [ "$test" = midi ]; then
        "$tmp/$test" "$library" "$2"
    else
        "$tmp/$test" "$library"
    fi
done

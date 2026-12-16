#!/bin/sh
# Exercise the Linux PerryAudioToolbox shared library with C callers.
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
if [ "$#" -ne 1 ]; then
    echo "usage: $0 /path/to/libPerryAudioToolbox.so" >&2
    exit 2
fi
library=$(CDPATH= cd -- "$(dirname -- "$1")" && pwd)/$(basename -- "$1")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
for test in unit_graph unit_process queue_runloop music file converter session listener file_component; do
    "${CC:-cc}" -rdynamic -I "$root/Sources/PerryAudioToolbox/include" \
        -I "$root/Sources/PerryInterface/include" \
        "$root/Tests/AudioToolboxIntegration/$test.c" -ldl -pthread -o "$tmp/$test"
    "$tmp/$test" "$library"
done

#!/bin/sh
set -eu
runtime=$1 fixtures=$2 loader=$3
export SDL_VIDEODRIVER=offscreen
export PERRY_LIBRARY_PATH
PERRY_LIBRARY_PATH=$(dirname "$loader")
export PERRY_SWIFT_RUNTIME=$runtime

for variant in "$fixtures"/*; do
    [ -d "$variant" ] || continue
    timeout 30 "$loader" "$variant/SwiftUIHosting.app"
done

missing=$(mktemp -d)
trap 'rm -rf "$missing"' EXIT
mkdir -p "$missing/platforms/maccatalyst"
if PERRY_SWIFT_RUNTIME=$missing "$loader" "$fixtures/macos/SwiftUIHosting.app" > "$missing/output" 2>&1; then
    cat "$missing/output" >&2
    exit 1
fi
grep -F 'SwiftUI for macOS is missing' "$missing/output"

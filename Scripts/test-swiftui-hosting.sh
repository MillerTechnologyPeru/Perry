#!/bin/sh
set -eu
runtime=$(cd "$1" && pwd)
fixtures=$2 loader=$3
export SDL_VIDEODRIVER=offscreen
export PERRY_LIBRARY_PATH
PERRY_LIBRARY_PATH=$(dirname "$loader")
export PERRY_SWIFT_RUNTIME=$runtime

set -- macos maccatalyst
case $(uname -m) in
    aarch64|arm64) set -- "$@" ios ;;
esac
for variant do
    timeout 60 "$loader" "$fixtures/$variant/SwiftUILateLoad"
    timeout 60 "$loader" "$fixtures/$variant/SwiftUIHosting.app"
done

missing=$(mktemp -d)
trap 'rm -rf "$missing"' EXIT
mkdir "$missing/platforms"
ln -s "$runtime/platforms/maccatalyst" "$missing/platforms/maccatalyst"
if PERRY_SWIFT_RUNTIME=$missing "$loader" "$fixtures/macos/SwiftUIHosting.app" > "$missing/output" 2>&1; then
    cat "$missing/output" >&2
    exit 1
fi
grep -F 'SwiftUI for macOS is missing' "$missing/output"

#!/bin/bash
# Builds Perry's Foundation on a Mac with Xcode: the Darwin submodule's
# Scripts/build-foundation.sh, which fetches its pinned package and adds
# Darwin/Overlays/Foundation/Sources, into the directory given, the Swift runtime's
# (PERRY_SWIFT_RUNTIME). PERRY_OVERLAY_PLATFORM and PERRY_OVERLAY_TARGET are
# passed on as its OVERLAY_PLATFORM and OVERLAY_TARGET, the target at the
# 26.0 releases the package's sources need (as the script's own default
# target, arm64-apple-ios26.0, is).
#
# Usage: [PERRY_OVERLAY_PLATFORM=macosx] [PERRY_OVERLAY_TARGET=<triple>] Scripts/build-foundation.sh [output directory]
#   default output: .build/perry-swift-runtime
set -eu
cd "$(dirname "$0")/.."
out=${1:-.build/perry-swift-runtime}
mkdir -p "$out"
out=$(cd "$out" && pwd)
[ -z "${PERRY_OVERLAY_TARGET:-}" ] ||
    PERRY_OVERLAY_TARGET=$(printf '%s' "$PERRY_OVERLAY_TARGET" | sed -E 's/(macos|ios)[0-9.]+/\126.0/')
exec env ${PERRY_OVERLAY_PLATFORM:+OVERLAY_PLATFORM=$PERRY_OVERLAY_PLATFORM} \
    ${PERRY_OVERLAY_TARGET:+OVERLAY_TARGET=$PERRY_OVERLAY_TARGET} \
    Darwin/Scripts/build-foundation.sh "$out"

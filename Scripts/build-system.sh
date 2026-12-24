#!/bin/bash
# Builds Perry's System on a Mac with Xcode: the Darwin submodule's
# Scripts/build-system.sh, which fetches its pinned package and adds
# Darwin/Overlays/System/Sources, into the directory given, the Swift runtime's
# (PERRY_SWIFT_RUNTIME). PERRY_OVERLAY_PLATFORM and PERRY_OVERLAY_TARGET are
# passed on as its OVERLAY_PLATFORM and OVERLAY_TARGET.
#
# Usage: [PERRY_OVERLAY_PLATFORM=macosx] [PERRY_OVERLAY_TARGET=<triple>] Scripts/build-system.sh [output directory]
#   default output: .build/perry-swift-runtime
set -eu
cd "$(dirname "$0")/.."
out=${1:-.build/perry-swift-runtime}
mkdir -p "$out"
out=$(cd "$out" && pwd)
exec env ${PERRY_OVERLAY_PLATFORM:+OVERLAY_PLATFORM=$PERRY_OVERLAY_PLATFORM} \
    ${PERRY_OVERLAY_TARGET:+OVERLAY_TARGET=$PERRY_OVERLAY_TARGET} \
    Darwin/Scripts/build-system.sh "$out"

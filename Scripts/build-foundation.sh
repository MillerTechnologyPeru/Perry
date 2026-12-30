#!/bin/bash
# Builds Perry's Foundation on a Mac with Xcode: the Darwin submodule's
# Scripts/build-foundation.sh, which fetches its pinned package and adds
# both Darwin and Perry Foundation overlay sources, into the Swift runtime's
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
# The Darwin builder collects sources from its own overlay directory.
# Stage both sets together without modifying the submodule or duplicating
# the package checkout and build cache.
mkdir -p Darwin/.build
stage=$(mktemp -d "${TMPDIR:-/tmp}/perry-foundation.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
ln -s "$PWD/Darwin/Scripts" "$stage/Scripts"
ln -s "$PWD/Darwin/.build" "$stage/.build"
mkdir -p "$stage/Overlays/Foundation"
cp -R Darwin/Overlays/Foundation/Sources "$stage/Overlays/Foundation/"
cp Overlays/Foundation/Sources/*.swift "$stage/Overlays/Foundation/Sources/"
patch -s -d "$stage/Overlays/Foundation/Sources" -p0 < Overlays/Foundation/resource-types.patch
env ${PERRY_OVERLAY_PLATFORM:+OVERLAY_PLATFORM=$PERRY_OVERLAY_PLATFORM} \
    ${PERRY_OVERLAY_TARGET:+OVERLAY_TARGET=$PERRY_OVERLAY_TARGET} \
    "$stage/Scripts/build-foundation.sh" "$out"

#!/bin/sh
# Builds libPerryCarbon.so for 32-bit PowerPC Linux, the provider for
# Carbon.framework (and CoreServices' Gestalt and the like), into .build/ppc/bin
# beside perry: PerryCarbon's Swift over Graphite and CPerryCarbon's C, as
# SwiftPM builds them for x86_64 (Scripts/build-ppc-swiftpm.sh).
#
# Linux's ppc returns every structure through memory, as Darwin's does, so
# unlike i386 nothing needs -freg-struct-return. Functions that take a
# structure by value (a Point, a Rect) do not match yet: Darwin passes one in
# its words and Linux through a pointer (Documentation/powerpc.md); those that
# take words and pointers, most of them, do.
#
# It needs Swift for PowerPC: PPC_PROFILE names a swift-linux PowerPC output
# tree with its Swift toolchain (default: the iBook G4's image profile).
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
profile=${PPC_PROFILE:-/mnt/br/profiles/image/apple-ibook-g4}
if [ ! -e "$profile/host/usr/share/swift/toolchain.json" ]; then
    echo "Carbon needs Swift for PowerPC: no swift-linux output tree at $profile (set PPC_PROFILE)" >&2
    exit 1
fi
"$root/Scripts/build-ppc-swiftpm.sh" PerryCarbon
echo "$root/.build/ppc/bin/libPerryCarbon.so"

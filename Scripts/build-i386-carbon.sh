#!/bin/sh
# Builds libPerryCarbon.so for i386, the provider for Carbon.framework, into
# .build/i386/bin beside perry32, which finds providers there: PerryCarbon's
# Swift over Graphite and CPerryCarbon's C, as SwiftPM builds them for x86_64.
#
# It needs the i386 Swift SDK (Scripts/build-i386-sdk.sh, without
# --sysroot-only).
#
# FreeType, which measures and draws ATSUI's text, is the i386 sysroot's
# (Scripts/build-i386-sysroot.sh).
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
if [ ! -e "$root/.toolchains/i386-sdk/sysroot/usr/lib/swift/linux/libswiftCore.so" ]; then
    echo "Carbon needs Swift for i386: build the SDK with Scripts/build-i386-sdk.sh" >&2
    exit 1
fi
"$root/Scripts/build-i386-swiftpm.sh" PerryCarbon
echo "$root/.build/i386/bin/libPerryCarbon.so"

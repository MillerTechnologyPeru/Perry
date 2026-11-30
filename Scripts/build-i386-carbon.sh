#!/bin/sh
# Builds libPerryCarbon.so for i386, the provider for Carbon.framework, into
# .build/i386/bin beside perry32, which finds providers there: PerryCarbon's
# Swift over Graphite and CPerryCarbon's C, as SwiftPM builds them for
# x86_64 (PERRY_CARBON_SWIFT leaves out of the C what the Swift exports).
# FreeType, which measures and draws ATSUI's text, is the i386 sysroot's
# (Scripts/build-i386-sysroot.sh).
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
"$root/Scripts/build-i386-swiftpm.sh" PerryCarbon
echo "$root/.build/i386/bin/libPerryCarbon.so"

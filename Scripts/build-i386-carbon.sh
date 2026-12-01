#!/bin/sh
# Builds libPerryCarbon.so for i386, the provider for Carbon.framework, into
# .build/i386/bin beside perry32, which finds providers there.
#
# With the i386 Swift SDK (Scripts/build-i386-sdk.sh, without
# --sysroot-only): PerryCarbon's Swift over Graphite and CPerryCarbon's C, as
# SwiftPM builds them for x86_64 (PERRY_CARBON_SWIFT leaves out of the C what
# the Swift exports). With only the C sysroot, as CI has it: CPerryCarbon's
# C alone, which still has everything the Swift exports, so the provider
# exports the same names (Scripts/check-carbon-exports.sh).
#
# FreeType, which measures and draws ATSUI's text, is the i386 sysroot's
# (Scripts/build-i386-sysroot.sh).
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
if [ -e "$root/.toolchains/i386-sdk/sysroot/usr/lib/swift/linux/libswiftCore.so" ]; then
    "$root/Scripts/build-i386-swiftpm.sh" PerryCarbon
    echo "$root/.build/i386/bin/libPerryCarbon.so"
    exit 0
fi
mkdir -p "$root/.build/i386/bin" "$root/.build/i386/obj"
docker run --rm --user "$(id -u):$(id -g)" -e HOME=/tmp -v "$root:/perry" -w /perry --entrypoint sh "${PERRY_IMAGE:-perry-dev}" -euc '
    sysroot=/perry/.toolchains/i386-sdk/sysroot out=.build/i386
    gcc=$(dirname "$(find $sysroot -name crtbegin.o | head -1)")
    # -freg-struct-return: small structures come back in eax:edx, as Darwin
    # returns them (Point, NSPoint).
    # -D_FILE_OFFSET_BITS=64, as the SwiftPM providers are built: stat with
    # 64-bit inodes. The 32-bit one fails on file systems with larger inode
    # numbers, and under box86 gives every file inode 0, by which Carbon
    # tells folders apart. FreeType measures and draws the text of ATSUI.
    cflags="--target=i686-linux-gnu --sysroot=$sysroot --gcc-install-dir=$gcc -march=i686 -msse2 -mfpmath=sse -fPIC -O1 -g -D_GNU_SOURCE -D_FILE_OFFSET_BITS=64 -freg-struct-return -Wall -Wno-unused-function -ISources/CPerryCarbon/include -ISources/PerryInterface/include -I$sysroot/usr/include/freetype2"
    objects=""
    for source in Sources/CPerryCarbon/*.c; do
        name=$(basename "$source")
        object=$out/obj/carbon-$name.o
        clang $cflags -c "$source" -o "$object" || failed=1
        objects="$objects $object"
    done
    [ -z "${failed:-}" ]
    clang --target=i686-linux-gnu --sysroot=$sysroot --gcc-install-dir=$gcc -fuse-ld=lld -shared $objects \
        -o $out/bin/libPerryCarbon.so -lm -lpthread -lfreetype -Wl,-z,defs'
echo "$root/.build/i386/bin/libPerryCarbon.so"

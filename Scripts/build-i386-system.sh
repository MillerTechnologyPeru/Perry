#!/bin/sh
# Builds libPerrySystem.so for i386, the provider for libSystem, into
# .build/i386/bin beside perry32, which finds providers there.
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$root/.build/i386/bin" "$root/.build/i386/obj"
# swift-hardware's volume list, a C target libPerrySystem links: from the
# package as SwiftPM has it here, edited or checked out, fetched first where
# nothing has resolved the packages yet.
find_volumes() {
    for directory in Packages/swift-hardware .build/checkouts/swift-hardware .build/linux/checkouts/swift-hardware; do
        [ -f "$root/$directory/Sources/CHardwareVolumes/volumes.c" ] || continue
        echo "$directory/Sources/CHardwareVolumes"
        return
    done
}
volumes=$(find_volumes)
if [ -z "$volumes" ]; then
    docker run --rm --user "$(id -u):$(id -g)" -e HOME=/tmp -v "$root:/perry" -w /perry --entrypoint swift \
        "${PERRY_IMAGE:-perry-dev}" package resolve
    volumes=$(find_volumes)
fi
if [ -z "$volumes" ]; then
    echo "libPerrySystem needs swift-hardware's sources: run swift package resolve" >&2
    exit 1
fi
docker run --rm --user "$(id -u):$(id -g)" -e HOME=/tmp -e VOLUMES="$volumes" -v "$root:/perry" -w /perry --entrypoint sh "${PERRY_IMAGE:-perry-dev}" -euc '
    sysroot=/perry/.toolchains/i386-sdk/sysroot out=.build/i386
    gcc=$(dirname "$(find $sysroot -name crtbegin.o | head -1)")
    # -freg-struct-return: small structures come back in eax:edx, as Darwin
    # returns them.
    cflags="--target=i686-linux-gnu --sysroot=$sysroot --gcc-install-dir=$gcc -march=i686 -msse2 -mfpmath=sse -fPIC -O1 -g -D_GNU_SOURCE -D_FILE_OFFSET_BITS=64 -freg-struct-return -ISources/PerrySystem/include -ISources/PerryInterface/include -I$VOLUMES/include"
    objects=""
    # Every C source, as SwiftPM builds the target, and the i386 thunks.
    for name in thunks_i386.S $(cd Sources/PerrySystem && ls *.c); do
        object=$out/obj/system-$name.o
        clang $cflags -c "Sources/PerrySystem/$name" -o "$object" || failed=1
        objects="$objects $object"
    done
    clang $cflags -c "$VOLUMES/volumes.c" -o $out/obj/system-hardware-volumes.o
    objects="$objects $out/obj/system-hardware-volumes.o"
    [ -z "${failed:-}" ]
    clang --target=i686-linux-gnu --sysroot=$sysroot --gcc-install-dir=$gcc -fuse-ld=lld -shared $objects \
        -o $out/bin/libPerrySystem.so -lm -lpthread -ldl -latomic -Wl,-z,defs'
echo "$root/.build/i386/bin/libPerrySystem.so"

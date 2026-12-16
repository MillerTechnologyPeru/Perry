#!/bin/sh
# Builds libPerrySystem.so for armv7, the provider for libSystem, into
# .build/armv7/bin beside perry32, which finds providers there.
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
llvm=${PERRY_LLVM_BIN:-$(ls -d "$root"/.toolchains/LLVM-*/bin | head -1)}
sdk=${PERRY_ARMV7_SDK:-$(ls -d "$root"/.toolchains/swift-*-armv7-sdk/*/debian-* | head -1)}
out=$root/.build/armv7
mkdir -p "$out/bin" "$out/obj"

# swift-hardware's volume list, a C target libPerrySystem links: from the
# package as SwiftPM has it here, edited or checked out.
find_volumes() {
    for directory in Packages/swift-hardware .build/checkouts/swift-hardware .build/linux/checkouts/swift-hardware; do
        [ -f "$root/$directory/Sources/CHardwareVolumes/volumes.c" ] || continue
        echo "$directory/Sources/CHardwareVolumes"
        return
    done
}
volumes=$(find_volumes)
if [ -z "$volumes" ]; then
    echo "libPerrySystem needs swift-hardware's sources: run swift package resolve" >&2
    exit 1
fi

# r9 is fixed (-ffixed-r9): Darwin's armv7 code treats it as a scratch
# register, which Linux's preserves across calls, so Perry's code never keeps
# a value in it across a call into Darwin code.
cflags="--target=armv7-linux-gnueabihf --sysroot=$sdk -march=armv7-a -mfloat-abi=hard -fPIC -O1 -g -D_GNU_SOURCE -ffixed-r9 -D_FILE_OFFSET_BITS=64
  -I$root/Sources/PerrySystem/include -I$root/Sources/PerryInterface/include -I$root/$volumes/include"

objects=""
# Every C source, as SwiftPM builds the target, and the armv7 thunks.
for name in thunks_arm.S $(cd "$root/Sources/PerrySystem" && ls *.c); do
    object=$out/obj/system-$name.o
    # shellcheck disable=SC2086
    "$llvm/clang" $cflags -c "$root/Sources/PerrySystem/$name" -o "$object"
    objects="$objects $object"
done
# shellcheck disable=SC2086
"$llvm/clang" $cflags -c "$root/$volumes/volumes.c" -o "$out/obj/system-hardware-volumes.o"
objects="$objects $out/obj/system-hardware-volumes.o"
# shellcheck disable=SC2086
"$llvm/clang" --target=armv7-linux-gnueabihf --sysroot="$sdk" -fuse-ld=lld -shared $objects \
    -o "$out/bin/libPerrySystem.so" -lm -Wl,-z,defs
echo "$out/bin/libPerrySystem.so"

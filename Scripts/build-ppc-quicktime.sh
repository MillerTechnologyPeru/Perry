#!/bin/sh
# Builds libPerryQuickTime.so for 32-bit PowerPC Linux, the provider for
# QuickTime.framework, into .build/ppc/bin beside perry.
#
# PPC_CC names a cross compiler for powerpc-linux-gnu with its sysroot, as for
# build-ppc-loader.sh. QuickTime's exports take words and pointers alone,
# which both ABIs pass in r3-r10, and return words or nothing.
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
cc=${PPC_CC:?set PPC_CC to a powerpc-linux-gnu cross compiler}
out=$root/.build/ppc
mkdir -p "$out/bin" "$out/obj"
cd "$root"
cflags="-mcpu=7400 -fPIC -O1 -g -D_GNU_SOURCE -Wall -Wno-unused-function -ISources/PerryQuickTime -ISources/PerryInterface/include"
objects=""
for source in Sources/PerryQuickTime/*.c; do
    object=$out/obj/quicktime-$(basename "$source").o
    "$cc" $cflags -c "$source" -o "$object" || failed=1
    objects="$objects $object"
done
[ -z "${failed:-}" ]
"$cc" -shared $objects -o "$out/bin/libPerryQuickTime.so" -lm -lpthread -ldl -Wl,-z,defs
echo "$out/bin/libPerryQuickTime.so"

#!/bin/sh
# Builds ppc providers with SwiftPM, cross-compiling in the perry-dev image
# with the Swift toolchain of a swift-linux PowerPC output tree, as its CI
# runners cache it (/mnt/br/profiles/image/<board>), into .build/ppc/bin beside
# perry (Scripts/build-ppc-loader.sh).
# Usage: Scripts/build-ppc-swiftpm.sh [product...]   (default: Perryobjc)
# PPC_PROFILE names the output tree (default: the iBook G4's image profile).
# The tree's toolchain and its SwiftPM destination name the paths it was built
# at, /mnt/br/output/ppc and /mnt/br/shared, so the container mounts it there.
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
[ $# -gt 0 ] || set -- Perryobjc
profile=${PPC_PROFILE:-/mnt/br/profiles/image/apple-ibook-g4}
shared=${PPC_SHARED:-/mnt/br/shared}
output=/mnt/br/output/ppc
sdk=$output/host/powerpc-swift-linux-gnu/sysroot
bin=$output/build/host-swift-6.4.2/build/usr/bin
mkdir -p .build/ppc/bin
# The tree's own destination, as JSON (it has a trailing comma).
sed -e 's/"-fPIC",$/"-fPIC"/' "$profile/host/usr/share/swift/toolchain.json" > .build/ppc/destination.json
pc=$sdk/usr/lib/pkgconfig:$sdk/usr/share/pkgconfig
configuration=${PERRY_CONFIGURATION:-release}
# Libraries the sysroot lacks, built into .build/ppc/extra: swift-cmark (as
# libperry-cmark-gfm, for PerryFoundation), from the toolchain's own source.
extra=/perry/.build/ppc/extra
docker run --rm --user "$(id -u):$(id -g)" -e HOME=/tmp -v "$root:/perry" -w /perry \
    -v "$profile:$output:ro" -v "$shared:$shared:ro" \
    -e PKG_CONFIG_SYSROOT_DIR="$sdk" -e PKG_CONFIG_LIBDIR="$pc" -e PKG_CONFIG_PATH="$pc" \
    --entrypoint sh "${PERRY_IMAGE:-perry-dev}" -c '
        bin=$1 configuration=$2 output=$3 shared=$4 extra=$5; shift 5
        if [ ! -e "$extra/lib/libperry-cmark-gfm.a" ]; then
            cmark=$shared/build/host-swift-6.4.2/swift-source/cmark
            cmake -G Ninja -S "$cmark" -B /tmp/cmark-build -DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBS=OFF \
                -DBUILD_TESTING=OFF -DCMAKE_POSITION_INDEPENDENT_CODE=ON -DCMAKE_SYSTEM_NAME=Linux \
                -DCMAKE_SYSTEM_PROCESSOR=ppc -DCMAKE_C_COMPILER="$output/host/bin/powerpc-swift-linux-gnu-gcc" \
                -DCMAKE_AR="$output/host/bin/powerpc-swift-linux-gnu-ar" >/dev/null &&
            ninja -C /tmp/cmark-build libcmark-gfm libcmark-gfm-extensions >/dev/null || exit
            mkdir -p "$extra/lib" "$extra/include/perry-cmark-gfm"
            cp /tmp/cmark-build/src/libcmark-gfm.a "$extra/lib/libperry-cmark-gfm.a"
            cp /tmp/cmark-build/extensions/libcmark-gfm-extensions.a "$extra/lib/libperry-cmark-gfm-extensions.a"
            cp "$cmark"/src/include/*.h "$cmark"/extensions/include/*.h /tmp/cmark-build/src/*.h \
                /tmp/cmark-build/extensions/*.h "$extra/include/perry-cmark-gfm/" 2>/dev/null
        fi
        for product; do
            "$bin/swift-build" --build-system native --destination .build/ppc/destination.json \
                --scratch-path .build/ppc-pm -c "$configuration" --product "$product" \
                -Xcc -I"$extra/include" -Xlinker -L"$extra/lib" || exit
        done' sh "$bin" "$configuration" "$output" "$shared" "$extra" "$@"
for product; do
    cp ".build/ppc-pm/powerpc-unknown-linux-gnu/$configuration/lib$product.so" .build/ppc/bin/
done

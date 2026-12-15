#!/bin/sh
# Installs the C libraries Perry's providers build on into the armv7 SDK's
# sysroot: Debian trixie's armhf packages (the SDK's own Debian), which apt in
# a container downloads with their dependencies, unpacked over the sysroot,
# and Perry's libperry-sqlite3, liblzfse and libperry-cmark-gfm, built for
# armv7 from the sources the Dockerfile pins. The same sysroot is QEMU_LD_PREFIX for armv7
# programs under qemu, so the libraries providers open at run time (SDL3,
# Mesa, OpenAL, GStreamer) are installed too.
#
# Runs in a Debian trixie container of the host's architecture, with the LLVM
# under .toolchains, or without one in the perry-dev image (PERRY_IMAGE),
# with its Swift toolchain's, as CI does.
# Usage: Scripts/build-armv7-sysroot.sh
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
sdk=$(cd .toolchains && ls -d swift-*-armv7-sdk/*/debian-* | head -1)
llvm=$(cd .toolchains && ls -d LLVM-*/bin 2>/dev/null | head -1)
if [ -n "$llvm" ]; then
    image=debian:trixie llvm=/perry/.toolchains/$llvm
else
    # Swift's toolchain has llvm-ar beside its clang.
    image=${PERRY_IMAGE:-perry-dev} llvm=/usr/bin
fi

# The Dockerfile's libraries, for armhf.
packages="libxml2-dev zlib1g-dev libbz2-dev libexpat1-dev libssl-dev openssl-provider-legacy liblzma-dev
  liblz4-dev libbrotli-dev libpng-dev libjpeg62-turbo-dev libgif-dev libwebp-dev libheif-dev
  libcairo2-dev libfreetype-dev libfontconfig-dev libharfbuzz-dev libopenblas-dev libjavascriptcoregtk-4.1-dev
  libopenal1 libgstreamer1.0-0 libgstreamer-plugins-base1.0-0 gstreamer1.0-plugins-base
  gstreamer1.0-plugins-good gstreamer1.0-libav libsdl3-0 libsdl3-dev libgl1-mesa-dri libegl1 libgles2 libgles1
  libgl1 libglx-mesa0 libegl-mesa0 libgbm1"

docker run --rm -v "$root:/perry" -e SDK="/perry/.toolchains/$sdk" -e OWNER="$(id -u):$(id -g)" \
    -e LLVM="$llvm" -e PACKAGES="$packages" --entrypoint sh "$image" -euc '
    dpkg --add-architecture armhf
    apt-get update -qq
    apt-get install -y -qq --no-install-recommends ca-certificates curl xz-utils >/dev/null
    debs=/tmp/debs
    mkdir -p $debs/partial
    # Downloads the packages and every armhf one they need; the host
    # system they are resolved against has none of them.
    apt-get install -y -qq --download-only --no-install-recommends -o Dir::Cache::archives=$debs \
        $(for p in $PACKAGES; do printf "%s:armhf " $p; done) >/dev/null
    for deb in $debs/*.deb; do
        case $(basename $deb) in
        # The SDK has its own C library and compiler runtime.
        libc6_* | libc6-dev_* | libgcc-s1_* | libstdc++6_* | libstdc++-*-dev_* | gcc-*-base_* | \
        linux-libc-dev_* | libcrypt1_* | libcrypt-dev_* | *_arm64.deb | *_amd64.deb) continue ;;
        esac
        dpkg-deb -x $deb $SDK
    done
    # Links to absolute paths would leave the sysroot: point them inside
    # it, relatively, so that it can move.
    find $SDK -type l | while read -r link; do
        target=$(readlink "$link")
        case $target in /*) ln -sfnr "$SDK$target" "$link" ;; esac
    done
    # update-alternatives would link OpenBLAS into the library directory.
    for name in libopenblas.so libopenblas.so.0 libblas.so.3 liblapack.so.3; do
        [ -e $SDK/usr/lib/arm-linux-gnueabihf/openblas-pthread/$name ] &&
            ln -sfn openblas-pthread/$name $SDK/usr/lib/arm-linux-gnueabihf/$name
    done
    echo "unpacked $(ls $debs/*.deb | wc -l) packages"

    cc="$LLVM/clang --target=armv7-linux-gnueabihf --sysroot=$SDK -march=armv7-a -mfloat-abi=hard -fuse-ld=lld -O2 -fPIC"
    lib=$SDK/usr/lib/arm-linux-gnueabihf

    # SQLite as the iOS SDK has it, as the Dockerfile builds it.
    curl -fsSLo /tmp/sqlite.tar.gz https://www.sqlite.org/2026/sqlite-autoconf-3540000.tar.gz
    echo "134ec0802dda5795816e25d25872d20b312cb3973438c49b30bc40b7705ea9ed  /tmp/sqlite.tar.gz" | sha256sum -c - >/dev/null
    mkdir /tmp/sqlite && tar -xzf /tmp/sqlite.tar.gz -C /tmp/sqlite --strip-components=1
    flags=$(sed -n "/libperry-sqlite3.so -Wl,-soname/,/sqlite3.c/p" /perry/Dockerfile | tr " \\\\" "\n\n" | grep "^-D" | tr "\n" " ")
    echo "sqlite3 with $(echo $flags | wc -w) of the Dockerfile'"'"'s options"
    $cc -shared -o $lib/libperry-sqlite3.so -Wl,-soname,libperry-sqlite3.so $flags /tmp/sqlite/sqlite3.c -lm

    # LZFSE, as the Dockerfile builds it.
    curl -fsSLo /tmp/lzfse.tar.gz https://github.com/lzfse/lzfse/archive/refs/tags/lzfse-1.0.tar.gz
    echo "cf85f373f09e9177c0b21dbfbb427efaedc02d035d2aade65eb58a3cbf9ad267  /tmp/lzfse.tar.gz" | sha256sum -c - >/dev/null
    mkdir /tmp/lzfse && tar -xzf /tmp/lzfse.tar.gz -C /tmp/lzfse --strip-components=1
    for f in lzfse_decode.c lzfse_decode_base.c lzfse_encode.c lzfse_encode_base.c lzfse_fse.c lzvn_decode_base.c lzvn_encode_base.c; do
        $cc -c /tmp/lzfse/src/$f -o /tmp/lzfse/$f.o
    done
    $LLVM/llvm-ar rcs $lib/liblzfse.a /tmp/lzfse/*.o
    cp /tmp/lzfse/src/lzfse.h $SDK/usr/include/
    echo "built libperry-sqlite3 and liblzfse"

    # swift-cmark, as the Dockerfile builds it: static archives for
    # PerryFoundation, named libperry-cmark-gfm.
    apt-get install -y -qq --no-install-recommends cmake ninja-build >/dev/null
    curl -fsSLo /tmp/cmark.tar.gz https://github.com/swiftlang/swift-cmark/archive/437611671145d47e6d9679761b8a5987766f4ae5.tar.gz
    echo "bcc825cecd1710cdca28f7cc0a74423a691966be2f3a4c6fa8739a2009ed5bf2  /tmp/cmark.tar.gz" | sha256sum -c - >/dev/null
    mkdir /tmp/cmark && tar -xzf /tmp/cmark.tar.gz -C /tmp/cmark --strip-components=1
    cmake -G Ninja -S /tmp/cmark -B /tmp/cmark-build -DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBS=OFF \
        -DBUILD_TESTING=OFF -DCMAKE_SYSTEM_NAME=Linux -DCMAKE_SYSTEM_PROCESSOR=armv7 \
        -DCMAKE_C_COMPILER=$LLVM/clang -DCMAKE_C_COMPILER_TARGET=armv7-linux-gnueabihf \
        -DCMAKE_SYSROOT=$SDK -DCMAKE_C_FLAGS="-march=armv7-a -mfloat-abi=hard" \
        -DCMAKE_POSITION_INDEPENDENT_CODE=ON -DCMAKE_AR=$LLVM/llvm-ar -DCMAKE_RANLIB=$LLVM/llvm-ranlib \
        -DCMAKE_EXE_LINKER_FLAGS=-fuse-ld=lld -DCMAKE_TRY_COMPILE_TARGET_TYPE=STATIC_LIBRARY >/dev/null
    ninja -C /tmp/cmark-build libcmark-gfm libcmark-gfm-extensions >/dev/null
    cp /tmp/cmark-build/src/libcmark-gfm.a $lib/libperry-cmark-gfm.a
    cp /tmp/cmark-build/extensions/libcmark-gfm-extensions.a $lib/libperry-cmark-gfm-extensions.a
    mkdir -p $SDK/usr/include/perry-cmark-gfm
    cp /tmp/cmark/src/include/*.h /tmp/cmark/extensions/include/*.h $SDK/usr/include/perry-cmark-gfm/
    echo "built libperry-cmark-gfm"
    chown -R "$OWNER" $SDK
'

#!/bin/sh
# Build the i386 loader and providers used by the Steam distribution.
set -eu
cd "$(dirname "$0")/.."
export PERRY_CONFIGURATION=release
sdk=.toolchains/i386-sdk/sysroot
tag=${PERRY_SWIFT_TAG:-swift-6.4.3-RELEASE}
if [ ! -f "$sdk/.steam-sdk-complete" ] || [ "$(cat "$sdk/.perry-swift-tag" 2>/dev/null || true)" != "$tag" ]; then
    Scripts/build-i386-sdk.sh
    Scripts/build-i386-sysroot.sh
    touch "$sdk/.steam-sdk-complete"
fi
for part in loader system opengl quicktime audiotoolbox; do
    Scripts/build-i386-$part.sh
done
Scripts/build-i386-swiftpm.sh \
    Perryobjc Perrydispatch PerryFoundation PerryAppKit PerryCoreGraphics PerryQuartzCore \
    PerryCarbon PerryCXX PerryStdCXX PerryAccelerate PerryAVFoundation PerryCFNetwork \
    PerryIOKit PerrySecurity Perrycrypto PerryJavaScriptCore PerryIOSurface PerryVideoToolbox PerrySystemConfiguration PerryUniformTypeIdentifiers PerryGameKit \
    PerryOpenAL PerryOpenCL PerryQuartz PerryStoreKit PerryWebExtension Perrysteam_api \
    PerryBom Perrybz2 Perrycurl Perryexpat Perryiconv Perryicucore Perrysqlite3 Perryxar Perryxml2 Perryz
Scripts/build-cctools.sh
Scripts/build-i386-fixtures.sh 10.6 hello.c system.c legacy_runtime.m legacy_audio.c legacy_window.m

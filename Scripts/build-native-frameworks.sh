#!/bin/bash
# Builds AppKit and the frameworks under it as Mach-O, from the Darwin
# submodule, for the 64-bit Mac apps that use them in place of the Linux
# providers (Sources/PerryLoaderCore/native_frameworks.h). They go in
# NativeFrameworks of the Swift runtime directory given, macOS's, each as
# <Name>.framework/<Name>, with the private frameworks they are built on.
#
# Core Text's engine is over FontConfig, FreeType and HarfBuzz, which are
# built as Mach-O too and put beside it. That needs meson, ninja and
# pkg-config. FreeType is built without Apple's libhvf, which draws fonts
# that have an hvgl table: there is no such library here. AppKit is built against TunkiPlatform's C headers, those of the
# version in Package.resolved, or of the checkout TKP_INCLUDE names.
#
# Usage: Scripts/build-native-frameworks.sh [output directory] [arm64|x86_64]
#   default output: .build/perry-swift-runtime/platforms/macos
set -euo pipefail
cd "$(dirname "$0")/.."
. Scripts/darwin-toolchain.sh

out=${1:-.build/perry-swift-runtime/platforms/macos}
arch=${2:-arm64}
case $arch in arm64 | x86_64) ;; *) echo "usage: $0 [output directory] [arm64|x86_64]" >&2; exit 1 ;; esac
target=$arch-apple-macos15.0
frameworks=(AppKit CoreText CoreImage Symbols DataDetection)

build=$PWD/.build/native-frameworks/$arch
rm -rf "$build"
mkdir -p "$build" "$out"
out=$(cd "$out" && pwd)/NativeFrameworks
rm -rf "$out"
mkdir -p "$out"

if [ -z "${TKP_INCLUDE:-}" ]; then
    revision=$(python3 -I -c '
import json
pins = json.load(open("Package.resolved"))["pins"]
print(next(pin["state"]["revision"] for pin in pins if pin["location"].lower().endswith("tunkios/platform.git")))')
    platform=$PWD/.build/native-frameworks/platform
    if [ "$(git -C "$platform" rev-parse HEAD 2>/dev/null)" != "$revision" ]; then
        rm -rf "$platform"
        git init -q "$platform"
        git -C "$platform" fetch -q --depth 1 https://github.com/TunkiOS/Platform.git "$revision"
        git -C "$platform" checkout -q FETCH_HEAD
    fi
    export TKP_INCLUDE=$platform/include
fi

fonts=$(FONT_LIBRARIES_HVF=disabled "$PWD/Darwin/Scripts/build-font-libraries.sh" "$target")
export PKG_CONFIG_PATH="$fonts${PKG_CONFIG_PATH:+:$PKG_CONFIG_PATH}"
fonts=$(dirname "$fonts")

for name in "${frameworks[@]}"; do
    FRAMEWORK_TARGET=$target "$PWD/Darwin/Scripts/build-implemented-framework.sh" "$name" "$build"
done

# The libraries alone: programs are not built against these.
for bundle in "$build"/*.framework; do
    name=$(basename "$bundle" .framework)
    mkdir "$out/$name.framework"
    cp "$bundle/$name" "$out/$name.framework/$name"
done

# The font libraries, found beside Core Text's engine wherever the runtime is.
engine=$out/CoreTextPrivate.framework
rename=$(darwin_find install_name_tool)
libraries=(libfontconfig.1.dylib libfreetype.6.dylib libharfbuzz.0.dylib)
for library in "${libraries[@]}"; do
    cp -L "$fonts/$library" "$engine/$library"
    chmod u+w "$engine/$library"
    "$rename" -id "@loader_path/$library" "$engine/$library" 2>/dev/null
done
for file in "$engine/CoreTextPrivate" "${libraries[@]/#/$engine/}"; do
    for library in "${libraries[@]}"; do
        "$rename" -change "$fonts/$library" "@loader_path/$library" "$file" 2>/dev/null
    done
    codesign --force --sign - "$file" 2>/dev/null
    if otool -L "$file" | tail -n +2 | grep -F "$PWD"; then
        echo "$file links a library of the build directory" >&2
        exit 1
    fi
    if otool -L "$file" | tail -n +2 | grep -F libhvf; then
        echo "$file links libhvf, which has no provider" >&2
        exit 1
    fi
done
echo "$out"

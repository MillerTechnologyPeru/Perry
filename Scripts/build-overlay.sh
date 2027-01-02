#!/bin/bash
# Builds a Swift overlay on a Mac with Xcode, as libswift<Module>.dylib in
# the directory given: the Swift runtime's (PERRY_SWIFT_RUNTIME), where the
# loader looks up a framework's Swift symbols.
#
# Perry's own overlays, those over a framework Perry's providers implement
# (Overlays/<Module>), are built here: Overlays/<Module>/Sources compiled as
# the Swift module <Module> over the SDK's Objective-C or C headers of the
# same name, as Apple builds its overlays, for iOS arm64 with library
# evolution. So is the Swift API darwin-frameworks keeps in a framework of
# its own (Darwin/Frameworks/<Module>/Sources/Overlay, with the framework's
# swiftc-flags), where the loader looks for it in a library of this name:
# WebKit's. Every other overlay is darwin-frameworks' (Darwin/Overlays/<Module>),
# built by its own Scripts/build-overlay.sh, with PERRY_OVERLAY_PLATFORM and
# PERRY_OVERLAY_TARGET passed on as its OVERLAY_PLATFORM and OVERLAY_TARGET.
#
# An overlay of additions (<Module>/module-name names the module it adds to)
# is Swift API newer than that module's overlay: it is compiled as that
# module, for its symbols, and linked as libswift<Name>.dylib, which the
# loader looks in after the module's overlay.
#
# Usage: [PERRY_OVERLAY_PLATFORM=macosx] [PERRY_OVERLAY_TARGET=<triple>] Scripts/build-overlay.sh <Module> [output directory]
#   default output: .build/perry-swift-runtime
set -eu
cd "$(dirname "$0")/.."
. Scripts/darwin-toolchain.sh
[ $# -ge 1 ] || { echo "usage: $0 <Module> [output directory]" >&2; exit 1; }

module=$1
out=${2:-.build/perry-swift-runtime}
src=Overlays/$module
swift_sources=$src/Sources
if [ ! -d "$src/Sources" ] && [ -d "Darwin/Frameworks/$module/Sources/Overlay" ]; then
    # Its include directory is the framework's own headers, not additions to the SDK's.
    src=Darwin/Frameworks/$module
    swift_sources=$src/Sources/Overlay
elif [ ! -d "$src/Sources" ]; then
    [ -d "Darwin/Overlays/$module/Sources" ] || { echo "$module: no overlay in Overlays, Darwin/Overlays or Darwin/Frameworks" >&2; exit 1; }
    mkdir -p "$out"
    out=$(cd "$out" && pwd)
    exec env ${PERRY_OVERLAY_PLATFORM:+OVERLAY_PLATFORM=$PERRY_OVERLAY_PLATFORM} \
        ${PERRY_OVERLAY_TARGET:+OVERLAY_TARGET=$PERRY_OVERLAY_TARGET} \
        Darwin/Scripts/build-overlay.sh "$module" "$out"
fi
work=.build/perry-overlays/$module
swift_module=$module
[ -f "$src/module-name" ] && swift_module=$(tr -d '[:space:]' < "$src/module-name")
# A macOS overlay (<Module>/platform says macosx) is built over the
# macOS SDK, for Mac apps; PERRY_OVERLAY_PLATFORM=macosx builds any other
# for them too (CryptoKit for a Mac app's runtime directory).
platform=iphoneos
[ -f "$src/platform" ] && platform=$(tr -d '[:space:]' < "$src/platform")
platform=${PERRY_OVERLAY_PLATFORM:-$platform}
sdk=$(darwin_sdk "$platform")
target=arm64-apple-ios18.0
[ "$platform" = macosx ] && target=arm64-apple-macos15.0
# PERRY_OVERLAY_TARGET names another: x86_64-apple-macos15.0 for a Mac app
# on x86_64, x86_64-apple-ios18.0-macabi for a Mac Catalyst one.
target=${PERRY_OVERLAY_TARGET:-$target}
# The macOS provider exposes WKWebView. Keep the separate iOS WebPage
# overlay and its SwiftUI companion on the existing build path.
case "$module:$target" in
    WebKit:*-apple-macos*) swift_sources=Overlays/WebKit/macOS ;;
esac
mkdir -p "$work" "$out"

# Declarations the SDK's public headers lack, in <Module>/include.
includes=()
[ "$swift_sources" = "$src/Sources" ] && [ -d "$src/include" ] && includes=(-I "$src/include")

# Compiler flags of the module's own, one per line, in <Module>/swiftc-flags.
# $PLATFORM_DIR in one is the SDK's platform directory, the selected
# Xcode's (XCTest's frameworks are there, not in the SDK).
platform_dir=$(darwin_platform_path "$platform")
flags=()
if [ -f "$src/swiftc-flags" ]; then
    while IFS= read -r flag; do [ -n "$flag" ] && flags+=("${flag//\$PLATFORM_DIR/$platform_dir}"); done < "$src/swiftc-flags"
fi

# AppKit resolves named resources through the same DeveloperToolsSupport
# implementation used by SwiftUI. Its private interface exposes the name
# and bundle without assuming the layout of either resource value.
if [ "$module" = AppKit ]; then
    PERRY_OVERLAY_PLATFORM="$platform" PERRY_OVERLAY_TARGET="$target" \
        Scripts/build-framework.sh DeveloperToolsSupport "$out" >/dev/null
    flags+=(-I .build/perry-frameworks -F "$out" -framework DeveloperToolsSupport)
fi

# The modules in <Module>/SDKInterfaces, one a line, are parts of others as
# the SDK's interfaces have it (SwiftUICore of SwiftUI), which the compiler
# lets no source file import, nor the linker link to any library but those
# its stub names. Each is read from copies that don't say so.
if [ -f "$src/SDKInterfaces" ]; then
    triple=$(printf '%s' "$target" | sed -E 's/(ios|macos)[0-9.]+/\1/')
    while IFS= read -r name; do
        [ -n "$name" ] || continue
        interfaces=$sdk/System/Library/Frameworks/$name.framework/Modules/$name.swiftmodule
        interface=$interfaces/$triple.swiftinterface
        [ -f "$interface" ] || interface=$interfaces/${triple/#arm64-/arm64e-}.swiftinterface
        [ -f "$interface" ] || { echo "$interface: no such interface in the SDK" >&2; exit 1; }
        mkdir -p "$work/interfaces/$name.swiftmodule"
        sed 's/ -public-module-name [^ ]*//; s/-target arm64e-/-target arm64-/' "$interface" \
            > "$work/interfaces/$name.swiftmodule/$triple.swiftinterface"
        mkdir -p "$work/stubs/$name.framework"
        awk '/^[a-z]/ { skip = /^allowable-clients:/ } !skip' \
            "$sdk/System/Library/Frameworks/$name.framework/$name.tbd" > "$work/stubs/$name.framework/$name.tbd"
    done < "$src/SDKInterfaces"
    flags+=(-I "$work/interfaces" -Xlinker "-F$work/stubs")
fi

# Mac Catalyst's frameworks and Swift modules are under the macOS SDK's
# System/iOSSupport, where its libraries are installed too.
install=/usr/lib/swift
c_flags=()
case $target in *-macabi)
    install=/System/iOSSupport/usr/lib/swift
    support=$sdk/System/iOSSupport
    c_flags=(-isystem "$support/usr/include" -iframework "$support/System/Library/Frameworks")
    flags+=(-Fsystem "$support/System/Library/Frameworks" -I "$support/usr/lib/swift" -L "$support/usr/lib/swift"
            -Xcc -isystem -Xcc "$support/usr/include" -Xcc -iframework -Xcc "$support/System/Library/Frameworks") ;;
esac

# A module of libSystem's headers (os) has no framework to link.
framework=()
for dir in "$sdk/System/Library/Frameworks" "$sdk/System/iOSSupport/System/Library/Frameworks"; do
    [ -d "$dir/$swift_module.framework" ] && framework=(-framework "$swift_module")
done

sources=()
while IFS= read -r file; do sources+=("$file"); done < <(find "$swift_sources" -name '*.swift' | sort)

# C in <Module>/Sources, for what Swift cannot call itself (a C
# function's variadic arguments), linked into the same library.
objects=()
while IFS= read -r file; do
    object=$work/$(basename "${file%.c}").o
    darwin_clang "$platform" -target "$target" -isysroot "$sdk" -O2 -fPIC ${c_flags[@]+"${c_flags[@]}"} -c "$file" -o "$object"
    objects+=("$object")
done < <(find "$swift_sources" -name '*.c' | sort)

darwin_swiftc "$platform" -target "$target" -sdk "$sdk" \
    -module-name "$swift_module" -parse-as-library -import-underlying-module \
    -enable-library-evolution -swift-version 5 -O -wmo \
    -emit-library -emit-module -emit-module-path "$work/$swift_module.swiftmodule" \
    ${includes[@]+"${includes[@]}"} ${flags[@]+"${flags[@]}"} "${sources[@]}" ${objects[@]+"${objects[@]}"} ${framework[@]+"${framework[@]}"} \
    -Xlinker -install_name -Xlinker "$install/libswift$module.dylib" \
    -o "$out/libswift$module.dylib"
echo "$out/libswift$module.dylib"

#!/bin/bash
# Builds one of SwiftUI's cross-import overlays with Xcode's SDKs: the Swift
# framework a framework's SwiftUI API is in (_MapKit_SwiftUI's Map,
# _StoreKit_SwiftUI's store views and the like), for iOS arm64, as
# <Module>.framework/<Module> in the directory given, the Swift runtime's
# (PERRY_SWIFT_RUNTIME). Scripts/build-swiftui.sh builds SwiftUI first.
#
# darwin-frameworks' overlays (Darwin/Frameworks/<Module>) are built by its
# Scripts/build-swiftui-overlay.sh, in SwiftUI's package, against the
# SwiftUI build-swiftui.sh had it build (CONFIGURATION names that build's
# configuration, release by default, as Scripts/build-swift-overlays.sh
# builds it). Perry's own (Overlays/<Module>) are compiled here against the
# SDK's SwiftUI, as apps are, and linked to Perry's SwiftUI.framework, so a
# symbol it lacks fails the link instead of the app's launch.
#
# Usage: [CONFIGURATION=release] Scripts/build-swiftui-overlay.sh <Module> [output directory]
#   default output: .build/perry-swift-runtime
set -eu
cd "$(dirname "$0")/.."
. Scripts/darwin-toolchain.sh
[ $# -ge 1 ] || { echo "usage: $0 <Module> [output directory]" >&2; exit 1; }

module=$1
out=${2:-.build/perry-swift-runtime}
mkdir -p "$out"
out=$(cd "$out" && pwd)
sdk=$(darwin_sdk iphoneos)
target=arm64-apple-ios18.0
[ -e "$out/SwiftUI.framework/SwiftUI" ] || {
    echo "build Perry's SwiftUI first: CONFIGURATION=release Scripts/build-swiftui.sh" >&2
    exit 1
}

if [ ! -d "Overlays/$module/Sources" ]; then
    [ -d "Darwin/Frameworks/$module/Sources" ] || { echo "$module: no overlay in Overlays or Darwin/Frameworks" >&2; exit 1; }
    # Beside the SwiftUI.framework darwin-frameworks built, where
    # build-swiftui.sh left it.
    built=$PWD/.build/perry-swiftui/$target/out
    OVERLAY_TARGET=$target CONFIGURATION=${CONFIGURATION:-release} \
        Darwin/Scripts/build-swiftui-overlay.sh "$module" "$built" >/dev/null
    rm -rf "$out/$module.framework"
    cp -R "$built/$module.framework" "$out/$module.framework"
    echo "$out/$module.framework/$module"
    exit 0
fi

src=Overlays/$module
mkdir -p "$out/$module.framework"
darwin_swiftc iphoneos -target "$target" -sdk "$sdk" -module-name "$module" -parse-as-library \
    -enable-library-evolution -swift-version 5 -O -suppress-warnings \
    -Xfrontend -disable-autolink-framework -Xfrontend SwiftUI \
    -emit-library $(find "$src/Sources" -name '*.swift' | sort) \
    "$out/SwiftUI.framework/SwiftUI" -framework UIKit \
    -Xlinker -install_name -Xlinker "/System/Library/Frameworks/$module.framework/$module" \
    -Xlinker -not_for_dyld_shared_cache \
    -o "$out/$module.framework/$module"
echo "$out/$module.framework/$module"

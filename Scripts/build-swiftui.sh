#!/bin/bash
# Builds Perry's SwiftUI on a Mac with Xcode: darwin-frameworks'
# SwiftUI.framework (Darwin/Frameworks/SwiftUI, with SwiftUICore,
# AttributeGraph and RenderBox), built by Darwin/Scripts/build-swiftui.sh for
# iOS, macOS or Mac Catalyst with library evolution, so apps built against
# Apple's bind to it by the same Swift symbols. That script links two
# libraries, SwiftUI and the SwiftUICore it re-exports, which has the core
# types (Text, Color), the attribute graph and the renderer. They are
# installed as SwiftUI.framework/SwiftUI and SwiftUICore.framework/SwiftUICore
# in the directory given, the Swift runtime's (PERRY_SWIFT_RUNTIME), where the
# loader finds frameworks with Swift code.
#
# darwin-frameworks links both to the DeveloperToolsSupport.framework it
# builds beside them, by the install name the SDK's has. Perry's
# DeveloperToolsSupport is the framework apps link to
# (Scripts/build-framework.sh, from the same sources), so each is linked
# to that by its install name, and they share one copy of its types.
#
# Usage: Scripts/build-swiftui.sh [output directory]
#   default output: .build/perry-swift-runtime
#   PERRY_OVERLAY_PLATFORM and PERRY_OVERLAY_TARGET name another SDK and
#   target, as for Scripts/build-overlay.sh: macosx and
#   x86_64-apple-ios18.0-macabi for a Mac Catalyst app on x86_64.
#   CONFIGURATION=release builds optimized (default debug).
set -eu
cd "$(dirname "$0")/.."
. Scripts/darwin-toolchain.sh

root=$PWD
out=${1:-.build/perry-swift-runtime}
case $out in /*) ;; *) out=$root/$out ;; esac
target=${PERRY_OVERLAY_TARGET:-arm64-apple-ios18.0}
platform=${PERRY_OVERLAY_PLATFORM:-iphoneos}
work=$root/.build/perry-swiftui/$target
mkdir -p "$out" "$work"

# Perry's DeveloperToolsSupport, built first unless it is there and newer
# than its sources.
dts=$out/DeveloperToolsSupport.framework/DeveloperToolsSupport
if [ ! -f "$dts" ] || [ -n "$(find Darwin/Frameworks/DeveloperToolsSupport -newer "$dts" -print -quit)" ]; then
    Scripts/build-framework.sh DeveloperToolsSupport "$out" >/dev/null
fi

rm -rf "$work/out"
builder=Darwin/Scripts/build-swiftui.sh
case $target in x86_64-apple-macos*)
    # SwiftUI's package collects files from its own target directory. Stage
    # just that package and keep its sibling frameworks and cache in place.
    mkdir -p Darwin/.build
    stage=$(mktemp -d "${TMPDIR:-/tmp}/perry-swiftui.XXXXXXXX")
    trap 'rm -rf "$stage"' EXIT
    ln -s "$root/Darwin/Scripts" "$stage/Scripts"
    ln -s "$root/Darwin/.build" "$stage/.build"
    mkdir "$stage/Frameworks"
    for framework in "$root"/Darwin/Frameworks/*; do
        [ "${framework##*/}" = SwiftUI ] || ln -s "$framework" "$stage/Frameworks/"
    done
    cp -R Darwin/Frameworks/SwiftUI "$stage/Frameworks/"
    sources=$stage/Frameworks/SwiftUI/Sources/SwiftUI
    patch -s -d "$sources" -p0 < Overlays/SwiftUI/window-scenes.patch
    patch -s -d "$sources" -p0 < Overlays/SwiftUI/search-grid.patch
    cp Overlays/SwiftUI/Sources/*.swift "$sources/Compat/"
    builder=$stage/Scripts/build-swiftui.sh ;;
esac
OVERLAY_PLATFORM=$platform OVERLAY_TARGET=$target "$builder" "$work/out"

# The libraries alone. SwiftUICore's module interface stays in the build
# directory: a compile that searches the runtime's frameworks
# (Scripts/build-overlay.sh, for AppKit) could read it in place of the SDK's.
to=$(otool -D "$dts" | sed -n 2p)
for name in SwiftUICore SwiftUI; do
    rm -rf "$out/$name.framework"
    cp -R "$work/out/$name.framework" "$out/$name.framework"
    rm -rf "$out/$name.framework/Modules"
    binary=$out/$name.framework/$name
    from=$(otool -L "$binary" | awk '/\/DeveloperToolsSupport\.framework\// {print $1}')
    [ -n "$from" ] || { echo "$binary: no DeveloperToolsSupport.framework to relink" >&2; exit 1; }
    [ "$from" = "$to" ] || install_name_tool -change "$from" "$to" "$binary" 2>/dev/null
    codesign -f -s - "$binary" 2>/dev/null
    echo "$binary (DeveloperToolsSupport: $to)"
done

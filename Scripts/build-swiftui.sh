#!/bin/bash
# Builds Perry's SwiftUI on a Mac with Xcode: Darwin/SwiftUI, OpenSwiftUI
# made to stand in for Apple's SwiftUI.framework. Its packages are built for
# iOS, macOS and Mac Catalyst with library evolution under SwiftUI's ABI names, so apps built
# against Apple's bind to it by the same Swift symbols, and linked into
# SwiftUI.framework/SwiftUI in the directory given, the Swift runtime's
# (PERRY_SWIFT_RUNTIME), where the loader finds frameworks with Swift code.
#
# Usage: Scripts/build-swiftui.sh [output directory]
#   default output: .build/perry-swift-runtime
#   CONFIGURATION=release builds optimized (default debug).
set -eu
cd "$(dirname "$0")/.."
[ "$(uname)" = Darwin ] || { echo "needs macOS with Xcode" >&2; exit 1; }

root=$PWD
out=${1:-.build/perry-swift-runtime}
case $out in /*) ;; *) out=$root/$out ;; esac
work=$root/.build/perry-swiftui
configuration=${CONFIGURATION:-debug}
# PERRY_OVERLAY_PLATFORM and PERRY_OVERLAY_TARGET name another SDK and
# target, as for Scripts/build-overlay.sh: macosx and
# x86_64-apple-ios18.0-macabi for a Mac Catalyst app on x86_64, whose
# frameworks and Swift modules are under the macOS SDK's System/iOSSupport.
platform=${PERRY_OVERLAY_PLATFORM:-iphoneos}
sdk=$(xcrun --sdk "$platform" --show-sdk-path)
target=${PERRY_OVERLAY_TARGET:-arm64-apple-ios18.0}
# The SDK's interfaces are arm64e's for arm64, and named without versions.
interface=$(echo "$target" | sed -E 's/(ios|macos)[0-9.]+/\1/')
sdk_interface=$(echo "$interface" | sed 's/^arm64-/arm64e-/')
frameworks=$sdk/System/Library/Frameworks
catalyst=() spm_system=(--build-system native) spm_target=(--triple "$target" --sdk "$sdk")
install= ui_framework=UIKit swiftui_path=SwiftUI cpu_cc= cpu_swift=
export OPENSWIFTUI_NO_TESTS=1
case $target in arm64-*)
    # SwiftPM dependencies with older deployment targets can pull in Xcode's
    # Swift 5.6 compatibility library, which uses Armv8.1 atomics. Perry
    # supplies the current Swift runtime on all of these targets.
    cpu_cc=', "-mcpu=apple-a7"'
    cpu_swift=', "-target-cpu", "apple-a7", "-disable-autolinking-runtime-compatibility"'
    spm_target+=(-Xswiftc -target-cpu -Xswiftc apple-a7 -Xswiftc -disable-autolinking-runtime-compatibility
                -Xcc -mcpu=apple-a7 -Xcxx -mcpu=apple-a7) ;;
esac
case $target in
*-macos*)
    ui_framework=AppKit
    swiftui_path=Versions/A/SwiftUI ;;
*-macabi)
    support=$sdk/System/iOSSupport
    install=/System/iOSSupport
    swiftui_path=Versions/A/SwiftUI
    frameworks=$support/System/Library/Frameworks
    mkdir -p "$work"
    # SwiftPM's default build system builds swift-syntax for the target
    # alone here, and the macro plugin, a host tool, then lacks it. The
    # native one builds every target for the host too while the package
    # has its macros' tests, so they are left out.
    # System/iOSSupport's search paths go in a destination file, which
    # covers the target's compiles alone: given as -Xcc they would reach the
    # host tools' builds too, where its UIKit meets the Mac's AppKit.
    cat > "$work/destination-$target.json" <<JSON
{
  "version": 1,
  "sdk": "$sdk",
  "toolchain-bin-dir": "$(dirname "$(xcrun -f swiftc)")",
  "target": "$target",
  "extra-cc-flags": ["-iframework", "$frameworks", "-isystem", "$support/usr/include"$cpu_cc],
  "extra-cpp-flags": ["-iframework", "$frameworks", "-isystem", "$support/usr/include"$cpu_cc],
  "extra-swiftc-flags": ["-Fsystem", "$frameworks", "-I", "$support/usr/lib/swift"$cpu_swift]
}
JSON
    spm_target=(--destination "$work/destination-$target.json")
    # The Mac's libAccessibility lacks iOS's hover text setting, which the
    # loader binds where the library is loaded. AppKit's view classes, which
    # NSHostingView and NSViewRepresentable name, and NSImage, which
    # Image(nsImage:) takes (AppKitViews.h), are bound in a Mac app the same
    # way: AppKit can't be linked here.
    appkit_classes=()
    for class in NSResponder NSView NSViewController NSImage; do
        appkit_classes+=(-Xlinker -U -Xlinker "_OBJC_CLASS_\$_$class" -Xlinker -U -Xlinker "_OBJC_METACLASS_\$_$class")
    done
    catalyst=(-Fsystem "$frameworks" -I "$support/usr/lib/swift" -L "$support/usr/lib/swift" -L "$support/usr/lib"
              -Xlinker -U -Xlinker __AXSHoverTextEnabled "${appkit_classes[@]}") ;;
esac
packages=$root/Darwin/SwiftUI
interfaces=$work/sdk-$target
mkdir -p "$interfaces" "$out/SwiftUI.framework"

# The remaining vendored packages keep only MIT-licensed sources.
# Restore their other sources from the commits the copies were taken from.
source_repository() ( # package url commit
    local repository=$work/upstream/$1
    [ -e "$repository/.git" ] || git init -q "$repository" || exit
    git -C "$repository" cat-file -e "$3^{commit}" 2>/dev/null ||
        git -C "$repository" fetch -q --depth 1 "$2" "$3" || exit
    printf '%s\n' "$repository"
)

stage_openswiftui() (
    set -o pipefail
    local commit=6c0ba6bd6e2f613fccb56807a5df07b46b182413
    local repository staging
    repository=$(source_repository OpenSwiftUI https://github.com/MillerTechnologyPeru/OpenSwiftUI.git "$commit")
    staging=$(mktemp -d "$packages/.OpenSwiftUI.XXXXXX")
    trap 'rm -rf "$staging"' EXIT
    git -C "$repository" archive "$commit" | tar -xf - -C "$staging"
    git -C "$staging" --git-dir="$repository/.git" --work-tree="$staging" \
        apply --whitespace=nowarn "$packages/OpenSwiftUI-Perry.patch"
    # These unused shims were left out of Perry's OpenSwiftUI package.
    rm -r "$staging/Sources/OpenSwiftUI_SPI/Shims/dyld" "$staging/Sources/OpenSwiftUI_SPI/Shims/kdebug"
    ln -s ../../../../../../Sources/PerryScrollPhysics/ScrollPhysics.swift \
        "$staging/Sources/OpenSwiftUI/Perry/ScrollPhysics.swift"
    rm -rf "$packages/OpenSwiftUI"
    mv "$staging" "$packages/OpenSwiftUI"
)

fetch() { # directory url commit
    [ -e "$1/.perry-commit" ] && [ "$(cat "$1/.perry-commit")" = "$3" ] && return
    rm -rf "$1"; mkdir -p "$1"
    git -C "$1" init -q
    git -C "$1" fetch -q --depth 1 "$2" "$3"
    git -C "$1" checkout -q FETCH_HEAD
    echo "$3" > "$1/.perry-commit"
}
restore() { # package url commit paths...
    local package=$1 url=$2 commit=$3 repository
    shift 3
    repository=$(source_repository "$package" "$url" "$commit")
    git --git-dir="$repository/.git" --work-tree="$packages/$package" checkout -q "$commit" -- "$@"
}
stage_openswiftui
fetch "$packages/Compute/Submodules/swift-runtime-headers" \
    https://github.com/jcmosc/swift-runtime-headers.git 626688ce65f43a83d5822532e1c9e85f92e21106
fetch "$packages/OpenAttributeGraph/Checkouts/swift" \
    https://github.com/OpenSwiftUIProject/swift-runtime-headers.git 42c0a0f7b02cc040c5a537fc5c577ca9b884dff8
restore OpenAttributeGraph https://github.com/OpenSwiftUIProject/OpenAttributeGraph.git d4d237676e48356b292eb5b15936d4d7de4198c2 \
    Sources/SwiftCorelibs Sources/SwiftBridging/SwiftBridging.h \
    Sources/OpenAttributeGraphCxx/include/OpenAttributeGraph/OAGTargetConditionals.h \
    Sources/OpenAttributeGraphCxx/include/OpenAttributeGraph/Private/CFRuntime.h
restore OpenRenderBox https://github.com/OpenSwiftUIProject/OpenRenderBox.git 905042eddc7c86d8f0a4c7a1a14c53e8e9e495f2 \
    Sources/OpenRenderBoxCxx/Base/ORBTargetConditionals.h
restore Compute https://github.com/OpenSwiftUIProject/Compute.git 41ecaef85f8bd3f73c3ee42a253cc603fd8df0fe \
    Sources/SwiftCorelibsCoreFoundation Sources/Utilities/include/Utilities/SwiftBridging.h \
    Sources/ComputeCxx/internalInclude/CoreFoundationPrivate/CFRuntime.h \
    Sources/ComputeCxx/include/ComputeCxx/IAGTargetConditionals.h

# The SDK's UIKit interface imports SwiftUICore, which would bring in
# Apple's SwiftUI types beside these; this copy leaves it out, with the one
# protocol that needs it.
if [ "$ui_framework" = UIKit ]; then
uikit=$interfaces/UIKit.swiftmodule
mkdir -p "$uikit"
python3 -I - "$frameworks/UIKit.framework/Modules/UIKit.swiftmodule/$sdk_interface.swiftinterface" \
    "$uikit/$interface.swiftinterface" <<'PY'
import re, sys
s = open(sys.argv[1]).read()
s = s.replace("\nimport SwiftUICore\n", "\n", 1)
s = re.sub(r'@available\(iOS 17\.0, tvOS 17\.0, \*\)\n(@_originallyDefinedIn[^\n]*\n)+(@available[^\n]*\n)*'
           r'public protocol UITraitBridgedEnvironmentKey[^}]*\}\n', '', s)
assert "SwiftUICore" not in s
s = s.replace("-target arm64e-apple-ios", "-target arm64-apple-ios")
open(sys.argv[2], "w").write(s)
PY
fi

# Mac Catalyst's UIKit brings in AppKit's Swift module, which imports
# SwiftUICore too and uses nothing of it.
case $target in *-macabi|*-macos*)
    mkdir -p "$interfaces/AppKit.swiftmodule"
    grep -v '^import SwiftUICore$' "$sdk/System/Library/Frameworks/AppKit.framework/Modules/AppKit.swiftmodule/$sdk_interface.swiftinterface" \
        | sed 's/-target arm64e-apple-/-target arm64-apple-/' \
        > "$interfaces/AppKit.swiftmodule/$interface.swiftinterface" ;;
esac

# Perry's DeveloperToolsSupport (Scripts/build-framework.sh), in place of
# the SDK's: SwiftUI reads its resources' names and bundles through Perry's
# SPI. It is built first unless this target's interface and the framework
# in the output directory, which SwiftUI links, are there and newer than
# its sources.
dts=.build/perry-frameworks/DeveloperToolsSupport.swiftmodule
dts_binary=$out/DeveloperToolsSupport.framework/DeveloperToolsSupport
if [ ! -f "$dts/$interface.swiftinterface" ] || [ ! -f "$dts_binary" ] ||
   [ -n "$(find Darwin/DeveloperToolsSupport -newer "$dts_binary" -print -quit)" ]; then
    Scripts/build-framework.sh DeveloperToolsSupport "$out"
fi
rm -rf "$interfaces/DeveloperToolsSupport.swiftmodule"
cp -R "$dts" "$interfaces/DeveloperToolsSupport.swiftmodule"

# The SDK's Observation interface leaves out the SPI SwiftUI tracks views'
# reads with, which libswiftObservation exports; this copy declares it, as
# Swift's Observation sources do.
observation=$interfaces/Observation.swiftmodule
mkdir -p "$observation"
python3 -I - "$sdk/usr/lib/swift/Observation.swiftmodule/$sdk_interface.swiftinterface" \
    "$observation/$interface.swiftinterface" <<'PY'
import sys
s = open(sys.argv[1]).read()
anchor = "public struct ObservationTracking : Swift::Sendable {\n"
assert s.count(anchor) == 1
s = s.replace(anchor, anchor + """  @_spi(SwiftUI) public struct _AccessList : Swift::Sendable {
  }
  @_spi(SwiftUI) public static func _installTracking(_ tracking: Observation::ObservationTracking, willSet: (@Sendable (Observation::ObservationTracking) -> Swift::Void)? = nil, didSet: (@Sendable (Observation::ObservationTracking) -> Swift::Void)? = nil)
  @_spi(SwiftUI) public static func _installTracking(_ list: Observation::ObservationTracking._AccessList, onChange: @escaping @Sendable () -> Swift::Void)
  @_spi(SwiftUI) public init(_ list: Observation::ObservationTracking._AccessList?)
  @_spi(SwiftUI) public func cancel()
  @_spi(SwiftUI) public var changed: Swift::AnyKeyPath? {
    get
  }
""", 1)
s = s.replace("-target arm64e-apple-", "-target arm64-apple-")
open(sys.argv[2], "w").write(s)
PY

# OpenSwiftUI's package settings: local packages, Compute for the attribute
# graph, no private frameworks, and SwiftUI's ABI. Preserve the private
# imports setting so the compiler still emits the corresponding ABI symbols.
export OPENSWIFTUI_USE_LOCAL_DEPS=1 OPENRENDERBOX_USE_LOCAL_DEPS=1 \
    OPENATTRIBUTEGRAPH_USE_LOCAL_DEPS=1 OPENCOREGRAPHICS_USE_LOCAL_DEPS=1 \
    OPENSWIFTUI_RENDERBOX=0 OPENRENDERBOX_RENDERBOX=0 \
    OPENSWIFTUI_LINK_COREUI=0 OPENSWIFTUI_LINK_COREMATERIAL=0 OPENSWIFTUI_LINK_CORESVG=0 OPENSWIFTUI_LINK_SFSYMBOLS=0 \
    OPENSWIFTUI_LINK_SYMBOLS=0 OPENSWIFTUI_LINK_FEATUREFLAGS=0 \
    OPENSWIFTUI_LINK_BACKLIGHTSERVICES=0 OPENSWIFTUI_LINK_GESTURES=0 \
    OPENSWIFTUI_OPENATTRIBUTESHIMS_COMPUTE=1 OPENATTRIBUTEGRAPH_COMPUTE=1 \
    OPENSWIFTUI_ENABLE_PRIVATE_IMPORTS=1 \
    OPENSWIFTUI_LIBRARY_EVOLUTION=1 OPENSWIFTUI_AS_SWIFTUI=1

# Each target's object file, linked below, is written anew by the build;
# those of targets no longer built are cleared first.
products=$(cd "$packages/OpenSwiftUI" && swift build ${spm_system[@]+"${spm_system[@]}"} -c "$configuration" --scratch-path "$work/spm" \
    "${spm_target[@]}" --show-bin-path)
rm -f "$products"/*.o
(cd "$packages/OpenSwiftUI" && swift build ${spm_system[@]+"${spm_system[@]}"} -c "$configuration" --scratch-path "$work/spm" \
    "${spm_target[@]}" -Xswiftc -I -Xswiftc "$interfaces" --product OpenSwiftUI)
# The native build system leaves out Compute's C++ targets that nothing
# imports as a module; they are built by name.
if [ ${#spm_system[@]} -gt 0 ]; then
    for each in Platform Utilities; do
        (cd "$packages/OpenSwiftUI" && swift build "${spm_system[@]}" -c "$configuration" --scratch-path "$work/spm" \
            "${spm_target[@]}" -Xswiftc -I -Xswiftc "$interfaces" --target "$each")
    done
fi

# Every package's objects in one image; libswiftDemangle, which the iOS SDK
# does not ship, links through a stub of the exports Compute uses, and
# DeveloperToolsSupport is Perry's.
# SwiftPM's native build system leaves each target's objects in its own
# directory, swift-syntax's (the macros', which are the host's) and those
# of targets left out among them.
objects=("$products"/*.o)
if [ ${#spm_system[@]} -gt 0 ]; then
    find "$products" -name '*.o' -path '*.build/*' | grep -Ev '/(Swift[A-Z][A-Za-z0-9]*|_[A-Za-z]+|[A-Za-z]*TestsSupport|OpenSwiftUIBridge)\.build/' \
        | sed 's/.*/"&"/' > "$work/objects-$target.txt"
    objects=("@$work/objects-$target.txt")
fi
link() { # extra linker arguments...
    xcrun --sdk "$platform" swiftc -target "$target" -sdk "$sdk" ${catalyst[@]+"${catalyst[@]}"} -emit-library "${objects[@]}" \
        -framework "$ui_framework" -framework CoreServices -framework QuartzCore -framework CoreText \
        -lAccessibility -lc++ -L "$packages/Stubs" -lswiftDemangle \
        "$out/DeveloperToolsSupport.framework/DeveloperToolsSupport" \
        -Xlinker -install_name -Xlinker "$install/System/Library/Frameworks/SwiftUI.framework/$swiftui_path" \
        -Xlinker -not_for_dyld_shared_cache -Xlinker -ObjC "$@" \
        -o "$out/SwiftUI.framework/SwiftUI"
}
link

# OpenSwiftUI's extensions on OpenSwiftUICore's types (EnvironmentValues,
# Text...) are another module's to the compiler, so their members mangle as
# extension members ("…ValuesVAAE10scenePhase…"). SwiftUICore's types are
# originally SwiftUI's, so SwiftUI's own extensions mangle as the type's
# members ("…ValuesV10scenePhase…", "…ColorVyACSo7UIColorCcfC"), and apps
# bind those names. Each such member gets that name too, where it demangles
# to the same declaration.
aliases=$work/aliases.txt
nm -gU "$out/SwiftUI.framework/SwiftUI" | awk '{print $3}' | python3 -I -c '
import re, subprocess, sys
pairs = []
symbols = sys.stdin.read().split()
# A name the image already defines (the core module declares the member
# too) is not aliased: it would be defined twice.
defined = set(symbols)
for symbol in symbols:
    match = re.match(r"^(_\$s7SwiftUI\d+[A-Za-z_0-9]*?[VCO])AAE(.+)$", symbol)
    if match and match.group(1) + match.group(2) not in defined:
        pairs.append((symbol, match.group(1) + match.group(2)))
def demangled(names):
    output = subprocess.run(["xcrun", "swift-demangle", "--compact"], input="\n".join(names),
                            capture_output=True, text=True).stdout
    return output.split("\n")[:len(names)]
original = demangled([a for a, _ in pairs])
alias = demangled([b for _, b in pairs])
for (a, b), x, y in zip(pairs, original, alias):
    if x.replace("(extension in SwiftUI):", "") == y:
        print(a, b)
# Members that take or return NSImage, declared with PerryNSImage (its
# runtime name is NSImage, but Swift mangles it by its own): each gets the
# name Mac apps bind, where it demangles to the same declaration.
appkit_names = ["_$s7SwiftUI5ImageV02nsC0ACSo7NSImageC_tcfC", "_$s7SwiftUI13ImageRendererC02nsC0So7NSImageCSgvg"]
perry = [s for s in symbols if "PerryNSImage" in s]
wanted = dict(zip(demangled(appkit_names), appkit_names))
for symbol, name in zip(perry, demangled(perry)):
    key = name.replace("(extension in SwiftUI):", "").replace("PerryNSImage", "NSImage")
    if key in wanted and wanted[key] not in defined:
        print(symbol, wanted[key])
' > "$aliases"
link -Xlinker -alias_list -Xlinker "$aliases"
# Also expose the versioned macOS path for loaders without framework-path fallback.
mkdir -p "$out/SwiftUI.framework/Versions/A"
ln -sfn ../../SwiftUI "$out/SwiftUI.framework/Versions/A/SwiftUI"
echo "$out/SwiftUI.framework/SwiftUI ($(wc -l < "$aliases" | tr -d ' ') same-module aliases)"

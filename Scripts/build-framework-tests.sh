#!/bin/bash
# Builds test programs of the Darwin frameworks (TunkiOS/frameworks) for
# macOS on Linux, with the frameworks they test and a Swift runtime directory
# to run them on, for Scripts/run-framework-tests.sh. A framework's
# Tests/*.swift is one command-line program that stops on its first failed
# check.
#
# It runs in the Docker/darwin-cross image of the frameworks checkout given,
# whose Scripts/build-frameworks-linux.py builds each framework named, with
# its overlay where it has one and what both need, over a sysroot that has
# Swift's standard library, the base overlays and Foundation already: the
# darwin-sysroot-overlays-macos-<arch> artifact of that repository's Build
# workflow, from the same commit as the checkout.
#
# The runtime directory has Swift's libraries and the overlays, and in
# NativeFrameworks each framework under test and the frameworks of the
# checkout that it links, as Mach-O, so that a test runs on them and not on
# the provider of the same name. Foundation, CoreFoundation and CoreGraphics
# are left out: those stay the providers. Combine, which Swift's Dispatch
# links, is there from the sysroot, also where the build has made one.
#
# Usage: Scripts/build-framework-tests.sh <frameworks checkout> <sysroot> <output directory> <arm64|x86_64> <framework>...
#   FRAMEWORK_TESTS_TARGET  the target, default <arch>-apple-macos26.0, which the sysroot's overlays are built for
#   TKP_INCLUDE             TunkiPlatform's C headers, for a Tests/MockPlatform.c;
#                           default .build/platform/include in the checkout
# The output directory gets built/ (the frameworks' build), tests/ (the
# programs, a log of each compile, and names.txt, what was asked for) and
# runtime/. It ends with 3, after building the rest, if a program does not
# build and nothing else went wrong.
set -euo pipefail

[ $# -ge 5 ] || { sed -n '2,29p' "$0" | sed 's/^# \{0,1\}//' >&2; exit 2; }
frameworks=$(cd "$1" && pwd)
sysroot=$(cd "$2" && pwd)
mkdir -p "$3"
out=$(cd "$3" && pwd)
arch=$4
shift 4
case $arch in arm64 | x86_64) ;; *) echo "$arch: not arm64 or x86_64" >&2; exit 2 ;; esac
target=${FRAMEWORK_TESTS_TARGET:-$arch-apple-macos26.0}
platform=${TKP_INCLUDE:-$frameworks/.build/platform/include}
# The frameworks that stay Perry's providers, whatever links them, and
# Combine, which stays the sysroot's: the one the sysroot's overlays were
# linked with.
providers=" Foundation CoreFoundation CoreGraphics Combine "

only=()
for name; do
    [ -n "$(ls "$frameworks/Frameworks/$name/Tests"/*.swift 2>/dev/null)" ] || {
        echo "$name: no Tests/*.swift in $frameworks/Frameworks/$name" >&2; exit 2; }
    only+=("$name")
    [ ! -d "$frameworks/Overlays/$name" ] || only+=("overlay:$name")
done

built=$out/built
python3 -u "$frameworks/Scripts/build-frameworks-linux.py" --sysroot "$sysroot" --output "$built" \
    --target "$target" --only "${only[@]}"

# The programs, compiled against the sysroot the build has left: the one
# given, with the headers, modules and link stubs of what was just built.
export DARWIN_SYSROOT=$built/MacOSX.sdk
# shellcheck source=/dev/null
. "$frameworks/Scripts/darwin-toolchain.sh"
tests=$out/tests
rm -rf "$tests"
mkdir -p "$tests"
printf '%s\n' "$@" > "$tests/names.txt"
flags=(-module-cache-path "$built/module-cache")
[ ! -d "$built/package-modules" ] || flags+=(-I "$built/package-modules")
# One framework's program, and its platform library if it has one.
build_tests() {
    local name=$1 file sources swift6=()
    sources=("$frameworks/Frameworks/$name/Tests"/*.swift)
    # Tests/Swift6/*.swift must also compile in the Swift 6 language mode;
    # they are then built into the program with the rest.
    for file in "$frameworks/Frameworks/$name/Tests/Swift6"/*.swift; do [ ! -f "$file" ] || swift6+=("$file"); done
    if [ ${#swift6[@]} -gt 0 ]; then
        darwin_swiftc macosx -typecheck -target "$target" -sdk "$DARWIN_SYSROOT" -swift-version 6 \
            "${flags[@]}" "${swift6[@]}" || return 1
    fi
    darwin_swiftc macosx -target "$target" -sdk "$DARWIN_SYSROOT" -swift-version 5 "${flags[@]}" \
        "${sources[@]}" ${swift6[@]+"${swift6[@]}"} -framework "$name" -o "$tests/${name}Tests" || return 1
    # A platform library for the test, which the framework opens in place of
    # the machine's when TKP_PLATFORM_LIBRARY names it.
    [ -f "$frameworks/Frameworks/$name/Tests/MockPlatform.c" ] || return 0
    [ -d "$platform" ] || { echo "no TunkiPlatform headers in $platform"; return 1; }
    darwin_clang macosx -target "$target" -isysroot "$DARWIN_SYSROOT" -dynamiclib -I "$platform" \
        "$frameworks/Frameworks/$name/Tests/MockPlatform.c" -o "$tests/lib${name}MockPlatform.dylib"
}
failed=()
for name; do
    log=$tests/$name.compile.log
    if build_tests "$name" > "$log" 2>&1; then
        echo "$name: built"
    else
        echo "$name: does not build" >&2
        grep -m 5 -A 3 'error:' "$log" >&2 || tail -n 20 "$log" >&2
        rm -f "$tests/${name}Tests" "$tests/lib${name}MockPlatform.dylib"
        failed+=("$name")
    fi
done

# The runtime: Swift's libraries and overlays beside one another, as
# /usr/lib/swift has them.
runtime=$out/runtime/platforms/macos
rm -rf "$out/runtime"
mkdir -p "$runtime/NativeFrameworks"
cp "$sysroot"/usr/lib/swift/*.dylib "$runtime/"
for library in "$built"/swift/*.dylib; do [ ! -f "$library" ] || cp "$library" "$runtime/"; done
# Combine, which the sysroot's Dispatch and Foundation overlays link, and
# which has no provider.
mkdir -p "$runtime/Combine.framework"
cp "$sysroot/System/Library/Frameworks/Combine.framework/Combine" "$runtime/Combine.framework/Combine"

# A framework of the build, and those of the build that it links.
otool=$(darwin_find otool)
placed=" "
place() {
    local name=$1 binary=$built/Frameworks/$1.framework/$1
    case "$providers$placed" in *" $name "*) return ;; esac
    [ -f "$binary" ] || return 0
    placed="$placed$name "
    mkdir -p "$runtime/NativeFrameworks/$name.framework"
    cp "$binary" "$runtime/NativeFrameworks/$name.framework/$name"
    links "$binary"
}
links() {
    local library list
    # On a line of its own: a failure of otool's must stop the script.
    list=$("$otool" -L "$1")
    while read -r library; do
        case $library in /System/Library/*.framework/*) place "${library##*/}" ;; esac
    done < <(printf '%s\n' "$list" | sed 1d | awk '{ print $1 }')
}
for name; do
    place "$name"
    [ ! -f "$tests/${name}Tests" ] || links "$tests/${name}Tests"
done
# The loader takes frameworks from NativeFrameworks only where AppKit is
# among them (select_native_frameworks). None of these programs links it, so
# an empty file stands for it: it is looked for, and never opened.
[ -e "$runtime/NativeFrameworks/AppKit.framework/AppKit" ] || {
    mkdir -p "$runtime/NativeFrameworks/AppKit.framework"
    : > "$runtime/NativeFrameworks/AppKit.framework/AppKit"
}
echo "as Mach-O:$placed"

[ ${#failed[@]} -eq 0 ] || { echo "do not build: ${failed[*]}" >&2; exit 3; }

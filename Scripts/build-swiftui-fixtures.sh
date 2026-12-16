#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
. Scripts/darwin-toolchain.sh

arch=$1
out=$2
source=Tests/Fixtures/SwiftUIHosting/main.swift

build() {
    local kind=$1 target=$2 platform=$3 sdk bundle executables
    shift 3
    sdk=$(darwin_sdk "$platform")
    bundle=$out/$kind/SwiftUIHosting.app
    executables=$bundle
    if [ "$kind" != ios ]; then
        executables=$bundle/Contents/MacOS
    fi
    mkdir -p "$executables"
    cat > "${executables%/MacOS}/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>SwiftUIHosting</string>
    <key>CFBundleIdentifier</key><string>org.perry.SwiftUIHosting</string>
    <key>CFBundleName</key><string>SwiftUIHosting</string>
    <key>CFBundlePackageType</key><string>APPL</string>
</dict>
</plist>
PLIST
    darwin_swiftc "$platform" -sdk "$sdk" -target "$target" -parse-as-library \
        "$@" "$source" -o "$executables/SwiftUIHosting"
    darwin_clang "$platform" -isysroot "$sdk" -target "$target" \
        Tests/Fixtures/SwiftUIHosting/late-load.c -o "$out/$kind/SwiftUILateLoad"
}

case $arch in
    arm64) build ios arm64-apple-ios18.0 iphoneos ;;
    x86_64) ;;
    *) exit 2 ;;
esac
build macos "$arch-apple-macos15.0" macosx
support=$(darwin_sdk macosx)/System/iOSSupport
build maccatalyst "$arch-apple-ios18.0-macabi" macosx \
    -Fsystem "$support/System/Library/Frameworks" -I "$support/usr/lib/swift"

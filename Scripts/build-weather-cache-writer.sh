#!/usr/bin/env bash
# Compile a cache writer against a locally supplied macOS Tahoe SDK.
set -euo pipefail

if [[ $# != 2 ]]; then
    echo "Usage: $0 <MacOSX SDK> <output directory>" >&2
    exit 2
fi

repo=$(cd "$(dirname "$0")/.." && pwd)
sdk=$(realpath "$1")
mkdir -p "$2"
output=$(realpath "$2")
source_dir="$repo/Overlays/WeatherKit/NativeCache"
support="$sdk/System/iOSSupport"
swiftc=${SWIFTC:-swiftc}
linker=${LD64:-ld64.lld}

flags=(
    -target x86_64-apple-ios18.0-macabi
    -sdk "$sdk"
    -resource-dir "$sdk/usr/lib/swift"
    -module-cache-path "$output/module-cache"
    -Fsystem "$support/System/Library/Frameworks"
    -Xcc -isystem -Xcc "$support/usr/include"
    -Xcc -iframework -Xcc "$support/System/Library/Frameworks"
)

# The module contains ABI declarations only. Do not link an object compiled
# from it. The native WeatherDaemon library supplies all implementations.
"$swiftc" -frontend -emit-module -parse-as-library -enable-library-evolution \
    -swift-version 5 -module-name WeatherDaemon "${flags[@]}" \
    "$source_dir/WeatherDaemon.swift" -o "$output/WeatherDaemon.swiftmodule"
"$swiftc" -frontend -emit-object -swift-version 5 -module-name WeatherCacheWriter \
    "${flags[@]}" -I "$output" "$source_dir/main.swift" -o "$output/main.o"
"$linker" -arch x86_64 -platform_version mac-catalyst 18.0 26.1 -syslibroot "$sdk" \
    -F"$sdk/System/Library/PrivateFrameworks" -F"$support/System/Library/Frameworks" \
    -L"$support/usr/lib/swift" -L"$sdk/usr/lib/swift" \
    -framework WeatherDaemon -framework Foundation -lSystem -lobjc \
    -lswiftCore -lswiftFoundation -lswiftObjectiveC \
    -o "$output/weather-cache-writer" "$output/main.o"

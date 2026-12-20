#!/bin/sh
# Builds BitPaint (github.com/steventroughtonsmith/BitPaint), a small Carbon
# program with a GetNextEvent loop, as an i386 application for
# Scripts/test-bitpaint.py. BitPaint has no license, so its source isn't in
# this repository: this fetches one commit of it into .build/bitpaint.
#
# Its resources are compiled by Rez, which runs on a Mac with Xcode: run
# `build-bitpaint.sh resources` there, and copy .build/bitpaint here if this
# is another computer. The compiler and linker are Xcode 3.2.6's, run under
# Perry. XCODE3, PERRY, PERRY32 and LD_LIBRARY_PATH are as for
# build-ppc-fixtures.sh.
#
# usage: build-bitpaint.sh resources   (on a Mac)
#        build-bitpaint.sh             (in the perry-dev image)
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
commit=d19d065
out=$root/.build/bitpaint
app=$out/BitPaint.app/Contents

[ -d "$out/src/.git" ] || git clone -q https://github.com/steventroughtonsmith/BitPaint.git "$out/src"
git -C "$out/src" checkout -q "$commit"
mkdir -p "$app/MacOS" "$app/Resources"

if [ "${1:-}" = resources ]; then
    # Its .r files include headers by their names from before frameworks.
    mkdir -p "$out/include"
    echo '#include <Carbon/Carbon.r>' > "$out/include/SysTypes.r"
    : > "$out/include/Types.r"
    : > "$out/include/Processes.r"
    cd "$out/src"
    xcrun Rez BitPaint.r Carbon.r Size.r -useDF -i "$out/include" -F Carbon -isysroot "$(xcrun --show-sdk-path)" \
        -o "$app/Resources/BitPaint.rsrc"
    echo "$app/Resources/BitPaint.rsrc"
    exit
fi
if [ ! -s "$app/Resources/BitPaint.rsrc" ]; then
    echo "BitPaint needs its resources: run Scripts/build-bitpaint.sh resources on a Mac" >&2
    exit 1
fi
xcode=${XCODE3:?set XCODE3 to the Developer directory of Xcode 3.2.6}
perry=${PERRY:-$root/.build/x86_64-host/debug/perry}
perry32=${PERRY32:-$root/.build/i386/bin/perry32}
sdk=$xcode/SDKs/MacOSX10.6.sdk
gcc=$xcode/usr/lib/gcc/i686-apple-darwin10/4.2.1

"$perry32" "$xcode/usr/libexec/gcc/i686-apple-darwin10/4.2.1/cc1" -quiet -isysroot "$sdk" -iprefix "$gcc/" \
    -isystem "$gcc/include" -D__DYNAMIC__ -D__MACH__ -DTARGET_API_MAC_CARBON=1 -mmacosx-version-min=10.4 \
    -mpascal-strings -w -fPIC -auxbase BitPaint "$out/src/BitPaint.c" -o "$out/BitPaint.s"
"$perry" "$xcode/usr/libexec/gcc/darwin/i386/as" -arch i386 -o "$out/BitPaint.o" "$out/BitPaint.s"
"$perry" "$xcode/usr/bin/ld" -arch i386 -macosx_version_min 10.4 -syslibroot "$sdk" -o "$app/MacOS/BitPaint" \
    "$sdk/usr/lib/crt1.o" "$out/BitPaint.o" -framework Carbon -framework ApplicationServices -lSystem "$gcc/libgcc.a"
cat > "$app/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>BitPaint</string>
<key>CFBundleIdentifier</key><string>com.highcaffeinecontent.BitPaint</string>
<key>CFBundleName</key><string>BitPaint</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleSignature</key><string>BITP</string>
</dict></plist>
PLIST
echo "$out/BitPaint.app"

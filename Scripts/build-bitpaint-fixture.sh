#!/bin/bash
# Compile the original i386 BitPaint application, using fixture declarations
# and link stubs so no legacy Apple SDK needs to be distributed.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
revision=d19d065f6464e1c54fc3a3f23e0ac47c3ba4c654
source_dir=${BITPAINT_SOURCE:-"$root/.build/bitpaint-source"}
out="$root/.build/bitpaint-fixture/BitPaint.app/Contents"
work="$root/.build/bitpaint-build"
cc=${BITPAINT_CC:-clang}
ld=${BITPAINT_LD:-"$root/.toolchains/cctools/bin/i386-apple-darwin11-ld"}
min=10.6

if [ ! -d "$source_dir/.git" ]; then
    mkdir -p "$source_dir"
    git -C "$source_dir" init -q
    git -C "$source_dir" remote add origin https://github.com/steventroughtonsmith/BitPaint.git
    git -C "$source_dir" fetch --depth 1 origin "$revision"
    git -C "$source_dir" checkout -q --detach FETCH_HEAD
fi
if [ "$(git -C "$source_dir" rev-parse HEAD)" != "$revision" ] ||
   ! git -C "$source_dir" diff --quiet HEAD -- BitPaint.c BitPaint.h BitPaint.r Carbon.r Size.r; then
    echo "BitPaint must be the unmodified upstream revision $revision" >&2
    exit 1
fi
if [ ! -x "$ld" ]; then
    echo "Build cctools with Scripts/build-cctools.sh or set BITPAINT_LD." >&2
    exit 1
fi
mkdir -p "$out/MacOS" "$out/Resources" "$work"

# The imported Carbon names are the public legacy declarations in the
# fixture header; actual functions are resolved by Perry at runtime.
python3 -I - "$root/Tests/Fixtures/BitPaint/include/Carbon/Carbon.h" "$work/carbon.c" <<'PY'
import re
import sys
from pathlib import Path
text = Path(sys.argv[1]).read_text()
names = re.findall(r"^\w[\w *]*\b([A-Z][A-Za-z0-9]+)\([^;]*\);$", text, re.M)
names = sorted(set(names))
if len(names) < 30:
    raise RuntimeError("Incomplete BitPaint Carbon import declarations")
Path(sys.argv[2]).write_text("\n".join(
    f'void stub_{i}(void) __asm__("_{name}"); void stub_{i}(void) {{}}'
    for i, name in enumerate(names)
) + "\n")
PY
cat > "$work/system.c" <<'C'
void binder(void) __asm__("dyld_stub_binder");
void binder(void) {}
C
"$cc" -target i386-apple-macosx$min -fno-builtin -c "$work/system.c" -o "$work/exit-asm.o"
"$ld" -arch i386 -dylib -install_name /usr/lib/libSystem.B.dylib -macosx_version_min "$min" \
    -o "$work/libSystem.dylib" "$work/exit-asm.o"
"$cc" -target i386-apple-macosx$min -fno-builtin -c "$work/carbon.c" -o "$work/carbon.o"
"$ld" -arch i386 -dylib -install_name /System/Library/Frameworks/Carbon.framework/Versions/A/Carbon \
    -macosx_version_min "$min" -o "$work/Carbon.dylib" "$work/carbon.o" "$work/libSystem.dylib"
"$cc" -target i386-apple-macosx$min -DTARGET_API_MAC_CARBON=1 -fpascal-strings \
    -fno-stack-protector -Wno-main-return-type -isystem "$root/Tests/Fixtures/BitPaint/include" \
    -c "$source_dir/BitPaint.c" -o "$work/BitPaint.o"
"$ld" -arch i386 -macosx_version_min "$min" -e _main -pagezero_size 0x10000 \
    -no_pie -o "$out/MacOS/BitPaint" "$work/BitPaint.o" "$work/Carbon.dylib" "$work/libSystem.dylib"
python3 "$root/Tests/Fixtures/BitPaint/resources.py" "$source_dir" "$out/Resources/BitPaint.rsrc"
python3 -I - "$out/Info.plist" <<'PY'
import plistlib
import sys
with open(sys.argv[1], "wb") as file:
    plistlib.dump({
        "CFBundleExecutable": "BitPaint",
        "CFBundleIdentifier": "org.perry.fixture.bitpaint",
        "CFBundleName": "BitPaint",
        "CFBundlePackageType": "APPL",
        "CFBundleVersion": "1.0",
        "LSMinimumSystemVersion": "10.6",
    }, file)
PY
printf '%s\n' "$out/MacOS/BitPaint"

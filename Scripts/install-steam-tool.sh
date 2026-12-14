#!/bin/sh
# Installs Perry as a Steam compatibility tool, "Perry (macOS)", for running
# games' macOS builds with the Linux Steam client. Steam downloads a game's
# macOS depots when it is set to use the tool (Properties, Compatibility),
# and runs them through Steam/perry-steam.
#
# The tool is a directory of its own: Perry and its provider libraries from
# an x86_64 build, the Swift runtime they were built with, from the image
# they were built in, and Darwin's Swift runtime for games with Swift code,
# when there is one. i386 games run in perry32, which goes in bin32 with its
# providers and the i386 sysroot's libraries, when there is an i386 build.
#
# Usage: Scripts/install-steam-tool.sh [destination]
#   default destination: ~/.local/share/Steam/compatibilitytools.d/Perry
#   BUILD: the build's products, .build/linux-x86_64/debug unless set
#   SWIFT_RUNTIME: Darwin's Swift runtime, .build/ci-swift-runtime-x86_64/
#     perry-swift-runtime-x86_64 when it is there; "none" leaves it out
#   PERRY_IMAGE: the image the build was made in, perry-dev-sdl unless set
#   I386_BUILD: perry32 and its providers, .build/i386/bin unless set;
#     "none" leaves i386 games out
#   I386_SYSROOT: Scripts/build-i386-sdk.sh's sysroot, .toolchains/i386-sdk/
#     sysroot unless set
set -eu
cd "$(dirname "$0")/.."
root=$PWD
destination=${1:-${XDG_DATA_HOME:-$HOME/.local/share}/Steam/compatibilitytools.d/Perry}
build=${BUILD:-.build/linux-x86_64/debug}
image=${PERRY_IMAGE:-perry-dev-sdl}
runtime=${SWIFT_RUNTIME:-.build/ci-swift-runtime-x86_64/perry-swift-runtime-x86_64}
i386=${I386_BUILD:-.build/i386/bin}
sysroot=${I386_SYSROOT:-.toolchains/i386-sdk/sysroot}

[ -x "$build/perry" ] || { echo "no Perry build in $build" >&2; exit 1; }

# Built afresh beside the old one, which it replaces once it is complete,
# so Steam never sees half a tool.
staging=$destination.new
rm -rf "$staging"
mkdir -p "$staging/bin"
cp Steam/compatibilitytool.vdf Steam/toolmanifest.vdf Steam/perry-steam "$staging/"

# Perry finds its libraries beside it ($ORIGIN).
cp "$build/perry" "$build"/*.so "$staging/bin/"

# The shim for games' launch scripts (Steam/perry-steam-shim.c), and the
# Swift runtime and the libraries the image builds that the host may not
# have, so the tool runs without the image.
docker run --rm -v "$staging/bin:/out" -v "$root/Steam:/steam:ro" -e OWNER="$(id -u):$(id -g)" "$image" sh -eu -c '
    clang -shared -fPIC -O2 -Wall -o /out/libperry-steam-shim.so /steam/perry-steam-shim.c -ldl
    swift=$(dirname "$(readlink -f "$(command -v swift)")")/../lib/swift/linux
    cp -L "$swift"/*.so /out/
    for f in /usr/lib/*-linux-gnu/libperry-*.so*; do case $f in *.a) ;; *) cp -L "$f" /out/ ;; esac; done
    chown -R "$OWNER" /out'

# The image's libraries find each other in /usr/lib; here they are beside
# each other. A run path of the image's own (libperry-c++'s is its LLVM
# build's) becomes $ORIGIN, written over it in place, as it is longer.
for f in "$staging"/bin/libperry-*.so*; do
    runpath=$(readelf -d "$f" | sed -n 's/.*(RUNPATH).*\[\(.*\)\]$/\1/p')
    case $runpath in ''|'$ORIGIN') continue ;; esac
    python3 -I - "$f" "$runpath" <<'EOF'
import sys
path, old = sys.argv[1], sys.argv[2].encode() + b"\0"
data = bytearray(open(path, "rb").read())
at = data.find(old)
assert at >= 0 and data.find(old, at + 1) < 0, f"{path}: run path {old!r} not found once"
data[at:at + len(old)] = b"$ORIGIN".ljust(len(old), b"\0")
open(path, "wb").write(data)
EOF
done

# perry32, which Perry runs for i386 games (PERRY32), with its providers,
# the sysroot's Swift runtime, and the libraries they need that the host's
# i386 ones don't have. They find each other through LD_LIBRARY_PATH, which
# bin32/perry32 sets for the loader, perry32.bin, alone.
if [ "$i386" != none ] && [ -x "$i386/perry32" ]; then
    mkdir -p "$staging/bin32"
    cp "$i386/perry32" "$staging/bin32/perry32.bin"
    cp "$i386"/*.so "$staging/bin32/"
    cp -L "$sysroot"/usr/lib/swift/linux/*.so "$staging/bin32/"
    lib=$sysroot/usr/lib/i386-linux-gnu
    for round in 1 2 3 4; do
        missing=$(for f in "$staging/bin32/perry32.bin" "$staging"/bin32/*.so*; do
            LD_LIBRARY_PATH="$staging/bin32" ldd "$f" 2>/dev/null; done | awk '/not found/ {print $1}' | sort -u)
        [ -n "$missing" ] || break
        for name in $missing; do
            [ -e "$lib/$name" ] && cp -L "$lib/$name" "$staging/bin32/"
        done
    done
    cat >"$staging/bin32/perry32" <<'EOF2'
#!/bin/sh
here=$(dirname "$(readlink -f "$0")")
LD_LIBRARY_PATH="$here${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}" exec "$here/perry32.bin" "$@"
EOF2
    chmod +x "$staging/bin32/perry32"
    missing=$(for f in "$staging/bin32/perry32.bin" "$staging"/bin32/*.so*; do
        LD_LIBRARY_PATH="$staging/bin32" ldd "$f" 2>/dev/null; done | grep "not found" | sort -u || true)
    [ -z "$missing" ] || { echo "i386 libraries neither the host nor the sysroot has:" >&2; echo "$missing" >&2; }
fi

case $runtime in
none) ;;
*) [ -d "$runtime" ] && cp -a "$runtime" "$staging/swift-runtime" ;;
esac

# What the host lacks, or a library can't find beside it, shows up here
# rather than when a game starts.
missing=$(for f in "$staging/bin/perry" "$staging"/bin/*.so "$staging"/bin/*.so.*; do ldd "$f" 2>/dev/null; done |
    grep "not found" | sort -u || true)
[ -z "$missing" ] || { echo "libraries the host doesn't have:" >&2; echo "$missing" >&2; }

if [ -e "$destination" ]; then
    mv "$destination" "$destination.old"
    mv "$staging" "$destination"
    rm -rf "$destination.old"
else
    mv "$staging" "$destination"
fi
echo "installed in $destination; restart Steam to see Perry (macOS)"

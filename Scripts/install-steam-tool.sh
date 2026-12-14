#!/bin/sh
# Installs Perry as a Steam compatibility tool, "Perry (macOS)", for running
# games' macOS builds with the Linux Steam client. Steam downloads a game's
# macOS depots when it is set to use the tool (Properties, Compatibility),
# and runs them through Steam/perry-steam.
#
# The tool is a directory of its own: Perry and its provider libraries from
# an x86_64 build, the Swift runtime they were built with, from the image
# they were built in, and Darwin's Swift runtime for games with Swift code,
# when there is one.
#
# Usage: Scripts/install-steam-tool.sh [destination]
#   default destination: ~/.local/share/Steam/compatibilitytools.d/Perry
#   BUILD: the build's products, .build/linux-x86_64/debug unless set
#   SWIFT_RUNTIME: Darwin's Swift runtime, .build/ci-swift-runtime-x86_64/
#     perry-swift-runtime-x86_64 when it is there; "none" leaves it out
#   PERRY_IMAGE: the image the build was made in, perry-dev-sdl unless set
set -eu
cd "$(dirname "$0")/.."
root=$PWD
destination=${1:-${XDG_DATA_HOME:-$HOME/.local/share}/Steam/compatibilitytools.d/Perry}
build=${BUILD:-.build/linux-x86_64/debug}
image=${PERRY_IMAGE:-perry-dev-sdl}
runtime=${SWIFT_RUNTIME:-.build/ci-swift-runtime-x86_64/perry-swift-runtime-x86_64}

[ -x "$build/perry" ] || { echo "no Perry build in $build" >&2; exit 1; }

# Built afresh beside the old one, which it replaces once it is complete,
# so Steam never sees half a tool.
staging=$destination.new
rm -rf "$staging"
mkdir -p "$staging/bin"
cp Steam/compatibilitytool.vdf Steam/toolmanifest.vdf Steam/perry-steam "$staging/"

# Perry finds its libraries beside it ($ORIGIN).
cp "$build/perry" "$build"/*.so "$staging/bin/"

# The Swift runtime and the libraries the image builds that the host may not
# have, so the tool runs without the image.
docker run --rm -v "$staging/bin:/out" -e OWNER="$(id -u):$(id -g)" "$image" sh -eu -c '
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

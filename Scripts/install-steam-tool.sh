#!/bin/sh
# Install the same staged payload used for Steam distribution. The build
# and Darwin runtime are supplied by a local build or the release CI.
# Usage: Scripts/install-steam-tool.sh [destination]
set -eu
cd "$(dirname "$0")/.."
root=$PWD
case $(uname -m) in
    x86_64) architecture=amd64; platform=amd64%2Ci386; default_runtime=perry-swift-runtime-x86_64 ;;
    aarch64) architecture=arm64; platform=arm64; default_runtime=perry-swift-runtime ;;
    *) echo "Steam packaging requires AMD64 or ARM64 Linux" >&2; exit 1 ;;
esac
image=${PERRY_IMAGE:-perry-dev}
revision=$(git rev-parse HEAD)
version=${PERRY_VERSION:-git-$(git rev-parse --short=12 HEAD)}
build=${BUILD:-.build/linux/release}
runtime=${SWIFT_RUNTIME:-.build/$default_runtime}
destination=${1:-${XDG_DATA_HOME:-$HOME/.local/share}/Steam/compatibilitytools.d/Perry-$version-$architecture}
mkdir -p "$(dirname "$destination")" .build/steam
staging=$(mktemp -d .build/steam/install.XXXXXXXX)
trap 'rm -rf "$staging"' EXIT HUP INT TERM
snapshot=4.0.20261007.263973
curl -fsSL --retry 3 "https://repo.steampowered.com/steamrt4/images/$snapshot/com.valvesoftware.SteamRuntime.Platform-$platform-steamrt4-runtime.mtree.gz" -o "$staging/platform.mtree.gz"
# All input paths should be within the checkout visible to the build image.
if [ "$architecture" = amd64 ]; then
    set -- --i386-build "${I386_BUILD:-.build/i386/bin}" --i386-sysroot "${I386_SYSROOT:-.toolchains/i386-sdk/sysroot}"
else
    set -- --intel-payload "${INTEL_PAYLOAD:?set INTEL_PAYLOAD to the unpacked same-revision amd64 tool}"
fi
docker run --rm --user "$(id -u):$(id -g)" -v "$root:/perry" "$image" \
    Scripts/package-steam-tool.py --arch "$architecture" --version "$version" --revision "$revision" \
    --build "$build" --darwin-runtime "$runtime" --runtime-manifest "$staging/platform.mtree.gz" \
    --output "$staging/Perry" "$@"
# Rename only after the package has been assembled successfully.
new=$(mktemp -d "$(dirname "$destination")/.perry-install.XXXXXXXX")
mv "$staging/Perry" "$new/tool"
if [ -e "$destination" ]; then
    mv "$destination" "$new/previous"
fi
if mv "$new/tool" "$destination"; then
    rm -rf "$new"
else
    [ ! -e "$new/previous" ] || mv "$new/previous" "$destination"
    exit 1
fi
echo "Installed $destination. Restart Steam to select Perry."

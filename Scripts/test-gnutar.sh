#!/bin/sh
# Usage: Scripts/test-gnutar.sh /path/to/gnutar /path/to/gettext/opt/local/lib
# Test the Intel MacPorts executable with the host gzip program on PATH.
set -eu
tar_bin=${1:?expected the macOS gnutar executable}
lib=${2:?expected the directory containing the macOS libintl.8.dylib}
root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

run_tar() {
    LC_ALL=C DYLD_LIBRARY_PATH="$lib" "${PERRY:-$root/.build/debug/perry}" "$tar_bin" "$@"
}

mkdir -p "$work/input/dir" "$work/output"
printf 'sample data\n' > "$work/input/dir/file"
ln -s dir/file "$work/input/link"
archive=$work/sample.tar.gz
run_tar -czf "$archive" -C "$work" input
run_tar -tzf "$archive" > "$work/list"
grep -Fxq input/dir/file "$work/list"
grep -Fxq input/link "$work/list"
run_tar -xzf "$archive" -C "$work/output"
cmp "$work/input/dir/file" "$work/output/input/dir/file"
test "$(readlink "$work/output/input/link")" = dir/file
cmp "$work/input/dir/file" "$work/output/input/link"

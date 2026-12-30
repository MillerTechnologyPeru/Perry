#!/bin/sh
# Usage: Scripts/test-rex.sh /path/to/Rex.app
# Test the Intel Mac server on a private Unix socket. Rex requires 2 GiB
# free after an upload. Use a temporary filesystem with that much space.
set -eu
app=${1:?expected the Intel Rex.app bundle}
rex="$app/Contents/Helpers/Rex Server.rex/Contents/MacOS/rex"
root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d /tmp/rex-test.XXXXXXXX)
export HOME="$work/home" PERRY_CONTAINER="$work/home" XDG_RUNTIME_DIR="$work/runtime"
socket="$XDG_RUNTIME_DIR/rex/server.sock"

run_rex() {
    "${PERRY:-$root/.build/debug/perry}" "$rex" --server "unix://$socket" "$@"
}

cleanup() {
    if [ -S "$socket" ]; then
        run_rex --autostart=false server stop || :
    fi
    rm -rf "$work"
}
trap cleanup EXIT
mkdir -m 700 "$HOME" "$XDG_RUNTIME_DIR"
run_rex version
run_rex server start
test -S "$socket"
run_rex api call session.create '{"label":"demo"}'
run_rex ls >"$work/list"
grep '^demo ' "$work/list"
run_rex api call --session demo session.view >"$work/view"
grep '"label":"demo"' "$work/view"

mkdir -p "$work/source/sub"
printf 'Rex file transfer — café\n' >"$work/source/hello.txt"
python3 -c 'import sys; sys.stdout.buffer.write(bytes(range(256)) * 4097)' >"$work/source/sub/payload.bin"
run_rex cp -r "$work/source" ":$work/archive"
diff -r "$work/source" "$work/archive"
run_rex cp -r ":$work/archive" "$work/result"
diff -r "$work/source" "$work/result"
echo 'PASS recursive transfer of UTF-8 text and 1048832 binary bytes'

run_rex kill demo
run_rex ls >"$work/list"
if grep -q '^demo ' "$work/list"; then exit 1; fi
run_rex server stop
echo 'PASS session creation, inspection and teardown'

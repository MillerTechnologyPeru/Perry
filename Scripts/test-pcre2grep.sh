#!/bin/sh
# Run the Intel MacPorts pcre2grep with its own libpcre2-8.
# Usage: Scripts/test-pcre2grep.sh /path/to/extracted/opt/local
set -eu
prefix=${1:?expected the MacPorts prefix containing bin and lib}
root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

search() {
    DYLD_LIBRARY_PATH="$prefix/lib" "${PERRY:-$root/.build/debug/perry}" --strict "$prefix/bin/pcre2grep" "$@"
}

printf 'red red\nblue green\ncafé café\n' > "$work/input"
search -un '^(\p{L}+) \1$' "$work/input" > "$work/results"
printf '1:red red\n3:café café\n' | diff -u - "$work/results"

gzip -c "$work/input" > "$work/input.gz"
bzip2 -c "$work/input" > "$work/input.bz2"
for suffix in gz bz2; do
    search -n 'blue(?= green)' "$work/input.$suffix" > "$work/results"
    printf '2:blue green\n' | diff -u - "$work/results"
done

status=0
search violet "$work/input" > "$work/results" || status=$?
test "$status" -eq 1
test ! -s "$work/results"
status=0
search '(' "$work/input" 2> "$work/error" || status=$?
test "$status" -eq 2
grep -q 'missing closing parenthesis' "$work/error"

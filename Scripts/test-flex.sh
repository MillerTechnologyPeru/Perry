#!/bin/sh
# Exercise the macOS Flex generator, then compile its output on the host.
# Usage: Scripts/test-flex.sh /path/to/flex /path/to/gettext/opt/local/lib
set -eu
flex=${1:?expected the path to the macOS flex executable}
lib=${2:?expected the directory containing the macOS libintl.8.dylib}
root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

generate() {
    LC_ALL=C DYLD_LIBRARY_PATH="$lib" M4="${M4:-$(command -v m4)}" \
        "${PERRY:-$root/.build/debug/perry}" "$flex" "$@"
}

cat > "$work/scan.l" <<'RULES'
%option noyywrap
%%
[0-9]+   printf("number %s\n", yytext);
[a-z]+   printf("word %s\n", yytext);
[ \n]+   ;
%%
int main(void) { return yylex(); }
RULES
generate -o "$work/scan.c" "$work/scan.l"
"${CC:-cc}" "$work/scan.c" -o "$work/scan"
printf 'abc 123\n' | "$work/scan" > "$work/tokens"
printf 'word abc\nnumber 123\n' | diff -u - "$work/tokens"

printf '%%%%\n[broken\n' > "$work/bad.l"
status=0
generate -o "$work/bad.c" "$work/bad.l" 2> "$work/errors" || status=$?
test "$status" -eq 1
grep -q 'unterminated character class' "$work/errors"

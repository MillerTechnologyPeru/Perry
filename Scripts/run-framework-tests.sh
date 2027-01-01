#!/bin/bash
# Runs the test programs of the Darwin frameworks that
# Scripts/build-framework-tests.sh has built, each on the loader with the
# runtime directory built beside them, and says which pass.
#
# A program passes if it exits with 0 and the framework it tests was the
# Mach-O one of the runtime's NativeFrameworks, with no provider of the same
# name in the process: a test that ran on the provider says nothing of the
# framework. What was loaded is read from the loader's trace.
#
# Usage: Scripts/run-framework-tests.sh <output directory of build-framework-tests.sh> [loader]
#   default loader: .build/linux/debug/perry
#   FRAMEWORK_TESTS_TIMEOUT  seconds a program may run, default 120
# The directory gets logs/ (each program's output, the loader's trace, and
# what --report says of its imports) and summary.md, a table. It fails if a
# program that was asked for does not pass.
set -euo pipefail

[ $# -ge 1 ] && [ $# -le 2 ] || { sed -n '2,16p' "$0" | sed 's/^# \{0,1\}//' >&2; exit 2; }
directory=$(cd "$1" && pwd)
loader=${2:-.build/linux/debug/perry}
[ -x "$loader" ] || { echo "$loader: no loader there" >&2; exit 2; }
loader=$(cd "$(dirname "$loader")" && pwd)/$(basename "$loader")
limit=${FRAMEWORK_TESTS_TIMEOUT:-120}
tests=$directory/tests
logs=$directory/logs
rm -rf "$logs"
mkdir -p "$logs"

# Settings of the caller's that would change what is loaded or let a program
# go on past what is missing.
unset PERRY_NATIVE_FRAMEWORKS PERRY_NATIVE PERRY_DARWIN_ROOT PERRY_UNIMPLEMENTED PERRY_OBJC_UNRECOGNIZED
export PERRY_SWIFT_RUNTIME=$directory/runtime
export PERRY_LIBRARY_PATH
PERRY_LIBRARY_PATH=$(dirname "$loader")

summary=$directory/summary.md
{
    echo "| Framework | Result | Unresolved imports | Last line |"
    echo "| --- | --- | --- | --- |"
} > "$summary"
failures=0
while IFS= read -r name; do
    [ -n "$name" ] || continue
    program=$tests/${name}Tests
    unresolved=
    last=
    if [ ! -f "$program" ]; then
        result="not built"
    else
        mock=$tests/lib${name}MockPlatform.dylib
        if [ -f "$mock" ]; then export TKP_PLATFORM_LIBRARY=$mock; else unset TKP_PLATFORM_LIBRARY; fi
        # What is missing, without running: a program that stops says only where it stopped.
        timeout -k 10 "$limit" "$loader" --report "$program" < /dev/null > "$logs/$name.report.txt" 2>&1 || true
        unresolved=$(grep -c '^unresolved' "$logs/$name.report.txt" || true)
        status=0
        PERRY_TRACE=load PERRY_CRASH_REPORT=1 timeout -k 10 "$limit" "$loader" "$program" < /dev/null \
            > "$logs/$name.out.txt" 2> "$logs/$name.err.txt" || status=$?
        # 137 is timeout's own where the program had to be killed.
        if [ "$status" -eq 124 ] || [ "$status" -eq 137 ]; then
            result="timed out after $limit s"
        elif [ "$status" -ne 0 ]; then
            result="failed, status $status"
        elif ! grep -qF "NativeFrameworks/$name.framework/$name" "$logs/$name.err.txt"; then
            result="ran, but not on the framework built"
        elif grep -qF "libPerry$name.so" "$logs/$name.err.txt"; then
            result="ran, but with the provider beside the framework"
        else
            result=passed
        fi
        # The program's own last line; of one that did not pass, the last it
        # wrote to standard error that is not the loader's, or what the loader
        # stopped it for.
        last=$(tail -n 1 "$logs/$name.out.txt")
        if [ "$result" != passed ]; then
            message=$(grep -E -v '^(  |perry: |timeout: )' "$logs/$name.err.txt" | tail -n 1 || true)
            # What a program that was stopped said of it, which a report of
            # the crash may follow.
            reason=$(grep -E 'Fatal error|failed|Terminating app' "$logs/$name.err.txt" | grep -v '^perry: ' | tail -n 1 || true)
            [ -z "$reason" ] || message=$reason
            fatal=$(grep -E '^perry: (error|unimplemented): ' "$logs/$name.err.txt" | tail -n 1 || true)
            [ -z "$fatal" ] || message=$fatal
            [ -z "$message" ] || last=$message
        fi
        last=$(printf '%s' "$last" | tr '|' '/' | cut -c 1-200)
    fi
    [ "$result" = passed ] || failures=$((failures + 1))
    echo "| $name | $result | $unresolved | $last |" >> "$summary"
done < "$tests/names.txt"

cat "$summary"
[ "$failures" -eq 0 ] || { echo "$failures did not pass; see $logs" >&2; exit 1; }

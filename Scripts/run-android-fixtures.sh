#!/bin/sh
# Runs the Darwin fixtures (Scripts/build-darwin-fixtures.sh builds them into
# .build/perry-fixtures/darwin) on an Android device and compares what each
# prints with the output recorded from real Foundation, <name>.expected.
#
#   Scripts/run-android-fixtures.sh [--list] [name ...]
#
# The Perry app must be installed already (Scripts/build-android-app.sh, with
# PERRY_ANDROID_DARWIN so the device has the Darwin libraries). The app runs
# the first .app in its files directory, with its output on logcat under the
# tag Perry, so each fixture is copied there in turn, started, and read back
# until the loader returns. The app's own bundle is put aside in files/.stash
# for the run and put back at the end.
#
# One fixture's result is one of:
#   pass      what it printed is its reference, line for line
#   pass+N    it is, with N lines more: stderr (NSLog) shares logcat with stdout
#   FAIL      a line of the reference is missing, or the loader returned an error
#             (a process that ends without returning, an abort at exit, is not one)
#   TIMEOUT   the loader didn't return in time (a fixture that opens windows runs on)
#   SKIP      no reference, or a macOS bundle (built for AppKit, not for iOS)
# The exit status is 1 if any fixture FAILs.
#
# Environment: ANDROID_SERIAL and ADB as adb's; PERRY_ANDROID_PACKAGE (the
# installed app's id, default com.macromates.TextMate.perry.macos);
# PERRY_FIXTURES_DIR (default .build/perry-fixtures/darwin);
# PERRY_FIXTURES_TIMEOUT (seconds a fixture may take, default 60). The
# device's screen must be on and unlocked: Android doesn't start an
# activity behind the lock screen.
set -eu
cd "$(dirname "$0")/.."

adb=${ADB:-adb}
package=${PERRY_ANDROID_PACKAGE:-com.macromates.TextMate.perry.macos}
dir=${PERRY_FIXTURES_DIR:-.build/perry-fixtures/darwin}
limit=${PERRY_FIXTURES_TIMEOUT:-60}

list_only=
if [ "${1:-}" = --list ]; then
    list_only=1
    shift
fi

# The fixtures to run: those named, or every iOS fixture with a reference.
if [ $# -gt 0 ]; then
    names=$*
else
    names=
    for app in "$dir"/*.app; do
        [ -d "$app" ] || continue
        names="$names $(basename "$app" .app)"
    done
fi

# Whether a fixture can be compared: an iOS bundle (its executable is beside
# its Info.plist) with a reference.
reason_to_skip() {
    if [ -d "$dir/$1.app/Contents" ]; then
        echo "a macOS bundle"
    elif [ ! -d "$dir/$1.app" ]; then
        echo "not built"
    elif [ ! -f "$dir/$1.expected" ]; then
        echo "no reference"
    fi
}

if [ -n "$list_only" ]; then
    for name in $names; do
        skip=$(reason_to_skip "$name")
        if [ -n "$skip" ]; then echo "$name: skipped, $skip"; else echo "$name"; fi
    done
    exit 0
fi

user=$($adb shell am get-current-user | tr -d '\r')
files=/data/user/$user/$package/files
stage=/data/local/tmp/perry-fixture
work=$(mktemp -d)
trap 'restore; rm -rf "$work"' EXIT

# One command in the app's own storage. The remote shell joins its words
# again, so the command is one quoted string.
as_app() { $adb shell "run-as $package --user $user sh -c '$1'"; }

stash() {
    as_app "mkdir -p files/.stash && for app in files/*.app; do [ -d \"\$app\" ] && mv \"\$app\" files/.stash/; done; true"
}

restore() {
    $adb shell "rm -rf $stage" >/dev/null 2>&1 || true
    as_app "rm -rf files/*.app; for app in files/.stash/*.app; do [ -d \"\$app\" ] && mv \"\$app\" files/; done; true" >/dev/null 2>&1 || true
    $adb shell am force-stop --user "$user" "$package" >/dev/null 2>&1 || true
}

if $adb shell dumpsys window | grep -q "mDreamingLockscreen=true"; then
    echo "the device is locked: unlock it, and keep the screen on" >&2
    exit 1
fi
if [ -z "$($adb shell pm list packages --user "$user" "$package" | tr -d '\r')" ]; then
    echo "$package is not installed: run Scripts/build-android-app.sh first" >&2
    exit 1
fi

stash
passed=0
failed=0
timedout=0
skipped=0
for name in $names; do
    skip=$(reason_to_skip "$name")
    if [ -n "$skip" ]; then
        printf '%-16s SKIP     %s\n' "$name" "$skip"
        skipped=$((skipped + 1))
        continue
    fi
    $adb shell am force-stop --user "$user" "$package"
    $adb shell "rm -rf $stage; mkdir -p $stage"
    $adb push "$dir/$name.app" "$stage/" >/dev/null
    as_app "rm -rf files/*.app && cp -r $stage/$name.app files/"
    start=$($adb shell "date '+%m-%d %H:%M:%S.000'" | tr -d '\r')
    $adb shell am start --user "$user" -n "$package/dev.perry.app.PerryActivity" >/dev/null

    # The output after the loader started this bundle, until it returned.
    log="$work/$name.log"
    waited=0
    status=
    while [ "$waited" -lt "$limit" ]; do
        sleep 1
        waited=$((waited + 1))
        $adb logcat -d -v raw -T "$start" -s Perry:I 2>/dev/null | tr -d '\r' >"$log" || true
        status=$(sed -n 's/^loader returned \(-\{0,1\}[0-9]\{1,\}\)$/\1/p' "$log" | tail -1)
        [ -n "$status" ] && break
        # The process can end without the loader returning: Android's libc
        # aborts a program that exits with its threads still running. What it
        # printed first still counts, as long as it ran.
        if grep -q '^running ' "$log" && [ -z "$($adb shell pidof "$package" | tr -d '\r')" ]; then
            status=0
            break
        fi
    done

    if [ -z "$status" ]; then
        printf '%-16s TIMEOUT  after %ss\n' "$name" "$limit"
        timedout=$((timedout + 1))
        continue
    fi

    # What the program printed: between "running" and "loader returned",
    # without the loader's own diagnostics.
    awk -v bundle="/$name.app" '
        /^running / && index($0, bundle) { on = 1; next }
        /^loader returned / { on = 0 }
        on && !/^perry: / { print }
    ' "$log" >"$work/$name.out"

    # Each line of the reference, in order, is in the output.
    missing=$(awk -v out="$work/$name.out" '
        BEGIN { n = 0; while ((getline line < out) > 0) lines[++n] = line; i = 1 }
        {
            found = 0
            while (i <= n) { if (lines[i++] == $0) { found = 1; break } }
            if (!found) { print NR ": " $0; exit }
        }
    ' "$dir/$name.expected")
    extra=$(($(wc -l <"$work/$name.out") - $(wc -l <"$dir/$name.expected")))

    if [ -n "$missing" ]; then
        printf '%-16s FAIL     reference line %s\n' "$name" "$missing"
        failed=$((failed + 1))
    elif [ "$status" != 0 ]; then
        printf '%-16s FAIL     the loader returned %s\n' "$name" "$status"
        failed=$((failed + 1))
    elif [ "$extra" -gt 0 ]; then
        printf '%-16s pass+%s\n' "$name" "$extra"
        passed=$((passed + 1))
    else
        printf '%-16s pass\n' "$name"
        passed=$((passed + 1))
    fi
done

echo
echo "$passed passed, $failed failed, $timedout timed out, $skipped skipped"
[ "$failed" -eq 0 ]

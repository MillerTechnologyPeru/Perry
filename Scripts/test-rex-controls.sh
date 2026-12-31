#!/bin/bash
# Compare control group imports in Rex 1.0.0 with the macOS SwiftUI build.
set -euo pipefail
if [ "$#" -ne 2 ]; then
    echo "usage: $0 /path/to/Rex.app /path/to/SwiftUI.framework/SwiftUI" >&2
    exit 2
fi
nm=${NM:-nm}
imports=$("$nm" -arch x86_64 -uj "$1/Contents/MacOS/Rex" |
    grep -E '^_\$s7SwiftUI(12ControlGroupV|27NavigationControlGroupStyleV|4ViewPAAE17controlGroupStyle)' |
    LC_ALL=C sort -u)
if [ "$(wc -l <<<"$imports")" -ne 9 ]; then
    echo "Unexpected control group imports. Check the Rex version." >&2
    exit 1
fi
exports=$("$nm" -arch x86_64 -gUj "$2" | LC_ALL=C sort -u)
missing=$(LC_ALL=C comm -23 <(echo "$imports") <(echo "$exports"))
if [ -n "$missing" ]; then
    echo "Missing Intel control group exports" >&2
    echo "$missing" >&2
    exit 1
fi
echo "PASS all 9 Intel Rex control group imports"

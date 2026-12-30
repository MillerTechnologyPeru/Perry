#!/bin/bash
# Check the x86_64 imports used by CotEditor 7.1.2's SwiftUI status bar.
# Pass the app executable, SwiftUI binary and _StoreKit_SwiftUI binary.
set -euo pipefail
if [ "$#" -ne 3 ]; then
    echo "usage: $0 CotEditor SwiftUI _StoreKit_SwiftUI" >&2
    exit 2
fi
nm=${NM:-nm}
work=$(mktemp -d "${TMPDIR:-/tmp}/coteditor-status.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
"$nm" -arch x86_64 -uj "$1" > "$work/imports"
"$nm" -arch x86_64 -gUj "$2" > "$work/ui"
"$nm" -arch x86_64 -gUj "$3" > "$work/store"

check() {
    local pattern=$1 provider=$2
    grep -E "$pattern" "$work/imports" | sort -u > "$work/required"
    # Each API has two imports, including its type or opaque result descriptor.
    if [ "$(wc -l < "$work/required")" -ne 2 ]; then
        echo "Unexpected CotEditor imports for $pattern" >&2
        exit 1
    fi
    while IFS= read -r symbol; do
        if ! grep -Fxq "$symbol" "$provider"; then
            echo "Missing export: $symbol" >&2
            exit 1
        fi
    done < "$work/required"
    echo "PASS $pattern"
}
check WindowBackgroundShapeStyle "$work/ui"
check containerCornerOffset "$work/ui"
check subscriptionStatusTask "$work/store"
check EntitlementTaskState "$work/store"

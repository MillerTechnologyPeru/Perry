#!/bin/bash
# Compare Search 1.0.31's Intel window imports with a SwiftUI build.
set -euo pipefail
if [[ $# != 2 ]]; then
    echo "usage: $0 Search.app SwiftUI.framework/SwiftUI" >&2
    exit 2
fi
nm=${NM:-nm}
imports=$("$nm" -arch x86_64 -uj "$1/Contents/MacOS/Search" |
    grep -E '^_\$s7SwiftUI(10HSplitViewV|6WindowV|25HiddenTitleBarWindowStyleV|5ScenePAAE11windowStyle)' | sort -u)
if [[ $(wc -l <<<"$imports") != 11 ]]; then
    echo "Unexpected window imports. Check the Search version." >&2
    exit 2
fi
exports=$("$nm" -arch x86_64 -gUj "$2" | LC_ALL=C awk '/^_\$s7SwiftUI(10HSplitViewV|6WindowV|25HiddenTitleBarWindowStyleV|5ScenePAAE11windowStyle)/')
missing=0
while IFS= read -r symbol; do
    if ! grep -Fxq "$symbol" <<<"$exports"; then
        echo "Missing export: $symbol" >&2
        missing=$((missing + 1))
    fi
done <<<"$imports"
[[ $missing == 0 ]] || exit 1
echo 'PASS all 11 Intel Search window imports'

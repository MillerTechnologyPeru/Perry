#!/bin/bash
# Compare Search 1.0.31's Intel window, grid, stack and canvas imports with a SwiftUI build.
set -euo pipefail
if [[ $# != 2 ]]; then
    echo "usage: $0 Search.app SwiftUI.framework/SwiftUI" >&2
    exit 2
fi
nm=${NM:-nm}
pattern='^_[$]s7SwiftUI(6CanvasV|10HSplitViewV|10LazyVStackV|8GridItemV|9LazyVGridV|21PinnedScrollableViewsV|6WindowV|25HiddenTitleBarWindowStyleV|5ScenePAAE11windowStyle)'
imports=$("$nm" -arch x86_64 -uj "$1/Contents/MacOS/Search" |
    grep -E "$pattern" | sort -u)
if [[ $(wc -l <<<"$imports") != 28 ]]; then
    echo "Unexpected window, grid, stack or canvas imports. Check the Search version." >&2
    exit 2
fi
exports=$("$nm" -arch x86_64 -gUj "$2" | LC_ALL=C awk -v pattern="$pattern" '$0 ~ pattern')
missing=0
while IFS= read -r symbol; do
    if ! grep -Fxq "$symbol" <<<"$exports"; then
        echo "Missing export: $symbol" >&2
        missing=$((missing + 1))
    fi
done <<<"$imports"
[[ $missing == 0 ]] || exit 1
echo 'PASS all 28 Intel Search window, grid, stack and canvas imports'

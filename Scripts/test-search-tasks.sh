#!/bin/bash
# Check the Intel task modifiers imported by Search 1.0.31, including weak imports.
set -euo pipefail
if [[ $# != 2 ]]; then
    echo "usage: $0 Search.app SwiftUI.framework/SwiftUI" >&2
    exit 2
fi
nm=${NM:-nm}
pattern='^_[$]s7SwiftUI(14_TaskModifier2V|19_TaskValueModifier2V|18_TaskValueModifierV5value8priority6action)'
imports=$("$nm" -arch x86_64 -uj "$1/Contents/MacOS/Search" |
    LC_ALL=C awk -v pattern="$pattern" '$0 ~ pattern' | LC_ALL=C sort -u)
if [[ -z "$imports" || $(wc -l <<<"$imports") != 9 ]]; then
    echo "Expected nine task imports. Check the Search version." >&2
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
echo 'PASS all nine Intel Search task imports'

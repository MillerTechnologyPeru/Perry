#!/bin/bash
# Match the scene and window imports of the Intel slice of Afterglow 1.2.
set -euo pipefail
if [[ $# != 2 ]]; then
    echo "usage: $0 Afterglow.app SwiftUI.framework/SwiftUI" >&2
    exit 2
fi
export LC_ALL=C
nm=${NM:-nm}
pattern='^_\$s7SwiftUI(6WindowV|16OpenWindowActionV|17EnvironmentValuesV10openWindow|18WindowResizabilityV|25HiddenTitleBarWindowStyleV|5ScenePAAE(11windowStyle|18windowResizability))'
imports=$("$nm" -arch x86_64 -uj "$1/Contents/MacOS/Afterglow" | grep -E "$pattern" | sort -u)
if [[ $(wc -l <<<"$imports") != 18 ]]; then
    echo "Unexpected window imports. Check the Afterglow version." >&2
    exit 2
fi
exports=$("$nm" -arch x86_64 -gUj "$2" | sort -u)
missing=$(comm -23 <(echo "$imports") <(echo "$exports"))
if [[ -n $missing ]]; then
    echo "$missing" >&2
    exit 1
fi
echo 'PASS all 18 Intel Afterglow window imports'

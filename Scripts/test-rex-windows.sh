#!/bin/bash
# Check the window and settings imports used by the Intel slice of Rex 1.0.0.
set -euo pipefail
if [ "$#" -ne 2 ]; then
    echo "usage: $0 /path/to/Rex.app /path/to/SwiftUI.framework/SwiftUI" >&2
    exit 2
fi
nm=${NM:-nm}
work=$(mktemp -d "${TMPDIR:-/tmp}/rex-windows.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
"$nm" -arch x86_64 -uj "$1/Contents/MacOS/Rex" > "$work/imports"
"$nm" -arch x86_64 -gUj "$2" > "$work/exports"
windowTypes='11WindowGroupV|16OpenWindowActionV|17EnvironmentValuesV10openWindow|22PresentedWindowContentV|6WindowV'
settings='8SettingsV|18OpenSettingsActionV|17EnvironmentValuesV12openSettings'
behavior='19SceneLaunchBehaviorV|24SceneRestorationBehaviorV|25WindowInteractionBehaviorV|18WindowResizabilityV'
styles='25UnifiedWindowToolbarStyleV|25HiddenTitleBarWindowStyleV'
scene='15commandsRemoved|18windowToolbarStyle|19restorationBehavior|21defaultLaunchBehavior|28windowBackgroundDragBehavior|11windowStyle|18windowResizability'
modifiers="4ViewPAAE(22windowMinimizeBehavior|13onExitCommand)|5ScenePAAE($scene)"
grep -E '^_\$s7SwiftUI('"$windowTypes|$settings|$behavior|$styles|$modifiers"')' \
    "$work/imports" | sort -u > "$work/windows"
if [ "$(wc -l < "$work/windows")" -ne 59 ]; then
    echo "Unexpected window or settings imports. Check the Rex version." >&2
    exit 1
fi
missing=0
while IFS= read -r symbol; do
    if ! grep -Fxq "$symbol" "$work/exports"; then
        echo "Missing export: $symbol" >&2
        missing=$((missing + 1))
    fi
done < "$work/windows"
[ "$missing" -eq 0 ] || exit 1
echo "PASS all 59 Intel Rex window and settings imports"

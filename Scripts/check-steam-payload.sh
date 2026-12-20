#!/bin/bash
# Run inside the pinned Steam Runtime 4 SDK or its platform runtime.
set -euo pipefail
tool=$(realpath "$1")
for directory in "$tool/bin" "$tool/bin32"; do
    [ -d "$directory" ] || continue
    while IFS= read -r -d '' library; do
        output=$(LD_LIBRARY_PATH="$directory${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}" ldd "$library" 2>&1) || {
            echo "$library: $output" >&2
            exit 1
        }
        if grep -E 'not found|version .* not found' <<< "$output"; then
            echo "Unresolved dependency in $library" >&2
            exit 1
        fi
    done < <(find "$directory" -type f \( -name '*.so' -o -name '*.so.*' -o -name perry -o -name perry32.bin -o -name perry-shader-prepare -o -name 'WPE*Process' -o -name gst-plugin-scanner -o -name bwrap -o -name xdg-dbus-proxy \) -print0)
done

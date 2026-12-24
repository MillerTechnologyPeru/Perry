#!/bin/sh
# Builds _SpriteKit_SwiftUI, SwiftUI's cross-import overlay with SpriteKit, as
# _SpriteKit_SwiftUI.framework in the Swift runtime's directory: see
# Scripts/build-swiftui-overlay.sh.
#
# Usage: Scripts/build-spritekit-swiftui.sh [output directory]
#   default output: .build/perry-swift-runtime
exec "$(dirname "$0")/build-swiftui-overlay.sh" _SpriteKit_SwiftUI "$@"

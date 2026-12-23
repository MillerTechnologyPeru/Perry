#!/bin/sh
# Builds _AVKit_SwiftUI, SwiftUI's cross-import overlay with AVKit, as
# _AVKit_SwiftUI.framework in the Swift runtime's directory: see
# Scripts/build-swiftui-overlay.sh.
#
# Usage: Scripts/build-avkit-swiftui.sh [output directory]
#   default output: .build/perry-swift-runtime
exec "$(dirname "$0")/build-swiftui-overlay.sh" _AVKit_SwiftUI "$@"

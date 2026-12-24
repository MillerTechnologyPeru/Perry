#!/bin/sh
# Builds _StoreKit_SwiftUI, SwiftUI's cross-import overlay with StoreKit, as
# _StoreKit_SwiftUI.framework in the Swift runtime's directory: see
# Scripts/build-swiftui-overlay.sh.
#
# Usage: Scripts/build-storekit-swiftui.sh [output directory]
#   default output: .build/perry-swift-runtime
exec "$(dirname "$0")/build-swiftui-overlay.sh" _StoreKit_SwiftUI "$@"

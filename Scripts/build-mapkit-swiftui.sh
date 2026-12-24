#!/bin/sh
# Builds _MapKit_SwiftUI, SwiftUI's cross-import overlay with MapKit, as
# _MapKit_SwiftUI.framework in the Swift runtime's directory: see
# Scripts/build-swiftui-overlay.sh.
#
# Usage: Scripts/build-mapkit-swiftui.sh [output directory]
#   default output: .build/perry-swift-runtime
exec "$(dirname "$0")/build-swiftui-overlay.sh" _MapKit_SwiftUI "$@"

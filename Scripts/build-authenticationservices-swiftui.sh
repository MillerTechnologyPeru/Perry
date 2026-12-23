#!/bin/sh
# Builds _AuthenticationServices_SwiftUI, SwiftUI's cross-import overlay with AuthenticationServices, as
# _AuthenticationServices_SwiftUI.framework in the Swift runtime's directory: see
# Scripts/build-swiftui-overlay.sh.
#
# Usage: Scripts/build-authenticationservices-swiftui.sh [output directory]
#   default output: .build/perry-swift-runtime
exec "$(dirname "$0")/build-swiftui-overlay.sh" _AuthenticationServices_SwiftUI "$@"

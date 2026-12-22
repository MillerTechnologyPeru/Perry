// AppKit's events, the responder chain, the application, cursors, screens,
// gesture recognizers and accessibility, built on a Mac with Xcode. Each
// check prints its name and whether it held; the run on Apple's AppKit is
// the reference.
import AppKit

// The checks' colors are the light appearance's.
NSApplication.shared.appearance = NSAppearance(named: .aqua)
runGroups([
    "runEventTests": runEventTests,
    "runEventFactoryTests": runEventFactoryTests,
    "runCursorTests": runCursorTests,
    "runResponderTests": runResponderTests,
    "runAppTests": runAppTests,
    "runGestureTests": runGestureTests,
    "runEventMoreTests": runEventMoreTests,
    "runScreenTests": runScreenTests,
    "runResponderMoreTests": runResponderMoreTests,
    "runApplicationMoreTests": runApplicationMoreTests,
    "runCursorImageTests": runCursorImageTests,
    "runAccessibilityTests": runAccessibilityTests,
    "runAccessibilityStateTests": runAccessibilityStateTests,
    "runApplicationPlaceholderTests": runApplicationPlaceholderTests,
    "runEventDetailTests": runEventDetailTests,
    "runAppSettingsTests": runAppSettingsTests,
])

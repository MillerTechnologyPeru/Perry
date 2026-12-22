// AppKit's controls and their cells, text fields, sliders, steppers and
// segmented controls, date pickers, pop-up buttons, matrices, menus, the
// status bar, toolbars and the Touch Bar, built on a Mac with Xcode. Each
// check prints its name and whether it held; the run on Apple's AppKit is
// the reference.
import AppKit

// The checks' colors are the light appearance's.
NSApplication.shared.appearance = NSAppearance(named: .aqua)
runGroups([
    "runMenuTests": runMenuTests,
    "runControlTests": runControlTests,
    "runTextFieldTests": runTextFieldTests,
    "runValueControlTests": runValueControlTests,
    "runSegmentTests": runSegmentTests,
    "runDatePickerTests": runDatePickerTests,
    "runCellTests": runCellTests,
    "runStatusBarTests": runStatusBarTests,
    "runMatrixTests": runMatrixTests,
    "runChoiceTests": runChoiceTests,
    "runTrackingTests": runTrackingTests,
    "runToolbarTests": runToolbarTests,
    "runControlFillTests": runControlFillTests,
    "runControlParityTests": runControlParityTests,
    "runTouchBarTests": runTouchBarTests,
    "runTouchBarItemTests": runTouchBarItemTests,
    "runToolbarItemKindTests": runToolbarItemKindTests,
])

// AppKit's table, outline, browser and collection views, their layouts, the
// rule editor, list controllers and bindings, built on a Mac with Xcode.
// Each check prints its name and whether it held; the run on Apple's AppKit
// is the reference.
import AppKit

// The checks' colors are the light appearance's.
NSApplication.shared.appearance = NSAppearance(named: .aqua)
runGroups([
    "runTableTests": runTableTests,
    "runTablePartsTests": runTablePartsTests,
    "runOutlineTests": runOutlineTests,
    "runCollectionTests": runCollectionTests,
    "runBindingTests": runBindingTests,
    "runCollectionLayoutTests": runCollectionLayoutTests,
    "runBrowserTests": runBrowserTests,
    "runListControlTests": runListControlTests,
    "runRuleEditorTests": runRuleEditorTests,
])

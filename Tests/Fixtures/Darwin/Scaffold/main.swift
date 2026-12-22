// AppKit's views, windows, Auto Layout, stack and grid views, scroll views,
// containers, view controllers, drawers, effect views and overlays, built on
// a Mac with Xcode. Each check prints its name and whether it held; the run
// on Apple's AppKit is the reference.
import AppKit

// The checks' colors are the light appearance's.
NSApplication.shared.appearance = NSAppearance(named: .aqua)
runGroups([
    "runViewTests": runViewTests,
    "runWindowTests": runWindowTests,
    "runWindowSettingsTests": runWindowSettingsTests,
    "runLayoutTests": runLayoutTests,
    "runStackViewTests": runStackViewTests,
    "runScrollViewTests": runScrollViewTests,
    "runScrollInteractionTests": runScrollInteractionTests,
    "runContainerTests": runContainerTests,
    "runTabViewTests": runTabViewTests,
    "runGridViewTests": runGridViewTests,
    "runLayoutGapTests": runLayoutGapTests,
    "runStackGapTests": runStackGapTests,
    "runControllerTests": runControllerTests,
    "runVisualEffectTests": runVisualEffectTests,
    "runAnimationTests": runAnimationTests,
    "runDrawerTests": runDrawerTests,
    "runViewExtrasTests": runViewExtrasTests,
    "runWindowMoreTests": runWindowMoreTests,
    "runGlassEffectTests": runGlassEffectTests,
    "runOverlayTests": runOverlayTests,
    "runWindowPlaceholderTests": runWindowPlaceholderTests,
    "runViewAdditionTests": runViewAdditionTests,
    "runViewControllerAdditionTests": runViewControllerAdditionTests,
])

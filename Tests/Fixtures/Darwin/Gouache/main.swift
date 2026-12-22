// AppKit's colors, graphics contexts, drawing, Bezier paths, images and
// their representations, and OpenGL contexts, built on a Mac with Xcode.
// Each check prints its name and whether it held; the run on Apple's AppKit
// is the reference.
import AppKit

// The checks' colors are the light appearance's.
NSApplication.shared.appearance = NSAppearance(named: .aqua)
runGroups([
    "runColorTests": runColorTests,
    "runImageTests": runImageTests,
    "runDrawingTests": runDrawingTests,
    "runBezierPathTests": runBezierPathTests,
    "runImageRepTests": runImageRepTests,
    "runGraphicsAdditionTests": runGraphicsAdditionTests,
    "runOpenGLTests": runOpenGLTests,
    "runImageAdditionTests": runImageAdditionTests,
    "runImageRepAdditionTests": runImageRepAdditionTests,
    "runImageServicesTests": runImageServicesTests,
    "runOpenGLServicesTests": runOpenGLServicesTests,
    "runGraphicsServicesTests": runGraphicsServicesTests,
])

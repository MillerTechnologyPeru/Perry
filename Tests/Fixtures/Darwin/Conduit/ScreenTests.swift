import AppKit
import Foundation

// The screen's further members.

func runScreenTests() {
    let screen = NSScreen.main!
    // Observed on macOS 27.0.1 for the main screen.
    check(screen.depth.rawValue == 520, "the depth is 8 bits a sample of RGB")
    check(!NSScreen.screensHaveSeparateSpaces, "screens share their spaces")
    let description = screen.deviceDescription
    check(description[NSDeviceDescriptionKey("NSScreenNumber")] != nil, "the description gives the screen's number")
    check((description[NSDeviceDescriptionKey("NSDeviceSize")] as? NSValue)?.sizeValue == screen.frame.size, "and its size")
    check(description[NSDeviceDescriptionKey("NSDeviceIsScreen")] != nil, "and says it is a screen")
    check(screen.colorSpace != nil, "a screen has a colour space")
    check(screen.maximumExtendedDynamicRangeColorComponentValue == 1, "there is no extended range now")
    check(screen.maximumPotentialExtendedDynamicRangeColorComponentValue >= 1, "nor beyond white")
    let insets = screen.safeAreaInsets
    check(insets.top == 0 && insets.left == 0 && insets.bottom == 0 && insets.right == 0, "nothing hides part of the screen")
    check(screen.minimumRefreshInterval > 0 && screen.minimumRefreshInterval <= screen.maximumRefreshInterval, "refresh intervals are positive and ordered")
    check(screen.displayUpdateGranularity == 0, "there is no step between them")
    check(screen.lastDisplayUpdateTimestamp > 0, "the last update was some time since boot")
    let aligned = screen.backingAlignedRect(NSRect(x: 0.3, y: 0.6, width: 10.2, height: 10.7), options: .alignAllEdgesNearest)
    let scale = screen.backingScaleFactor
    check(aligned.minX * scale == (0.3 * scale).rounded() && aligned.maxY * scale == (11.3 * scale).rounded(), "edges round to whole pixels")
}

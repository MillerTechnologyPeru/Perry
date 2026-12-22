import AppKit
import Foundation

// The window's sizing, depth, tab, sharing, event and scripting members. The
// values were read back from the system's own AppKit with the same windows and
// calls (macOS 27.0.1), with the windows off screen.

private func placeholderWindow(_ style: NSWindow.StyleMask = [.titled, .closable, .resizable, .miniaturizable]) -> NSWindow {
    NSWindow(contentRect: NSRect(x: 100, y: 100, width: 200, height: 200), styleMask: style, backing: .buffered, defer: true)
}

/// Runs the main run loop until the condition holds or three seconds pass.
private func waitFor(_ condition: () -> Bool) {
    let deadline = Date(timeIntervalSinceNow: 3)
    while !condition(), Date() < deadline { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01)) }
}

func runWindowPlaceholderTests() {
    _ = NSApplication.shared
    let window = placeholderWindow()

    // Sizing and depth.
    check(NSWindow.defaultDepthLimit.rawValue == 520, "the default depth limit is 520")
    check(window.contentLayoutGuide is NSLayoutGuide && (window.contentLayoutGuide as AnyObject) === (window.contentLayoutGuide as AnyObject), "the content guide is one layout guide")
    check(window.cascadingReferenceFrame == window.frame, "windows cascade from the frame")
    let frame = window.frame
    func resizeTime(_ dx: CGFloat, _ dy: CGFloat, _ dw: CGFloat, _ dh: CGFloat) -> TimeInterval {
        window.animationResizeTime(NSRect(x: frame.minX + dx, y: frame.minY + dy, width: frame.width + dw, height: frame.height + dh))
    }
    check(resizeTime(0, 0, 0, 0) == 0, "no move takes no time")
    check(abs(resizeTime(0, 0, 50, 0) - 0.09785) < 0.0005, "50 points take about 0.098 seconds")
    check(abs(resizeTime(0, 0, 0, 100) - 0.16728) < 0.0005, "100 points take about 0.167 seconds")
    check(abs(resizeTime(150, 0, 0, 0) - 0.22113) < 0.0005, "a move of 150 points takes about 0.221 seconds")
    check(abs(resizeTime(0, 0, 300, 300) - 0.33456) < 0.0005, "the farthest edge sets the time")
    check(resizeTime(0, 0, 1000, 0) == 0.35, "long resizes take 0.35 seconds")
    check(window.resizeFlags.isEmpty && !window.worksWhenModal, "no resize flags, and no work while modal")
    check(window.miniwindowImage == nil, "no miniwindow image until set")
    window.miniwindowImage = NSImage(size: NSSize(width: 2, height: 2))
    check(window.miniwindowImage != nil, "a miniwindow image is kept")
    check(window.hasDynamicDepthLimit, "the depth limit follows the screen")
    window.setDynamicDepthLimit(false)
    check(!window.hasDynamicDepthLimit, "until told not to")
    check(window.minFullScreenContentSize == NSSize(width: 87, height: 33), "the smallest full screen size")
    check(window.maxFullScreenContentSize == NSSize(width: 100_000, height: 100_000), "the largest full screen size")
    window.minFullScreenContentSize = NSSize(width: 5, height: 6)
    check(window.minFullScreenContentSize == NSSize(width: 5, height: 6), "a full screen size is kept")
    check(window.canRepresent(NSDisplayGamut(rawValue: 1)!), "sRGB can be shown")
    check(NSWindow.windowNumber(at: NSPoint(x: -100_000, y: -100_000), belowWindowWithWindowNumber: 0) == 0, "no window far off screen")

    // Old settings that change nothing.
    check(window.gState() == 0 && window.canStoreColor(), "no graphics state, and colour")
    check(!window.isOneShot && window.preferredBackingLocation == .default && window.backingLocation == .mainMemory, "backing store defaults")
    window.isOneShot = true
    window.preferredBackingLocation = .videoMemory
    check(window.isOneShot && window.preferredBackingLocation == .videoMemory && window.backingLocation == .mainMemory, "kept, and the store stays in main memory")

    // Constraint anchoring.
    check(window.anchorAttribute(for: .horizontal) == .left && window.anchorAttribute(for: .vertical) == .top, "anchored at the top left")
    window.setAnchorAttribute(.right, for: .horizontal)
    check(window.anchorAttribute(for: .horizontal) == .right, "an anchor is kept")
    checkRaises("windowAnchorWidth", "NSInternalInconsistencyException", "a size is not an anchor") {
        placeholderWindow().setAnchorAttribute(.width, for: .horizontal)
    }
    window.updateConstraintsIfNeeded()
    window.visualizeConstraints(nil)

    // Cursor rectangles and events.
    check(window.areCursorRectsEnabled, "cursor rectangles are on")
    window.disableCursorRects()
    check(!window.areCursorRectsEnabled, "and can be turned off")
    window.enableCursorRects()
    check(window.areCursorRectsEnabled, "and on again")
    window.discardCursorRects()
    check(window.areCursorRectsEnabled, "discarding them leaves them on")
    var tracked: [NSEvent?] = []
    window.trackEvents(matching: .tabletProximity, timeout: 0, mode: RunLoop.Mode("NSEventTrackingRunLoopMode")) { event, stop in
        tracked.append(event)
        stop.pointee = true
    }
    check(tracked.count == 1 && tracked[0] == nil, "a timeout hands the handler nil once")
    window.discardEvents(matching: .tabletProximity, before: nil)
    check(window.windowTitlebarLayoutDirection == .leftToRight, "the title bar runs left to right")

    // Actions and services.
    check(window.validRequestor(forSendType: .string, returnType: nil) == nil, "no requestor without a delegate")
    check(!window.tryToPerform(Selector(("placeholderUnknownAction:")), with: nil), "an action no one takes is not performed")
    check(window.tryToPerform(#selector(NSWindow.update), with: nil), "the window takes its own actions")

    // Drawing out.
    let pdf = window.dataWithPDF(inside: NSRect(x: 0, y: 0, width: 10, height: 10))
    check(pdf.starts(with: Array("%PDF-".utf8)), "PDF of the window")
    let eps = window.dataWithEPS(inside: NSRect(x: 0, y: 0, width: 10, height: 10))
    check(eps.starts(with: Array("%!PS-Adobe-3.0 EPSF".utf8)), "EPS of the window")
    window.cacheImage(in: NSRect(x: 0, y: 0, width: 10, height: 10))
    window.discardCachedImage()
    check((window.displayLink(target: window, selector: #selector(NSWindow.update)) as AnyObject?) != nil, "a display link is made")

    // Scripting.
    check(window.hasCloseBox && window.hasTitleBar && window.isZoomable && !window.isFloatingPanel && !window.isModalPanel, "a titled window answers scripts")
    let bare = placeholderWindow([])
    check(!bare.hasCloseBox && !bare.hasTitleBar && !bare.isZoomable && !bare.isFloatingPanel, "a borderless one has none of it")
    let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 50, height: 50), styleMask: [.titled], backing: .buffered, defer: true)
    check(!panel.isZoomable && !panel.isModalPanel, "a fixed panel cannot be zoomed and is not modal")
    panel.isFloatingPanel = true
    check(panel.isFloatingPanel, "a panel can float")
    check(panel.orderedIndex == NSNotFound, "a panel is not among the ordered windows")
    check(window.orderedIndex >= 1, "a window counts from 1")
    let before = window.frame
    window.setIsZoomed(true)
    check(window.isZoomed, "zoomed by script")
    window.setIsZoomed(false)
    check(!window.isZoomed && window.frame == before, "and back")
    window.disableSnapshotRestoration()
    window.enableSnapshotRestoration()
    window.disableKeyEquivalentForDefaultButtonCell()
    window.enableKeyEquivalentForDefaultButtonCell()

    // Tabs.
    check(window.tab === window.tab, "one tab")
    window.title = "Placeholder"
    check(window.tab.title == "Placeholder" && window.tab.toolTip == "Placeholder", "the tab shows the window's title")
    let first = placeholderWindow(), above = placeholderWindow(), below = placeholderWindow()
    first.addTabbedWindow(above, ordered: .above)
    first.addTabbedWindow(below, ordered: .below)
    let group = first.tabGroup!
    check(group.windows.count == 3 && group.windows[0] === below && group.windows[1] === first && group.windows[2] === above, "tabs go after or before")
    check(group.selectedWindow === first, "the first window stays selected")
    first.selectNextTab(nil)
    first.selectPreviousTab(nil)
    check(group.selectedWindow === first, "off screen the selection stays")
    above.moveTabToNewWindow(nil)
    check(group.windows.count == 2 && above.tabGroup !== group && above.tabGroup?.windows.count == 1, "a tab moves to a group of its own")
    let single = placeholderWindow()
    let shown = single.tabGroup!.isTabBarVisible
    single.toggleTabBar(nil)
    single.toggleTabBar(nil)
    check(single.tabGroup!.isTabBarVisible == shown, "toggling the tab bar twice leaves it as it was")
    single.toggleTabOverview(nil)
    check(single.tabGroup!.isOverviewVisible, "the overview can be shown")

    // Sharing, which nothing offers here.
    check(!window.hasActiveWindowSharingSession, "the window is not shared")
    var transferError: NSError?
    window.transferWindowSharing(to: single) { transferError = $0 as NSError? }
    check(transferError?.domain == NSCocoaErrorDomain && transferError?.code == 67457, "there is no session to transfer")
    var requestError: NSError?
    window.requestSharingOfWindow(single) { requestError = $0 as NSError? }
    check(requestError == nil, "a request waits for an answer")
    var previewError: NSError?
    window.requestSharingOfWindow(usingPreview: NSImage(size: NSSize(width: 1, height: 1)), title: "Shared") { previewError = $0 as NSError? }
    check(previewError?.code == 67456, "a second request fails at once while one waits")
    waitFor { requestError != nil }
    check(requestError?.code == NSUserCancelledError, "the request is declined")

    // The window controller's sharing items.
    let controller = NSWindowController(window: placeholderWindow())
    check(controller.previewRepresentableActivityItems == nil, "no preview items until set")
    controller.previewRepresentableActivityItems = []
    check(controller.previewRepresentableActivityItems?.isEmpty == true, "set ones are kept")
}

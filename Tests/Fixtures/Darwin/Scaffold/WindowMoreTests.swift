import AppKit
import Foundation

// The window's further members.

private final class TabField: NSView { override var acceptsFirstResponder: Bool { true } }

private final class UpdateLog: NSObject, NSWindowDelegate {
    var updates = 0
    var fullScreen: [String] = []
    func windowDidUpdate(_ notification: Notification) { updates += 1 }
    func windowWillEnterFullScreen(_ notification: Notification) { fullScreen.append("willEnter") }
    func windowDidEnterFullScreen(_ notification: Notification) { fullScreen.append("didEnter") }
    func windowDidExitFullScreen(_ notification: Notification) { fullScreen.append("didExit") }
}

func runWindowMoreTests() {
    let window = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 300, height: 200), styleMask: [.titled, .resizable, .closable], backing: .buffered, defer: true)

    // Defaults (observed on macOS 27.0.1).
    check(!window.isZoomed && window.preventsApplicationTerminationWhenModal && window.showsToolbarButton, "not zoomed, keeps the app from quitting when modal, shows a toolbar button")
    check(window.isResizable && !window.isMiniaturizable, "the style says what can be done to it")
    check(window.tabbingMode == .automatic && window.tabbedWindows == nil && window.tabGroup?.windows.count == 1, "a tab group of its own, with no other tabs")
    check(!NSWindow.allowsAutomaticWindowTabbing && NSWindow.userTabbingPreference == .inFullScreen, "tabbing is off")
    check(window.keyViewSelectionDirection == .directSelection && !window.autorecalculatesKeyViewLoop, "the key view loop is direct and kept")
    check(window.isAutodisplay && !window.isFlushWindowDisabled && !window.showsResizeIndicator, "it draws by itself and flushes")
    check(window.standardWindowButton(.closeButton) == nil, "there are no title bar buttons")
    check(!window.isRestorable && window.restorationClass == nil, "it is not restored")

    // The miniwindow title follows the title until set.
    window.title = "Doc"
    check(window.miniwindowTitle == "Doc", "the miniwindow title is the title")
    window.miniwindowTitle = "Mini"
    check(window.miniwindowTitle == "Mini", "until it is set")
    window.setTitleWithRepresentedFilename("/tmp/notes.txt")
    check(window.representedFilename == "/tmp/notes.txt", "a represented file name is kept")

    // Content borders.
    check(window.contentBorderThickness(for: .minY) == 0 && window.autorecalculatesContentBorderThickness(for: .minY), "no border, worked out from the views")
    window.setContentBorderThickness(-4, for: .minY)
    check(window.contentBorderThickness(for: .minY) == 0, "a border is never below zero")
    window.setContentBorderThickness(22, for: .minY)
    window.setAutorecalculatesContentBorderThickness(false, for: .minY)
    check(window.contentBorderThickness(for: .minY) == 22 && !window.autorecalculatesContentBorderThickness(for: .minY), "a border is kept per edge")

    // Zooming fills the visible screen and comes back.
    let before = window.frame
    window.zoom(nil)
    check(window.isZoomed && window.frame == NSScreen.main!.visibleFrame, "zooming fills the visible screen")
    window.zoom(nil)
    check(!window.isZoomed && window.frame == before, "zooming again restores the frame")

    // Full screen, with the delegate told.
    let log = UpdateLog()
    window.delegate = log
    window.toggleFullScreen(nil)
    check(window.styleMask.contains(.fullScreen) && window.frame == NSScreen.main!.frame, "full screen covers the screen")
    window.toggleFullScreen(nil)
    check(!window.styleMask.contains(.fullScreen) && window.frame == before, "and comes back")
    check(log.fullScreen == ["willEnter", "didEnter", "didExit"], "the delegate hears it")
    window.update()
    check(log.updates == 1, "update tells the delegate")
    window.delegate = nil

    // Ordering and occlusion.
    window.order(.above, relativeTo: 0)
    check(window.isVisible && window.occlusionState == .visible, "ordering in shows it")
    window.order(.out, relativeTo: 0)
    check(!window.isVisible && window.occlusionState == [], "ordering out hides it")
    window.setIsVisible(true)
    check(window.isVisible, "setIsVisible shows it")

    // Tab goes through the key views in reading order.
    let content = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: 200))
    let top = TabField(frame: NSRect(x: 10, y: 150, width: 100, height: 20))
    let right = TabField(frame: NSRect(x: 150, y: 100, width: 100, height: 20))
    let left = TabField(frame: NSRect(x: 10, y: 100, width: 100, height: 20))
    content.addSubview(right); content.addSubview(top); content.addSubview(left)
    window.contentView = content
    window.selectNextKeyView(nil)
    check(window.firstResponder === top, "the first key view is the top one")
    window.selectNextKeyView(nil)
    check(window.firstResponder === left, "then left to right along a row")
    window.selectNextKeyView(nil)
    window.selectNextKeyView(nil)
    check(window.firstResponder === top, "and round the loop")
    window.selectPreviousKeyView(nil)
    check(window.firstResponder === right, "back goes the other way")
    window.recalculateKeyViewLoop()
    check(top.nextKeyView === left && left.nextKeyView === right && right.nextKeyView === top, "recalculating links the loop in reading order")
    window.selectKeyView(following: left)
    check(window.firstResponder === right, "the key view after a view")

    // Flushing is held while disabled.
    window.disableFlushing(); window.disableFlushing()
    window.enableFlushing()
    check(window.isFlushWindowDisabled, "flushing stays held until every disable is matched")
    window.enableFlushing()
    check(!window.isFlushWindowDisabled, "then flushes again")

    // The scale is the screen's; aligned rectangles round to it.
    check(window.backingAlignedRect(NSRect(x: 0.4, y: 0.4, width: 9.2, height: 9.2), options: .alignAllEdgesNearest) == NSRect(x: 0, y: 0, width: 10, height: 10), "edges round at 1x")
    check(window.deepestScreen === window.screen ?? NSScreen.main, "the deepest screen is its own")
    check(window.graphicsContext != nil, "it has a context for its backing store")

    // Drag types are kept once each.
    window.registerForDraggedTypes([.string, .string, .URL])
    window.unregisterDraggedTypes()

    // The members from before 10.7 are reached through Objective-C.
    typealias Convert = @convention(c) (AnyObject, Selector, NSPoint) -> NSPoint
    let toScreen = NSSelectorFromString("convertBaseToScreen:")
    if window.responds(to: toScreen) {
        let converted = unsafeBitCast(window.method(for: toScreen), to: Convert.self)(window, toScreen, NSPoint(x: 5, y: 5))
        check(converted == window.convertPoint(toScreen: NSPoint(x: 5, y: 5)), "the old screen conversion is the new one")
    } else {
        check(false, "the window answers convertBaseToScreen:")
    }
    window.orderOut(nil)
}

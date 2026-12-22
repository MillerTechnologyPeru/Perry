import AppKit
import Foundation

// The view's further categories: display, backing and layer conversions, the
// key view loop, tool tips, tracking rectangles, drag types and full screen.

private final class KeyField: NSView { override var acceptsFirstResponder: Bool { true } }

private final class Sorted: NSView {}

private func byTag(_ a: NSView, _ b: NSView, _ context: UnsafeMutableRawPointer?) -> ComparisonResult {
    a.frame.minX < b.frame.minX ? .orderedAscending : a.frame.minX > b.frame.minX ? .orderedDescending : .orderedSame
}

func runViewExtrasTests() {
    let view = NSView(frame: NSRect(x: 0, y: 0, width: 100, height: 100))

    // Defaults (observed on macOS 27.0.1).
    check(view.wantsDefaultClipping && !view.wantsUpdateLayer && !view.needsPanelToBecomeKey, "a view clips, has no layer update and needs no panel")
    check(view.postsFrameChangedNotifications && view.postsBoundsChangedNotifications, "it posts frame and bounds changes")
    check(view.focusRingType == .default && NSView.defaultFocusRingType == .default, "its focus ring is the default")
    check(view.toolTip == nil && view.registeredDraggedTypes.isEmpty, "no tool tip and no drag types")
    check(NSView.focusView == nil, "no view draws outside drawing")

    // Frame changes are posted while asked for.
    var frames = 0
    let observer = NotificationCenter.default.addObserver(forName: Notification.Name("NSViewFrameDidChangeNotification"), object: view, queue: nil) { _ in frames += 1 }
    view.setFrameSize(NSSize(width: 120, height: 100))
    view.postsFrameChangedNotifications = false
    view.setFrameSize(NSSize(width: 130, height: 100))
    check(frames == 1, "a frame change is posted only while the view posts them")
    NotificationCenter.default.removeObserver(observer)

    // Backing alignment at 1x: alignAllEdgesNearest rounds each edge.
    let aligned = view.backingAlignedRect(NSRect(x: 0.3, y: 0.6, width: 10.2, height: 10.7), options: .alignAllEdgesNearest)
    check(aligned == NSRect(x: 0, y: 1, width: 11, height: 10), "edges round to whole pixels at 1x")
    check(view.convertToBacking(NSRect(x: 1, y: 2, width: 3, height: 4)) == NSRect(x: 1, y: 2, width: 3, height: 4), "1x backing is points")
    check(view.convertFromBacking(NSSize(width: 6, height: 8)) == NSSize(width: 6, height: 8), "and back")

    // Sorting subviews with a C function, keeping equal ones in order.
    let a = Sorted(frame: NSRect(x: 30, y: 0, width: 1, height: 1)), b = Sorted(frame: NSRect(x: 10, y: 0, width: 1, height: 1))
    let c = Sorted(frame: NSRect(x: 20, y: 0, width: 1, height: 1))
    view.addSubview(a); view.addSubview(b); view.addSubview(c)
    view.sortSubviews(byTag, context: nil)
    check(view.subviews == [b, c, a], "subviews sort by the function")

    // The key view loop.
    let first = KeyField(frame: .zero), second = KeyField(frame: .zero), third = NSView(frame: .zero)
    first.nextKeyView = third
    third.nextKeyView = second
    check(third.previousKeyView === first && second.previousKeyView === third, "setting the next key view sets its previous one")
    check(first.nextValidKeyView === second, "the next valid key view skips one that cannot become key")
    first.nextKeyView = second
    check(third.previousKeyView == nil && second.previousKeyView === first, "relinking clears the old previous view")
    check(first.canBecomeKeyView && !third.canBecomeKeyView, "a view can become key if it accepts first responder")
    first.isHidden = true
    check(!first.canBecomeKeyView, "a hidden one cannot")
    second.nextKeyView = second
    check(second.nextValidKeyView === second, "a loop of one comes round to itself")
    third.nextKeyView = third
    check(third.nextValidKeyView == nil, "a loop with no valid view gives none")

    // Tool tips and tracking rectangles.
    view.toolTip = "Help"
    check(view.toolTip == "Help", "the tool tip is kept")
    view.removeAllToolTips()
    check(view.toolTip == nil, "removing all tool tips clears it")
    let tag = view.addTrackingRect(NSRect(x: 0, y: 0, width: 10, height: 10), owner: view, userData: nil, assumeInside: false)
    check(tag > 0 && view.trackingAreas.count == 1, "a tracking rectangle adds a tracking area")
    view.removeTrackingRect(tag)
    check(view.trackingAreas.isEmpty, "removing it takes the area away")

    // Drag types accumulate without repeats.
    view.registerForDraggedTypes([.string, .fileURL])
    view.registerForDraggedTypes([.string])
    check(view.registeredDraggedTypes == [.string, .fileURL], "drag types are kept once each")
    view.unregisterDraggedTypes()
    check(view.registeredDraggedTypes.isEmpty, "and can be cleared")

    // Full screen mode moves the view into a screen-sized window and back.
    let window = NSWindow(contentRect: NSRect(x: 50, y: 50, width: 200, height: 150), styleMask: [.titled], backing: .buffered, defer: true)
    let content = NSView(frame: NSRect(x: 0, y: 0, width: 200, height: 150))
    let inner = NSView(frame: NSRect(x: 10, y: 10, width: 50, height: 50))
    content.addSubview(inner)
    window.contentView = content
    let oldFrame = window.frame
    check(inner.enterFullScreenMode(NSScreen.main!, withOptions: nil) && inner.isInFullScreenMode, "a view enters full screen mode")
    check(inner.window?.frame == NSScreen.main!.frame, "its window covers the screen")
    inner.exitFullScreenMode(options: nil)
    check(!inner.isInFullScreenMode && inner.superview === content && window.frame == oldFrame, "leaving puts it and the window back")

    // The menu for an event is the view's menu.
    let menu = NSMenu(title: "M")
    view.menu = menu
    check(view.menu(for: NSEvent()) === menu, "a view offers its menu for a click")

    // A dragging item keeps its writer and frame; setting contents drops the provider.
    let writer = NSPasteboardItem()
    let item = NSDraggingItem(pasteboardWriter: writer)
    check(item.item as AnyObject === writer && item.draggingFrame == .zero && item.imageComponents == nil, "an item keeps its writer, with no frame or components")
    item.imageComponentsProvider = { [] }
    check(item.imageComponents?.isEmpty == true, "the components are what the provider makes")
    item.setDraggingFrame(NSRect(x: 1, y: 2, width: 3, height: 4), contents: nil)
    check(item.draggingFrame == NSRect(x: 1, y: 2, width: 3, height: 4) && item.imageComponentsProvider == nil, "setting the frame and contents drops the provider")
}

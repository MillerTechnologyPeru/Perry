import AppKit
import Foundation

// Behavior of NSWindow and NSScreen as the documentation describes it; the
// frame heights and the style rules were also read back from the system's
// own AppKit with the same calls.

final class Acceptor: NSView {
    var log: [String] = []
    var accepts = true
    var resigns = true
    var tagNumber = -1
    override var acceptsFirstResponder: Bool { accepts }
    override func becomeFirstResponder() -> Bool { log.append("become"); return true }
    override func resignFirstResponder() -> Bool { log.append("resign"); return resigns }
    override func mouseDown(with event: NSEvent) { log.append("mouseDown") }
    override func mouseUp(with event: NSEvent) { log.append("mouseUp") }
    override func mouseDragged(with event: NSEvent) { log.append("mouseDragged") }
    override func rightMouseDown(with event: NSEvent) { log.append("rightMouseDown") }
    override func scrollWheel(with event: NSEvent) { log.append("scrollWheel") }
    override func mouseMoved(with event: NSEvent) { log.append("mouseMoved") }
    override func mouseEntered(with event: NSEvent) { log.append("mouseEntered") }
    override func mouseExited(with event: NSEvent) { log.append("mouseExited") }
    override func keyDown(with event: NSEvent) { log.append("keyDown") }
    override func keyUp(with event: NSEvent) { log.append("keyUp") }
    override func flagsChanged(with event: NSEvent) { log.append("flagsChanged") }
}

/// An event of the kind, made with NSEvent's factory methods for the window's number.
func Message(_ kind: NSEvent.EventType, at point: NSPoint = .zero, window: NSWindow? = nil) -> NSEvent {
    let number = window?.windowNumber ?? 0
    switch kind {
    case .keyDown, .keyUp, .flagsChanged:
        return NSEvent.keyEvent(with: kind, location: point, modifierFlags: [], timestamp: 0, windowNumber: number, context: nil,
                                characters: "a", charactersIgnoringModifiers: "a", isARepeat: false, keyCode: 0)!
    case .mouseEntered, .mouseExited:
        return NSEvent.enterExitEvent(with: kind, location: point, modifierFlags: [], timestamp: 0, windowNumber: number, context: nil,
                                      eventNumber: 0, trackingNumber: 0, userData: nil)!
    default:
        return NSEvent.mouseEvent(with: kind, location: point, modifierFlags: [], timestamp: 0, windowNumber: number, context: nil,
                                  eventNumber: 0, clickCount: 1, pressure: 1)!
    }
}

final class Delegate: NSObject, NSWindowDelegate {
    var log: [String] = []
    var allowClose = true
    func windowShouldClose(_ sender: NSWindow) -> Bool { log.append("shouldClose"); return allowClose }
    func windowWillClose(_ notification: Notification) { log.append("willClose") }
    func windowDidBecomeKey(_ notification: Notification) { log.append("didBecomeKey") }
    func windowDidResignKey(_ notification: Notification) { log.append("didResignKey") }
    func windowDidBecomeMain(_ notification: Notification) { log.append("didBecomeMain") }
    func windowDidResignMain(_ notification: Notification) { log.append("didResignMain") }
    func windowDidResize(_ notification: Notification) { log.append("didResize") }
    func windowDidMove(_ notification: Notification) { log.append("didMove") }
    func windowWillMiniaturize(_ notification: Notification) { log.append("willMiniaturize") }
    func windowDidMiniaturize(_ notification: Notification) { log.append("didMiniaturize") }
    func windowDidDeminiaturize(_ notification: Notification) { log.append("didDeminiaturize") }
}

func runWindowTests() {
    let content = NSRect(x: 100, y: 100, width: 300, height: 200)
    func make(_ mask: NSWindow.StyleMask) -> NSWindow { NSWindow(contentRect: content, styleMask: mask, backing: .buffered, defer: true) }

    // Frames and content rectangles by style: the title bar sits on top of the content.
    check(make([.titled]).frame == NSRect(x: 100, y: 100, width: 300, height: 232), "a titled window's frame is a title bar taller than its content")
    check(make([.titled, .resizable, .closable, .miniaturizable]).frame.height == 232, "the buttons do not change that")
    check(make([]).frame == content && make([.resizable]).frame == content, "a window with no title bar has the content's frame")
    check(make([.titled, .fullSizeContentView]).frame == content, "so does one whose content extends under the title bar")
    let overlay = make([.titled, .fullSizeContentView])
    let layoutHeight = overlay.contentLayoutRect.height
    overlay.toolbar = NSToolbar(identifier: "Overlay")
    check(overlay.frame == content && overlay.contentView?.frame.size == content.size, "a full-size view extends under the toolbar")
    check(overlay.contentLayoutRect.height < layoutHeight, "the layout rect excludes the toolbar")
    overlay.toolbar = nil
    check(overlay.frame == content && overlay.contentLayoutRect.height == layoutHeight, "removing the toolbar restores the layout rect")
    let plain = NSWindow()
    check(plain.styleMask == [.titled] && plain.contentRect(forFrameRect: plain.frame) == NSRect(x: 100, y: 100, width: 100, height: 100),
          "QUIRK: NSWindow() is titled, with a 100 by 100 content area at (100, 100)")
    check(make([.titled, .utilityWindow]).frame.height == 224 && make([.titled, .hudWindow]).frame.height == 219, "utility and HUD windows have thinner title bars")
    check(NSWindow.frameRect(forContentRect: content, styleMask: [.titled]) == NSRect(x: 100, y: 100, width: 300, height: 232), "frameRect(forContentRect:styleMask:) adds the title bar")
    check(NSWindow.contentRect(forFrameRect: content, styleMask: [.titled]) == NSRect(x: 100, y: 100, width: 300, height: 168), "contentRect(forFrameRect:styleMask:) takes it off")
    let w = make([.titled, .resizable, .closable])
    check(w.contentRect(forFrameRect: w.frame) == content && w.frameRect(forContentRect: content) == w.frame, "the instance methods use the window's style")
    check(w.contentLayoutRect == NSRect(x: 0, y: 0, width: 300, height: 200), "the layout rectangle is the content area in window coordinates")

    // A new window.
    check(w.title == "" && !w.isVisible && !w.isKeyWindow && !w.isMainWindow && !w.isMiniaturized, "a new window has no title, is not shown, key or main")
    check(w.windowNumber == -1, "and has no window number until it is shown")
    check(w.alphaValue == 1 && w.isOpaque && w.hasShadow && w.isReleasedWhenClosed && !w.ignoresMouseEvents && !w.acceptsMouseMovedEvents, "its defaults")
    check(w.delegate == nil && w.initialFirstResponder == nil, "no delegate and no initial first responder")
    check(w.styleMask == [.titled, .resizable, .closable], "the style mask is kept")
    w.title = "Document"
    check(w.title == "Document", "the title is settable")
    w.alphaValue = 3; check(w.alphaValue == 1, "alpha is kept between 0 and 1")
    check(NSWindow.StyleMask.titled.rawValue == 1 && NSWindow.StyleMask.closable.rawValue == 2 && NSWindow.StyleMask.miniaturizable.rawValue == 4 && NSWindow.StyleMask.resizable.rawValue == 8, "style mask values are the platform's")
    check(NSWindow.StyleMask.fullSizeContentView.rawValue == 1 << 15 && NSWindow.StyleMask.hudWindow.rawValue == 1 << 13 && NSWindow.BackingStoreType.buffered.rawValue == 2, "so are the later ones and the backing store's")
    check(NSWindow.OrderingMode.above.rawValue == 1 && NSWindow.OrderingMode.below.rawValue == -1 && NSWindow.OrderingMode.out.rawValue == 0, "and the ordering modes")

    // The content view.
    guard let root = w.contentView else { check(false, "a window has a content view"); return }
    check(root.frame == NSRect(x: 0, y: 0, width: 300, height: 200) && root.window === w, "the content view fills the content area, in the window")
    let frameView = root.superview
    check(frameView?.window === w, "a titled window has a frame view before it is shown")
    check(frameView?.responds(to: NSSelectorFromString("swipeWithEvent:")) == true, "the frame view handles swipe events")
    check(root.nextResponder === w, "its next responder is the window")
    check(w.firstResponder === w, "the window is first responder until another is chosen")
    let inner = NSView(frame: NSRect(x: 10, y: 10, width: 50, height: 50)); root.addSubview(inner)
    check(inner.window === w, "views added below it are in the window")
    let replacement = NSView(frame: NSRect(x: 5, y: 5, width: 5, height: 5))
    w.contentView = replacement
    check(replacement.frame == NSRect(x: 0, y: 0, width: 300, height: 200) && replacement.window === w && root.window == nil && inner.window == nil, "a new content view is fitted and the old tree leaves the window")
    check(root.superview == nil && replacement.superview === frameView, "the frame view stays when content changes")
    check(root.nextResponder == nil && replacement.nextResponder === w, "responder links follow")
    w.contentView = nil
    check(w.contentView == nil && replacement.window == nil, "a window may have no content view")
    w.contentView = root
    check(root.window === w && inner.window === w, "and be given one again")

    // Setting the frame resizes the content view, which resizes what autoresizes.
    let resizing = NSView(frame: NSRect(x: 10, y: 10, width: 100, height: 100)); resizing.autoresizingMask = [.width, .height]; root.addSubview(resizing)
    let delegate = Delegate(); w.delegate = delegate
    w.setFrame(NSRect(x: 100, y: 100, width: 400, height: 332), display: false)
    check(root.frame == NSRect(x: 0, y: 0, width: 400, height: 300) && resizing.frame == NSRect(x: 10, y: 10, width: 200, height: 200), "the content view takes the frame's content size and its subviews follow their masks")
    check(delegate.log == ["didResize"], "the delegate hears of the new size")
    delegate.log = []
    w.setFrameOrigin(NSPoint(x: 1, y: 2))
    check(w.frame == NSRect(x: 1, y: 2, width: 400, height: 332) && delegate.log == ["didMove"], "setFrameOrigin: moves only")
    w.setFrameTopLeftPoint(NSPoint(x: 10, y: 500))
    check(w.frame.origin == NSPoint(x: 10, y: 168), "setFrameTopLeftPoint: puts the top left corner there")
    w.setContentSize(NSSize(width: 100, height: 100))
    check(w.frame == NSRect(x: 10, y: 368, width: 100, height: 132) && root.frame.size == NSSize(width: 100, height: 100), "setContentSize: keeps the top left corner")
    w.setFrame(w.frame, display: false)
    delegate.log = []
    w.setFrame(NSRect(x: 10, y: 368, width: 100, height: 132), display: false)
    check(delegate.log.isEmpty, "setting the same frame tells nobody")
    w.minSize = NSSize(width: 150, height: 120)
    w.setFrame(NSRect(x: 0, y: 0, width: 50, height: 50), display: false)
    check(w.minSize == NSSize(width: 150, height: 120) && w.frame.size == NSSize(width: 50, height: 50), "minimum and maximum sizes are kept, not enforced")
    w.setFrame(NSRect(x: 100, y: 100, width: 300, height: 232), display: false)
    w.styleMask = [.resizable]
    check(w.frame == content && root.frame == NSRect(x: 0, y: 0, width: 300, height: 200), "changing the style keeps the content rectangle")
    w.styleMask = [.titled, .resizable, .closable]
    check(w.frame == NSRect(x: 100, y: 100, width: 300, height: 232), "and so does changing it back")
    w.delegate = nil

    // Window and screen coordinates.
    check(w.convertPoint(toScreen: NSPoint(x: 1, y: 2)) == NSPoint(x: 101, y: 102) && w.convertPoint(fromScreen: NSPoint(x: 101, y: 102)) == NSPoint(x: 1, y: 2), "points convert by the content area's corner")
    check(w.convertToScreen(NSRect(x: 1, y: 2, width: 4, height: 4)) == NSRect(x: 101, y: 102, width: 4, height: 4) && w.convertFromScreen(NSRect(x: 101, y: 102, width: 4, height: 4)) == NSRect(x: 1, y: 2, width: 4, height: 4), "rectangles too")

    // Showing and hiding, key and main.
    let d = Delegate(); w.delegate = d
    w.orderFront(nil)
    check(w.isVisible && w.windowNumber > 0 && !w.isKeyWindow, "orderFront: shows the window without making it key")
    let number = w.windowNumber
    w.orderOut(nil); w.orderFront(nil)
    check(w.windowNumber == number, "the number is kept when it is shown again")
    d.log = []
    w.makeKeyAndOrderFront(nil)
    check(w.isKeyWindow && w.isMainWindow && d.log == ["didBecomeKey", "didBecomeMain"], "makeKeyAndOrderFront: makes it key and main, and tells the delegate")
    let second = make([.titled]); let d2 = Delegate(); second.delegate = d2
    second.makeKeyAndOrderFront(nil)
    check(second.isKeyWindow && !w.isKeyWindow && !w.isMainWindow && second.isMainWindow, "another window takes both over")
    check(d.log.suffix(2) == ["didResignKey", "didResignMain"] && d2.log == ["didBecomeKey", "didBecomeMain"], "the delegates hear of it")
    w.makeKey()
    check(w.isKeyWindow && !second.isKeyWindow && second.isMainWindow && !w.isMainWindow, "makeKeyWindow does not make it main")
    w.makeMain()
    check(w.isMainWindow && !second.isMainWindow, "makeMainWindow does")
    d.log = []
    w.orderOut(nil)
    check(!w.isVisible && !w.isKeyWindow && !w.isMainWindow && d.log == ["didResignKey", "didResignMain"], "orderOut: takes it off the screen and out of key and main")
    d.log = []; w.orderOut(nil)
    check(d.log.isEmpty, "a window that is not shown is left alone")
    let borderless = make([]), resizable = make([.resizable])
    check(w.canBecomeKey && !borderless.canBecomeKey && !resizable.canBecomeKey, "only a titled window can become key")
    check(w.canBecomeMain && resizable.canBecomeMain && !borderless.canBecomeMain, "a titled or resizable one can become main")
    borderless.makeKeyAndOrderFront(nil)
    check(borderless.isVisible && !borderless.isKeyWindow && !borderless.isMainWindow, "a window that cannot become key is shown but not key")
    resizable.makeKeyAndOrderFront(nil)
    check(resizable.isMainWindow && !resizable.isKeyWindow, "and one that can only become main is main")
    second.orderOut(nil); resizable.orderOut(nil); borderless.orderOut(nil)

    // Miniaturize and close.
    let m = make([.titled, .closable, .miniaturizable]); let dm = Delegate(); m.delegate = dm
    m.miniaturize(nil)
    check(!m.isMiniaturized && dm.log.isEmpty, "a window that is not shown is not miniaturized")
    dm.log = []; dm.allowClose = false
    m.performClose(nil)
    check(m.isVisible && dm.log == ["shouldClose"], "performClose: asks the delegate, and stops if it says no")
    dm.allowClose = true; dm.log = []
    m.performClose(nil)
    check(!m.isVisible && dm.log == ["shouldClose", "willClose"], "and closes when it says yes")
    let noButton = make([.titled]); let dn = Delegate(); noButton.delegate = dn; noButton.orderFront(nil)
    noButton.performClose(nil)
    check(noButton.isVisible && dn.log.isEmpty, "a window with no close button does not performClose")
    noButton.close()
    check(!noButton.isVisible && dn.log == ["willClose"], "but close does not ask")

    // Notifications are posted for everyone who listens.
    var heard = 0
    let token = NotificationCenter.default.addObserver(forName: Notification.Name("NSWindowDidBecomeKeyNotification"), object: second, queue: nil) { _ in heard += 1 }
    second.makeKey()
    NotificationCenter.default.removeObserver(token)
    check(heard == 1, "NSWindowDidBecomeKeyNotification is posted")
    second.orderOut(nil)

    // First responder.
    let fr = make([.titled]); let frRoot = fr.contentView!
    let first = Acceptor(frame: NSRect(x: 0, y: 0, width: 10, height: 10)), second1 = Acceptor(frame: NSRect(x: 20, y: 0, width: 10, height: 10)), refuser = Acceptor(frame: .zero)
    frRoot.addSubview(first); frRoot.addSubview(second1); frRoot.addSubview(refuser)
    refuser.accepts = false
    check(fr.makeFirstResponder(first) && fr.firstResponder === first && first.log == ["become"], "makeFirstResponder: makes an accepting view first responder")
    check(fr.makeFirstResponder(first) && first.log == ["become"], "choosing the one that already is does nothing")
    check(!fr.makeFirstResponder(refuser) && fr.firstResponder === fr && first.log == ["become", "resign"], "a view that does not accept leaves the window as first responder")
    check(fr.makeFirstResponder(second1) && fr.firstResponder === second1, "another can be chosen after that")
    second1.resigns = false
    check(!fr.makeFirstResponder(first) && fr.firstResponder === second1, "a first responder that will not resign keeps its place")
    second1.resigns = true
    check(fr.makeFirstResponder(nil) && fr.firstResponder === fr && second1.log.suffix(1) == ["resign"], "nil puts first responder on the window")
    fr.makeFirstResponder(first); check(fr.makeFirstResponder(fr) && fr.firstResponder === fr, "so does the window itself")
    check(!fr.makeFirstResponder(Acceptor()), "a view that is in no window of its own is refused")
    fr.makeFirstResponder(second1)
    second1.removeFromSuperview()
    check(fr.firstResponder === fr, "a first responder that leaves the window hands it back to the window")
    let nested = NSView(), nestedChild = Acceptor(); nested.addSubview(nestedChild); frRoot.addSubview(nested)
    fr.makeFirstResponder(nestedChild)
    nested.removeFromSuperview()
    check(fr.firstResponder === fr, "so does one whose ancestor leaves")
    let initial = Acceptor(); frRoot.addSubview(initial); fr.initialFirstResponder = initial
    fr.orderFront(nil)
    check(fr.firstResponder === initial, "the initial first responder takes focus when the window is first shown")
    fr.orderOut(nil)

    // Event routing.
    let ev = make([.titled]); let evRoot = ev.contentView!
    let target = Acceptor(frame: NSRect(x: 10, y: 10, width: 50, height: 50))
    let behind = Acceptor(frame: NSRect(x: 100, y: 10, width: 50, height: 50))
    evRoot.addSubview(target); evRoot.addSubview(behind)
    behind.accepts = false
    ev.orderFront(nil)
    ev.sendEvent(Message(.leftMouseDown, at: NSPoint(x: 20, y: 20)))
    check(target.log == ["become", "mouseDown"] && ev.firstResponder === target, "a left press goes to the view under the pointer, which becomes first responder")
    ev.sendEvent(Message(.leftMouseDown, at: NSPoint(x: 120, y: 20)))
    check(behind.log == ["mouseDown"] && ev.firstResponder === target, "a view that does not accept first responder still gets the press")
    ev.sendEvent(Message(.leftMouseDragged, at: NSPoint(x: 20, y: 20)))
    check(behind.log == ["mouseDown", "mouseDragged"], "a drag goes to the view the press began on, wherever the pointer is")
    ev.sendEvent(Message(.leftMouseUp, at: NSPoint(x: 20, y: 20)))
    check(behind.log.last == "mouseUp", "and so does the release")
    ev.sendEvent(Message(.leftMouseUp, at: NSPoint(x: 20, y: 20)))
    check(target.log.last == "mouseUp", "a release with no press goes to the view under the pointer")
    ev.sendEvent(Message(.rightMouseDown, at: NSPoint(x: 20, y: 20)))
    check(target.log.last == "rightMouseDown", "a right press goes there as a right press")
    ev.sendEvent(Message(.keyDown)); ev.sendEvent(Message(.keyUp)); ev.sendEvent(Message(.flagsChanged))
    check(target.log.suffix(3) == ["keyDown", "keyUp", "flagsChanged"], "key events go to the first responder")
    let count = target.log.count
    ev.sendEvent(Message(.mouseMoved, at: NSPoint(x: 20, y: 20)))
    check(target.log.count == count, "mouse-moved events are ignored unless the window accepts them")
    ev.acceptsMouseMovedEvents = true
    ev.sendEvent(Message(.mouseMoved, at: NSPoint(x: 20, y: 20)))
    check(target.log.last == "mouseMoved", "and then go to the first responder")
    ev.sendEvent(Message(.leftMouseDown, at: NSPoint(x: 300, y: 190)))
    check(ev.firstResponder === target, "a press on a view that does not accept first responder leaves it where it was")
    ev.ignoresMouseEvents = true
    let beforeIgnored = target.log.count
    ev.sendEvent(Message(.leftMouseDown, at: NSPoint(x: 20, y: 20)))
    check(target.log.count == beforeIgnored, "a window that ignores mouse events passes none")
    ev.ignoresMouseEvents = false
    ev.sendEvent(Message(.mouseEntered, at: NSPoint(x: 20, y: 20)))
    check(target.log.last == "mouseEntered", "without one, to the view under the pointer")
    // With no view under the pointer, the window itself is the target and the event goes nowhere.
    ev.contentView = nil
    ev.sendEvent(Message(.leftMouseDown, at: NSPoint(x: 20, y: 20))); ev.sendEvent(Message(.keyDown))
    ev.orderOut(nil)

    // A subclass of the window sees the events.
    final class WindowThatListens: NSWindow { var down = 0; override func mouseDown(with event: NSEvent) { down += 1 } }
    let listening = WindowThatListens(contentRect: content, styleMask: [.titled], backing: .buffered, defer: true)
    listening.contentView = nil
    listening.sendEvent(Message(.leftMouseDown, at: NSPoint(x: 5, y: 5)))
    check(listening.down == 1, "with nothing under the pointer, the window itself receives the press")

    // NSEvent.window finds the window by its number.
    let numbered = make([.titled]); numbered.orderFront(nil)
    check(Message(.keyDown, window: numbered).window === numbered, "an event's window is the one with its number")
    let keyCopy = Message(.keyDown, window: numbered).copy() as? NSEvent
    check(keyCopy?.window === numbered && keyCopy?.type == .keyDown && keyCopy?.characters == "a", "a copied key event retains its window and text")
    check(Message(.keyDown).window == nil && NSEvent().window == nil, "and nil when the number is zero")
    weak var gone: NSWindow?
    autoreleasepool {
        let temp = make([.titled]); temp.orderFront(nil)
        gone = temp
    }
    check(gone == nil && Message(.keyDown, window: nil).window == nil, "a window is not kept alive by its number")


    // Selectors are the platform's.
    for name in ["initWithContentRect:styleMask:backing:defer:", "contentView", "setContentView:", "frame", "setFrame:display:", "setFrameOrigin:", "setFrameTopLeftPoint:", "setContentSize:", "frameRectForContentRect:", "contentRectForFrameRect:", "styleMask", "setStyleMask:", "title", "setTitle:", "isVisible", "makeKeyAndOrderFront:", "orderFront:", "orderOut:", "orderBack:", "orderFrontRegardless", "isKeyWindow", "isMainWindow", "canBecomeKeyWindow", "canBecomeMainWindow", "makeKeyWindow", "makeMainWindow", "becomeKeyWindow", "resignKeyWindow", "firstResponder", "makeFirstResponder:", "initialFirstResponder", "sendEvent:", "delegate", "setDelegate:", "screen", "backingScaleFactor", "convertPointToScreen:", "convertRectFromScreen:", "windowNumber", "alphaValue", "isOpaque", "hasShadow", "ignoresMouseEvents", "acceptsMouseMovedEvents", "isReleasedWhenClosed", "isMiniaturized", "miniaturize:", "deminiaturize:", "performClose:", "close", "minSize", "maxSize", "contentLayoutRect", "display", "displayIfNeeded", "layoutIfNeeded"] {
        check(w.responds(to: Selector((name))), "\(name) is a selector of NSWindow")
    }
    check(NSWindow.responds(to: Selector(("frameRectForContentRect:styleMask:"))) && NSWindow.responds(to: Selector(("contentRectForFrameRect:styleMask:"))), "the class methods are the platform's")
    for name in ["frame", "visibleFrame", "backingScaleFactor", "localizedName", "maximumFramesPerSecond", "convertRectToBacking:", "convertRectFromBacking:"] {
        check(NSScreen.instancesRespond(to: Selector((name))), "\(name) is a selector of NSScreen")
    }
    check(NSScreen.responds(to: Selector(("mainScreen"))) && NSScreen.responds(to: Selector(("screens"))) && NSScreen.responds(to: Selector(("deepestScreen"))), "the class selectors of NSScreen")
    check(NSProtocolFromString("NSWindowDelegate") != nil, "NSWindowDelegate exists as a protocol")

    // A dynamically registered window or input view can look up its
    // protocols by name without a static reference to the protocol.
    for name in ["NSDraggingSource", "NSTextInputClient", "CALayerDelegate"] {
        check(NSProtocolFromString(name) != nil, "\(name) exists as a protocol")
    }

    // Display plumbing runs once the window is visible.
    final class Marker: NSView { var drawn = 0; override func viewWillDraw() { drawn += 1 } }
    let dw = make([.titled]); let marker = Marker(frame: NSRect(x: 0, y: 0, width: 10, height: 10)); dw.contentView!.addSubview(marker)
    check(marker.needsDisplay && marker.needsLayout, "a view that joins a window needs layout and display")
    dw.displayIfNeeded()
    check(marker.needsDisplay && marker.drawn == 0, "a window that is not visible displays nothing")
    dw.orderFront(nil)
    dw.displayIfNeeded()
    check(!marker.needsDisplay && !marker.needsLayout && marker.drawn == 1, "a visible window lays out and displays the marked views, clearing the marks")
    dw.displayIfNeeded()
    check(marker.drawn == 1, "and does not display them again")
    marker.needsDisplay = true
    check(marker.needsDisplay, "a view in a window can be marked")
    marker.isHidden = true; dw.display()
    check(marker.drawn == 1, "hidden views are not displayed")
    marker.isHidden = false; dw.display()
    check(marker.drawn == 2 && !marker.needsDisplay, "display() displays whether marked or not")
    marker.frame = NSRect(x: 0, y: 0, width: 20, height: 20)
    check(marker.needsDisplay, "a resize marks a view in a window")
    marker.removeFromSuperview()
    check(!marker.needsDisplay && marker.window == nil, "leaving the window clears the mark")
    dw.layoutIfNeeded()
    dw.orderOut(nil)
}

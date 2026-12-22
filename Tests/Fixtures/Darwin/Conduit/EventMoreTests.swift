import AppKit
import CoreGraphics
import Foundation

// The event's class settings, monitors, what the application learns from the
// events it sends, and events made from Core Graphics events.

private func key(_ code: UInt16, _ plain: String) -> NSEvent {
    NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                     characters: plain, charactersIgnoringModifiers: plain, isARepeat: false, keyCode: code)!
}

func runEventMoreTests() {
    // Class settings (observed on macOS 27.0.1).
    check(NSEvent.doubleClickInterval == 0.5 && NSEvent.keyRepeatDelay == 0.5, "half a second for double clicks and key repeat")
    check(abs(NSEvent.keyRepeatInterval - 1.0 / 12) < 0.001, "a twelfth of a second between repeats")
    check(NSEvent.isSwipeTrackingFromScrollEventsEnabled, "swipes may be tracked")
    NSEvent.isMouseCoalescingEnabled = false
    check(!NSEvent.isMouseCoalescingEnabled, "coalescing can be turned off")
    NSEvent.isMouseCoalescingEnabled = true


    // Characters with other modifiers, by the U.S. layout (observed on macOS 27.0.1 with keyCode 0).
    let a = key(0, "a")
    check(a.characters(byApplyingModifiers: .shift) == "A", "shift gives the capital")
    check(a.characters(byApplyingModifiers: .option) == "å", "option gives the option character")
    check(a.characters(byApplyingModifiers: .control) == "\u{1}", "control gives the control character")
    check(a.characters(byApplyingModifiers: .command) == "a", "command leaves the plain character")

    // The application learns the pointer, buttons and keys from what it sends.
    let app = NSApplication.shared
    let window = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 100, height: 100), styleMask: [.titled], backing: .buffered, defer: true)
    window.orderFront(nil)
    let down = NSEvent.mouseEvent(with: .leftMouseDown, location: NSPoint(x: 10, y: 20), modifierFlags: [.shift], timestamp: 0,
                                  windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
    app.sendEvent(down)
    check(NSEvent.pressedMouseButtons == 1, "the primary button is down")
    check(NSEvent.mouseLocation == window.convertPoint(toScreen: NSPoint(x: 10, y: 20)), "the pointer is where the press was, on the screen")
    check(NSEvent.modifierFlags == [.shift], "the flags are the event's")
    check(window.mouseLocationOutsideOfEventStream == NSPoint(x: 10, y: 20), "the window finds the pointer in its coordinates")
    let up = NSEvent.mouseEvent(with: .leftMouseUp, location: NSPoint(x: 10, y: 20), modifierFlags: [], timestamp: 0,
                                windowNumber: window.windowNumber, context: nil, eventNumber: 2, clickCount: 1, pressure: 0)!
    app.sendEvent(up)
    check(NSEvent.pressedMouseButtons == 0, "and up again")

    // A local monitor sees the events it asks for, and can replace or drop them.
    var seen: [NSEvent.EventType] = []
    let monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { event in
        seen.append(event.type)
        return nil
    }
    check(monitor != nil, "adding a monitor gives a token")
    app.sendEvent(a)
    app.sendEvent(up)
    check(seen == [.keyDown], "the monitor sees only the kinds it asked for")
    if let monitor { NSEvent.removeMonitor(monitor) }
    app.sendEvent(a)
    check(seen.count == 1, "a removed monitor sees nothing")
    check(NSEvent.addGlobalMonitorForEvents(matching: .any, handler: { _ in }) != nil, "a global monitor can be added")

    // Periodic events arrive on the application's queue.
    NSEvent.startPeriodicEvents(afterDelay: 0, withPeriod: 0.01)
    let periodic = app.nextEvent(matching: .periodic, until: Date(timeIntervalSinceNow: 1), inMode: .default, dequeue: true)
    NSEvent.stopPeriodicEvents()
    check(periodic?.type == .periodic, "a periodic event is posted")

    // An event from Core Graphics: its kind, flags and key, placed from the bottom left of the main screen.
    if let source = CGEventSource(stateID: .privateState), let cg = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: true) {
        cg.flags = .maskShift
        cg.location = CGPoint(x: 40, y: 30)
        let event = NSEvent(cgEvent: cg)
        check(event?.type == .keyDown && event?.keyCode == 0, "a key event keeps its kind and code")
        check(event?.modifierFlags.contains(.shift) == true, "and its flags")
        check(event?.locationInWindow.y == (NSScreen.main?.frame.height ?? 0) - 30, "its place is flipped to count from the bottom")
    } else {
        check(false, "a Core Graphics event can be made")
    }
    window.orderOut(nil)
}

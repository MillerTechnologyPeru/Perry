import AppKit
import Foundation

// Gesture recognizers: their settings, and how a window gives them its mouse
// events before the views see them.

private final class GestureTarget: NSObject {
    var states: [NSGestureRecognizer.State] = []
    @objc func fired(_ recognizer: NSGestureRecognizer) { states.append(recognizer.state) }
}

private final class MouseLog: NSView {
    var log: [String] = []
    override func mouseDown(with event: NSEvent) { log.append("down") }
    override func mouseDragged(with event: NSEvent) { log.append("dragged") }
    override func mouseUp(with event: NSEvent) { log.append("up") }
}

private func mouse(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat, in window: NSWindow, clicks: Int = 1) -> NSEvent {
    NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                       windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: clicks, pressure: 1)!
}

func runGestureTests() {
    // Defaults, as a Mac reports them (observed on macOS 27.0.1).
    let plain = NSGestureRecognizer(target: nil, action: nil)
    check(plain.state == .possible && plain.isEnabled && plain.view == nil, "a recognizer starts possible, enabled and on no view")
    check(plain.allowedTouchTypes == .direct, "it takes direct touches")
    check(!plain.delaysPrimaryMouseButtonEvents && !plain.delaysKeyEvents, "a plain recognizer delays nothing")
    let pan = NSPanGestureRecognizer(target: nil, action: nil)
    check(pan.delaysPrimaryMouseButtonEvents, "a pan recognizer delays primary button events")
    check(pan.buttonMask == 1, "it follows the primary button")
    let press = NSPressGestureRecognizer(target: nil, action: nil)
    check(press.minimumPressDuration == 0.25 && press.allowableMovement == 5, "a press needs a quarter second within five points")
    let click = NSClickGestureRecognizer(target: nil, action: nil)
    check(click.numberOfClicksRequired == 1 && click.buttonMask == 1, "a click recognizer wants one primary click")
    click.numberOfClicksRequired = 0
    check(click.numberOfClicksRequired == 1, "it needs at least one click")
    check(NSMagnificationGestureRecognizer(target: nil, action: nil).magnification == 0, "a magnification starts at zero")
    check(NSRotationGestureRecognizer(target: nil, action: nil).rotation == 0, "a rotation starts at zero")

    // A click recognizer on a view: the click goes through it, and the view still sees the events.
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 200), styleMask: [.titled], backing: .buffered, defer: true)
    let view = MouseLog(frame: NSRect(x: 0, y: 0, width: 200, height: 200))
    window.contentView = view
    window.orderFront(nil)
    let target = GestureTarget()
    let clicker = NSClickGestureRecognizer(target: target, action: #selector(GestureTarget.fired(_:)))
    view.addGestureRecognizer(clicker)
    check(clicker.view === view && view.gestureRecognizers.contains(clicker), "adding a recognizer attaches it to the view")
    window.sendEvent(mouse(.leftMouseDown, 50, 50, in: window))
    window.sendEvent(mouse(.leftMouseUp, 50, 50, in: window))
    check(target.states == [.ended], "a click ends the click recognizer and sends its action")
    check(clicker.state == .possible, "after the click it is possible again")
    check(view.log == ["down", "up"], "the view still sees the click")

    // A pan recognizer delays the press, then takes the drag; the view sees none of it.
    view.removeGestureRecognizer(clicker)
    check(clicker.view == nil && view.gestureRecognizers.isEmpty, "removing a recognizer detaches it")
    view.log = []
    target.states = []
    let panner = NSPanGestureRecognizer(target: target, action: #selector(GestureTarget.fired(_:)))
    view.addGestureRecognizer(panner)
    window.sendEvent(mouse(.leftMouseDown, 50, 50, in: window))
    check(view.log.isEmpty, "the press is held while the pan may begin")
    window.sendEvent(mouse(.leftMouseDragged, 70, 50, in: window))
    window.sendEvent(mouse(.leftMouseDragged, 90, 50, in: window))
    window.sendEvent(mouse(.leftMouseUp, 90, 50, in: window))
    check(target.states.first == .began && target.states.last == .ended, "the drag begins, changes and ends the pan")
    check(view.log.isEmpty, "the view does not see the panned drag")

    // A press without movement that is released at once fails the pan, and the held events reach the view.
    target.states = []
    window.sendEvent(mouse(.leftMouseDown, 50, 50, in: window))
    window.sendEvent(mouse(.leftMouseUp, 50, 50, in: window))
    check(target.states.isEmpty, "a click does not pan")
    check(view.log == ["down", "up"], "the held press and the release reach the view")

    // A disabled recognizer sees nothing.
    panner.isEnabled = false
    view.log = []
    window.sendEvent(mouse(.leftMouseDown, 50, 50, in: window))
    check(view.log == ["down"], "a disabled recognizer holds nothing back")
    window.sendEvent(mouse(.leftMouseUp, 50, 50, in: window))
    window.orderOut(nil)
}

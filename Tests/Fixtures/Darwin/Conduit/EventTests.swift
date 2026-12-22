import CoreGraphics
import AppKit
import Foundation

// An event reports what a subclass says; the base class is a plain
// application-defined event with every detail zero.
final class KeyPress: NSEvent {
    override var type: NSEvent.EventType { .keyDown }
    override var modifierFlags: NSEvent.ModifierFlags { [.shift, .command] }
    override var characters: String? { "A" }
    override var charactersIgnoringModifiers: String? { "a" }
    override var keyCode: UInt16 { 0 }
    override var isARepeat: Bool { true }
    override var timestamp: TimeInterval { 7.5 }
}

func runEventFactoryTests() {
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 10, height: 10), styleMask: [.titled], backing: .buffered, defer: true)
    window.orderFront(nil)
    // Details are kept as given; the flags are not masked (observed on macOS 27.0.1).
    let mouse = NSEvent.mouseEvent(with: .leftMouseDown, location: NSPoint(x: 3, y: 4), modifierFlags: NSEvent.ModifierFlags(rawValue: 0x100108), timestamp: 12.5, windowNumber: window.windowNumber, context: nil, eventNumber: 7, clickCount: 2, pressure: 0.5)
    check(mouse?.type == .leftMouseDown && mouse?.locationInWindow == NSPoint(x: 3, y: 4) && mouse?.timestamp == 12.5, "a mouse event keeps its kind, place and time")
    check(mouse?.modifierFlags.rawValue == 0x100108 && mouse?.eventNumber == 7 && mouse?.clickCount == 2 && mouse?.pressure == 0.5, "and its flags unmasked, number, clicks and pressure")
    check(mouse?.window === window && mouse?.windowNumber == window.windowNumber, "its window is found by number")
    check(NSEvent.mouseEvent(with: .mouseMoved, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 99999, context: nil, eventNumber: 0, clickCount: 0, pressure: 0)?.window == nil, "a number with no window gives none")
    check(NSEvent.mouseEvent(with: .otherMouseUp, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 0)?.buttonNumber == 0, "the button number is 0, even for other buttons")
    for type in [NSEvent.EventType.leftMouseUp, .rightMouseDown, .rightMouseUp, .otherMouseDown, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged, .mouseMoved] {
        check(NSEvent.mouseEvent(with: type, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 0, pressure: 0)?.type == type, "a mouse event can be \(type)")
    }

    let key = NSEvent.keyEvent(with: .keyDown, location: NSPoint(x: 1, y: 2), modifierFlags: [.shift, .command], timestamp: 3, windowNumber: 0, context: nil, characters: "A", charactersIgnoringModifiers: "a", isARepeat: true, keyCode: 0)
    check(key?.type == .keyDown && key?.characters == "A" && key?.charactersIgnoringModifiers == "a" && key?.isARepeat == true && key?.keyCode == 0, "a key event keeps its text, repeat flag and code")
    check(key?.modifierFlags == [.shift, .command] && key?.timestamp == 3 && key?.locationInWindow == NSPoint(x: 1, y: 2) && key?.window == nil, "and its flags, time and place")
    check(NSEvent.keyEvent(with: .keyUp, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, characters: "b", charactersIgnoringModifiers: "b", isARepeat: false, keyCode: 11)?.type == .keyUp, "a key up")
    let flags = NSEvent.keyEvent(with: .flagsChanged, location: .zero, modifierFlags: .shift, timestamp: 0, windowNumber: 0, context: nil, characters: "x", charactersIgnoringModifiers: "x", isARepeat: false, keyCode: 56)
    check(flags?.type == .flagsChanged && flags?.keyCode == 56, "a flags-changed event keeps its kind and key code")

    let other = NSEvent.otherEvent(with: .applicationDefined, location: NSPoint(x: 5, y: 6), modifierFlags: .option, timestamp: 9, windowNumber: 0, context: nil, subtype: 3, data1: 4, data2: 5)
    check(other?.type == .applicationDefined && other?.subtype.rawValue == 3 && other?.data1 == 4 && other?.data2 == 5, "an application-defined event keeps its subtype and data")
    check(other?.locationInWindow == NSPoint(x: 5, y: 6) && other?.modifierFlags == .option && other?.timestamp == 9, "and its place, flags and time")
    for type in [NSEvent.EventType.appKitDefined, .systemDefined, .periodic] {
        check(NSEvent.otherEvent(with: type, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, subtype: 0, data1: 0, data2: 0)?.type == type, "an other event can be \(type)")
    }
    check(NSEvent.EventSubtype.windowExposed.rawValue == 0 && NSEvent.EventSubtype.applicationActivated.rawValue == 1 && NSEvent.EventSubtype.applicationDeactivated.rawValue == 2 && NSEvent.EventSubtype.windowMoved.rawValue == 4 && NSEvent.EventSubtype.screenChanged.rawValue == 8, "subtype values")
    check(NSEvent.EventSubtype.powerOff.rawValue == 1 && NSEvent.EventSubtype.mouseEvent.rawValue == 0 && NSEvent.EventSubtype.tabletPoint.rawValue == 1 && NSEvent.EventSubtype.tabletProximity.rawValue == 2 && NSEvent.EventSubtype.touch.rawValue == 3, "more subtype values")
}

func runEventTests() {
    let plain = NSEvent()
    check(plain.type == .applicationDefined && plain.timestamp == 0 && plain.windowNumber == 0, "a plain event is application-defined, at time zero")

    let key = KeyPress()
    check(key.type == .keyDown && key.characters == "A" && key.charactersIgnoringModifiers == "a", "a subclass reports its own key")
    check(key.modifierFlags.contains(.shift) && key.modifierFlags.contains(.command) && !key.modifierFlags.contains(.option), "modifier flags combine")
    check(key.isARepeat && key.timestamp == 7.5, "a subclass reports repeat and time")

    // The ObjC runtime sees the property and its getter under the names the SDK has.
    check((key as NSObject).responds(to: Selector(("isARepeat"))), "isARepeat is the getter's selector")
    check((key as NSObject).value(forKey: "ARepeat") as? Bool == true, "the property is called ARepeat")
    check((plain as NSObject).responds(to: Selector(("isDirectionInvertedFromDevice"))), "isDirectionInvertedFromDevice is the getter's selector")

    // Values the platform fixed.
    check(NSEvent.EventType.leftMouseDown.rawValue == 1 && NSEvent.EventType.keyDown.rawValue == 10, "event types keep their values")
    check(NSEvent.EventType.rotate.rawValue == 18 && NSEvent.EventType.scrollWheel.rawValue == 22 && NSEvent.EventType.mouseCancelled.rawValue == 40, "with the gaps where kinds were retired")
    check(NSEvent.ModifierFlags.shift.rawValue == 1 << 17 && NSEvent.ModifierFlags.function.rawValue == 1 << 23, "modifier flags sit in the high half")
    check(NSEvent.ModifierFlags.deviceIndependentFlagsMask.rawValue == 0xffff0000, "the device independent mask covers the high half")
    check(NSEvent.EventTypeMask.keyDown.rawValue == 1 << 10 && NSEvent.EventTypeMask.any.rawValue == UInt64.max, "masks are a bit per type, or all")
    check(NSEvent.Phase.began.rawValue == 1 && NSEvent.Phase.mayBegin.rawValue == 32, "phases are bits")
}

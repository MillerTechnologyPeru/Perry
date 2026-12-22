import AppKit
import Foundation

// An event's tablet, touch and pressure details, entered and exited events,
// and archiving and copying events. The values were read back from the
// system's own AppKit with the same events (macOS 27.0.1).

private func roundTrip(_ event: NSEvent) -> NSEvent? {
    guard let data = try? NSKeyedArchiver.archivedData(withRootObject: event, requiringSecureCoding: false) else { return nil }
    let unarchiver = try? NSKeyedUnarchiver(forReadingFrom: data)
    unarchiver?.requiresSecureCoding = false
    return unarchiver?.decodeObject(forKey: NSKeyedArchiveRootObjectKey) as? NSEvent
}

func runEventDetailTests() {
    _ = NSApplication.shared
    let mouse = NSEvent.mouseEvent(with: .leftMouseDown, location: NSPoint(x: 3, y: 4), modifierFlags: [.shift], timestamp: 2,
                                   windowNumber: 0, context: nil, eventNumber: 9, clickCount: 2, pressure: 1)!
    check(mouse.absoluteX == 0 && mouse.tabletID == 0 && mouse.pointingDeviceType == .unknown && mouse.tilt == .zero, "a mouse event has no tablet details")
    check((mouse.vendorDefined as? [Any])?.count == 3, "its vendor data is three numbers")
    check(mouse.buttonMask.isEmpty && !mouse.isEnteringProximity && mouse.capabilityMask == 0, "no pen buttons, proximity or capabilities")
    if #available(macOS 27.0, *) {
        check(NSEvent.isTouchSwipeNavigationEnabled, "swiping between pages is on")
    }

    // Entered and exited events keep their numbers and data.
    let data = UnsafeMutableRawPointer(bitPattern: 0x40)
    let entered = NSEvent.enterExitEvent(with: .mouseEntered, location: NSPoint(x: 1, y: 2), modifierFlags: [.option], timestamp: 3,
                                         windowNumber: 0, context: nil, eventNumber: 4, trackingNumber: 5, userData: data)
    check(entered?.type == .mouseEntered && entered?.trackingNumber == 5 && entered?.eventNumber == 4, "an entered event keeps its numbers")
    check(entered?.userData == data && entered?.locationInWindow == NSPoint(x: 1, y: 2) && entered?.modifierFlags == [.option], "and its data, place and flags")
    let update = NSEvent.enterExitEvent(with: .cursorUpdate, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                                        context: nil, eventNumber: 1, trackingNumber: 2, userData: nil)
    check(update?.type == .cursorUpdate, "a cursor update is made the same way")

    // Archiving and copying make new events with the same details.
    let copied = mouse.copy() as! NSEvent
    check(copied !== mouse && copied.type == .leftMouseDown && copied.clickCount == 2 && copied.eventNumber == 9, "a copy is a new event with the same details")
    let readMouse = roundTrip(mouse)
    check(readMouse?.type == .leftMouseDown && readMouse?.clickCount == 2 && readMouse?.locationInWindow == NSPoint(x: 3, y: 4), "a mouse event reads back")
    check(readMouse?.modifierFlags == [.shift] && readMouse?.timestamp == 2 && readMouse?.pressure == 1, "with its flags, time and pressure")
    let key = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 1, windowNumber: 0, context: nil,
                               characters: "x", charactersIgnoringModifiers: "X", isARepeat: true, keyCode: 7)!
    let readKey = roundTrip(key)
    check(readKey?.characters == "x" && readKey?.charactersIgnoringModifiers == "X" && readKey?.keyCode == 7 && readKey?.isARepeat == true, "a key event reads back")
    let flags = NSEvent.keyEvent(with: .flagsChanged, location: .zero, modifierFlags: [.command], timestamp: 1, windowNumber: 0, context: nil,
                                 characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 55)!
    let readFlags = roundTrip(flags)
    check(readFlags?.type == .flagsChanged && readFlags?.modifierFlags == [.command] && readFlags?.keyCode == 0, "a modifier change reads back without its key code")
    let other = NSEvent.otherEvent(with: .applicationDefined, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                                   subtype: 3, data1: 11, data2: 12)!
    let readOther = roundTrip(other)
    check(readOther?.subtype.rawValue == 3 && readOther?.data1 == 11 && readOther?.data2 == 12, "an application event reads back")
    if let entered, let readEntered = roundTrip(entered) {
        check(readEntered.trackingNumber == 5 && readEntered.eventNumber == 4, "an entered event reads back its numbers")
    } else {
        check(false, "an entered event archives")
    }
}

import AppKit
import Foundation

// The cursor state: current cursor, stack and shared standard shapes.
func runCursorTests() {
    check(NSCursor.arrow === NSCursor.arrow && NSCursor.iBeam !== NSCursor.arrow, "standard shapes are shared objects")
    check(NSCursor.current === NSCursor.arrow, "the arrow is current at first")
    NSCursor.pointingHand.set()
    check(NSCursor.current === NSCursor.pointingHand, "set makes a cursor current")
    NSCursor.crosshair.push()
    check(NSCursor.current === NSCursor.crosshair, "push makes the new cursor current")
    NSCursor.pop()
    check(NSCursor.current === NSCursor.pointingHand, "pop brings back the one before")
    NSCursor.hide(); NSCursor.hide(); NSCursor.unhide(); NSCursor.unhide(); NSCursor.unhide()
    NSCursor.iBeam.mouseEntered(with: NSEvent())
    check(NSCursor.current === NSCursor.iBeam, "mouseEntered sets the cursor")
    let c = NSCursor.openHand
    check(!c.isSetOnMouseEntered, "no set on entry by default")
    c.setOnMouseEntered(true)
    check(c.isSetOnMouseEntered && !c.isSetOnMouseExited, "the flags are independent")
    check(NSCursor.responds(to: Selector(("IBeamCursor"))) && NSCursor.responds(to: Selector(("currentCursor"))), "class selectors are the SDK's")
}

func runCursorImageTests() {
    let image = NSImage(size: NSSize(width: 16, height: 16))
    let cursor = NSCursor(image: image, hotSpot: NSPoint(x: 3, y: 4))
    check(cursor.image === image && cursor.hotSpot == NSPoint(x: 3, y: 4), "a cursor keeps its image and hot spot")
    check(NSCursor.arrow.hotSpot == .zero, "a standard cursor's hot spot is its corner")
}

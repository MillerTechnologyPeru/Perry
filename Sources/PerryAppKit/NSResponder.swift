import CPerryGeometry
import PerryObjCInterop

// NSResponder: the responder chain. Each event method passes the event to
// the next responder, as AppKit's do, until a responder handles it or the
// chain ends; key events nobody takes are dropped (AppKit beeps).

@ObjCClass("NSResponder")
open class NSResponder: NSObject {
    /// Not retained, as AppKit's.
    var nextResponderObject: UnsafeMutableRawPointer?
    var menu: NSObject?
    var touchBar: NSObject?
    var touchBarMade = false
    var userActivity: NSObject?

    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCMethod("nextResponder") func nextResponder() -> NSObject? { nextResponderObject.map(NSObject.init) }
    @ObjCMethod("setNextResponder:") func setNextResponder(_ responder: NSObject?) { nextResponderObject = responder?.objcObject }

    @ObjCMethod("acceptsFirstResponder") func acceptsFirstResponder() -> Bool { false }
    @ObjCMethod("becomeFirstResponder") func becomeFirstResponder() -> Bool { true }
    @ObjCMethod("resignFirstResponder") func resignFirstResponder() -> Bool { true }
    @ObjCMethod("validateProposedFirstResponder:forEvent:")
    func validateProposedFirstResponder(_ responder: NSObject?, for event: NSObject?) -> Bool { true }

    @ObjCMethod("menu") func responderMenu() -> NSObject? { menu }
    @ObjCMethod("setMenu:") func setMenu(_ menu: NSObject?) { self.menu = menu }
    @ObjCMethod("willPresentError:")
    func willPresentError(_ error: NSObject?) -> NSObject? { error }

    @ObjCMethod("presentError:")
    func presentError(_ error: NSObject?) -> Bool {
        var seen = Set<UnsafeMutableRawPointer>()
        var current: UnsafeMutableRawPointer? = objcObject
        var presented = error?.objcObject
        while let responder = current, seen.insert(responder).inserted {
            if responder != objcObject, Methods.overrides(responder, "presentError:", of: NSResponder.objCClass.pointer) {
                return Send.bool(responder, "presentError:", presented)
            }
            presented = Send.object(responder, "willPresentError:", presented)
            current = Send.object(responder, "nextResponder")
        }
        return Send.bool(App.shared?.objcObject, "presentError:", presented)
    }

    /// Views and controllers share the manager supplied by their responder chain.
    @ObjCMethod("undoManager")
    func undoManager() -> NSObject? {
        var seen: Set<UnsafeMutableRawPointer> = [objcObject]
        var next = Send.object(objcObject, "nextResponder")
        while let responder = next, seen.insert(responder).inserted {
            guard Send.responds(responder, "undoManager") else { return nil }
            if Methods.overrides(responder, "undoManager", of: NSResponder.objCClass.pointer) {
                return Send.object(responder, "undoManager").map(NSObject.init)
            }
            next = Send.object(responder, "nextResponder")
        }
        return nil
    }
    // As in Darwin AppKit, a base responder has no state of its own.
    // A subclass can call super before writing its own values to the coder.
    @ObjCMethod("encodeRestorableStateWithCoder:")
    func encodeRestorableState(with coder: NSObject?) {}

    @ObjCMethod("encodeRestorableStateWithCoder:backgroundQueue:")
    func encodeRestorableState(with coder: NSObject?, backgroundQueue queue: NSObject?) {
        Send.void(objcObject, "encodeRestorableStateWithCoder:", coder?.objcObject)
    }

    @ObjCMethod("restoreStateWithCoder:")
    func restoreState(with coder: NSObject?) {}

    @ObjCClassMethod("restorableStateKeyPaths")
    static func restorableStateKeyPaths() -> NSObject { NSMutableArray.of([]) }

    @ObjCClassMethod("allowedClassesForRestorableStateKeyPath:")
    static func allowedClasses(forRestorableStateKeyPath path: String?) -> NSObject { NSMutableArray.of([]) }

    /// Windows aren't restored at launch, so there is no state to save.
    @ObjCMethod("invalidateRestorableState") func invalidateRestorableState() {}

    /// There's no Touch Bar to show it on: kept, and made by -makeTouchBar
    /// the first time it is asked for.
    @ObjCMethod("touchBar")
    func responderTouchBar() -> NSObject? {
        if touchBar == nil, !touchBarMade {
            touchBarMade = true
            touchBar = Send.object(objcObject, "makeTouchBar").map(NSObject.init)
        }
        return touchBar
    }
    @ObjCMethod("setTouchBar:") func setTouchBar(_ touchBar: NSObject?) { self.touchBar = touchBar }
    @ObjCMethod("makeTouchBar") func makeTouchBar() -> NSObject? { nil }

    /// Kept for the responder that set it. Nothing hands an activity off
    /// to another device, so the responder is never asked to update one.
    @ObjCMethod("userActivity") func responderUserActivity() -> NSObject? { userActivity }
    @ObjCMethod("setUserActivity:") func setUserActivity(_ activity: NSObject?) { userActivity = activity }
    @ObjCMethod("updateUserActivityState:") func updateUserActivityState(_ activity: NSObject?) {}
    @ObjCMethod("restoreUserActivityState:") func restoreUserActivityState(_ activity: NSObject?) {}

    /// Passes `event` on to the next responder.
    func forward(_ selector: String, _ event: NSObject?) {
        // Guest views can override nextResponder to redirect individual events.
        guard let next = Send.object(objcObject, "nextResponder"), next != objcObject else { return }
        Send.void(next, selector, event?.objcObject)
    }

    @ObjCMethod("mouseDown:") func mouseDown(_ event: NSObject?) { forward("mouseDown:", event) }
    @ObjCMethod("mouseUp:") func mouseUp(_ event: NSObject?) { forward("mouseUp:", event) }
    @ObjCMethod("mouseDragged:") func mouseDragged(_ event: NSObject?) { forward("mouseDragged:", event) }
    @ObjCMethod("mouseMoved:") func mouseMoved(_ event: NSObject?) { forward("mouseMoved:", event) }
    @ObjCMethod("mouseEntered:") func mouseEntered(_ event: NSObject?) { forward("mouseEntered:", event) }
    @ObjCMethod("mouseExited:") func mouseExited(_ event: NSObject?) { forward("mouseExited:", event) }
    @ObjCMethod("rightMouseDown:") func rightMouseDown(_ event: NSObject?) { forward("rightMouseDown:", event) }
    @ObjCMethod("rightMouseUp:") func rightMouseUp(_ event: NSObject?) { forward("rightMouseUp:", event) }
    @ObjCMethod("rightMouseDragged:") func rightMouseDragged(_ event: NSObject?) { forward("rightMouseDragged:", event) }
    @ObjCMethod("otherMouseDown:") func otherMouseDown(_ event: NSObject?) { forward("otherMouseDown:", event) }
    @ObjCMethod("otherMouseUp:") func otherMouseUp(_ event: NSObject?) { forward("otherMouseUp:", event) }
    @ObjCMethod("otherMouseDragged:") func otherMouseDragged(_ event: NSObject?) { forward("otherMouseDragged:", event) }
    @ObjCMethod("swipeWithEvent:") func swipe(with event: NSObject?) { forward("swipeWithEvent:", event) }
    @ObjCMethod("scrollWheel:") func scrollWheel(_ event: NSObject?) { forward("scrollWheel:", event) }
    @ObjCMethod("keyDown:") func keyDown(_ event: NSObject?) { forward("keyDown:", event) }
    @ObjCMethod("keyUp:") func keyUp(_ event: NSObject?) { forward("keyUp:", event) }
    @ObjCMethod("flagsChanged:") func flagsChanged(_ event: NSObject?) { forward("flagsChanged:", event) }
    @ObjCMethod("cursorUpdate:") func cursorUpdate(_ event: NSObject?) { forward("cursorUpdate:", event) }
    @ObjCMethod("noResponderFor:") func noResponder(for selector: ObjCSelector?) {}

    @ObjCMethod("performKeyEquivalent:") func performKeyEquivalent(_ event: NSObject?) -> Bool { false }

    /// Text the keys type goes to -insertText:, and editing keys to
    /// -doCommandBySelector:, as the input manager sends them.
    @ObjCMethod("interpretKeyEvents:")
    func interpretKeyEvents(_ events: NSObject?) {
        guard let events = events?.as(NSArray.self) else { return }
        for object in events.elements {
            if let event = object.as(NSEvent.self) { KeyBindings.handle(event, for: objcObject) }
        }
    }

    @ObjCMethod("doCommandBySelector:")
    func doCommand(by selector: ObjCSelector?) {
        guard let selector else { return }
        if !tryToPerform(selector, with: self) { noResponder(for: selector) }
    }

    /// Sends the action to the first responder along the chain that
    /// implements it.
    @ObjCMethod("tryToPerform:with:")
    func tryToPerform(_ action: ObjCSelector?, with object: NSObject?) -> Bool {
        guard let action else { return false }
        let name = String(cString: action.pointer.assumingMemoryBound(to: CChar.self))
        var responder: UnsafeMutableRawPointer? = objcObject
        while let current = responder {
            if Send.responds(current, name) {
                Send.void(current, name, object?.objcObject)
                return true
            }
            responder = Send.object(current, "nextResponder")
        }
        return false
    }
}

import AppKit
import Foundation

// Behavior of NSResponder as the documentation describes it, checked by a
// program built against the framework's headers and swiftmodule only.

final class Link: NSResponder {
    var log: [String] = []
    var accepts = false
    var manager: UndoManager?
    var requestor = false
    var keyEquivalent = false
    override var acceptsFirstResponder: Bool { accepts }
    override var undoManager: UndoManager? { manager ?? super.undoManager }
    override func keyDown(with event: NSEvent) { log.append("keyDown") }
    override func scrollWheel(with event: NSEvent) { log.append("scrollWheel") }
    override func performKeyEquivalent(with event: NSEvent) -> Bool { keyEquivalent }
    override func validRequestor(forSendType sendType: NSPasteboard.PasteboardType?, returnType: NSPasteboard.PasteboardType?) -> Any? {
        requestor ? self : super.validRequestor(forSendType: sendType, returnType: returnType)
    }
    @objc func doIt(_ sender: Any?) { log.append("doIt") }
}

func runResponderTests() {
    let event = NSEvent()

    // A plain responder: no chain, no focus, and event messages go nowhere.
    let plain = NSResponder()
    check(plain.nextResponder == nil, "a plain responder has no next responder")
    check(!plain.acceptsFirstResponder, "a plain responder does not accept first responder")
    check(plain.becomeFirstResponder() && plain.resignFirstResponder(), "it agrees to become and resign when asked")
    check(plain.validateProposedFirstResponder(plain, for: event), "it lets a control take first responder")
    check(!plain.performKeyEquivalent(with: event), "it takes no key equivalents")
    check(!plain.shouldBeTreatedAsInkEvent(event), "a plain responder does not treat events as ink")
    check(plain.undoManager == nil, "no undo manager")
    plain.mouseDown(with: event); plain.keyDown(with: event); plain.noResponder(for: #selector(NSResponder.keyDown(with:)))

    // The chain: events not handled go up to the next responder.
    let leaf = Link(), middle = Link(), root = Link()
    leaf.nextResponder = middle; middle.nextResponder = root
    check(leaf.nextResponder === middle && middle.nextResponder === root, "the chain is as set")
    leaf.keyDown(with: event)
    check(leaf.log == ["keyDown"] && middle.log.isEmpty, "a responder that handles the message keeps it")
    middle.scrollWheel(with: event)
    check(middle.log == ["scrollWheel"] && root.log.isEmpty, "and the chain stops there")
    let top = Link()
    let bottom = NSResponder()
    bottom.nextResponder = top
    bottom.keyDown(with: event); bottom.scrollWheel(with: event)
    check(top.log == ["keyDown", "scrollWheel"], "a message a responder doesn't handle reaches the next one that does")
    bottom.rightMouseDown(with: event); bottom.otherMouseDragged(with: event); bottom.magnify(with: event)
    bottom.touchesBegan(with: event); bottom.contextMenuKeyDown(event); bottom.helpRequested(event); bottom.flagsChanged(with: event)
    check(top.log.count == 2, "messages nobody handles end quietly")

    // The next responder is not retained.
    weak var weakNext: NSResponder?
    let holder = NSResponder()
    autoreleasepool {
        let temporary = NSResponder()
        weakNext = temporary
        holder.nextResponder = temporary
    }
    check(weakNext == nil, "a responder is not kept alive by the one before it")

    // First responder hand-over is the responder's own to refuse.
    leaf.accepts = true
    check(leaf.acceptsFirstResponder && leaf.becomeFirstResponder(), "a subclass chooses whether it accepts")

    // Actions and key equivalents.
    check(leaf.tryToPerform(#selector(Link.doIt(_:)), with: nil) && leaf.log.last == "doIt", "tryToPerform: runs the action here when it can")
    check(bottom.tryToPerform(#selector(Link.doIt(_:)), with: nil) && top.log.last == "doIt", "or finds it up the chain")
    check(!leaf.tryToPerform(Selector(("noSuchActionAnywhere:")), with: nil), "and fails when nobody can")
    check(!leaf.performKeyEquivalent(with: event), "no key equivalent by default")
    leaf.keyEquivalent = true
    check(leaf.performKeyEquivalent(with: event), "a subclass handles key equivalents")

    // Services and undo find the nearest responder up the chain.
    check(bottom.validRequestor(forSendType: .string, returnType: nil) == nil, "no requestor on a chain that has none")
    top.requestor = true
    check(bottom.validRequestor(forSendType: .string, returnType: nil) as AnyObject === top, "the requestor is found up the chain")
    let manager = UndoManager()
    check(bottom.undoManager == nil, "no undo manager on the chain")
    top.manager = manager
    check(bottom.undoManager === manager, "the nearest undo manager is found")

    // The selectors the runtime sees are the SDK's.
    for name in ["mouseDown:", "keyDown:", "scrollWheel:", "magnifyWithEvent:", "touchesBeganWithEvent:", "pressureChangeWithEvent:", "performKeyEquivalent:", "tryToPerform:with:", "validRequestorForSendType:returnType:", "noResponderFor:", "nextResponder", "setNextResponder:", "contextMenuKeyDown:", "shouldBeTreatedAsInkEvent:"] {
        check(plain.responds(to: Selector((name))), "\(name) is a selector of NSResponder")
    }
}

import AppKit
import Foundation

// Undo, several selected ranges, links, marked text, the input context, the
// ruler and font panel state, and paging in text views. Values marked QUIRK
// were read from the system's AppKit (macOS 27.0.1) through its public API.

final class UndoTextDelegate: NSObject, NSTextViewDelegate {
    let manager = UndoManager()
    var log: [String] = []
    var takesCommands = false
    @objc func undoManager(for view: NSTextView) -> UndoManager? { manager }
    func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: UInt) -> Bool { log.append("link \(charIndex)"); return true }
    func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        log.append("command \(NSStringFromSelector(commandSelector))")
        return takesCommands
    }
}

/// A view that takes text input and records what its context gives it.
final class InputRecorder: NSView, NSTextInputClient {
    var log: [String] = []
    func insertText(_ string: Any, replacementRange: NSRange) { log.append("insert \(string) \(replacementRange.location == NSNotFound ? "none" : "\(replacementRange.location)")") }
    override func doCommand(by selector: Selector) { log.append("command \(NSStringFromSelector(selector))") }
    func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {}
    func unmarkText() { log.append("unmark") }
    func selectedRange() -> NSRange { NSRange(location: 0, length: 0) }
    func markedRange() -> NSRange { NSRange(location: NSNotFound, length: 0) }
    func hasMarkedText() -> Bool { false }
    func attributedSubstring(forProposedRange range: NSRange, actualRange: NSRangePointer?) -> NSAttributedString? { nil }
    func validAttributesForMarkedText() -> [NSAttributedString.Key] { [] }
    func firstRect(forCharacterRange range: NSRange, actualRange: NSRangePointer?) -> NSRect { .zero }
    func characterIndex(for point: NSPoint) -> Int { 0 }
}

private func key(_ characters: String, ignoring: String? = nil, flags: NSEvent.ModifierFlags = []) -> NSEvent {
    keyDown(characters, flags: flags, ignoring: ignoring)
}

private func typeGrouped(_ view: NSTextView, _ manager: UndoManager, _ text: String) {
    manager.beginUndoGrouping()
    view.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
    manager.endUndoGrouping()
}

func runTextEditingTests() {
    _ = NSApplication.shared
    // Undo
    let view = NSTextView(frame: NSRect(x: 0, y: 0, width: 300, height: 100))
    let delegate = UndoTextDelegate()
    delegate.manager.groupsByEvent = false
    view.delegate = delegate
    check(!view.allowsUndo && view.undoManager === delegate.manager, "QUIRK: undo is off by default, and the delegate's manager is the view's")
    view.allowsUndo = true
    for letter in ["a", "b", "c"] { typeGrouped(view, delegate.manager, letter) }
    check(view.string == "abc" && delegate.manager.undoActionName == "Typing" && view.isCoalescingUndo, "QUIRK: typing is undone as Typing and coalesces")
    delegate.manager.undo()
    check(view.string == "ab" && view.selectedRange() == NSRange(location: 2, length: 0) && delegate.manager.canRedo, "QUIRK: each group is undone on its own, putting the selection back")
    delegate.manager.redo()
    check(view.string == "abc" && view.selectedRange() == NSRange(location: 3, length: 0), "redo puts the change back")
    view.breakUndoCoalescing()
    check(!view.isCoalescingUndo, "coalescing can be broken")
    view.string = "hello"
    delegate.manager.removeAllActions()
    view.setSelectedRange(NSRange(location: 5, length: 0))
    for _ in 0..<2 {
        delegate.manager.beginUndoGrouping()
        view.deleteBackward(nil)
        delegate.manager.endUndoGrouping()
    }
    check(view.string == "hel" && delegate.manager.undoActionName == "Typing", "QUIRK: deleting is undone as Typing")
    delegate.manager.undo()
    check(view.string == "hell" && view.selectedRange() == NSRange(location: 4, length: 0), "undoing a deletion")
    view.string = "abc"
    delegate.manager.removeAllActions()
    view.setSelectedRange(NSRange(location: 0, length: 1))
    delegate.manager.beginUndoGrouping()
    view.delete(nil)
    delegate.manager.endUndoGrouping()
    check(view.string == "bc" && delegate.manager.undoActionName == "" && delegate.manager.canUndo, "QUIRK: delete: has no action name")
    delegate.manager.undo()
    check(view.string == "abc" && view.selectedRange() == NSRange(location: 0, length: 1), "undoing delete: restores the selection")
    view.allowsUndo = false
    // Several selected ranges
    view.string = "abcdef"
    view.setSelectedRanges([NSValue(range: NSRange(location: 3, length: 1)), NSValue(range: NSRange(location: 0, length: 1)), NSValue(range: NSRange(location: 1, length: 1))], affinity: .downstream, stillSelecting: false)
    check(view.selectedRanges.map(\.rangeValue) == [NSRange(location: 0, length: 2), NSRange(location: 3, length: 1)] && view.selectedRange() == NSRange(location: 0, length: 2), "QUIRK: ranges are sorted and touching ones joined")
    check(view.rangesForUserTextChange?.map(\.rangeValue) == [NSRange(location: 0, length: 2), NSRange(location: 3, length: 1)] && view.rangeForUserTextChange == NSRange(location: 0, length: 2), "the ranges a change applies to")
    view.insertText("X", replacementRange: NSRange(location: NSNotFound, length: 0))
    check(view.string == "Xcdef" && view.selectedRanges.map(\.rangeValue) == [NSRange(location: 1, length: 0)], "QUIRK: typing replaces only the first range")
    view.setSelectedRanges([NSValue(range: NSRange(location: 1, length: 0)), NSValue(range: NSRange(location: 3, length: 1))], affinity: .downstream, stillSelecting: false)
    check(view.selectedRanges.map(\.rangeValue) == [NSRange(location: 1, length: 0), NSRange(location: 3, length: 1)], "QUIRK: an insertion point beside a range is kept")
    view.setSelectedRanges([NSValue(range: NSRange(location: 1, length: 0)), NSValue(range: NSRange(location: 3, length: 0))], affinity: .downstream, stillSelecting: false)
    check(view.selectedRanges.map(\.rangeValue) == [NSRange(location: 1, length: 0)], "QUIRK: of several insertion points only the first is kept")
    view.isEditable = false
    check(view.rangesForUserTextChange == nil && view.rangeForUserTextChange.location == NSNotFound, "nothing changes in a view that does not edit")
    view.isEditable = true
    // Links
    view.clicked(onLink: URL(string: "https://example.com")!, at: 3)
    check(delegate.log == ["link 3"], "the delegate hears of a clicked link")
    // Marked text
    view.string = "ab"
    view.setSelectedRange(NSRange(location: 2, length: 0))
    check(!view.hasMarkedText() && view.markedRange() == NSRange(location: 2, length: 0), "QUIRK: without marked text the marked range is empty at the selection")
    view.setMarkedText("ka", selectedRange: NSRange(location: 2, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
    check(view.string == "abka" && view.markedRange() == NSRange(location: 2, length: 2) && view.hasMarkedText() && view.selectedRange() == NSRange(location: 4, length: 0), "QUIRK: marked text and the selection within it")
    view.setMarkedText("\u{304B}", selectedRange: NSRange(location: 1, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
    check(view.string == "ab\u{304B}" && view.markedRange() == NSRange(location: 2, length: 1) && view.selectedRange() == NSRange(location: 3, length: 0), "QUIRK: new marked text replaces the old")
    view.insertText("\u{5BB6}", replacementRange: NSRange(location: NSNotFound, length: 0))
    check(view.string == "ab\u{5BB6}" && !view.hasMarkedText() && view.markedRange() == NSRange(location: 3, length: 0), "QUIRK: inserting commits over the marked text")
    view.setMarkedText("x", selectedRange: NSRange(location: 1, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
    view.unmarkText()
    check(view.string == "ab\u{5BB6}x" && !view.hasMarkedText() && view.selectedRange() == NSRange(location: 4, length: 0), "QUIRK: unmarking keeps the text and the selection")
    check(view.validAttributesForMarkedText().map(\.rawValue).sorted() == ["NSAttachment", "NSBackgroundColor", "NSColor", "NSFont", "NSGlyphInfo", "NSLanguage", "NSMarkedClauseSegment", "NSTextAlternatives", "NSTextInputReplacementRangeAttributeName", "NSTextInsertionUndoable", "NSUnderline", "NSUnderlineColor"], "QUIRK: the attributes marked text may have")
    check(view.markedTextAttributes?.keys.map(\.rawValue).sorted() == ["NSBackgroundColor", "NSColor"], "QUIRK: marked text has a background and a color")
    var actual = NSRange()
    check(view.attributedSubstring(forProposedRange: NSRange(location: 1, length: 10), actualRange: &actual)?.string == "b\u{5BB6}x" && actual == NSRange(location: 1, length: 3), "QUIRK: a substring is cut to the text")
    // The ruler and the font panel
    check(!view.isRulerVisible && view.usesRuler && view.usesFontPanel && !view.usesInspectorBar, "QUIRK: ruler and font panel defaults")
    view.toggleRuler(nil)
    check(view.isRulerVisible, "the ruler shows")
    view.usesRuler = false
    check(!view.isRulerVisible, "a view that does not use the ruler shows none")
    // The input context
    check(NSView().inputContext == nil, "QUIRK: a plain view has no input context")
    check(view.inputContext != nil && view.inputContext === view.inputContext && view.inputContext?.client as AnyObject === view, "QUIRK: a text view's context is its own and stays")
    let recorder = InputRecorder()
    let context = NSTextInputContext(client: recorder)
    check(!context.acceptsGlyphInfo && context.allowedInputSourceLocales == nil && NSTextInputContext.current == nil, "QUIRK: a new context")
    context.activate()
    check(NSTextInputContext.current == nil, "QUIRK: activating does not make a context current")
    let keys: [(NSEvent, String)] = [
        (key("a"), "insert a none"), (key("\r"), "command insertNewline:"), (key("\u{F702}", flags: [.function, .numericPad]), "command moveLeft:"),
        (key("\u{1}", ignoring: "a", flags: .control), "command moveToBeginningOfParagraph:"), (key("c", flags: .command), "command noop:"),
        (key("\u{E5}", ignoring: "a", flags: .option), "insert \u{E5} none"), (key("\u{F704}", flags: .function), "command noop:"),
        (key("\u{F702}", flags: [.function, .numericPad, .shift]), "command moveLeftAndModifySelection:"),
        (key("\u{F703}", flags: [.function, .numericPad, .option]), "command moveWordRight:"), (key("\u{F700}", flags: [.function, .numericPad, .command]), "command moveToBeginningOfDocument:"),
        (key("\u{7F}"), "command deleteBackward:"), (key("\t"), "command insertTab:"), (key("\u{1B}"), "command cancelOperation:"),
    ]
    for (event, expected) in keys {
        recorder.log = []
        check(context.handleEvent(event) && recorder.log == [expected], "QUIRK: the context gives \(expected)")
    }
    // A text view's commands go through its delegate first
    delegate.takesCommands = true
    delegate.log = []
    view.string = "ab"
    view.keyDown(with: key("\u{7F}"))
    check(delegate.log == ["command deleteBackward:"] && view.string == "ab", "the delegate may take a command")
    delegate.takesCommands = false
    view.keyDown(with: key("\u{7F}"))
    check(view.string == "a", "otherwise the view performs it")
    // Paging
    let page = NSTextView(frame: NSRect(x: 0, y: 0, width: 300, height: 200))
    page.isVerticallyResizable = false
    page.font = NSFont(name: "Helvetica", size: 12)
    page.string = (0..<100).map { "line \($0)" }.joined(separator: "\n")
    page.setSelectedRange(NSRange(location: 0, length: 0))
    page.pageDown(nil)
    let line = (page.string as NSString).substring(to: page.selectedRange().location).components(separatedBy: "\n").count - 1
    let lineHeight = page.layoutManager!.defaultLineHeight(for: page.font!)
    check(line == Int(((200 - lineHeight) / lineHeight).rounded()), "QUIRK: a page is the visible height less a line")
    page.pageUp(nil)
    check(page.selectedRange().location == 0, "a page up goes back")
}

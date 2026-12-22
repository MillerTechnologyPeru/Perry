import AppKit
import Foundation

// Text views. Values marked QUIRK were read from the system's AppKit
// (macOS 27.0.1) through its public API.

func runTextViewTests() {
    let text = NSText(frame: NSRect(x: 0, y: 0, width: 100, height: 50))
    check(text.isEditable && text.isSelectable && text.isRichText && !text.importsGraphics && !text.isFieldEditor && text.usesFontPanel && text.drawsBackground, "QUIRK: a text object starts editable, selectable and rich")
    check(text.isFlipped && text.acceptsFirstResponder && text.isVerticallyResizable && !text.isHorizontallyResizable, "flipped, takes focus, resizes vertically")
    check(text.maxSize == NSSize(width: 100, height: 10_000_000) && text.minSize == NSSize(width: 100, height: 50), "QUIRK: size limits start from the frame")
    check(text.font?.fontName == "Helvetica" && text.font?.pointSize == 12 && text.alignment == .natural, "default font and alignment")

    let v = NSTextView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
    check(v.textContainer?.widthTracksTextView == true && v.textContainer?.heightTracksTextView == false && v.textContainer?.textView === v, "container follows the width")
    check(v.layoutManager?.textStorage === v.textStorage && v.textContainerInset == .zero, "text system is connected")
    check(v.typingAttributes[.font] != nil && v.typingAttributes[.foregroundColor] != nil, "typing attributes hold a font and a color")

    v.string = "Hello world"
    check(v.string == "Hello world" && v.selectedRange == NSRange(location: 11, length: 0), "QUIRK: setting the string puts the insertion point at the end")
    v.setSelectedRange(NSRange(location: 5, length: 0))
    v.insertText("X", replacementRange: NSRange(location: NSNotFound, length: 0))
    check(v.string == "HelloX world" && v.selectedRange == NSRange(location: 6, length: 0), "typing at the insertion point")
    v.setSelectedRange(NSRange(location: 0, length: 5))
    v.insertText("Yo")
    check(v.string == "YoX world" && v.selectedRange == NSRange(location: 2, length: 0), "typing over a selection")
    v.setSelectedRange(NSRange(location: 99, length: 5))
    check(v.selectedRange == NSRange(location: 9, length: 0), "a selection is kept inside the text")

    var log: [String] = []
    let center = NotificationCenter.default
    let names = ["NSTextDidChangeNotification", "NSTextViewDidChangeSelectionNotification", "NSTextDidBeginEditingNotification", "NSTextDidEndEditingNotification"]
    let tokens = names.map { name in center.addObserver(forName: Notification.Name(name), object: v, queue: nil) { _ in log.append(name) } }
    defer { tokens.forEach { center.removeObserver($0) } }
    v.insertText("Q")
    check(log == ["NSTextDidBeginEditingNotification", "NSTextViewDidChangeSelectionNotification", "NSTextDidChangeNotification", "NSTextDidEndEditingNotification"], "QUIRK: typing announces begin, selection, change, end: \(log)")
    log = []
    v.setSelectedRange(NSRange(location: 1, length: 0))
    check(log == ["NSTextViewDidChangeSelectionNotification"], "selecting announces the selection: \(log)")
    log = []
    v.deleteBackward(nil)
    check(v.string == "oX worldQ" && v.selectedRange == NSRange(location: 0, length: 0), "delete backward removes a character: \(v.string)")

    v.moveToBeginningOfDocument(nil)
    check(v.selectedRange == NSRange(location: 0, length: 0), "to the start")
    v.moveWordRight(nil)
    check(v.selectedRange == NSRange(location: 2, length: 0), "a word right")
    v.moveRightAndModifySelection(nil)
    check(v.selectedRange == NSRange(location: 2, length: 1), "extending right")
    v.moveLeft(nil)
    check(v.selectedRange == NSRange(location: 2, length: 0), "left from a selection goes to its start")
    _ = v.perform(NSSelectorFromString("selectAll:"), with: nil)
    check(v.selectedRange == NSRange(location: 0, length: 9), "select all")

    v.font = NSFont.systemFont(ofSize: 20)
    check(v.font?.pointSize == 20 && (v.textStorage?.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)?.pointSize == 20, "setting the font applies it to the text")
    check(v.characterIndexForInsertion(at: NSPoint(x: 20, y: 5)) == 1, "QUIRK: a point near the left edge is before the second character")

    v.isEditable = false
    v.insertText("Z")
    check(v.string == "oX worldQ", "no typing when not editable")
}

import AppKit

// The text view's formatting commands, completion, pasteboard types, smart
// insertion and deletion, and its smaller services. The expected values were
// read from the system's text view on macOS 27.0.1.

private let commandFont = NSFontManager.shared.font(withFamily: "Helvetica", traits: [], weight: 5, size: 12)!

/// A text view over "Hello world foo" in Helvetica 12 with "Hello" selected.
private func commandView() -> NSTextView {
    let view = NSTextView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
    view.string = "Hello world foo"
    view.font = commandFont
    view.setSelectedRange(NSRange(location: 0, length: 5))
    return view
}

private func attribute(_ view: NSTextView, _ key: NSAttributedString.Key, at index: Int = 0) -> Any? {
    view.textStorage?.attribute(key, at: index, effectiveRange: nil)
}

private func number(_ view: NSTextView, _ key: String, at index: Int = 0) -> Double? {
    (attribute(view, NSAttributedString.Key(key), at: index) as? NSNumber)?.doubleValue
}

private func paragraphStyle(_ view: NSTextView, at index: Int = 0) -> NSParagraphStyle? {
    attribute(view, .paragraphStyle, at: index) as? NSParagraphStyle
}

private func runFormattingCommandTests() {
    let view = commandView()
    view.turnOffKerning(nil)
    check(number(view, "NSKern") == 0, "turning kerning off sets it to zero")
    view.tightenKerning(nil)
    check(abs((number(view, "NSKern") ?? 0) + 0.16) < 0.0001, "tightening takes off a seventy-fifth of the font size")
    view.loosenKerning(nil)
    view.loosenKerning(nil)
    check(abs((number(view, "NSKern") ?? 0) - 0.16) < 0.0001, "loosening adds a seventy-fifth of the font size")
    check(number(view, "NSKern", at: 6) == nil, "kerning stays inside the selection")
    view.useStandardKerning(nil)
    check(number(view, "NSKern") == nil, "standard kerning removes the attribute")

    view.turnOffLigatures(nil)
    check(number(view, "NSLigature") == 0, "ligatures off is 0")
    view.useAllLigatures(nil)
    check(number(view, "NSLigature") == 2, "all ligatures is 2")
    view.useStandardLigatures(nil)
    check(number(view, "NSLigature") == nil, "standard ligatures removes the attribute")

    view.raiseBaseline(nil)
    check(number(view, "NSBaselineOffset") == 1, "raising adds a point")
    view.lowerBaseline(nil)
    view.lowerBaseline(nil)
    check(number(view, "NSBaselineOffset") == -1, "lowering takes off a point")

    view.outline(nil)
    check(number(view, "NSStrokeWidth") == 3, "outlined text has a stroke width of 3")
    view.outline(nil)
    check(number(view, "NSStrokeWidth") == nil, "outlining again fills the text")

    view.perform(NSSelectorFromString("toggleTraditionalCharacterShape:"), with: nil)
    check(number(view, "NSCharacterShape") == 1, "the traditional shape is 1")

    view.alignJustified(nil)
    check(paragraphStyle(view)?.alignment == .justified, "the paragraph is justified")

    view.setBaseWritingDirection(.rightToLeft, range: NSRange(location: 0, length: 3))
    check(paragraphStyle(view)?.baseWritingDirection == .rightToLeft && paragraphStyle(view, at: 10)?.baseWritingDirection == .rightToLeft,
          "the writing direction covers the whole paragraph")
    view.perform(NSSelectorFromString("toggleBaseWritingDirection:"), with: nil)
    check(paragraphStyle(view)?.baseWritingDirection == .leftToRight, "switching a right to left paragraph makes it left to right")

    let colored = commandView()
    let panel = NSColorPanel.shared
    let previous = panel.color
    panel.color = .red
    colored.setSelectedRange(NSRange(location: 0, length: 3))
    colored.changeColor(panel)
    check((attribute(colored, .foregroundColor) as? NSColor) == NSColor.red && (attribute(colored, .foregroundColor, at: 4) as? NSColor) != NSColor.red,
          "the color panel's color goes to the selection")
    colored.backgroundColor = .white
    colored.allowsDocumentBackgroundColorChange = false
    colored.changeDocumentBackgroundColor(panel)
    check(colored.backgroundColor != NSColor.red, "the background stays when changes are not allowed")
    colored.allowsDocumentBackgroundColorChange = true
    colored.changeDocumentBackgroundColor(panel)
    check(colored.backgroundColor == NSColor.red, "the background takes the panel's color when allowed")
    panel.color = previous

    let highlighted = commandView()
    let highlight = highlighted.textHighlightAttributes
    check(highlight.count == 2 && highlight[.foregroundColor] != nil && highlight[NSAttributedString.Key("NSTextHighlightOutlineColor")] != nil,
          "highlighted text has a color and an outline color")
    highlighted.highlight(nil)
    check((attribute(highlighted, NSAttributedString.Key("NSTextHighlightStyle")) as? String) == "NSTextHighlightStyleDefault"
          && (attribute(highlighted, NSAttributedString.Key("NSTextHighlightColorScheme")) as? String) == "NSTextHighlightColorSchemeDefault",
          "highlighting gives the default style and color scheme")
    check(attribute(highlighted, NSAttributedString.Key("NSTextHighlightStyle"), at: 6) == nil, "the highlight stays inside the selection")

    check(NSTextView.stronglyReferencesTextStorage, "text views keep their text storage")
    let replaced = commandView()
    check(replaced.performValidatedReplacement(in: NSRange(location: 0, length: 5), with: NSAttributedString(string: "Howdy")),
          "a validated replacement is made")
    check(replaced.string == "Howdy world foo" && (attribute(replaced, .font) as? NSFont) == commandFont,
          "the replacement takes the typing font")
    replaced.isEditable = false
    check(!replaced.performValidatedReplacement(in: NSRange(location: 0, length: 5), with: NSAttributedString(string: "Hi")) && replaced.string == "Howdy world foo",
          "a view that cannot be edited refuses the replacement")
}

private func runCompletionTests() {
    let view = commandView()
    view.setSelectedRange(NSRange(location: 8, length: 0))
    check(view.rangeForUserCompletion == NSRange(location: 6, length: 2), "the completion range is the word up to the insertion point")
    view.setSelectedRange(NSRange(location: 11, length: 0))
    check(view.rangeForUserCompletion == NSRange(location: 6, length: 5), "the completion range at the end of a word is the word")
    var index = 5
    let found = view.completions(forPartialWordRange: NSRange(location: 6, length: 3), indexOfSelectedItem: &index) ?? []
    check(!found.isEmpty && found.allSatisfy { $0.lowercased().hasPrefix("wor") } && index == 0, "completions start with the partial word and the first is picked")

    view.insertCompletion("worldly", forPartialWordRange: NSRange(location: 6, length: 3), movement: 0, isFinal: false)
    check(view.string == "Hello worldly foo" && view.selectedRange() == NSRange(location: 9, length: 4),
          "a completion replaces the word up to the selection and selects what it adds")
    view.insertCompletion("worldwide", forPartialWordRange: NSRange(location: 6, length: 3), movement: 0, isFinal: true)
    check(view.string == "Hello worldwide foo" && view.selectedRange() == NSRange(location: 9, length: 6),
          "a final completion replaces the earlier one")

    view.isAutomaticTextCompletionEnabled = true
    view.toggleAutomaticTextCompletion(nil)
    check(!view.isAutomaticTextCompletionEnabled, "automatic completion switches off")
}

private func runPasteboardTypeTests() {
    let rich = commandView()
    check(rich.writablePasteboardTypes.map(\.rawValue) == ["NeXT Rich Text Format v1.0 pasteboard type", "NSStringPboardType"],
          "rich text is written as rich and plain text")
    let plain = commandView()
    plain.isRichText = false
    check(plain.writablePasteboardTypes.map(\.rawValue) == ["NSStringPboardType"], "plain text is written as plain text")
    check(rich.readablePasteboardTypes.count == 11 && rich.readablePasteboardTypes.first?.rawValue == "NeXT Rich Text Format v1.0 pasteboard type",
          "eleven types can be read")
    check(rich.acceptableDragTypes.count == 19 && plain.acceptableDragTypes.map(\.rawValue) == rich.acceptableDragTypes.map(\.rawValue),
          "nineteen types can be dropped, rich or plain")
    check(rich.preferredPasteboardType(from: [.png], restrictedToTypesFrom: nil) == nil, "an image type is not read")
    let readable = rich.readablePasteboardTypes[6]
    check(rich.preferredPasteboardType(from: [.png, readable], restrictedToTypesFrom: nil) == readable
          && rich.preferredPasteboardType(from: [readable], restrictedToTypesFrom: [.png]) == nil,
          "the preferred type is the first readable one allowed")

    let board = NSPasteboard.perform(Selector(("pasteboardWithName:")), with: "TextViewCommandTests")!.takeUnretainedValue() as! NSPasteboard
    let olderPlain = NSPasteboard.PasteboardType("NSStringPboardType")
    let olderRich = NSPasteboard.PasteboardType("NeXT Rich Text Format v1.0 pasteboard type")
    board.clearContents()
    check(!rich.writeSelection(to: board, type: .string), "the newer plain text name is not one the view writes")
    check(rich.writeSelection(to: board, type: olderPlain) && board.string(forType: olderPlain) == "Hello", "the selection is written as plain text")
    board.clearContents()
    check(!rich.writeSelection(to: board, types: [.rtf, .string]) && board.string(forType: .string) == nil, "newer names are declared but not written")
    board.clearContents()
    check(rich.writeSelection(to: board, types: [olderRich, olderPlain]) && board.string(forType: olderPlain) == "Hello" && board.data(forType: olderRich) != nil,
          "the selection is written as rich and plain text")
    board.clearContents()
    check(rich.writeSelection(to: board, types: [olderPlain, .png]) && board.string(forType: olderPlain) == "Hello", "the types the view writes are written")
    board.clearContents()
    check(plain.writeSelection(to: board, types: [olderRich]) && board.data(forType: olderRich) != nil, "a plain view writes rich text when asked")
    board.clearContents()
    board.setString("ABC", forType: .string)
    check(rich.readSelection(from: board, type: .string) && rich.string == "ABC world foo" && rich.selectedRange() == NSRange(location: 3, length: 0),
          "reading the pasteboard replaces the selection")
    check(rich.readSelection(from: board) && rich.string == "ABCABC world foo", "reading the pasteboard's best type inserts its text")
    board.releaseGlobally()

    check(rich.validRequestor(forSendType: .png, returnType: nil) == nil, "no image is sent to a service")
    rich.updateDragTypeRegistration()
    check(rich.registeredDraggedTypes.isEmpty, "a view outside a window registers no drag types")
}

private func runSmartInsertTests() {
    let view = commandView()
    view.smartInsertDeleteEnabled = true
    check(view.smartDeleteRange(forProposedRange: NSRange(location: 6, length: 5)) == NSRange(location: 5, length: 6),
          "a whole word takes the space before it")
    check(view.smartDeleteRange(forProposedRange: NSRange(location: 0, length: 5)) == NSRange(location: 0, length: 6),
          "the first word takes the space after it")
    check(view.smartDeleteRange(forProposedRange: NSRange(location: 12, length: 3)) == NSRange(location: 11, length: 4),
          "the last word takes the space before it")
    check(view.smartDeleteRange(forProposedRange: NSRange(location: 7, length: 2)) == NSRange(location: 7, length: 2),
          "part of a word is deleted as it is")
    check(view.smartInsert(beforeStringFor: "abc", replacing: NSRange(location: 5, length: 0)) == " "
          && view.smartInsert(afterStringFor: "abc", replacing: NSRange(location: 5, length: 0)) == nil,
          "text pasted after a word gets a space before it")
    check(view.smartInsert(beforeStringFor: "abc", replacing: NSRange(location: 6, length: 0)) == nil
          && view.smartInsert(afterStringFor: "abc", replacing: NSRange(location: 6, length: 0)) == " ",
          "text pasted before a word gets a space after it")
    var before: NSString?
    var after: NSString?
    view.smartInsert(for: "abc", replacing: NSRange(location: 8, length: 0), before: &before, after: &after)
    check(before == " " && after == " ", "text pasted inside a word gets a space on each side")
}

private func runTextViewServiceTests() {
    let view = commandView()
    check(view.usesRolloverButtonForSelection && view.allowsCharacterPickerTouchBarItem && view.isAutomaticTextCompletionEnabled,
          "the rollover button, character picker and completion are on to begin with")
    check(!view.isWritingToolsActive && view.writingToolsBehavior == .default && view.allowedWritingToolsResultOptions.rawValue == 0,
          "Writing Tools is idle with default settings")
    check(view.inlinePredictionType == .default && view.mathExpressionCompletionType == .default, "predictions are the default")
    check(view.candidateListTouchBarItem == nil, "there is no candidate list item")

    let ruler = NSRulerView(scrollView: nil, orientation: .horizontalRuler)
    let marker = NSRulerMarker(rulerView: ruler, markerLocation: 10, image: NSImage(size: NSSize(width: 4, height: 4)), imageOrigin: .zero)
    check(view.rulerView(ruler, shouldMove: marker) && view.rulerView(ruler, shouldAdd: marker) && view.rulerView(ruler, shouldRemove: marker),
          "an editable view lets markers move, be added and be removed")
    check(view.rulerView(ruler, willMove: marker, toLocation: 33) == 0 && view.rulerView(ruler, willAdd: marker, atLocation: 44) == 0,
          "a ruler of no view puts markers at 0")
    view.isEditable = false
    check(!view.rulerView(ruler, shouldMove: marker) && !view.rulerView(ruler, shouldAdd: marker) && view.rulerView(ruler, shouldRemove: marker),
          "a view that cannot be edited lets markers be removed only")
    withExtendedLifetime(ruler) {}

    let sized = commandView()
    sized.minSize = NSSize(width: 10, height: 10)
    sized.maxSize = NSSize(width: 300, height: 300)
    sized.isHorizontallyResizable = false
    sized.isVerticallyResizable = true
    sized.setConstrainedFrameSize(NSSize(width: 500, height: 5))
    check(sized.frame.width == 200 && sized.frame.height >= 10, "only the resizable height changes, kept above the minimum")
    sized.isHorizontallyResizable = true
    sized.setConstrainedFrameSize(NSSize(width: 500, height: 500))
    check(sized.frame.width == 300 && sized.frame.height <= 300, "both sides stop at the maximum")

    let classic = NSTextView(usingTextLayoutManager: false)
    check(classic.textLayoutManager == nil && classic.layoutManager != nil && classic.frame == .zero,
          "a text view not using a text layout manager has a layout manager and no frame")
    let modern = NSTextView(usingTextLayoutManager: true)
    check(modern.textLayoutManager != nil, "a text view using a text layout manager has one")

    let editor = NSTextView.fieldEditor()
    check(editor.isFieldEditor && editor.isRichText && editor.frame == .zero, "a field editor is made ready")
    let document = NSTextView.scrollableDocumentContentTextView()
    check((document.documentView as? NSTextView)?.isRichText == true && document.hasVerticalScroller && !document.hasHorizontalScroller,
          "a document text view is rich and scrolls down")
    let plainDocument = NSTextView.scrollablePlainDocumentContentTextView()
    check((plainDocument.documentView as? NSTextView)?.isRichText == false, "a plain document text view is plain")
}

func runTextViewCommandTests() {
    runFormattingCommandTests()
    runCompletionTests()
    runPasteboardTypeTests()
    runSmartInsertTests()
    runTextViewServiceTests()
}

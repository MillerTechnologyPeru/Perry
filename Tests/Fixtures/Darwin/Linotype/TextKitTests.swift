import AppKit
import CoreText
import Foundation

// Typesetters, TextKit 2 objects, search fields, the font panel and the
// smaller text settings. Values marked QUIRK were read from the system's
// AppKit (macOS 27.0.1) through its public API.

func runTextKitTests() {
    // Typesetters and the layout manager's settings
    let shared = NSTypesetter.sharedSystemTypesetter
    check(shared is NSATSTypesetter && shared === NSATSTypesetter.shared, "the shared system typesetter is the shared concrete one")
    check(NSTypesetter.sharedSystemTypesetter(for: .behavior_10_2) as AnyObject === NSATSTypesetter.shared, "every behavior shares it")
    check(NSTypesetter.defaultTypesetterBehavior == .behavior_10_4 && shared.typesetterBehavior == .behavior_10_4, "QUIRK: the default behavior is 10.4")
    let typesetter = NSTypesetter()
    check(typesetter.usesFontLeading && typesetter.bidiProcessingEnabled && typesetter.lineFragmentPadding == 0 && typesetter.hyphenationFactor == 0,
          "a typesetter uses font leading and bidi processing, with no padding or hyphenation")
    typesetter.lineFragmentPadding = 3
    typesetter.hyphenationFactor = 0.5
    typesetter.typesetterBehavior = .behavior_10_3
    check(typesetter.lineFragmentPadding == 3 && typesetter.hyphenationFactor == 0.5 && typesetter.typesetterBehavior == .behavior_10_3, "a typesetter keeps its settings")

    let layoutManager = NSLayoutManager()
    check(layoutManager.typesetter === NSATSTypesetter.shared, "a layout manager's typesetter is the shared one")
    check(layoutManager.defaultAttachmentScaling == .scaleNone && layoutManager.hyphenationFactor == 0, "attachments are not scaled and words not hyphenated")
    check(!layoutManager.usesScreenFonts && layoutManager.typesetterBehavior == .behavior_10_4, "QUIRK: no screen fonts, the 10.4 behavior")
    check(layoutManager.firstTextView == nil && layoutManager.textViewForBeginningOfSelection == nil, "no text view without a container")
    let helvetica = NSFontManager.shared.font(withFamily: "Helvetica", traits: [], weight: 5, size: 12)!
    check(layoutManager.substituteFont(for: helvetica) == helvetica, "without screen fonts a font is laid out as itself")
    layoutManager.typesetter = typesetter
    layoutManager.usesScreenFonts = true
    check(layoutManager.typesetter === typesetter && layoutManager.usesScreenFonts, "a layout manager keeps its settings")

    // Fonts
    let printer = helvetica.printer
    let rendered = helvetica.screenFont(with: helvetica.renderingMode)
    check(printer == helvetica && rendered == helvetica, "the printer font is the font")
    check(helvetica.screen.fontName == "Helvetica" && helvetica.screen.pointSize == 12, "the screen font has the font's name and size")
    check(helvetica.renderingMode.rawValue == 1, "QUIRK: fonts render antialiased")
    check(helvetica.coveredCharacterSet.contains("A") && !helvetica.coveredCharacterSet.contains("\u{1F600}"), "the covered characters are the font's")
    var character: [UniChar] = [65]
    var glyph: [CGGlyph] = [0]
    CTFontGetGlyphsForCharacters(CTFontCreateWithName("Helvetica" as CFString, 12, nil), &character, &glyph, 1)
    let advance = helvetica.advancement(forGlyph: NSGlyph(glyph[0]))
    let box = helvetica.boundingRect(forGlyph: NSGlyph(glyph[0]))
    check(abs(advance.width - 8.004) < 0.01 && advance.height == 0, "a glyph's advance comes from the face: \(advance)")
    check(abs(box.height - 8.607) < 0.01 && abs(box.width - 7.682) < 0.01, "a glyph's bounds come from the face: \(box)")
    let sizes: [(NSFont.TextStyle, CGFloat)] = [(.largeTitle, 26), (.title1, 22), (.title2, 17), (.title3, 15), (.headline, 13), (.subheadline, 11),
                                                (.body, 13), (.callout, 12), (.footnote, 10), (.caption1, 10), (.caption2, 10)]
    for (style, size) in sizes {
        check(NSFont.preferredFont(forTextStyle: style, options: [:]).pointSize == size, "\(style.rawValue) is \(size) points")
    }
    let archiver = NSKeyedArchiver(requiringSecureCoding: false)
    helvetica.encode(with: archiver)
    archiver.finishEncoding()
    let unarchiver = try? NSKeyedUnarchiver(forReadingFrom: archiver.encodedData)
    unarchiver?.requiresSecureCoding = false
    let decoded = unarchiver.flatMap { NSFont(coder: $0) }
    check(decoded?.fontName == "Helvetica" && decoded?.pointSize == 12, "a font comes back from an archive by name and size")

    // TextKit 2
    let storage = NSTextContentStorage()
    let textLayoutManager = NSTextLayoutManager()
    storage.addTextLayoutManager(textLayoutManager)
    let container = NSTextContainer(size: NSSize(width: 100, height: 100))
    textLayoutManager.textContainer = container
    storage.textStorage = NSTextStorage(string: "hello")
    check(storage.textLayoutManagers.count == 1 && textLayoutManager.textContentManager === storage, "the layout manager joins the content storage")
    check(container.textLayoutManager === textLayoutManager && textLayoutManager.textContainer === container, "the container belongs to the layout manager")
    check(textLayoutManager.textViewportLayoutController.textLayoutManager === textLayoutManager, "the viewport controller is the layout manager's")
    check(!storage.includesTextListMarkers, "list markers are not content by default")
    let document = storage.documentRange
    check(storage.offset(from: document.location, to: document.endLocation) == 5 && !document.isEmpty && !textLayoutManager.documentRange.isEmpty,
          "the document is the storage's string")
    let third = storage.location(document.location, offsetBy: 2)
    check(third.map { storage.offset(from: document.location, to: $0) } == 2, "a location moves by an offset")
    check(storage.location(document.location, offsetBy: 6) == nil && storage.location(document.location, offsetBy: -1) == nil, "no location outside the document")
    check(third.map { NSTextRange(location: $0, end: document.location) == nil } == true, "a range cannot end before it starts")
    check(third.map { NSTextRange(location: $0, end: nil)?.isEmpty == true } == true, "a range without an end is empty")
    let modernView = NSTextView(frame: .zero, textContainer: container)
    check(modernView.textLayoutManager === textLayoutManager && modernView.textContentStorage === storage, "a text view finds the container's TextKit 2 objects")
    let plainManager = NSLayoutManager()
    let plainContainer = NSTextContainer(size: .zero)
    plainManager.addTextContainer(plainContainer)
    check(plainManager.firstTextView == nil, "no text view before one takes the container")
    let plainView = NSTextView(frame: .zero, textContainer: plainContainer)
    check(plainManager.firstTextView === plainView && plainManager.textViewForBeginningOfSelection === plainView, "the first container's text view is found")
    check(plainView.textLayoutManager == nil && plainView.textContentStorage == nil, "a TextKit 1 text view has no TextKit 2 objects")
    storage.removeTextLayoutManager(textLayoutManager)
    check(storage.textLayoutManagers.isEmpty && textLayoutManager.textContentManager == nil, "the layout manager leaves the content storage")
    check(modernView.textLayoutManager === textLayoutManager && modernView.textContentStorage == nil, "the text view follows it")

    // Search fields
    let field = NSSearchField(frame: NSRect(x: 0, y: 0, width: 200, height: 22))
    let cell = field.cell as? NSSearchFieldCell
    check(cell != nil && cell?.isBezeled == true && cell?.bezelStyle == .roundedBezel, "a search field's cell is a rounded, bezeled search cell")
    check(cell?.maximumRecents == -1 && field.recentSearches.isEmpty && !field.sendsWholeSearchString && !field.sendsSearchStringImmediately,
          "QUIRK: no recent search limit, no recents, the string sent as it changes")
    check(cell?.searchButtonCell != nil && cell?.cancelButtonCell != nil, "the cell has button cells")
    field.recentSearches = ["a", "b"]
    field.maximumRecents = 1
    check(field.recentSearches == ["a"] && cell?.recentSearches == ["a"] && cell?.maximumRecents == 1, "a lower limit cuts the recent searches")
    cell?.recentSearches = nil
    check(cell?.recentSearches == [], "setting no recent searches empties them")
    field.sendsWholeSearchString = true
    check(cell?.sendsWholeSearchString == true, "the field's settings are the cell's")
    let plainCell = NSSearchFieldCell(textCell: "x")
    check(!plainCell.isBezeled && plainCell.bezelStyle == .roundedBezel, "a search cell on its own is rounded but not bezeled")

    // The font panel and the spelling panels
    check(!NSFontPanel.sharedFontPanelExists, "the shared font panel is made when first asked for")
    let panel = NSFontPanel.shared
    check(NSFontPanel.sharedFontPanelExists && panel === NSFontPanel.shared && panel.isEnabled && !panel.isVisible, "the shared font panel is enabled and hidden")
    check(panel.convert(helvetica) == helvetica, "a font panel that was not used changes no font")
    let checker = NSSpellChecker.shared
    check(checker.spellingPanel === checker.spellingPanel && checker.substitutionsPanel === checker.substitutionsPanel, "each spelling panel is made once")

    // Text views and text fields
    let scrollView = NSTextView.scrollableTextView()
    check(scrollView.hasVerticalScroller && !scrollView.hasHorizontalScroller && scrollView.documentView is NSTextView, "a scrollable text view scrolls vertically")
    check(scrollView.frame == .zero && (scrollView.documentView as? NSTextView)?.autoresizingMask == [.width, .height],
          "QUIRK: it starts with no size, the text view resizing with it")
    let textView = NSTextView(frame: .zero)
    check(textView.layoutOrientation == .horizontal && !textView.usesAdaptiveColorMappingForDarkAppearance && !textView.readablePasteboardTypes.isEmpty,
          "a text view is horizontal and reads text from the pasteboard")
    textView.setLayoutOrientation(.vertical)
    check(textView.layoutOrientation == .vertical, "a text view keeps its orientation")

    let label = NSTextField.perform(NSSelectorFromString("labelWithAttributedString:"), with: NSAttributedString(string: "hi"))?.takeUnretainedValue() as? NSTextField
    check(label?.stringValue == "hi" && label?.isEditable == false && label?.isSelectable == false && label?.isBezeled == false && label?.drawsBackground == false,
          "a label with an attributed string is plain text")
    check(label?.isAutomaticTextCompletionEnabled == true && label?.allowsDefaultTighteningForTruncation == false && label?.allowsEditingTextAttributes == false,
          "QUIRK: text completion is on by default")
    label?.placeholderAttributedString = NSAttributedString(string: "hint")
    check((label?.cell as? NSTextFieldCell)?.placeholderAttributedString?.string == "hint", "the field's attributed placeholder is its cell's")
    label?.importsGraphics = true
    check(label?.cell?.importsGraphics == true, "the field's graphics setting is its cell's")
    let fieldCell = NSTextFieldCell(textCell: "x")
    check(fieldCell.allowedInputSourceLocales == nil && fieldCell.placeholderAttributedString == nil, "a cell allows every input source and has no placeholder")
}

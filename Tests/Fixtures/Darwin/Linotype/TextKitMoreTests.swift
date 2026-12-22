import AppKit
import Foundation

// Text storage scripting, glyph info and the glyph generator, adaptive
// image glyphs, font collections, text alternatives, Writing Tools, the
// formatting and document commands of text views, archived blocks and
// lists, and the newer text field settings.
// Values marked QUIRK were read from the system's AppKit (macOS 27.0.1)
// through its public API; the rest follow the documentation.

func runTextKitMoreTests() {
    // Text storage scripting
    let font = NSFontManager.shared.font(withFamily: "Helvetica", traits: [], weight: 5, size: 12)!
    let storage = NSTextStorage(string: "Hello, world.\nNext", attributes: [.font: font])
    storage.addAttribute(.foregroundColor, value: NSColor.red, range: NSRange(location: 0, length: 5))
    check(storage.attributeRuns.map(\.string) == ["Hello", ", world.\nNext"], "the attribute runs split where the attributes change")
    check(storage.paragraphs.map(\.string) == ["Hello, world.\n", "Next"], "the paragraphs keep their line breaks")
    check(storage.words.map(\.string) == ["Hello", "world", "Next"], "the words leave out spaces and punctuation")
    check(storage.characters.count == storage.length && storage.characters.first?.string == "H", "one piece for each character")
    check(storage.font == font && storage.foregroundColor == NSColor.red, "the font and color are the first character's")
    storage.paragraphs = []
    storage.words = []
    check(storage.string == "Hello, world.\nNext", "QUIRK: setting the pieces leaves the text as it was")
    storage.foregroundColor = NSColor.blue
    var whole = NSRange()
    check(storage.attribute(.foregroundColor, at: 0, longestEffectiveRange: &whole, in: NSRange(location: 0, length: storage.length)) as? NSColor == NSColor.blue
          && whole.length == storage.length, "setting the color colors the whole text")
    let empty = NSTextStorage()
    check(empty.font == nil && empty.foregroundColor == nil && empty.paragraphs.isEmpty && empty.textStorageObserver == nil, "an empty text has no font, color, pieces or observer")

    // Glyph info and the glyph generator
    let info = NSGlyphInfo(cgGlyph: 36, for: font, baseString: "A")
    check(info?.baseString == "A" && info?.glyphID == 0, "QUIRK: glyph info keeps its string and reads glyph 0")
    check((info?.copy() as AnyObject?) === info, "glyph info is immutable, so a copy is itself")
    check(NSGlyphGenerator.shared !== NSGlyphGenerator.shared, "QUIRK: each request for the shared glyph generator makes a new one")
    let manager = NSLayoutManager()
    check(manager.glyphGenerator === manager.glyphGenerator, "a layout manager keeps a glyph generator of its own")
    let generator = NSGlyphGenerator.shared
    manager.glyphGenerator = generator
    check(manager.glyphGenerator === generator, "the glyph generator can be replaced")

    // Text alternatives
    let alternatives = NSTextAlternatives(primaryString: "their", alternativeStrings: ["there", "they're"])
    check(alternatives.primaryString == "their" && alternatives.alternativeStrings == ["there", "they're"], "alternatives keep their strings")
    var noted: String?
    let observer = NotificationCenter.default.addObserver(forName: NSNotification.Name("NSTextAlternativesSelectedAlternativeStringNotification"), object: alternatives, queue: nil) {
        noted = $0.userInfo?["NSAlternativeString"] as? String
    }
    alternatives.noteSelectedAlternativeString("there")
    NotificationCenter.default.removeObserver(observer)
    check(noted == "there", "choosing an alternative is announced")

    // Font collections
    let collection = NSFontCollection(descriptors: [NSFontDescriptor(fontAttributes: [.family: "Helvetica"])])
    check(collection.queryDescriptors?.count == 1 && collection.exclusionDescriptors == nil, "a collection keeps its query")
    check(collection.matchingDescriptors(forFamily: "Helvetica")?.isEmpty == false, "a collection finds the fonts of a family it holds")
    let mutable = collection.mutableCopy() as? NSMutableFontCollection
    mutable?.addQuery(for: [NSFontDescriptor(fontAttributes: [.family: "Courier"])])
    check(mutable?.queryDescriptors?.count == 2 && collection.queryDescriptors?.count == 1, "a mutable copy changes on its own")
    check(NSFontCollection.allFontCollectionNames.contains(.allFonts), "the all-fonts collection is listed")

    // Writing Tools
    let coordinator = NSWritingToolsCoordinator(delegate: nil)
    check(coordinator.state == .inactive && coordinator.delegate == nil && coordinator.view == nil, "a coordinator starts inactive with no view")
    let context = NSWritingToolsCoordinator.Context(attributedString: NSAttributedString(string: "abc"), range: NSRange(location: 1, length: 1))
    check(context.attributedString.string == "abc" && context.range == NSRange(location: 1, length: 1), "a context keeps its text and range")

    // Formatting commands
    let view = NSTextView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
    view.string = "Hello world"
    let text = view.textStorage!
    let superscriptKey = NSAttributedString.Key("NSSuperScript")
    view.setSelectedRange(NSRange(location: 0, length: 5))
    view.underline(nil)
    check(text.attribute(.underlineStyle, at: 0, effectiveRange: nil) as? Int == 1 && text.attribute(.underlineStyle, at: 6, effectiveRange: nil) == nil,
          "underlining marks the selection only")
    view.underline(nil)
    check(text.attribute(.underlineStyle, at: 0, effectiveRange: nil) == nil, "underlining underlined text takes the underline off")
    view.superscript(nil)
    view.superscript(nil)
    check(text.attribute(superscriptKey, at: 0, effectiveRange: nil) as? Int == 2, "each superscript raises one level")
    view.subscript(nil)
    view.subscript(nil)
    view.subscript(nil)
    check(text.attribute(superscriptKey, at: 0, effectiveRange: nil) as? Int == -1, "each subscript lowers one level")
    view.unscript(nil)
    check(text.attribute(superscriptKey, at: 0, effectiveRange: nil) == nil, "unscripting puts the text back on the baseline")
    view.setSelectedRange(NSRange(location: 0, length: 0))
    view.underline(nil)
    check(view.typingAttributes[.underlineStyle] as? Int == 1 && text.attribute(.underlineStyle, at: 0, effectiveRange: nil) == nil,
          "with nothing selected the typing attributes change")
    view.setSelectedRange(NSRange(location: 6, length: 5))
    func namedPasteboard(_ name: NSPasteboard.Name) -> NSPasteboard? {
        NSPasteboard.perform(Selector(("pasteboardWithName:")), with: name.rawValue)?.takeUnretainedValue() as? NSPasteboard
    }
    view.copyFont(nil)
    check(namedPasteboard(.font)?.types?.contains(.font) == true, "copying the font fills the font pasteboard")
    view.copyRuler(nil)
    check(namedPasteboard(.ruler)?.types?.contains(.ruler) == true, "copying the ruler fills the ruler pasteboard")

    // Documents
    check(view.rtf(from: NSRange(location: 0, length: 3)).flatMap { String(data: $0, encoding: .ascii) }?.contains("Hel") == true, "the RTF of a range holds its text")
    check(view.rtfd(from: NSRange(location: 0, length: 3)) != nil, "the RTFD of a range is made")
    view.setSelectedRange(NSRange(location: 0, length: 2))
    view.replaceCharacters(in: NSRange(location: 0, length: 5), withRTF: view.rtf(from: NSRange(location: 6, length: 5))!)
    check(view.string == "world world" && view.selectedRange() == NSRange(location: 5, length: 0), "RTF replaces the range and the selection follows it")
    let path = NSTemporaryDirectory() + "TextKitMoreTests-\(getpid()).rtfd"
    check(view.writeRTFD(toFile: path, atomically: true), "the text is written as an RTFD package")
    view.string = "x"
    check(view.readRTFD(fromFile: path) && view.string == "world world", "reading the package replaces the text")
    check(!view.readRTFD(fromFile: "/nonexistent/TextKitMoreTests") && view.string == "world world", "a missing file is not read and the text stays")
    try? FileManager.default.removeItem(atPath: path)

    // Archived blocks, tables and lists
    let block = NSTextBlock()
    block.setValue(10, type: .absoluteValueType, for: .width)
    block.setValue(5, type: .percentageValueType, for: .maximumHeight)
    block.setWidth(2, type: .absoluteValueType, for: .padding, edge: .minX)
    block.setWidth(3, type: .percentageValueType, for: .margin, edge: .maxX)
    block.setBorderColor(.red, for: .maxY)
    block.backgroundColor = .blue
    block.verticalAlignment = .bottomAlignment
    let blockArchive = try? NSKeyedArchiver.archivedData(withRootObject: block, requiringSecureCoding: true)
    let blockKeys = blockArchive.flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) as? [String: Any] }
        .flatMap { ($0["$objects"] as? [Any])?[1] as? [String: Any] }
    check(blockKeys?["NSParam0"] as? Double == 10 && blockKeys?["NSParam6"] as? Double == 5 && blockKeys?["NSParam8"] as? Double == 2
          && blockKeys?["NSParam18"] as? Double == 3 && blockKeys?["NSValueTypes"] as? Int == (2 << 30) | (1 << 6) | (1 << 18),
          "QUIRK: a block archives each value by number, with the percentages and the alignment in one bit field")
    // The classes are named for the unarchiver, so that it makes these classes' objects whichever library also defines them.
    func unarchive(_ data: Data?, _ classes: [AnyClass]) -> Any? {
        guard let data, let unarchiver = try? NSKeyedUnarchiver(forReadingFrom: data) else { return nil }
        for type in classes { unarchiver.setClass(type, forClassName: NSStringFromClass(type)) }
        defer { unarchiver.finishDecoding() }
        return unarchiver.decodeObject(of: classes, forKey: NSKeyedArchiveRootObjectKey)
    }
    let readBlock = unarchive(blockArchive, [NSTextBlock.self]) as? NSTextBlock
    check(readBlock?.value(for: .width) == 10 && readBlock?.valueType(for: .maximumHeight) == .percentageValueType
          && readBlock?.width(for: .margin, edge: .maxX) == 3 && readBlock?.widthValueType(for: .margin, edge: .maxX) == .percentageValueType
          && readBlock?.verticalAlignment == .bottomAlignment && readBlock?.borderColor(for: .maxY) != nil && readBlock?.borderColor(for: .minX) == nil
          && readBlock?.backgroundColor != nil, "a block reads back its settings")
    let table = NSTextTable()
    table.numberOfColumns = 3
    table.collapsesBorders = true
    table.layoutAlgorithm = .fixedLayoutAlgorithm
    let cell = NSTextTableBlock(table: table, startingRow: 1, rowSpan: 2, startingColumn: 0, columnSpan: 1)
    let readCell = unarchive(try? NSKeyedArchiver.archivedData(withRootObject: cell, requiringSecureCoding: true), [NSTextTableBlock.self, NSTextTable.self]) as? NSTextTableBlock
    check(readCell?.startingRow == 1 && readCell?.rowSpan == 2 && readCell?.columnSpan == 1 && readCell?.table.numberOfColumns == 3
          && readCell?.table.collapsesBorders == true && readCell?.table.hidesEmptyCells == false && readCell?.table.layoutAlgorithm == .fixedLayoutAlgorithm,
          "a table cell reads back its place and its table")
    let list = NSTextList(markerFormat: .decimal, options: 1)
    list.startingItemNumber = 3
    let readList = unarchive(try? NSKeyedArchiver.archivedData(withRootObject: list, requiringSecureCoding: true), [NSTextList.self]) as? NSTextList
    check(readList?.markerFormat == .decimal && readList?.listOptions.rawValue == 1 && readList?.startingItemNumber == 3, "a list reads back its format, options and start")
    check(NSTextBlock.supportsSecureCoding && NSTextList.supportsSecureCoding, "blocks and lists archive securely")

    // Containers and attachments
    let container = NSTextContainer(size: NSSize(width: 100, height: 100))
    container.exclusionPaths = [NSBezierPath(rect: NSRect(x: 40, y: 40, width: 20, height: 20))]
    check(container.contains(NSPoint(x: 0, y: 0)) && !container.contains(NSPoint(x: 100, y: 50)) && !container.contains(NSPoint(x: -1, y: 0)),
          "a container holds the points of its rectangle, its far edges left out")
    check(container.contains(NSPoint(x: 50, y: 50)), "QUIRK: the old point test does not consult the exclusion paths")
    check(NSTextAttachment.textAttachmentViewProviderClass(forFileType: "public.png") == nil, "no view provider is registered to begin with")
    NSTextAttachment.registerViewProviderClass(NSTextAttachmentViewProvider.self, forFileType: "com.example.text-kit-more")
    check(NSTextAttachment.textAttachmentViewProviderClass(forFileType: "com.example.text-kit-more") == NSTextAttachmentViewProvider.self,
          "a registered view provider class is found by its file type")

    // Text fields
    if #available(macOS 26.1, *) { runTextFieldSettingTests() }
    let bodyDescriptor = NSFontDescriptor.preferredFontDescriptor(forTextStyle: .body, options: [:])
    let titleDescriptor = NSFontDescriptor.preferredFontDescriptor(forTextStyle: .largeTitle, options: [:])
    check(bodyDescriptor.pointSize == 13 && titleDescriptor.pointSize == 26, "a text style's descriptor has the style's size")
}

/// The text field settings added in macOS 26.
@available(macOS 26.1, *)
private func runTextFieldSettingTests() {
    let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 100, height: 22))
    check(field.borderShape == .automatic && field.allowsWritingTools && !field.allowsWritingToolsAffordance
          && field.placeholderStrings.isEmpty && field.placeholderAttributedStrings.isEmpty && !field.resolvesNaturalAlignmentWithBaseWritingDirection,
          "a field starts with the automatic border shape, Writing Tools and no placeholders")
    field.placeholderStrings = ["a", "b"]
    check(field.placeholderString == "a" && field.placeholderStrings == ["a", "b"] && field.placeholderAttributedStrings.isEmpty,
          "the first of the placeholders shows")
    field.placeholderAttributedStrings = [NSAttributedString(string: "c"), NSAttributedString(string: "d")]
    check(field.placeholderStrings.isEmpty && field.placeholderString == nil && field.placeholderAttributedString?.string == "c"
          && field.placeholderAttributedStrings.count == 2, "QUIRK: attributed placeholders replace the plain ones")
    field.placeholderString = "z"
    check(field.placeholderStrings == ["z"] && field.placeholderAttributedStrings.isEmpty && field.placeholderAttributedString == nil,
          "QUIRK: a plain placeholder replaces the attributed one")
    field.perform(Selector(("setTitleWithMnemonic:")), with: "S&ave && go")
    check(field.stringValue == "S&ave && go", "QUIRK: the title with a mnemonic keeps its ampersands")
}

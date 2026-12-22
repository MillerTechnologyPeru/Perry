import AppKit
import CoreTransferable
import Foundation
import UniformTypeIdentifiers

// The Swift API of AppKit that has no Objective-C header: special keys, Cocoa
// error codes, attributed string keys, badges, suggestions, the loading
// property wrappers, the diffable data source and the smaller additions. The
// expected values were read back from the system's own AppKit on macOS 27.0.1
// with the same calls, and the program passes against it too.

private func runSpecialKeyTests() {
    check(NSEvent.SpecialKey.upArrow.rawValue == 0xF700 && NSEvent.SpecialKey.f35.rawValue == 0xF726, "arrow and function keys are their function-key characters")
    check(NSEvent.SpecialKey.modeSwitch.rawValue == 0xF747 && NSEvent.SpecialKey.deleteForward.rawValue == 0xF728, "the last function key and forward delete")
    check(NSEvent.SpecialKey.enter.rawValue == 3 && NSEvent.SpecialKey.backTab.rawValue == 0x19 && NSEvent.SpecialKey.delete.rawValue == 0x7F, "control-character keys")
    check(NSEvent.SpecialKey.lineSeparator.unicodeScalar == "\u{2028}" && NSEvent.SpecialKey.tab.unicodeScalar == "\t", "a key's scalar is its raw value")
    check(NSEvent.SpecialKey(rawValue: 0x110000).rawValue == 0x110000 && NSEvent.SpecialKey(rawValue: -1).rawValue == -1, "any raw value is kept")
    check(NSEvent.SpecialKey(rawValue: 0xF700) == .upArrow && Set([NSEvent.SpecialKey.upArrow, NSEvent.SpecialKey(rawValue: 0xF700)]).count == 1, "keys compare and hash by raw value")
    func key(_ characters: String, _ unmodified: String) -> NSEvent.SpecialKey? {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                         characters: characters, charactersIgnoringModifiers: unmodified, isARepeat: false, keyCode: 0)!.specialKey
    }
    check(key("\u{F700}", "\u{F700}") == .upArrow && key("\u{F8FF}", "\u{F8FF}")?.rawValue == 0xF8FF, "every function-key character is a special key")
    check(key("a", "\u{F701}") == .downArrow && key("\u{F701}", "a") == nil, "the characters without modifiers decide")
    check(key("\r", "\r") == .carriageReturn && key("\n", "\n") == .newline && key("\u{c}", "\u{c}") == .formFeed && key("\u{2029}", "\u{2029}") == .paragraphSeparator, "control characters")
    check(key("\u{1b}", "\u{1b}") == nil && key(" ", " ") == nil && key("\u{0}", "\u{0}") == nil, "escape, space and NUL are not special keys")
    check(key("", "") == nil && key("\u{F700}\u{F701}", "\u{F700}\u{F701}") == nil && key("\u{F702}x", "\u{F702}x") == nil, "only a single character can be a special key")
}

private func runCocoaErrorTests() {
    check(CocoaError.Code.textReadInapplicableDocumentType.rawValue == 65806 && CocoaError.Code.textWriteInapplicableDocumentType.rawValue == 66062, "text read and write codes")
    check(CocoaError.Code.serviceApplicationNotFound.rawValue == 66560 && CocoaError.Code.serviceMalformedServiceDictionary.rawValue == 66564, "service codes")
    check(CocoaError.Code.serviceMiscellaneousError.rawValue == 66800 && CocoaError.serviceMiscellaneous.rawValue == 66800, "the miscellaneous service code under both names")
    check(CocoaError.Code.sharingServiceNotConfigured.rawValue == 67072 && CocoaError.fontAssetDownloadError.rawValue == 66304, "sharing and font codes")
    check(CocoaError.serviceRequestTimedOut == CocoaError.Code.serviceRequestTimedOut, "the error type's names are the code's")
    func error(_ code: Int) -> CocoaError { CocoaError(CocoaError.Code(rawValue: code)) }
    check(error(66560).isServiceError && error(66817).isServiceError && !error(66818).isServiceError && !error(66559).isServiceError, "the service range")
    check(error(67072).isSharingServiceError && !error(67071).isSharingServiceError, "the sharing range")
    check(error(65792).isTextReadWriteError && error(66303).isTextReadWriteError && !error(66304).isTextReadWriteError, "the text range")
    check(error(66304).isFontError && error(66335).isFontError && !error(66336).isFontError && !error(4).isFontError, "the font range")
}

private struct Archived<Key: CodableAttributedStringKey>: Codable {
    var value: Key.Value
    init(_ value: Key.Value) { self.value = value }
    init(from decoder: any Decoder) throws { value = try Key.decode(from: decoder) }
    func encode(to encoder: any Encoder) throws { try Key.encode(value, to: encoder) }
}

private func json<T: Encodable>(_ value: T) -> String { String(decoding: try! JSONEncoder().encode([value]), as: UTF8.self) }

private func runAttributeTests() {
    typealias A = AttributeScopes.AppKitAttributes
    let names = [A.FontAttribute.name, A.ParagraphStyleAttribute.name, A.ForegroundColorAttribute.name, A.BackgroundColorAttribute.name,
                 A.LigatureAttribute.name, A.KernAttribute.name, A.TrackingAttribute.name, A.StrikethroughStyleAttribute.name,
                 A.UnderlineStyleAttribute.name, A.StrokeColorAttribute.name, A.StrokeWidthAttribute.name, A.ShadowAttribute.name,
                 A.TextEffectAttribute.name, A.AttachmentAttribute.name, A.BaselineOffsetAttribute.name, A.UnderlineColorAttribute.name,
                 A.StrikethroughColorAttribute.name, A.ObliquenessAttribute.name, A.ExpansionAttribute.name, A.ToolTipAttribute.name,
                 A.MarkedClauseSegmentAttribute.name, A.SuperscriptAttribute.name, A.TextAlternativesAttribute.name,
                 A.GlyphInfoAttribute.name, A.CursorAttribute.name, A.AdaptiveImageGlyphAttribute.name]
    check(names == ["NSFont", "NSParagraphStyle", "NSColor", "NSBackgroundColor", "NSLigature", "NSKern", "CTTracking", "NSStrikethrough",
                    "NSUnderline", "NSStrokeColor", "NSStrokeWidth", "NSShadow", "NSTextEffect", "NSAttachment", "NSBaselineOffset",
                    "NSUnderlineColor", "NSStrikethroughColor", "NSObliqueness", "NSExpansion", "NSToolTip", "NSMarkedClauseSegment",
                    "NSSuperScript", "NSTextAlternatives", "NSGlyphInfo", "NSCursor", "CTAdaptiveImageProvider"], "attribute key names: \(names)")
    check(!A.AdaptiveImageGlyphAttribute.inheritedByAddedText, "added text does not take an adaptive image glyph")
    check(A.AdaptiveImageGlyphAttribute.runBoundaries == .character("\u{FFFC}"), "an adaptive image glyph covers one replacement character")
    check(json(Archived<A.UnderlineStyleAttribute>(NSUnderlineStyle([.single, .patternDot, .byWord]))) == "[33025]", "an underline style archives as its raw value")
    check(json(Archived<A.StrikethroughStyleAttribute>(.double)) == "[9]", "a strikethrough style archives as its raw value")
    check(json(Archived<A.TextEffectAttribute>(.letterpressStyle)) == "[\"_UIKitNewLetterpressStyle\"]", "a text effect archives as its raw string")
    let decoder = JSONDecoder()
    check((try? decoder.decode([Archived<A.UnderlineStyleAttribute>].self, from: Data("[9]".utf8)))?.first?.value == .double, "an underline style reads back")
    check((try? decoder.decode([Archived<A.UnderlineStyleAttribute>].self, from: Data("[\"x\"]".utf8))) == nil, "a string is no underline style")
    check((try? decoder.decode([Archived<A.TextEffectAttribute>].self, from: Data("[\"x\"]".utf8)))?.first?.value.rawValue == "x", "any string reads as a text effect")
    var text = AttributedString("Hi")
    text.appKit.underlineStyle = .single
    text.appKit.kern = 2
    // The scope is named: the scope Foundation picks by itself is found outside this framework.
    let bridged = (try? NSAttributedString(text, including: \.appKit)) ?? NSAttributedString()
    check(bridged.length == 2 && bridged.attribute(.underlineStyle, at: 0, effectiveRange: nil) as? Int == 1 && bridged.attribute(.kern, at: 1, effectiveRange: nil) as? Double == 2, "the keys reach NSAttributedString by their names")
}

private func runValueAdditionTests() {
    var path = IndexPath(item: 3, section: 7)
    check(Array(path) == [7, 3] && path.item == 3 && path.section == 7, "an item's index path holds the section first")
    path.item = 9
    path.section = 1
    check(Array(path) == [1, 9], "setting the item and section")
    let color = NSColor(_colorLiteralRed: 0.25, green: 0.5, blue: 0.75, alpha: 1)
    check(color.colorSpace == .sRGB && color.redComponent == 0.25 && color.greenComponent == 0.5 && color.blueComponent == 0.75 && color.alphaComponent == 1, "a color literal is an sRGB color")
    let normal = NSWindow.Level(rawValue: 0), floating = NSWindow.Level(rawValue: 3)
    check((normal + 3).rawValue == 3 && (2 + floating).rawValue == 5, "adding to a window level")
    check(floating - normal == 3 && normal < floating && !(floating < normal), "the distance and order of levels")
    var level = normal
    level += 5
    level -= 2
    check(level.rawValue == 3, "compound assignment")
    check(abs((NSFont.Weight.bold - 0.1).rawValue - 0.3) < 0.0001 && NSLayoutConstraint.Priority.required - 1 == .init(999), "font weights and priorities")
    let values = try? URL(fileURLWithPath: "/tmp").resourceValues(forKeys: [.nameKey])
    check(values?.effectiveIcon == nil && values?.customIcon == nil && values?.labelColor == nil && values?.thumbnail == nil, "icons that were not asked for are nil")
}

private func runColorStopTests() {
    guard let gradient = NSGradient(colorsAndLocations: (.red, 0.2), (.blue, 0.9)) else { return check(false, "a gradient of two colors") }
    check(gradient.numberOfColorStops == 2 && gradient.colorSpace.cgColorSpace?.name == CGColorSpace.extendedSRGB, "the stops, in extended sRGB")
    var color = NSColor.black
    var location: CGFloat = 0
    gradient.getColor(&color, location: &location, at: 1)
    check(location == 0.9, "the second stop's location")
    check(NSGradient(colorsAndLocations: (.red, 0)) != nil, "one color makes a gradient")
}

@available(macOS 26.0, *)
private func runBadgeTests() {
    check(NSItemBadge.count(5).text == "5" && NSItemBadge.text("hi").text == "hi" && NSItemBadge.indicator.text == "", "badge texts")
    check(NSItemBadge.count(-3).text == "-3" && NSItemBadge.count(0).text == "0", "any count is shown")
    check(NSItemBadge.count(1000).text == 1000.formatted(.number), "counts are formatted for the locale")
    check(NSItemBadge.count(5) == .count(5) && NSItemBadge.count(5) != .text("5") && NSItemBadge.count(0) != .text("0"), "a count badge is not a text badge")
    check(NSItemBadge.indicator == .text("") && NSItemBadge.indicator == .indicator, "the indicator is a badge of no text")
    let item = NSToolbarItem(itemIdentifier: NSToolbarItem.Identifier("badged"))
    check(item.badge == nil, "a toolbar item starts with no badge")
    item.badge = .count(3)
    check(item.badge == .count(3), "the badge is kept")
    item.badge = nil
    check(item.badge == nil, "and taken away")
}

private func runSuggestionValueTests() {
    var item = NSSuggestionItem(representedValue: 4, title: "Four")
    check(item.title == "Four" && item.attributedTitle == AttributedString("Four"), "a plain title is an attributed one with no attributes")
    check(item.secondaryTitle == nil && item.attributedSecondaryTitle == nil && item.toolTip == nil && item.image == nil, "the rest starts empty")
    item.secondaryTitle = "sec"
    check(item.attributedSecondaryTitle == AttributedString("sec"), "the secondary title, attributed")
    var bold = AttributedString("Bold")
    bold.appKit.font = NSFont.boldSystemFont(ofSize: 12)
    var styled = NSSuggestionItem(representedValue: 5, attributedTitle: bold)
    check(styled.title == "Bold" && styled.attributedTitle == bold, "an attributed title, as plain text")
    check(styled != NSSuggestionItem(representedValue: 5, title: "Bold"), "attributes count in equality")
    styled.title = "new"
    check(styled.attributedTitle == AttributedString("new"), "setting the plain title drops the attributes")
    styled.attributedSecondaryTitle = bold
    check(styled.secondaryTitle == "Bold", "the secondary title, plain")
    styled.secondaryTitle = nil
    check(styled.attributedSecondaryTitle == nil, "clearing the secondary title")

    let plain = NSSuggestionItem(representedValue: 4, title: "Four")
    var tipped = plain
    tipped.toolTip = "t"
    var pictured = plain
    pictured.image = NSImage(size: NSSize(width: 1, height: 1))
    check(plain == NSSuggestionItem(representedValue: 4, attributedTitle: AttributedString("Four")) && plain.hashValue == pictured.hashValue, "equal suggestions")
    check(plain != item && plain != tipped && plain == pictured, "secondary titles and tool tips count, images do not")
    check(NSSuggestionItem(representedValue: 4, title: "A") != NSSuggestionItem(representedValue: 5, title: "A"), "the value counts")

    let untitled = NSSuggestionItemSection(items: [plain])
    var section = NSSuggestionItemSection(title: "T", items: [plain])
    check(untitled.title == nil && untitled.items == [plain] && untitled != section, "sections compare titles")
    section.title = nil
    check(section == untitled && section.hashValue == untitled.hashValue, "and items")

    var response = NSSuggestionItemResponse<Int>()
    check(response.itemSections.isEmpty && response.phase == .final && response.preferredHighlight == .automatic, "an empty response is final")
    response.phase = .intermediate
    check(response != NSSuggestionItemResponse<Int>(), "the phase counts")
    response.phase = .final
    response.preferredHighlight = .firstSelectableItem
    check(response != NSSuggestionItemResponse<Int>(), "the highlight counts")
    let listed = NSSuggestionItemResponse(items: [plain, item])
    check(listed.itemSections.count == 1 && listed.itemSections[0].title == nil && listed.itemSections[0].items == [plain, item], "items make one untitled section")
    check(NSSuggestionItemResponse(items: [NSSuggestionItem<Int>]()).itemSections.count == 1, "even when there are none")
    check(NSSuggestionItemResponse(itemSections: [untitled, section]) == NSSuggestionItemResponse(itemSections: [untitled, section]), "responses of equal sections")
    check(NSSuggestionItemResponse<Int>.Phase.final.hashValue == NSSuggestionItemResponse<Int>.Phase.final.hashValue && NSSuggestionItemResponse<Int>.Highlight.automatic != .firstSelectableItem, "phases and highlights")
}

@MainActor private final class Suggester: NSTextSuggestionsDelegate {
    typealias SuggestionItemType = Int
    let name: String
    let phases: [NSSuggestionItemResponse<Int>.Phase]
    var chosen: [String] = []
    init(_ name: String, _ phases: [NSSuggestionItemResponse<Int>.Phase]) { self.name = name; self.phases = phases }
    func textField(_ textField: NSTextField, provideUpdatedSuggestions responseHandler: @escaping (ItemResponse) -> Void) {
        for (index, phase) in phases.enumerated() {
            var response = ItemResponse(itemSections: [ItemSection(title: name, items: [Item(representedValue: index + (name == "A" ? 0 : 100), title: "\(name)\(index)")])])
            response.phase = phase
            responseHandler(response)
        }
    }
    func textField(_ textField: NSTextField, textCompletionFor item: Item) -> String? { "\(name):\(item.title)" }
    func textField(_ textField: NSTextField, didSelect item: Item) { chosen.append(item.title) }
}

@MainActor private final class Words: NSTextSuggestionsDelegate {
    typealias SuggestionItemType = String
    var chosen: [String] = []
    func textField(_ textField: NSTextField, provideUpdatedSuggestions responseHandler: @escaping (ItemResponse) -> Void) {
        responseHandler(ItemResponse(items: [Item(representedValue: "s", title: "S0")]))
    }
    func textField(_ textField: NSTextField, didSelect item: Item) { chosen.append(item.representedValue) }
}

@MainActor private func runSuggestionDelegateTests() {
    let field = NSTextField()
    let words = Words()
    check(words.textField(field, textCompletionFor: NSSuggestionItem(representedValue: "w", title: "Word")) == "Word", "the default completion is the title")
    words.textField(field, didSelect: NSSuggestionItem(representedValue: "w", title: "Word"))
    check(words.chosen == ["w"], "the delegate's own choice handler")
    check(field.suggestionsDelegate == nil, "a field starts with no suggestions delegate")
    field.suggestionsDelegate = words
    check(field.suggestionsDelegate === words, "the delegate is kept")

    let first = Suggester("A", [.intermediate, .final]), second = Suggester("B", [.final])
    let both = first.appending(second)
    var answers: [NSSuggestionItemResponse<Int>] = []
    both.textField(field) { answers.append($0) }
    check(answers.count == 1 && answers.first?.itemSections.map(\.title) == ["A", "B"] && answers.first?.phase == .final, "one combined answer once both have answered")
    check(answers.first?.itemSections.first?.items.map(\.title) == ["A1"], "with each delegate's latest sections")
    check(both.textField(field, textCompletionFor: NSSuggestionItem(representedValue: 100, title: "B0")) == "B:B0", "a completion goes to the delegate that offered the item")
    check(both.textField(field, textCompletionFor: NSSuggestionItem(representedValue: 0, title: "A0")) == nil, "an item only an earlier answer held has no owner")
    both.textField(field, didSelect: NSSuggestionItem(representedValue: 100, title: "B0"))
    both.textField(field, didSelect: NSSuggestionItem(representedValue: 7, title: "zz"))
    check(second.chosen == ["B0"] && first.chosen.isEmpty, "a choice goes to the owner alone")

    let mixed = first.appending(words)
    var mixedAnswer: NSSuggestionItemResponse<AnyHashable>?
    mixed.textField(field) { mixedAnswer = $0 }
    let mixedItems = mixedAnswer?.itemSections.flatMap(\.items).map(\.representedValue)
    check(mixedItems == [AnyHashable(1), AnyHashable("s")], "suggestions of two types, wrapped")
    mixed.textField(field, didSelect: NSSuggestionItem(representedValue: AnyHashable("s"), title: "S0"))
    mixed.textField(field, didSelect: NSSuggestionItem(representedValue: AnyHashable(1), title: "A1"))
    check(words.chosen == ["w", "s"] && first.chosen == ["A1"], "choices unwrapped for their delegates")
    check(mixed.textField(field, textCompletionFor: NSSuggestionItem(representedValue: AnyHashable("s"), title: "S0")) == "S0", "a completion through a wrapped delegate")
    check(mixed.textField(field, textCompletionFor: NSSuggestionItem(representedValue: AnyHashable(3.5), title: "?")) == nil, "an unknown value")
}

private final class LoadingViewController: NSViewController {
    @ViewLoading var label: NSTextField
    @ViewLoading var number: Int
    var loads = 0
    override func loadView() { loads += 1; view = NSView(); let field = NSTextField(frame: .zero); field.stringValue = "L"; label = field }
}

private final class LoadingWindowController: NSWindowController {
    @WindowLoading var thing: String
    var loads = 0
    override func loadWindow() { loads += 1; window = NSWindow(); thing = "T" }
}

@MainActor private func runLoadingTests() {
    let controller = LoadingViewController(nibName: nil, bundle: nil)
    controller.number = 5
    check(!controller.isViewLoaded && controller.loads == 0, "setting a property does not load the view")
    let number = controller.number
    check(number == 5 && controller.isViewLoaded && controller.loads == 1, "reading one loads it")
    let label = controller.label.stringValue
    check(label == "L" && controller.loads == 1, "once")
    let windowController = LoadingWindowController(window: nil)
    windowController.thing = "set"
    check(windowController.loads == 0, "setting does not load the window")
    let thing = windowController.thing
    check(thing == "T" && windowController.loads == 1, "reading loads it first")
    _ = windowController.thing
    check(windowController.loads == 2, "every read asks for the window again")
    let withWindow = LoadingWindowController(window: NSWindow())
    withWindow.thing = "set"
    _ = withWindow.thing
    check(withWindow.loads == 1, "even when the controller already has a window")
}

@MainActor private func runDiffableTests() {
    let collectionView = NSCollectionView()
    let source = NSCollectionViewDiffableDataSource<Int, String>(collectionView: collectionView) { _, _, _ in nil }
    check(collectionView.dataSource === source && source.supplementaryViewProvider == nil, "the source is the view's data source")
    check(source.snapshot().numberOfItems == 0 && source.numberOfSections(in: collectionView) == 0, "it starts empty")
    var snapshot = NSDiffableDataSourceSnapshot<Int, String>()
    snapshot.appendSections([1, 2])
    snapshot.appendItems(["a", "b"], toSection: 1)
    snapshot.appendItems(["c"], toSection: 2)
    var done = false
    source.apply(snapshot, animatingDifferences: false) { done = true }
    check(done, "without animation the completion runs at once")
    check(source.snapshot().itemIdentifiers == ["a", "b", "c"] && source.numberOfSections(in: collectionView) == 2, "the snapshot shown")
    check(source.collectionView(collectionView, numberOfItemsInSection: 0) == 2 && source.collectionView(collectionView, numberOfItemsInSection: 1) == 1, "items per section")
    check(source.itemIdentifier(for: IndexPath(item: 1, section: 0)) == "b" && source.itemIdentifier(for: IndexPath(item: 5, section: 0)) == nil, "items by index path")
    check(source.indexPath(for: "c") == IndexPath(item: 0, section: 1) && source.indexPath(for: "zz") == nil, "index paths by item")
    var later = false
    source.apply(snapshot) { later = true }
    check(!later, "with animation the completion runs later")
    source.supplementaryViewProvider = { _, _, _ in nil }
    check(source.supplementaryViewProvider != nil, "a supplementary view provider is kept")
}

@MainActor private func runQuickLookTests() {
    let view = NSView(frame: NSRect(x: 0, y: 0, width: 10, height: 10))
    if case .view(let picture) = view._defaultCustomPlaygroundQuickLook {
        check(picture is NSBitmapImageRep, "a view's quick look is a bitmap of it")
    } else {
        check(false, "a view's quick look is a view")
    }
    for screen in NSScreen.screens {
        let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
        if #available(macOS 26.0, *) {
            check(screen.cgDirectDisplayID == number?.uint32Value, "a screen's display is its screen number")
        }
        check(screen.auxiliaryTopLeftArea.map { !$0.isEmpty } ?? true && screen.auxiliaryTopRightArea.map { !$0.isEmpty } ?? true, "auxiliary areas are nil or not empty")
    }
}

@available(macOS 15.2, *)
private func runTransferTests() {
    let image = NSImage(size: NSSize(width: 2, height: 2))
    check(image.exportedContentTypes() == [.tiff] && NSImage.importedContentTypes() == [.image], "images go out as TIFF and come in as any image")
    check(NSColor.red.exportedContentTypes().map(\.identifier) == ["com.apple.cocoa.pasteboard.color"], "colors travel under the pasteboard color type")
    check(NSColor.importedContentTypes().map(\.identifier) == ["com.apple.cocoa.pasteboard.color"], "and are read from it")
    if let sound = NSSound(contentsOfFile: "/System/Library/Sounds/Ping.aiff", byReference: true) {
        check(sound.exportedContentTypes() == [.audio] && NSSound.importedContentTypes() == [.audio], "sounds travel as audio")
    }
}

func runOverlayTests() {
    if #available(macOS 15.2, *) { runTransferTests() }
    runSpecialKeyTests()
    runCocoaErrorTests()
    runAttributeTests()
    runValueAdditionTests()
    runColorStopTests()
    if #available(macOS 26.0, *) { runBadgeTests() }
    runSuggestionValueTests()
    MainActor.assumeIsolated {
        runSuggestionDelegateTests()
        runLoadingTests()
        runDiffableTests()
        runQuickLookTests()
    }
}

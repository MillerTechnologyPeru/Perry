import AppKit
import Foundation

// TextKit 2: ranges, content storage elements, layout and line fragments,
// rendering attributes, segments, selections and their navigation. Values
// marked QUIRK were read from the system's AppKit (macOS 27.0.1) through its
// public API; the rest follow the documentation.

/// A content storage and TextKit 2 layout manager showing the text in a container of the width.
private func textKit2(_ string: String, width: CGFloat = 200) -> (NSTextContentStorage, NSTextLayoutManager, NSTextContainer) {
    let storage = NSTextContentStorage()
    let manager = NSTextLayoutManager()
    storage.addTextLayoutManager(manager)
    let container = NSTextContainer(size: NSSize(width: width, height: 1000))
    manager.textContainer = container
    let font = NSFontManager.shared.font(withFamily: "Helvetica", traits: [], weight: 5, size: 12)!
    storage.textStorage?.setAttributedString(NSAttributedString(string: string, attributes: [.font: font]))
    return (storage, manager, container)
}

/// The offset of a location in the content storage's document.
private func at(_ storage: NSTextContentStorage, _ location: (any NSTextLocation)?) -> Int? {
    location.map { storage.offset(from: storage.documentRange.location, to: $0) }
}

/// The range of offsets of a text range.
private func span(_ storage: NSTextContentStorage, _ range: NSTextRange?) -> NSRange? {
    guard let range, let start = at(storage, range.location), let end = at(storage, range.endLocation) else { return nil }
    return NSRange(location: start, length: end - start)
}

/// A text range over offsets of the content storage.
private func range(_ storage: NSTextContentStorage, _ location: Int, _ length: Int) -> NSTextRange {
    let start = storage.location(storage.documentRange.location, offsetBy: location)!
    let end = storage.location(start, offsetBy: length)!
    return NSTextRange(location: start, end: end)!
}

private func close(_ a: CGFloat, _ b: CGFloat) -> Bool { abs(a - b) < 0.05 }

func runTextKit2Tests() {
    // Ranges
    let (storage, manager, container) = textKit2("Hello world\nSecond paragraph that wraps across the line here\nEnd")
    let five = range(storage, 0, 5), touching = range(storage, 5, 3), inside = range(storage, 1, 2)
    check(!five.intersects(touching) && five.intersection(touching) == nil, "QUIRK: ranges that only touch do not intersect")
    check(span(storage, five.union(touching)) == NSRange(location: 0, length: 8), "the union runs from the first start to the last end")
    check(span(storage, five.intersection(inside)) == NSRange(location: 1, length: 2) && five.contains(inside), "an inner range is contained and is the intersection")
    check(!five.contains(range(storage, 5, 0)) && five.contains(range(storage, 0, 0)), "QUIRK: an empty range at the end is not contained, one at the start is")
    check(five.contains(inside.location) && !five.contains(touching.location), "a range holds the locations before its end")
    let same = range(storage, 0, 5)
    check(five.isEqual(to: same) && five == same && five.hash == same.hash, "ranges over the same locations are equal")
    check(NSTextRange(location: five.location).isEmpty, "a range made from a location is empty")

    // Content storage
    check(storage.primaryTextLayoutManager == nil, "QUIRK: adding a layout manager does not make it the primary one")
    check(storage.automaticallySynchronizesTextLayoutManagers && !storage.automaticallySynchronizesToBackingStore, "layout managers are synchronized, the backing store is not")
    var inTransaction = false
    storage.performEditingTransaction { inTransaction = storage.hasEditingTransaction }
    check(inTransaction && !storage.hasEditingTransaction, "an editing transaction runs only inside the block")
    check(storage.attributedString?.string == storage.textStorage?.string, "the content storage's string is the text storage's")
    check(storage.adjustedRange(from: five, forEditingTextSelection: true) == nil, "a range of whole characters needs no adjusting")
    let elements = storage.textElements(for: storage.documentRange)
    check(elements.count == 3 && elements.allSatisfy { $0 is NSTextParagraph }, "the elements are the paragraphs")
    let first = elements.first as? NSTextParagraph
    check(span(storage, first?.elementRange) == NSRange(location: 0, length: 12) && first?.attributedString.string == "Hello world\n", "a paragraph holds its line break")
    check(span(storage, first?.paragraphContentRange) == NSRange(location: 0, length: 11) && span(storage, first?.paragraphSeparatorRange) == NSRange(location: 11, length: 1),
          "a paragraph's content and separator are told apart")
    check(span(storage, (elements.last as? NSTextParagraph)?.paragraphSeparatorRange)?.length == 0, "the last paragraph has no separator")
    check(storage.textElements(for: range(storage, 3, 0)).isEmpty, "QUIRK: an empty range has no elements")
    check(first?.textContentManager === storage && first?.isRepresentedElement == true && first?.childElements.isEmpty == true, "a paragraph belongs to the content storage")
    let loose = NSTextParagraph(attributedString: nil)
    check(loose.attributedString.length == 0 && loose.elementRange == nil && loose.paragraphContentRange == nil, "a paragraph made from nothing is empty and placed nowhere")
    check(storage.attributedString(for: first!)?.string == "Hello world\n" && (storage.textElement(for: NSAttributedString(string: "x")) as? NSTextParagraph)?.attributedString.string == "x",
          "the content storage turns paragraphs into text and back")

    // Layout
    check(manager.usesFontLeading && !manager.limitsLayoutForSuspiciousContents && !manager.usesHyphenation && manager.resolvesNaturalAlignmentWithBaseWritingDirection,
          "a layout manager's settings start as documented")
    check(manager.textSelections.isEmpty && manager.layoutQueue == nil && manager.delegate == nil, "no selections, queue or delegate to begin with")
    check(manager.usageBoundsForTextContainer == .zero, "QUIRK: nothing is used before layout")
    manager.ensureLayout(for: manager.documentRange)
    let usage = manager.usageBoundsForTextContainer
    check(usage.minX == 5 && usage.minY == 0 && usage.height > 28, "the text is laid out inside the padding")
    var fragments: [NSTextLayoutFragment] = []
    _ = manager.enumerateTextLayoutFragments(from: nil, options: [.ensuresLayout]) { fragments.append($0); return true }
    check(fragments.count == 3, "one layout fragment for each paragraph")
    let line = fragments.first?.textLineFragments.first
    check(fragments.first?.state == .layoutAvailable && fragments.first?.textLayoutManager === manager, "a laid out fragment belongs to the layout manager")
    check(fragments.first.map { $0.layoutFragmentFrame.minX == 5 && $0.layoutFragmentFrame.minY == 0 && close($0.layoutFragmentFrame.width, 59.36) && $0.layoutFragmentFrame.height == 14 } == true,
          "a fragment's frame holds its lines")
    check(line.map { $0.typographicBounds.origin == .zero && $0.typographicBounds.height == 14 && $0.glyphOrigin == CGPoint(x: 0, y: 11) } == true, "a line sits at the top of its fragment, its baseline 11 down")
    check(line?.characterRange == NSRange(location: 0, length: 12), "a line's range is in its paragraph's text")
    check(line.map { close($0.locationForCharacter(at: 1).x, 8.67) && $0.locationForCharacter(at: 1).y == 11 } == true, "a character's location is its leading edge on the baseline")
    check(line?.characterIndex(for: CGPoint(x: 20, y: 5)) == 2 || line?.characterIndex(for: CGPoint(x: 20, y: 5)) == 3, "the character under a point is found")
    let wrapped = fragments[1].textLineFragments
    check(wrapped.count >= 2 && wrapped[1].typographicBounds.minY == 14, "a long paragraph wraps onto lines 14 points apart")
    check(fragments[1].textLineFragment(forVerticalOffset: 20, requiresExactMatch: true) === wrapped[1], "the line at a height in a fragment is found")
    check(fragments[1].textLineFragment(forVerticalOffset: 500, requiresExactMatch: true) == nil, "no line far below the fragment")
    check(manager.textLayoutFragment(for: CGPoint(x: 0, y: 3000)) == nil && manager.textLayoutFragment(for: CGPoint(x: 0, y: 3)) === fragments[0],
          "the fragment at a point is found by its height")
    check(manager.textLayoutFragment(for: range(storage, 13, 0).location) === fragments[1], "the fragment holding a location is found")
    var visited = 0
    let stopped = manager.enumerateTextLayoutFragments(from: nil, options: []) { _ in visited += 1; return false }
    check(visited == 1 && at(storage, stopped) == 12, "QUIRK: stopping returns the end of the fragment it stopped at")
    var reversed: [Int] = []
    _ = manager.enumerateTextLayoutFragments(from: manager.documentRange.endLocation, options: [.reverse]) { reversed.append(at(storage, $0.rangeInElement.location) ?? -1); return true }
    check(reversed.first == span(storage, fragments.last?.rangeInElement)?.location && reversed.last == 0, "fragments are enumerated in reverse")

    let (endStorage, endManager, _) = textKit2("One\n")
    var endLines: [NSTextLineFragment] = []
    _ = endManager.enumerateTextLayoutFragments(from: nil, options: [.ensuresLayout]) { endLines += $0.textLineFragments; return true }
    check(endLines.count == 2 && endLines.last?.characterRange == NSRange(location: 4, length: 0) && endLines.last?.typographicBounds.minY == 14,
          "QUIRK: a document ending in a line break gets an empty last line")
    _ = endStorage

    // Standalone fragments
    let paragraph = NSTextParagraph(attributedString: NSAttributedString(string: "abc"))
    let standalone = NSTextLayoutFragment(textElement: paragraph, range: nil)
    check(standalone.state == .none && standalone.layoutFragmentFrame == .zero && standalone.textLineFragments.isEmpty && standalone.textLayoutManager == nil,
          "a fragment made alone is not laid out")
    check(standalone.textElement === paragraph && standalone.leadingPadding == 0 && standalone.topMargin == 0 && standalone.textAttachmentViewProviders.isEmpty,
          "a fragment keeps its element and has no padding or attachments")
    let lone = NSTextLineFragment(attributedString: NSAttributedString(string: "abc"), range: NSRange(location: 0, length: 3))
    check(lone.typographicBounds == .zero && lone.glyphOrigin == .zero && lone.characterRange == NSRange(location: 0, length: 3), "QUIRK: a line made alone has no place")

    // Rendering attributes
    let red: [NSAttributedString.Key: Any] = [.foregroundColor: NSColor.red]
    manager.setRenderingAttributes(red, for: range(storage, 2, 4))
    var runs: [(NSRange, Int)] = []
    manager.enumerateRenderingAttributes(from: manager.documentRange.location, reverse: false) { _, attributes, textRange in
        runs.append((span(storage, textRange) ?? NSRange(), attributes.count)); return true
    }
    check(runs.count == 1 && runs.first?.0 == NSRange(location: 2, length: 4), "rendering attributes cover their range")
    manager.removeRenderingAttribute(.foregroundColor, for: range(storage, 3, 1))
    runs = []
    manager.enumerateRenderingAttributes(from: manager.documentRange.location, reverse: false) { _, _, textRange in runs.append((span(storage, textRange) ?? NSRange(), 0)); return true }
    check(runs.map(\.0) == [NSRange(location: 2, length: 1), NSRange(location: 4, length: 2)], "removing an attribute splits the run")
    manager.invalidateRenderingAttributes(for: manager.documentRange)
    runs = []
    manager.enumerateRenderingAttributes(from: manager.documentRange.location, reverse: false) { _, _, textRange in runs.append((span(storage, textRange) ?? NSRange(), 0)); return true }
    check(runs.isEmpty, "invalidating removes the rendering attributes")
    let link = NSTextLayoutManager.linkRenderingAttributes
    check(link[.foregroundColor] as? NSColor == NSColor.linkColor && link[.underlineStyle] as? Int == NSUnderlineStyle.single.rawValue, "links are blue and underlined")
    check(manager.renderingAttributes(forLink: "x", at: manager.documentRange.location).count == 2, "without a delegate a link gets the standard attributes")

    // Segments
    var segments: [(NSRange?, CGRect, CGFloat)] = []
    manager.enumerateTextSegments(in: range(storage, 0, 12), type: .standard, options: []) { textRange, rect, baseline, _ in
        segments.append((span(storage, textRange), rect, baseline)); return true
    }
    check(segments.count == 1 && segments[0].1.minX == 5 && close(segments[0].1.width, 59.36) && segments[0].1.height == 14 && segments[0].2 == 11,
          "a standard segment covers the text")
    segments = []
    manager.enumerateTextSegments(in: range(storage, 0, 12), type: .selection, options: []) { textRange, rect, baseline, _ in
        segments.append((span(storage, textRange), rect, baseline)); return true
    }
    check(segments.count == 1 && segments[0].1.maxX == 195, "QUIRK: a selection running past its line reaches the container's edge less the padding")
    segments = []
    manager.enumerateTextSegments(in: range(storage, 15, 0), type: .standard, options: []) { textRange, rect, baseline, _ in
        segments.append((span(storage, textRange), rect, baseline)); return true
    }
    check(segments.count == 1 && segments[0].1.width == 0 && segments[0].1.minY == 14 && segments[0].1.minX > 20, "an empty range gives a caret")
    _ = container

    // Viewport
    let viewport = manager.textViewportLayoutController
    check(viewport.viewportBounds == .zero && viewport.viewportRange == nil, "QUIRK: no viewport without a delegate")
    viewport.layoutViewport()
    check(viewport.viewportRange == nil, "QUIRK: still none after a layout")
    check(viewport.relocateViewport(to: range(storage, 13, 0).location) == 14, "relocating returns the top of the location's fragment")

    // Selections
    let selection = NSTextSelection(range: range(storage, 5, 0), affinity: .downstream, granularity: .character)
    check(!selection.isTransient && selection.anchorPositionOffset == 0 && !selection.isLogical && selection.secondarySelectionLocation == nil && selection.typingAttributes.isEmpty,
          "a selection's settings start empty")
    check(selection.textSelection([range(storage, 1, 2)]).granularity == .character && selection.textSelection([range(storage, 1, 2)]).textRanges.count == 1, "a selection of other ranges keeps the granularity")

    // Navigation
    let navigation = manager.textSelectionNavigation
    check(navigation.allowsNonContiguousRanges && !navigation.rotatesCoordinateSystemForLayoutOrientation, "navigation allows several ranges and does not rotate")
    func moved(_ direction: NSTextSelectionNavigation.Direction, _ destination: NSTextSelectionNavigation.Destination, extending: Bool = false) -> NSRange? {
        span(storage, navigation.destinationSelection(for: selection, direction: direction, destination: destination, extending: extending, confined: false)?.textRanges.first)
    }
    let length = storage.textStorage?.length ?? 0
    check(moved(.forward, .character) == NSRange(location: 6, length: 0) && moved(.backward, .character) == NSRange(location: 4, length: 0), "a character move goes one character")
    check(moved(.forward, .word) == NSRange(location: 11, length: 0) && moved(.backward, .word) == NSRange(location: 0, length: 0), "a word move goes to the word's edge")
    let lineEnd = navigation.destinationSelection(for: selection, direction: .forward, destination: .line, extending: false, confined: false)
    check(span(storage, lineEnd?.textRanges.first) == NSRange(location: 11, length: 0) && lineEnd?.affinity == .upstream, "QUIRK: the end of a line is before its break, upstream")
    check(moved(.forward, .paragraph) == NSRange(location: 11, length: 0) && moved(.forward, .document) == NSRange(location: length, length: 0) && moved(.backward, .document) == NSRange(location: 0, length: 0),
          "paragraph and document moves")
    check(moved(.forward, .sentence) == NSRange(location: 12, length: 0), "a sentence move goes past the sentence")
    check(moved(.up, .character) == NSRange(location: 0, length: 0), "QUIRK: up from the first line goes to the start")
    check(moved(.down, .character)?.location ?? 0 > 12, "down goes to the next line")
    check(moved(.forward, .word, extending: true) == NSRange(location: 5, length: 6), "an extending move grows the selection")
    func grown(_ granularity: NSTextSelection.Granularity) -> NSRange? { span(storage, navigation.textSelection(for: granularity, enclosing: selection).textRanges.first) }
    check(grown(.character) == NSRange(location: 5, length: 1) && grown(.word) == NSRange(location: 5, length: 1), "QUIRK: a space is its own unit")
    check(grown(.paragraph) == NSRange(location: 0, length: 12) && grown(.line) == NSRange(location: 0, length: 12) && grown(.sentence) == NSRange(location: 0, length: 12), "larger units enclose the line")
    check(span(storage, navigation.textSelection(for: .word, enclosing: CGPoint(x: 30, y: 5), inContainerAt: manager.documentRange.location)?.textRanges.first) == NSRange(location: 0, length: 5),
          "the word under a point")
    check(at(storage, navigation.resolvedInsertionLocation(for: selection, writingDirection: .leftToRight)) == 5, "typing inserts at the selection")
    check(navigation.deletionRanges(for: selection, direction: .backward, destination: .character, allowsDecomposition: false).map { span(storage, $0) } == [NSRange(location: 4, length: 1)],
          "deleting back removes the character before")
    check(navigation.deletionRanges(for: selection, direction: .forward, destination: .word, allowsDecomposition: false).map { span(storage, $0) } == [NSRange(location: 5, length: 6)],
          "QUIRK: deleting a word forward reaches the next word's end")
    let clicked = navigation.textSelections(interactingAt: CGPoint(x: 30, y: 5), inContainerAt: manager.documentRange.location, anchors: [], modifiers: [], selecting: false, bounds: .zero)
    check(clicked.count == 1 && span(storage, clicked.first?.textRanges.first) == NSRange(location: 5, length: 0), "a click makes an insertion point at the nearest edge")
    let dragged = navigation.textSelections(interactingAt: CGPoint(x: 30, y: 20), inContainerAt: manager.documentRange.location, anchors: [selection], modifiers: [.extend], selecting: true, bounds: .zero)
    check(span(storage, dragged.first?.textRanges.first)?.location == 5 && (span(storage, dragged.first?.textRanges.first)?.length ?? 0) > 6, "extending grows from the anchor to the point")

    // List elements
    let list = NSTextList(markerFormat: .decimal, options: 0)
    let child = NSTextListElement(parent: nil, textList: list, contents: NSAttributedString(string: "child"), markerAttributes: nil, children: nil)
    let top = NSTextListElement(parent: nil, textList: list, contents: NSAttributedString(string: "item"), markerAttributes: [.foregroundColor: NSColor.red], children: [child])
    check(top.attributedString.string == "\t0\titem\n" && child.attributedString.string == "\t1\tchild\n", "QUIRK: a marker numbers an item by its place under its parent, 0 at the top")
    check(child.parent === top && top.childElements.count == 1 && top.textList === list && top.contents?.string == "item", "an item holds its children and list")
    check(top.attributedString.attribute(.foregroundColor, at: 1, effectiveRange: nil) as? NSColor == NSColor.red && top.attributedString.attribute(.foregroundColor, at: 4, effectiveRange: nil) == nil,
          "the marker attributes are on the marker only")
    check(NSTextListElement(contents: NSAttributedString(string: "x\n"), markerAttributes: nil, textList: list, children: nil).attributedString.string == "\t0\tx\n\n", "QUIRK: the line break is added even after one")
    let holder = NSTextListElement(children: [child], textList: list, nestingLevel: 0)
    check(holder?.contents == nil && holder?.attributedString.length == 0 && holder?.childElements.count == 1, "an item made from children has no contents")
    let nested = NSTextListElement(children: [top], textList: list, nestingLevel: 2)
    check(nested?.childElements.count == 1 && top.parent !== nested && top.parent?.parent?.parent === nested, "each nesting level adds an item between")

    // Attachment view providers
    let attachment = NSTextAttachment()
    let provider = NSTextAttachmentViewProvider(textAttachment: attachment, parentView: nil, textLayoutManager: manager, location: manager.documentRange.location)
    provider.loadView()
    check(provider.view == nil && !provider.tracksTextAttachmentViewBounds && provider.textAttachment === attachment && provider.textLayoutManager === manager, "a provider has no view of its own")
    check(provider.attachmentBounds(for: [:], location: provider.location, textContainer: nil, proposedLineFragment: .zero, position: .zero) == .zero, "untracked bounds are zero")
}

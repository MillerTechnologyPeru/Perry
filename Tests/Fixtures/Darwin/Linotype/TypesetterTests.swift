import AppKit
import Foundation

// The typesetter's view of a paragraph as it lays one out, its answers to
// the layout phase, and its access to glyphs through the layout manager.
// Values marked QUIRK were read from the system's AppKit (macOS 27.0.1)
// through its public API; the rest follow the documentation.

func runTypesetterTests() {
    let font = NSFontManager.shared.font(withFamily: "Helvetica", traits: [], weight: 5, size: 12)!
    let storage = NSTextStorage(string: "Hello\tworld wraps around\u{2028}x\nSecond\u{c}y\u{1}", attributes: [.font: font])
    let manager = NSLayoutManager()
    storage.addLayoutManager(manager)
    let container = NSTextContainer(size: NSSize(width: 60, height: 1000))
    manager.addTextContainer(container)

    // Before layout
    let typesetter = NSATSTypesetter()
    check(typesetter.attributedString == nil && typesetter.layoutManager == nil && typesetter.currentTextContainer == nil && typesetter.textContainers == nil
          && typesetter.currentParagraphStyle == nil, "a new typesetter lays nothing out")
    check(typesetter.paragraphGlyphRange == NSRange(location: 0, length: 0) && typesetter.paragraphSeparatorGlyphRange == NSRange(location: 0, length: 0)
          && typesetter.paragraphCharacterRange == NSRange(location: 0, length: 0), "a new typesetter has no paragraph")
    check(typesetter.substituteFont(for: font) === font, "fonts are not substituted")
    check(typesetter.textTab(forGlyphLocation: 30, writingDirection: .leftToRight, maxLocation: 1000) == nil, "with no paragraph there are no tab stops")

    // The layout phase
    typesetter.attributedString = storage
    check(typesetter.attributedString === storage, "the text is kept")
    check(typesetter.hyphenCharacter(forGlyphAt: 0) == 0x2010, "QUIRK: the hyphen is U+2010")
    check(typesetter.hyphenationFactor(forGlyphAt: 0) == 0, "the hyphenation factor is the typesetter's by default")
    typesetter.hyphenationFactor = 0.5
    check(typesetter.hyphenationFactor(forGlyphAt: 0) == 0.5, "a paragraph with no factor takes the typesetter's")
    check(typesetter.shouldBreakLine(byWordBeforeCharacterAt: 3) && typesetter.shouldBreakLine(byHyphenatingBeforeCharacterAt: 3), "lines may break by word and by hyphen")
    check((0..<storage.length).map { typesetter.actionForControlCharacter(at: $0).rawValue }
          == [1, 1, 1, 1, 1, 4, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 8, 1, 24, 1, 1, 1, 1, 1, 1, 40, 1, 1],
          "QUIRK: tabs and breaks have their actions, newlines and form feeds also break the line, and everything else takes no advance")

    // Laying out
    var next: UInt = 0
    typesetter.layoutGlyphs(in: manager, startingAtGlyphIndex: 0, maxNumberOfLineFragments: 2, nextGlyphIndex: &next)
    check(next == 25, "QUIRK: a whole paragraph is laid out, U+2028 ending it, whatever the number of lines")
    check(typesetter.layoutManager === manager && typesetter.currentTextContainer === container && typesetter.attributedString === storage
          && typesetter.textContainers?.count == 1, "layout takes up the layout manager, its text and its container")
    check(typesetter.paragraphGlyphRange == NSRange(location: 0, length: 24) && typesetter.paragraphSeparatorGlyphRange == NSRange(location: 24, length: 1)
          && typesetter.paragraphCharacterRange == NSRange(location: 0, length: 24) && typesetter.paragraphSeparatorCharacterRange == NSRange(location: 24, length: 1),
          "the paragraph and its separator are reported")
    check(typesetter.currentParagraphStyle?.tabStops.count == 12, "the paragraph's style is the default one")
    check(typesetter.textTab(forGlyphLocation: 30, writingDirection: .leftToRight, maxLocation: 1000)?.location == 56
          && typesetter.textTab(forGlyphLocation: 30, writingDirection: .rightToLeft, maxLocation: 1000)?.location == 56
          && typesetter.textTab(forGlyphLocation: 56, writingDirection: .leftToRight, maxLocation: 1000)?.location == 84,
          "QUIRK: the next tab stop is found whatever the direction")
    check(typesetter.textTab(forGlyphLocation: 30, writingDirection: .leftToRight, maxLocation: 40) == nil
          && typesetter.textTab(forGlyphLocation: 400, writingDirection: .leftToRight, maxLocation: 1000) == nil, "no tab stop past the maximum or the last stop")
    let second = NSATSTypesetter()
    second.layoutGlyphs(in: manager, startingAtGlyphIndex: 25, maxNumberOfLineFragments: 1, nextGlyphIndex: &next)
    check(next == 27 && second.paragraphGlyphRange == NSRange(location: 25, length: 1) && second.paragraphSeparatorGlyphRange == NSRange(location: 26, length: 1),
          "layout may start inside the text")
    second.layoutGlyphs(in: manager, startingAtGlyphIndex: 27, maxNumberOfLineFragments: 5, nextGlyphIndex: &next)
    check(next == 34 && second.paragraphGlyphRange == NSRange(location: 27, length: 6) && second.paragraphSeparatorGlyphRange == NSRange(location: 33, length: 1),
          "QUIRK: a form feed ends a paragraph")
    check(second.attributesForExtraLineFragment[.font] != nil, "the extra line has a font")
    check(second.layoutCharacters(in: NSRange(location: 3, length: 4), for: manager, maximumNumberOfLineFragments: 10) == NSRange(location: 3, length: 22),
          "QUIRK: laying out characters runs from the start given to the end of its paragraph")
    check(second.layoutCharacters(in: NSRange(location: 0, length: storage.length), for: manager, maximumNumberOfLineFragments: 1) == NSRange(location: 0, length: 25),
          "one line's worth of layout is the first paragraph")

    // Measures
    check(typesetter.baselineOffset(in: manager, glyphIndex: 0) == 3, "QUIRK: the baseline offset is measured up from the bottom of the line")
    check(typesetter.lineSpacing(afterGlyphAt: 0, withProposedLineFragmentRect: .zero) == 0 && typesetter.paragraphSpacing(beforeGlyphAt: 0, withProposedLineFragmentRect: .zero) == 0
          && typesetter.paragraphSpacing(afterGlyphAt: 0, withProposedLineFragmentRect: .zero) == 0, "the default paragraph style adds no spacing")
    check(typesetter.boundingBox(forControlGlyphAt: 5, for: container, proposedLineFragment: NSRect(x: 0, y: 0, width: 60, height: 14),
                                 glyphPosition: NSPoint(x: 30, y: 11), characterIndex: 5) == .zero, "a control glyph takes no space")
    var packed: [UInt8] = [0, 1, 2]
    check(NSTypesetter.printingAdjustment(in: manager, forNominallySpacedGlyphRange: NSRange(location: 0, length: 3), packedGlyphs: &packed, count: 3) == .zero,
          "printing changes no spacing")
    var actual = NSRange()
    check(typesetter.characterRange(forGlyphRange: NSRange(location: 0, length: 3), actualGlyphRange: &actual) == NSRange(location: 0, length: 3)
          && actual == NSRange(location: 0, length: 3) && typesetter.glyphRange(forCharacterRange: NSRange(location: 1, length: 2), actualCharacterRange: nil) == NSRange(location: 1, length: 2),
          "glyphs and characters map through the layout manager")
    var line = NSRect.zero, used = NSRect.zero, remaining = NSRect.zero
    typesetter.getLineFragmentRect(&line, usedRect: &used, forParagraphSeparatorGlyphRange: NSRange(location: 34, length: 1), atProposedOrigin: NSPoint(x: 0, y: 100))
    check(line == NSRect(x: 0, y: 100, width: 60, height: 14) && used == NSRect(x: 0, y: 100, width: 10, height: 14),
          "QUIRK: a separator's line spans the container and uses the padding")
    typesetter.getLineFragmentRect(&line, usedRect: &used, remaining: &remaining, forStartingGlyphAt: 0, proposedRect: NSRect(x: 0, y: 50, width: 1000, height: 14),
                                   lineSpacing: 2, paragraphSpacingBefore: 3, paragraphSpacingAfter: 4)
    check(line == NSRect(x: 0, y: 50, width: 60, height: 23) && used == NSRect(x: 0, y: 53, width: 60, height: 16) && remaining == .zero,
          "QUIRK: a line is cut to the container and grows by its spacing, the used part after the space before")
    typesetter.setParagraphGlyphRange(NSRange(location: 6, length: 20), separatorGlyphRange: NSRange(location: 26, length: 1))
    check(typesetter.paragraphGlyphRange == NSRange(location: 6, length: 20) && typesetter.paragraphSeparatorCharacterRange == NSRange(location: 26, length: 1),
          "a paragraph can be set")
    var origin = NSPoint.zero
    check(typesetter.layoutParagraph(at: &origin) == 27 && origin.y >= 28, "a paragraph is laid out in lines below the origin")
    check(NSTypesetter.sharedSystemTypesetter === NSATSTypesetter.shared, "the shared system typesetter is the concrete one")
}

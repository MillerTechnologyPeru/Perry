import AppKit
import Foundation

// The layout manager's glyphs, temporary attributes, recorded layout, text
// block rectangles and rulers, and ruler markers. Values marked QUIRK were
// read from the system's AppKit (macOS 27.0.1) through its public API; the
// rest follow the documentation.

/// A layout manager laying the text out in a container of the width.
private func laidOut(_ string: String, width: CGFloat = 120) -> (NSTextStorage, NSLayoutManager, NSTextContainer) {
    let font = NSFontManager.shared.font(withFamily: "Helvetica", traits: [], weight: 5, size: 12)!
    let storage = NSTextStorage(string: string, attributes: [.font: font])
    let manager = NSLayoutManager()
    storage.addLayoutManager(manager)
    let container = NSTextContainer(size: NSSize(width: width, height: 1000))
    manager.addTextContainer(container)
    manager.ensureLayout(for: container)
    return (storage, manager, container)
}

func runLayoutManagerGlyphTests() {
    let (storage, manager, container) = laidOut("Hello world\tx\nSecond line wraps around here ok")

    // Glyph properties
    check(manager.propertyForGlyph(at: 0).rawValue == 0, "a letter's glyph has no special property")
    check(manager.propertyForGlyph(at: 11) == .controlCharacter && manager.propertyForGlyph(at: 13) == .controlCharacter, "a tab and a line break are control glyphs")
    check(manager.propertyForGlyph(at: 5) == .elastic, "a space is elastic")
    var valid: ObjCBool = true
    _ = manager.cgGlyph(at: 1000, isValidIndex: &valid)
    check(!valid.boolValue, "a glyph past the end is not valid")
    _ = manager.cgGlyph(at: 0, isValidIndex: &valid)
    check(valid.boolValue && manager.cgGlyph(at: 0) != 0 && manager.glyph(at: 0) == NSGlyph(manager.cgGlyph(at: 0)), "a letter has the font's glyph")
    check(manager.notShownAttribute(forGlyphAt: 11) && manager.notShownAttribute(forGlyphAt: 13) && !manager.notShownAttribute(forGlyphAt: 0), "control glyphs are not shown")
    check(!manager.drawsOutsideLineFragment(forGlyphAt: 0), "glyphs stay in their line")
    check(manager.attachmentSize(forGlyphAt: 0) == NSSize(width: -1, height: -1), "QUIRK: a glyph that is no attachment has size (-1, -1)")
    check(manager.truncatedGlyphRange(inLineFragmentForGlyphAt: 0).location == NSNotFound, "no line is truncated")
    check(manager.range(ofNominallySpacedGlyphsContaining: 3) == NSRange(location: 0, length: 11), "QUIRK: a tab ends the nominally spaced run before it")

    var glyphs = [CGGlyph](repeating: 0, count: 5)
    var properties = [NSLayoutManager.GlyphProperty](repeating: [], count: 5)
    var characters = [Int](repeating: 0, count: 5)
    let copied = glyphs.withUnsafeMutableBufferPointer { g in properties.withUnsafeMutableBufferPointer { p in characters.withUnsafeMutableBufferPointer { c in
        c.baseAddress!.withMemoryRebound(to: UInt.self, capacity: 5) { manager.getGlyphs(in: NSRange(location: 3, length: 5), glyphs: g.baseAddress, properties: p.baseAddress, characterIndexes: $0, bidiLevels: nil) }
    } } }
    check(copied == 5 && characters == [3, 4, 5, 6, 7] && properties[2] == .elastic, "glyphs are copied with their properties and characters")

    // Points and lines
    let fraction = manager.fractionOfDistanceThroughGlyph(for: NSPoint(x: 10, y: 5), in: container)
    check(fraction > 0.4 && fraction < 0.7, "a point is part way through its glyph")
    var positions = [CGFloat](repeating: 0, count: 40)
    var indexes = [Int](repeating: 0, count: 40)
    let count = positions.withUnsafeMutableBufferPointer { p in indexes.withUnsafeMutableBufferPointer { i in
        i.baseAddress!.withMemoryRebound(to: UInt.self, capacity: 40) {
            manager.getLineFragmentInsertionPoints(forCharacterAt: 0, alternatePositions: false, inDisplayOrder: false, positions: p.baseAddress, characterIndexes: $0)
        }
    } }
    check(count == 14 && positions[0] == 5 && Array(indexes[0..<14]) == Array(0..<14) && positions[13] > positions[12], "a line's insertion points run from its start to before its break")
    var lines: [(NSRect, NSRect, NSRange)] = []
    manager.enumerateLineFragments(forGlyphRange: NSRange(location: 0, length: storage.length)) { rect, used, _, range, _ in lines.append((rect, used, range)) }
    check(lines.count >= 2 && lines[0].0 == NSRect(x: 0, y: 0, width: 120, height: 14) && lines[0].2 == NSRange(location: 0, length: 14), "line fragments are enumerated")
    var rects: [NSRect] = []
    manager.enumerateEnclosingRects(forGlyphRange: NSRange(location: 3, length: 15), withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0), in: container) { rect, _ in rects.append(rect) }
    check(rects.count == 2 && rects[0].minY == 0 && rects[0].maxX == 115 && rects[1].minX == 5 && rects[1].minY == 14, "QUIRK: a selection runs to the container's edge less the padding on all but its last line")
    var rectCount: UInt = 0
    let array = manager.rectArray(forGlyphRange: NSRange(location: 3, length: 15), withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0), in: container, rectCount: &rectCount)
    check(rectCount == 2 && array?[1] == rects[1], "the rectangle array matches the enclosing rectangles")

    // Temporary attributes
    check(manager.temporaryAttributes(atCharacterIndex: 0, effectiveRange: nil).isEmpty, "no temporary attributes to begin with")
    manager.addTemporaryAttribute(.backgroundColor, value: NSColor.yellow, forCharacterRange: NSRange(location: 2, length: 3))
    var effective = NSRange()
    check(manager.temporaryAttribute(.backgroundColor, atCharacterIndex: 3, effectiveRange: &effective) as? NSColor == NSColor.yellow && effective == NSRange(location: 2, length: 3),
          "a temporary attribute covers its range")
    check(manager.temporaryAttribute(.backgroundColor, atCharacterIndex: 0, effectiveRange: &effective) == nil && effective == NSRange(location: 0, length: 2), "and nothing before it")
    storage.replaceCharacters(in: NSRange(location: 0, length: 1), with: "HH")
    _ = manager.temporaryAttribute(.backgroundColor, atCharacterIndex: 4, effectiveRange: &effective)
    check(effective == NSRange(location: 3, length: 3), "temporary attributes move with edits")
    manager.removeTemporaryAttribute(.backgroundColor, forCharacterRange: NSRange(location: 0, length: storage.length))
    check(manager.temporaryAttributes(atCharacterIndex: 4, longestEffectiveRange: nil, in: NSRange(location: 0, length: storage.length)).isEmpty, "removing clears them")
    manager.setTemporaryAttributes([.foregroundColor: NSColor.red], forCharacterRange: NSRange(location: 1, length: 1))
    check(manager.temporaryAttributes(atCharacterIndex: 1, effectiveRange: nil).count == 1, "attributes can be set outright")

    // Changing glyphs
    let before = manager.numberOfGlyphs
    manager.insertGlyph(99, atGlyphIndex: 1, characterIndex: 1)
    check(manager.numberOfGlyphs == before + 1 && manager.glyph(at: 1) == 99, "an inserted glyph is in the list")
    check(manager.characterIndexForGlyph(at: 2) == 1 && manager.glyphIndexForCharacter(at: 2) == 3, "glyphs after it map to characters one place back")
    manager.replaceGlyph(at: 1, withGlyph: 98)
    check(manager.glyph(at: 1) == 98, "a glyph can be replaced")
    manager.deleteGlyphs(in: NSRange(location: 1, length: 1))
    check(manager.numberOfGlyphs == before, "a glyph can be deleted")
    manager.setIntAttribute(1, value: 5, forGlyphAt: 0)
    check(manager.intAttribute(1, forGlyphAt: 0) == 1, "QUIRK: an int attribute reads back as 1")
    manager.setNotShownAttribute(true, forGlyphAt: 0)
    manager.setDrawsOutsideLineFragment(true, forGlyphAt: 0)
    check(manager.notShownAttribute(forGlyphAt: 0) && manager.drawsOutsideLineFragment(forGlyphAt: 0), "glyph flags are kept")
    storage.replaceCharacters(in: NSRange(location: 0, length: 0), with: "A")
    check(manager.numberOfGlyphs == UInt(storage.length) && !manager.notShownAttribute(forGlyphAt: 0), "an edit makes the glyphs again")

    // Recorded layout and text blocks
    let block = NSTextBlock()
    check(manager.layoutRect(for: block, glyphRange: NSRange(location: 0, length: 3)) == .zero, "a block has no rectangle until one is set")
    manager.setLayoutRect(NSRect(x: 1, y: 2, width: 3, height: 4), for: block, glyphRange: NSRange(location: 0, length: 3))
    manager.setBoundsRect(NSRect(x: 0, y: 0, width: 9, height: 9), for: block, glyphRange: NSRange(location: 0, length: 3))
    check(manager.layoutRect(for: block, glyphRange: NSRange(location: 0, length: 3)) == NSRect(x: 1, y: 2, width: 3, height: 4)
          && manager.boundsRect(for: block, glyphRange: NSRange(location: 0, length: 3)).width == 9, "block rectangles are kept")
    var blockRange = NSRange()
    check(manager.layoutRect(for: block, at: 1, effectiveRange: &blockRange).height == 4 && blockRange == NSRange(location: 0, length: 3), "a block is found by a glyph in it")

    // Rulers
    let view = NSTextView(frame: NSRect(x: 0, y: 0, width: 100, height: 100))
    let ruler = NSRulerView(scrollView: nil, orientation: .horizontalRuler)
    let style = NSMutableParagraphStyle()
    style.headIndent = 10
    let markers = view.layoutManager!.rulerMarkers(for: view, paragraphStyle: style, ruler: ruler)
    check(markers.count == 3 + style.tabStops.count, "QUIRK: three indent markers and one for each tab stop")
    check(markers[0].markerLocation == 15 && markers[2].markerLocation == 5 && markers[0].representedObject as? String == "NSHeadIndentRulerMarkerTag", "the indents are placed past the padding")
    check(!markers[0].isRemovable && markers.last?.isRemovable == true, "tab stops can be removed, indents cannot")
    check(view.layoutManager!.rulerAccessoryView(for: view, paragraphStyle: style, ruler: ruler, enabled: true) is NSBox, "the accessory view is a box")
    check(!view.layoutManager!.layoutManagerOwnsFirstResponder(in: NSWindow()), "a window with no text view first is not the layout manager's")

    // Settings
    check(!manager.limitsLayoutForSuspiciousContents, "suspicious text does not limit layout by default")
    manager.limitsLayoutForSuspiciousContents = true
    check(manager.limitsLayoutForSuspiciousContents, "the setting is kept")

    // Ruler markers
    let image = NSImage(size: NSSize(width: 8, height: 8))
    let marker = NSRulerMarker(rulerView: ruler, markerLocation: 10, image: image, imageOrigin: NSPoint(x: 4, y: 0))
    check(marker.ruler === ruler && marker.markerLocation == 10 && marker.isMovable && !marker.isRemovable && !marker.isDragging && marker.representedObject == nil,
          "a marker starts movable and not removable")
    check(marker.thicknessRequiredInRuler == 8 && marker.imageRectInRuler.size == NSSize(width: 8, height: 8) && marker.imageRectInRuler.minX == 6,
          "a horizontal marker's image stands at its location")
    let verticalRuler = NSRulerView(scrollView: nil, orientation: .verticalRuler)
    let vertical = NSRulerMarker(rulerView: verticalRuler, markerLocation: 10, image: image, imageOrigin: NSPoint(x: 4, y: 0))
    check(vertical.thicknessRequiredInRuler == 4 && vertical.imageRectInRuler.minY == 10, "a vertical marker's image is turned")
    withExtendedLifetime(verticalRuler) {}
    let copy = marker.copy() as? NSRulerMarker
    check(copy !== marker && copy?.markerLocation == 10, "a copy is a new marker")
}

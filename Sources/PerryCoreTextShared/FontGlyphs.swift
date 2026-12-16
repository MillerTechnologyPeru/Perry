import CPerryGeometry
import PerryObjCInterop

// Core Text's glyphs: which a font has for characters and names, how far
// each moves the pen, what each covers, and drawing them.

extension Bounds {
    static let zero = CGRect(origin: CGPoint(x: 0, y: 0), size: CGSize(width: 0, height: 0))

    static func scaled(_ box: CGRect, _ scale: Double) -> CGRect {
        let scale = CGFloat(scale)
        return CGRect(origin: CGPoint(x: box.origin.x * scale, y: box.origin.y * scale),
                      size: CGSize(width: box.size.width * scale, height: box.size.height * scale))
    }

    /// What some boxes cover together; those of nothing cover nothing.
    static func union(_ boxes: [CGRect]) -> CGRect {
        boxes.filter { $0.size.width > 0 && $0.size.height > 0 }.reduce(nil) { union($0, $1) } ?? zero
    }
}

extension ProviderFont {
    /// In points, as wide as its matrix makes them.
    func advances(_ glyphs: UnsafeBufferPointer<UInt16>) -> [Double] {
        var units = [Int32](repeating: 0, count: glyphs.count)
        guard let cgFont, Graphics.glyphAdvances?(cgFont, glyphs.baseAddress, glyphs.count, &units) == true else {
            return [Double](repeating: 0, count: glyphs.count)
        }
        let scale = scale * Double(matrix.a)
        return units.map { Double($0) * scale }
    }

    /// Each glyph's box from its origin: for vertical text, from where it
    /// is in a line turned to run along the x axis.
    func boxes(_ glyphs: UnsafeBufferPointer<UInt16>, isVertical: Bool) -> [CGRect] {
        var boxes = [CGRect](repeating: Bounds.zero, count: glyphs.count)
        guard let cgFont, Graphics.glyphBBoxes?(cgFont, glyphs.baseAddress, glyphs.count, &boxes) == true else {
            return [CGRect](repeating: Bounds.zero, count: glyphs.count)
        }
        let scale = scale
        guard isVertical, let vertical = tables?.vertical(glyphs) else { return boxes.map { matrix.applied(to: Bounds.scaled($0, scale)) } }
        return zip(boxes, vertical).map { box, vertical in
            let x = box.origin.x + CGFloat(vertical.origin.x), y = box.origin.y + CGFloat(vertical.origin.y)
            let turned = CGRect(origin: CGPoint(x: -(y + box.size.height), y: x), size: CGSize(width: box.size.height, height: box.size.width))
            return matrix.applied(to: Bounds.scaled(turned, scale))
        }
    }

    /// The glyph of a name in the face's post or CFF table, else of the
    /// character a name such as "uni0041", "u1F600" or "A" is.
    func glyph(named name: String) -> UInt16 {
        guard let cgFont else { return 0 }
        let string = name.objCOwnedReturnValue()
        defer { ObjCRuntime.release(string) }
        if let glyph = Graphics.glyphWithName?(cgFont, string), glyph != 0 { return glyph }
        var scalar: UInt32?
        if name.hasPrefix("uni"), name.utf8.count == 7 {
            scalar = UInt32(name.dropFirst(3), radix: 16)
        } else if name.hasPrefix("u"), (5 ... 7).contains(name.utf8.count) {
            scalar = UInt32(name.dropFirst(), radix: 16)
        } else if name.unicodeScalars.count == 1 {
            scalar = name.unicodeScalars.first?.value
        }
        return scalar.flatMap { Graphics.glyphForCharacter?(cgFont, $0) } ?? 0
    }
}

/// The glyph a name gives in a font, for CTGlyphInfoCreateWithGlyphName.
public func glyph(named name: String, in font: ObjectRef?) -> UInt16 { ProviderFont(font)?.glyph(named: name) ?? 0 }

// MARK: - Glyphs

@c(_CTFontGetGlyphCount)
public func CTFontGetGlyphCount(_ font: ObjectRef?) -> Int { ProviderFont(font)?.cgFont.flatMap { Graphics.glyphCount?($0) } ?? 0 }

/// Each UTF-16 unit's glyph; a surrogate pair's is at its first unit, with
/// 0 at its second. False if any character has none.
@c(_CTFontGetGlyphsForCharacters)
public func CTFontGetGlyphsForCharacters(_ font: ObjectRef?, _ characters: UnsafePointer<UInt16>?, _ glyphs: UnsafeMutablePointer<UInt16>?,
                                         _ count: Int) -> Bool {
    guard let characters, let glyphs, count > 0 else { return false }
    guard let cgFont = ProviderFont(font)?.cgFont, let lookup = Graphics.glyphForCharacter else {
        glyphs.update(repeating: 0, count: count)
        return false
    }
    var all = true, index = 0
    while index < count {
        var scalar = UInt32(characters[index])
        let isPair = UTF16.isLeadSurrogate(characters[index]) && index + 1 < count && UTF16.isTrailSurrogate(characters[index + 1])
        if isPair { scalar = 0x10000 + ((scalar - 0xD800) << 10) + (UInt32(characters[index + 1]) - 0xDC00) }
        glyphs[index] = lookup(cgFont, scalar)
        if glyphs[index] == 0 { all = false }
        if isPair { glyphs[index + 1] = 0 }
        index += isPair ? 2 : 1
    }
    return all
}

@c(_CTFontGetGlyphWithName)
public func CTFontGetGlyphWithName(_ font: ObjectRef?, _ name: ObjectRef?) -> UInt16 {
    name.map { glyph(named: String(objCArgument: $0), in: font) } ?? 0
}

@c(_CTFontCopyNameForGlyph)
public func CTFontCopyNameForGlyph(_ font: ObjectRef?, _ glyph: UInt16) -> ObjectRef? {
    guard Int(glyph) < CTFontGetGlyphCount(font) else { return nil }
    return ProviderFont(font)?.cgFont.flatMap { Graphics.copyGlyphName?($0, glyph) }
}

/// The glyphs' advances, those of vertical text for that orientation (2);
/// their sum.
@DarwinC("_CTFontGetAdvancesForGlyphs")
public func CTFontGetAdvancesForGlyphs(_ font: ObjectRef?, _ orientation: UInt32, _ glyphs: UnsafePointer<UInt16>?,
                                       _ advances: UnsafeMutablePointer<CGSize>?, _ count: Int) -> Double {
    guard let first = glyphs, count > 0, let font = ProviderFont(font) else { return 0 }
    let glyphs = UnsafeBufferPointer(start: first, count: count)
    let scale = font.scale
    let widths = orientation == 2 ? font.tables?.vertical(glyphs).map { $0.advance * scale } ?? [] : font.advances(glyphs)
    if let advances { for (index, width) in widths.enumerated() { advances[index] = CGSize(width: CGFloat(width), height: 0) } }
    return widths.reduce(0, +)
}

/// How far each glyph's horizontal origin is from its vertical one.
@c(_CTFontGetVerticalTranslationsForGlyphs)
public func CTFontGetVerticalTranslationsForGlyphs(_ font: ObjectRef?, _ glyphs: UnsafePointer<UInt16>?, _ translations: UnsafeMutablePointer<CGSize>?,
                                                   _ count: Int) {
    guard let glyphs, let translations, count > 0, let font = ProviderFont(font) else { return }
    let scale = font.scale
    for (index, glyph) in (font.tables?.vertical(UnsafeBufferPointer(start: glyphs, count: count)) ?? []).enumerated() {
        translations[index] = CGSize(width: CGFloat(glyph.origin.x * scale), height: CGFloat(glyph.origin.y * scale))
    }
}

/// For CTFontGetBoundingRectsForGlyphs: each glyph's rectangle, and their
/// union.
public func glyphBounds(_ font: ObjectRef?, _ orientation: UInt32, _ glyphs: UnsafePointer<UInt16>?, _ rects: UnsafeMutablePointer<CGRect>?,
                        _ count: Int) -> CGRect {
    guard let glyphs, count > 0, let font = ProviderFont(font) else { return Bounds.zero }
    let boxes = font.boxes(UnsafeBufferPointer(start: glyphs, count: count), isVertical: orientation == 2)
    rects?.update(from: boxes, count: count)
    return Bounds.union(boxes)
}

/// For CTFontGetOpticalBoundsForGlyphs: fonts without an opbd table have
/// each glyph's advance, as tall as its font.
public func opticalBounds(_ font: ObjectRef?, _ glyphs: UnsafePointer<UInt16>?, _ rects: UnsafeMutablePointer<CGRect>?, _ count: Int) -> CGRect {
    guard let glyphs, count > 0, let font = ProviderFont(font) else { return Bounds.zero }
    let metrics = font.metrics
    let boxes = font.advances(UnsafeBufferPointer(start: glyphs, count: count)).map { width in
        CGRect(origin: CGPoint(x: 0, y: CGFloat(-metrics.descent)), size: CGSize(width: CGFloat(width), height: CGFloat(metrics.ascent + metrics.descent)))
    }
    rects?.update(from: boxes, count: count)
    return Bounds.union(boxes)
}

/// Where a caret goes within a ligature, from GDEF; how many there are.
@DarwinC("_CTFontGetLigatureCaretPositions")
public func CTFontGetLigatureCaretPositions(_ font: ObjectRef?, _ glyph: UInt16, _ positions: UnsafeMutablePointer<CGFloat>?, _ count: Int) -> Int {
    guard let font = ProviderFont(font), let carets = font.tables?.ligatureCarets(glyph) else { return 0 }
    if let positions {
        for (index, caret) in carets.prefix(max(count, 0)).enumerated() { positions[index] = CGFloat(caret * font.scale) * font.matrix.a }
    }
    return carets.count
}

@c(_CTFontCreatePathForGlyph)
public func CTFontCreatePathForGlyph(_ font: ObjectRef?, _ glyph: UInt16, _ transform: UnsafePointer<CGAffineTransform>?) -> ObjectRef? {
    guard let font = ProviderFont(font), let cgFont = font.cgFont else { return nil }
    guard var matrix = font.settings.matrix else { return Graphics.pathForGlyph?(cgFont, glyph, CGFloat(font.scale), transform) }
    if let transform { matrix = matrix.then(transform.pointee) }
    return Graphics.pathForGlyph?(cgFont, glyph, CGFloat(font.scale), &matrix)
}

// MARK: - Drawing

enum GlyphDrawing {
    /// Draws glyphs at positions in text space, each through a font's own
    /// matrix, leaving the context's font and size the font's, as Core Text
    /// does. Glyph 0xFFFF (kCGFontIndexInvalid) draws nothing.
    static func draw(_ cgFont: UnsafeMutableRawPointer, size: Double, matrix: CGAffineTransform?, _ glyphs: [UInt16], _ positions: [CGPoint],
                     in context: UnsafeMutableRawPointer) {
        guard !glyphs.isEmpty, let showGlyphs = Graphics.showGlyphs else { return }
        Graphics.setFont?(context, cgFont)
        Graphics.setFontSize?(context, CGFloat(size))
        guard let matrix, !matrix.isPlain else { return showGlyphs(context, glyphs, positions, glyphs.count) }
        var shape = matrix
        (shape.tx, shape.ty) = (0, 0)
        guard let inverse = shape.inverse, let text = Graphics.getTextMatrix?(context) else { return }
        // Positions go through the context's matrix, but not the font's.
        Graphics.setTextMatrix?(context, shape.then(text))
        showGlyphs(context, glyphs, positions.map { inverse.applied(to: CGPoint(x: $0.x + matrix.tx, y: $0.y + matrix.ty)) }, glyphs.count)
        Graphics.setTextMatrix?(context, text)
    }
}

/// Draws the font's glyphs at their positions, as
/// CGContextShowGlyphsAtPositions places them, in the context's fill
/// color; the context keeps the font and its size, as on Darwin.
@c(_CTFontDrawGlyphs)
public func CTFontDrawGlyphs(_ font: ObjectRef?, _ glyphs: UnsafePointer<UInt16>?, _ positions: UnsafePointer<CGPoint>?, _ count: Int,
                             _ context: ObjectRef?) {
    guard let font = ProviderFont(font), let cgFont = font.cgFont, let glyphs, let positions, let context, count > 0 else { return }
    let shown = (0 ..< count).filter { glyphs[$0] != 0xFFFF }
    GlyphDrawing.draw(cgFont, size: font.about.drawingSize, matrix: font.settings.matrix, shown.map { glyphs[$0] }, shown.map { positions[$0] }, in: context)
}

// Adaptive image glyphs are pictures an attributed string's provider makes,
// which nothing here draws: the bounds in the providers are empty.

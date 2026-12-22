import AppKit
import CoreText

// Font matrices, glyph metrics in bulk, and the user's chosen fonts. The
// expected values were read from the system's fonts on macOS 27.0.1; glyph
// metrics are compared with CoreText's for the same face.

/// Helvetica at the size, through the font manager.
private func helvetica(_ size: CGFloat) -> NSFont {
    NSFontManager.shared.font(withFamily: "Helvetica", traits: [], weight: 5, size: size)!
}

/// Whether the application's own defaults hold the key.
private func ownDefaultsHold(_ key: String) -> Bool {
    let domain = Bundle.main.bundleIdentifier ?? ProcessInfo.processInfo.processName
    return UserDefaults.standard.persistentDomain(forName: domain)?[key] != nil
}

private func matrixNumbers(_ font: NSFont) -> [CGFloat] { Array(UnsafeBufferPointer(start: font.matrix, count: 6)) }

private func runFontMatrixTests() {
    let plain = helvetica(12)
    check(matrixNumbers(plain) == [12, 0, 0, 12, 0, 0], "a font's matrix has its size on the diagonal")
    check((plain.textTransform as AffineTransform) == AffineTransform(), "a font made at a size has the identity transform")

    var scale: [CGFloat] = [24, 0, 0, 24, 0, 0]
    let scaled = NSFont(name: "Helvetica", matrix: &scale)
    check(scaled?.pointSize == 24 && scaled == helvetica(24), "a matrix that only scales gives the font at that size")
    check(scaled.map { ($0.textTransform as AffineTransform) == AffineTransform() } == true, "and the identity transform")

    var skew: [CGFloat] = [12, 0, 3, 12, 0, 0]
    let skewed = NSFont(name: "Helvetica", matrix: &skew)
    check(skewed?.pointSize == 12 && skewed.map(matrixNumbers) == skew, "a slanted matrix is kept")
    check(skewed.map { ($0.textTransform as AffineTransform) == AffineTransform(m11: 12, m12: 0, m21: 3, m22: 12, tX: 0, tY: 0) } == true,
          "the transform is the matrix the font was made with")

    var narrow: [CGFloat] = [10, 0, 0, 20, 0, 0]
    let narrowed = NSFont(name: "Helvetica", matrix: &narrow)
    let wide = helvetica(20)
    let glyphA = CGGlyph(plain.glyph(withName: "A"))
    check(narrowed?.pointSize == 20, "the size of a font with a matrix is its vertical scale")
    check(narrowed.map { abs($0.advancement(forCGGlyph: glyphA).width - wide.advancement(forCGGlyph: glyphA).width / 2) < 0.001 } == true,
          "a matrix narrower than tall narrows the glyphs")
    check(NSFont(name: "NoSuchFontXYZ", matrix: &scale) == nil, "an unknown name gives no font")
}

private func runFontGlyphTests() {
    let font = helvetica(12)
    let face = CTFontCreateWithName("Helvetica" as CFString, 12, nil)
    check(Int(font.numberOfGlyphs) == CTFontGetGlyphCount(face), "the glyph count is the face's")
    check(font.mostCompatibleStringEncoding == String.Encoding.macOSRoman.rawValue, "Helvetica matches Mac Roman")

    let glyph = font.glyph(withName: "A")
    check(glyph == NSGlyph(CTFontGetGlyphWithName(face, "A" as CFString)) && glyph != 0, "a glyph is found by name")
    check(font.glyph(withName: "nosuchglyph") == 0, "an unknown name gives glyph 0")

    var indexes: [CGGlyph] = [CGGlyph(glyph), CGGlyph(glyph + 1)]
    var expectedRects = [CGRect](repeating: .zero, count: 2)
    var expectedAdvances = [CGSize](repeating: .zero, count: 2)
    CTFontGetBoundingRectsForGlyphs(face, .default, &indexes, &expectedRects, 2)
    CTFontGetAdvancesForGlyphs(face, .default, &indexes, &expectedAdvances, 2)
    check(font.boundingRect(forCGGlyph: indexes[0]) == expectedRects[0] && font.advancement(forCGGlyph: indexes[0]) == expectedAdvances[0],
          "one glyph's rectangle and advance are the face's")

    var rects = [NSRect](repeating: .zero, count: 2)
    var advances = [NSSize](repeating: .zero, count: 2)
    rects.withUnsafeMutableBufferPointer { font.getBoundingRects($0.baseAddress!, forCGGlyphs: indexes, count: 2) }
    advances.withUnsafeMutableBufferPointer { font.getAdvancements($0.baseAddress!, forCGGlyphs: indexes, count: 2) }
    check(rects == expectedRects && advances == expectedAdvances, "rectangles and advances come in bulk")

    let glyphs: [NSGlyph] = indexes.map { NSGlyph($0) }
    rects = [NSRect](repeating: .zero, count: 2)
    advances = [NSSize](repeating: .zero, count: 2)
    rects.withUnsafeMutableBufferPointer { font.getBoundingRects($0.baseAddress!, forGlyphs: glyphs, count: 2) }
    advances.withUnsafeMutableBufferPointer { font.getAdvancements($0.baseAddress!, forGlyphs: glyphs, count: 2) }
    check(rects == expectedRects && advances == expectedAdvances, "the older glyph numbers give the same")

    let packed: [UInt16] = indexes
    advances = [NSSize](repeating: .zero, count: 2)
    advances.withUnsafeMutableBufferPointer { buffer in packed.withUnsafeBytes { font.getAdvancements(buffer.baseAddress!, forPackedGlyphs: $0.baseAddress!, length: 4) } }
    check(advances == expectedAdvances, "packed glyphs are 16-bit numbers in the machine's order")

    check(!font.isVertical && !font.vertical.isVertical && font.vertical == font, "Helvetica's vertical font is itself")
    let bold = NSFont.systemFont(ofSize: 15, weight: .bold, width: .standard)
    check(bold.pointSize == 15 && bold.fontName == NSFont.systemFont(ofSize: 15, weight: .bold).fontName, "the standard width is the system font")
}

private func runUserFontTests() {
    NSFont.setUser(NSFont.userFixedPitchFont(ofSize: 9))
    check(NSFont.userFont(ofSize: 0)?.fontName == "Menlo-Regular" && NSFont.userFont(ofSize: 0)?.pointSize == 9, "the chosen font is the user font")
    check(NSFont.userFont(ofSize: 10)?.pointSize == 10, "at the size asked for")
    check(UserDefaults.standard.string(forKey: "NSFont") == "Menlo-Regular" && UserDefaults.standard.double(forKey: "NSFontSize") == 9,
          "the choice is kept in the defaults")
    NSFont.setUser(nil)
    check(NSFont.userFont(ofSize: 0)?.fontName == "Helvetica" && NSFont.userFont(ofSize: 0)?.pointSize == 12, "nil goes back to Helvetica")
    check(!ownDefaultsHold("NSFont") && !ownDefaultsHold("NSFontSize"), "and removes it from the defaults")

    NSFont.setUserFixedPitch(helvetica(11))
    check(NSFont.userFixedPitchFont(ofSize: 0)?.fontName == "Helvetica" && UserDefaults.standard.string(forKey: "NSFixedPitchFont") == "Helvetica",
          "the chosen fixed-width font is kept")
    NSFont.setUserFixedPitch(nil)
    check(NSFont.userFixedPitchFont(ofSize: 0)?.fontName == "Menlo-Regular", "nil goes back to Menlo")
}

func runFontMoreTests() {
    runFontMatrixTests()
    runFontGlyphTests()
    runUserFontTests()
}

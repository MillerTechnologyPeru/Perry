import CPerryGeometry
import PerryCoreTextShared
import PerryObjCInterop

// CoreText's fonts are PerryCoreTextShared's, over UIKitCoreTextHost's
// UIFonts; here are its functions that pass geometry by value.

// MARK: - Geometry

@DarwinC("_CTFontGetMatrix")
public func CTFontGetMatrix(_ font: UnsafeMutableRawPointer?) -> CGAffineTransform { fontMatrix(font) }

@DarwinC("_CTFontGetBoundingBox")
public func CTFontGetBoundingBox(_ font: UnsafeMutableRawPointer?) -> CGRect { fontBoundingBox(font) }

/// The glyphs' bounding rectangles from their origins; their union.
@DarwinC("_CTFontGetBoundingRectsForGlyphs")
public func CTFontGetBoundingRectsForGlyphs(_ font: UnsafeMutableRawPointer?, _ orientation: UInt32, _ glyphs: UnsafePointer<UInt16>?,
                                            _ rects: UnsafeMutablePointer<CGRect>?, _ count: Int) -> CGRect {
    glyphBounds(font, orientation, glyphs, rects, count)
}

@DarwinC("_CTFontGetOpticalBoundsForGlyphs")
public func CTFontGetOpticalBoundsForGlyphs(_ font: UnsafeMutableRawPointer?, _ glyphs: UnsafePointer<UInt16>?,
                                            _ rects: UnsafeMutablePointer<CGRect>?, _ count: Int, _ options: UInt) -> CGRect {
    opticalBounds(font, glyphs, rects, count)
}

/// The font (+1) to draw the range's characters in.
@DarwinC("_CTFontCreateForString")
public func CTFontCreateForString(_ font: UnsafeMutableRawPointer?, _ string: UnsafeMutableRawPointer?, _ range: PerryCFRange) -> UnsafeMutableRawPointer? {
    fontForString(font, string, location: range.location, length: range.length)
}

@DarwinC("_CTFontCreateForStringWithLanguage")
public func CTFontCreateForStringWithLanguage(_ font: UnsafeMutableRawPointer?, _ string: UnsafeMutableRawPointer?, _ range: PerryCFRange,
                                              _ language: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    fontForString(font, string, location: range.location, length: range.length)
}

/// Pictures in text (Genmoji) aren't drawn here, and take no room.
@DarwinC("_CTFontGetTypographicBoundsForAdaptiveImageProvider")
public func CTFontGetTypographicBoundsForAdaptiveImageProvider(_ font: UnsafeMutableRawPointer?, _ provider: UnsafeMutableRawPointer?) -> CGRect {
    CGRect(origin: CGPoint(x: 0, y: 0), size: CGSize(width: 0, height: 0))
}

@DarwinC("_CTFontDrawImageFromAdaptiveImageProviderAtPoint")
public func CTFontDrawImageFromAdaptiveImageProviderAtPoint(_ font: UnsafeMutableRawPointer?, _ provider: UnsafeMutableRawPointer?, _ point: CGPoint,
                                                            _ context: UnsafeMutableRawPointer?) {}

// MARK: - Lines

/// The line's typographic box: its width, from the descent to the ascent.
@DarwinC("_CTLineGetBoundsWithOptions")
public func CTLineGetBoundsWithOptions(_ line: UnsafeMutableRawPointer?, _ options: UInt) -> CGRect {
    if let engine = Typesetting.engineLine(line) { return engine.bounds(options: options) }
    var ascent: CGFloat = 0, descent: CGFloat = 0, leading: CGFloat = 0
    let width = CTLineGetTypographicBounds(line, &ascent, &descent, &leading)
    return CGRect(x: 0, y: -descent, width: CGFloat(width), height: ascent + descent)
}

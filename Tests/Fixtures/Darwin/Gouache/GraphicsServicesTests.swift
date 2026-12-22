import AppKit
import Foundation

// The bezel, dotted frame, highlight and pixel functions, the window server
// memory function, graphics contexts made from attributes, rendering intents
// and paths made from glyphs and Core Graphics paths. The values were read
// back from the system's own AppKit on macOS 27.0.1 with the same calls.

/// The grays of a 6 by 6 bitmap filled with middle gray and then drawn into,
/// row by row from the top, as two-digit hexadecimal numbers.
private func grays(flipped: Bool, _ draw: (NSRect) -> Void) -> String {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 6, pixelsHigh: 6, bitsPerSample: 8, samplesPerPixel: 1, hasAlpha: false,
                               isPlanar: false, colorSpaceName: .deviceWhite, bytesPerRow: 6, bitsPerPixel: 8)!
    let context = NSGraphicsContext(bitmapImageRep: rep)!
    let drawing = NSGraphicsContext(cgContext: context.cgContext, flipped: flipped)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = drawing
    if flipped {
        drawing.cgContext.translateBy(x: 0, y: 6)
        drawing.cgContext.scaleBy(x: 1, y: -1)
    }
    NSColor(deviceWhite: 0.5, alpha: 1).setFill()
    NSRect(x: 0, y: 0, width: 6, height: 6).fill()
    draw(NSRect(x: 0, y: 0, width: 6, height: 6))
    NSGraphicsContext.restoreGraphicsState()
    let bytes = rep.bitmapData!
    return (0..<36).map { String(format: "%02x", bytes[$0]) }.joined(separator: " ")
}

private typealias WindowServerMemory = @convention(c) (Int, UnsafeMutablePointer<Int>, UnsafeMutablePointer<Int>, UnsafeMutablePointer<Unmanaged<NSString>?>) -> Int
private typealias RectFunction = @convention(c) (NSRect) -> Void

private func function<T>(_ name: String, as type: T.Type) -> T? {
    guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), name) else { return nil }
    return unsafeBitCast(symbol, to: type)
}

func runGraphicsServicesTests() {
    let button = "19 19 19 19 19 00 19 19 19 19 00 00 19 19 aa aa 00 00 19 19 aa aa 00 00 19 00 00 00 00 00 00 00 00 00 00 00"
    let white = "55 55 55 55 55 55 55 55 55 55 55 ff 55 55 ff ff aa ff 55 55 ff ff aa ff 55 aa aa aa aa ff ff ff ff ff ff ff"
    let dark = "00 00 00 00 00 19 00 00 00 00 00 19 00 00 aa aa aa 19 00 00 aa aa aa 19 00 00 aa aa aa 19 19 19 19 19 19 19"
    let dotted = "80 80 80 80 80 80 80 ff 00 ff 00 80 80 00 80 80 ff 80 80 ff 80 80 00 80 80 00 ff 00 ff 80 80 80 80 80 80 80"
    let untouched = Array(repeating: "80", count: 36).joined(separator: " ")
    for flipped in [false, true] {
        check(grays(flipped: flipped) { NSDrawButton($0, $0) } == button, "the button bezel, flipped \(flipped)")
        check(grays(flipped: flipped) { NSDrawWhiteBezel($0, $0) } == white, "the white bezel, flipped \(flipped)")
        check(grays(flipped: flipped) { NSDrawDarkBezel($0, $0) } == dark, "the dark bezel, flipped \(flipped)")
        check(grays(flipped: flipped) { _ in NSColor.red.set(); NSDottedFrameRect(NSRect(x: 1, y: 1, width: 4, height: 4)) } == dotted,
              "the dotted frame, flipped \(flipped)")
        check(grays(flipped: flipped) { function("NSHighlightRect", as: RectFunction.self)?($0) } == untouched, "highlighting, flipped \(flipped)")
    }

    var pixel: NSColor?
    _ = grays(flipped: false) { _ in
        NSColor(deviceWhite: 1, alpha: 1).setFill()
        NSRect(x: 2, y: 3, width: 1, height: 1).fill()
        pixel = NSReadPixel(NSPoint(x: 2, y: 3))
    }
    check(pixel.map { abs($0.usingColorSpace(.deviceGray)!.whiteComponent - 1) < 0.01 } == true, "reading a pixel: \(String(describing: pixel))")

    var virtualMemory = 7, backingMemory = 7
    var dump: Unmanaged<NSString>?
    let answer = function("NSGetWindowServerMemory", as: WindowServerMemory.self)?(0, &virtualMemory, &backingMemory, &dump)
    check(answer == -1 && virtualMemory == 0 && backingMemory == 0 && dump?.takeUnretainedValue() == "", "the window server's memory")

    let pdf = NSMutableData()
    let pdfContext = NSGraphicsContext(attributes: [.destination: pdf, .representationFormat: NSGraphicsContext.RepresentationFormatName.pdf])
    check(pdfContext != nil && pdfContext?.isDrawingToScreen == false, "a PDF context from attributes")
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 2, pixelsHigh: 2, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                               isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let bitmapContext = NSGraphicsContext(attributes: [.destination: rep])
    check(bitmapContext != nil, "a bitmap context from attributes")
    check(bitmapContext?.colorRenderingIntent == .relativeColorimetric, "the intent starts relative colorimetric: \(String(describing: bitmapContext?.colorRenderingIntent.rawValue))")
    bitmapContext?.colorRenderingIntent = .perceptual
    check(bitmapContext?.colorRenderingIntent == .perceptual, "the intent is kept")

    let cgPath = CGMutablePath()
    cgPath.move(to: CGPoint(x: 1, y: 2))
    cgPath.addLine(to: CGPoint(x: 3, y: 4))
    let fromCG = NSBezierPath(cgPath: cgPath)
    check(fromCG.elementCount == 2 && fromCG.currentPoint == NSPoint(x: 3, y: 4), "a path from a Core Graphics path")
    let relative = NSBezierPath()
    relative.move(to: NSPoint(x: 10, y: 10))
    relative.relativeCurve(to: NSPoint(x: 4, y: 0), controlPoint: NSPoint(x: 2, y: 2))
    var points = [NSPoint](repeating: .zero, count: 3)
    let kind = relative.element(at: 1, associatedPoints: &points)
    check(kind == .quadraticCurveTo && points[0] == NSPoint(x: 12, y: 12) && points[1] == NSPoint(x: 14, y: 10),
          "a relative quadratic curve: \(kind.rawValue) \(points)")
    let font = NSFont.systemFont(ofSize: 12)
    var letter: UniChar = 0x41
    var glyph: CGGlyph = 0
    CTFontGetGlyphsForCharacters(CTFontCreateWithName(font.fontName as CFString, 12, nil), &letter, &glyph, 1)
    let glyphs = NSBezierPath()
    glyphs.move(to: .zero)
    glyphs.append(withCGGlyph: glyph, in: font)
    check(glyphs.elementCount > 2 && glyphs.currentPoint.x > 0, "a glyph's outline moves the point on")
}

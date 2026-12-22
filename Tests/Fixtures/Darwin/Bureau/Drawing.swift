import AppKit

// The drawing helpers of Gouache's DrawingTests.swift.

/// A zeroed device RGB bitmap, eight bits of RGBA.
func drawingBitmap(_ width: Int = 64, _ height: Int = 64) -> NSBitmapImageRep {
    NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4,
                     hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
}

/// A white bitmap after the body drew into it, in a flipped context if asked.
func drawingCanvas(flipped: Bool = false, _ body: () -> Void) -> NSBitmapImageRep {
    let bitmap = drawingBitmap()
    var context = NSGraphicsContext(bitmapImageRep: bitmap)!
    if flipped {
        context.cgContext.translateBy(x: 0, y: 64)
        context.cgContext.scaleBy(x: 1, y: -1)
        context = NSGraphicsContext(cgContext: context.cgContext, flipped: true)
    }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    NSColor.white.setFill()
    NSRect(x: 0, y: 0, width: 64, height: 64).fill()
    body()
    NSGraphicsContext.restoreGraphicsState()
    return bitmap
}

/// The pixel at the column and row, the first row being the top one.
func pixel(_ bitmap: NSBitmapImageRep, _ x: Int, _ y: Int) -> [Int] {
    let start = bitmap.bitmapData! + y * bitmap.bytesPerRow + x * 4
    return (0..<4).map { Int(start[$0]) }
}

/// Whether each channel is within the tolerance.
func pixel(_ bitmap: NSBitmapImageRep, _ x: Int, _ y: Int, is expected: [Int], within tolerance: Int = 2) -> Bool {
    zip(pixel(bitmap, x, y), expected).allSatisfy { abs($0 - $1) <= tolerance }
}

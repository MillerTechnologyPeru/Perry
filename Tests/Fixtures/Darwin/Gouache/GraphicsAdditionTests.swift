import AppKit
import Foundation

// Transforms, the tiled-rectangle function and the older context parts.
// The values were read back from the system's own AppKit on macOS 27.0.1
// with the same calls.

private func graphicsPixel(_ bitmap: NSBitmapImageRep, _ x: Int, _ y: Int) -> Int {
    Int(((bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB)?.redComponent ?? -1) * 255).rounded())
}

func runGraphicsAdditionTests() {
    let transform = NSAffineTransform()
    transform.translateX(by: 10, yBy: 20)
    let path = NSBezierPath(rect: NSRect(x: 0, y: 0, width: 5, height: 5))
    path.lineWidth = 3
    let moved = transform.transform(path)
    check(moved !== path && moved.bounds == NSRect(x: 10, y: 20, width: 5, height: 5) && moved.lineWidth == 3, "a path transformed: \(moved.bounds)")
    check(path.bounds.origin == .zero, "the original path stays")

    guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 20, pixelsHigh: 20, bitsPerSample: 8, samplesPerPixel: 4,
                                        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
          let context = NSGraphicsContext(bitmapImageRep: bitmap) else { return check(false, "a bitmap context") }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    let before = context.cgContext.ctm
    let shift = NSAffineTransform()
    shift.translateX(by: 5, yBy: 0)
    shift.concat()
    check(context.cgContext.ctm.tx == before.tx + 5, "concat adds the transform")
    let place = NSAffineTransform()
    place.translateX(by: 2, yBy: 3)
    place.set()
    check(context.cgContext.ctm.tx == 2 && context.cgContext.ctm.ty == 3, "set replaces the transform: \(context.cgContext.ctm)")
    NSAffineTransform().set()

    NSColor.black.setFill()
    NSRect(x: 0, y: 0, width: 20, height: 20).fill()
    let edges: [NSRectEdge] = [.minX, .maxY]
    let grays: [CGFloat] = [1, 0.5]
    let interior = NSDrawTiledRects(NSRect(x: 0, y: 0, width: 10, height: 10), NSRect(x: 0, y: 0, width: 20, height: 20), edges, grays, 2)
    check(interior == NSRect(x: 1, y: 0, width: 9, height: 9), "the interior is left: \(interior)")
    check(graphicsPixel(bitmap, 0, 15) == 255, "the left strip is white")
    check(graphicsPixel(bitmap, 5, 10) == 128 || graphicsPixel(bitmap, 5, 10) == 127, "the top strip is gray: \(graphicsPixel(bitmap, 5, 10))")
    check(graphicsPixel(bitmap, 5, 15) == 0, "the inside is untouched")

    check(context.graphicsPort == Unmanaged.passUnretained(context.cgContext).toOpaque(), "the port is the Core Graphics context")
    check(context.ciContext != nil, "a Core Image context")
    check(context.attributes?.isEmpty ?? true, "a bitmap context has no destination")
    NSGraphicsContext.restoreGraphicsState()
}

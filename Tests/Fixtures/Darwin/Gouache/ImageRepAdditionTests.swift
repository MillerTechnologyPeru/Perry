import AppKit
import CoreImage
import Foundation

// Core Image representations and more of a bitmap. Values were read back
// from the system's own AppKit on macOS 27.0.1 with the same calls.

private func imageRepAdditionPixel(_ bitmap: NSBitmapImageRep, _ x: Int, _ y: Int) -> [Int] {
    guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { return [] }
    return [color.redComponent, color.greenComponent, color.blueComponent, color.alphaComponent].map { Int(($0 * 255).rounded()) }
}

func runImageRepAdditionTests() {
    let blue = CIImage(color: CIColor(red: 0, green: 0, blue: 1)).cropped(to: CGRect(x: 0, y: 0, width: 6, height: 4))
    let rep = NSCIImageRep(ciImage: blue)
    check(rep.ciImage === blue, "the Core Image image is kept")
    check(rep.size == NSSize(width: 6, height: 4) && rep.pixelsWide == 6 && rep.pixelsHigh == 4, "sized to the extent: \(rep.size) \(rep.pixelsWide)x\(rep.pixelsHigh)")
    check(NSCIImageRep(ciImage: blue).ciImage === blue, "the factory keeps the image")

    guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 10, pixelsHigh: 10, bitsPerSample: 8, samplesPerPixel: 4,
                                        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
          let context = NSGraphicsContext(bitmapImageRep: bitmap) else { return check(false, "a bitmap context") }
    check(bitmap.colorSpace.colorSpaceModel == .rgb, "a device RGB bitmap's color space is RGB")
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    NSColor.white.setFill()
    NSRect(x: 0, y: 0, width: 10, height: 10).fill()
    check(rep.draw(in: NSRect(x: 0, y: 0, width: 6, height: 4)), "the Core Image representation draws")
    NSColor.red.setFill()
    NSRect(x: 8, y: 8, width: 2, height: 2).fill()
    let copied = NSBitmapImageRep(focusedViewRect: NSRect(x: 7, y: 7, width: 3, height: 3))
    NSGraphicsContext.restoreGraphicsState()
    let drawnBlue = imageRepAdditionPixel(bitmap, 2, 8)
    check(drawnBlue.count == 4 && drawnBlue[2] > 200 && drawnBlue[0] < 30, "the image is drawn: \(drawnBlue)")
    check(imageRepAdditionPixel(bitmap, 8, 2) == [255, 255, 255, 255], "outside it stays white")
    check(copied?.size == NSSize(width: 3, height: 3) && copied?.pixelsWide == 3, "the focused rectangle is copied: \(String(describing: copied?.size))")
    if let copied {
        check(imageRepAdditionPixel(copied, 2, 0) == [255, 0, 0, 255], "the copy has the red corner: \(imageRepAdditionPixel(copied, 2, 0))")
        check(imageRepAdditionPixel(copied, 0, 2) == [255, 255, 255, 255], "and the white: \(imageRepAdditionPixel(copied, 0, 2))")
    }
}

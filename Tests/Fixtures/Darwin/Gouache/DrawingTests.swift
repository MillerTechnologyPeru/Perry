import AppKit
import CoreGraphics
import Foundation

// Drawing into bitmaps and views. The pixel values and boxes written out here
// were read back from the system's own AppKit on macOS 27.0.1, drawing the
// same scenes into device RGB bitmaps with the same calls.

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

/// The box, as left, top, right and bottom, of the pixels that are not white.
private func inked(_ bitmap: NSBitmapImageRep) -> [Int] {
    var box = [Int.max, Int.max, -1, -1]
    for y in 0..<bitmap.pixelsHigh {
        for x in 0..<bitmap.pixelsWide where pixel(bitmap, x, y) != [255, 255, 255, 255] {
            box = [min(box[0], x), min(box[1], y), max(box[2], x), max(box[3], y)]
        }
    }
    return box
}

private func near(_ box: [Int], _ expected: [Int], _ tolerance: Int = 1) -> Bool {
    zip(box, expected).allSatisfy { abs($0 - $1) <= tolerance }
}

private let white = [255, 255, 255, 255], black = [0, 0, 0, 255], red = [255, 0, 0, 255], blue = [0, 0, 255, 255]

/// A four by four picture: red on top, blue in the lower left quarter.
private func picture() -> CGImage {
    let context = CGContext(data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 16, space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
    context.fill(CGRect(x: 0, y: 2, width: 4, height: 2))
    context.setFillColor(red: 0, green: 0, blue: 1, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: 2, height: 2))
    return context.makeImage()!
}

private final class PaintedView: NSView {
    var color = NSColor.red
    var flips = false
    var dirtyRects: [NSRect] = []
    var sawFlippedContext: Bool?
    override var isFlipped: Bool { flips }
    override func draw(_ dirtyRect: NSRect) {
        dirtyRects.append(dirtyRect)
        sawFlippedContext = NSGraphicsContext.current?.isFlipped
        color.setFill()
        bounds.fill()
        NSColor.black.setFill()
        NSRect(x: 2, y: 2, width: 6, height: 4).fill()
    }
}

private func painted(_ frame: NSRect, _ color: NSColor, flips: Bool = false) -> PaintedView {
    let view = PaintedView(frame: frame)
    view.color = color
    view.flips = flips
    return view
}

private func runContextTests() {
    let bitmap = drawingBitmap(8, 8)
    let context = NSGraphicsContext(bitmapImageRep: bitmap)
    check(context != nil && context?.isFlipped == false && context?.isDrawingToScreen == false, "a bitmap context is not flipped and not for the screen")
    check(context?.cgContext.width == 8 && context?.cgContext.height == 8, "it has the bitmap's pixels")
    let planar = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 4, pixelsHigh: 4, bitsPerSample: 8, samplesPerPixel: 4,
                                  hasAlpha: true, isPlanar: true, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    check(NSGraphicsContext(bitmapImageRep: planar) == nil, "a planar bitmap has no context")
    let flipped = NSGraphicsContext(cgContext: context!.cgContext, flipped: true)
    check(flipped.isFlipped && flipped.cgContext === context!.cgContext, "a context over a CoreGraphics context keeps the orientation it is told")

    let result = drawingCanvas {
        let current = NSGraphicsContext.current!
        NSColor.red.setFill()
        NSGraphicsContext.saveGraphicsState()
        NSColor.blue.setFill()
        current.compositingOperation = .clear
        current.shouldAntialias = false
        NSGraphicsContext.restoreGraphicsState()
        check(current.compositingOperation == .sourceOver && current.shouldAntialias, "a restore puts the settings back")
        NSRect(x: 0, y: 0, width: 8, height: 8).fill()
    }
    check(pixel(result, 2, 61, is: red), "and the CoreGraphics fill color with them")
}

private func runColorDrawingTests() {
    let srgb = NSColor(srgbRed: 0.25, green: 0.5, blue: 0.75, alpha: 1).cgColor
    check(srgb.colorSpace?.name == CGColorSpace.sRGB && srgb.components == [0.25, 0.5, 0.75, 1], "cgColor is in the color's space")
    check(NSColor(cgColor: srgb) == NSColor(srgbRed: 0.25, green: 0.5, blue: 0.75, alpha: 1), "and converts back")
    check(NSColor.black.cgColor.colorSpace?.model == .monochrome, "a gray color stays gray")
    let device = NSColor(deviceRed: 1, green: 0, blue: 0, alpha: 1)
    check(NSColor(cgColor: device.cgColor)?.cgColor == device.cgColor, "a device color keeps its CoreGraphics color through a round trip")

    let swatch = drawingCanvas { NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 0.5).drawSwatch(in: NSRect(x: 8, y: 8, width: 40, height: 40)) }
    check(pixel(swatch, 12, 20, is: [127, 0, 0, 255]) && pixel(swatch, 40, 52, is: [255, 127, 127, 255]),
          "a swatch of a half transparent color has black behind its upper left half")
    check(inked(swatch) == [8, 16, 47, 55], "a swatch fills its rectangle")
}

private func runRectTests() {
    let filled = drawingCanvas {
        NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 0.5).setFill()
        __NSRectFill(NSRect(x: 0, y: 0, width: 8, height: 8))
        NSRect(x: 16, y: 0, width: 8, height: 8).fill()
    }
    check(pixel(filled, 2, 61, is: [128, 0, 0, 128]), "NSRectFill replaces what is there")
    check(pixel(filled, 18, 61, is: [255, 127, 127, 255]), "NSRect.fill draws over it")

    let framed = drawingCanvas {
        NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.5).setFill()
        NSRect(x: 0, y: 0, width: 4, height: 4).frame(withWidth: 1)
    }
    check(pixel(framed, 0, 63, is: [127, 127, 127, 255]) && pixel(framed, 0, 62, is: [127, 127, 127, 255]) && pixel(framed, 1, 62, is: white),
          "a frame lies inside the rectangle and covers each pixel once")

    let clipped = drawingCanvas {
        NSRect(x: 0, y: 0, width: 16, height: 16).clip()
        NSColor.red.setFill()
        [NSRect(x: 8, y: 8, width: 32, height: 32)].fill()
    }
    check(inked(clipped) == [8, 48, 15, 55], "clip narrows what later fills touch")

    let listed = drawingCanvas {
        var rects = [NSRect(x: 0, y: 0, width: 4, height: 4), NSRect(x: 8, y: 0, width: 4, height: 4)]
        var grays: [CGFloat] = [0, 0.5]
        __NSRectFillListWithGrays(&rects, &grays, 2)
    }
    check(pixel(listed, 1, 62, is: black) && pixel(listed, 9, 62, is: [128, 128, 128, 255], within: 3), "a list of grays fills each rectangle in its own")
}

private func runImageDrawingTests() {
    let bitmap = NSBitmapImageRep(cgImage: picture())
    check(bitmap.pixelsWide == 4 && bitmap.size == NSSize(width: 4, height: 4), "a bitmap of an image has its pixels")
    let back = bitmap.cgImage.map { NSBitmapImageRep(cgImage: $0) }
    check(back.map { pixel($0, 0, 0) == red && pixel($0, 0, 3) == blue && pixel($0, 3, 3)[3] == 0 } == true, "and gives them back as an image")

    let image = NSImage(cgImage: picture(), size: NSSize(width: 16, height: 16))
    check(image.size == NSSize(width: 16, height: 16) && image.representations.count == 1, "an image of a CoreGraphics image has the size given")
    check(image.cgImage(forProposedRect: nil, context: nil, hints: nil)?.width == 4, "and keeps the pixels")

    let drawn = drawingCanvas {
        NSGraphicsContext.current!.imageInterpolation = .none
        image.draw(in: NSRect(x: 2, y: 2, width: 16, height: 16), from: .zero, operation: .sourceOver, fraction: 1)
        image.draw(at: NSPoint(x: 22, y: 2), from: .zero, operation: .sourceOver, fraction: 0.5)
        image.draw(in: NSRect(x: 42, y: 2, width: 16, height: 16), from: NSRect(x: 0, y: 8, width: 8, height: 8), operation: .sourceOver, fraction: 1)
    }
    check(pixel(drawn, 4, 48, is: red) && pixel(drawn, 4, 60, is: blue) && pixel(drawn, 16, 60, is: white), "an image draws the right way up")
    check(pixel(drawn, 24, 48, is: [255, 127, 127, 255]), "at half opacity for a fraction of a half")
    check(pixel(drawn, 44, 48, is: red) && pixel(drawn, 56, 60, is: red), "and a part of it, measured from the bottom, fills the rectangle")

    let turned = drawingCanvas(flipped: true) {
        NSGraphicsContext.current!.imageInterpolation = .none
        image.draw(in: NSRect(x: 2, y: 2, width: 16, height: 16), from: .zero, operation: .sourceOver, fraction: 1)
        image.draw(in: NSRect(x: 22, y: 2, width: 16, height: 16), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }
    check(pixel(turned, 4, 4, is: blue) && pixel(turned, 4, 16, is: red), "a flipped context turns an image over")
    check(pixel(turned, 24, 4, is: red) && pixel(turned, 24, 16, is: blue), "unless the drawing respects the flip")

    let made = NSImage(size: NSSize(width: 8, height: 8))
    made.lockFocus()
    NSColor.blue.setFill()
    NSRect(x: 0, y: 0, width: 4, height: 8).fill()
    made.unlockFocus()
    check(NSGraphicsContext.current == nil, "unlockFocus brings back the previous context")
    let held = (made.representations.first as? NSBitmapImageRep).map { pixel($0, 1, 1) == blue && pixel($0, 6, 1)[3] == 0 }
    check(held == true, "what is drawn between lockFocus and unlockFocus is in the image")
}

private func runViewDrawingTests() {
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 64, height: 64), styleMask: [.titled], backing: .buffered, defer: false)
    window.backgroundColor = .white
    let content = window.contentView!
    let plain = painted(NSRect(x: 4, y: 4, width: 24, height: 24), .red)
    let flips = painted(NSRect(x: 32, y: 4, width: 24, height: 24), .blue, flips: true)
    let hidden = painted(NSRect(x: 4, y: 40, width: 16, height: 16), .red)
    hidden.isHidden = true
    content.addSubview(plain)
    content.addSubview(flips)
    content.addSubview(hidden)


    let inner = NSView(frame: NSRect(x: 20, y: 20, width: 20, height: 20))
    plain.addSubview(inner)
    check(inner.visibleRect == NSRect(x: 0, y: 0, width: 4, height: 4), "the visible rectangle is cut by the ancestors")
    window.orderOut(nil)

    // The same tree the system drew with cacheDisplayInRect:toBitmapImageRep:.
    let root = painted(NSRect(x: 0, y: 0, width: 64, height: 64), .white)
    let a = painted(NSRect(x: 4, y: 4, width: 24, height: 24), .red)
    let b = painted(NSRect(x: 32, y: 4, width: 24, height: 24), .green, flips: true)
    let c = painted(NSRect(x: 30, y: 34, width: 20, height: 20), .blue)
    c.frameRotation = 30
    let d = painted(NSRect(x: 4, y: 34, width: 24, height: 24), .yellow)
    d.bounds = NSRect(x: 0, y: 0, width: 12, height: 12)
    a.addSubview(painted(NSRect(x: 12, y: 12, width: 20, height: 20), .cyan))
    for view in [a, b, c, d] { root.addSubview(view) }
    let cache = drawingBitmap()
    root.cacheDisplay(in: root.bounds, to: cache)
    check(pixel(cache, 8, 40, is: red) && pixel(cache, 50, 50, is: [0, 255, 0, 255]), "a view and its subviews are cached where they are")
    check(pixel(cache, 34, 38, is: black) && pixel(cache, 20, 60, is: white), "flipped views from the top, and a view's parent behind it")
    check(pixel(cache, 14, 22, is: black) && pixel(cache, 6, 8, is: [255, 255, 0, 255]), "a scaled bounds scales the drawing")
    check(pixel(cache, 30, 42, is: [0, 255, 255, 255]), "a subview draws past its superview's edge")
    check(pixel(cache, 34, 13, is: blue) && pixel(cache, 31, 3, is: white), "a rotated view is turned")
    let made = root.bitmapImageRepForCachingDisplay(in: NSRect(x: 0, y: 0, width: 10, height: 6))
    check(made?.pixelsWide == 10 && made?.pixelsHigh == 6 && made?.hasAlpha == true, "a caching bitmap has the rectangle's size")
    check(root.bitmapImageRepForCachingDisplay(in: .zero) == nil, "and none for an empty rectangle")
}

private func runTextDrawingTests() {
    let system = NSFont.systemFont(ofSize: 16)
    let helvetica = NSFont(name: "Helvetica", size: 12)!
    let hello = "Hello" as NSString
    check(hello.size(withAttributes: [.font: NSFont.systemFont(ofSize: 13)]) == NSSize(width: 30.951171875, height: 16), "the size of system text")
    check(hello.size(withAttributes: nil) == NSSize(width: 27.345703125, height: 14), "text with no font is 12 point Helvetica")
    check(("a\nb" as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 13)]).height == 32, "a line break makes two lines")
    check(hello.boundingRect(with: NSSize(width: 100, height: 100), options: [], attributes: [.font: NSFont.systemFont(ofSize: 13)])
          == NSRect(x: 0, y: -3, width: 30.951171875, height: 16), "without the line fragment origin the rectangle is about the baseline")
    let wrapped = ("Hello world foo bar" as NSString).boundingRect(with: NSSize(width: 60, height: 1000), options: [.usesLineFragmentOrigin],
                                                                  attributes: [.font: NSFont.systemFont(ofSize: 13)])
    check(wrapped.height == 48 && wrapped.width <= 60, "text wraps to the width")

    let plain = drawingCanvas { ("Hi mg" as NSString).draw(at: NSPoint(x: 4, y: 30), withAttributes: [.font: system, .foregroundColor: NSColor.black]) }
    check(near(inked(plain), [5, 17, 45, 32]), "text drawn at a point")
    let turned = drawingCanvas(flipped: true) { ("Hi mg" as NSString).draw(at: NSPoint(x: 4, y: 10), withAttributes: [.font: system]) }
    check(near(inked(turned), [5, 12, 45, 27]), "and upright in a flipped context, its top at the point")

    let centered = NSMutableParagraphStyle()
    centered.alignment = .center
    let block = drawingCanvas {
        ("aa bb cc dd ee ff gg hh" as NSString).draw(in: NSRect(x: 2, y: 2, width: 50, height: 60),
                                                     withAttributes: [.font: helvetica, .paragraphStyle: centered])
    }
    check(near(inked(block), [4, 3, 49, 43]), "centered lines wrapped in a rectangle")
    let cut = drawingCanvas(flipped: true) {
        ("aaaa bbbb cccc dddd eeee" as NSString).draw(in: NSRect(x: 2, y: 2, width: 40, height: 20), withAttributes: [.font: helvetica])
    }
    check(near(inked(cut), [2, 6, 28, 13]), "a line that does not fit is left out")

    let lined = drawingCanvas {
        NSAttributedString(string: "Ab", attributes: [.font: NSFont(name: "Helvetica", size: 24)!, .underlineStyle: 1,
                                                      .backgroundColor: NSColor.yellow])
            .draw(with: NSRect(x: 4, y: 30, width: 0, height: 0), options: [])
    }
    check(near(inked(lined), [4, 15, 33, 39]), "a background covers the line from a baseline origin")
    check(pixel(lined, 10, 36, is: black) && pixel(lined, 10, 37, is: black) && pixel(lined, 10, 38, is: [255, 255, 0, 255]), "and the underline is two points under it")

    let colored = drawingCanvas { ("MMMM" as NSString).draw(at: .zero, withAttributes: [.font: system, .foregroundColor: NSColor.red]) }
    var reds = 0, others = 0
    for y in 40..<64 {
        for x in 0..<64 {
            let value = pixel(colored, x, y)
            if value == red { reds += 1 } else if value[0] != 255 { others += 1 }
        }
    }
    check(reds > 20 && others == 0, "text takes the foreground color")

    let truncating = NSMutableParagraphStyle()
    truncating.lineBreakMode = .byTruncatingTail
    let short = drawingCanvas {
        ("WWWWWWWWWWWW" as NSString).draw(in: NSRect(x: 0, y: 0, width: 40, height: 20), withAttributes: [.font: helvetica, .paragraphStyle: truncating])
    }
    check(inked(short)[2] < 40 && inked(short)[2] > 25, "a truncated line stays inside its width")
    let right = NSMutableParagraphStyle()
    right.alignment = .right
    let ended = drawingCanvas {
        ("i" as NSString).draw(in: NSRect(x: 0, y: 0, width: 64, height: 20), withAttributes: [.font: helvetica, .paragraphStyle: right])
    }
    check(inked(ended)[0] > 58, "right alignment ends lines at the right edge")
    check((right.copy() as! NSParagraphStyle) == right && right != NSParagraphStyle.default, "paragraph styles compare by value")

    let attachment = NSTextAttachment()
    attachment.image = NSImage(cgImage: picture(), size: NSSize(width: 16, height: 16))
    let attached = NSAttributedString(attachment: attachment)
    check(attached.length == 1 && attached.size().width == 16, "an attachment takes its image's width")
    let shown = drawingCanvas { attached.draw(with: NSRect(x: 8, y: 30, width: 0, height: 0), options: []) }
    check(inked(shown) == [8, 18, 23, 33] && pixel(shown, 10, 20, is: red, within: 60), "and its image sits on the baseline")
}

func runDrawingTests() {
    runContextTests()
    runColorDrawingTests()
    runRectTests()
    runImageDrawingTests()
    runViewDrawingTests()
    runTextDrawingTests()
}

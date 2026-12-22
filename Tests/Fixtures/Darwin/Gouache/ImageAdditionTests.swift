import AppKit
import CoreImage
import Foundation

// Further image, color and data asset parts. Values were read back from the
// system's own AppKit on macOS 27.0.1 with the same calls. The older image
// messages are not offered to Swift by the system's headers, so they are
// sent as messages.

private func imageAdditionPixel(_ bitmap: NSBitmapImageRep, _ x: Int, _ y: Int) -> [Int] {
    guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { return [] }
    return [color.redComponent, color.greenComponent, color.blueComponent, color.alphaComponent].map { Int(($0 * 255).rounded()) }
}

private func imageAdditionBitmap(_ draw: () -> Void) -> NSBitmapImageRep? {
    guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 8, pixelsHigh: 8, bitsPerSample: 8, samplesPerPixel: 4,
                                        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
          let context = NSGraphicsContext(bitmapImageRep: bitmap) else { return nil }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    draw()
    NSGraphicsContext.restoreGraphicsState()
    return bitmap
}

func runImageAdditionTests() {
    _ = NSApplication.shared
    let image = NSImage(size: NSSize(width: 4, height: 4))
    typealias Flag = @convention(c) (AnyObject, Selector) -> Bool
    typealias SetFlag = @convention(c) (AnyObject, Selector, Bool) -> Void
    for (getter, setter) in [("scalesWhenResized", "setScalesWhenResized:"), ("isDataRetained", "setDataRetained:"),
                             ("isCachedSeparately", "setCachedSeparately:"), ("cacheDepthMatchesImageDepth", "setCacheDepthMatchesImageDepth:")] {
        let get = NSSelectorFromString(getter), set = NSSelectorFromString(setter)
        check(!unsafeBitCast(image.method(for: get), to: Flag.self)(image, get), "\(getter) starts off")
        unsafeBitCast(image.method(for: set), to: SetFlag.self)(image, set, true)
        check(unsafeBitCast(image.method(for: get), to: Flag.self)(image, get), "\(getter) is kept")
    }
    check(image.cacheMode == .default, "the cache mode starts at default")
    image.cacheMode = .never
    check(image.cacheMode == .never, "the cache mode is kept")
    let fileTypes = NSImage.perform(NSSelectorFromString("imageFileTypes"))?.takeUnretainedValue() as? [String] ?? []
    let unfiltered = NSImage.perform(NSSelectorFromString("imageUnfilteredFileTypes"))?.takeUnretainedValue() as? [String] ?? []
    let pasteboard = NSImage.perform(NSSelectorFromString("imagePasteboardTypes"))?.takeUnretainedValue() as? [String] ?? []
    check(["png", "PNG", "jpg", "tiff", "'PNGf'", "'TIFF'"].allSatisfy(fileTypes.contains), "the file types have extensions and file types")
    check(Set(fileTypes) == Set(unfiltered), "the unfiltered file types are the same")
    check(pasteboard.contains("NSTypedFilenamesPboardType:png") && pasteboard.contains("NeXT TIFF v4.0 pasteboard type")
          && pasteboard.contains("Apple PDF pasteboard type"), "the pasteboard types")

    let missing = NSImage(byReferencingFile: "/nonexistent-\(getpid()).png")
    check(missing != nil && missing?.isValid == false && missing?.size == .zero, "a missing referenced file is an empty image")
    check(NSImage(size: .zero).bestRepresentation(for: .zero, context: nil, hints: nil) == nil, "no representation of an empty image")
    check(NSImage(size: .zero).tiffRepresentation(using: NSBitmapImageRep.TIFFCompression(rawValue: 5)!, factor: 0) == nil, "no TIFF of an empty image")
    check(NSImage(systemSymbolName: "nonexistent.symbol.zzz", accessibilityDescription: nil) == nil, "no unknown symbol")
    check(NSImage(symbolName: "nonexistent.symbol.zzz", variableValue: 0) == nil, "no unknown catalog symbol")
    check(Bundle.main.image(forResource: NSImage.Name("nothing-\(getpid())")) == nil, "no image for a missing resource")

    let drawn = NSImage(size: NSSize(width: 4, height: 4), flipped: false) { rect in
        NSColor.red.setFill()
        rect.fill()
        return true
    }
    check(drawn.representations.first is NSCustomImageRep && drawn.size == NSSize(width: 4, height: 4), "a drawing handler image has a custom representation")
    let filled = imageAdditionBitmap {
        NSColor.white.setFill()
        NSRect(x: 0, y: 0, width: 8, height: 8).fill()
        drawn.draw(in: NSRect(x: 0, y: 0, width: 4, height: 4))
    }
    if let filled {
        check(imageAdditionPixel(filled, 1, 6) == [255, 0, 0, 255], "drawInRect: draws the handler: \(imageAdditionPixel(filled, 1, 6))")
        check(imageAdditionPixel(filled, 6, 1) == [255, 255, 255, 255], "drawInRect: stays in its rectangle")
    }
    check(drawn.bestRepresentation(for: .zero, context: nil, hints: nil) != nil, "a best representation")

    // A pattern color tiles its image.
    let red = NSImage(size: NSSize(width: 2, height: 2), flipped: false) { rect in
        NSColor.red.setFill()
        rect.fill()
        return true
    }
    let pattern = NSColor(patternImage: red)
    check(pattern.type == .pattern && pattern.colorSpaceName.rawValue == "NSPatternColorSpace", "a pattern color")
    check(pattern.patternImage.size == red.size, "the pattern image")
    if let tiled = imageAdditionBitmap({ pattern.setFill(); NSRect(x: 0, y: 0, width: 8, height: 8).fill() }) {
        check(imageAdditionPixel(tiled, 5, 5) == [255, 0, 0, 255], "the pattern fills: \(imageAdditionPixel(tiled, 5, 5))")
    }
    let fromCI = NSColor(ciColor: CIColor(red: 0.2, green: 0.4, blue: 0.6, alpha: 0.8))
    check(abs(fromCI.redComponent - 0.2) < 0.001 && abs(fromCI.blueComponent - 0.6) < 0.001 && abs(fromCI.alphaComponent - 0.8) < 0.001
          && fromCI.colorSpaceName.rawValue == "NSCustomColorSpace", "a Core Image color's components")
    check(NSColor(named: "labelColor") == nil && NSColor(named: "nothing-\(getpid())") == nil, "no catalog color of a name the app has not")
    check(NSDataAsset(name: "nothing-\(getpid())") == nil, "no data asset of a name the app has not")

    // Archiving keeps the size and the pixels.
    let painted = NSImage(size: NSSize(width: 3, height: 3))
    painted.lockFocus()
    NSColor.green.setFill()
    NSRect(x: 0, y: 0, width: 3, height: 3).fill()
    painted.unlockFocus()
    let archive = try? NSKeyedArchiver.archivedData(withRootObject: painted, requiringSecureCoding: true)
    let restored = archive.flatMap { try? NSKeyedUnarchiver.unarchivedObject(ofClass: NSImage.self, from: $0) }
    check(restored?.size == NSSize(width: 3, height: 3), "an archived image keeps its size: \(String(describing: restored?.size))")
    if let restored, let shown = imageAdditionBitmap({ restored.draw(in: NSRect(x: 0, y: 0, width: 8, height: 8)) }) {
        check(imageAdditionPixel(shown, 4, 4) == [0, 255, 0, 255], "an archived image keeps its pixels: \(imageAdditionPixel(shown, 4, 4))")
    }
}

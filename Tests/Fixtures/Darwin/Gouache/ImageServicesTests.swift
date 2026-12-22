import AppKit
import CoreGraphics
import CoreImage
import Foundation
import ImageIO

// The registry of image representation classes, archiving and copying
// representations, the bitmap's file and compression services, PICT
// pictures, and the rest of NSImage. The values were read back from the
// system's own AppKit on macOS 27.0.1 with the same calls.

/// An 8-bit RGBA bitmap of the size, every pixel clear.
private func clearBitmap(_ wide: Int, _ high: Int) -> NSBitmapImageRep {
    NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: wide, pixelsHigh: high, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                     isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
}

/// A PNG file of a 4 by 4 red square.
private func redPNG() -> Data {
    let rep = clearBitmap(4, 4)
    for y in 0..<4 { for x in 0..<4 { rep.setColor(NSColor(deviceRed: 1, green: 0, blue: 0, alpha: 1), atX: x, y: y) } }
    return rep.representation(using: .png, properties: [:])!
}

/// A PICT picture: an optional 512 byte file header, then the size word and
/// the frame (top 10, left 20, bottom 110, right 220), then version 2 opcodes.
private func pict(header: Bool) -> Data {
    var bytes = [UInt8](repeating: 0, count: header ? 512 : 0)
    bytes += [0x00, 0x00, 0x00, 0x0A, 0x00, 0x14, 0x00, 0x6E, 0x00, 0xDC]
    bytes += [0x00, 0x11, 0x02, 0xFF, 0x0C, 0x00, 0xFF, 0xFE, 0x00, 0x00, 0x00, 0x48, 0x00, 0x00, 0x00, 0x48, 0x00, 0x00,
              0x00, 0x0A, 0x00, 0x14, 0x00, 0x6E, 0x00, 0xDC, 0x00, 0x00, 0x00, 0x00, 0x00, 0xFF]
    return Data(bytes)
}

/// The keys of a keyed archive's root object.
private func archivedKeys(_ object: Any) -> (keys: Set<String>, className: String?) {
    guard let data = try? NSKeyedArchiver.archivedData(withRootObject: object, requiringSecureCoding: false),
          let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
          let objects = plist["$objects"] as? [Any], let top = plist["$top"] as? [String: Any],
          let rootUID = top["root"], let root = objects[uidIndex(rootUID)] as? [String: Any] else { return ([], nil) }
    var className: String?
    if let classUID = root["$class"], let info = objects[uidIndex(classUID)] as? [String: Any] { className = info["$classname"] as? String }
    return (Set(root.keys).subtracting(["$class"]), className)
}

/// The index a keyed archive's UID object holds, read from its description.
private func uidIndex(_ uid: Any) -> Int {
    let text = String(describing: uid)
    guard let range = text.range(of: "value = ") else { return 0 }
    return Int(text[range.upperBound...].prefix { $0.isNumber }) ?? 0
}

private final class ImageWatcher: NSObject, NSImageDelegate {}

/// The TIFF compression of the number TIFF files record.
private func tiffCompression(_ number: UInt) -> NSBitmapImageRep.TIFFCompression {
    NSBitmapImageRep.TIFFCompression(rawValue: number)!
}

func runImageServicesTests() {
    runImageRepRegistryTests()
    runImageRepArchiveTests()
    runBitmapServicesTests()
    runPICTTests()
    runImageServiceTests()
    runImagePartTests()
}

private func runImageRepRegistryTests() {
    let registered = NSImageRep.registeredClasses
    check(registered.count >= 3, "at least three classes read image files")
    check(registered.first == NSBitmapImageRep.self, "the bitmap class is registered first")
    check(registered.contains { $0 == NSPDFImageRep.self }, "the PDF class is registered")
    check(registered.contains { $0 == NSPICTImageRep.self }, "the PICT class is registered")

    check(NSImageRep.imageUnfilteredTypes.isEmpty, "the base class reads no types")
    check(NSImageRep.imageTypes.isEmpty, "the base class reads no filtered types")
    check(NSBitmapImageRep.imageUnfilteredTypes.contains("public.png"), "bitmaps read PNG")
    check(NSBitmapImageRep.imageUnfilteredTypes.contains("public.jpeg"), "bitmaps read JPEG")
    check(!NSBitmapImageRep.imageUnfilteredTypes.contains("com.apple.pict"), "bitmaps leave PICT to its own class")
    check(NSPDFImageRep.imageUnfilteredTypes == ["com.adobe.pdf"], "the PDF class reads PDF")
    check(NSPICTImageRep.imageUnfilteredTypes == ["com.apple.pict"], "the PICT class reads PICT")

    check(NSPDFImageRep.imageUnfilteredFileTypes() == ["pdf", "PDF", "'PDF '"], "PDF extensions, then its file type code")
    check(NSPDFImageRep.imageFileTypes() == ["'PDF '", "PDF", "pdf"], "the filtered list is the other way round")
    check(NSPICTImageRep.imageUnfilteredFileTypes() == ["pict", "PICT", "pct", "PCT", "pic", "PIC", "'PICT'"], "PICT extensions")
    check(NSEPSImageRep.imageUnfilteredFileTypes() == ["eps", "EPS", "epi", "EPI", "epsf", "EPSF", "epsi", "EPSI", "ps", "PS", "'EPSF'"], "EPS extensions")
    check(NSBitmapImageRep.imageUnfilteredFileTypes().contains("png"), "bitmap extensions include png")
    check(NSBitmapImageRep.imageUnfilteredFileTypes().contains("PNG"), "and its upper case")

    check(NSBitmapImageRep.imageUnfilteredPasteboardTypes().map(\.rawValue) == ["NeXT TIFF v4.0 pasteboard type", "Apple PNG pasteboard type"], "bitmap pasteboard types")
    check(NSPICTImageRep.imageUnfilteredPasteboardTypes().map(\.rawValue) == ["Apple PICT pasteboard type"], "PICT pasteboard type")
    check(NSPDFImageRep.imageUnfilteredPasteboardTypes().map(\.rawValue) == ["Apple PDF pasteboard type"], "PDF pasteboard type")
    check(NSEPSImageRep.imageUnfilteredPasteboardTypes().map(\.rawValue) == ["NeXT Encapsulated PostScript v1.2 pasteboard type"], "EPS pasteboard type")

    check(NSImageRep.class(forFileType: "png") == NSBitmapImageRep.self, "a png extension is read by bitmaps")
    check(NSImageRep.class(forFileType: "pdf") == NSPDFImageRep.self, "a pdf extension by the PDF class")
    check(NSImageRep.class(forFileType: "public.png") == nil, "file types are extensions, not uniform types")
    check(NSImageRep.class(forType: "public.png") == NSBitmapImageRep.self, "uniform types are read by type")
    check(NSImageRep.class(forType: "com.apple.pict") == NSPICTImageRep.self, "PICT by the PICT class")
    check(NSImageRep.class(forType: "public.plain-text") == nil, "text is not an image")
    check(NSImageRep.class(forPasteboardType: NSPasteboard.PasteboardType("NeXT TIFF v4.0 pasteboard type")) == NSBitmapImageRep.self, "the old TIFF name is a bitmap")
    check(NSImageRep.class(forPasteboardType: .tiff) == nil, "the uniform TIFF type is not an old name")

    let png = redPNG()
    check(NSImageRep.class(for: png) == NSBitmapImageRep.self, "PNG data is read by bitmaps")
    check(!NSImageRep.canInit(with: png), "the base class reads no data")
    check(NSBitmapImageRep.canInit(with: png), "bitmaps read PNG data")
    check(!NSPDFImageRep.canInit(with: png), "the PDF class does not")
    check(NSImageRep.class(for: Data("hello".utf8)) == nil, "text data is not read")
    check(NSImageRep.class(for: pict(header: true)) == NSPICTImageRep.self, "PICT data is read by the PICT class")

    let url = FileManager.default.temporaryDirectory.appendingPathComponent("image-services-\(getpid()).png")
    try? png.write(to: url)
    defer { try? FileManager.default.removeItem(at: url) }
    let fromFile = NSImageRep(contentsOf: url)
    check(fromFile is NSBitmapImageRep, "a PNG file gives a bitmap")
    check(fromFile?.pixelsWide == 4, "of its width")
    check(NSImageRep.imageReps(withContentsOfFile: url.path)?.count == 1, "one representation from the path")
    check(NSImageRep(contentsOfFile: "/nonexistent/x.png") == nil, "a missing file gives none")

    let board = NSPasteboard.withUniqueName()
    board.clearContents()
    board.setData(png, forType: .png)
    check(NSImageRep.canInit(with: board), "a pasteboard with PNG data can be read")
    check(NSImageRep(pasteboard: board) is NSBitmapImageRep, "and gives a bitmap")
    check(NSImage.canInit(with: board), "an image can be made from it")
    check(NSImage(pasteboard: board)?.size == NSSize(width: 4, height: 4), "of the data's size")
    board.clearContents()
    board.writeObjects([url as NSURL])
    check(NSImageRep.imageReps(with: board)?.count == 1, "a file URL on the pasteboard is read too")
    board.clearContents()
    board.setString("text", forType: .string)
    check(!NSImageRep.canInit(with: board), "text is not read")
    check(NSImageRep.imageReps(with: board) == nil, "and gives no representations")
    check(NSImage(pasteboard: board) == nil, "nor an image")
    board.releaseGlobally()

    var told = 0
    let observer = NotificationCenter.default.addObserver(forName: NSNotification.Name("NSImageRepRegistryDidChangeNotification"), object: nil, queue: nil) { _ in told += 1 }
    NSImageRep.registerClass(NSCustomImageRep.self)
    check(NSImageRep.registeredClasses.first == NSCustomImageRep.self, "a registered class goes first")
    NSImageRep.registerClass(NSPDFImageRep.self)
    check(NSImageRep.registeredClasses[1] == NSBitmapImageRep.self, "registering a class again leaves the order")
    NSImageRep.unregisterClass(NSCustomImageRep.self)
    check(!NSImageRep.registeredClasses.contains { $0 == NSCustomImageRep.self }, "and is taken away again")
    NSImageRep.unregisterClass(NSCustomImageRep.self)
    check(told == 3, "each change is announced, and taking away a class that is not there too")
    NotificationCenter.default.removeObserver(observer)
}

private func runImageRepArchiveTests() {
    let plain = NSImageRep()
    plain.size = NSSize(width: 3, height: 4)
    plain.pixelsWide = 6
    check(plain.layoutDirection == .unspecified, "the layout direction starts unspecified")
    let keys = archivedKeys(plain).keys
    check(keys.contains("NSSize"), "the size is archived")
    check(keys.contains("NSPixelsWide"), "a set pixel width is archived")
    check(!keys.contains("NSPixelsHigh"), "a pixel height of 0 is not")
    check(keys.contains("NSBitsPerSample"), "the sample size always is")
    check(!keys.contains("NSHasAlpha"), "no alpha is left out")
    check(keys.contains("NSInternalLayoutDirection"), "the layout direction is archived")

    let bitmap = clearBitmap(5, 3)
    bitmap.size = NSSize(width: 10, height: 6)
    bitmap.layoutDirection = .rightToLeft
    let bitmapArchive = archivedKeys(bitmap)
    check(bitmapArchive.keys.contains("NSTIFFRepresentation"), "a bitmap is archived as TIFF")
    if let data = try? NSKeyedArchiver.archivedData(withRootObject: bitmap, requiringSecureCoding: false),
       let back = try? NSKeyedUnarchiver.unarchiveTopLevelObjectWithData(data) as? NSBitmapImageRep {
        check(back.pixelsWide == 5 && back.pixelsHigh == 3, "and read back at its pixel size")
        check(back.size == NSSize(width: 10, height: 6), "and its point size")
        check(back.layoutDirection == .rightToLeft, "and its layout direction")
    } else {
        check(false, "a bitmap is read back from its archive")
    }

    let custom = NSCustomImageRep(size: NSSize(width: 2, height: 2), flipped: false) { rect in
        NSColor.red.setFill()
        rect.fill()
        return true
    }
    check(archivedKeys(custom).className == "NSBitmapImageRep", "a drawn representation is archived as a bitmap")
    let customCopy = custom.copy() as? NSCustomImageRep
    check(customCopy != nil && customCopy !== custom, "a drawn representation copies")
    check(customCopy?.size == NSSize(width: 2, height: 2), "at its size")

    let bitmapCopy = bitmap.copy() as? NSBitmapImageRep
    check(bitmapCopy?.size == NSSize(width: 10, height: 6), "a bitmap copy keeps the size")
    check(bitmapCopy?.layoutDirection == .rightToLeft, "and the layout direction")
    check(bitmapCopy?.bitmapData != bitmap.bitmapData, "and has its own pixels")
}

private func runBitmapServicesTests() {
    let bitmap = clearBitmap(4, 4)
    var compression = tiffCompression(5)
    var factor: Float = 1
    bitmap.getCompression(&compression, factor: &factor)
    check(compression == tiffCompression(1) && factor == 0, "no compression to begin with")
    bitmap.setCompression(tiffCompression(32773), factor: 0.5)
    bitmap.getCompression(&compression, factor: &factor)
    check(compression == tiffCompression(32773), "the compression set is kept")
    check(factor == 0, "but its factor is not")
    check(bitmap.value(forProperty: NSBitmapImageRep.PropertyKey(rawValue: "NSImageCompressionMethod")) == nil, "but is not a property")
    bitmap.setProperty(NSBitmapImageRep.PropertyKey(rawValue: "NSImageGamma"), withValue: 0.8)
    check((bitmap.value(forProperty: NSBitmapImageRep.PropertyKey(rawValue: "NSImageGamma")) as? NSNumber)?.doubleValue == 0.8, "properties are kept")

    var list: UnsafePointer<NSBitmapImageRep.TIFFCompression>?
    var count = 0
    NSBitmapImageRep.getTIFFCompressionTypes(&list, count: &count)
    let types = (0..<count).map { list![$0].rawValue }
    check(types == [1, 5, 6, 32773, 3, 4], "the TIFF compressions offered")
    check(NSBitmapImageRep.localizedName(forTIFFCompressionType: tiffCompression(5)) == "Lempel-Ziv & Welch", "LZW's name")
    check(NSBitmapImageRep.localizedName(forTIFFCompressionType: tiffCompression(1)) == "None", "no compression's name")
    check(bitmap.canBeCompressed(using: tiffCompression(5)), "colour can be compressed with LZW")
    check(!bitmap.canBeCompressed(using: tiffCompression(3)), "but not as a fax")
    let gray = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 8, pixelsHigh: 8, bitsPerSample: 1, samplesPerPixel: 1, hasAlpha: false,
                                isPlanar: false, colorSpaceName: .calibratedWhite, bytesPerRow: 0, bitsPerPixel: 0)!
    check(gray.canBeCompressed(using: tiffCompression(4)), "one-bit gray can be sent as a fax")
    check(!bitmap.canBeCompressed(using: tiffCompression(32865)), "the old JPEG scheme is not offered")

    if let tiff = bitmap.tiffRepresentation(using: tiffCompression(5), factor: 0),
       let source = CGImageSourceCreateWithData(tiff as CFData, nil),
       let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any],
       let tags = properties[kCGImagePropertyTIFFDictionary as String] as? [String: Any] {
        check((tags[kCGImagePropertyTIFFCompression as String] as? Int) == 5, "an LZW TIFF records compression 5")
    } else {
        check(false, "a TIFF is written with LZW")
    }
    if let multi = NSBitmapImageRep.tiffRepresentationOfImageReps(in: [bitmap, clearBitmap(2, 2)]),
       let source = CGImageSourceCreateWithData(multi as CFData, nil) {
        check(CGImageSourceGetCount(source) == 2, "several bitmaps make a TIFF of several images")
    } else {
        check(false, "several bitmaps make a TIFF")
    }
    let gif = NSBitmapImageRep.representationOfImageReps(in: [bitmap, clearBitmap(4, 4)], using: .gif, properties: [:])
    check(gif.map { $0.starts(with: Data("GIF8".utf8)) } == true, "several bitmaps make a GIF")

    let incremental = NSBitmapImageRep(forIncrementalLoad: ())
    let png = redPNG()
    check(incremental.incrementalLoad(from: png.prefix(10), complete: false) == NSBitmapImageRep.LoadStatus.readingHeader.rawValue, "a few bytes are still the header")
    check(incremental.incrementalLoad(from: png, complete: false) > 0, "the whole file, not yet complete, gives rows")
    check(incremental.incrementalLoad(from: png, complete: true) == NSBitmapImageRep.LoadStatus.completed.rawValue, "the whole file completes")
    check(incremental.pixelsWide == 4, "and gives the bitmap")
    let broken = NSBitmapImageRep(forIncrementalLoad: ())
    check(broken.incrementalLoad(from: Data("not an image".utf8), complete: true) == NSBitmapImageRep.LoadStatus.invalidData.rawValue, "garbage is invalid")
    check(broken.incrementalLoad(from: redPNG(), complete: true) == NSBitmapImageRep.LoadStatus.invalidData.rawValue, "and stays so")

    let grayscale = bitmap.converting(to: .genericGray, renderingIntent: .default)
    check(grayscale?.samplesPerPixel == 1, "converted to gray, one sample")
    check(grayscale?.hasAlpha == false, "without alpha")
    check(bitmap.retagging(with: .sRGB)?.colorSpace.cgColorSpace?.name == CGColorSpace.sRGB, "retagging keeps the pixels and changes the space")
    check(bitmap.retagging(with: .genericGray) == nil, "but not to a space of other components")

    let ramp = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 3, pixelsHigh: 1, bitsPerSample: 8, samplesPerPixel: 3, hasAlpha: false,
                                isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    ramp.setColor(NSColor(deviceRed: 0, green: 0, blue: 0, alpha: 1), atX: 0, y: 0)
    ramp.setColor(NSColor(deviceRed: 0.5, green: 0.5, blue: 0.5, alpha: 1), atX: 1, y: 0)
    ramp.setColor(NSColor(deviceRed: 1, green: 1, blue: 1, alpha: 1), atX: 2, y: 0)
    ramp.colorize(byMappingGray: 0.5, to: NSColor(deviceRed: 1, green: 0, blue: 0, alpha: 1), blackMapping: .blue, whiteMapping: .green)
    let pixels = ramp.bitmapData!
    check(pixels[2] > 200 && pixels[0] < 60, "black becomes the black colour")
    check(pixels[3] > 200 && pixels[5] < 60, "the middle gray becomes the middle colour")
    check(pixels[7] > 200 && pixels[6] < 60, "white becomes the white colour")
}

private func runPICTTests() {
    guard let rep = NSPICTImageRep(data: pict(header: true)) else {
        check(false, "a PICT picture is read")
        return
    }
    check(rep.boundingBox == NSRect(x: 20, y: 10, width: 200, height: 100), "the frame is left, top, width, height")
    check(rep.size == NSSize(width: 200, height: 100), "the size is the frame's")
    check(rep.pictRepresentation == pict(header: false), "the data keeps no file header")
    check(!rep.hasAlpha && !rep.isOpaque, "no alpha and not opaque")
    let noHeader = NSPICTImageRep(data: pict(header: false))
    check(noHeader != nil, "a picture without its file header is read")
    check(noHeader?.boundingBox.origin == NSPoint(x: 20, y: 10), "with its frame's corner")
    check(NSPICTImageRep(data: Data("not a picture".utf8)) == nil, "garbage is not a picture")
    check(archivedKeys(rep).keys.isSuperset(of: ["NSPICTData", "NSPICTOrigin"]), "the picture is archived with its corner")
    check(NSImage(data: pict(header: true))?.representations.first is NSPICTImageRep, "an image of PICT data holds a PICT representation")
}

private func runImageServiceTests() {
    let image = NSImage(size: NSSize(width: 10, height: 10))
    check(image.backgroundColor.alphaComponent == 0, "the background is clear")
    check(!image.usesEPSOnResolutionMismatch, "EPS is not preferred")
    check(image.prefersColorMatch, "colour matching is preferred")
    check(image.matchesOnMultipleResolution, "multiples of the resolution match")
    check(!image.matchesOnlyOnBestFittingAxis, "both axes must fit")
    check(image.capInsets.top == 0 && image.capInsets.left == 0, "no cap insets")
    check(image.resizingMode == .stretch, "the middle stretches")
    check(image.locale == nil, "no locale")
    check(image.withLocale(Locale(identifier: "fr")) === image, "a locale gives the image itself")
    check(image.delegate == nil, "no delegate")
    let watcher = ImageWatcher()
    image.delegate = watcher
    check(image.delegate === watcher, "a delegate is kept")
    image.backgroundColor = .blue
    image.prefersColorMatch = false
    image.capInsets = NSEdgeInsets(top: 1, left: 2, bottom: 3, right: 4)
    image.resizingMode = .tile
    let copy = image.copy() as! NSImage
    check(copy.backgroundColor == NSColor.blue, "a copy keeps the background")
    check(!copy.prefersColorMatch, "and the matching flags")
    check(copy.capInsets.right == 4, "and the cap insets")
    check(copy.resizingMode == .tile, "and the resizing mode")

    check(NSImage.imageTypes.contains("public.png") && NSImage.imageTypes.contains("com.adobe.pdf"), "images are read from bitmaps and PDF")
    check(NSImage.imageTypes.starts(with: NSBitmapImageRep.imageTypes), "the bitmap types first")
    check(NSImage.imageUnfilteredPasteboardTypes().map(\.rawValue).starts(with: ["NeXT TIFF v4.0 pasteboard type", "Apple PNG pasteboard type", "Apple PICT pasteboard type", "Apple PDF pasteboard type"]), "the old pasteboard names")
    let board = NSPasteboard.withUniqueName()
    check(NSImage.readableTypes(for: board).map(\.rawValue) == NSImage.imageTypes, "an image is read from its types")
    check(image.writableTypes(for: board).map(\.rawValue) == ["public.tiff"], "and written as TIFF")
    board.releaseGlobally()
    check(NSImage.readableTypeIdentifiersForItemProvider == (CGImageSourceCopyTypeIdentifiers() as? [String] ?? []), "item providers read what the image reader reads")
    check(NSImage.writableTypeIdentifiersForItemProvider.contains("public.png"), "and are written as image files")

    let one = NSImage(size: NSSize(width: 10, height: 10))
    one.addRepresentation(clearBitmap(10, 10))
    let two = NSImage(size: NSSize(width: 10, height: 10))
    let retina = clearBitmap(20, 20)
    retina.size = NSSize(width: 10, height: 10)
    two.addRepresentation(retina)
    check(one.recommendedLayerContentsScale(2) == 1, "a single-scale bitmap gives its scale")
    check(two.recommendedLayerContentsScale(1) == 2, "a double-scale bitmap gives 2")
    check(NSImage(size: NSSize(width: 5, height: 5)).recommendedLayerContentsScale(3) == 3, "no bitmap gives the preferred scale")

    let dot = clearBitmap(10, 10)
    dot.setColor(NSColor(deviceRed: 1, green: 0, blue: 0, alpha: 1), atX: 0, y: 0)
    let dotted = NSImage(size: NSSize(width: 10, height: 10))
    dotted.addRepresentation(dot)
    let rect = NSRect(x: 0, y: 0, width: 10, height: 10)
    check(dotted.hitTest(NSRect(x: 0, y: 9, width: 1, height: 1), withDestinationRect: rect, context: nil, hints: nil, flipped: false), "the top left pixel is hit")
    check(!dotted.hitTest(NSRect(x: 0, y: 0, width: 1, height: 1), withDestinationRect: rect, context: nil, hints: nil, flipped: false), "a clear pixel is not")
    check(dotted.hitTest(NSRect(x: 0, y: 0, width: 1, height: 1), withDestinationRect: rect, context: nil, hints: nil, flipped: true), "flipped, the top is at 0")
    check(dotted.hitTest(NSRect(x: 0, y: 18, width: 1, height: 1), withDestinationRect: NSRect(x: 0, y: 0, width: 20, height: 20), context: nil, hints: nil, flipped: false), "a scaled image is hit where it is drawn")
    check(!dotted.hitTest(NSRect(x: 30, y: 30, width: 1, height: 1), withDestinationRect: rect, context: nil, hints: nil, flipped: false), "nothing outside it is hit")

    let target = clearBitmap(4, 4)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: target)
    let backed = NSImage(size: NSSize(width: 4, height: 4))
    backed.backgroundColor = .blue
    check(backed.drawRepresentation(clearBitmap(4, 4), in: NSRect(x: 0, y: 0, width: 4, height: 4)), "drawing a representation succeeds")
    check(target.colorAt(x: 3, y: 3)?.alphaComponent == 0, "and leaves the background unpainted")

    // Three by three: blue edges round a red middle, drawn at nine by nine with insets of one.
    let tile = clearBitmap(3, 3)
    for y in 0..<3 { for x in 0..<3 { tile.setColor(x == 1 && y == 1 ? NSColor(deviceRed: 1, green: 0, blue: 0, alpha: 1) : NSColor(deviceRed: 0, green: 0, blue: 1, alpha: 1), atX: x, y: y) } }
    let sliced = NSImage(size: NSSize(width: 3, height: 3))
    sliced.addRepresentation(tile)
    sliced.capInsets = NSEdgeInsets(top: 1, left: 1, bottom: 1, right: 1)
    let canvas = clearBitmap(9, 9)
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: canvas)
    sliced.draw(in: NSRect(x: 0, y: 0, width: 9, height: 9))
    NSGraphicsContext.restoreGraphicsState()
    check((canvas.colorAt(x: 0, y: 4)?.blueComponent ?? 0) > 0.5, "the left edge keeps its width")
    check((canvas.colorAt(x: 4, y: 4)?.redComponent ?? 0) > 0.5, "the middle is stretched")
    check((canvas.colorAt(x: 1, y: 1)?.redComponent ?? 0) > 0.5, "from one point in")

    let missing = NSImage(byReferencing: URL(fileURLWithPath: "/nonexistent/picture.png"))
    check(missing.size == .zero, "a missing file gives an empty image")
    check(missing.representations.isEmpty, "with no representations")
    check(!missing.isValid, "that is not valid")
    check(NSImage(dataIgnoringOrientation: redPNG())?.size == NSSize(width: 4, height: 4), "data read without its orientation")
    check(NSImage(pasteboardPropertyList: redPNG(), ofType: .png)?.size == NSSize(width: 4, height: 4), "pasteboard data is read")
    var error: NSError?
    do {
        _ = try NSImage.object(withItemProviderData: Data("text".utf8), typeIdentifier: "public.png")
    } catch let caught as NSError {
        error = caught
    }
    check(error != nil, "data that is not an image fails")
    check(NSImage(symbolName: "star", bundle: nil, variableValue: 0.5) == nil, "no symbol in a bundle without a catalog")

    let red = NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)
    check(CIColor(color: red)?.red == 1, "a Core Image color of a color's components")
    check(CIColor(color: NSColor(patternImage: NSImage(size: NSSize(width: 2, height: 2)))) == nil, "but none of a pattern")
    let square = clearBitmap(4, 4)
    check(CIImage(bitmapImageRep: square)?.extent == CGRect(x: 0, y: 0, width: 4, height: 4), "a Core Image image of a bitmap")
    if let context = CGContext(data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 32, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                               bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
        let redSquare = CIImage(color: CIColor(red: 1, green: 0, blue: 0)).cropped(to: CGRect(x: 0, y: 0, width: 4, height: 4))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        redSquare.draw(at: NSPoint(x: 2, y: 2), from: .zero, operation: .sourceOver, fraction: 1)
        let pixels = context.data!.assumingMemoryBound(to: UInt8.self)
        check((0..<64).allSatisfy { pixels[$0 * 4 + 3] == 0 }, "an empty source draws nothing")
        redSquare.draw(in: NSRect(x: 0, y: 0, width: 8, height: 2), from: NSRect(x: 0, y: 0, width: 4, height: 4), operation: .copy, fraction: 0.5)
        NSGraphicsContext.restoreGraphicsState()
        check(pixels[7 * 32 + 3] > 60 && pixels[7 * 32 + 3] < 200, "the bottom row is drawn half opaque")
        check(pixels[3] == 0, "the top row is not drawn")
    }

    let blank = NSImage(size: NSSize(width: 2, height: 2))
    blank.addRepresentations([clearBitmap(2, 2), clearBitmap(4, 4)])
    check(blank.representations.count == 2, "representations are added together")
    check(blank.symbolConfiguration == NSImage.SymbolConfiguration(), "an image that is not a symbol has an empty configuration")

    let memory = FileWrapper(regularFileWithContents: Data("x".utf8))
    memory.preferredFilename = "a.txt"
    check(memory.icon == nil, "a wrapper made in memory has no icon")
    let disk = try? FileWrapper(url: URL(fileURLWithPath: "/etc/hosts"))
    check(disk?.icon != nil, "one read from disk has its type's icon")
    memory.icon = one
    check(memory.icon != nil && memory.icon !== one, "an icon set is kept as a copy")

    check(Bundle.main.pathForImageResource(NSImage.Name("no-such-image")) == nil, "a missing image has no path")
    check(Bundle.main.urlForImageResource(NSImage.Name("no-such-image")) == nil, "nor a URL")
    check(Bundle.main.contextHelp(forKey: "no-such-key") == nil, "no help without a help file")
}

private func runImagePartTests() {
    func solid(_ color: NSColor, _ wide: Int, _ high: Int) -> NSImage {
        let rep = clearBitmap(wide, high)
        for y in 0..<high { for x in 0..<wide { rep.setColor(color, atX: x, y: y) } }
        let image = NSImage(size: NSSize(width: wide, height: high))
        image.addRepresentation(rep)
        return image
    }
    let red = NSColor(deviceRed: 1, green: 0, blue: 0, alpha: 1), green = NSColor(deviceRed: 0, green: 1, blue: 0, alpha: 1), blue = NSColor(deviceRed: 0, green: 0, blue: 1, alpha: 1)
    let canvas = clearBitmap(12, 4)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: canvas)
    NSDrawThreePartImage(NSRect(x: 0, y: 0, width: 12, height: 4), solid(red, 2, 4), solid(green, 1, 4), solid(blue, 3, 4), false, .sourceOver, 1, false)
    check((canvas.colorAt(x: 0, y: 2)?.redComponent ?? 0) > 0.5, "the start cap is on the left")
    check((canvas.colorAt(x: 6, y: 2)?.greenComponent ?? 0) > 0.5, "the middle is filled")
    check((canvas.colorAt(x: 11, y: 2)?.blueComponent ?? 0) > 0.5, "the end cap is on the right")
    check((canvas.colorAt(x: 9, y: 2)?.blueComponent ?? 0) > 0.5, "at its own width")

    let frame = clearBitmap(6, 6)
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: frame)
    let corner = solid(red, 1, 1), edge = solid(blue, 1, 1), middle = solid(green, 1, 1)
    NSDrawNinePartImage(NSRect(x: 0, y: 0, width: 6, height: 6), corner, edge, corner, edge, middle, edge, corner, edge, corner, .sourceOver, 1, false)
    NSGraphicsContext.restoreGraphicsState()
    check((frame.colorAt(x: 0, y: 0)?.redComponent ?? 0) > 0.5, "a corner is drawn in the corner")
    check((frame.colorAt(x: 3, y: 0)?.blueComponent ?? 0) > 0.5, "an edge along the side")
    check((frame.colorAt(x: 3, y: 3)?.greenComponent ?? 0) > 0.5, "the middle in the middle")
}

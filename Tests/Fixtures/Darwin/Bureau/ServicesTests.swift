import AppKit
import CoreGraphics
import Foundation

// Gradients, shadows, color lists and window depths. The values were read
// back from the system's own AppKit on macOS 27.0.1 with the same calls.

private func srgb(_ color: NSColor) -> [Double] {
    let c = color.usingColorSpace(.sRGB)!
    return [c.redComponent, c.greenComponent, c.blueComponent, c.alphaComponent].map { Double($0) }
}

private func near(_ a: [Double], _ b: [Double], _ tolerance: Double = 0.001) -> Bool {
    a.count == b.count && zip(a, b).allSatisfy { abs($0 - $1) <= tolerance }
}

private func stop(_ gradient: NSGradient, _ index: Int) -> (NSColor, CGFloat) {
    var color = NSColor.clear
    var location: CGFloat = 0
    gradient.getColor(&color, location: &location, at: index)
    return (color, location)
}

func runGradientTests() {
    let ends = NSGradient(starting: .red, ending: .blue)!
    check(ends.numberOfColorStops == 2, "two stops")
    check(ends.colorSpace.localizedName == NSColorSpace.sRGB.localizedName, "a gradient of two colors is in sRGB")
    for (location, expected) in [(-0.5, [1, 0, 0, 1]), (0, [1, 0, 0, 1]), (0.25, [0.75, 0, 0.25, 1]), (0.5, [0.5, 0, 0.5, 1]),
                                 (1, [0, 0, 1, 1]), (1.5, [0, 0, 1, 1])] as [(CGFloat, [Double])] {
        check(near(srgb(ends.interpolatedColor(atLocation: location)), expected), "red to blue at \(location)")
    }
    check(stop(ends, 1).1 == 1, "the last stop is at 1")

    let four = NSGradient(colors: [.red, .green, .blue, .white])!
    check((0..<4).map { stop(four, $0).1 } == [0, 1.0 / 3.0, 2.0 / 3.0, 1], "colors are spread evenly")
    check(near(srgb(four.interpolatedColor(atLocation: 0.5)), [0, 0.5, 0.5, 1]), "midway between two stops")
    check(NSGradient(colors: [.red])!.numberOfColorStops == 2, "one color is given a twin")

    // Stops out of order are sorted; locations outside 0 to 1 are kept.
    var locations: [CGFloat] = [0.5, 0.2]
    let sorted = NSGradient(colors: [.red, .blue], atLocations: &locations, colorSpace: .deviceRGB)!
    check(stop(sorted, 0).1 == 0.2 && stop(sorted, 1).1 == 0.5, "stops are sorted by location")
    check(near(srgb(stop(sorted, 0).0), [0, 0, 1, 1]), "the color follows its location")
    check(near(srgb(sorted.interpolatedColor(atLocation: 0.1)), [0, 0, 1, 1]), "before the first stop")
    check(sorted.interpolatedColor(atLocation: 0.3).colorSpace == NSColorSpace.deviceRGB, "colors come in the gradient's space")
    var wide: [CGFloat] = [-1, 2]
    let kept = NSGradient(colors: [.red, .blue], atLocations: &wide, colorSpace: .deviceRGB)!
    check(stop(kept, 0).1 == -1 && stop(kept, 1).1 == 2, "locations outside 0 to 1 are kept")

    let displayP3 = NSGradient(starting: NSColor(displayP3Red: 1, green: 0, blue: 0, alpha: 1),
                               ending: NSColor(displayP3Red: 0, green: 0, blue: 1, alpha: 1))!
    check(displayP3.colorSpace.localizedName == NSColorSpace.sRGB.localizedName, "colors of other spaces are converted to sRGB")
    check(NSGradient(colors: [.red, .blue])!.copy() is NSGradient, "a gradient copies")

    // Drawing: black to white across a bitmap.
    let bw = NSGradient(starting: .black, ending: .white)!
    let across = drawingCanvas { bw.draw(in: NSRect(x: 0, y: 0, width: 64, height: 64), angle: 0) }
    check(pixel(across, 0, 32)[0] < 12 && pixel(across, 63, 32)[0] > 243, "angle 0 runs left to right")
    check(pixel(across, 30, 5, is: pixel(across, 30, 60), within: 3), "angle 0 does not change down a column")
    check((0..<63).allSatisfy { pixel(across, $0, 10)[0] <= pixel(across, $0 + 1, 10)[0] }, "angle 0 grows steadily")
    let up = drawingCanvas { bw.draw(in: NSRect(x: 0, y: 0, width: 64, height: 64), angle: 90) }
    check(pixel(up, 10, 63)[0] < 12 && pixel(up, 10, 0)[0] > 243, "angle 90 runs from the bottom to the top")
    let flippedUp = drawingCanvas(flipped: true) { bw.draw(in: NSRect(x: 0, y: 0, width: 64, height: 64), angle: 90) }
    check(pixel(flippedUp, 10, 63)[0] > 243 && pixel(flippedUp, 10, 0)[0] < 12, "angle 90 runs the other way in a flipped context")
    let diagonal = drawingCanvas { bw.draw(in: NSRect(x: 0, y: 0, width: 64, height: 64), angle: 45) }
    check(pixel(diagonal, 0, 63)[0] < 30 && pixel(diagonal, 63, 0)[0] > 225, "angle 45 runs from the lower left to the upper right")
    check(abs(pixel(diagonal, 0, 0)[0] - pixel(diagonal, 63, 63)[0]) < 6, "the other diagonal is one shade")

    let partial = drawingCanvas { bw.draw(from: NSPoint(x: 16, y: 0), to: NSPoint(x: 48, y: 0), options: []) }
    check(pixel(partial, 4, 10) == [255, 255, 255, 255] && pixel(partial, 60, 10) == [255, 255, 255, 255], "nothing is drawn past the ends without options")
    check(pixel(partial, 32, 10)[0] > 100 && pixel(partial, 32, 10)[0] < 160, "the middle of the line is gray")
    let extended = drawingCanvas { bw.draw(from: NSPoint(x: 16, y: 0), to: NSPoint(x: 48, y: 0), options: [.drawsBeforeStartingLocation]) }
    check(pixel(extended, 4, 10)[0] == 0, "the start color continues before the line")
    check(pixel(extended, 60, 10) == [255, 255, 255, 255], "the end does not continue without its option")

    let radial = drawingCanvas { bw.draw(in: NSRect(x: 0, y: 0, width: 64, height: 64), relativeCenterPosition: .zero) }
    check(pixel(radial, 32, 32)[0] < 12 && pixel(radial, 0, 0)[0] > 200, "a radial gradient is dark in the middle and light at the corners")
    check(abs(pixel(radial, 20, 32)[0] - pixel(radial, 43, 32)[0]) < 12, "a radial gradient is symmetric")
    let inPath = drawingCanvas {
        bw.draw(in: NSBezierPath(rect: NSRect(x: 16, y: 16, width: 32, height: 32)), angle: 0)
    }
    check(pixel(inPath, 8, 32) == [255, 255, 255, 255] && pixel(inPath, 20, 32)[0] < 100, "drawing in a path stays inside it")
}

func runShadowTests() {
    let shadow = NSShadow()
    check(shadow.shadowOffset == .zero && shadow.shadowBlurRadius == 0, "a new shadow has no offset or blur")
    let color = shadow.shadowColor!
    check(color.colorSpace == NSColorSpace.genericRGB, "the default color is calibrated RGB")
    check(abs(color.alphaComponent - 1.0 / 3.0) < 0.0001 && color.redComponent == 0, "the default color is black at a third")
    shadow.shadowOffset = CGSize(width: 2, height: -3)
    shadow.shadowBlurRadius = 4
    shadow.shadowColor = .red
    let copy = shadow.copy() as! NSShadow
    check(copy.shadowOffset == CGSize(width: 2, height: -3) && copy.shadowBlurRadius == 4, "a copy has the offset and blur")
    check(copy.shadowColor == NSColor.red, "a copy has the color")
    shadow.shadowColor = nil
    check(shadow.shadowColor == nil, "the color can be nil")
    check(NSShadow.supportsSecureCoding, "shadows code securely")
    let data = try! NSKeyedArchiver.archivedData(withRootObject: copy, requiringSecureCoding: true)
    let unarchiver = try! NSKeyedUnarchiver(forReadingFrom: data)
    unarchiver.setClass(NSShadow.self, forClassName: "NSShadow")
    let back = unarchiver.decodeObject(of: NSShadow.self, forKey: NSKeyedArchiveRootObjectKey)!
    check(back.shadowOffset == copy.shadowOffset && back.shadowBlurRadius == 4, "a shadow survives archiving")

    let withShadow = drawingCanvas {
        let s = NSShadow()
        s.shadowOffset = CGSize(width: 0, height: -12)
        s.shadowBlurRadius = 0
        s.shadowColor = .black
        s.set()
        NSColor.red.setFill()
        NSRect(x: 20, y: 36, width: 24, height: 20).fill()
    }
    check(pixel(withShadow, 30, 15, is: [255, 0, 0, 255]), "the shape is red")
    check(pixel(withShadow, 30, 32)[0] < 40 && pixel(withShadow, 30, 32)[1] < 40, "the shadow lies below the shape")
}

func runColorListTests() {
    let name = "ServicesTestList\(getpid())"
    let list = NSColorList(name: name)
    check(list.name == name && list.isEditable, "a list has its name and can be edited")
    check(NSColorList(named:name) === list, "a list is found by its name")
    check(NSColorList(named:"NoSuchColorList") == nil, "an unknown name finds nothing")
    list.setColor(.red, forKey: "Red")
    list.setColor(.green, forKey: "Green")
    list.setColor(.blue, forKey: "Gray")
    check(list.allKeys == ["Red", "Green", "Gray"], "keys keep their order")
    list.insertColor(.white, key: "White", at: 1)
    check(list.allKeys == ["Red", "White", "Green", "Gray"], "a color is inserted at the index")
    list.insertColor(.black, key: "Red", at: 0)
    check(list.allKeys == ["Red", "White", "Green", "Gray"], "inserting under a key the list has does not move it")
    check(list.color(withKey: "Red") == NSColor.black, "but replaces its color")
    list.setColor(.yellow, forKey: "White")
    check(list.allKeys.count == 4 && list.color(withKey: "White") == NSColor.yellow, "setting a key replaces its color in place")
    list.removeColor(withKey: "Absent")
    list.removeColor(withKey: "Green")
    check(list.allKeys == ["Red", "White", "Gray"], "a color is removed")
    check(list.color(withKey: "Green") == nil, "a removed key has no color")
    var seen = 0
    let token = NotificationCenter.default.addObserver(forName: Notification.Name("NSColorListDidChangeNotification"), object: list, queue: nil) { _ in seen += 1 }
    list.setColor(.cyan, forKey: "Cyan")
    NotificationCenter.default.removeObserver(token)
    check(seen == 1, "a change is posted")
    let twin = NSColorList(name: name)
    check(twin !== list && NSColorList(named:name) === list, "a second list of the name does not take its place")
    list.removeFile()
    check(NSColorList(named:name) === list, "a list with no file is not removed")
}

func runWindowDepthTests() {
    func best(_ space: NSColorSpaceName, _ bits: Int) -> (Int32, Bool) {
        let (depth, exact) = NSWindow.Depth.bestDepth(colorSpaceName: space, bitsPerSample: bits, bitsPerPixel: 0, isPlanar: false)
        return (depth.rawValue, exact)
    }
    check(best(.calibratedRGB, 0) == (0x208, true) && best(.calibratedRGB, 1) == (0x204, true) && best(.calibratedRGB, 4) == (0x204, true),
          "small RGB samples get 4 bits")
    check(best(.calibratedRGB, 8) == (0x208, true) && best(.calibratedRGB, 16) == (0x210, true) && best(.calibratedRGB, 32) == (0x220, true),
          "RGB depths of 8, 16 and 32 bits")
    check(best(.calibratedRGB, 64) == (0x208, false), "64 bits are not matched")
    check(best(.deviceWhite, 1) == (0x102, true) && best(.deviceWhite, 8) == (0x108, true) && best(.deviceWhite, 9) == (0x108, false), "gray depths")
    check(best(.deviceCMYK, 8) == (0x208, false) && best(.deviceCMYK, 16) == (0x210, false), "CMYK is RGB and never matches")
    check(NSWindow.Depth.twentyfourBitRGB.bitsPerPixel == 24 && NSWindow.Depth.sixtyfourBitRGB.bitsPerSample == 16, "bits of the standard depths")
    check(NSWindow.Depth.onehundredtwentyeightBitRGB.bitsPerPixel == 128, "128 bit RGB")
    check(NSWindow.Depth.twentyfourBitRGB.isPlanar == false, "RGB depths are not planar")
    check(NSWindow.Depth.twentyfourBitRGB.colorSpaceName == .calibratedRGB, "the color space of RGB depths")
    check(NSColorSpaceName.calibratedRGB.numberOfColorComponents == 3 && NSColorSpaceName.deviceCMYK.numberOfColorComponents == 4
          && NSColorSpaceName.calibratedWhite.numberOfColorComponents == 1, "components of color spaces")
    check(NSWindow.Depth.availableDepths.map { $0.rawValue } == [0x108, 0x204, 0x208, 0x210, 0x220], "the available depths")
}

func runImageFileTests() {
    let rep = drawingBitmap(4, 3)
    rep.setColor(NSColor(deviceRed: 1, green: 0, blue: 0, alpha: 1), atX: 0, y: 0)
    rep.setColor(NSColor(deviceRed: 0, green: 0, blue: 1, alpha: 1), atX: 3, y: 2)
    func signature(_ data: Data?) -> [UInt8] { data.map { Array($0.prefix(4)) } ?? [] }
    check(signature(rep.representation(using: .png, properties: [:])) == [0x89, 0x50, 0x4e, 0x47], "a PNG file starts with the PNG signature")
    check(signature(rep.representation(using: .gif, properties: [:])).prefix(3) == [0x47, 0x49, 0x46], "a GIF file starts with GIF")
    check(signature(rep.representation(using: .jpeg, properties: [NSBitmapImageRep.PropertyKey(rawValue: "NSImageCompressionFactor"): 0.5]))[0...1] == [0xff, 0xd8], "a JPEG file starts with its marker")
    let tiff = signature(rep.tiffRepresentation)
    check(tiff == [0x49, 0x49, 0x2a, 0x00] || tiff == [0x4d, 0x4d, 0x00, 0x2a], "a TIFF file starts with its byte order mark")
    let low = rep.representation(using: .jpeg, properties: [NSBitmapImageRep.PropertyKey(rawValue: "NSImageCompressionFactor"): 0.0])!
    let high = rep.representation(using: .jpeg, properties: [NSBitmapImageRep.PropertyKey(rawValue: "NSImageCompressionFactor"): 1.0])!
    check(low.count <= high.count, "a higher JPEG quality is not smaller")

    let png = rep.representation(using: .png, properties: [:])!
    let back = NSBitmapImageRep(data: png)!
    check(back.pixelsWide == 4 && back.pixelsHigh == 3, "a PNG reads back at its size")
    let red = back.colorAt(x: 0, y: 0)!.usingColorSpace(.deviceRGB)!
    check(abs(red.redComponent - 1) < 0.02 && red.blueComponent < 0.02, "a pixel survives a PNG")
    check(NSBitmapImageRep(data: Data([1, 2, 3])) == nil, "bytes that are not an image make no bitmap")
    check(NSBitmapImageRep.imageReps(with: png).count == 1 && NSBitmapImageRep.imageReps(with: Data()).isEmpty, "the bitmaps of image data")
    let image = NSImage(data: png)!
    check(image.size == NSSize(width: 4, height: 3) && image.representations.count == 1, "an image of file data")
    check(signature(image.tiffRepresentation).count == 4 && NSImage(size: NSSize(width: 1, height: 1)).tiffRepresentation == nil, "an image's TIFF is its first bitmap's")
    check(NSImage(data: Data([0])) == nil, "an image of bytes that are no image is nil")
}

func runColorCodingTests() {
    func roundTrip(_ color: NSColor) -> NSColor? {
        let data = try! NSKeyedArchiver.archivedData(withRootObject: color, requiringSecureCoding: true)
        let unarchiver = try! NSKeyedUnarchiver(forReadingFrom: data)
        unarchiver.setClass(NSColor.self, forClassName: "NSColor")
        return unarchiver.decodeObject(of: NSColor.self, forKey: NSKeyedArchiveRootObjectKey)
    }
    func archive(_ color: NSColor) -> [String: Any] {
        let data = try! NSKeyedArchiver.archivedData(withRootObject: color, requiringSecureCoding: true)
        let plist = try! PropertyListSerialization.propertyList(from: data, format: nil) as! [String: Any]
        return (plist["$objects"] as! [Any]).compactMap { $0 as? [String: Any] }.first { $0["NSColorSpace"] != nil }!
    }
    func text(_ value: Any?) -> String {
        (value as? Data).map { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) } ?? (value as? String ?? "")
    }
    check(NSColor.supportsSecureCoding, "colors code securely")
    let calibrated = archive(NSColor(calibratedRed: 1, green: 0.5, blue: 0, alpha: 1))
    check(calibrated["NSColorSpace"] as? Int == 1 && text(calibrated["NSRGB"]) == "1 0.5 0", "calibrated RGB, alpha 1 left off")
    check(text(archive(NSColor(calibratedRed: 1, green: 0.5, blue: 0, alpha: 0.5))["NSRGB"]) == "1 0.5 0 0.5", "alpha is kept when it is not 1")
    let device = archive(NSColor(deviceRed: 0.1, green: 0.2, blue: 0.3, alpha: 1))
    check(device["NSColorSpace"] as? Int == 2 && text(device["NSRGB"]) == "0.1 0.2 0.3", "device RGB")
    let white = archive(NSColor(calibratedWhite: 0.5, alpha: 1))
    check(white["NSColorSpace"] as? Int == 3 && text(white["NSWhite"]) == "0.5", "calibrated white")
    let deviceWhite = archive(NSColor(deviceWhite: 0.25, alpha: 0.5))
    check(deviceWhite["NSColorSpace"] as? Int == 4 && text(deviceWhite["NSWhite"]) == "0.25 0.5", "device white")
    let cmyk = archive(NSColor(deviceCyan: 0.1, magenta: 0.2, yellow: 0.3, black: 0.4, alpha: 1))
    check(cmyk["NSColorSpace"] as? Int == 5 && text(cmyk["NSCMYK"]) == "0.1 0.2 0.3 0.4", "CMYK")
    let srgbArchive = archive(NSColor(srgbRed: 0.1, green: 0.2, blue: 0.3, alpha: 1))
    check(text(srgbArchive["NSComponents"]) == "0.1 0.2 0.3 1" && srgbArchive["NSCustomColorSpace"] != nil, "an sRGB color keeps its components and space")
    let catalog = archive(NSColor.systemBlue)
    check(catalog["NSColorSpace"] as? Int == 6 && catalog["NSCatalogName"] != nil && catalog["NSColorName"] != nil && catalog["NSColor"] != nil, "a catalog color is written by name")

    for color in [NSColor(calibratedRed: 1, green: 0.5, blue: 0, alpha: 0.5), NSColor(deviceRed: 0.1, green: 0.2, blue: 0.3, alpha: 1),
                  NSColor(calibratedWhite: 0.5, alpha: 1), NSColor(deviceWhite: 0.25, alpha: 0.5),
                  NSColor(deviceCyan: 0.1, magenta: 0.2, yellow: 0.3, black: 0.4, alpha: 1), NSColor(srgbRed: 0.1, green: 0.2, blue: 0.3, alpha: 1)] {
        if let back = roundTrip(color) {
            check(back.colorSpace.localizedName == color.colorSpace.localizedName && abs(back.alphaComponent - color.alphaComponent) < 1e-6, "a color comes back in its space")
            check(near(srgb(back), srgb(color), 1e-6), "and with its components: \(color)")
        } else {
            check(false, "a color survives archiving: \(color)")
        }
    }
    check(roundTrip(NSColor.systemBlue)?.isEqual(NSColor.systemBlue) == true, "a catalog color comes back as the same catalog color")
}

func runColorListFileTests() {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("colorlists\(getpid())")
    try! FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let list = NSColorList(name: "FileList\(getpid())")
    list.setColor(NSColor(calibratedRed: 1, green: 0, blue: 0, alpha: 1), forKey: "Red")
    list.setColor(NSColor(deviceWhite: 0.5, alpha: 1), forKey: "Gray")
    list.setColor(NSColor(srgbRed: 0, green: 1, blue: 0, alpha: 1), forKey: "Green")
    let file = directory.appendingPathComponent("Probe.clr")
    check((try? list.write(to: file)) != nil, "a list is written")
    let read = NSColorList(name: "Other", fromFile: file.path)
    check(read?.allKeys == ["Red", "Gray", "Green"] && read?.name == "Other", "a list is read back with its keys in order")
    check(read?.color(withKey: "Gray") == NSColor(deviceWhite: 0.5, alpha: 1), "a color is read back")
    check(NSColorList(name: "Z", fromFile: directory.appendingPathComponent("none.clr").path) == nil, "a missing file makes no list")
    try! Data([1, 2, 3]).write(to: directory.appendingPathComponent("bad.clr"))
    check(NSColorList(name: "Z", fromFile: directory.appendingPathComponent("bad.clr").path) == nil, "a file that is not a list makes none")
    check(list.write(toFile: directory.appendingPathComponent("Two.clr").path), "a list is written to a path")
    list.removeFile()
    let named = NSColorList(name: "NoFile")
    check(named.allKeys.isEmpty, "a list with no file is empty")
}

func runPasteboardTests() {
    func names(_ types: [NSPasteboard.PasteboardType]?) -> [String] { (types ?? []).map { $0.rawValue } }
    let p = NSPasteboard.withUniqueName()
    check(p.changeCount == 0 && names(p.types).isEmpty && p.pasteboardItems?.isEmpty == true, "a new pasteboard is empty")
    check(p.clearContents() == 1 && p.changeCount == 1, "clearing counts a change")
    check(p.setString("hi", forType: .string) && p.changeCount == 1, "setting a type makes an item without a change")
    check(names(p.types) == ["public.utf8-plain-text", "NSStringPboardType"], "a string comes with its older name")
    check(p.string(forType: .string) == "hi" && p.data(forType: .string)?.count == 2 && p.string(forType: .rtf) == nil, "the string is read back")
    check(p.string(forType: NSPasteboard.PasteboardType("NSStringPboardType")) == "hi", "and by its older name")
    check(p.declareTypes([.string, .tiff], owner: nil) == 2, "declaring clears and counts")
    check(names(p.types) == ["public.utf8-plain-text", "NSStringPboardType", "public.tiff", "NeXT TIFF v4.0 pasteboard type"], "declared types with older names")
    check(p.string(forType: .string) == nil, "declared data is not there until it is set")
    check(p.setData(Data([1, 2]), forType: .png) && names(p.types).suffix(2) == ["public.png", "Apple PNG pasteboard type"], "an undeclared type is added")
    check(p.addTypes([.rtf], owner: nil) == 2 && names(p.types).contains("NeXT Rich Text Format v1.0 pasteboard type"), "adding does not count a change")
    check(p.availableType(from: [.pdf, .tiff, .string]) == .tiff, "the first of the given types that is there")
    let list = NSPasteboard.PasteboardType("x.plist")
    check(p.setPropertyList(["a", 1], forType: list) && (p.propertyList(forType: list) as? [Any])?.count == 2, "a property list is kept")
    check(p.data(forType: list)?.starts(with: Array("bplist00".utf8)) == true, "in binary form")

    _ = p.clearContents()
    check(p.writeObjects(["alpha" as NSString, NSURL(fileURLWithPath: "/tmp/x")]), "objects are written")
    check(p.pasteboardItems?.count == 2 && p.changeCount == 3, "an item for each, with no change counted")
    check(names(p.types).contains("public.file-url") && names(p.pasteboardItems![0].types) == ["public.utf8-plain-text"], "items have their own types")
    check((p.readObjects(forClasses: [NSString.self], options: nil) as? [String]) == ["alpha"], "strings are read")
    check((p.readObjects(forClasses: [NSURL.self], options: nil) as? [URL])?.first?.path == "/tmp/x", "URLs are read")
    check(p.readObjects(forClasses: [NSImage.self], options: nil)?.isEmpty ?? true, "nothing for a class there is no data for")
    check(p.canReadObject(forClasses: [NSString.self], options: nil), "strings can be read")
    check(p.canReadItem(withDataConformingToTypes: ["public.text"]) && !p.canReadItem(withDataConformingToTypes: ["public.image"]), "types that conform")
    let first = p.pasteboardItems![0]
    check(p.index(of: first) == 0 && p.index(of: NSPasteboardItem()) == UInt(NSNotFound), "the index of an item")
    check(p.pasteboardItems![0] === first, "an item is the same object each time")
    _ = p.writeObjects([NSString]())
    check(p.pasteboardItems?.count == 2, "writing nothing adds nothing")

    let item = NSPasteboardItem()
    check(item.types.isEmpty && item.setString("s", forType: .string) && item.setData(Data([9]), forType: .png), "an item takes types")
    check(item.types == [.string, .png] && item.string(forType: .string) == "s" && item.data(forType: .tiff) == nil, "and gives them back")
    check(item.setString("t", forType: .string) && item.types == [.string, .png, .string], "a type set again is listed again")
    check(item.string(forType: .string) == "t", "with the new data")
    _ = p.clearContents()
    check(p.writeObjects([item]) && p.pasteboardItems?.count == 1 && p.pasteboardItems![0] === item, "an item written is the item read")
    check(p.string(forType: .string) == "t", "with its data")

    final class Owner: NSObject {
        var asked: [String] = []
        @objc func pasteboard(_ pasteboard: NSPasteboard, provideDataForType type: NSPasteboard.PasteboardType) {
            asked.append(type.rawValue)
            _ = pasteboard.setString("lazy", forType: type)
        }
    }
    let owner = Owner()
    _ = p.declareTypes([.string], owner: owner)
    check(owner.asked.isEmpty && p.string(forType: .string) == "lazy" && owner.asked == ["public.utf8-plain-text"], "the owner supplies data when it is asked for")

    check(NSPasteboard(name: NSPasteboard.Name("x")) === NSPasteboard(name: NSPasteboard.Name("x")), "a name gives one pasteboard")
    check(NSPasteboard.withUniqueName() !== NSPasteboard.withUniqueName(), "unique names differ")
    check(NSPasteboard.general.name.rawValue == "Apple CFPasteboard general" && NSPasteboard.general === NSPasteboard.general, "the general pasteboard")
}

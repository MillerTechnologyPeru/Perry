import AppKit
import Foundation

// Images, representations and fonts. Values marked QUIRK were read from the
// system's AppKit (macOS 27.0.1) through its public API.

func runImageTests() {
    // NSImage
    let empty = NSImage()
    check(empty.size == .zero && empty.name() == nil && !empty.isTemplate && empty.representations.isEmpty, "an empty image has no size, name or reps")
    check(!empty.isValid, "an image with no size and no reps is not valid")
    let sized = NSImage(size: NSSize(width: 8, height: 6))
    check(sized.isValid && sized.alignmentRect == NSRect(x: 0, y: 0, width: 8, height: 6), "a sized image is valid and aligns on its whole")
    check(sized.setName(NSImage.Name("tunki.a")), "a name can be set")
    check(NSImage(named:NSImage.Name("tunki.a")) === sized, "a named image is found")
    check(NSImage(named:NSImage.Name("tunki.none")) == nil, "an unknown name finds nothing")
    check(!NSImage(size: NSSize(width: 1, height: 1)).setName(NSImage.Name("tunki.a")), "a name taken by another image is refused")
    check(sized.setName(NSImage.Name("tunki.a")), "naming an image again with its name is fine")
    check(sized.setName(NSImage.Name("tunki.b")) && NSImage(named:NSImage.Name("tunki.a")) == nil && NSImage(named:NSImage.Name("tunki.b")) === sized, "renaming frees the old name")
    check(sized.setName(nil) && NSImage(named:NSImage.Name("tunki.b")) == nil, "a nil name removes it")
    // QUIRK: an empty name is accepted and read back, but is never found by lookup (macOS 27.0.1, NSImage.setName(NSImage.Name(""))); pinned here.
    let emptyName = NSImage(size: NSSize(width: 1, height: 1))
    check(emptyName.setName(NSImage.Name("")) && emptyName.name() == NSImage.Name("") && NSImage(named:NSImage.Name("")) == nil, "QUIRK: an empty name is kept but not looked up")

    let rep = NSImageRep()
    check(rep.size == .zero && rep.pixelsWide == 0 && rep.pixelsHigh == 0 && rep.bitsPerSample == 0 && !rep.hasAlpha && !rep.isOpaque, "a plain rep is empty")
    check(rep.colorSpaceName.rawValue == "NSCalibratedRGBColorSpace", "the plain rep's color space is calibrated RGB")
    let adopting = NSImage()
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 4, pixelsHigh: 3, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .calibratedRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    adopting.addRepresentation(bitmap)
    check(adopting.size == NSSize(width: 4, height: 3) && adopting.isValid, "an empty image adopts the first rep's size")
    sized.addRepresentation(bitmap)
    check(sized.size == NSSize(width: 8, height: 6), "a sized image keeps its size")
    sized.addRepresentation(bitmap)
    check(sized.representations.count == 2, "the same rep can be added twice")
    sized.removeRepresentation(bitmap)
    check(sized.representations.count == 1, "removing takes one")
    sized.removeRepresentation(bitmap)
    check(sized.representations.isEmpty && sized.size == NSSize(width: 8, height: 6), "removing all keeps the size")

    // NSBitmapImageRep
    // QUIRK: row lengths are rounded up to 32 bytes when left to the system (macOS 27.0.1).
    check(bitmap.bytesPerRow == 32 && bitmap.bitsPerPixel == 32 && bitmap.bytesPerPlane == 96 && bitmap.numberOfPlanes == 1 && !bitmap.isPlanar, "layout of a 4x3 RGBA bitmap")
    check(bitmap.hasAlpha && bitmap.isOpaque, "QUIRK: a bitmap with alpha is still marked opaque by default")
    check(bitmap.size == NSSize(width: 4, height: 3) && bitmap.bitmapFormat.isEmpty, "size and format")
    check((0..<96).allSatisfy { bitmap.bitmapData![$0] == 0 }, "the buffer starts zeroed")
    func rowBytes(_ w: Int, spp: Int = 4, bps: Int = 8, alpha: Bool = true, space: NSColorSpaceName = .calibratedRGB) -> Int? {
        NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: 1, bitsPerSample: bps, samplesPerPixel: spp, hasAlpha: alpha, isPlanar: false, colorSpaceName: space, bytesPerRow: 0, bitsPerPixel: 0)?.bytesPerRow
    }
    check([1, 8, 9, 16, 17, 33].map { rowBytes($0) } == [32, 32, 64, 64, 96, 160], "row bytes round up to 32")
    check(rowBytes(11, spp: 3, alpha: false) == 64 && rowBytes(5, bps: 16) == 64, "row bytes of RGB and 16 bit")
    check(rowBytes(0) == nil && rowBytes(4, bps: 3) == nil && rowBytes(4, spp: 5) == nil, "bad numbers give nil")
    let planar = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 4, pixelsHigh: 2, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: true, colorSpaceName: .calibratedRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    check(planar.isPlanar && planar.numberOfPlanes == 4 && planar.bitsPerPixel == 8 && planar.bytesPerRow == 32 && planar.bytesPerPlane == 64, "planar layout")
    var planes = [UnsafeMutablePointer<UInt8>?](repeating: nil, count: 5)
    planar.getBitmapDataPlanes(&planes)
    check(planes[0] != nil && planes[3] != nil && planes[4] == nil, "four planes and a nil")
    let honored = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 4, pixelsHigh: 2, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .calibratedRGB, bytesPerRow: 48, bitsPerPixel: 32)!
    check(honored.bytesPerRow == 48, "an explicit row length is kept")
    let alphaFirst = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 2, pixelsHigh: 1, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .calibratedRGB, bitmapFormat: .alphaFirst, bytesPerRow: 0, bitsPerPixel: 0)!
    check(alphaFirst.bitmapFormat == .alphaFirst, "the format is kept")

    // QUIRK: samples are truncated, not rounded, and colors read back un-premultiplied (macOS 27.0.1).
    bitmap.setColor(NSColor(calibratedRed: 1, green: 0.5, blue: 0, alpha: 1), atX: 1, y: 1)
    var px = [UInt](repeating: 0, count: 4)
    bitmap.getPixel(&px, atX: 1, y: 1)
    check(px == [255, 127, 0, 255], "an opaque color is stored truncated")
    bitmap.setColor(NSColor(calibratedRed: 1, green: 0.5, blue: 0, alpha: 0.5), atX: 2, y: 1)
    bitmap.getPixel(&px, atX: 2, y: 1)
    check(px == [127, 63, 0, 127], "a half transparent color is stored premultiplied")
    let back = bitmap.colorAt(x: 2, y: 1)!
    check(abs(back.greenComponent - 63.0 / 127.0) < 1e-6 && abs(back.alphaComponent - 127.0 / 255.0) < 1e-6, "colorAt un-premultiplies")
    check(bitmap.colorAt(x: 4, y: 0) == nil && bitmap.colorAt(x: 0, y: -1) == nil, "outside gives nil")
    bitmap.setColor(.red, atX: 9, y: 9)
    var raw: [UInt] = [1, 2, 3, 4]
    bitmap.setPixel(&raw, atX: 0, y: 0)
    bitmap.getPixel(&px, atX: 0, y: 0)
    check(px == [1, 2, 3, 4], "raw samples round trip")
    let rgb = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 2, pixelsHigh: 1, bitsPerSample: 8, samplesPerPixel: 3, hasAlpha: false, isPlanar: false, colorSpaceName: .calibratedRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rgb.setColor(NSColor(calibratedRed: 0.2, green: 0.4, blue: 0.6, alpha: 1), atX: 0, y: 0)
    var px3 = [UInt](repeating: 0, count: 3)
    rgb.getPixel(&px3, atX: 0, y: 0)
    check(px3 == [51, 102, 153], "RGB without alpha")
    let gray = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 2, pixelsHigh: 1, bitsPerSample: 8, samplesPerPixel: 1, hasAlpha: false, isPlanar: false, colorSpaceName: .calibratedWhite, bytesPerRow: 0, bitsPerPixel: 0)!
    gray.setColor(NSColor(calibratedWhite: 0.5, alpha: 1), atX: 1, y: 0)
    var px1 = [UInt](repeating: 0, count: 1)
    gray.getPixel(&px1, atX: 1, y: 0)
    check(px1 == [127], "gray")
    let wide = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 2, pixelsHigh: 1, bitsPerSample: 16, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .calibratedRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    wide.setColor(NSColor(calibratedRed: 1, green: 0, blue: 0, alpha: 1), atX: 0, y: 0)
    var px16 = [UInt](repeating: 0, count: 4)
    wide.getPixel(&px16, atX: 0, y: 0)
    check(px16 == [0xffff, 0, 0, 0xffff], "16 bit red")

    // NSFont
    let font = NSFont.systemFont(ofSize: 13)
    check(font.pointSize == 13 && font.fontName == ".AppleSystemUIFont", "the system font")
    check(abs(font.ascender - 12.568359375) < 1e-9 && abs(font.descender + 2.7421875) < 1e-9 && font.leading == 0, "QUIRK: system 13 point metrics as the system reports them")
    check(abs(font.capHeight - 9.15966796875) < 1e-9 && abs(font.xHeight - 6.8427734375) < 1e-9, "cap and x height")
    check(abs(NSFont.systemFont(ofSize: 26).ascender - 2 * font.ascender) < 1e-9, "metrics scale linearly")
    check(NSFont.systemFont(ofSize: 0).pointSize == 13, "QUIRK: size 0 is the standard size")
    check(NSFont.boldSystemFont(ofSize: 13).fontName == ".AppleSystemUIFontBold", "bold name")
    check(NSFont.monospacedSystemFont(ofSize: 12, weight: .regular).isFixedPitch, "mono is fixed pitch")
    check(NSFont.monospacedSystemFont(ofSize: 12, weight: .regular).fontName == ".AppleSystemUIFontMonospaced-Regular", "mono name")
    check(!font.isFixedPitch, "system is proportional")
    check(NSFont.systemFontSize == 13 && NSFont.smallSystemFontSize == 11 && NSFont.labelFontSize == 10, "standard sizes")
    check(NSFont.systemFontSize(for: .small) == 11 && NSFont.systemFontSize(for: .mini) == 9, "sizes by control size")
    check(NSFont(name: "NoSuchFont-Xyz", size: 12) == nil, "an unknown name gives nil")
    check(NSFont.systemFont(ofSize: 13) == font && font.withSize(14) != font, "equality is by name and size")
    check(NSFont.userFont(ofSize: 0)?.fontName == "Helvetica", "the user font is Helvetica")
    check(NSFont.userFixedPitchFont(ofSize: 0)?.fontName == "Menlo-Regular", "the fixed pitch user font is Menlo")
    check(NSFont.systemFont(ofSize: 13, weight: .heavy).fontName == ".AppleSystemUIFontHeavy", "weights are named by the nearest ceiling")
}

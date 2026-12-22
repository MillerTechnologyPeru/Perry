import AppKit
import CoreGraphics
import Foundation

// PDF, EPS, cached and custom image representations, and the system's
// named images. The values were read back from the system's own AppKit on
// macOS 27.0.1 with the same calls.

/// Two pages: 200 by 100 points, then 50 by 60 points at (10, 20).
private func twoPagePDF() -> Data {
    let data = NSMutableData()
    var first = CGRect(x: 0, y: 0, width: 200, height: 100)
    guard let consumer = CGDataConsumer(data: data), let context = CGContext(consumer: consumer, mediaBox: &first, nil) else { return Data() }
    context.beginPDFPage(nil)
    context.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
    context.fill(first)
    context.endPDFPage()
    var second = CGRect(x: 10, y: 20, width: 50, height: 60)
    let box = NSData(bytes: &second, length: MemoryLayout<CGRect>.size)
    context.beginPDFPage([kCGPDFContextMediaBox as String: box] as CFDictionary)
    context.endPDFPage()
    context.closePDF()
    return data as Data
}

/// The image of a name, asked for through the runtime.
private func namedImage(_ name: String) -> NSImage? {
    NSImage.perform(NSSelectorFromString("imageNamed:"), with: name)?.takeUnretainedValue() as? NSImage
}

private final class RepDrawer: NSObject {
    var calls = 0
    @objc func drawRep(_ rep: NSCustomImageRep) { calls += 1 }
}

func runImageRepTests() {
    let data = twoPagePDF()
    guard let pdf = NSPDFImageRep(data: data) else {
        check(false, "a PDF representation is made")
        return
    }
    check(pdf.pageCount == 2 && pdf.currentPage == 0 && pdf.pdfRepresentation == data, "a PDF's pages")
    check(pdf.bounds == NSRect(x: 0, y: 0, width: 200, height: 100) && pdf.size == NSSize(width: 200, height: 100), "the first page's box")
    check(pdf.pixelsWide == 0 && pdf.pixelsHigh == 0 && pdf.bitsPerSample == 0 && !pdf.hasAlpha && !pdf.isOpaque, "a PDF has no pixels")
    pdf.currentPage = 1
    check(pdf.bounds == NSRect(x: 0, y: 0, width: 50, height: 60) && pdf.size == NSSize(width: 50, height: 60), "the second page's box, at the origin")
    pdf.currentPage = 5
    pdf.currentPage = -1
    check(pdf.currentPage == 1, "a page that is not there is ignored")
    let notPDF = NSPDFImageRep(data: Data([1, 2, 3]))
    check(notPDF != nil && notPDF?.pageCount == 0 && notPDF?.size == .zero, "data that is not PDF makes an empty representation")
    let made = NSPDFImageRep.perform(NSSelectorFromString("imageRepWithData:"), with: data)?.takeUnretainedValue() as? NSPDFImageRep
    check(made?.pageCount == 2, "the class method makes one too")

    let eps = "%!PS-Adobe-3.0 EPSF-3.0\n%%BoundingBox: 0 0 10 10\n".data(using: .ascii) ?? Data()
    let epsClass: AnyClass? = NSClassFromString("NSEPSImageRep")
    let epsRep = (epsClass as? NSObject.Type)?.perform(NSSelectorFromString("imageRepWithData:"), with: eps)
    check(epsRep == nil, "no EPS representation is made")

    var rects: [NSRect] = []
    let custom = NSCustomImageRep(size: NSSize(width: 20, height: 10), flipped: false) { rect in
        rects.append(rect)
        return true
    }
    check(custom.size == NSSize(width: 20, height: 10) && custom.pixelsWide == 0 && !custom.hasAlpha && custom.bitsPerSample == 0,
          "a custom representation's numbers")
    check(custom.drawingHandler != nil && custom.drawSelector == nil && custom.delegate == nil, "a block representation")
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 40, pixelsHigh: 20, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                  isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = bitmap.flatMap { NSGraphicsContext(bitmapImageRep: $0) }
    check(custom.draw() && rects == [NSRect(x: 0, y: 0, width: 20, height: 10)], "the block draws its own rectangle")
    rects = []
    check(custom.draw(in: NSRect(x: 0, y: 0, width: 40, height: 20)) && rects == [NSRect(x: 0, y: 0, width: 20, height: 10)],
          "drawn larger, the block still gets its own rectangle")
    let drawer = RepDrawer()
    let bySelector = NSCustomImageRep(draw: #selector(RepDrawer.drawRep(_:)), delegate: drawer)
    check(bySelector.size == .zero && bySelector.drawSelector == #selector(RepDrawer.drawRep(_:)) && bySelector.delegate === drawer
          && bySelector.drawingHandler == nil, "a delegate representation")
    check(bySelector.draw() && drawer.calls == 1, "the delegate draws")
    check(pdf.draw(), "a PDF page draws")
    NSGraphicsContext.restoreGraphicsState()

    let cachedClass = NSClassFromString("NSCachedImageRep") as? NSImageRep.Type
    check(cachedClass != nil, "the cached representation class is there")

    for (name, size, template) in [("NSAddTemplate", NSSize(width: 18, height: 17), true), ("NSCaution", NSSize(width: 32, height: 32), false),
                                   ("NSActionTemplate", NSSize(width: 20, height: 20), true), ("NSStatusAvailable", NSSize(width: 16, height: 16), false)] {
        let image = namedImage(name)
        check(image?.size == size && image?.isTemplate == template, "the system image \(name)")
        check(image != nil && namedImage(name) === image && image?.name() == NSImage.Name(name), "\(name) is registered")
    }
    check(namedImage("NSBogusThing") == nil && namedImage("Bogus") == nil, "names that are not the system's")
}

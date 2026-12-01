import CCairo
import Cairo
import CPerryGeometry
import Glibc
import PerryObjCInterop

// PDF contexts: Cairo's PDF surface, written to a file of its own, whose
// bytes go to the context's data consumer when it is closed (or released).
// Each page is drawn from a fresh graphics state, as on macOS, at the
// page's media box (the context's, unless the page gives one), its origin
// where the box's is; what is drawn outside a page is not drawn. The
// document's title, author, subject, creator and keywords are its
// metadata. Bitmap contexts' pages begin and end with nothing to do.

final class PDFWriter {
    let path: String
    let surface: Cairo.Surface.PDF
    let consumer: Ref
    let mediaBox: CGRect
    private(set) var pageOpen = false
    private(set) var closed = false

    init?(consumer: Ref, mediaBox: CGRect) {
        mkdir(Fonts.directory, 0o755)
        var template = Array((Fonts.directory + "/perry-pdf-XXXXXX").utf8CString)
        let file = mkstemp(&template)
        guard file >= 0 else { return nil }
        Glibc.close(file)
        path = String(cString: template)
        guard let surface = try? Cairo.Surface.PDF(filename: path, width: Double(mediaBox.size.width), height: Double(mediaBox.size.height)) else {
            unlink(path)
            return nil
        }
        self.surface = surface
        self.consumer = ObjCRuntime.retain(consumer)!
        self.mediaBox = mediaBox
    }

    deinit {
        close()
        ObjCRuntime.release(consumer)
    }

    /// A canvas for a page of the box, its origin the box's.
    func beginPage(_ box: CGRect?) -> Canvas? {
        guard !closed else { return nil }
        let box = box ?? mediaBox
        let width = max(1, Int(box.size.width.rounded())), height = max(1, Int(box.size.height.rounded()))
        surface.withUnsafePointer { cairo_pdf_surface_set_size($0, Double(width), Double(height)) }
        guard let canvas = Canvas(surface: surface, width: width, height: height) else { return nil }
        canvas.translate(-Double(box.origin.x), -Double(box.origin.y))
        pageOpen = true
        return canvas
    }

    func endPage(_ canvas: Canvas) {
        guard pageOpen else { return }
        canvas.flush()
        surface.withUnsafePointer { cairo_surface_show_page($0) }
        pageOpen = false
    }

    func setMetadata(_ key: cairo_pdf_metadata_t, _ value: String) {
        surface.withUnsafePointer { cairo_pdf_surface_set_metadata($0, key, value) }
    }

    /// Finishes the document and hands its bytes to the consumer.
    func close() {
        guard !closed else { return }
        closed = true
        pageOpen = false
        surface.finish()
        if let bytes = NSData.make(contentsOfFile: path)?.array { DataConsumers.state(consumer)?.write(bytes) }
        unlink(path)
    }
}

/// kCGPDFContextMediaBox's data: a CGRect.
private func rect(_ data: NSObject?) -> CGRect? {
    guard let data, data.sendPDFDataLength() >= UInt(MemoryLayout<CGRect>.size), let bytes = data.sendPDFDataBytes() else { return nil }
    return bytes.loadUnaligned(as: CGRect.self)
}

extension NSObject {
    @ObjCMethod("bytes") func sendPDFDataBytes() -> UnsafeRawPointer?
    @ObjCMethod("length") func sendPDFDataLength() -> UInt
    @ObjCMethod("objectForKey:") func sendPDFInfo(forKey key: String) -> NSObject?
}

/// A PDF context of the media box (US Letter, 612 by 792 points, when there
/// is none) writing to the consumer.
@c(_CGPDFContextCreate)
public func CGPDFContextCreate(_ consumer: Ref?, _ mediaBox: UnsafePointer<CGRect>?, _ auxiliaryInfo: Ref?) -> Ref? {
    guard let consumer, DataConsumers.state(consumer) != nil else { return nil }
    let box = mediaBox?.pointee ?? CGRect(origin: CGPoint(x: 0, y: 0), size: CGSize(width: 612, height: 792))
    guard box.size.width > 0, box.size.height > 0, let writer = PDFWriter(consumer: consumer, mediaBox: box),
          let canvas = Canvas(surface: writer.surface, width: max(1, Int(box.size.width.rounded())),
                              height: max(1, Int(box.size.height.rounded()))) else { return nil }
    let space = CGColorSpaceCreateDeviceRGB()
    defer { ObjCRuntime.release(space) }
    if let info = auxiliaryInfo.map(NSObject.init) {
        let fields: [(String, cairo_pdf_metadata_t)] = [("kCGPDFContextTitle", CAIRO_PDF_METADATA_TITLE),
                                                        ("kCGPDFContextAuthor", CAIRO_PDF_METADATA_AUTHOR),
                                                        ("kCGPDFContextSubject", CAIRO_PDF_METADATA_SUBJECT),
                                                        ("kCGPDFContextCreator", CAIRO_PDF_METADATA_CREATOR),
                                                        ("kCGPDFContextKeywords", CAIRO_PDF_METADATA_KEYWORDS)]
        for (key, field) in fields {
            if let value = info.sendPDFInfo(forKey: key) { writer.setMetadata(field, String(objCArgument: value.objcObject)) }
        }
    }
    let state = ContextState(pdf: writer, canvas: canvas, space: space)
    return makeObject(CGContextObject.objCClass, CGContextObject.states, state)
}

@c(_CGPDFContextCreateWithURL)
public func CGPDFContextCreateWithURL(_ url: Ref?, _ mediaBox: UnsafePointer<CGRect>?, _ auxiliaryInfo: Ref?) -> Ref? {
    guard let consumer = CGDataConsumerCreateWithURL(url) else { return nil }
    defer { ObjCRuntime.release(consumer) }
    return CGPDFContextCreate(consumer, mediaBox, auxiliaryInfo)
}

private func beginPage(_ context: Ref?, _ box: CGRect?) {
    guard let state = Contexts.state(context), let writer = state.pdf else { return }
    if writer.pageOpen { writer.endPage(state.canvas) }
    if let canvas = writer.beginPage(box) { state.canvas = canvas }
}

private func endPage(_ context: Ref?) {
    guard let state = Contexts.state(context), let writer = state.pdf else { return }
    writer.endPage(state.canvas)
}

/// A page of the box, else the context's.
@c(_CGContextBeginPage)
public func CGContextBeginPage(_ context: Ref?, _ mediaBox: UnsafePointer<CGRect>?) { beginPage(context, mediaBox?.pointee) }

@c(_CGContextEndPage) public func CGContextEndPage(_ context: Ref?) { endPage(context) }

/// A page of the info's kCGPDFContextMediaBox, else the context's.
@c(_CGPDFContextBeginPage)
public func CGPDFContextBeginPage(_ context: Ref?, _ pageInfo: Ref?) {
    beginPage(context, rect(pageInfo.flatMap { NSObject($0).sendPDFInfo(forKey: "MediaBox") }))
}

@c(_CGPDFContextEndPage) public func CGPDFContextEndPage(_ context: Ref?) { endPage(context) }

/// Ends the page drawn on, and hands the document to the consumer; the
/// context draws no more.
@c(_CGPDFContextClose)
public func CGPDFContextClose(_ context: Ref?) {
    guard let state = Contexts.state(context), let writer = state.pdf else { return }
    if writer.pageOpen { writer.endPage(state.canvas) }
    writer.close()
}

@ObjCConstants
enum PDFContextKeys {
    static let kCGPDFContextMediaBox = "MediaBox"
    static let kCGPDFContextCropBox = "CropBox"
    static let kCGPDFContextBleedBox = "BleedBox"
    static let kCGPDFContextTrimBox = "TrimBox"
    static let kCGPDFContextArtBox = "ArtBox"
    static let kCGPDFContextTitle = "kCGPDFContextTitle"
    static let kCGPDFContextAuthor = "kCGPDFContextAuthor"
    static let kCGPDFContextSubject = "kCGPDFContextSubject"
    static let kCGPDFContextKeywords = "kCGPDFContextKeywords"
    static let kCGPDFContextCreator = "kCGPDFContextCreator"
}

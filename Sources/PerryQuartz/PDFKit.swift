import CPerryGeometry
import PerryObjCInterop

// PDFKit's document and page objects over CoreGraphics, with an AppKit view
// that displays the current page.

typealias Ref = UnsafeMutableRawPointer
#if arch(i386) || arch(arm) || arch(powerpc)
typealias CGFloat = Float
#else
typealias CGFloat = Double
#endif

extension CGSize: ObjCScalar {
    public static var objCTypeEncoding: String {
        MemoryLayout<CGFloat>.size == 4 ? "{CGSize=ff}" : "{CGSize=dd}"
    }
    #if arch(powerpc)
    public static var objCReturnsIndirectly: Bool { true }
    #endif
}

extension CGRect: ObjCScalar {
    public static var objCTypeEncoding: String {
        MemoryLayout<CGFloat>.size == 4 ? "{CGRect={CGPoint=ff}{CGSize=ff}}" : "{CGRect={CGPoint=dd}{CGSize=dd}}"
    }
    #if arch(i386) || arch(powerpc)
    public static var objCReturnsIndirectly: Bool { true }
    #endif
}

enum PDFGraphics {
    nonisolated(unsafe) static var lookup: ((String) -> UnsafeMutableRawPointer?)?

    static func function<T>(_ name: String, as type: T.Type) -> T? {
        lookup?(name).map { unsafeBitCast($0, to: type) }
    }

    static func unary(_ name: String, _ value: Ref?) -> Ref? {
        function(name, as: (@convention(c) (Ref?) -> Ref?).self)?(value)
    }
}

enum PDFNotifications {
    static let PDFDocumentDidUnlockNotification = "PDFDocumentDidUnlockNotification"
    static let PDFViewChangedHistoryNotification = "PDFViewChangedHistoryNotification"
    static let PDFViewPageChangedNotification = "PDFViewPageChangedNotification"
    static let PDFViewScaleChangedNotification = "PDFViewScaleChangedNotification"
}

@ObjCWrapper("NSNotificationCenter")
class PDFNotificationCenter: NSObject {
    @ObjCClassMethod("defaultCenter") static func defaultCenter() -> PDFNotificationCenter
    @ObjCMethod("postNotificationName:object:") func post(_ name: String, object: NSObject)
}

@ObjCWrapper("NSImage")
class PDFImage: NSObject {
    @ObjCMethod("initWithCGImage:size:") func initialize(image: UnsafeMutableRawPointer, size: CGSize) -> PDFImage?
    @ObjCMethod("drawInRect:") func draw(in rect: CGRect)
}

@ObjCWrapper("NSColor")
class PDFColor: NSObject {
    @ObjCClassMethod("whiteColor") static func paper() -> PDFColor
    @ObjCMethod("setFill") func setFill()
}

@ObjCWrapper("NSBezierPath")
class PDFPath: NSObject {
    @ObjCClassMethod("fillRect:") static func fill(_ rect: CGRect)
}

@ObjCWrapper("NSView")
class PDFHostView: NSResponder {
    @ObjCMethod("bounds") func bounds() -> CGRect
    @ObjCMethod("setNeedsDisplay:") func setNeedsDisplay(_ display: Bool)
    @ObjCMethod("goToPage:") func sendGoToPage(_ page: PDFPage)
}

@ObjCClass("PDFDocument")
class PDFDocument: NSObject {
    private var reference: NSObject?
    private var pages: [Int: PDFPage] = [:]
    private var url: NSObject?
    private var data: NSObject?
    private var delegateObject: UnsafeMutableRawPointer?

    @ObjCMethod("init") required override init() { super.init() }

    @ObjCMethod("initWithURL:")
    init?(url: NSObject?) {
        guard let ref = PDFGraphics.unary("_CGPDFDocumentCreateWithURL", url?.objcObject) else { return nil }
        super.init()
        reference = NSObject(objcObject: ref, ownership: .adopt)
        self.url = url
    }

    @ObjCMethod("initWithData:")
    init?(data: NSObject?) {
        guard let provider = PDFGraphics.unary("_CGDataProviderCreateWithCFData", data?.objcObject) else { return nil }
        defer { ObjCRuntime.release(provider) }
        guard let ref = PDFGraphics.unary("_CGPDFDocumentCreateWithProvider", provider) else { return nil }
        super.init()
        reference = NSObject(objcObject: ref, ownership: .adopt)
        self.data = data
    }

    @ObjCMethod("documentURL") func documentURL() -> NSObject? { url }
    @ObjCMethod("dataRepresentation") func dataRepresentation() -> NSObject? { data }
    @ObjCMethod("documentRef") func documentRef() -> UnsafeMutableRawPointer? { reference?.objcObject }

    @ObjCMethod("pageCount")
    func pageCount() -> Int {
        PDFGraphics.function("_CGPDFDocumentGetNumberOfPages", as: (@convention(c) (Ref?) -> Int).self)?(reference?.objcObject) ?? 0
    }

    @ObjCMethod("pageAtIndex:")
    func page(at index: Int) -> PDFPage? {
        if let page = pages[index] { return page }
        guard index >= 0, index < pageCount(),
              let ref = PDFGraphics.function("_CGPDFDocumentGetPage", as: (@convention(c) (Ref?, Int) -> Ref?).self)?(reference?.objcObject, index + 1) else { return nil }
        let page = PDFPage()
        page.owner = self
        page.reference = NSObject(ref)
        page.index = index
        pages[index] = page
        return page
    }

    @ObjCMethod("indexForPage:") func index(for page: PDFPage?) -> Int {
        guard let page, page.owner === self else { return Int.max }
        return page.index
    }
    @ObjCMethod("setDelegate:") func setDelegate(_ delegate: NSObject?) { delegateObject = delegate?.objcObject }
    @ObjCMethod("delegate") func delegate() -> NSObject? { delegateObject.map(NSObject.init) }
    @ObjCMethod("isEncrypted") func isEncrypted() -> Bool { false }
    @ObjCMethod("isLocked") func isLocked() -> Bool { false }
    @ObjCMethod("allowsCopying") func allowsCopying() -> Bool { true }
    @ObjCMethod("allowsPrinting") func allowsPrinting() -> Bool { true }
    @ObjCMethod("cancelFindString") func cancelFindString() {}
    @ObjCMethod("outlineRoot") func outlineRoot() -> NSObject? { nil }
}

@ObjCClass("PDFPage")
class PDFPage: NSObject {
    weak var owner: PDFDocument?
    var reference: NSObject?
    var index = 0
    private var cachedImage: PDFImage?
    private var customRotation: Int?
    private var customBounds: [Int: CGRect] = [:]

    @ObjCMethod("init") required override init() { super.init() }

    @ObjCMethod("document") func document() -> PDFDocument? { owner }
    @ObjCMethod("pageRef") func pageRef() -> UnsafeMutableRawPointer? { reference?.objcObject }
    @ObjCMethod("label") func label() -> String { String(index + 1) }
    @ObjCMethod("rotation")
    func rotation() -> Int {
        customRotation ?? Int(PDFGraphics.function("_CGPDFPageGetRotationAngle", as: (@convention(c) (Ref?) -> Int32).self)?(reference?.objcObject) ?? 0)
    }

    @ObjCMethod("setRotation:") func setRotation(_ rotation: Int) {
        customRotation = (rotation % 360 + 360) % 360
    }

    @ObjCMethod("setBounds:forBox:") func setBounds(_ bounds: CGRect, for box: Int) {
        customBounds[box] = bounds
    }

    @ObjCMethod("drawWithBox:") func draw(withBox box: Int) {
        image()?.draw(in: bounds(for: box))
    }

    @ObjCMethod("boundsForBox:")
    func bounds(for box: Int) -> CGRect {
        customBounds[box] ?? PDFGraphics.function("_CGPDFPageGetBoxRect", as: (@convention(c) (Ref?, Int32) -> CGRect).self)?(reference?.objcObject, Int32(truncatingIfNeeded: box))
            ?? CGRect(origin: CGPoint(x: 0, y: 0), size: CGSize(width: 0, height: 0))
    }

    @ObjCMethod("annotations") func annotations() -> NSObject? {
        return ObjCClass(named: "NSArray").object.allocated().initialized()
    }

    func image() -> PDFImage? {
        if let cachedImage { return cachedImage }
        guard let ref = PDFGraphics.unary("__perryCGPDFPageCreateImage", reference?.objcObject) else { return nil }
        defer { ObjCRuntime.release(ref) }
        let image = ObjCClass(named: "NSImage").object.allocated().unsafeCast(to: PDFImage.self)
            .initialize(image: ref, size: CGSize(width: 0, height: 0))
        cachedImage = image
        return image
    }
}

private final class PDFViewState {
    var loadedDocument: PDFDocument?
    var pageIndex = 0
    var delegateObject: UnsafeMutableRawPointer?
    var automaticScale = true
    var scale: CGFloat = 1
    var mode = 0
    var box = 1
    var pageBreaks = true
    var book = false
    var background: NSObject?
    var antiAlias = true
    var greekingThreshold: CGFloat = 0
    var back: [Int] = []
    var forward: [Int] = []
}

@ObjCClass("PDFView")
class PDFView: PDFHostView {
    nonisolated(unsafe) private static var states: [UnsafeMutableRawPointer: PDFViewState] = [:]

    private var state: PDFViewState {
        if let state = Self.states[objcObject] { return state }
        let state = PDFViewState()
        Self.states[objcObject] = state
        return state
    }

    @ObjCMethod("dealloc")
    func dealloc() {
        Self.states.removeValue(forKey: objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: PDFView.objCClass.pointer)
    }

    @ObjCMethod("document") func document() -> PDFDocument? { state.loadedDocument }
    @ObjCMethod("setDocument:") func setDocument(_ document: PDFDocument?) {
        state.loadedDocument = document
        state.pageIndex = 0
        state.back.removeAll()
        state.forward.removeAll()
        setNeedsDisplay(true)
    }

    @ObjCMethod("acceptsFirstResponder") func acceptsFirstResponder() -> Bool { true }
    @ObjCMethod("documentView") func documentView() -> PDFHostView { self }
    @ObjCMethod("currentPage") func currentPage() -> PDFPage? { state.loadedDocument?.page(at: state.pageIndex) }
    @ObjCMethod("goToPage:") func go(to page: PDFPage?) {
        guard let document = state.loadedDocument, let page, page.owner === document,
              page.index != state.pageIndex else { return }
        state.back.append(state.pageIndex)
        state.forward.removeAll()
        showPage(at: page.index)
    }

    private func showPage(at index: Int) {
        state.pageIndex = index
        setNeedsDisplay(true)
        let center = PDFNotificationCenter.defaultCenter()
        center.post(PDFNotifications.PDFViewPageChangedNotification, object: self)
        center.post(PDFNotifications.PDFViewChangedHistoryNotification, object: self)
    }

    @ObjCMethod("setDelegate:") func setDelegate(_ delegate: NSObject?) { state.delegateObject = delegate?.objcObject }
    @ObjCMethod("delegate") func delegate() -> NSObject? { state.delegateObject.map(NSObject.init) }
    @ObjCMethod("autoScales") func autoScales() -> Bool { state.automaticScale }
    @ObjCMethod("setAutoScales:") func setAutoScales(_ value: Bool) { state.automaticScale = value; setNeedsDisplay(true) }
    @ObjCMethod("scaleFactor") func scaleFactor() -> CGFloat { state.scale }
    @ObjCMethod("setScaleFactor:") func setScaleFactor(_ value: CGFloat) {
        guard value.isFinite, value > 0 else { return }
        state.scale = value
        setNeedsDisplay(true)
    }
    @ObjCMethod("displayMode") func displayMode() -> Int { state.mode }
    @ObjCMethod("setDisplayMode:") func setDisplayMode(_ value: Int) { state.mode = value; setNeedsDisplay(true) }
    @ObjCMethod("displayBox") func displayBox() -> Int { state.box }
    @ObjCMethod("setDisplayBox:") func setDisplayBox(_ value: Int) { state.box = value; setNeedsDisplay(true) }
    @ObjCMethod("displaysPageBreaks") func displaysPageBreaks() -> Bool { state.pageBreaks }
    @ObjCMethod("setDisplaysPageBreaks:") func setDisplaysPageBreaks(_ value: Bool) { state.pageBreaks = value }
    @ObjCMethod("displaysAsBook") func displaysAsBook() -> Bool { state.book }
    @ObjCMethod("setDisplaysAsBook:") func setDisplaysAsBook(_ value: Bool) { state.book = value }
    @ObjCMethod("backgroundColor") func backgroundColor() -> NSObject? { state.background }
    @ObjCMethod("setBackgroundColor:") func setBackgroundColor(_ value: NSObject?) { state.background = value; setNeedsDisplay(true) }

    @ObjCMethod("setShouldAntiAlias:") func setShouldAntiAlias(_ value: Bool) { state.antiAlias = value }
    @ObjCMethod("shouldAntiAlias") func shouldAntiAlias() -> Bool { state.antiAlias }
    @ObjCMethod("setGreekingThreshold:") func setGreekingThreshold(_ value: CGFloat) { state.greekingThreshold = value }
    @ObjCMethod("greekingThreshold") func greekingThreshold() -> CGFloat { state.greekingThreshold }
    @ObjCMethod("currentSelection") func currentSelection() -> NSObject? { nil }

    @ObjCMethod("canGoBack") func canGoBack() -> Bool { !state.back.isEmpty }
    @ObjCMethod("canGoForward") func canGoForward() -> Bool { !state.forward.isEmpty }
    @ObjCMethod("canGoToPreviousPage") func canGoToPreviousPage() -> Bool { state.pageIndex > 0 }
    @ObjCMethod("canGoToNextPage") func canGoToNextPage() -> Bool {
        state.pageIndex + 1 < (state.loadedDocument?.pageCount() ?? 0)
    }
    @ObjCMethod("canGoToFirstPage") func canGoToFirstPage() -> Bool { canGoToPreviousPage() }
    @ObjCMethod("canGoToLastPage") func canGoToLastPage() -> Bool { canGoToNextPage() }
    @ObjCMethod("canZoomOut") func canZoomOut() -> Bool { currentPage() != nil }
    @ObjCMethod("canZoomIn") func canZoomIn() -> Bool { currentPage() != nil }

    @ObjCMethod("goToFirstPage:") func goToFirstPage(_ sender: NSObject?) {
        navigate(to: 0)
    }
    @ObjCMethod("goToLastPage:") func goToLastPage(_ sender: NSObject?) {
        guard let document = state.loadedDocument else { return }
        navigate(to: document.pageCount() - 1)
    }
    @ObjCMethod("goToPreviousPage:") func goToPreviousPage(_ sender: NSObject?) {
        navigate(to: state.pageIndex - 1)
    }
    @ObjCMethod("goToNextPage:") func goToNextPage(_ sender: NSObject?) {
        navigate(to: state.pageIndex + 1)
    }
    private func navigate(to index: Int) {
        guard let page = state.loadedDocument?.page(at: index) else { return }
        // A PDFView subclass can override -goToPage: to update its own UI.
        sendGoToPage(page)
    }

    @ObjCMethod("goBack:") func goBack(_ sender: NSObject?) {
        guard let index = state.back.popLast() else { return }
        state.forward.append(state.pageIndex)
        showPage(at: index)
    }
    @ObjCMethod("goForward:") func goForward(_ sender: NSObject?) {
        guard let index = state.forward.popLast() else { return }
        state.back.append(state.pageIndex)
        showPage(at: index)
    }
    @ObjCMethod("zoomIn:") func zoomIn(_ sender: NSObject?) { zoom(by: 1.2) }
    @ObjCMethod("zoomOut:") func zoomOut(_ sender: NSObject?) { zoom(by: 1 / 1.2) }

    private func zoom(by factor: CGFloat) {
        guard let page = currentPage(), let layout = pageLayout(page) else { return }
        state.automaticScale = false
        setScaleFactor(layout.scale * factor)
        PDFNotificationCenter.defaultCenter().post(PDFNotifications.PDFViewScaleChangedNotification, object: self)
    }

    @ObjCMethod("convertRect:toPage:")
    func convert(_ rect: CGRect, to page: PDFPage?) -> CGRect {
        guard let page, let layout = pageLayout(page) else { return rect }
        let origin = page.bounds(for: state.box).origin
        return CGRect(origin: CGPoint(x: origin.x + (rect.origin.x - layout.rect.origin.x) / layout.scale,
                                      y: origin.y + (rect.origin.y - layout.rect.origin.y) / layout.scale),
                      size: CGSize(width: rect.size.width / layout.scale, height: rect.size.height / layout.scale))
    }

    @ObjCMethod("drawRect:")
    func draw(_ dirty: CGRect) {
        guard let page = currentPage(), let layout = pageLayout(page), let image = page.image() else { return }
        if let background = state.background?.as(PDFColor.self) {
            background.setFill()
            PDFPath.fill(dirty)
        }
        PDFColor.paper().setFill()
        PDFPath.fill(layout.rect)
        image.draw(in: layout.rect)
    }

    private func pageLayout(_ page: PDFPage) -> (rect: CGRect, scale: CGFloat)? {
        let view = bounds(), pageBounds = page.bounds(for: state.box)
        var width = pageBounds.size.width, height = pageBounds.size.height
        if page.rotation() % 180 != 0 { swap(&width, &height) }
        guard width > 0, height > 0, view.size.width > 0, view.size.height > 0 else { return nil }
        let factor = state.automaticScale ? min(view.size.width / width, view.size.height / height) : state.scale
        let size = CGSize(width: width * factor, height: height * factor)
        return (CGRect(origin: CGPoint(x: view.origin.x + (view.size.width - size.width) / 2,
                                      y: view.origin.y + (view.size.height - size.height) / 2), size: size), factor)
    }
}

@ObjCClass("PDFThumbnailView")
class PDFThumbnailView: PDFHostView {}

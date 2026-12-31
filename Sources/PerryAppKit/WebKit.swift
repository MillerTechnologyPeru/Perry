import CPerryGeometry
import Glibc
import PerryObjCInterop

// A Mac app's WebKit: WKWebView and the legacy WebView, both NSViews over a
// page of WPE WebKit's (WPE.swift), whose frames are the view's layer's
// contents. Clicks, wheel turns and keys go to the page. WKWebView's script
// message handlers hear window.webkit.messageHandlers[name].postMessage(),
// and its user scripts run on each load. The legacy WebView loads, draws
// and evaluates scripts, but its window script object's values aren't
// reachable from the page: JavaScript can't call Objective-C here. Without
// WPE the views take their loads and show nothing.

@ObjCWrapper("NSFileManager")
class WebFileManager: NSObject {
    @ObjCMethod("createDirectoryAtPath:withIntermediateDirectories:attributes:error:")
    func createDirectory(_ path: String?, intermediates: Bool, attributes: NSObject?, error: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Bool
}

@ObjCCategory("WebFileManagerAdditions")
extension WebFileManager {
    @ObjCMethod("_web_createDirectoryAtPathWithIntermediateDirectories:attributes:")
    func createWebDirectory(_ path: String?, attributes: NSObject?) -> Bool {
        createDirectory(path, intermediates: true, attributes: attributes, error: nil)
    }
}

@ObjCCategory("WebDomainAdditions")
extension NSString {
    @ObjCMethod("_web_domainFromHost")
    func webDomainFromHost() -> String {
        let host = stringValue.lowercased()
        guard !host.contains(":"), !host.allSatisfy({ $0.isNumber || $0 == "." }),
              let library = dlopen("libpsl.so.5", RTLD_LAZY) else { return host }
        defer { dlclose(library) }
        typealias Builtin = @convention(c) () -> UnsafeRawPointer?
        typealias Domain = @convention(c) (UnsafeRawPointer, UnsafePointer<CChar>) -> UnsafePointer<CChar>?
        guard let builtin = dlsym(library, "psl_builtin"), let domain = dlsym(library, "psl_registrable_domain"),
              let context = unsafeBitCast(builtin, to: Builtin.self)() else { return host }
        return host.withCString { name in
            unsafeBitCast(domain, to: Domain.self)(context, name).map { String(cString: $0) } ?? host
        }
    }

    @ObjCMethod("_web_domainMatches:")
    func webDomainMatches(_ domain: String?) -> Bool {
        guard var domain = domain?.lowercased() else { return false }
        if domain.first == "." { domain.removeFirst() }
        let host = stringValue.lowercased()
        return !domain.isEmpty && (host == domain || host.hasSuffix("." + domain))
    }
}

// MARK: - Messages

private enum Calls {
    typealias Object = UnsafeMutableRawPointer
    typealias Selector = UnsafeRawPointer

    static func object(_ receiver: Object?, _ selector: String, _ first: Object?, _ second: Object?, _ third: Object?) -> Object? {
        guard let receiver else { return nil }
        typealias F = @convention(c) (Object, Selector, Object?, Object?, Object?) -> Object?
        return unsafeBitCast(ObjCRuntime.msgSend, to: F.self)(receiver, ObjCRuntime.selector(selector), first, second, third)
    }

    static func object(_ receiver: Object?, _ selector: String, _ first: Object?, int second: Int, _ third: Object?) -> Object? {
        guard let receiver else { return nil }
        typealias F = @convention(c) (Object, Selector, Object?, Int, Object?) -> Object?
        return unsafeBitCast(ObjCRuntime.msgSend, to: F.self)(receiver, ObjCRuntime.selector(selector), first, second, third)
    }

    static func object(_ receiver: Object?, _ selector: String, uint argument: UInt) -> Object? {
        guard let receiver else { return nil }
        typealias F = @convention(c) (Object, Selector, UInt) -> Object?
        return unsafeBitCast(ObjCRuntime.msgSend, to: F.self)(receiver, ObjCRuntime.selector(selector), argument)
    }

    static func void(_ receiver: Object?, _ selector: String, _ first: Object?, _ second: Object?, _ third: Object?) {
        guard let receiver else { return }
        typealias F = @convention(c) (Object, Selector, Object?, Object?, Object?) -> Void
        unsafeBitCast(ObjCRuntime.msgSend, to: F.self)(receiver, ObjCRuntime.selector(selector), first, second, third)
    }

    static func string(_ object: Object?) -> String? { object.map { String(objCArgument: $0) } }

    /// An NSURL's absolute string.
    static func absoluteString(_ url: Object?) -> String? { string(Send.object(url, "absoluteString")) }

    /// An NSURL, +0.
    static func url(_ string: String?) -> Object? {
        guard let string else { return nil }
        return Send.object(ObjCRuntime.classObject("NSURL"), "URLWithString:", string.objCArgument())
    }

    /// An NSURLRequest for a URL, +0.
    static func request(_ url: Object?) -> Object? {
        // Without CFNetwork's classes (Android's Foundation has none yet) a navigation has no request to show.
        guard let url, ObjCRuntime.registeredClassPair("NSURLRequest") != nil else { return nil }
        return Send.object(ObjCRuntime.classObject("NSURLRequest"), "requestWithURL:", url)
    }

    /// Foundation's value for JSON (+0): strings, numbers, Booleans, arrays
    /// and dictionaries, and NSNull for null.
    static func object(json: String) -> Object? {
        guard let data = object(json.objCArgument(), "dataUsingEncoding:", uint: 4) else { return nil }   // NSUTF8StringEncoding
        // NSJSONReadingFragmentsAllowed.
        return object(ObjCRuntime.classObject("NSJSONSerialization"), "JSONObjectWithData:options:error:", data, int: 4, nil)
    }

    /// NSError, +0.
    static func error(domain: String, code: Int, description: String?) -> Object? {
        var info: Object?
        if let description {
            info = object(ObjCRuntime.classObject("NSDictionary"), "dictionaryWithObject:forKey:",
                          description.objCArgument(), "NSLocalizedDescription".objCArgument(), nil)
        }
        return object(ObjCRuntime.classObject("NSError"), "errorWithDomain:code:userInfo:", domain.objCArgument(), int: code, info)
    }
}

// MARK: - Drawing frames

/// CoreGraphics' bitmap images, bound the first time a frame is drawn.
enum Bitmaps {
    typealias Ref = UnsafeMutableRawPointer
    private static let coreGraphics = "/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics"
    private static let coreFoundation = "/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation"

    struct Functions {
        let colorSpace: @convention(c) () -> Ref?
        let context: @convention(c) (Ref?, Int, Int, Int, Int, Ref?, UInt32) -> Ref?
        let data: @convention(c) (Ref?) -> Ref?
        let image: @convention(c) (Ref?) -> Ref?
        let release: @convention(c) (Ref?) -> Void
    }

    nonisolated(unsafe) static let functions: Functions? = {
        func bind<T>(_ library: String, _ name: String, _: T.Type) -> T? { Symbols.symbol(library, name).map { unsafeBitCast($0, to: T.self) } }
        guard let colorSpace = bind(coreGraphics, "_CGColorSpaceCreateDeviceRGB", (@convention(c) () -> Ref?).self),
              let context = bind(coreGraphics, "_CGBitmapContextCreate", (@convention(c) (Ref?, Int, Int, Int, Int, Ref?, UInt32) -> Ref?).self),
              let data = bind(coreGraphics, "_CGBitmapContextGetData", (@convention(c) (Ref?) -> Ref?).self),
              let image = bind(coreGraphics, "_CGBitmapContextCreateImage", (@convention(c) (Ref?) -> Ref?).self),
              let release = bind(coreFoundation, "_CFRelease", (@convention(c) (Ref?) -> Void).self) else {
            WPE.log("CoreGraphics' bitmap contexts are missing; web views and OpenGL in part of a window show nothing")
            return nil
        }
        return Functions(colorSpace: colorSpace, context: context, data: data, image: image, release: release)
    }()

    /// A CGImage (+1) of a frame: Wayland's ARGB8888, premultiplied, first
    /// byte blue; or of one whose fourth byte isn't its alpha.
    static func image(_ bytes: UnsafeRawPointer, width: Int, height: Int, stride: Int, opaque: Bool = false) -> Ref? {
        guard let cg = functions, let space = cg.colorSpace() else { return nil }
        defer { cg.release(space) }
        guard let context = cg.context(nil, width, height, 8, width * 4, space, (opaque ? 6 : 2) | 0x2000) else { return nil }
        defer { cg.release(context) }
        guard let data = cg.data(context) else { return nil }
        for row in 0..<height {
            (data + row * width * 4).copyMemory(from: bytes + row * stride, byteCount: width * 4)
        }
        return cg.image(context)
    }

    static func release(_ object: Ref?) { if let object { functions?.release(object) } }
}

// MARK: - The page behind a view

/// What both web views keep: the page, made on the first load, and the
/// view's frames. Not retained by the page's callbacks, which name the
/// view by its object.
final class WebContent {
    unowned let view: NSView
    var page: WebPage?
    var customUserAgent: String?
    /// The last frame, +1.
    var frameImage: UnsafeMutableRawPointer?
    var loadFinished = false
    var firstLayout: (() -> Void)?
    private var awaitingLayout = false
    var buttons: UInt32 = 0
    private var lastFrameSize = (0, 0)
    /// Set up a new page, before its first load.
    var prepare: ((WebPage) -> Void)?
    var loadChanged: ((Int32) -> Void)?
    var loadFailed: ((Bool, String, Int, String) -> Void)?
    /// A message from the web process extension, answered with JSON.
    var extensionMessage: ((String, String) -> String?)?

    init(_ view: NSView) { self.view = view }

    /// A JavaScript evaluation still on its way keeps the page, whose
    /// callbacks name this content and its view, both gone by then.
    deinit {
        page?.detach()
        Bitmaps.release(frameImage)
    }

    /// The view's page; nil without WPE.
    func ensurePage() -> WebPage? {
        if let page { return page }
        let size = view.bounds.size
        let scale = view.backingScale
        guard let page = WebPage(width: UInt32(max(size.width, 1)), height: UInt32(max(size.height, 1)), scale: Float(scale)) else { return nil }
        self.page = page
        #if os(Android)
        page.view = view
        #endif
        Trace.log("web view: a page of \(Int(size.width))x\(Int(size.height)) at \(scale)x")
        if let customUserAgent { page.setUserAgent(customUserAgent) }
        page.frame = { [unowned self] bytes, width, height, stride in self.show(bytes, width: width, height: height, stride: stride) }
        page.loadChanged = { [unowned self] event in
            Trace.log("web view: load event \(event) at \(self.page?.uri ?? "?")")
            if event == WPE.loadStarted {
                self.loadFinished = false
                self.awaitingLayout = false
            }
            if event == WPE.loadCommitted { self.awaitingLayout = true }
            if event == WPE.loadFinished { self.loadFinished = true }
            self.loadChanged?(event)
        }
        page.loadFailed = { [unowned self] committed, domain, code, message in self.loadFailed?(committed, domain, code, message) }
        page.extensionMessage = { [unowned self] name, json in self.extensionMessage?(name, json) }
        prepare?(page)
        return page
    }

    private func show(_ bytes: UnsafeRawPointer, width: Int, height: Int, stride: Int) {
        guard let image = Bitmaps.image(bytes, width: width, height: height, stride: stride) else { return }
        if (width, height) != lastFrameSize {
            lastFrameSize = (width, height)
            Trace.log("web view: frames of \(width)x\(height); layer \(view.layer == nil ? "none yet" : "there"), window \(view.windowObject == nil ? "none" : "there")")
        }
        Bitmaps.release(frameImage)
        frameImage = image
        view.ensureLayer()
        guard let layer = view.layer else { return }
        let wrapped = CALayer(objcObject: layer.objcObject, ownership: .retain)
        CATransaction.withoutActions {
            wrapped.setContents(NSObject(image))
            wrapped.setContentsScale(CGFloat(page?.scale ?? 1))
        }
        Windows.layersChanged()
        // WPE supplies composited frames, not WebKit1 layout milestones.
        // The first frame after commit is our first evidence of layout.
        if awaitingLayout {
            awaitingLayout = false
            firstLayout?()
        }
    }

    /// The page follows the view's size.
    func resize() {
        let size = view.bounds.size
        page?.resize(width: UInt32(max(size.width, 1)), height: UInt32(max(size.height, 1)), scale: Float(view.backingScale))
    }

    func load(_ request: UnsafeMutableRawPointer?) -> Bool { load(url: Send.object(request, "URL")) }

    func load(url: UnsafeMutableRawPointer?) -> Bool {
        guard let page = ensurePage(), let uri = Calls.absoluteString(url) else { return false }
        Trace.log("web view: loading \(uri)")
        page.loadURI(uri)
        return true
    }

    func loadHTML(_ html: String?, baseURL: UnsafeMutableRawPointer?) -> Bool {
        guard let page = ensurePage() else { return false }
        page.loadHTML(html ?? "", baseURI: Calls.absoluteString(baseURL) ?? "about:blank")
        return true
    }

    func loadData(_ data: NSObject?, mimeType: String?, encoding: String?, baseURL: UnsafeMutableRawPointer?) -> Bool {
        guard let bytes = data?.as(NSData.self), let page = ensurePage() else { return false }
        return page.loadBytes(UnsafeRawBufferPointer(start: bytes.bytes(), count: Int(bytes.length())),
                              mimeType: mimeType ?? "text/html", encoding: encoding ?? "UTF-8",
                              baseURI: Calls.absoluteString(baseURL) ?? "about:blank")
    }

    // MARK: Input

    /// A mouse event's point in the page: the view's, from the top left,
    /// in device pixels, which WPE's backend takes (and scales down by the
    /// page's scale factor).
    private func point(_ event: NSEvent) -> (Int32, Int32) {
        var point = view.convert(event.locationInWindow, from: nil)
        if !view.flipped { point.y = view.bounds.height - point.y }
        let scale = CGFloat(page?.scale ?? 1)
        return (Int32((point.x * scale).rounded(.down)), Int32((point.y * scale).rounded(.down)))
    }

    /// wpe_input_keyboard_modifier: control, shift, alt, meta; and the
    /// pointer's buttons held, from 1 << 20.
    private func modifiers(_ event: NSEvent) -> UInt32 {
        let flags = event.modifierFlags
        var modifiers: UInt32 = 0
        if flags & (1 << 18) != 0 { modifiers |= 1 << 0 }
        if flags & (1 << 17) != 0 { modifiers |= 1 << 1 }
        if flags & (1 << 19) != 0 { modifiers |= 1 << 2 }
        if flags & (1 << 20) != 0 { modifiers |= 1 << 3 }
        for button in 1...3 where buttons & (1 << (button - 1)) != 0 { modifiers |= 1 << (19 + UInt32(button)) }
        return modifiers
    }

    // MARK: Touch

    /// A finger on the page: it scrolls the page as it moves; held still
    /// for half a second, it presses the mouse there, so moving selects
    /// text; lifted before either, it clicks.
    private enum TouchMode { case pending, scrolling, pressing }
    private var touch: (start: (Int32, Int32), last: (Int32, Int32), mode: TouchMode, generation: Int)?
    private var touchGeneration = 0
    private static let touchSlop: Int32 = 8

    private func touchEvent(_ event: NSEvent, button: UInt32?, pressed: Bool) {
        guard let page else { return }
        let here = point(event)
        if button != nil, pressed {
            touchGeneration += 1
            let generation = touchGeneration
            touch = (here, here, .pending, generation)
            Dispatch.after(nanoseconds: 500_000_000) { [weak self] in
                guard let self, let current = self.touch, current.generation == generation, current.mode == .pending else { return }
                self.touch?.mode = .pressing
                self.press(page, at: current.start, modifiers: self.modifiers(event))
            }
            return
        }
        guard var current = touch else { return }
        if button == nil {
            // The finger moved: positions are device pixels, the slop and
            // scrolling points.
            let scale = max(page.scale, 1)
            let slop = Int32((Float(Self.touchSlop) * scale).rounded())
            if current.mode == .pending, abs(here.0 - current.start.0) > slop || abs(here.1 - current.start.1) > slop {
                current.mode = .scrolling
            }
            switch current.mode {
            case .scrolling:
                // The page follows the finger: moving it down scrolls up.
                let dx = Double(here.0 - current.last.0) / Double(scale)
                let dy = Double(here.1 - current.last.1) / Double(scale)
                if dy == 0 && dx == 0 { return }
                page.axis(x: here.0, y: here.1, dx: dx, dy: dy, modifiers: modifiers(event))
            case .pressing:
                page.pointer(motion: true, x: here.0, y: here.1, button: 0, pressed: false, modifiers: modifiers(event))
            case .pending:
                break
            }
            current.last = here
            touch = current
            return
        }
        // The finger lifted.
        touch = nil
        switch current.mode {
        case .pending:
            press(page, at: current.start, modifiers: modifiers(event))
            release(page, at: current.start, modifiers: modifiers(event))
        case .pressing:
            release(page, at: here, modifiers: modifiers(event))
        case .scrolling:
            page.axis(x: here.0, y: here.1, dx: 0, dy: 0, modifiers: modifiers(event))
        }
    }

    private func press(_ page: WebPage, at point: (Int32, Int32), modifiers: UInt32) {
        page.pointer(motion: true, x: point.0, y: point.1, button: 0, pressed: false, modifiers: modifiers)
        buttons |= 1
        page.pointer(motion: false, x: point.0, y: point.1, button: 1, pressed: true, modifiers: modifiers | 1 << 20)
    }

    private func release(_ page: WebPage, at point: (Int32, Int32), modifiers: UInt32) {
        buttons &= ~1
        page.pointer(motion: false, x: point.0, y: point.1, button: 1, pressed: false, modifiers: modifiers & ~(1 << 20))
    }

    func mouse(_ event: NSEvent, button: UInt32?, pressed: Bool) {
        // Touches scroll and press as a finger does; the mouse clicks and
        // drags (selecting text) as it does on a Mac.
        if event.subtype == 3, button == nil || button == 1 { return touchEvent(event, button: button, pressed: pressed) }
        guard let page else { return }
        let (x, y) = point(event)
        guard let button else { return page.pointer(motion: true, x: x, y: y, button: 0, pressed: false, modifiers: modifiers(event)) }
        if pressed {
            page.pointer(motion: true, x: x, y: y, button: 0, pressed: false, modifiers: modifiers(event))
            buttons |= 1 << (button - 1)
        } else {
            buttons &= ~(1 << (button - 1))
        }
        page.pointer(motion: false, x: x, y: y, button: button, pressed: pressed, modifiers: modifiers(event))
    }

    func scroll(_ event: NSEvent) {
        guard let page else { return }
        let (x, y) = point(event)
        // Precise deltas are points; a wheel's are lines, of 40 points.
        let unit: CGFloat = event.hasPreciseScrollingDeltas ? 1 : 40
        let dy = (event.scrollingDeltaY != 0 ? event.scrollingDeltaY : event.deltaY) * unit
        let dx = (event.scrollingDeltaX != 0 ? event.scrollingDeltaX : event.deltaX) * unit
        if dy != 0 || dx != 0 { page.axis(x: x, y: y, dx: Double(dx), dy: Double(dy), modifiers: modifiers(event)) }
    }

    /// Mac virtual key codes WebKit knows by X11 key symbols.
    private static let keySymbols: [UInt16: UInt32] = [
        0x24: 0xff0d, 0x4C: 0xff8d, 0x30: 0xff09, 0x33: 0xff08, 0x35: 0xff1b, 0x75: 0xffff,
        0x7B: 0xff51, 0x7C: 0xff53, 0x7D: 0xff54, 0x7E: 0xff52,
        0x73: 0xff50, 0x77: 0xff57, 0x74: 0xff55, 0x79: 0xff56,
        0x38: 0xffe1, 0x3C: 0xffe2, 0x3B: 0xffe3, 0x3E: 0xffe4, 0x3A: 0xffe9, 0x3D: 0xffea, 0x37: 0xffeb, 0x36: 0xffec,
    ]

    func key(_ event: NSEvent, pressed: Bool) {
        guard let page else { return }
        var symbol = WebContent.keySymbols[event.keyCode]
        if symbol == nil, let scalar = (pressed ? event.characters : event.charactersIgnoringModifiers).unicodeScalars.first
            ?? event.charactersIgnoringModifiers.unicodeScalars.first {
            // Latin-1's symbols are their code points; the rest are Unicode's, from 0x1000000.
            symbol = scalar.value < 0x100 ? scalar.value : 0x0100_0000 | scalar.value
        }
        guard let symbol else { return }
        // Evdev's code, as X11's: the Mac's key code isn't one.
        page.key(symbol: symbol, hardwareCode: UInt32(event.keyCode) + 8, pressed: pressed, modifiers: modifiers(event))
    }
}

// MARK: - WKWebView's configuration

@ObjCClass("WKPreferences")
open class WKPreferences: NSObject {
    var javaScriptEnabled = true
    var values: [String: NSObject] = [:]
    /// The Web Inspector's switch: kept, as there is no inspector.
    var developerExtrasEnabled = false

    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCMethod("javaScriptEnabled") func isJavaScriptEnabled() -> Bool { javaScriptEnabled }
    @ObjCMethod("setJavaScriptEnabled:") func setJavaScriptEnabled(_ enabled: Bool) { javaScriptEnabled = enabled }
    @ObjCMethod("javaScriptCanOpenWindowsAutomatically") func javaScriptCanOpenWindowsAutomatically() -> Bool { false }
    @ObjCMethod("setJavaScriptCanOpenWindowsAutomatically:") func setJavaScriptCanOpenWindowsAutomatically(_ value: Bool) {}
    @ObjCMethod("minimumFontSize") func minimumFontSize() -> CGFloat { 0 }
    @ObjCMethod("setMinimumFontSize:") func setMinimumFontSize(_ size: CGFloat) {}
    @ObjCMethod("isElementFullscreenEnabled") func isElementFullscreenEnabled() -> Bool { false }
    @ObjCMethod("setElementFullscreenEnabled:") func setElementFullscreenEnabled(_ value: Bool) {}

    @ObjCMethod("_developerExtrasEnabled") func isDeveloperExtrasEnabled() -> Bool { developerExtrasEnabled }
    @ObjCMethod("_setDeveloperExtrasEnabled:") func setDeveloperExtrasEnabled(_ value: Bool) { developerExtrasEnabled = value }

    /// Private preferences set by key (developerExtrasEnabled), kept.
    @ObjCMethod("setValue:forKey:") func setValue(_ value: NSObject?, forKey key: String?) { if let key { values[key] = value } }
    @ObjCMethod("valueForKey:") func value(forKey key: String?) -> NSObject? { key.flatMap { values[$0] } }
}

@ObjCClass("WKUserScript")
open class WKUserScript: NSObject {
    var source = ""
    var injectionTime = 0
    var mainFrameOnly = true

    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCMethod("initWithSource:injectionTime:forMainFrameOnly:")
    public required init(source: String?, injectionTime: Int, forMainFrameOnly mainFrameOnly: Bool) {
        super.init()
        self.source = source ?? ""
        self.injectionTime = injectionTime
        self.mainFrameOnly = mainFrameOnly
    }

    @ObjCMethod("source") func scriptSource() -> String { source }
    @ObjCMethod("injectionTime") func scriptInjectionTime() -> Int { injectionTime }
    @ObjCMethod("isForMainFrameOnly") func isForMainFrameOnly() -> Bool { mainFrameOnly }
}

/// A compiled set of content-blocking rules. Pages here don't apply them
/// (there is no rule compiler), but apps that compile and add lists at
/// launch get lists back.
@ObjCClass("WKContentRuleList")
open class WKContentRuleList: NSObject {
    var identifier = ""
    var encoded = ""

    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCMethod("identifier") func ruleListIdentifier() -> String { identifier }
}

@ObjCClass("WKContentRuleListStore")
open class WKContentRuleListStore: NSObject {
    nonisolated(unsafe) private static let shared = WKContentRuleListStore()
    private var lists: [String: WKContentRuleList] = [:]

    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCClassMethod("defaultStore") class func defaultStore() -> WKContentRuleListStore { shared }
    @ObjCClassMethod("storeWithURL:") class func store(url: NSObject?) -> WKContentRuleListStore { WKContentRuleListStore() }

    @ObjCMethod("compileContentRuleListForIdentifier:encodedContentRuleList:completionHandler:")
    func compile(identifier: String?, encoded: String?, completionHandler: ObjCBlock?) {
        let list = WKContentRuleList()
        list.identifier = identifier ?? ""
        list.encoded = encoded ?? ""
        lists[list.identifier] = list
        guard let completionHandler else { return }
        Dispatch.onMain { Blocks.call(completionHandler, list.objcObject, nil) }
    }

    @ObjCMethod("lookUpContentRuleListForIdentifier:completionHandler:")
    func lookUp(identifier: String?, completionHandler: ObjCBlock?) {
        let list = identifier.flatMap { lists[$0] }
        guard let completionHandler else { return }
        Dispatch.onMain {
            Blocks.call(completionHandler, list?.objcObject,
                        list == nil ? Calls.error(domain: "WKErrorDomain", code: 7, description: "No rule list with that identifier") : nil)
        }
    }

    @ObjCMethod("removeContentRuleListForIdentifier:completionHandler:")
    func remove(identifier: String?, completionHandler: ObjCBlock?) {
        if let identifier { lists[identifier] = nil }
        if let completionHandler { Dispatch.onMain { Blocks.call(completionHandler, nil) } }
    }

    @ObjCMethod("getAvailableContentRuleListIdentifiers:")
    func availableIdentifiers(completionHandler: ObjCBlock?) {
        let identifiers = NSMutableArray.of(lists.keys.sorted().compactMap { $0.objCArgument().map(NSObject.init) })
        if let completionHandler { Dispatch.onMain { Blocks.call(completionHandler, identifiers.objcObject) } }
    }
}

/// A page's view of a controller: weak, as the views own their pages.
private final class PageReference {
    weak var page: WebPage?
    init(_ page: WebPage) { self.page = page }
}

@ObjCClass("WKUserContentController")
open class WKUserContentController: NSObject {
    /// Retained, as WebKit's.
    var handlers: [(name: String, handler: NSObject)] = []
    var scripts: [WKUserScript] = []
    private var pages: [PageReference] = []

    @ObjCMethod("init")
    public required override init() { super.init() }

    /// Gives a new page the handlers and scripts there are, and those added later.
    func attach(_ page: WebPage) {
        pages.removeAll { $0.page == nil }
        pages.append(PageReference(page))
        for (name, _) in handlers { page.addMessageHandler(name) }
        for script in scripts { page.addUserScript(script.source, atStart: script.injectionTime == 0, mainFrameOnly: script.mainFrameOnly) }
    }

    private var livePages: [WebPage] { pages.compactMap(\.page) }

    func handler(named name: String) -> NSObject? { handlers.first { $0.name == name }?.handler }

    @ObjCMethod("addScriptMessageHandler:name:")
    func addScriptMessageHandler(_ handler: NSObject?, name: String?) {
        guard let handler, let name, self.handler(named: name) == nil else { return }
        handlers.append((name, handler))
        for page in livePages { page.addMessageHandler(name) }
    }

    @ObjCMethod("addScriptMessageHandler:contentWorld:name:")
    func addScriptMessageHandler(_ handler: NSObject?, contentWorld: NSObject?, name: String?) { addScriptMessageHandler(handler, name: name) }

    @ObjCMethod("removeScriptMessageHandlerForName:")
    func removeScriptMessageHandler(forName name: String?) {
        guard let name else { return }
        handlers.removeAll { $0.name == name }
        for page in livePages { page.removeMessageHandler(name) }
    }

    @ObjCMethod("removeAllScriptMessageHandlers")
    func removeAllScriptMessageHandlers() {
        for (name, _) in handlers { for page in livePages { page.removeMessageHandler(name) } }
        handlers = []
    }

    @ObjCMethod("addUserScript:")
    func addUserScript(_ script: WKUserScript?) {
        guard let script else { return }
        scripts.append(script)
        for page in livePages { page.addUserScript(script.source, atStart: script.injectionTime == 0, mainFrameOnly: script.mainFrameOnly) }
    }

    @ObjCMethod("removeAllUserScripts")
    func removeAllUserScripts() {
        scripts = []
        for page in livePages { page.removeAllUserScripts() }
    }

    @ObjCMethod("userScripts") func userScripts() -> NSObject { NSMutableArray.of(scripts) }

    var ruleLists: [WKContentRuleList] = []
    @ObjCMethod("addContentRuleList:")
    func addContentRuleList(_ list: WKContentRuleList?) { if let list, !ruleLists.contains(where: { $0 === list }) { ruleLists.append(list) } }
    @ObjCMethod("removeContentRuleList:")
    func removeContentRuleList(_ list: WKContentRuleList?) { ruleLists.removeAll { $0 === list } }
    @ObjCMethod("removeAllContentRuleLists") func removeAllContentRuleLists() { ruleLists = [] }
}

@ObjCClass("WKWebViewConfiguration")
open class WKWebViewConfiguration: NSObject {
    var userContentController = WKUserContentController()
    var preferences = WKPreferences()
    var schemeHandlers: [String: NSObject] = [:]
    var values: [String: NSObject] = [:]
    var applicationNameForUserAgent: String?
    var websiteDataStore: NSObject?
    var processPool: NSObject?

    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCMethod("userContentController") func configurationUserContentController() -> WKUserContentController { userContentController }
    @ObjCMethod("setUserContentController:")
    func setUserContentController(_ controller: WKUserContentController?) { userContentController = controller ?? WKUserContentController() }
    @ObjCMethod("preferences") func configurationPreferences() -> WKPreferences { preferences }
    @ObjCMethod("setPreferences:") func setPreferences(_ preferences: WKPreferences?) { self.preferences = preferences ?? WKPreferences() }
    @ObjCMethod("applicationNameForUserAgent") func configurationApplicationName() -> String? { applicationNameForUserAgent }
    @ObjCMethod("setApplicationNameForUserAgent:") func setApplicationNameForUserAgent(_ name: String?) { applicationNameForUserAgent = name }
    @ObjCMethod("websiteDataStore") func configurationWebsiteDataStore() -> NSObject? { websiteDataStore ?? WKWebsiteDataStore.defaultStore }
    @ObjCMethod("setWebsiteDataStore:") func setWebsiteDataStore(_ store: NSObject?) { websiteDataStore = store }
    @ObjCMethod("processPool") func configurationProcessPool() -> NSObject? { processPool }
    @ObjCMethod("setProcessPool:") func setProcessPool(_ pool: NSObject?) { processPool = pool }
    @ObjCMethod("setSuppressesIncrementalRendering:") func setSuppressesIncrementalRendering(_ value: Bool) {}
    @ObjCMethod("setAllowsAirPlayForMediaPlayback:") func setAllowsAirPlayForMediaPlayback(_ value: Bool) {}
    @ObjCMethod("setMediaTypesRequiringUserActionForPlayback:") func setMediaTypesRequiringUserActionForPlayback(_ types: UInt) {}
    @ObjCMethod("setLimitsNavigationsToAppBoundDomains:") func setLimitsNavigationsToAppBoundDomains(_ value: Bool) {}
    @ObjCMethod("defaultWebpagePreferences") func defaultWebpagePreferences() -> NSObject? { nil }

    /// Schemes an app serves itself, which web views made with this
    /// configuration ask the handler to load.
    @ObjCMethod("setURLSchemeHandler:forURLScheme:")
    func setURLSchemeHandler(_ handler: NSObject?, forURLScheme scheme: String?) {
        guard let scheme else { return }
        schemeHandlers[scheme] = handler
    }

    @ObjCMethod("urlSchemeHandlerForURLScheme:") func urlSchemeHandler(forURLScheme scheme: String?) -> NSObject? { scheme.flatMap { schemeHandlers[$0] } }

    /// Private settings set by key (allowFileAccessFromFileURLs), kept.
    @ObjCMethod("setValue:forKey:") func setValue(_ value: NSObject?, forKey key: String?) { if let key { values[key] = value } }
    @ObjCMethod("valueForKey:") func value(forKey key: String?) -> NSObject? { key.flatMap { values[$0] } }
}

/// A load in a scheme the app serves: its handler is given one, and answers
/// with a response, data and its finish (or a failure), from any thread.
/// The answer goes to the page on the main queue.
@ObjCClass("WKURLSchemeTaskImpl")
open class WKURLSchemeTaskImpl: NSObject {
    var schemeRequest: SchemeRequest?
    var url = ""
    private let lock: UnsafeMutablePointer<pthread_mutex_t> = {
        let lock = UnsafeMutablePointer<pthread_mutex_t>.allocate(capacity: 1)
        pthread_mutex_init(lock, nil)
        return lock
    }()
    private var status = 200
    private var contentType: String?
    private var data: [UInt8] = []
    private var answered = false

    @ObjCMethod("init") public required override init() { super.init() }

    deinit {
        pthread_mutex_destroy(lock)
        lock.deallocate()
    }

    private func locked<T>(_ body: () -> T) -> T {
        pthread_mutex_lock(lock)
        defer { pthread_mutex_unlock(lock) }
        return body()
    }

    @ObjCMethod("request") func taskRequest() -> NSObject? { Calls.request(Calls.url(url)).map { NSObject($0) } }

    /// The status and type of the response: an HTTP response's status and
    /// Content-Type header, else its MIME type.
    @ObjCMethod("didReceiveResponse:")
    func didReceive(response: NSObject?) {
        guard let response = response?.objcObject else { return }
        var status = 200
        var type = Calls.string(Send.object(response, "MIMEType"))
        if Send.responds(response, "statusCode") { status = Send.integer(response, "statusCode") }
        if Send.responds(response, "allHeaderFields"), let headers = Send.object(response, "allHeaderFields"),
           let header = Calls.string(Send.object(headers, "objectForKey:", "Content-Type".objCArgument())) {
            type = header
        }
        locked { (self.status, self.contentType) = (status, type) }
    }

    @ObjCMethod("didReceiveData:")
    func didReceive(data: NSObject?) {
        guard let data, let bytes = data.sendBytes() else { return }
        let count = Send.integer(data.objcObject, "length")
        guard count > 0 else { return }
        locked { self.data.append(contentsOf: UnsafeRawBufferPointer(start: bytes, count: count)) }
    }

    @ObjCMethod("didFinish") func didFinish() { answer(failing: false) }
    @ObjCMethod("didFailWithError:") func didFail(error: NSObject?) { answer(failing: true) }
    @ObjCMethod("didPerformRedirection:newRequest:") func didPerformRedirection(response: NSObject?, newRequest: NSObject?) {}

    /// The answer, once: the page has it on the main queue, and the task is
    /// let go.
    private func answer(failing: Bool) {
        let answer = locked { () -> (Int, String?, [UInt8])? in
            guard !answered else { return nil }
            answered = true
            return (status, contentType, data)
        }
        guard let (status, type, body) = answer else { return }
        let object = objcObject
        Dispatch.onMain {
            let task = WKURLSchemeTaskImpl.objCInstance(object, ownership: .retain)
            if let request = task.schemeRequest {
                if failing { request.fail("the handler failed") } else { request.finish(status: status, contentType: type, body: body) }
            }
            task.schemeRequest = nil
            ObjCRuntime.release(object)
        }
    }
}

@ObjCClass("WKSnapshotConfiguration")
open class WKSnapshotConfiguration: NSObject {
    var rect = CGRect(x: CGFloat.infinity, y: CGFloat.infinity, width: 0, height: 0)    // CGRectNull
    var snapshotWidth: NSObject?

    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCMethod("rect") func snapshotRect() -> CGRect { rect }
    @ObjCMethod("setRect:") func setRect(_ rect: CGRect) { self.rect = rect }
    @ObjCMethod("snapshotWidth") func configurationSnapshotWidth() -> NSObject? { snapshotWidth }
    @ObjCMethod("setSnapshotWidth:") func setSnapshotWidth(_ width: NSObject?) { snapshotWidth = width }
    @ObjCMethod("setAfterScreenUpdates:") func setAfterScreenUpdates(_ value: Bool) {}
}

@ObjCClass("WKScriptMessage")
open class WKScriptMessage: NSObject {
    var body: NSObject?
    var name = ""
    /// Not retained.
    var webViewObject: UnsafeMutableRawPointer?

    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCMethod("body") func messageBody() -> NSObject? { body }
    @ObjCMethod("name") func messageName() -> String { name }
    @ObjCMethod("webView") func messageWebView() -> NSObject? { webViewObject.map(NSObject.init) }
    @ObjCMethod("frameInfo") func frameInfo() -> NSObject? { WKFrameInfo() }
    @ObjCMethod("world") func world() -> NSObject? { nil }
}

/// The page's main frame, which every message and navigation is from.
@ObjCClass("WKFrameInfo")
open class WKFrameInfo: NSObject {
    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCMethod("isMainFrame") func isMainFrame() -> Bool { true }
    @ObjCMethod("request") func request() -> NSObject? { nil }
}

/// A navigation the navigation delegate decides on.
@ObjCClass("WKNavigationAction")
open class WKNavigationAction: NSObject {
    /// WKNavigationType: link 0, form 1, back/forward 2, reload 3, form
    /// resubmitted 4, other -1.
    var navigationType = -1
    var request: NSObject?
    /// Where it goes, with or without a request to show.
    var uri: String?
    var modifierFlags: UInt = 0
    var buttonNumber = 0
    let frame = WKFrameInfo()

    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCMethod("navigationType") func actionNavigationType() -> Int { navigationType }
    @ObjCMethod("request") func actionRequest() -> NSObject? { request }
    @ObjCMethod("modifierFlags") func actionModifierFlags() -> UInt { modifierFlags }
    @ObjCMethod("buttonNumber") func actionButtonNumber() -> Int { buttonNumber }
    @ObjCMethod("sourceFrame") func sourceFrame() -> WKFrameInfo { frame }
    @ObjCMethod("targetFrame") func targetFrame() -> WKFrameInfo? { frame }
    @ObjCMethod("shouldPerformDownload") func shouldPerformDownload() -> Bool { false }
}

/// What a page may do, as the navigation delegate leaves it.
@ObjCClass("WKWebpagePreferences")
open class WKWebpagePreferences: NSObject {
    var allowsContentJavaScript = true
    var preferredContentMode = 0
    var lockdownModeEnabled = false

    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCMethod("allowsContentJavaScript") func webpageAllowsContentJavaScript() -> Bool { allowsContentJavaScript }
    @ObjCMethod("setAllowsContentJavaScript:") func setAllowsContentJavaScript(_ value: Bool) { allowsContentJavaScript = value }
    @ObjCMethod("preferredContentMode") func webpagePreferredContentMode() -> Int { preferredContentMode }
    @ObjCMethod("setPreferredContentMode:") func setPreferredContentMode(_ value: Int) { preferredContentMode = value }
    @ObjCMethod("isLockdownModeEnabled") func isLockdownModeEnabled() -> Bool { lockdownModeEnabled }
    @ObjCMethod("setLockdownModeEnabled:") func setLockdownModeEnabled(_ value: Bool) { lockdownModeEnabled = value }
}

@ObjCClass("WKNavigation")
open class WKNavigation: NSObject {
    @ObjCMethod("init")
    public required override init() { super.init() }
}

@ObjCClass("WKPDFConfiguration")
open class WKPDFConfiguration: NSObject {
    fileprivate var rect = CGRect(x: .infinity, y: .infinity, width: 0, height: 0)
    fileprivate var transparent = false

    @ObjCMethod("init") public required override init() { super.init() }
    @ObjCMethod("rect") func pdfRect() -> CGRect { rect }
    @ObjCMethod("setRect:") func setRect(_ value: CGRect) { rect = value }
    @ObjCMethod("allowTransparentBackground") func allowTransparentBackground() -> Bool { transparent }
    @ObjCMethod("setAllowTransparentBackground:") func setAllowTransparentBackground(_ value: Bool) { transparent = value }

    @ObjCMethod("copyWithZone:")
    func copy(zone: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer {
        let copy = WKPDFConfiguration()
        copy.rect = rect
        copy.transparent = transparent
        return ObjCRuntime.retain(copy.objcObject)!
    }
}

@ObjCClass("WKFindConfiguration")
open class WKFindConfiguration: NSObject {
    fileprivate var backwards = false
    fileprivate var caseSensitive = false
    fileprivate var wraps = true

    @ObjCMethod("init") public required override init() { super.init() }
    @ObjCMethod("backwards") func searchesBackwards() -> Bool { backwards }
    @ObjCMethod("setBackwards:") func setBackwards(_ value: Bool) { backwards = value }
    @ObjCMethod("caseSensitive") func matchesCase() -> Bool { caseSensitive }
    @ObjCMethod("setCaseSensitive:") func setCaseSensitive(_ value: Bool) { caseSensitive = value }
    @ObjCMethod("wraps") func searchWraps() -> Bool { wraps }
    @ObjCMethod("setWraps:") func setWraps(_ value: Bool) { wraps = value }

    @ObjCMethod("copyWithZone:")
    func copy(zone: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer {
        let copy = WKFindConfiguration()
        copy.backwards = backwards
        copy.caseSensitive = caseSensitive
        copy.wraps = wraps
        return ObjCRuntime.retain(copy.objcObject)!
    }
}

@ObjCClass("WKFindResult")
open class WKFindResult: NSObject {
    fileprivate var matched = false
    @ObjCMethod("init") public required override init() { super.init() }
    @ObjCMethod("matchFound") func matchFound() -> Bool { matched }
    @ObjCMethod("copyWithZone:")
    func copy(zone: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer { ObjCRuntime.retain(objcObject)! }
}

// A retained WPE item keeps its URL and title even after a new navigation
// removes the forward branch. The list itself must not keep its view alive.
@ObjCClass("WKBackForwardListItem")
open class WKBackForwardListItem: NSObject {
    fileprivate var entry: UnsafeMutableRawPointer?

    @ObjCMethod("init")
    public required override init() { super.init() }

    deinit {
        if let entry { WPE.shared?.objectUnref(entry) }
    }

    @ObjCMethod("URL")
    func url() -> NSObject? {
        guard let entry, let uri = WPE.shared?.historyURI(entry) else { return nil }
        return Calls.url(String(cString: uri)).map(NSObject.init)
    }

    @ObjCMethod("initialURL")
    func initialURL() -> NSObject? {
        guard let entry, let uri = WPE.shared?.historyOriginalURI(entry) else { return nil }
        return Calls.url(String(cString: uri)).map(NSObject.init)
    }

    @ObjCMethod("title")
    func title() -> String? {
        guard let entry, let title = WPE.shared?.historyTitle(entry) else { return nil }
        return String(cString: title)
    }
}

@ObjCClass("WKBackForwardList")
open class WKBackForwardList: NSObject {
    fileprivate weak var content: WebContent?
    private var items: [Int: WKBackForwardListItem] = [:]

    @ObjCMethod("init")
    public required override init() { super.init() }

    // Relative positions change on every navigation. Match by the retained
    // engine object, since two visits to one URL are distinct history items.
    private func refresh() {
        #if !os(Android)
        guard let page = content?.page, let list = page.wpe.historyList(page.view) else {
            items.removeAll()
            return
        }
        var previous: [UnsafeMutableRawPointer: WKBackForwardListItem] = [:]
        for item in items.values {
            if let entry = item.entry { previous[entry] = item }
        }
        items.removeAll(keepingCapacity: true)
        for step in [-1, 1] {
            var index = step == -1 ? 0 : 1
            while let entry = page.wpe.historyItem(list, Int32(index)) {
                if let item = previous[entry] {
                    items[index] = item
                } else {
                    let item = WKBackForwardListItem()
                    item.entry = page.wpe.objectRef(entry)
                    items[index] = item
                }
                index += step
            }
        }
        #endif
    }

    @ObjCMethod("itemAtIndex:")
    func item(at index: Int) -> WKBackForwardListItem? {
        refresh()
        return items[index]
    }

    @ObjCMethod("currentItem") func currentItem() -> WKBackForwardListItem? { item(at: 0) }
    @ObjCMethod("backItem") func backItem() -> WKBackForwardListItem? { item(at: -1) }
    @ObjCMethod("forwardItem") func forwardItem() -> WKBackForwardListItem? { item(at: 1) }

    @ObjCMethod("backList")
    func backList() -> NSObject {
        refresh()
        return NSMutableArray.of(items.keys.filter { $0 < 0 }.sorted().compactMap { items[$0] })
    }

    @ObjCMethod("forwardList")
    func forwardList() -> NSObject {
        refresh()
        return NSMutableArray.of(items.keys.filter { $0 > 0 }.sorted().compactMap { items[$0] })
    }

    fileprivate func navigate(to item: WKBackForwardListItem) -> Bool {
        #if !os(Android)
        refresh()
        guard let page = content?.page, let entry = item.entry,
              items.values.contains(where: { $0 === item }) else { return false }
        page.wpe.goToHistoryItem(page.view, entry)
        return true
        #else
        return false
        #endif
    }
}

// MARK: - WKWebView

@ObjCClass("WKWebView")
open class WKWebView: NSView {
    var configuration = WKWebViewConfiguration()
    /// The part of the view other views cover (macOS 26), which pages lay
    /// out under: kept, as the page fills the view.
    var obscuredContentInsets = NSEdgeInsets()
    /// Not retained, as WebKit's.
    var navigationDelegate: UnsafeMutableRawPointer?
    var uiDelegate: UnsafeMutableRawPointer?
    var navigation: WKNavigation?
    var navigationFailed = false
    var drawsBackground = true
    var values: [String: NSObject] = [:]
    lazy var content: WebContent = makeContent()

    @ObjCMethod("initWithFrame:configuration:")
    public required init(frame: CGRect, configuration: WKWebViewConfiguration?) {
        super.init(frame: frame)
        if let configuration { self.configuration = configuration }
    }

    @ObjCMethod("initWithFrame:")
    public required init(frame: CGRect) { super.init(frame: frame) }

    public required init() { super.init() }

    @ObjCMethod("initWithCoder:")
    public required init(coder: NSObject?) { super.init(coder: coder) }

    private func makeContent() -> WebContent {
        let content = WebContent(self)
        let object = objcObject
        let configuration = configuration
        content.prepare = { [unowned content] page in
            if let name = configuration.applicationNameForUserAgent, content.customUserAgent == nil {
                page.setUserAgent("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) \(name)")
            }
            page.scriptMessage = { name, json in WKWebView.deliver(object, name, json) }
            page.decideNavigationLater = { uri, type, modifiers, button, decide in
                WKWebView.decide(object, uri: uri, type: type, modifiers: modifiers, button: button, decide)
            }
            configuration.userContentController.attach(page)
            page.schemeRequest = { request in WKWebView.startSchemeTask(object, request) }
            #if os(Android)
            WKWebView.connect(page, object, configuration)
            #endif
            for scheme in configuration.schemeHandlers.keys where !page.registerURLScheme(scheme) {
                WPE.log("\(scheme) can't be served by a handler: its loads fail")
            }
        }
        content.loadChanged = { event in WKWebView.loadChanged(object, event) }
        content.loadFailed = { committed, domain, code, message in
            WKWebView.loadFailed(object, committed: committed, domain: domain, code: code, message: message)
        }
        return content
    }

    @ObjCMethod("isFlipped") override func isFlipped() -> Bool { true }
    @ObjCMethod("acceptsFirstResponder") override func acceptsFirstResponder() -> Bool { true }
    @ObjCMethod("acceptsFirstMouse:") override func acceptsFirstMouse(_ event: NSObject?) -> Bool { true }

    @ObjCMethod("setFrameSize:")
    override func setFrameSize(_ size: CGSize) {
        Trace.log("web view: size \(size)")
        super.setFrameSize(size)
        content.resize()
    }

    @ObjCMethod("viewDidMoveToWindow")
    override func viewDidMoveToWindow() {
        Trace.log("web view: in a window, frame \(frame), superview \(superview.map { "\($0.frame)" } ?? "none")")
        #if os(Android)
        content.page?.layout()
        #endif
    }

    @ObjCMethod("configuration") func webConfiguration() -> WKWebViewConfiguration { configuration }
    @ObjCMethod("navigationDelegate") func webNavigationDelegate() -> NSObject? { navigationDelegate.map(NSObject.init) }
    @ObjCMethod("setNavigationDelegate:") func setNavigationDelegate(_ delegate: NSObject?) { navigationDelegate = delegate?.objcObject }
    @ObjCMethod("UIDelegate") func webUIDelegate() -> NSObject? { uiDelegate.map(NSObject.init) }
    @ObjCMethod("setUIDelegate:") func setUIDelegate(_ delegate: NSObject?) { uiDelegate = delegate?.objcObject }

    private func begin() -> WKNavigation {
        let navigation = WKNavigation()
        self.navigation = navigation
        navigationFailed = false
        return navigation
    }

    /// A navigation that fails at once: without WPE, the page can't load.
    private func failing() -> WKNavigation {
        let navigation = begin()
        let object = objcObject
        Dispatch.onMain {
            WKWebView.loadFailed(object, committed: false, domain: "NSURLErrorDomain", code: -1009, message: "Web views can't load pages here")
        }
        return navigation
    }

    @ObjCMethod("loadRequest:")
    func loadRequest(_ request: NSObject?) -> WKNavigation {
        content.load(request?.objcObject) ? begin() : failing()
    }

    /// loadRequest: for a URL alone, which needs no CFNetwork.
    func load(url: NSObject) { _ = content.load(url: url.objcObject) ? begin() : failing() }

    @ObjCMethod("loadFileURL:allowingReadAccessToURL:")
    func loadFileURL(_ url: NSObject?, allowingReadAccessTo directory: NSObject?) -> WKNavigation {
        content.load(Calls.request(url?.objcObject)) ? begin() : failing()
    }

    @ObjCMethod("loadHTMLString:baseURL:")
    func loadHTMLString(_ html: String?, baseURL: NSObject?) -> WKNavigation {
        content.loadHTML(html, baseURL: baseURL?.objcObject) ? begin() : failing()
    }

    @ObjCMethod("loadData:MIMEType:characterEncodingName:baseURL:")
    func loadData(_ data: NSObject?, mimeType: String?, encoding: String?, baseURL: NSObject?) -> WKNavigation {
        content.loadData(data, mimeType: mimeType, encoding: encoding, baseURL: baseURL?.objcObject) ? begin() : failing()
    }

    @ObjCMethod("customUserAgent") func webCustomUserAgent() -> String? { content.customUserAgent }
    @ObjCMethod("setCustomUserAgent:")
    func setCustomUserAgent(_ agent: String?) {
        content.customUserAgent = agent
        content.page?.setUserAgent(agent)
    }

    @ObjCMethod("URL") func url() -> NSObject? { Calls.url(content.page?.uri).map(NSObject.init) }
    @ObjCMethod("title") func title() -> String? { content.page?.title ?? "" }
    @ObjCMethod("isLoading") func isLoading() -> Bool { content.page?.isLoading ?? false }
    @ObjCMethod("estimatedProgress") func estimatedProgress() -> Double { content.page?.progress ?? 1 }
    private let history = WKBackForwardList()

    @ObjCMethod("backForwardList")
    func backForwardList() -> WKBackForwardList {
        history.content = content
        return history
    }

    @ObjCMethod("goToBackForwardListItem:")
    func goToBackForwardListItem(_ item: WKBackForwardListItem?) -> WKNavigation? {
        guard let item, backForwardList().navigate(to: item) else { return nil }
        return begin()
    }

    @ObjCMethod("canGoBack") func canGoBack() -> Bool { content.page?.canGoBack ?? false }
    @ObjCMethod("canGoForward") func canGoForward() -> Bool { content.page?.canGoForward ?? false }
    @ObjCMethod("goBack")
    func goBack() -> WKNavigation? {
        guard let page = content.page, page.canGoBack else { return nil }
        page.goBack()
        return begin()
    }
    @ObjCMethod("goForward")
    func goForward() -> WKNavigation? {
        guard let page = content.page, page.canGoForward else { return nil }
        page.goForward()
        return begin()
    }
    @ObjCMethod("reload")
    func reload() -> WKNavigation? {
        guard let page = content.page else { return nil }
        page.reload()
        return begin()
    }
    @ObjCMethod("stopLoading") func stopLoading() { content.page?.stopLoading() }
    @ObjCMethod("allowsBackForwardNavigationGestures") func allowsBackForwardNavigationGestures() -> Bool { false }
    @ObjCMethod("setAllowsBackForwardNavigationGestures:") func setAllowsBackForwardNavigationGestures(_ allows: Bool) {}
    @ObjCMethod("allowsMagnification") func allowsMagnification() -> Bool { false }
    @ObjCMethod("setAllowsMagnification:") func setAllowsMagnification(_ allows: Bool) {}
    @ObjCMethod("allowsLinkPreview") func allowsLinkPreview() -> Bool { false }
    @ObjCMethod("setAllowsLinkPreview:") func setAllowsLinkPreview(_ allows: Bool) {}
    @ObjCMethod("isInspectable") func isInspectable() -> Bool { false }
    @ObjCMethod("setInspectable:") func setInspectable(_ inspectable: Bool) {}
    @ObjCMethod("setUnderPageBackgroundColor:") func setUnderPageBackgroundColor(_ color: NSObject?) {}
    @ObjCMethod("magnification") func magnification() -> CGFloat { 1 }
    @ObjCMethod("setMagnification:centeredAtPoint:") func setMagnification(_ magnification: CGFloat, centeredAt point: CGPoint) {}

    /// The page plays no media of its own to close, pause or suspend.
    @ObjCMethod("closeAllMediaPresentationsWithCompletionHandler:")
    func closeAllMediaPresentations(completionHandler: ObjCBlock?) { if let completionHandler { Dispatch.onMain { Blocks.call(completionHandler) } } }
    @ObjCMethod("closeAllMediaPresentations") func closeAllMediaPresentations() {}
    @ObjCMethod("pauseAllMediaPlaybackWithCompletionHandler:")
    func pauseAllMediaPlayback(completionHandler: ObjCBlock?) { if let completionHandler { Dispatch.onMain { Blocks.call(completionHandler) } } }
    @ObjCMethod("setAllMediaPlaybackSuspended:completionHandler:")
    func setAllMediaPlaybackSuspended(_ suspended: Bool, completionHandler: ObjCBlock?) {
        if let completionHandler { Dispatch.onMain { Blocks.call(completionHandler) } }
    }
    /// WKMediaPlaybackStateNone.
    @ObjCMethod("requestMediaPlaybackStateWithCompletionHandler:")
    func requestMediaPlaybackState(completionHandler: ObjCBlock?) { if let completionHandler { Dispatch.onMain { Blocks.call(completionHandler, 0) } } }
    @ObjCMethod("pageZoom") func pageZoom() -> CGFloat { 1 }
    @ObjCMethod("setPageZoom:") func setPageZoom(_ zoom: CGFloat) {}
    @ObjCMethod("obscuredContentInsets") func webObscuredContentInsets() -> NSEdgeInsets { obscuredContentInsets }
    @ObjCMethod("setObscuredContentInsets:") func setObscuredContentInsets(_ insets: NSEdgeInsets) { obscuredContentInsets = insets }

    /// Private settings set by key: drawsBackground, kept.
    @ObjCMethod("setValue:forKey:")
    func setValue(_ value: NSObject?, forKey key: String?) {
        guard let key else { return }
        if key == "drawsBackground" { drawsBackground = Send.bool(value?.objcObject, "boolValue") }
        values[key] = value
    }
    @ObjCMethod("valueForKey:") func value(forKey key: String?) -> NSObject? { key.flatMap { values[$0] } }

    @ObjCMethod("findString:withConfiguration:completionHandler:")
    func find(_ text: String?, configuration: WKFindConfiguration?, completionHandler: ObjCBlock?) {
        let complete: (Bool) -> Void = { found in
            guard let completionHandler else { return }
            let result = WKFindResult()
            result.matched = found
            Blocks.call(completionHandler, result.objcObject)
        }
        guard let page = content.ensurePage() else {
            Dispatch.onMain { complete(false) }
            return
        }
        page.find(text ?? "", caseSensitive: configuration?.caseSensitive ?? false,
                  backwards: configuration?.backwards ?? false, wraps: configuration?.wraps ?? true,
                  completion: complete)
    }

    /// The script's value, as WebKit gives it: Foundation's for JSON's,
    /// nil for undefined.
    @ObjCMethod("evaluateJavaScript:completionHandler:")
    func evaluateJavaScript(_ script: String?, completionHandler: ObjCBlock?) {
        guard let page = content.ensurePage() else {
            guard let completionHandler else { return }
            Dispatch.onMain {
                Blocks.call(completionHandler, nil, Calls.error(domain: "WKErrorDomain", code: 1, description: "Web views can't run scripts here"))
            }
            return
        }
        page.evaluate(script ?? "") { result in
            guard let completionHandler else { return }
            switch result {
            case .success(let json):
                Blocks.call(completionHandler, json.flatMap(Calls.object(json:)), nil)
            case .failure(let error):
                // WKErrorJavaScriptExceptionOccurred.
                Blocks.call(completionHandler, nil, Calls.error(domain: "WKErrorDomain", code: 4, description: error.message))
            }
        }
    }

    @ObjCMethod("evaluateJavaScript:inFrame:inContentWorld:completionHandler:")
    func evaluateJavaScript(_ script: String?, frame: NSObject?, world: NSObject?, completionHandler: ObjCBlock?) {
        evaluateJavaScript(script, completionHandler: completionHandler)
    }

    /// WPE supplies the visible frame. Reject areas outside it instead of
    /// silently producing a truncated document.
    @ObjCMethod("createPDFWithConfiguration:completionHandler:")
    final func createPDF(configuration: WKPDFConfiguration?, completionHandler: ObjCBlock?) {
        guard let completionHandler else { return }
        let requested = configuration?.rect
        let rect = requested.flatMap { $0.origin.x == .infinity && $0.origin.y == .infinity ? nil : $0 } ?? bounds
        let data = framePDF(rect, transparent: configuration?.transparent ?? false)
        Dispatch.onMain {
            Blocks.call(completionHandler, data?.objcObject,
                        data == nil ? Calls.error(domain: "WKErrorDomain", code: 1,
                                                 description: "Cannot export the requested web view frame") : nil)
        }
    }

    private final func framePDF(_ rect: CGRect, transparent: Bool) -> NSObject? {
        guard rect.width > 0, rect.height > 0, rect.width.isFinite, rect.height.isFinite,
              rect.minX >= bounds.minX, rect.minY >= bounds.minY,
              rect.maxX <= bounds.maxX, rect.maxY <= bounds.maxY,
              let image = content.frameImage, CG.ready else { return nil }
        typealias Consumer = @convention(c) (CGRef) -> CGRef?
        typealias Create = @convention(c) (CGRef, UnsafePointer<CGRect>, CGRef?) -> CGRef?
        typealias Begin = @convention(c) (CGRef, UnsafePointer<CGRect>?) -> Void
        typealias End = @convention(c) (CGRef) -> Void
        typealias Fill = @convention(c) (CGRef, CGFloat, CGFloat, CGFloat, CGFloat) -> Void
        let framework = "/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics"
        guard let consume = Symbols.symbol(framework, "_CGDataConsumerCreateWithCFData"),
              let create = Symbols.symbol(framework, "_CGPDFContextCreate"),
              let begin = Symbols.symbol(framework, "_CGContextBeginPage"),
              let end = Symbols.symbol(framework, "_CGContextEndPage"),
              let close = Symbols.symbol(framework, "_CGPDFContextClose"),
              let fill = Symbols.symbol(framework, "_CGContextSetRGBFillColor"),
              let data = Classes.named("NSMutableData").flatMap({ Send.object($0.pointer, "data") }),
              let consumer = unsafeBitCast(consume, to: Consumer.self)(data) else { return nil }
        defer { CG.release(consumer) }
        var box = CGRect(origin: .zero, size: rect.size)
        guard let context = unsafeBitCast(create, to: Create.self)(consumer, &box, nil) else { return nil }
        defer { CG.release(context) }
        unsafeBitCast(begin, to: Begin.self)(context, nil)
        if !transparent {
            unsafeBitCast(fill, to: Fill.self)(context, 1, 1, 1, 1)
            CG.fillRect(context, box)
        }
        // Web coordinates start at the top left, PDF coordinates at the bottom left.
        CG.drawImage(context, CGRect(x: bounds.minX - rect.minX, y: rect.maxY - bounds.maxY,
                                     width: bounds.width, height: bounds.height), image)
        unsafeBitCast(end, to: End.self)(context)
        unsafeBitCast(close, to: End.self)(context)
        return Send.integer(data, "length") > 0 ? NSObject(data) : nil
    }

    /// The last frame, as an NSImage of the view's size.
    @ObjCMethod("takeSnapshotWithConfiguration:completionHandler:")
    func takeSnapshot(configuration: NSObject?, completionHandler: ObjCBlock?) {
        guard let completionHandler else { return }
        let image = content.frameImage.map { NSImage(cgImage: $0, size: bounds.size) }
        Dispatch.onMain {
            Blocks.call(completionHandler, image?.objcObject,
                        image == nil ? Calls.error(domain: "WKErrorDomain", code: 1, description: "The page has drawn nothing") : nil)
        }
    }

    // MARK: Input

    @ObjCMethod("mouseDown:") override func mouseDown(_ event: NSObject?) { if let event = event?.as(NSEvent.self) { content.mouse(event, button: 1, pressed: true) } }
    @ObjCMethod("mouseUp:") override func mouseUp(_ event: NSObject?) { if let event = event?.as(NSEvent.self) { content.mouse(event, button: 1, pressed: false) } }
    @ObjCMethod("rightMouseDown:") override func rightMouseDown(_ event: NSObject?) { if let event = event?.as(NSEvent.self) { content.mouse(event, button: 2, pressed: true) } }
    @ObjCMethod("rightMouseUp:") override func rightMouseUp(_ event: NSObject?) { if let event = event?.as(NSEvent.self) { content.mouse(event, button: 2, pressed: false) } }
    @ObjCMethod("mouseMoved:") override func mouseMoved(_ event: NSObject?) { if let event = event?.as(NSEvent.self) { content.mouse(event, button: nil, pressed: false) } }
    @ObjCMethod("mouseDragged:") override func mouseDragged(_ event: NSObject?) { if let event = event?.as(NSEvent.self) { content.mouse(event, button: nil, pressed: false) } }
    @ObjCMethod("scrollWheel:") override func scrollWheel(_ event: NSObject?) { if let event = event?.as(NSEvent.self) { content.scroll(event) } }
    /// Keys go to the page, but Tab, which moves the keyboard to the next
    /// key view, as Safari's default (pressing Tab doesn't go through a
    /// page's links) has it on macOS.
    @ObjCMethod("keyDown:")
    override func keyDown(_ eventObject: NSObject?) {
        guard let event = eventObject?.as(NSEvent.self) else { return }
        if event.keyCode == 0x30, event.modifierFlags & (ModifierFlags.command | ModifierFlags.option | ModifierFlags.control) == 0, let window {
            window.selectKeyView(forward: event.modifierFlags & ModifierFlags.shift == 0, from: self)
            return
        }
        content.key(event, pressed: true)
    }
    @ObjCMethod("keyUp:") override func keyUp(_ event: NSObject?) { if let event = event?.as(NSEvent.self) { content.key(event, pressed: false) } }

    // MARK: Callbacks from the page

    private static func view(_ object: UnsafeMutableRawPointer) -> WKWebView { WKWebView.objCInstance(object, ownership: .retain) }

    /// A load in a scheme the configuration's handler serves, given to it
    /// as a task through -webView:startURLSchemeTask:.
    static func startSchemeTask(_ object: UnsafeMutableRawPointer, _ request: SchemeRequest) {
        let view = view(object)
        let handler = view.configuration.schemeHandlers.first { $0.key.lowercased() == request.scheme }?.value
        guard let handler, Send.responds(handler.objcObject, "webView:startURLSchemeTask:") else {
            return request.fail("no handler for \(request.scheme)")
        }
        Trace.log("web view: \(request.method) \(request.url) to its scheme's handler")
        let task = WKURLSchemeTaskImpl()
        task.schemeRequest = request
        task.url = request.url
        // Kept until it is answered.
        _ = ObjCRuntime.retain(task.objcObject)
        Send.void(handler.objcObject, "webView:startURLSchemeTask:", object, task.objcObject)
    }

    /// A script message, to its handler's -userContentController:didReceiveScriptMessage:.
    static func deliver(_ object: UnsafeMutableRawPointer, _ name: String, _ json: String?) {
        let view = view(object)
        let controller = view.configuration.userContentController
        Trace.log("web view: message to \(name): \(json?.prefix(200) ?? "undefined")")
        guard let handler = controller.handler(named: name) else { return }
        let message = WKScriptMessage()
        message.name = name
        message.body = json.flatMap(Calls.object(json:)).map(NSObject.init)
        message.webViewObject = object
        Send.void(handler.objcObject, "userContentController:didReceiveScriptMessage:", controller.objcObject, message.objcObject)
    }

    /// Asks the navigation delegate whether a navigation goes ahead, with
    /// a WKNavigationAction (WebKit's navigation type, modifiers as
    /// NSEventModifierFlags) and a decision handler; without the delegate
    /// asking, it does. A delegate that cancels a link to open it in a
    /// browser, as a reader app's does, gets that here.
    static func decide(_ object: UnsafeMutableRawPointer, uri: String, type: Int32, modifiers: UInt32, button: UInt32,
                       _ decide: @escaping (Bool) -> Void) {
        let view = view(object)
        Trace.log("web view: navigation to \(uri), type \(type), modifiers \(modifiers), delegate \(view.navigationDelegate == nil ? "none" : "asked")")
        guard let delegate = view.navigationDelegate else { return decide(true) }
        let action = WKNavigationAction()
        // WebKitNavigationType: link 0, form 1, back/forward 2, reload 3,
        // form resubmitted 4, other 5.
        action.navigationType = (0...4).contains(type) ? Int(type) : -1
        action.request = Calls.request(Calls.url(uri)).map(NSObject.init)
        action.uri = uri
        // wpe_input_keyboard_modifier: control 1, shift 2, alt 4, meta 8.
        var flags: UInt = 0
        if modifiers & 1 != 0 { flags |= 1 << 18 }
        if modifiers & 2 != 0 { flags |= 1 << 17 }
        if modifiers & 4 != 0 { flags |= 1 << 19 }
        if modifiers & 8 != 0 { flags |= 1 << 20 }
        action.modifierFlags = flags
        action.buttonNumber = button > 0 ? Int(button) - 1 : 0
        // WKNavigationActionPolicy: cancel 0, allow 1, download 2.
        let withPreferences = "webView:decidePolicyForNavigationAction:preferences:decisionHandler:"
        let plain = "webView:decidePolicyForNavigationAction:decisionHandler:"
        if Send.responds(delegate, withPreferences) {
            let preferences = WKWebpagePreferences()
            let handler = Blocks.make { policy, _ in decide(policy == 1) }
            typealias F = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafeMutableRawPointer, UnsafeMutableRawPointer,
                                          UnsafeMutableRawPointer, UnsafeMutableRawPointer) -> Void
            unsafeBitCast(ObjCRuntime.msgSend, to: F.self)(delegate, ObjCRuntime.selector(withPreferences), object, action.objcObject,
                                                           preferences.objcObject, handler)
        } else if Send.responds(delegate, plain) {
            let handler = Blocks.make { policy, _ in decide(policy == 1) }
            typealias F = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafeMutableRawPointer, UnsafeMutableRawPointer,
                                          UnsafeMutableRawPointer) -> Void
            unsafeBitCast(ObjCRuntime.msgSend, to: F.self)(delegate, ObjCRuntime.selector(plain), object, action.objcObject, handler)
        } else {
            decide(true)
        }
    }

    static func loadChanged(_ object: UnsafeMutableRawPointer, _ event: Int32) {
        let view = view(object)
        guard let delegate = view.navigationDelegate else { return }
        let navigation = (view.navigation ?? WKNavigation()).objcObject
        switch event {
        case WPE.loadStarted:
            if Send.responds(delegate, "webView:didStartProvisionalNavigation:") {
                Send.void(delegate, "webView:didStartProvisionalNavigation:", object, navigation)
            }
        case WPE.loadCommitted:
            if Send.responds(delegate, "webView:didCommitNavigation:") { Send.void(delegate, "webView:didCommitNavigation:", object, navigation) }
        case WPE.loadFinished:
            // WebKit finishes a failed load too; the delegate heard it fail.
            guard !view.navigationFailed else { return }
            if Send.responds(delegate, "webView:didFinishNavigation:") { Send.void(delegate, "webView:didFinishNavigation:", object, navigation) }
        default:
            break
        }
    }

    static func loadFailed(_ object: UnsafeMutableRawPointer, committed: Bool, domain: String, code: Int, message: String) {
        let view = view(object)
        view.navigationFailed = true
        WPE.log("a load failed: \(domain) \(code): \(message)")
        guard let delegate = view.navigationDelegate else { return }
        let navigation = (view.navigation ?? WKNavigation()).objcObject
        let error = Calls.error(domain: "NSURLErrorDomain", code: code == 0 ? -1 : -code, description: message)
        let selector = committed ? "webView:didFailNavigation:withError:" : "webView:didFailProvisionalNavigation:withError:"
        if Send.responds(delegate, selector) { Calls.void(delegate, selector, object, navigation, error) }
    }
}

#if os(Android)
// MARK: - Android's web views

extension WKWebView {
    /// The page's properties, as WKWebView has them by KVO's names; the page changes them between the two notifications.
    private static let observedKeys = ["title": "title", "uri": "URL", "is-loading": "loading", "estimated-load-progress": "estimatedProgress",
                                       "can-go-back": "canGoBack", "can-go-forward": "canGoForward"]

    /// What an Android page does that WKWebView's delegates and observers hear of: its properties, the page's dialogs
    /// and the windows it opens.
    static func connect(_ page: WebPage, _ object: UnsafeMutableRawPointer, _ configuration: WKWebViewConfiguration) {
        if !configuration.preferences.javaScriptEnabled { page.setJavaScriptEnabled(false) }
        page.propertyWillChange = { name in
            if let key = observedKeys[name] { Send.void(object, "willChangeValueForKey:", key.objCArgument()) }
        }
        page.propertyChanged = { name in
            if let key = observedKeys[name] { Send.void(object, "didChangeValueForKey:", key.objCArgument()) }
        }
        page.scriptDialog = { kind, message, text, origin, answer in
            runDialog(object, kind, message, text, answer)
        }
        page.newWindow = { url, gesture in openWindow(object, url, gesture) }
        page.windowClosed = {
            let view = view(object)
            if let delegate = view.uiDelegate, Send.responds(delegate, "webViewDidClose:") { Send.void(delegate, "webViewDidClose:", object) }
        }
    }

    /// alert(), confirm() and prompt() through the UI delegate's panels. A page whose delegate has no panel for the
    /// dialog gets what a WKWebView without one gives: an alert closes, a confirm is refused, a prompt is cancelled.
    static func runDialog(_ object: UnsafeMutableRawPointer, _ kind: WebPage.ScriptDialog, _ message: String, _ text: String?,
                          _ answer: @escaping (Bool, String?) -> Void) {
        let view = view(object)
        let alert = "webView:runJavaScriptAlertPanelWithMessage:initiatedByFrame:completionHandler:"
        let confirm = "webView:runJavaScriptConfirmPanelWithMessage:initiatedByFrame:completionHandler:"
        let prompt = "webView:runJavaScriptTextInputPanelWithPrompt:defaultText:initiatedByFrame:completionHandler:"
        guard let delegate = view.uiDelegate else { return answer(kind == .alert, nil) }
        let frame = WKFrameInfo().objcObject
        typealias Four = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafeMutableRawPointer, UnsafeMutableRawPointer?,
                                         UnsafeMutableRawPointer, UnsafeMutableRawPointer) -> Void
        typealias Five = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafeMutableRawPointer, UnsafeMutableRawPointer?,
                                         UnsafeMutableRawPointer?, UnsafeMutableRawPointer, UnsafeMutableRawPointer) -> Void
        switch kind {
        case .alert where Send.responds(delegate, alert):
            let handler = Blocks.make { _, _ in answer(true, nil) }
            unsafeBitCast(ObjCRuntime.msgSend, to: Four.self)(delegate, ObjCRuntime.selector(alert), object, message.objCArgument(), frame, handler)
        case .confirm where Send.responds(delegate, confirm):
            let handler = Blocks.make { accepted, _ in answer(accepted & 0xff != 0, nil) }
            unsafeBitCast(ObjCRuntime.msgSend, to: Four.self)(delegate, ObjCRuntime.selector(confirm), object, message.objCArgument(), frame, handler)
        case .prompt where Send.responds(delegate, prompt):
            // The block's one argument is an object, in the integer slot Blocks.make hands first.
            let handler = Blocks.make { value, _ in
                let text = UnsafeMutableRawPointer(bitPattern: value)
                answer(text != nil, text.flatMap { Calls.string($0) })
            }
            unsafeBitCast(ObjCRuntime.msgSend, to: Five.self)(delegate, ObjCRuntime.selector(prompt), object, message.objCArgument(),
                                                              text?.objCArgument(), frame, handler)
        default:
            answer(kind == .alert, nil)
        }
    }

    /// window.open(): the UI delegate makes the web view for the new window, which loads the URL; without one the
    /// window is blocked, as WebKit has it.
    static func openWindow(_ object: UnsafeMutableRawPointer, _ url: String, _ gesture: Bool) {
        let view = view(object)
        let selector = "webView:createWebViewWithConfiguration:forNavigationAction:windowFeatures:"
        guard let delegate = view.uiDelegate, Send.responds(delegate, selector) else { return }
        let action = WKNavigationAction()
        action.navigationType = gesture ? 0 : -1
        action.request = Calls.request(Calls.url(url)).map(NSObject.init)
        typealias F = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafeMutableRawPointer, UnsafeMutableRawPointer,
                                      UnsafeMutableRawPointer, UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer?
        guard let created = unsafeBitCast(ObjCRuntime.msgSend, to: F.self)(delegate, ObjCRuntime.selector(selector), object,
                                                                           view.configuration.objcObject, action.objcObject, nil) else { return }
        let target = WKWebView.objCInstance(created, ownership: .retain)
        _ = target.content.load(Calls.request(Calls.url(url)))
    }
}
#endif

// MARK: - The legacy WebView

/// WebUndefined: JavaScript's undefined, as the legacy bridge gives it.
@ObjCClass("WebUndefined")
open class WebUndefined: NSObject {
    nonisolated(unsafe) static var shared: WebUndefined?

    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCClassMethod("undefined")
    static func undefined() -> WebUndefined {
        if let shared { return shared }
        let made = WebUndefined()
        shared = made
        return made
    }
}

/// A web view's window object. Values set on it are kept, for the app to
/// read back; scripts it evaluates run in the page, and their string,
/// number and Boolean values come back as Foundation's.
@ObjCClass("WebScriptObject")
open class WebScriptObject: NSObject {
    /// Not retained.
    var viewObject: UnsafeMutableRawPointer?
    var values: [String: NSObject] = [:]
    /// The methods scripts may call on each object in `values`, by key and
    /// script name.
    var methods: [String: [String: WebScripting.Method]] = [:]
    nonisolated(unsafe) static var warned = false

    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCClassMethod("throwException:") static func throwException(_ message: String?) -> Bool { false }

    private var page: WebPage? { viewObject.flatMap { WebView.objCInstance($0, ownership: .retain).content.page } }

    @ObjCMethod("setValue:forKey:")
    func setValue(_ value: NSObject?, forKey key: String?) {
        guard let key else { return }
        values[key] = value
        if !WebScriptObject.warned, !WPE.hasWebExtension {
            WebScriptObject.warned = true
            WPE.log("the page can't call \(key) and other Objective-C objects a WebView's window script object is given")
        }
    }

    @ObjCMethod("valueForKey:")
    func value(forKey key: String?) -> NSObject? {
        guard let key else { return nil }
        if let value = values[key] { return value }
        return evaluate("window[\(WebScriptObject.quoted(key))]")
    }

    @ObjCMethod("removeWebScriptKey:") func removeWebScriptKey(_ key: String?) { if let key { values[key] = nil } }

    @ObjCMethod("evaluateWebScript:") func evaluateWebScript(_ script: String?) -> NSObject? { evaluate(script ?? "") }

    @ObjCMethod("callWebScriptMethod:withArguments:")
    func callWebScriptMethod(_ name: String?, withArguments arguments: NSObject?) -> NSObject? {
        guard let name else { return WebUndefined.undefined() }
        var json = "[]"
        if let arguments, let data = Calls.object(ObjCRuntime.classObject("NSJSONSerialization"), "dataWithJSONObject:options:error:",
                                                  arguments.objcObject, int: 0, nil),
           let text = Send.object(ObjCRuntime.classObject("NSString"), "alloc").flatMap({ Calls.object($0, "initWithData:encoding:", data, int: 4, nil) }) {
            json = String(objCArgument: text)
            ObjCRuntime.release(text)
        }
        return evaluate("window[\(WebScriptObject.quoted(name))].apply(window, \(json))")
    }

    @ObjCMethod("stringRepresentation") func stringRepresentation() -> String { "[object Window]" }

    private func evaluate(_ script: String) -> NSObject? {
        guard let page else { return WebUndefined.undefined() }
        // JSON's value, through a string, as the page's evaluation gives one.
        guard let json = page.evaluateString("(function(){ var v = (\(script)); return v === undefined ? undefined : JSON.stringify(v); })()"),
              let object = Calls.object(json: json) else { return WebUndefined.undefined() }
        return NSObject(object)
    }

    static func quoted(_ text: String) -> String {
        var quoted = "\""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\"": quoted += "\\\""
            case "\\": quoted += "\\\\"
            case "\n": quoted += "\\n"
            default: quoted.unicodeScalars.append(scalar)
            }
        }
        return quoted + "\""
    }
}

@ObjCClass("WebFrame")
open class WebFrame: NSObject {
    /// Not retained.
    var viewObject: UnsafeMutableRawPointer?

    @ObjCMethod("init")
    public required override init() { super.init() }

    private var view: WebView? { viewObject.map { WebView.objCInstance($0, ownership: .retain) } }

    @ObjCMethod("webView") func webView() -> WebView? { view }
    @ObjCMethod("name") func name() -> String { "" }
    @ObjCMethod("parentFrame") func parentFrame() -> NSObject? { nil }
    @ObjCMethod("childFrames") func childFrames() -> NSObject { NSMutableArray.of([NSObject]()) }
    @ObjCMethod("loadRequest:") func loadRequest(_ request: NSObject?) { view?.load(request?.objcObject) }
    @ObjCMethod("loadHTMLString:baseURL:") func loadHTMLString(_ html: String?, baseURL: NSObject?) { view?.loadHTML(html, baseURL: baseURL?.objcObject) }
    @ObjCMethod("loadData:MIMEType:textEncodingName:baseURL:")
    func loadData(_ data: NSObject?, mimeType: String?, encoding: String?, baseURL: NSObject?) {
        view?.loadData(data, mimeType: mimeType, encoding: encoding, baseURL: baseURL?.objcObject)
    }
    @ObjCMethod("reload") func reload() { view?.content.page?.reload() }
    @ObjCMethod("stopLoading") func stopLoading() { view?.content.page?.stopLoading() }
    @ObjCMethod("windowObject") func windowObject() -> WebScriptObject? { view?.scriptObject }
    @ObjCMethod("globalContext") func globalContext() -> UnsafeMutableRawPointer? { nil }
    @ObjCMethod("DOMDocument") func domDocument() -> NSObject? { nil }
    private var committed: WebDataSource?
    private var provisional: WebDataSource?

    @ObjCMethod("dataSource") func dataSource() -> NSObject? { committed }
    @ObjCMethod("provisionalDataSource") func provisionalDataSource() -> NSObject? { provisional }

    // Keep the displayed document available while a replacement is pending.
    // Delegates query the frame synchronously during each load callback.
    func loadChanged(_ event: Int32, uri: String?, title: String?) {
        switch event {
        case WPE.loadStarted:
            let source = WebDataSource(request: Calls.request(Calls.url(uri)).map(NSObject.init))
            source.frame = self
            source.loading = true
            provisional = source
        case WPE.loadRedirected, WPE.loadCommitted:
            if let request = Calls.request(Calls.url(uri)) {
                provisional?.currentRequest = NSObject(request)
            }
            if event == WPE.loadCommitted {
                committed = provisional
                provisional = nil
            }
        case WPE.loadFinished:
            if provisional == nil {
                committed?.title = title
                committed?.loading = false
            }
            provisional?.loading = false
            provisional = nil
        default:
            break
        }
    }
    /// The page runs in another process, so its JavaScript has no context here.
    @ObjCMethod("javaScriptContext") func javaScriptContext() -> NSObject? { nil }
    @ObjCMethod("frameView") func frameView() -> WebFrameView { view?.frameView ?? WebFrameView() }
}

/// Metadata for the document being loaded in the web process.
@ObjCClass("WebDataSource")
open class WebDataSource: NSObject {
    weak var frame: WebFrame?
    var currentRequest: NSObject?
    var loading = false
    var title: String?
    var initialRequest: NSObject?

    @ObjCMethod("init") public required override init() { super.init() }
    @ObjCMethod("initWithRequest:")
    public required init(request: NSObject?) {
        super.init()
        initialRequest = request
    }

    @ObjCMethod("initialRequest") func dataSourceInitialRequest() -> NSObject? { initialRequest }
    @ObjCMethod("request") func dataSourceRequest() -> NSObject? { currentRequest ?? initialRequest }
    @ObjCMethod("response") func response() -> NSObject? { nil }
    @ObjCMethod("data") func data() -> NSObject? { nil }
    @ObjCMethod("webFrame") func webFrame() -> NSObject? { frame }
    @ObjCMethod("representation") func representation() -> NSObject? { nil }
    @ObjCMethod("webArchive") func webArchive() -> NSObject? { nil }
    @ObjCMethod("mainResource") func mainResource() -> NSObject? { nil }
    @ObjCMethod("subresources") func subresources() -> NSObject { NSMutableArray.of([NSObject]()) }
    @ObjCMethod("pageTitle") func pageTitle() -> String? { title }
    @ObjCMethod("textEncodingName") func textEncodingName() -> String? { nil }
    @ObjCMethod("unreachableURL") func unreachableURL() -> NSObject? { nil }
    @ObjCMethod("isLoading") func isLoading() -> Bool { loading }
}

/// What holds a frame's document. The page scrolls itself, in its own
/// process, so its document view is in no scroll view.
@ObjCClass("WebFrameView")
open class WebFrameView: NSView {
    /// Not retained.
    var webViewObject: UnsafeMutableRawPointer?
    lazy var documentViewObject = NSView(frame: .zero)

    public required init() { super.init() }
    @ObjCMethod("initWithFrame:") public required init(frame: CGRect) { super.init(frame: frame) }
    @ObjCMethod("initWithCoder:") public required init(coder: NSObject?) { super.init(coder: coder) }

    @ObjCMethod("documentView") func documentView() -> NSObject? { documentViewObject }
    @ObjCMethod("webFrame") func webFrame() -> NSObject? { webViewObject.flatMap { Send.object($0, "mainFrame") }.map(NSObject.init) }
    @ObjCMethod("allowsScrolling") func allowsScrolling() -> Bool { true }
    @ObjCMethod("setAllowsScrolling:") func setAllowsScrolling(_ value: Bool) {}
}

/// An application may install its own history subclass. Keep explicitly
/// supplied entries in memory, independently of WPE's navigation list.
@ObjCClass("WebHistory")
open class WebHistory: NSObject {
    nonisolated(unsafe) private static var shared: NSObject?
    private var items: [String: NSObject] = [:]

    @ObjCMethod("init") public required override init() { super.init() }
    @ObjCClassMethod("optionalSharedHistory") static func optionalSharedHistory() -> NSObject? { shared }
    @ObjCClassMethod("setOptionalSharedHistory:") static func setOptionalSharedHistory(_ history: NSObject?) {
        shared = history
    }

    @ObjCMethod("addItems:") func addItems(_ values: NSObject?) {
        for item in values?.as(NSArray.self)?.elements ?? [] {
            if let key = Calls.string(Send.object(item.objcObject, "URLString")) { items[key] = item }
        }
    }
    @ObjCMethod("removeItems:") func removeItems(_ values: NSObject?) {
        for item in values?.as(NSArray.self)?.elements ?? [] {
            if let key = Calls.string(Send.object(item.objcObject, "URLString")) { items[key] = nil }
        }
    }
    @ObjCMethod("removeAllItems") func removeAllItems() { items.removeAll() }
    @ObjCMethod("itemForURL:") func itemForURL(_ url: NSObject?) -> NSObject? {
        guard let key = Calls.string(Send.object(url?.objcObject, "absoluteString")) else { return nil }
        return items[key]
    }
}

/// A web view's settings: kept where they are read, otherwise accepted. They
/// change nothing yet, since WPE's settings are made with the page.
@ObjCClass("WebPreferences")
open class WebPreferences: NSObject {
    var identifier: String?
    var autosaves = false
    var javaScriptEnabled = true
    var defaultFontSize = 16
    var defaultFixedFontSize = 13
    var tabsToLinks = false
    var javaEnabled = false
    var plugInsEnabled = false
    var standardFontFamily = "Times"
    var fixedFontFamily = "Courier"
    var userStyleSheetEnabled = false
    var userStyleSheetLocation: NSObject?
    var minimumFontSize = 0
    var minimumLogicalFontSize = 9
    var javaScriptCanOpenWindowsAutomatically = false
    var loadsImagesAutomatically = true
    var allowsAnimatedImages = true
    var allowsAnimatedImageLooping = true
    var sansSerifFontFamily = "Helvetica"
    var serifFontFamily = "Times"
    var usesPageCache = true
    var cacheModel = 0
    var privateBrowsingEnabled = false
    var shouldPrintBackgrounds = false
    var respectStandardStyleKeyEquivalents = false
    var domPasteAllowed = false
    var defaultTextEncodingName = "ISO-8859-1"

    @ObjCClassMethod("_setInitialDefaultTextEncodingToSystemEncoding")
    static func useSystemEncoding() { standard.defaultTextEncodingName = "UTF-8" }

    @ObjCMethod("defaultTextEncodingName") func textEncoding() -> String { defaultTextEncodingName }
    @ObjCMethod("setDefaultTextEncodingName:") func setTextEncoding(_ name: String) { defaultTextEncodingName = name }
    @ObjCMethod("setRespectStandardStyleKeyEquivalents:") func setRespectStandardStyleKeyEquivalents(_ value: Bool) { respectStandardStyleKeyEquivalents = value }
    @ObjCMethod("respectStandardStyleKeyEquivalents") func respectsStyleKeys() -> Bool { respectStandardStyleKeyEquivalents }
    @ObjCMethod("setDOMPasteAllowed:") func setDOMPasteAllowed(_ value: Bool) { domPasteAllowed = value }
    @ObjCMethod("DOMPasteAllowed") func allowsDOMPaste() -> Bool { domPasteAllowed }

    nonisolated(unsafe) static let standard = WebPreferences()
    /// Web views with the same preferences identifier share one.
    nonisolated(unsafe) static var byIdentifier: [String: WebPreferences] = [:]

    static func preferences(identifier: String) -> WebPreferences {
        if let preferences = byIdentifier[identifier] { return preferences }
        let preferences = WebPreferences(identifier: identifier)
        byIdentifier[identifier] = preferences
        return preferences
    }

    @ObjCMethod("init") public required override init() { super.init() }
    @ObjCMethod("initWithCoder:") public required init(coder: NSObject?) { super.init() }
    @ObjCMethod("initWithIdentifier:")
    public required init(identifier: String?) {
        super.init()
        self.identifier = identifier
    }
    @ObjCClassMethod("standardPreferences") static func standardPreferences() -> WebPreferences { standard }

    @ObjCMethod("identifier") func preferencesIdentifier() -> String? { identifier }
    @ObjCMethod("setAutosaves:") func setAutosaves(_ value: Bool) { autosaves = value }
    @ObjCMethod("autosaves") func preferencesAutosaves() -> Bool { autosaves }
    @ObjCMethod("isJavaScriptEnabled") func isJavaScriptEnabled() -> Bool { javaScriptEnabled }
    @ObjCMethod("setJavaScriptEnabled:") func setJavaScriptEnabled(_ value: Bool) { javaScriptEnabled = value }
    @ObjCMethod("defaultFontSize") func preferencesDefaultFontSize() -> Int { defaultFontSize }
    @ObjCMethod("setDefaultFontSize:") func setDefaultFontSize(_ value: Int) { defaultFontSize = value }
    @ObjCMethod("defaultFixedFontSize") func preferencesDefaultFixedFontSize() -> Int { defaultFixedFontSize }
    @ObjCMethod("setDefaultFixedFontSize:") func setDefaultFixedFontSize(_ value: Int) { defaultFixedFontSize = value }
    @ObjCMethod("tabsToLinks") func preferencesTabsToLinks() -> Bool { tabsToLinks }
    @ObjCMethod("setTabsToLinks:") func setTabsToLinks(_ value: Bool) { tabsToLinks = value }
    @ObjCMethod("isJavaEnabled") func isJavaEnabled() -> Bool { javaEnabled }
    @ObjCMethod("setJavaEnabled:") func setJavaEnabled(_ value: Bool) { javaEnabled = value }
    @ObjCMethod("arePlugInsEnabled") func arePlugInsEnabled() -> Bool { plugInsEnabled }
    @ObjCMethod("setPlugInsEnabled:") func setPlugInsEnabled(_ value: Bool) { plugInsEnabled = value }
    @ObjCMethod("javaScriptCanOpenWindowsAutomatically") func preferencesJavaScriptCanOpenWindowsAutomatically() -> Bool { javaScriptCanOpenWindowsAutomatically }
    @ObjCMethod("setJavaScriptCanOpenWindowsAutomatically:") func setJavaScriptCanOpenWindowsAutomatically(_ value: Bool) { javaScriptCanOpenWindowsAutomatically = value }
    @ObjCMethod("loadsImagesAutomatically") func preferencesLoadsImagesAutomatically() -> Bool { loadsImagesAutomatically }
    @ObjCMethod("setLoadsImagesAutomatically:") func setLoadsImagesAutomatically(_ value: Bool) { loadsImagesAutomatically = value }
    @ObjCMethod("allowsAnimatedImages") func preferencesAllowsAnimatedImages() -> Bool { allowsAnimatedImages }
    @ObjCMethod("setAllowsAnimatedImages:") func setAllowsAnimatedImages(_ value: Bool) { allowsAnimatedImages = value }
    @ObjCMethod("allowsAnimatedImageLooping") func preferencesAllowsAnimatedImageLooping() -> Bool { allowsAnimatedImageLooping }
    @ObjCMethod("setAllowsAnimatedImageLooping:") func setAllowsAnimatedImageLooping(_ value: Bool) { allowsAnimatedImageLooping = value }
    @ObjCMethod("standardFontFamily") func preferencesStandardFontFamily() -> String { standardFontFamily }
    @ObjCMethod("setStandardFontFamily:") func setStandardFontFamily(_ value: String?) { standardFontFamily = value ?? "" }
    @ObjCMethod("fixedFontFamily") func preferencesFixedFontFamily() -> String { fixedFontFamily }
    @ObjCMethod("setFixedFontFamily:") func setFixedFontFamily(_ value: String?) { fixedFontFamily = value ?? "" }
    @ObjCMethod("sansSerifFontFamily") func preferencesSansSerifFontFamily() -> String { sansSerifFontFamily }
    @ObjCMethod("setSansSerifFontFamily:") func setSansSerifFontFamily(_ value: String?) { sansSerifFontFamily = value ?? "" }
    @ObjCMethod("serifFontFamily") func preferencesSerifFontFamily() -> String { serifFontFamily }
    @ObjCMethod("setSerifFontFamily:") func setSerifFontFamily(_ value: String?) { serifFontFamily = value ?? "" }
    @ObjCMethod("usesPageCache") func preferencesUsesPageCache() -> Bool { usesPageCache }
    @ObjCMethod("setUsesPageCache:") func setUsesPageCache(_ value: Bool) { usesPageCache = value }
    @ObjCMethod("cacheModel") func preferencesCacheModel() -> Int { cacheModel }
    @ObjCMethod("setCacheModel:") func setCacheModel(_ value: Int) { cacheModel = value }
    @ObjCMethod("privateBrowsingEnabled") func preferencesPrivateBrowsingEnabled() -> Bool { privateBrowsingEnabled }
    @ObjCMethod("setPrivateBrowsingEnabled:") func setPrivateBrowsingEnabled(_ value: Bool) { privateBrowsingEnabled = value }
    @ObjCMethod("shouldPrintBackgrounds") func preferencesShouldPrintBackgrounds() -> Bool { shouldPrintBackgrounds }
    @ObjCMethod("setShouldPrintBackgrounds:") func setShouldPrintBackgrounds(_ value: Bool) { shouldPrintBackgrounds = value }
    @ObjCMethod("userStyleSheetEnabled") func isUserStyleSheetEnabled() -> Bool { userStyleSheetEnabled }
    @ObjCMethod("setUserStyleSheetEnabled:") func setUserStyleSheetEnabled(_ value: Bool) { userStyleSheetEnabled = value }
    @ObjCMethod("userStyleSheetLocation") func preferencesUserStyleSheetLocation() -> NSObject? { userStyleSheetLocation }
    @ObjCMethod("setUserStyleSheetLocation:") func setUserStyleSheetLocation(_ value: NSObject?) { userStyleSheetLocation = value }
    @ObjCMethod("minimumFontSize") func preferencesMinimumFontSize() -> Int { minimumFontSize }
    @ObjCMethod("setMinimumFontSize:") func setMinimumFontSize(_ value: Int) { minimumFontSize = value }
    @ObjCMethod("minimumLogicalFontSize") func preferencesMinimumLogicalFontSize() -> Int { minimumLogicalFontSize }
    @ObjCMethod("setMinimumLogicalFontSize:") func setMinimumLogicalFontSize(_ value: Int) { minimumLogicalFontSize = value }
}

/// The DOM's root class. Pages run in another process, so frames have no
/// documents here; this is for the categories apps add to it.
@ObjCClass("DOMNode")
open class DOMNode: NSObject {
    @ObjCMethod("init") public required override init() { super.init() }
}

/// The old WebView lets HTML an app loads itself import local style sheets
/// whatever its base URL (NetNewsWire's articles are based at their feed's
/// site), which WPE refuses a page from elsewhere: such an @import in the
/// head is replaced by the file's own text. Only the head, which the app
/// writes: what follows may be a feed's.
enum LocalStyleSheets {
    static func inlined(_ html: String) -> String {
        guard let end = html.firstRange(of: "</head>") else { return html }
        var head = html[..<end.lowerBound]
        var result = ""
        while let start = head.firstRange(of: "@import \"file://") {
            let rest = head[start.upperBound...]
            guard let close = rest.firstRange(of: "\";") else { break }
            let path = decoded(rest[..<close.lowerBound])
            guard path.hasSuffix(".css"), let bytes = Files.read(path) else {
                result += head[..<close.upperBound]
                head = head[close.upperBound...]
                continue
            }
            let sheet = String(decoding: bytes, as: UTF8.self)
            // A sheet that would end its <style> element is left out.
            result += head[..<start.lowerBound]
            if sheet.firstRange(of: "</") == nil { result += sheet }
            head = head[close.upperBound...]
        }
        return result + head + html[end.lowerBound...]
    }

    /// A URL's path with its percent escapes taken out.
    private static func decoded(_ path: Substring) -> String {
        var bytes: [UInt8] = []
        var rest = Array(path.utf8)[...]
        while let byte = rest.popFirst() {
            if byte == UInt8(ascii: "%"), rest.count >= 2, let value = UInt8(String(decoding: rest.prefix(2), as: UTF8.self), radix: 16) {
                bytes.append(value)
                rest = rest.dropFirst(2)
            } else {
                bytes.append(byte)
            }
        }
        return String(decoding: bytes, as: UTF8.self)
    }
}

@ObjCClass("WebView")
open class WebView: NSView {
    /// Not retained, as WebKit's.
    var frameLoadDelegate: UnsafeMutableRawPointer?
    var policyDelegate: UnsafeMutableRawPointer?
    var uiDelegate: UnsafeMutableRawPointer?
    var resourceLoadDelegate: UnsafeMutableRawPointer?
    var downloadDelegate: UnsafeMutableRawPointer?
    var editingDelegate: UnsafeMutableRawPointer?
    var applicationName: String?
    var drawsBackground = true
    var preferences: NSObject?
    var groupName: String?
    lazy var mainFrame: WebFrame = makeFrame()
    lazy var scriptObject: WebScriptObject = makeScriptObject()
    /// The script object, once made.
    private weak var madeScriptObject: WebScriptObject?
    lazy var content: WebContent = makeContent()
    lazy var frameView: WebFrameView = {
        let view = WebFrameView()
        view.webViewObject = objcObject
        return view
    }()

    /// Schemes the app says load like local files: kept, as WPE gives pages
    /// no such distinction.
    nonisolated(unsafe) static var localSchemes: Set<String> = []
    @ObjCClassMethod("registerURLSchemeAsLocal:") static func registerURLSchemeAsLocal(_ scheme: String?) { scheme.map { _ = localSchemes.insert($0.lowercased()) } }

    // Keep the legacy document classes by scheme. WPE renders ordinary
    // requests itself and does not instantiate Cocoa document views.
    nonisolated(unsafe) static var representations: [String: (NSObject?, NSObject?)] = [:]
    @ObjCClassMethod("_registerViewClass:representationClass:forURLScheme:")
    static func register(_ view: NSObject?, representation: NSObject?, scheme: String) {
        representations[scheme.lowercased()] = (view, representation)
    }

    @ObjCMethod("_initWithFrame:frameName:groupName:usesDocumentViews:")
    public required init(frame: CGRect, frameName: String?, groupName: String?, usesDocumentViews: Bool) {
        super.init(frame: frame)
        self.groupName = groupName
    }

    @ObjCMethod("initWithFrame:frameName:groupName:")
    public required init(frame: CGRect, frameName: String?, groupName: String?) {
        super.init(frame: frame)
        self.groupName = groupName
    }

    @ObjCMethod("initWithFrame:")
    public required init(frame: CGRect) { super.init(frame: frame) }

    public required init() { super.init() }

    @ObjCMethod("initWithCoder:")
    public required init(coder: NSObject?) { super.init(coder: coder) }

    private func makeFrame() -> WebFrame {
        let frame = WebFrame()
        frame.viewObject = objcObject
        return frame
    }

    private func makeScriptObject() -> WebScriptObject {
        let object = WebScriptObject()
        object.viewObject = objcObject
        madeScriptObject = object
        return object
    }

    private func makeContent() -> WebContent {
        let content = WebContent(self)
        let object = objcObject
        content.prepare = { [unowned self, unowned content] page in
            page.propertyChanged = { [weak self] property in
                guard property == "estimated-load-progress", let self else { return }
                self.deliver { [weak self] in
                    guard let self else { return }
                    NSNotificationCenter.defaultCenter().post(name: "WebProgressEstimateChangedNotification", object: self)
                }
            }
            if let name = self.applicationName, !name.isEmpty, content.customUserAgent == nil {
                page.setUserAgent(WebView.standardUserAgent(name))
            }
        }
        content.firstLayout = { [unowned self] in
            self.deliver { [weak self] in
                guard let self else { return }
                self.tellFrameDelegate("webView:didFirstLayoutInFrame:")
                self.tellFrameDelegate("webView:didFirstVisuallyNonEmptyLayoutInFrame:")
            }
        }
        content.loadChanged = { [unowned self] event in
            let uri = self.content.page?.uri
            let title = self.content.page?.title
            self.deliver { WebView.loadChanged(object, event, uri: uri, title: title) }
        }
        content.loadFailed = { [unowned self] committed, domain, code, message in
            self.deliver { WebView.loadFailed(object, committed: committed, domain: domain, code: code, message: message) }
        }
        content.extensionMessage = { name, json in WebView.extensionMessage(object, name, json) }
        return content
    }

    @ObjCMethod("isFlipped") override func isFlipped() -> Bool { true }
    @ObjCMethod("acceptsFirstResponder") override func acceptsFirstResponder() -> Bool { true }
    @ObjCMethod("acceptsFirstMouse:") override func acceptsFirstMouse(_ event: NSObject?) -> Bool { true }

    @ObjCMethod("setFrameSize:")
    override func setFrameSize(_ size: CGSize) {
        super.setFrameSize(size)
        content.resize()
    }

    func load(_ request: UnsafeMutableRawPointer?) {
        if !javaScriptURLsAllowed, let url = Calls.absoluteString(Send.object(request, "URL")),
           url.lowercased().hasPrefix("javascript:") { return }
        if !content.load(request) { WebView.failSoon(objcObject) }
    }

    func loadHTML(_ html: String?, baseURL: UnsafeMutableRawPointer?) {
        let base = Calls.absoluteString(baseURL) ?? "about:blank"
        let page = base.hasPrefix("file:") ? html : html.map(LocalStyleSheets.inlined)
        if !content.loadHTML(page, baseURL: baseURL) { WebView.failSoon(objcObject) }
    }

    func loadData(_ data: NSObject?, mimeType: String?, encoding: String?, baseURL: UnsafeMutableRawPointer?) {
        if !content.loadData(data, mimeType: mimeType, encoding: encoding, baseURL: baseURL) {
            WebView.failSoon(objcObject)
        }
    }

    private static func failSoon(_ object: UnsafeMutableRawPointer) {
        Dispatch.onMain {
            WebView.loadFailed(object, committed: false, domain: "NSURLErrorDomain", code: 1009, message: "Web views can't load pages here")
        }
    }

    @ObjCMethod("mainFrame") func webMainFrame() -> WebFrame { mainFrame }
    @ObjCMethod("windowScriptObject") func windowScriptObject() -> WebScriptObject { scriptObject }
    @ObjCMethod("mainFrameURL") func mainFrameURL() -> String? { content.page?.uri }
    @ObjCMethod("setMainFrameURL:") func setMainFrameURL(_ url: String?) { load(Calls.request(Calls.url(url))) }
    @ObjCMethod("mainFrameTitle") func mainFrameTitle() -> String { content.page?.title ?? "" }
    @ObjCMethod("isLoading") func isLoading() -> Bool { content.page?.isLoading ?? false }
    @ObjCMethod("estimatedProgress") func estimatedProgress() -> Double { content.page?.progress ?? 1 }
    @ObjCMethod("reload:") func reload(_ sender: NSObject?) { content.page?.reload() }
    @ObjCMethod("stopLoading:") func stopLoading(_ sender: NSObject?) { content.page?.stopLoading() }
    @ObjCMethod("goBack") func goBack() -> Bool {
        guard let page = content.page, page.canGoBack else { return false }
        page.goBack()
        return true
    }
    @ObjCMethod("goForward") func goForward() -> Bool {
        guard let page = content.page, page.canGoForward else { return false }
        page.goForward()
        return true
    }
    @ObjCMethod("close")
    func close() {
        content.page?.stopLoading()
        releaseScriptValues()
    }

    /// Lets go of what the program gave the page's window object, as a
    /// Mac's web view does when it closes or goes: the objects hold the
    /// window object in turn (Feral's launchers keep theirs), and they would
    /// otherwise never go, their -dealloc never run. A WebView's content
    /// doesn't get them back.
    private func releaseScriptValues() {
        guard let madeScriptObject else { return }
        madeScriptObject.values = [:]
        madeScriptObject.methods = [:]
    }

    deinit { releaseScriptValues() }

    @ObjCMethod("stringByEvaluatingJavaScriptFromString:")
    func stringByEvaluatingJavaScript(from script: String?) -> String {
        guard let page = content.ensurePage() else { return "" }
        return page.evaluateString(script ?? "") ?? ""
    }

    @ObjCMethod("frameLoadDelegate") func webFrameLoadDelegate() -> NSObject? { frameLoadDelegate.map(NSObject.init) }
    @ObjCMethod("setFrameLoadDelegate:") func setFrameLoadDelegate(_ delegate: NSObject?) { frameLoadDelegate = delegate?.objcObject }
    @ObjCMethod("policyDelegate") func webPolicyDelegate() -> NSObject? { policyDelegate.map(NSObject.init) }
    @ObjCMethod("setPolicyDelegate:") func setPolicyDelegate(_ delegate: NSObject?) { policyDelegate = delegate?.objcObject }
    @ObjCMethod("UIDelegate") func webUIDelegate() -> NSObject? { uiDelegate.map(NSObject.init) }
    @ObjCMethod("setUIDelegate:") func setUIDelegate(_ delegate: NSObject?) { uiDelegate = delegate?.objcObject }
    @ObjCMethod("resourceLoadDelegate") func webResourceLoadDelegate() -> NSObject? { resourceLoadDelegate.map(NSObject.init) }
    @ObjCMethod("setResourceLoadDelegate:") func setResourceLoadDelegate(_ delegate: NSObject?) { resourceLoadDelegate = delegate?.objcObject }
    @ObjCMethod("downloadDelegate") func webDownloadDelegate() -> NSObject? { downloadDelegate.map(NSObject.init) }
    @ObjCMethod("setDownloadDelegate:") func setDownloadDelegate(_ delegate: NSObject?) { downloadDelegate = delegate?.objcObject }
    @ObjCMethod("editingDelegate") func webEditingDelegate() -> NSObject? { editingDelegate.map(NSObject.init) }
    @ObjCMethod("setEditingDelegate:") func setEditingDelegate(_ delegate: NSObject?) { editingDelegate = delegate?.objcObject }

    // Product names in a User-Agent are separated by spaces. An older
    // app may supply leading whitespace or an empty version after a slash.
    @ObjCClassMethod("_standardUserAgentWithApplicationName:")
    static func standardUserAgent(_ name: String?) -> String {
        let base = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko)"
        guard let name else { return base }
        let products = name.split(whereSeparator: { $0.isWhitespace }).map { product in
            product.last == "/" ? String(product.dropLast()) : String(product)
        }.filter { !$0.isEmpty }
        return ([base] + products).joined(separator: " ")
    }

    @ObjCMethod("userAgentForURL:")
    func userAgent(for url: NSObject?) -> String { content.customUserAgent ?? WebView.standardUserAgent(applicationName) }

    @ObjCMethod("applicationNameForUserAgent") func applicationNameForUserAgent() -> String? { applicationName }
    @ObjCMethod("setApplicationNameForUserAgent:") func setApplicationNameForUserAgent(_ name: String?) { applicationName = name }
    @ObjCMethod("customUserAgent") func webCustomUserAgent() -> String? { content.customUserAgent }
    @ObjCMethod("setCustomUserAgent:")
    func setCustomUserAgent(_ agent: String?) {
        content.customUserAgent = agent
        content.page?.setUserAgent(agent)
    }
    @ObjCMethod("drawsBackground") func webDrawsBackground() -> Bool { drawsBackground }
    @ObjCMethod("setDrawsBackground:") func setDrawsBackground(_ draws: Bool) { drawsBackground = draws }
    @ObjCMethod("preferences") func webPreferences() -> NSObject? { preferences }
    @ObjCMethod("setPreferences:") func setPreferences(_ preferences: NSObject?) { self.preferences = preferences }
    @ObjCMethod("preferencesIdentifier") func webPreferencesIdentifier() -> String? {
        preferences?.as(WebPreferences.self)?.identifier
    }
    @ObjCMethod("setPreferencesIdentifier:") func setPreferencesIdentifier(_ identifier: String?) {
        preferences = identifier.map { WebPreferences.preferences(identifier: $0) }
    }
    @ObjCMethod("groupName") func webGroupName() -> String? { groupName }
    @ObjCMethod("setGroupName:") func setGroupName(_ name: String?) { groupName = name }
    private var javaScriptURLsAllowed = true
    @ObjCMethod("_setJavaScriptURLsAreAllowed:") func setJavaScriptURLsAllowed(_ value: Bool) { javaScriptURLsAllowed = value }
    @ObjCMethod("_javaScriptURLsAreAllowed") func allowsJavaScriptURLs() -> Bool { javaScriptURLsAllowed }
    // Application-provided MIME handlers are distinct from types
    // WebKit treats as HTML. Class objects live for the process lifetime.
    nonisolated(unsafe) private static var handlers: [String: (ObjCClass, ObjCClass)] = [:]

    @ObjCClassMethod("registerViewClass:representationClass:forMIMEType:")
    static func registerViewClass(_ view: ObjCClass?, representation: ObjCClass?, type: String?) {
        guard let view, let representation, let type, !type.isEmpty else { return }
        handlers[type.lowercased()] = (view, representation)
    }

    @ObjCClassMethod("canShowMIMEType:")
    static func canShowMIMEType(_ type: String?) -> Bool {
        guard let type = type?.lowercased() else { return false }
        return handlers[type] != nil || canShowMIMETypeAsHTML(type)
    }

    @ObjCClassMethod("_viewClass:andRepresentationClass:forMIMEType:allowingPlugins:")
    static func getHandler(_ view: UnsafeMutableRawPointer?, representation: UnsafeMutableRawPointer?,
                           type: String?, allowingPlugins: Bool) -> Bool {
        guard let type, let pair = handlers[type.lowercased()] else { return false }
        view?.storeBytes(of: pair.0.pointer, as: UnsafeMutableRawPointer.self)
        representation?.storeBytes(of: pair.1.pointer, as: UnsafeMutableRawPointer.self)
        return true
    }

    @ObjCClassMethod("canShowMIMETypeAsHTML:")
    static func canShowMIMETypeAsHTML(_ type: String?) -> Bool {
        guard let type = type?.lowercased() else { return false }
        return type.hasPrefix("text/") || type == "application/xhtml+xml" || type == "application/xml"
    }

    private var callbacksDeferred = false
    private var pendingCallbacks: [() -> Void] = []

    @ObjCMethod("defersCallbacks") func defersCallbacks() -> Bool { callbacksDeferred }
    @ObjCMethod("setDefersCallbacks:")
    func setDefersCallbacks(_ value: Bool) {
        guard value != callbacksDeferred else { return }
        callbacksDeferred = value
        while !callbacksDeferred, !pendingCallbacks.isEmpty {
            let callback = pendingCallbacks.removeFirst()
            callback()
        }
    }

    private func deliver(_ callback: @escaping () -> Void) {
        if callbacksDeferred { pendingCallbacks.append(callback) }
        else { callback() }
    }

    private var maintainsHistory = true
    private var memoryCacheDelegateCallsEnabled = true
    private var formDelegate: UnsafeMutableRawPointer?
    @ObjCMethod("setMemoryCacheDelegateCallsEnabled:") func setCacheCallbacks(_ value: Bool) { memoryCacheDelegateCallsEnabled = value }
    @ObjCMethod("memoryCacheDelegateCallsEnabled") func cacheCallbacks() -> Bool { memoryCacheDelegateCallsEnabled }
    @ObjCMethod("_setFormDelegate:") func setFormDelegate(_ value: NSObject?) { formDelegate = value?.objcObject }
    @ObjCMethod("_formDelegate") func webFormDelegate() -> NSObject? { formDelegate.map(NSObject.init) }
    @ObjCMethod("canGoBack") func canGoBack() -> Bool { maintainsHistory && content.page?.canGoBack == true }
    @ObjCMethod("canGoForward") func canGoForward() -> Bool { maintainsHistory && content.page?.canGoForward == true }
    @ObjCMethod("setMaintainsBackForwardList:") func setMaintainsBackForwardList(_ value: Bool) { maintainsHistory = value }
    // The application can install a shared WebHistory independently of
    // the web process's per-view back/forward list.
    @ObjCMethod("_globalHistoryItem")
    func globalHistoryItem() -> NSObject? {
        guard let historyClass = Classes.named("WebHistory"),
              let history = Send.object(historyClass.pointer, "optionalSharedHistory"),
              let request = mainFrame.dataSource()?.as(WebDataSource.self)?.dataSourceRequest(),
              let url = Send.object(request.objcObject, "URL") else { return nil }
        return Send.object(history, "itemForURL:", url).map(NSObject.init)
    }

    // WPE owns the history and does not expose a Cocoa history list.
    @ObjCMethod("backForwardList") func backForwardList() -> NSObject? { nil }
    @ObjCMethod("setShouldCloseWithWindow:") func setShouldCloseWithWindow(_ value: Bool) {}
    @ObjCMethod("setShouldUpdateWhileOffscreen:") func setShouldUpdateWhileOffscreen(_ value: Bool) {}
    @ObjCMethod("setEditable:") func setEditable(_ value: Bool) {}
    @ObjCMethod("isEditable") func isEditable() -> Bool { false }
    @ObjCMethod("setMediaStyle:") func setMediaStyle(_ style: String?) {}
    @ObjCMethod("setHostWindow:") func setHostWindow(_ window: NSObject?) {}
    @ObjCMethod("mainFrameDocument") func mainFrameDocument() -> NSObject? { nil }
    @ObjCMethod("selectedDOMRange") func selectedDOMRange() -> NSObject? { nil }
    @ObjCMethod("setSelectedDOMRange:affinity:") func setSelectedDOMRange(_ range: NSObject?, affinity: UInt) {}
    @ObjCMethod("setPageSizeMultiplier:")
    func setPageSizeMultiplier(_ multiplier: Float) {
        _ = content.ensurePage()?.evaluateString("document.documentElement.style.zoom = \(multiplier)")
    }

    /// Private settings set by key, kept.
    @ObjCMethod("setValue:forKey:")
    func setValue(_ value: NSObject?, forKey key: String?) {
        if key == "drawsBackground" { drawsBackground = Send.bool(value?.objcObject, "boolValue") }
    }

    // MARK: Input

    @ObjCMethod("mouseDown:") override func mouseDown(_ event: NSObject?) { if let event = event?.as(NSEvent.self) { content.mouse(event, button: 1, pressed: true) } }
    @ObjCMethod("mouseUp:") override func mouseUp(_ event: NSObject?) { if let event = event?.as(NSEvent.self) { content.mouse(event, button: 1, pressed: false) } }
    @ObjCMethod("rightMouseDown:") override func rightMouseDown(_ event: NSObject?) { if let event = event?.as(NSEvent.self) { content.mouse(event, button: 2, pressed: true) } }
    @ObjCMethod("rightMouseUp:") override func rightMouseUp(_ event: NSObject?) { if let event = event?.as(NSEvent.self) { content.mouse(event, button: 2, pressed: false) } }
    @ObjCMethod("mouseMoved:") override func mouseMoved(_ event: NSObject?) { if let event = event?.as(NSEvent.self) { content.mouse(event, button: nil, pressed: false) } }
    @ObjCMethod("mouseDragged:") override func mouseDragged(_ event: NSObject?) { if let event = event?.as(NSEvent.self) { content.mouse(event, button: nil, pressed: false) } }
    @ObjCMethod("scrollWheel:") override func scrollWheel(_ event: NSObject?) { if let event = event?.as(NSEvent.self) { content.scroll(event) } }
    /// Keys go to the page, but Tab, which moves the keyboard to the next
    /// key view, as Safari's default (pressing Tab doesn't go through a
    /// page's links) has it on macOS.
    @ObjCMethod("keyDown:")
    override func keyDown(_ eventObject: NSObject?) {
        guard let event = eventObject?.as(NSEvent.self) else { return }
        if event.keyCode == 0x30, event.modifierFlags & (ModifierFlags.command | ModifierFlags.option | ModifierFlags.control) == 0, let window {
            window.selectKeyView(forward: event.modifierFlags & ModifierFlags.shift == 0, from: self)
            return
        }
        content.key(event, pressed: true)
    }
    @ObjCMethod("keyUp:") override func keyUp(_ event: NSObject?) { if let event = event?.as(NSEvent.self) { content.key(event, pressed: false) } }

    // MARK: Callbacks from the page: WebFrameLoadDelegate's

    private func tellFrameDelegate(_ selector: String) {
        guard let delegate = frameLoadDelegate, Send.responds(delegate, selector) else { return }
        Send.void(delegate, selector, objcObject, mainFrame.objcObject)
    }

    static func loadChanged(_ object: UnsafeMutableRawPointer, _ event: Int32, uri: String?, title: String?) {
        let view = WebView.objCInstance(object, ownership: .retain)
        view.mainFrame.loadChanged(event, uri: uri, title: title)
        if event == WPE.loadStarted {
            NSNotificationCenter.defaultCenter().post(name: "WebProgressStartedNotification", object: view)
        }
        defer {
            if event == WPE.loadFinished {
                NSNotificationCenter.defaultCenter().post(name: "WebProgressFinishedNotification", object: view)
            }
        }
        guard let delegate = view.frameLoadDelegate else { return }
        let frame = view.mainFrame.objcObject
        switch event {
        case WPE.loadStarted:
            view.tellFrameDelegate("webView:didStartProvisionalLoadForFrame:")
        case WPE.loadCommitted:
            view.tellFrameDelegate("webView:didCommitLoadForFrame:")
            // The window object is new with each page; with the web process
            // extension, the delegate hears of it as the page's own scripts
            // are about to run instead (scriptMessage).
            if !WPE.hasWebExtension, Send.responds(delegate, "webView:didClearWindowObject:forFrame:") {
                Calls.void(delegate, "webView:didClearWindowObject:forFrame:", object, view.scriptObject.objcObject, frame)
            }
        case WPE.loadFinished:
            if let title, Send.responds(delegate, "webView:didReceiveTitle:forFrame:") {
                Calls.void(delegate, "webView:didReceiveTitle:forFrame:", object, title.objCArgument(), frame)
            }
            view.tellFrameDelegate("webView:didFinishLoadForFrame:")
        default:
            break
        }
    }

    /// The web process extension's messages: the window object cleared, so
    /// the delegate sets its objects and the reply names them and their
    /// methods ({ key: [method…] }, or { key: { "value": … } } for a value
    /// that isn't an object); and a call of one of their methods
    /// ({ key, method, arguments }), answered with its result.
    static func extensionMessage(_ object: UnsafeMutableRawPointer, _ name: String, _ json: String) -> String? {
        let view = WebView.objCInstance(object, ownership: .retain)
        let script = view.scriptObject
        switch name {
        case "perry.cleared":
            script.values = [:]
            script.methods = [:]
            if let delegate = view.frameLoadDelegate, Send.responds(delegate, "webView:didClearWindowObject:forFrame:") {
                Calls.void(delegate, "webView:didClearWindowObject:forFrame:", object, script.objcObject, view.mainFrame.objcObject)
            }
            var entries: [String] = []
            for (key, value) in script.values {
                let quoted = WebScriptObject.quoted(key)
                let plain = ["NSString", "NSNumber", "NSNull", "NSArray", "NSDictionary"].contains {
                    ObjCRuntime.isKind(value.objcObject, of: ObjCRuntime.classObject($0))
                }
                if plain {
                    entries.append("\(quoted):{\"value\":\(WebScripting.json(value.objcObject))}")
                    continue
                }
                let methods = WebScripting.methods(of: value.objcObject)
                script.methods[key] = methods
                entries.append("\(quoted):[\(methods.keys.sorted().map(WebScriptObject.quoted).joined(separator: ","))]")
            }
            Trace.log("web view: window objects \(script.values.keys.sorted())")
            return "{\(entries.joined(separator: ","))}"
        case "perry.call":
            guard let call = WebScripting.parse(json),
                  let key = Send.object(call, "objectForKey:", "key".objCArgument()).map({ String(objCArgument: $0) }),
                  let methodName = Send.object(call, "objectForKey:", "method".objCArgument()).map({ String(objCArgument: $0) }),
                  let target = script.values[key], let method = script.methods[key]?[methodName] else { return "null" }
            let arguments = Send.object(call, "objectForKey:", "arguments".objCArgument())
            return WebScripting.call(target.objcObject, method, arguments)
        default:
            return nil
        }
    }

    static func loadFailed(_ object: UnsafeMutableRawPointer, committed: Bool, domain: String, code: Int, message: String) {
        let view = WebView.objCInstance(object, ownership: .retain)
        WPE.log("a load failed: \(domain) \(code): \(message)")
        guard let delegate = view.frameLoadDelegate else { return }
        let error = Calls.error(domain: "NSURLErrorDomain", code: code == 0 ? -1 : -abs(code), description: message)
        let selector = committed ? "webView:didFailLoadWithError:forFrame:" : "webView:didFailProvisionalLoadWithError:forFrame:"
        if Send.responds(delegate, selector) { Calls.void(delegate, selector, object, error, view.mainFrame.objcObject) }
    }
}

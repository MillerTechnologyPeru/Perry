#if os(Android)
import Glibc

// Android's WebView for AppKit's web views: WebPage, as WPE.swift has it, over android.webkit.WebView
// instead of WPE WebKit. The page is a native view over the SDL surface, placed at the NSView's frame
// (Android/App/PerryWebViews.java is the view host and the WebView's delegates), so there are no frames
// to show in the view's layer and no input to forward: touches and keys go to the WebView itself.
// Perry's thread calls PerryWebViews.call through libmain.so (Android/App/webview.c); what the pages do
// comes back on Android's UI thread and goes on to Perry's main queue.

/// The calls into PerryWebViews.java and the events from it, which libmain.so carries.
enum AndroidWebViews {
    // PerryWebViews' calls.
    static let create: Int32 = 1, destroy: Int32 = 2, loadURL: Int32 = 3, loadHTML: Int32 = 4, loadData: Int32 = 5, reload: Int32 = 6,
        stop: Int32 = 7, back: Int32 = 8, forward: Int32 = 9, evaluate: Int32 = 10, place: Int32 = 11, userAgent: Int32 = 12,
        addHandler: Int32 = 13, removeHandler: Int32 = 14, addScript: Int32 = 15, clearScripts: Int32 = 16, scheme: Int32 = 17,
        allow: Int32 = 18, dialog: Int32 = 19, schemeResponse: Int32 = 20, clearData: Int32 = 21, setCookie: Int32 = 22,
        getCookie: Int32 = 23, javaScript: Int32 = 24, background: Int32 = 25, loadFile: Int32 = 28
    // Its events.
    static let state: Int32 = 1, started: Int32 = 2, committed: Int32 = 3, finished: Int32 = 4, failed: Int32 = 5, message: Int32 = 6,
        evaluated: Int32 = 7, decide: Int32 = 8, alert: Int32 = 9, confirm: Int32 = 10, prompt: Int32 = 11, schemeRequest: Int32 = 12,
        newWindow: Int32 = 13, closed: Int32 = 14, cookies: Int32 = 15

    typealias Handler = @convention(c) (Int64, Int32, UnsafePointer<CChar>?, UnsafePointer<CChar>?, Int64) -> Void
    private typealias Call = @convention(c) (Int32, Int64, UnsafePointer<CChar>?, UnsafePointer<CChar>?, Int64, UnsafeRawPointer?, Int) -> Void

    private struct Bridge {
        let call: Call
    }

    /// libmain.so's functions, bound once; nil when the app has no PerryWebViews (an older APK).
    nonisolated(unsafe) private static let bridge: Bridge? = {
        guard let library = dlopen("libmain.so", RTLD_NOW | RTLD_NOLOAD) ?? dlopen("libmain.so", RTLD_NOW),
              let available = dlsym(library, "perry_webview_available"), let call = dlsym(library, "perry_webview_call"),
              let setHandler = dlsym(library, "perry_webview_set_handler"),
              unsafeBitCast(available, to: (@convention(c) () -> Int32).self)() != 0 else {
            WPE.log("this app has no Android web views (libmain.so lacks PerryWebViews); web views load nothing")
            return nil
        }
        unsafeBitCast(setHandler, to: (@convention(c) (Handler) -> Void).self)(WebPage.onEvent)
        return Bridge(call: unsafeBitCast(call, to: Call.self))
    }()

    static var available: Bool { bridge != nil }

    static func call(_ op: Int32, _ page: Int64, _ a: String? = nil, _ b: String? = nil, _ n: Int64 = 0, bytes: [UInt8]? = nil) {
        guard let bridge else { return }
        func with<R>(_ string: String?, _ body: (UnsafePointer<CChar>?) -> R) -> R {
            if let string { return string.withCString { body($0) } }
            return body(nil)
        }
        with(a) { a in
            with(b) { b in
                if let bytes {
                    bytes.withUnsafeBytes { bridge.call(op, page, a, b, n, $0.baseAddress ?? UnsafeRawPointer(bitPattern: 1), bytes.count) }
                } else {
                    bridge.call(op, page, a, b, n, nil, 0)
                }
            }
        }
    }
}

/// One web view's page: an android.webkit.WebView over the view's frame.
final class WebPage {
    typealias Pointer = UnsafeMutableRawPointer

    let id: Int64
    /// The view the page is over: its frame is the WebView's.
    weak var view: NSView?
    private(set) var size: (width: UInt32, height: UInt32)
    private(set) var scale: Float
    private var placement = ""
    private var closed = false

    /// Unused: a native view draws itself.
    var frame: ((UnsafeRawPointer, Int, Int, Int) -> Void)?
    /// WebKitLoadEvent: started, committed, finished.
    var loadChanged: ((Int32) -> Void)?
    /// A load failed: whether it had committed, then the domain, code and message.
    var loadFailed: ((Bool, String, Int, String) -> Void)?
    /// A property of the page's is about to change, and has changed, by WebKit's name: title, uri, is-loading,
    /// estimated-load-progress, and can-go-back and can-go-forward.
    var propertyWillChange: ((String) -> Void)?
    var propertyChanged: ((String) -> Void)?
    /// Unused: there is no web process extension.
    var extensionMessage: ((String, String) -> String?)?
    var decideNavigation: ((String, Int32) -> Bool)?
    var decideNavigationLater: ((String, Int32, UInt32, UInt32, @escaping (Bool) -> Void) -> Void)?
    /// A script message: the handler's name and the message's body as JSON (nil for undefined).
    var scriptMessage: ((String, String?) -> Void)?
    /// A load in a scheme the app answers.
    var schemeRequest: ((SchemeRequest) -> Void)?
    /// alert(), confirm() and prompt(): the kind, message, default text and the page's URL, and what to call with
    /// whether it was accepted and the text.
    var scriptDialog: ((ScriptDialog, String, String?, String?, @escaping (Bool, String?) -> Void) -> Void)?
    /// window.open(): the URL, and whether a gesture opened it.
    var newWindow: ((String, Bool) -> Void)?
    var windowClosed: (() -> Void)?

    enum ScriptDialog { case alert, confirm, prompt }

    private(set) var title: String?
    private(set) var uri: String?
    private(set) var isLoading = false
    private(set) var progress: Double = 0
    private(set) var canGoBack = false
    private(set) var canGoForward = false

    nonisolated(unsafe) private static var nextID: Int64 = 1
    nonisolated(unsafe) private static var pages: [Int64: Unmanaged<WebPage>] = [:]
    nonisolated(unsafe) private static var evaluations: [Int64: (String?) -> Void] = [:]
    nonisolated(unsafe) private static var nextToken: Int64 = 1

    init?(width: UInt32, height: UInt32, scale: Float) {
        guard AndroidWebViews.available, AndroidViewHosts.start() else { return nil }
        id = WebPage.nextID
        WebPage.nextID += 1
        size = (max(width, 1), max(height, 1))
        self.scale = scale
        WebPage.pages[id] = Unmanaged.passUnretained(self)
        AndroidWebViews.call(AndroidWebViews.create, id, nil)
        poll()
    }

    deinit {
        WebPage.pages[id] = nil
        AndroidWebViews.call(AndroidWebViews.destroy, id)
    }

    /// Drops the callbacks into the page's view, which has gone, while something else keeps the page.
    func detach() {
        (frame, loadChanged, loadFailed, propertyChanged, propertyWillChange, decideNavigation, scriptMessage) = (nil, nil, nil, nil, nil, nil, nil)
        extensionMessage = nil
        decideNavigationLater = nil
        schemeRequest = nil
        scriptDialog = nil
        newWindow = nil
        windowClosed = nil
        closed = true
        AndroidWebViews.call(AndroidWebViews.place, id, "0,0,1,1,0")
    }

    // MARK: Placement

    /// The WebView takes the view's frame in the window, in pixels from the SDL surface's top left, while the view is
    /// in a window that shows it. Views move without a word (a scrolled or split ancestor's), so it is looked at as
    /// often as it can change.
    func layout() {
        guard !closed else { return }
        var text = "0,0,1,1,0"
        if let view, let window = view.window, let content = window.contentView, window.visible, !view.isHiddenOrHasHiddenAncestor() {
            let rect = view.convert(view.bounds, to: content)
            let pixels = Double(window.displayScale)
            let top = content.flipped ? rect.minY : content.bounds.height - rect.maxY
            let width = max(Int((rect.width * pixels).rounded()), 1), height = max(Int((rect.height * pixels).rounded()), 1)
            text = "\(Int((rect.minX * pixels).rounded())),\(Int((top * pixels).rounded())),\(width),\(height),1"
        }
        guard text != placement else { return }
        placement = text
        AndroidWebViews.call(AndroidWebViews.place, id, text)
    }

    private func poll() {
        Dispatch.after(nanoseconds: 100_000_000) { [weak self] in
            guard let self, !self.closed else { return }
            self.layout()
            self.poll()
        }
    }

    func resize(width: UInt32, height: UInt32, scale: Float) {
        size = (max(width, 1), max(height, 1))
        self.scale = scale
        layout()
    }

    // MARK: Loading

    @discardableResult
    func loadBytes(_ data: UnsafeRawBufferPointer, mimeType: String, encoding: String, baseURI: String) -> Bool {
        AndroidWebViews.call(AndroidWebViews.loadData, id, baseURI, mimeType + "\n" + encoding, bytes: Array(data))
        return true
    }

    func loadHTML(_ html: String, baseURI: String?) {
        AndroidWebViews.call(AndroidWebViews.loadHTML, id, baseURI, html)
    }

    func loadURI(_ uri: String) {
        AndroidWebViews.call(uri.hasPrefix("file:") ? AndroidWebViews.loadFile : AndroidWebViews.loadURL, id, uri)
    }

    func goBack() { AndroidWebViews.call(AndroidWebViews.back, id) }
    func goForward() { AndroidWebViews.call(AndroidWebViews.forward, id) }
    func reload() { AndroidWebViews.call(AndroidWebViews.reload, id) }
    func stopLoading() { AndroidWebViews.call(AndroidWebViews.stop, id) }

    func setUserAgent(_ agent: String?) { AndroidWebViews.call(AndroidWebViews.userAgent, id, agent ?? "") }
    func setJavaScriptEnabled(_ enabled: Bool) { AndroidWebViews.call(AndroidWebViews.javaScript, id, nil, nil, enabled ? 1 : 0) }

    /// ARGB, as Android's setBackgroundColor.
    func setBackgroundColor(argb: UInt32) { AndroidWebViews.call(AndroidWebViews.background, id, nil, nil, Int64(Int32(bitPattern: argb))) }

    // MARK: Scripts

    struct EvaluationError: Error {
        let domain: String
        let code: Int
        let message: String
    }

    /// Runs `script` in the page; `completion` hears its value as JSON (nil for undefined) or the exception's message.
    /// The script runs as the page's own, at the top level; its value is what the last expression gives.
    func evaluate(_ script: String, completion: @escaping (Result<String?, EvaluationError>) -> Void) {
        let token = WebPage.nextToken
        WebPage.nextToken += 1
        // u: undefined, v: a value (JSON), e: an exception. A value that has no JSON is undefined.
        let wrapped = "(function(){try{var v=(0,eval)(\(WebPage.literal(script)));if(v===undefined)return 'u';"
            + "var j=JSON.stringify(v);return j===undefined?'u':'v'+j;}catch(e){return 'e'+String(e&&e.message||e);}})()"
        WebPage.evaluations[token] = { raw in
            guard let raw = raw.flatMap(WebPage.unquote), let kind = raw.first else {
                return completion(.failure(EvaluationError(domain: "WKErrorDomain", code: 4, message: "The script gave no result")))
            }
            let rest = String(raw.dropFirst())
            switch kind {
            case "v": completion(.success(rest))
            case "e": completion(.failure(EvaluationError(domain: "WKErrorDomain", code: 4, message: rest)))
            default: completion(.success(nil))
            }
        }
        AndroidWebViews.call(AndroidWebViews.evaluate, id, wrapped, nil, token)
    }

    /// Android's WebView says nothing of when it has drawn: a frame's time after the script.
    func afterRendering(_ body: @escaping () -> Void) {
        evaluate("new Promise(r => requestAnimationFrame(() => requestAnimationFrame(r))).then(() => 0)") { _ in
            Dispatch.after(nanoseconds: 50_000_000) { body() }
        }
    }

    /// Waiting for a script would block the queue its answer comes on: unavailable.
    func evaluateString(_ script: String) -> String? {
        WPE.log("scripts can't be waited for on Android; \(script.prefix(40)) gives nothing")
        return nil
    }

    func callAsync(_ body: String, completion: @escaping (Result<String?, EvaluationError>) -> Void) {
        evaluate("(async function(){\(body)\n})()", completion: completion)
    }

    func addMessageHandler(_ name: String) { AndroidWebViews.call(AndroidWebViews.addHandler, id, name) }
    func removeMessageHandler(_ name: String) { AndroidWebViews.call(AndroidWebViews.removeHandler, id, name) }

    func addUserScript(_ source: String, atStart: Bool, mainFrameOnly: Bool) {
        AndroidWebViews.call(AndroidWebViews.addScript, id, source, atStart ? "start" : "end")
    }

    func removeAllUserScripts() { AndroidWebViews.call(AndroidWebViews.clearScripts, id) }

    // MARK: URL schemes

    /// Schemes the WebView loads itself.
    static let reservedSchemes: Set<String> = ["http", "https", "ws", "wss", "ftp", "file", "about", "data", "blob", "javascript", "resource", "content"]

    /// Has requests for `given`'s URLs reach `schemeRequest`. False for a name that isn't a scheme, or one the WebView
    /// loads itself.
    @discardableResult
    func registerURLScheme(_ given: String) -> Bool {
        let scheme = given.lowercased()
        let letters: ClosedRange<Unicode.Scalar> = "a"..."z", digits: ClosedRange<Unicode.Scalar> = "0"..."9"
        guard let first = scheme.unicodeScalars.first, letters.contains(first),
              scheme.unicodeScalars.allSatisfy({ letters.contains($0) || digits.contains($0) || "+-.".unicodeScalars.contains($0) }),
              !WebPage.reservedSchemes.contains(scheme) else { return false }
        AndroidWebViews.call(AndroidWebViews.scheme, id, scheme)
        return true
    }

    // MARK: Input: the WebView takes it

    func pointer(motion: Bool, x: Int32, y: Int32, button: UInt32, pressed: Bool, modifiers: UInt32) {}
    func axis(x: Int32, y: Int32, dx: Double, dy: Double, modifiers: UInt32) {}
    func key(symbol: UInt32, hardwareCode: UInt32, pressed: Bool, modifiers: UInt32) {}

    // MARK: Events

    /// Android's UI thread: the event goes on to Perry's main queue.
    static let onEvent: AndroidWebViews.Handler = { page, kind, a, b, n in
        let first = a.map { String(cString: $0) }, second = b.map { String(cString: $0) }
        Dispatch.onMain { WebPage.receive(page, kind, first, second, n) }
    }

    private static func receive(_ id: Int64, _ kind: Int32, _ a: String?, _ b: String?, _ n: Int64) {
        if kind == AndroidWebViews.cookies { return }
        guard let page = pages[id]?.takeUnretainedValue() else {
            if kind == AndroidWebViews.schemeRequest {
                AndroidWebViews.call(AndroidWebViews.schemeResponse, id, "text/plain", "500", n, bytes: [])
            }
            return
        }
        page.receive(kind, a, b, n)
    }

    private func receive(_ kind: Int32, _ a: String?, _ b: String?, _ n: Int64) {
        switch kind {
        case AndroidWebViews.state:
            update(url: a, title: b, flags: n)
        case AndroidWebViews.started:
            loadChanged?(WPE.loadStarted)
        case AndroidWebViews.committed:
            loadChanged?(WPE.loadCommitted)
        case AndroidWebViews.finished:
            loadChanged?(WPE.loadFinished)
        case AndroidWebViews.failed:
            // Android's error codes, as NSURLError's (which WKWebView negates): host lookup, connect, timeout, IO.
            let codes: [Int64: Int] = [-2: 1003, -6: 1004, -8: 1001, -7: 1005, -10: 1002, -12: 1000, -14: 1100, -11: 1200, -4: 1013]
            loadFailed?(false, "NSURLErrorDomain", codes[n] ?? 1, a ?? "The page failed to load")
        case AndroidWebViews.message:
            let json = b.flatMap { $0.isEmpty ? nil : $0 }
            scriptMessage?(a ?? "", json)
        case AndroidWebViews.evaluated:
            if let done = WebPage.evaluations.removeValue(forKey: n) { done(a) }
        case AndroidWebViews.decide:
            let url = a ?? ""
            // WebKitNavigationType: link 0, other 5.
            let type: Int32 = b == "link" ? 0 : 5
            let allow = { (allowed: Bool) in if allowed { AndroidWebViews.call(AndroidWebViews.allow, self.id, url) } }
            if let decide = decideNavigationLater {
                decide(url, type, 0, 0, allow)
            } else if let decide = decideNavigation {
                allow(decide(url, type))
            } else {
                allow(true)
            }
        case AndroidWebViews.alert, AndroidWebViews.confirm, AndroidWebViews.prompt:
            let dialog: ScriptDialog = kind == AndroidWebViews.alert ? .alert : kind == AndroidWebViews.confirm ? .confirm : .prompt
            let id = self.id
            let answer = { (accepted: Bool, text: String?) in
                AndroidWebViews.call(AndroidWebViews.dialog, id, text, accepted ? "1" : "0", n)
            }
            guard let scriptDialog else { return answer(dialog == .alert, nil) }
            scriptDialog(dialog, a ?? "", dialog == .prompt ? b : nil, uri, answer)
        case AndroidWebViews.schemeRequest:
            let request = SchemeRequest(page: id, token: n, url: a ?? "", method: b ?? "GET")
            guard let schemeRequest else { return request.fail("nothing answers \(request.url)") }
            schemeRequest(request)
        case AndroidWebViews.newWindow:
            newWindow?(a ?? "", b == "1")
        case AndroidWebViews.closed:
            windowClosed?()
        default:
            break
        }
    }

    /// The page's URL, title, history and progress, as Android's WebView has them: WebKit's properties change as they do.
    private func update(url: String?, title: String?, flags: Int64) {
        let loading = flags & 4 != 0
        let progress = loading ? Double(flags >> 8) / 100 : 1
        let back = flags & 1 != 0, forward = flags & 2 != 0
        var changes: [(String, () -> Void)] = []
        if url != uri { changes.append(("uri", { self.uri = url })) }
        if title != self.title { changes.append(("title", { self.title = title })) }
        if loading != isLoading { changes.append(("is-loading", { self.isLoading = loading })) }
        if progress != self.progress { changes.append(("estimated-load-progress", { self.progress = progress })) }
        if back != canGoBack { changes.append(("can-go-back", { self.canGoBack = back })) }
        if forward != canGoForward { changes.append(("can-go-forward", { self.canGoForward = forward })) }
        for (name, change) in changes {
            propertyWillChange?(name)
            change()
            propertyChanged?(name)
        }
    }

    // MARK: Strings

    /// A JavaScript string literal of `text`.
    static func literal(_ text: String) -> String {
        var out = "\""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\u{2028}": out += "\\u2028"
            case "\u{2029}": out += "\\u2029"
            default:
                if scalar.value < 32 {
                    let digits = String(scalar.value, radix: 16)
                    out += "\\u" + String(repeating: "0", count: max(0, 4 - digits.count)) + digits
                } else {
                    out.unicodeScalars.append(scalar)
                }
            }
        }
        return out + "\""
    }

    /// The text of a JSON string literal, as evaluateJavascript hands a string back; nil for any other value.
    static func unquote(_ literal: String) -> String? {
        guard literal.hasPrefix("\""), literal.hasSuffix("\""), literal.count >= 2 else { return nil }
        var out = String.UnicodeScalarView()
        var scalars = literal.unicodeScalars.dropFirst().dropLast().makeIterator()
        var high: UInt32?
        func emit(_ value: UInt32) {
            if let first = high {
                high = nil
                if (0xDC00...0xDFFF).contains(value), let scalar = Unicode.Scalar(0x10000 + ((first - 0xD800) << 10) + (value - 0xDC00)) {
                    return out.append(scalar)
                }
            }
            if (0xD800...0xDBFF).contains(value) { high = value; return }
            if let scalar = Unicode.Scalar(value) { out.append(scalar) }
        }
        while let scalar = scalars.next() {
            guard scalar == "\\" else { emit(scalar.value); continue }
            guard let escape = scalars.next() else { break }
            switch escape {
            case "n": emit(10)
            case "t": emit(9)
            case "r": emit(13)
            case "b": emit(8)
            case "f": emit(12)
            case "u":
                var value: UInt32 = 0
                for _ in 0..<4 { if let digit = scalars.next().flatMap({ UInt32(String($0), radix: 16) }) { value = value << 4 | digit } }
                emit(value)
            default: emit(escape.value)
            }
        }
        return String(out)
    }
}

/// A page's request for a URL in a scheme the app answers, kept until it is answered, once. One let go unanswered
/// fails, so the page doesn't wait for it.
final class SchemeRequest {
    let url: String
    /// GET, or POST for a form or a fetch with a body.
    let method: String
    var scheme: String { String(url.prefix { $0 != ":" }).lowercased() }
    private let page: Int64
    private var token: Int64?

    init(page: Int64, token: Int64, url: String, method: String) {
        self.page = page
        self.token = token
        self.url = url
        self.method = method
    }

    deinit {
        guard let token else { return }
        AndroidWebViews.call(AndroidWebViews.schemeResponse, page, "text/plain", "500", token, bytes: [])
    }

    /// Answers with a status, the type of the body, and the body.
    func finish(status: Int, contentType: String?, body: [UInt8]) {
        guard let token = take() else { return }
        AndroidWebViews.call(AndroidWebViews.schemeResponse, page, contentType ?? "application/octet-stream", String(status), token, bytes: body)
    }

    /// Fails the request: the page sees a failed load.
    func fail(_ message: String) {
        guard let token = take() else { return }
        AndroidWebViews.call(AndroidWebViews.schemeResponse, page, "text/plain", "500", token, bytes: Array(message.utf8))
    }

    private func take() -> Int64? {
        defer { token = nil }
        return token
    }
}
#endif

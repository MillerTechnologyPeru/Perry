import CPerryGeometry
import PerryObjCInterop

// AuthenticationServices' web authentication session for Mac apps: OAuth
// and other web sign-ins, which on a Mac run in the browser or a window of
// their own. Here it is a window with a WKWebView loading the session's URL,
// titled with the site it shows. A navigation to the callback (the URL
// scheme given, or what the callback object matches) ends the session: the
// window closes and the completion handler gets that URL. Closing the
// window cancels it. Without WPE, the session cannot start. Pages share the
// web views' data store, so an ephemeral session's cookies are not kept
// apart.

@ObjCConstants
enum WebAuthenticationConstants {
    static let ASWebAuthenticationSessionErrorDomain = "com.apple.AuthenticationServices.WebAuthenticationSession"
    static let ASAuthorizationErrorDomain = "com.apple.AuthenticationServices.AuthorizationError"
    /// ASAuthorizationOpenIDOperation.
    static let ASAuthorizationOperationImplicit = "implicit"
    static let ASAuthorizationOperationLogin = "login"
    static let ASAuthorizationOperationRefresh = "refresh"
    static let ASAuthorizationOperationLogout = "logout"
    /// ASAuthorizationScope, the scopes a sign-in request names.
    static let ASAuthorizationScopeEmail = "email"
    static let ASAuthorizationScopeFullName = "full_name"
}

/// The URL that ends a session: one with a scheme of the app's, or an https
/// one at a host and path.
@ObjCClass("ASWebAuthenticationSessionCallback")
open class ASWebAuthenticationSessionCallback: NSObject {
    var scheme = ""
    var host: String?
    var path = ""

    @ObjCMethod("init") public required override init() { super.init() }

    @ObjCClassMethod("callbackWithCustomScheme:")
    static func callback(customScheme scheme: String?) -> ASWebAuthenticationSessionCallback {
        let callback = ASWebAuthenticationSessionCallback()
        callback.scheme = scheme ?? ""
        return callback
    }

    @ObjCClassMethod("callbackWithHTTPSHost:path:")
    static func callback(httpsHost host: String?, path: String?) -> ASWebAuthenticationSessionCallback {
        let callback = ASWebAuthenticationSessionCallback()
        (callback.scheme, callback.host, callback.path) = ("https", host ?? "", path ?? "")
        return callback
    }

    @ObjCMethod("matchesURL:")
    func matches(url: NSObject?) -> Bool {
        guard let url = url?.objcObject, let scheme = Self.string(url, "scheme"),
              scheme.lowercased() == self.scheme.lowercased() else { return false }
        guard let host else { return true }
        guard Self.string(url, "host")?.lowercased() == host.lowercased() else { return false }
        let found = Self.string(url, "path") ?? ""
        return found == path || (found.isEmpty && path == "/") || (found == "/" && path.isEmpty)
    }

    static func string(_ url: UnsafeMutableRawPointer, _ part: String) -> String? {
        Send.object(url, part).map { String(objCArgument: $0) }
    }
}

@ObjCClass("ASWebAuthenticationSession")
open class ASWebAuthenticationSession: NSObject {
    var url: NSObject?
    var callback: NSObject?
    var completion: ObjCBlock?
    /// Not retained, as Darwin's is weak.
    var provider: UnsafeMutableRawPointer?
    var ephemeral = false
    var headers: NSObject?
    var started = false
    var finished = false
    /// The window and its page, while they show.
    var window: NSWindow?
    var page: WKWebView?
    /// Keeps the session until it ends, as its window's delegate.
    var showing: ASWebAuthenticationSession?

    /// ASWebAuthenticationSessionErrorCodeCanceledLogin.
    static let canceledLogin = 1
    /// ASWebAuthenticationSessionErrorCodePresentationContextInvalid.
    static let presentationContextInvalid = 3

    @ObjCMethod("initWithURL:callbackURLScheme:completionHandler:")
    public required init(url: NSObject?, callbackURLScheme scheme: String?, completionHandler: ObjCBlock?) {
        super.init()
        (self.url, completion) = (url, completionHandler)
        callback = scheme.map { ASWebAuthenticationSessionCallback.callback(customScheme: $0) }
    }

    /// macOS 14.4's, with an ASWebAuthenticationSessionCallback.
    @ObjCMethod("initWithURL:callback:completionHandler:")
    public required init(url: NSObject?, callback: NSObject?, completionHandler: ObjCBlock?) {
        super.init()
        (self.url, self.callback, completion) = (url, callback, completionHandler)
    }

    @ObjCMethod("presentationContextProvider") func presentationContextProvider() -> NSObject? { provider.map(NSObject.init) }
    @ObjCMethod("setPresentationContextProvider:") func setPresentationContextProvider(_ provider: NSObject?) { self.provider = provider?.objcObject }
    @ObjCMethod("prefersEphemeralWebBrowserSession") func prefersEphemeralWebBrowserSession() -> Bool { ephemeral }
    @ObjCMethod("setPrefersEphemeralWebBrowserSession:") func setPrefersEphemeralWebBrowserSession(_ ephemeral: Bool) { self.ephemeral = ephemeral }
    @ObjCMethod("additionalHeaderFields") func additionalHeaderFields() -> NSObject? { headers }
    @ObjCMethod("setAdditionalHeaderFields:") func setAdditionalHeaderFields(_ headers: NSObject?) { self.headers = headers }

    static var hasEngine: Bool {
        #if os(Android)
        return true
        #else
        return WPE.shared != nil
        #endif
    }

    /// Whether the session can start: there is a web engine.
    @ObjCMethod("canStart") func canStart() -> Bool { !started && url != nil && Self.hasEngine }

    /// Shows the window; false when the session has started or can't.
    @ObjCMethod("start")
    func start() -> Bool {
        guard canStart() else { return false }
        started = true
        showing = self
        nonisolated(unsafe) let session = self
        Dispatch.onMain { session.present() }
        return true
    }

    /// Closes the window; the handler hears the login was canceled.
    @ObjCMethod("cancel")
    func cancel() {
        nonisolated(unsafe) let session = self
        Dispatch.onMain { session.finish(url: nil, errorCode: Self.canceledLogin) }
    }

    // MARK: The window

    private func present() {
        guard !finished, let url else { return }
        // The window the app names is where a Mac puts the sign-in; one of
        // its own goes over it, in the middle of the screen.
        if let provider, Send.responds(provider, "presentationAnchorForWebAuthenticationSession:"),
           Send.object(provider, "presentationAnchorForWebAuthenticationSession:", objcObject) == nil {
            return finish(url: nil, errorCode: Self.presentationContextInvalid)
        }
        let size = CGSize(width: 520, height: 640)
        // Titled, closable, resizable.
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: 1 | 2 | 8, backing: 2, defer: false)
        window.releasedWhenClosed = false
        window.setDelegate(self)
        let page = WKWebView(frame: CGRect(origin: .zero, size: size), configuration: nil)
        page.autoresizingMask = 2 | 16
        page.setNavigationDelegate(self)
        window.contentView?.addSubview(page)
        (self.window, self.page) = (window, page)
        showSite(of: url)
        window.center()
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(page)
        page.load(url: url)
    }

    /// The title says whose page it is, which the page itself can't change.
    private func showSite(of url: NSObject) {
        let host = ASWebAuthenticationSessionCallback.string(url.objcObject, "host") ?? ""
        window?.setTitle(host.isEmpty ? "Sign In" : "Sign In — \(host)")
    }

    /// The callback ends the session instead of loading.
    @ObjCMethod("webView:decidePolicyForNavigationAction:decisionHandler:")
    func webView(_ view: NSObject?, decidePolicyFor action: NSObject?, decisionHandler: ObjCBlock) {
        guard let uri = action?.as(WKNavigationAction.self)?.uri,
              let address = Send.object(ObjCRuntime.classObject("NSURL"), "URLWithString:", uri.objCArgument()).map(NSObject.init),
              let callback, callback.sendMatchesURL(address) else { return Blocks.call(decisionHandler, 1) }
        Blocks.call(decisionHandler, 0)
        nonisolated(unsafe) let (session, url) = (self, address)
        Dispatch.onMain { session.finish(url: url, errorCode: nil) }
    }

    @ObjCMethod("webView:didCommitNavigation:")
    func webView(_ view: NSObject?, didCommit navigation: NSObject?) {
        if let url = page?.url() { showSite(of: url) }
    }

    @ObjCMethod("windowShouldClose:")
    func windowShouldClose(_ sender: NSObject?) -> Bool {
        cancel()
        return false
    }

    /// Closes the window and tells the handler, once.
    private func finish(url: NSObject?, errorCode: Int?) {
        guard !finished else { return }
        finished = true
        defer { showing = nil }
        page?.setNavigationDelegate(nil)
        page?.stopLoading()
        window?.setDelegate(nil)
        window?.close()
        (page, window) = (nil, nil)
        guard let completion else { return }
        self.completion = nil
        let error = errorCode.map { code -> UnsafeMutableRawPointer? in
            typealias Make = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafeMutableRawPointer?, Int, UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer?
            return unsafeBitCast(ObjCRuntime.msgSend, to: Make.self)(
                ObjCRuntime.classObject("NSError"), ObjCRuntime.selector("errorWithDomain:code:userInfo:"),
                WebAuthenticationConstants.ASWebAuthenticationSessionErrorDomain.objCArgument(), code, nil)
        }
        typealias Invoke = @convention(c) (UnsafeMutableRawPointer, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> Void
        completion.function(as: Invoke.self)(completion.object, url?.objcObject, error ?? nil)
    }
}

extension NSObject {
    @ObjCMethod("matchesURL:") func sendMatchesURL(_ url: NSObject) -> Bool
}

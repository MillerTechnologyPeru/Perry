import FoundationEssentials
import Glibc
import PerryObjCInterop
import PerryURLLoading

// Proxy auto-configuration: CFNetworkExecuteProxyAutoConfigurationScript and
// CFNetworkExecuteProxyAutoConfigurationURL. A PAC script is JavaScript;
// JavaScriptCore's C API (the JavaScriptCore provider's, which is
// WebKitGTK's) runs it with the helper functions PAC scripts expect, and
// the string FindProxyForURL returns becomes the list of proxy
// dictionaries CFNetworkCopyProxiesForURL gives. The result reaches the
// callback once the returned run loop source is serviced, as on Darwin.

// MARK: - JavaScriptCore

/// The C API's functions, as the JavaScriptCore provider exports them.
/// Its types are all pointers.
final class JavaScript: @unchecked Sendable {
    typealias Pointer = UnsafeMutableRawPointer
    typealias Exception = UnsafeMutablePointer<Pointer?>?
    typealias Callback = @convention(c) (Pointer?, Pointer?, Pointer?, Int, UnsafePointer<Pointer?>?, Exception) -> Pointer?

    let createContext: @convention(c) (Pointer?) -> Pointer?
    let releaseContext: @convention(c) (Pointer?) -> Void
    let createString: @convention(c) (UnsafePointer<CChar>?) -> Pointer?
    let releaseString: @convention(c) (Pointer?) -> Void
    let evaluate: @convention(c) (Pointer?, Pointer?, Pointer?, Pointer?, Int32, Exception) -> Pointer?
    let globalObject: @convention(c) (Pointer?) -> Pointer?
    let getProperty: @convention(c) (Pointer?, Pointer?, Pointer?, Exception) -> Pointer?
    let setProperty: @convention(c) (Pointer?, Pointer?, Pointer?, Pointer?, UInt32, Exception) -> Void
    let toObject: @convention(c) (Pointer?, Pointer?, Exception) -> Pointer?
    let isFunction: @convention(c) (Pointer?, Pointer?) -> Bool
    let call: @convention(c) (Pointer?, Pointer?, Pointer?, Int, UnsafePointer<Pointer?>?, Exception) -> Pointer?
    let makeString: @convention(c) (Pointer?, Pointer?) -> Pointer?
    let makeNull: @convention(c) (Pointer?) -> Pointer?
    let isString: @convention(c) (Pointer?, Pointer?) -> Bool
    let copyString: @convention(c) (Pointer?, Pointer?, Exception) -> Pointer?
    let maximumSize: @convention(c) (Pointer?) -> Int
    let getUTF8: @convention(c) (Pointer?, UnsafeMutablePointer<CChar>?, Int) -> Int
    let makeFunction: @convention(c) (Pointer?, Pointer?, Callback?) -> Pointer?

    /// Nil when the JavaScriptCore provider can't be had.
    static let shared: JavaScript? = {
        guard let lookup = providerSymbolLookup else { return nil }
        let library = "/System/Library/Frameworks/JavaScriptCore.framework/JavaScriptCore"
        func symbol<T>(_ name: String, _ type: T.Type) -> T? {
            library.withCString { library in
                name.withCString { lookup(library, $0) }
            }.map { unsafeBitCast($0, to: type) }
        }
        guard let createContext = symbol("_JSGlobalContextCreate", (@convention(c) (Pointer?) -> Pointer?).self),
              let releaseContext = symbol("_JSGlobalContextRelease", (@convention(c) (Pointer?) -> Void).self),
              let createString = symbol("_JSStringCreateWithUTF8CString", (@convention(c) (UnsafePointer<CChar>?) -> Pointer?).self),
              let releaseString = symbol("_JSStringRelease", (@convention(c) (Pointer?) -> Void).self),
              let evaluate = symbol("_JSEvaluateScript", (@convention(c) (Pointer?, Pointer?, Pointer?, Pointer?, Int32, Exception) -> Pointer?).self),
              let globalObject = symbol("_JSContextGetGlobalObject", (@convention(c) (Pointer?) -> Pointer?).self),
              let getProperty = symbol("_JSObjectGetProperty", (@convention(c) (Pointer?, Pointer?, Pointer?, Exception) -> Pointer?).self),
              let setProperty = symbol("_JSObjectSetProperty", (@convention(c) (Pointer?, Pointer?, Pointer?, Pointer?, UInt32, Exception) -> Void).self),
              let toObject = symbol("_JSValueToObject", (@convention(c) (Pointer?, Pointer?, Exception) -> Pointer?).self),
              let isFunction = symbol("_JSObjectIsFunction", (@convention(c) (Pointer?, Pointer?) -> Bool).self),
              let call = symbol("_JSObjectCallAsFunction", (@convention(c) (Pointer?, Pointer?, Pointer?, Int, UnsafePointer<Pointer?>?, Exception) -> Pointer?).self),
              let makeString = symbol("_JSValueMakeString", (@convention(c) (Pointer?, Pointer?) -> Pointer?).self),
              let makeNull = symbol("_JSValueMakeNull", (@convention(c) (Pointer?) -> Pointer?).self),
              let isString = symbol("_JSValueIsString", (@convention(c) (Pointer?, Pointer?) -> Bool).self),
              let copyString = symbol("_JSValueToStringCopy", (@convention(c) (Pointer?, Pointer?, Exception) -> Pointer?).self),
              let maximumSize = symbol("_JSStringGetMaximumUTF8CStringSize", (@convention(c) (Pointer?) -> Int).self),
              let getUTF8 = symbol("_JSStringGetUTF8CString", (@convention(c) (Pointer?, UnsafeMutablePointer<CChar>?, Int) -> Int).self),
              let makeFunction = symbol("_JSObjectMakeFunctionWithCallback", (@convention(c) (Pointer?, Pointer?, Callback?) -> Pointer?).self)
        else { return nil }
        return JavaScript(createContext, releaseContext, createString, releaseString, evaluate, globalObject, getProperty, setProperty,
                          toObject, isFunction, call, makeString, makeNull, isString, copyString, maximumSize, getUTF8, makeFunction)
    }()

    private init(_ createContext: @escaping @convention(c) (Pointer?) -> Pointer?,
                 _ releaseContext: @escaping @convention(c) (Pointer?) -> Void,
                 _ createString: @escaping @convention(c) (UnsafePointer<CChar>?) -> Pointer?,
                 _ releaseString: @escaping @convention(c) (Pointer?) -> Void,
                 _ evaluate: @escaping @convention(c) (Pointer?, Pointer?, Pointer?, Pointer?, Int32, Exception) -> Pointer?,
                 _ globalObject: @escaping @convention(c) (Pointer?) -> Pointer?,
                 _ getProperty: @escaping @convention(c) (Pointer?, Pointer?, Pointer?, Exception) -> Pointer?,
                 _ setProperty: @escaping @convention(c) (Pointer?, Pointer?, Pointer?, Pointer?, UInt32, Exception) -> Void,
                 _ toObject: @escaping @convention(c) (Pointer?, Pointer?, Exception) -> Pointer?,
                 _ isFunction: @escaping @convention(c) (Pointer?, Pointer?) -> Bool,
                 _ call: @escaping @convention(c) (Pointer?, Pointer?, Pointer?, Int, UnsafePointer<Pointer?>?, Exception) -> Pointer?,
                 _ makeString: @escaping @convention(c) (Pointer?, Pointer?) -> Pointer?,
                 _ makeNull: @escaping @convention(c) (Pointer?) -> Pointer?,
                 _ isString: @escaping @convention(c) (Pointer?, Pointer?) -> Bool,
                 _ copyString: @escaping @convention(c) (Pointer?, Pointer?, Exception) -> Pointer?,
                 _ maximumSize: @escaping @convention(c) (Pointer?) -> Int,
                 _ getUTF8: @escaping @convention(c) (Pointer?, UnsafeMutablePointer<CChar>?, Int) -> Int,
                 _ makeFunction: @escaping @convention(c) (Pointer?, Pointer?, Callback?) -> Pointer?) {
        self.createContext = createContext
        self.releaseContext = releaseContext
        self.createString = createString
        self.releaseString = releaseString
        self.evaluate = evaluate
        self.globalObject = globalObject
        self.getProperty = getProperty
        self.setProperty = setProperty
        self.toObject = toObject
        self.isFunction = isFunction
        self.call = call
        self.makeString = makeString
        self.makeNull = makeNull
        self.isString = isString
        self.copyString = copyString
        self.maximumSize = maximumSize
        self.getUTF8 = getUTF8
        self.makeFunction = makeFunction
    }

    /// A JavaScript string (+1) for `text`, which `body` uses.
    func withString<T>(_ text: String, _ body: (Pointer) -> T) -> T {
        let string = text.withCString { createString($0) }!
        defer { releaseString(string) }
        return body(string)
    }

    func text(_ context: Pointer?, _ value: Pointer?) -> String? {
        guard let copy = copyString(context, value, nil) else { return nil }
        defer { releaseString(copy) }
        let size = maximumSize(copy)
        var buffer = [CChar](repeating: 0, count: size)
        _ = getUTF8(copy, &buffer, size)
        return String(cString: buffer)
    }
}

// MARK: - The script

enum ProxyScript {
    /// What a PAC script finds already defined, as Netscape's PAC functions
    /// (dnsResolve is native).
    static let helpers = #"""
    function isPlainHostName(host) { return host.indexOf(".") == -1; }
    function dnsDomainIs(host, domain) {
        return host.length >= domain.length && host.substring(host.length - domain.length) == domain;
    }
    function localHostOrDomainIs(host, hostdom) { return host == hostdom || hostdom.lastIndexOf(host + ".", 0) == 0; }
    function isResolvable(host) { return dnsResolve(host) != null; }
    function isInNet(ip, pattern, mask) {
        if (!/^\d+\.\d+\.\d+\.\d+$/.test(ip)) { ip = dnsResolve(ip); if (ip == null) return false; }
        function number(text) {
            var p = text.split(".");
            return ((+p[0] << 24) | (+p[1] << 16) | (+p[2] << 8) | (+p[3])) >>> 0;
        }
        var m = number(mask);
        return ((number(ip) & m) >>> 0) == ((number(pattern) & m) >>> 0);
    }
    function dnsDomainLevels(host) { return host.split(".").length - 1; }
    function shExpMatch(text, pattern) {
        var expression = "^" + pattern.replace(/[.+^${}()|\[\]\\]/g, "\\$&").replace(/\*/g, ".*").replace(/\?/g, ".") + "$";
        return new RegExp(expression).test(text);
    }
    function myIpAddress() { return "127.0.0.1"; }
    function pacArguments(list) {
        var a = Array.prototype.slice.call(list), gmt = false;
        if (a.length && a[a.length - 1] == "GMT") { gmt = true; a.pop(); }
        return { values: a, gmt: gmt, now: new Date() };
    }
    function weekdayRange() {
        var p = pacArguments(arguments), days = ["SUN", "MON", "TUE", "WED", "THU", "FRI", "SAT"];
        var today = p.gmt ? p.now.getUTCDay() : p.now.getDay();
        var first = days.indexOf(p.values[0]), last = p.values.length > 1 ? days.indexOf(p.values[1]) : first;
        if (first < 0 || last < 0) return false;
        return first <= last ? (today >= first && today <= last) : (today >= first || today <= last);
    }
    function timeRange() {
        var p = pacArguments(arguments), v = p.values, n = p.gmt ? [p.now.getUTCHours(), p.now.getUTCMinutes(), p.now.getUTCSeconds()]
                                                                  : [p.now.getHours(), p.now.getMinutes(), p.now.getSeconds()];
        var now = n[0] * 3600 + n[1] * 60 + n[2], first, last;
        function seconds(h, m, s) { return h * 3600 + (m || 0) * 60 + (s || 0); }
        if (v.length == 1) { first = seconds(v[0]); last = first + 3599; }
        else if (v.length == 2) { first = seconds(v[0]); last = seconds(v[1]) + 3599; }
        else if (v.length == 4) { first = seconds(v[0], v[1]); last = seconds(v[2], v[3]) + 59; }
        else if (v.length == 6) { first = seconds(v[0], v[1], v[2]); last = seconds(v[3], v[4], v[5]); }
        else return false;
        return first <= last ? (now >= first && now <= last) : (now >= first || now <= last);
    }
    function dateRange() {
        var p = pacArguments(arguments), v = p.values, now = p.now;
        var months = ["JAN", "FEB", "MAR", "APR", "MAY", "JUN", "JUL", "AUG", "SEP", "OCT", "NOV", "DEC"];
        var today = { y: p.gmt ? now.getUTCFullYear() : now.getFullYear(), m: p.gmt ? now.getUTCMonth() : now.getMonth(),
                      d: p.gmt ? now.getUTCDate() : now.getDate() };
        function part(list) {
            var o = {};
            list.forEach(function (x) {
                if (typeof x == "string") o.m = months.indexOf(x); else if (x > 31) o.y = x; else o.d = x;
            });
            return o;
        }
        var half = v.length > 1 ? v.length >> 1 : 1;
        var first = part(v.slice(0, half)), last = v.length > 1 ? part(v.slice(half)) : first;
        function key(o, from) {
            return (from.y != null ? o.y : 0) * 10000 + (from.m != null ? o.m : 0) * 100 + (from.d != null ? o.d : 0);
        }
        var f = key(first, first), l = key(last, first), t = key(today, first);
        return f <= l ? (t >= f && t <= l) : (t >= f || t <= l);
    }
    """#

    /// dnsResolve(host): the host's IPv4 address, or null.
    private static let resolve: JavaScript.Callback = { context, _, _, count, arguments, _ in
        guard let js = JavaScript.shared else { return nil }
        guard count > 0, let arguments, let host = js.text(context, arguments[0]) else { return js.makeNull(context) }
        var hints = addrinfo()
        hints.ai_family = AF_INET
        hints.ai_socktype = Int32(SOCK_STREAM.rawValue)
        var list: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, nil, &hints, &list) == 0, let list else { return js.makeNull(context) }
        defer { freeaddrinfo(list) }
        var address = sockaddr_in()
        memcpy(&address, list.pointee.ai_addr, MemoryLayout<sockaddr_in>.size)
        var buffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
        _ = inet_ntop(AF_INET, &address.sin_addr, &buffer, socklen_t(INET_ADDRSTRLEN))
        return js.withString(String(cString: buffer)) { js.makeString(context, $0) }
    }

    /// FindProxyForURL's string for the URL, or nil if the script doesn't
    /// define it, throws, or returns something that is not a string.
    static func evaluate(_ script: String, url: String, host: String) -> String? {
        guard let js = JavaScript.shared, let context = js.createContext(nil) else { return nil }
        defer { js.releaseContext(context) }
        let global = js.globalObject(context)
        js.withString("dnsResolve") { name in
            js.setProperty(context, global, name, js.makeFunction(context, name, resolve), 0, nil)
        }
        for source in [helpers, script] {
            var exception: JavaScript.Pointer?
            _ = js.withString(source) { js.evaluate(context, $0, nil, nil, 1, &exception) }
            if exception != nil { return nil }
        }
        let function: JavaScript.Pointer? = js.withString("FindProxyForURL") { js.getProperty(context, global, $0, nil) }
        guard let function = js.toObject(context, function, nil), js.isFunction(context, function) else { return nil }
        var exception: JavaScript.Pointer?
        let arguments: [JavaScript.Pointer?] = [url, host].map { text in js.withString(text) { js.makeString(context, $0) } }
        let result = arguments.withUnsafeBufferPointer {
            js.call(context, function, nil, 2, $0.baseAddress, &exception)
        }
        guard exception == nil, let result, js.isString(context, result) else { return nil }
        return js.text(context, result)
    }

    /// The proxies a result string lists, as dictionaries: entries are
    /// separated by semicolons, and each is DIRECT, PROXY host[:port]
    /// (HTTP) or SOCKS host[:port] (version 5). Others are left out, as
    /// Darwin leaves them out.
    static func proxies(_ result: String) -> NSMutableArray {
        var list: [NSObject] = []
        for entry in result.split(separator: ";", omittingEmptySubsequences: true) {
            var trimmed = Substring(entry)
            while let first = trimmed.first, first == " " || first == "\t" { trimmed.removeFirst() }
            while let last = trimmed.last, last == " " || last == "\t" { trimmed.removeLast() }
            let word = String(trimmed.prefix { $0 != " " && $0 != "\t" }).uppercased()
            let rest = trimmed.dropFirst(word.count + 1)
            switch word {
            case "DIRECT":
                list.append(NSMutableDictionary.of([(ProxyConstants.kCFProxyTypeKey, NSObject.string(ProxyConstants.kCFProxyTypeNone))]))
            case "PROXY", "SOCKS":
                guard let first = rest.first, first != " ", first != "\t" else { continue }
                let colon = rest.firstIndex(of: ":")
                let host = String(colon.map { rest[..<$0] } ?? rest)
                let port = colon.map { Int64(atoi(String(rest[rest.index(after: $0)...]))) } ?? 80
                var pairs: [(String, NSObject)] = [
                    (ProxyConstants.kCFProxyHostNameKey, NSObject.string(host)),
                    (ProxyConstants.kCFProxyPortNumberKey, NSNumber.make(int64: port)),
                ]
                if word == "SOCKS" {
                    pairs.append((ProxyConstants.kCFProxyTypeKey, NSObject.string(ProxyConstants.kCFProxyTypeSOCKS)))
                    pairs.append(("kCFStreamPropertySOCKSVersion", NSObject.string("kCFStreamSocketSOCKSVersion5")))
                } else {
                    pairs.append((ProxyConstants.kCFProxyTypeKey, NSObject.string(ProxyConstants.kCFProxyTypeHTTP)))
                }
                list.append(NSMutableDictionary.of(pairs))
            default: continue
            }
        }
        return NSMutableArray.of(list)
    }
}

// MARK: - Executions

/// One execution: what it is asked, and, when it has finished, what it
/// found, for the source's perform function to give the callback.
final class ProxyExecution: @unchecked Sendable {
    typealias Callback = @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> Void

    let target: String
    let host: String
    let callback: Callback
    let info: UnsafeMutableRawPointer?
    let retainInfo: (@convention(c) (UnsafeRawPointer?) -> UnsafeRawPointer?)?
    let releaseInfo: (@convention(c) (UnsafeRawPointer?) -> Void)?
    var script: String?
    var pacURL: URL?

    private let lock = Lock()
    private var result: (list: UnsafeMutableRawPointer?, error: UnsafeMutableRawPointer?)?
    private var delivered = false
    private var sourceGone = false
    var source: UnsafeMutableRawPointer?
    var loop: UnsafeMutableRawPointer?

    init(target: String, host: String, callback: @escaping Callback, context: UnsafeMutableRawPointer?) {
        self.target = target
        self.host = host
        self.callback = callback
        // CFStreamClientContext: version, info, retain, release, copyDescription.
        let words = context?.assumingMemoryBound(to: UInt.self)
        let info = words.flatMap { UnsafeMutableRawPointer(bitPattern: $0[1]) }
        retainInfo = words.flatMap { UnsafeRawPointer(bitPattern: $0[2]).map { unsafeBitCast($0, to: (@convention(c) (UnsafeRawPointer?) -> UnsafeRawPointer?).self) } }
        releaseInfo = words.flatMap { UnsafeRawPointer(bitPattern: $0[3]).map { unsafeBitCast($0, to: (@convention(c) (UnsafeRawPointer?) -> Void).self) } }
        if let info, let retainInfo {
            self.info = UnsafeMutableRawPointer(mutating: retainInfo(UnsafeRawPointer(info)))
        } else {
            self.info = info
        }
    }

    /// The script's result, or the failure. The result is retained objects.
    func finish(script: String?) {
        let found = script.flatMap { ProxyScript.evaluate($0, url: target, host: host) }
        let result: (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?)
        if let found {
            result = (ObjCRuntime.retain(ProxyScript.proxies(found).objcObject), nil)
        } else {
            result = (nil, ObjCRuntime.retain(ProxyExecution.error(code: 308).objcObject))
        }
        finish(list: result.0, error: result.1)
    }

    /// The URL a script is asked about: Darwin leaves out its path and query.
    static func stripped(_ url: URL) -> String {
        guard let scheme = url.scheme, let host = url.host() else { return url.absoluteString }
        return "\(scheme)://\(host)\(url.port.map { ":\($0)" } ?? "")/"
    }

    static func error(code: Int) -> NSError {
        NSError.make(domain: NetworkErrorDomains.kCFErrorDomainCFNetwork, code: code, userInfo: nil)
    }

    func finish(list: UnsafeMutableRawPointer?, error: UnsafeMutableRawPointer?) {
        lock.withLock { result = (list, error) }
        guard let calls = RunLoopSourceCalls.shared else { return }
        let gone = lock.withLock { sourceGone }
        if !gone, let source {
            calls.signal(source)
            calls.wakeUp(loop)
        }
    }

    /// Gives the callback the result, once; the source's perform.
    func deliver() {
        let found: (list: UnsafeMutableRawPointer?, error: UnsafeMutableRawPointer?)? = lock.withLock {
            guard !delivered, let result else { return nil }
            delivered = true
            return result
        }
        guard let found else { return }
        callback(info, found.list, found.error)
        ObjCRuntime.release(found.list)
        ObjCRuntime.release(found.error)
    }

    /// The source is gone: nothing more to signal, and the client's info
    /// goes with it.
    func sourceReleased() {
        lock.withLock { sourceGone = true }
        if let info, let releaseInfo { releaseInfo(UnsafeRawPointer(info)) }
    }
}

/// CoreFoundation's run loop source functions.
final class RunLoopSourceCalls: @unchecked Sendable {
    typealias Create = @convention(c) (UnsafeRawPointer?, Int, UnsafeRawPointer?) -> UnsafeMutableRawPointer?
    let create: Create
    let signal: @convention(c) (UnsafeMutableRawPointer?) -> Void
    let wakeUp: @convention(c) (UnsafeMutableRawPointer?) -> Void
    let currentLoop: @convention(c) () -> UnsafeMutableRawPointer?

    static let shared: RunLoopSourceCalls? = {
        guard let lookup = providerSymbolLookup else { return nil }
        let library = "/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation"
        func symbol(_ name: String) -> UnsafeMutableRawPointer? {
            library.withCString { library in name.withCString { lookup(library, $0) } }
        }
        guard let create = symbol("_CFRunLoopSourceCreate"), let signal = symbol("_CFRunLoopSourceSignal"),
              let wake = symbol("_CFRunLoopWakeUp"), let current = symbol("_CFRunLoopGetCurrent") else { return nil }
        return RunLoopSourceCalls(create: unsafeBitCast(create, to: Create.self),
                                  signal: unsafeBitCast(signal, to: (@convention(c) (UnsafeMutableRawPointer?) -> Void).self),
                                  wakeUp: unsafeBitCast(wake, to: (@convention(c) (UnsafeMutableRawPointer?) -> Void).self),
                                  currentLoop: unsafeBitCast(current, to: (@convention(c) () -> UnsafeMutableRawPointer?).self))
    }()

    private init(create: Create, signal: @escaping @convention(c) (UnsafeMutableRawPointer?) -> Void,
                 wakeUp: @escaping @convention(c) (UnsafeMutableRawPointer?) -> Void,
                 currentLoop: @escaping @convention(c) () -> UnsafeMutableRawPointer?) {
        self.create = create
        self.signal = signal
        self.wakeUp = wakeUp
        self.currentLoop = currentLoop
    }
}

enum ProxyExecutions {
    /// A version 0 source whose context holds the execution, which the
    /// source owns a reference to until it is released. +1.
    static func source(for execution: ProxyExecution) -> UnsafeMutableRawPointer? {
        guard let calls = RunLoopSourceCalls.shared else { return nil }
        let owner = Unmanaged.passRetained(execution).toOpaque()
        // CFRunLoopSourceContext: version, info, retain, release,
        // copyDescription, equal, hash, schedule, cancel, perform.
        var words = [UInt](repeating: 0, count: 10)
        words[1] = UInt(bitPattern: owner)
        let release: @convention(c) (UnsafeRawPointer?) -> Void = { info in
            guard let info else { return }
            let execution = Unmanaged<ProxyExecution>.fromOpaque(info)
            execution.takeUnretainedValue().sourceReleased()
            execution.release()
        }
        let perform: @convention(c) (UnsafeMutableRawPointer?) -> Void = { info in
            guard let info else { return }
            Unmanaged<ProxyExecution>.fromOpaque(info).takeUnretainedValue().deliver()
        }
        words[3] = UInt(bitPattern: unsafeBitCast(release, to: UnsafeRawPointer.self))
        words[9] = UInt(bitPattern: unsafeBitCast(perform, to: UnsafeRawPointer.self))
        let source = words.withUnsafeBufferPointer { calls.create(nil, 0, UnsafeRawPointer($0.baseAddress)) }
        execution.source = source
        execution.loop = calls.currentLoop()
        return source
    }

    /// Loads the script from the PAC URL on a worker thread, so the run loop
    /// isn't held, and runs it there.
    static func fetch(_ execution: ProxyExecution) {
        let owner = Unmanaged.passRetained(execution).toOpaque()
        var thread = pthread_t()
        let started = pthread_create(&thread, nil, { argument in
            let execution = Unmanaged<ProxyExecution>.fromOpaque(argument!).takeRetainedValue()
            guard let url = execution.pacURL, let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme) else {
                // Darwin loads a PAC script from http and https alone.
                execution.finish(list: nil, error: ObjCRuntime.retain(ProxyExecution.error(code: -1002).objcObject))
                return nil
            }
            let request = Requests.object(Request(url: url))
            let data = NSURLConnection.sendSynchronous(request, returningResponse: nil, error: nil)
            var script: String?
            if let data, let bytes = data.bytes() {
                script = String(decoding: UnsafeRawBufferPointer(start: bytes, count: Int(data.length())), as: UTF8.self)
            }
            execution.finish(script: script)
            return nil
        }, owner)
        if started == 0 {
            pthread_detach(thread)
        } else {
            Unmanaged<ProxyExecution>.fromOpaque(owner).release()
            execution.finish(list: nil, error: ObjCRuntime.retain(ProxyExecution.error(code: 308).objcObject))
        }
    }
}

/// CFRunLoopSourceRef CFNetworkExecuteProxyAutoConfigurationScript(CFStringRef
/// script, CFURLRef targetURL, callback, CFStreamClientContext *): the
/// callback gets the proxies, or an error (kCFErrorDomainCFNetwork 308 if
/// the script can't be run or gives no answer), when the source runs.
@c(_CFNetworkExecuteProxyAutoConfigurationScript)
public func CFNetworkExecuteProxyAutoConfigurationScript(_ script: UnsafeMutableRawPointer?, _ target: UnsafeMutableRawPointer?,
                                                         _ callback: (@convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> Void)?, _ context: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    guard let script, let target, let callback, let url = NSURL(target).url else { return nil }
    let execution = ProxyExecution(target: ProxyExecution.stripped(url), host: url.host() ?? "", callback: callback, context: context)
    guard let source = ProxyExecutions.source(for: execution) else { return nil }
    execution.finish(script: NSObject(script).stringValue)
    return source
}

/// CFRunLoopSourceRef CFNetworkExecuteProxyAutoConfigurationURL(CFURLRef
/// proxyAutoConfigURL, CFURLRef targetURL, callback, CFStreamClientContext *):
/// as the script's, for the script at an http or https URL; any other
/// scheme gives kCFErrorDomainCFNetwork -1002.
@c(_CFNetworkExecuteProxyAutoConfigurationURL)
public func CFNetworkExecuteProxyAutoConfigurationURL(_ pac: UnsafeMutableRawPointer?, _ target: UnsafeMutableRawPointer?,
                                                      _ callback: (@convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> Void)?, _ context: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    guard let pac, let target, let callback, let url = NSURL(target).url else { return nil }
    let execution = ProxyExecution(target: ProxyExecution.stripped(url), host: url.host() ?? "", callback: callback, context: context)
    execution.pacURL = NSURL(pac).url
    guard let source = ProxyExecutions.source(for: execution) else { return nil }
    ProxyExecutions.fetch(execution)
    return source
}

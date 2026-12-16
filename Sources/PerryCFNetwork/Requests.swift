import FoundationEssentials
import PerryObjCInterop
import PerryURLLoading

// NSURLRequest and NSMutableURLRequest hold a PerryURLLoading request: a
// corelibs URLRequest.

enum Requests {
    static let states = StateTable<Request>()

    /// Body streams set and not yet read, by request object, retained.
    nonisolated(unsafe) static var bodyStreams: [UnsafeMutableRawPointer: UnsafeMutableRawPointer] = [:]

    static func request(_ object: UnsafeMutableRawPointer) -> Request {
        if let request = states.get(object) {
            if let stream = bodyStreams.removeValue(forKey: object) { read(stream, into: request) }
            return request
        }
        let request = Request(url: nil)
        states.set(object, request)
        return request
    }

    /// The request's body from a stream, read as the request goes out, on
    /// the session's thread: a bound pair's output is written by the caller
    /// after it makes the task, so reading it first, on the caller's
    /// thread, waited forever (Unity's web requests). Takes the stream's
    /// reference, let go when the body has been read.
    static func read(_ stream: UnsafeMutableRawPointer, into request: Request) {
        typealias Send = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer?) -> Void
        typealias Read = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer?, UnsafeMutablePointer<UInt8>, Int) -> Int
        let address = UInt(bitPattern: stream)
        request.setBodyReader(open: {
            let stream = UnsafeMutableRawPointer(bitPattern: address)!
            unsafeBitCast(ObjCRuntime.msgSend, to: Send.self)(stream, ObjCRuntime.selector("open"))
        }, read: { buffer, length in
            let stream = UnsafeMutableRawPointer(bitPattern: address)!
            return unsafeBitCast(ObjCRuntime.msgSend, to: Read.self)(stream, ObjCRuntime.selector("read:maxLength:"), buffer, length)
        }, finish: {
            let stream = UnsafeMutableRawPointer(bitPattern: address)!
            unsafeBitCast(ObjCRuntime.msgSend, to: Send.self)(stream, ObjCRuntime.selector("close"))
            ObjCRuntime.release(stream)
        })
    }

    /// A new request object of `cls` (+0) holding `request`.
    static func make(_ request: Request, cls: ObjCClass) -> NSObject {
        let object = cls.autoreleasedInstance()
        states.set(object.objcObject, request)
        return object
    }

    static func object(_ request: Request, mutable: Bool = false) -> NSObject {
        make(request, cls: mutable ? NSMutableURLRequest.objCClass : NSURLRequest.objCClass)
    }
}

/// Loading hints corelibs has no use for, kept by request object to be
/// read back (not in the request's properties, which would tag what goes
/// to the server). Copies of the object keep them.
final class RequestHintSet {
    var flags: [String: Bool] = [:]
    var cookiePartition: String?

    func copy() -> RequestHintSet {
        let copy = RequestHintSet()
        copy.flags = flags
        copy.cookiePartition = cookiePartition
        return copy
    }
}

enum RequestHints {
    static let states = StateTable<RequestHintSet>()

    static func hints(_ object: UnsafeMutableRawPointer) -> RequestHintSet {
        if let hints = states.get(object) { return hints }
        let hints = RequestHintSet()
        states.set(object, hints)
        return hints
    }

    /// The hint's value, else Darwin's default.
    static func flag(_ object: UnsafeMutableRawPointer, _ name: String, default value: Bool) -> Bool {
        states.get(object)?.flags[name] ?? value
    }

    static func setFlag(_ object: UnsafeMutableRawPointer, _ name: String, _ value: Bool) { hints(object).flags[name] = value }

    /// A copy's hints are the original's.
    static func copy(from source: UnsafeMutableRawPointer, to target: NSObject) {
        if let hints = states.get(source) { states.set(target.objcObject, hints.copy()) }
    }
}

/// NSURLRequest.
@ObjCClass("NSURLRequest")
open class NSURLRequest: NSObject {
    nonisolated(unsafe) private static var defaultTimeout = 60.0

    @ObjCClassMethod("setDefaultTimeoutInterval:")
    static func setDefaultTimeoutInterval(_ interval: Double) { defaultTimeout = interval }

    @ObjCClassMethod("defaultTimeoutInterval")
    static func defaultTimeoutInterval() -> Double { defaultTimeout }

    var request: Request { Requests.request(objcObject) }

    @ObjCMethod("dealloc")
    func dealloc() {
        Requests.states.remove(objcObject)
        RequestHints.states.remove(objcObject)
        if let stream = Requests.bodyStreams.removeValue(forKey: objcObject) { ObjCRuntime.release(stream) }
        ObjCRuntime.superDealloc(objcObject, definedOn: NSURLRequest.objCClass.pointer)
    }

    @ObjCClassMethod("requestWithURL:")
    static func make(_ cls: ObjCClass, url: NSURL?) -> NSObject { Requests.make(Request(url: url?.url, timeout: NSURLRequest.defaultTimeout), cls: cls) }

    @ObjCClassMethod("requestWithURL:cachePolicy:timeoutInterval:")
    static func make(_ cls: ObjCClass, url: NSURL?, cachePolicy: UInt, timeoutInterval: Double) -> NSObject {
        Requests.make(Request(url: url?.url, cachePolicy: Int(cachePolicy), timeout: timeoutInterval), cls: cls)
    }

    @ObjCMethod("init")
    func initialize() -> Self {
        _ = request
        return self
    }

    @ObjCMethod("_initWithCFURLRequest:")
    func initialize(cfRequest source: NSObject?) -> Self? {
        guard let source, let state = Requests.states.get(source.objcObject) else { return nil }
        if source.objcObject == objcObject { return self }
        Requests.states.set(objcObject, state.copy())
        RequestHints.copy(from: source.objcObject, to: self)
        if let stream = Requests.bodyStreams[source.objcObject] {
            Requests.bodyStreams[objcObject] = ObjCRuntime.retain(stream)
        }
        return self
    }

    @ObjCMethod("initWithURL:")
    func initialize(url: NSURL?) -> Self {
        Requests.states.set(objcObject, Request(url: url?.url, timeout: NSURLRequest.defaultTimeout))
        return self
    }

    @ObjCMethod("initWithURL:cachePolicy:timeoutInterval:")
    func initialize(url: NSURL?, cachePolicy: UInt, timeoutInterval: Double) -> Self {
        Requests.states.set(objcObject, Request(url: url?.url, cachePolicy: Int(cachePolicy), timeout: timeoutInterval))
        return self
    }

    @ObjCMethod("URL") func url() -> NSURL? { request.url.flatMap(NSURL.of) }
    @ObjCMethod("HTTPMethod") func httpMethod() -> String { request.method }

    @ObjCMethod("allHTTPHeaderFields")
    func allHTTPHeaderFields() -> NSDictionary? {
        request.headers.map { headers in
            NSMutableDictionary.of(headers.sorted { $0.key < $1.key }.map { ($0.key, NSObject.string($0.value)) })
        }
    }

    @ObjCMethod("valueForHTTPHeaderField:") func value(forHTTPHeaderField name: String) -> String? { request.header(name) }
    @ObjCMethod("HTTPBody") func httpBody() -> NSData? { request.body.map(NSData.of) }
    @ObjCMethod("HTTPBodyStream") func httpBodyStream() -> NSObject? { Requests.bodyStreams[objcObject].map { NSObject($0) } }
    @ObjCMethod("timeoutInterval") func timeoutInterval() -> Double { request.timeout }
    @ObjCMethod("cachePolicy") func cachePolicy() -> UInt { UInt(request.cachePolicy) }
    @ObjCMethod("HTTPShouldHandleCookies") func httpShouldHandleCookies() -> Bool { request.handlesCookies }
    @ObjCMethod("HTTPShouldUsePipelining") func httpShouldUsePipelining() -> Bool { request.usesPipelining }
    @ObjCMethod("mainDocumentURL") func mainDocumentURL() -> NSURL? { request.mainDocumentURL.flatMap(NSURL.of) }
    @ObjCMethod("allowsCellularAccess") func allowsCellularAccess() -> Bool { request.allowsCellularAccess }
    @ObjCMethod("networkServiceType") func networkServiceType() -> UInt { UInt(request.networkServiceType) }

    // Hints about the network that the loader has no use for (there is no
    // expensive, constrained or ultra-constrained network, HTTP/3, DNSSEC,
    // persistent DNS or cookie partition here): kept and read back.
    @ObjCMethod("allowsExpensiveNetworkAccess")
    func allowsExpensiveNetworkAccess() -> Bool { RequestHints.flag(objcObject, "allowsExpensiveNetworkAccess", default: true) }
    @ObjCMethod("allowsConstrainedNetworkAccess")
    func allowsConstrainedNetworkAccess() -> Bool { RequestHints.flag(objcObject, "allowsConstrainedNetworkAccess", default: true) }
    @ObjCMethod("allowsUltraConstrainedNetworkAccess")
    func allowsUltraConstrainedNetworkAccess() -> Bool { RequestHints.flag(objcObject, "allowsUltraConstrainedNetworkAccess", default: false) }
    @ObjCMethod("assumesHTTP3Capable") func assumesHTTP3Capable() -> Bool { RequestHints.flag(objcObject, "assumesHTTP3Capable", default: false) }
    @ObjCMethod("requiresDNSSECValidation")
    func requiresDNSSECValidation() -> Bool { RequestHints.flag(objcObject, "requiresDNSSECValidation", default: false) }
    @ObjCMethod("allowsPersistentDNS") func allowsPersistentDNS() -> Bool { RequestHints.flag(objcObject, "allowsPersistentDNS", default: false) }
    @ObjCMethod("cookiePartitionIdentifier") func cookiePartitionIdentifier() -> String? { RequestHints.states.get(objcObject)?.cookiePartition }
    /// Who a request is made for, the developer (0) or the user (1): only
    /// privacy reports read it, and there are none, so it isn't kept.
    @ObjCMethod("attribution") func attribution() -> UInt { 0 }

    /// A copy is of the request's own class, as CFNetwork's is: a mutable
    /// request's copy is mutable, which Swift's URLRequest relies on.
    @ObjCMethod("copyWithZone:")
    func copy(zone: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer {
        let copy = Requests.object(request.copy(), mutable: isKind(of: NSMutableURLRequest.objCClass))
        RequestHints.copy(from: objcObject, to: copy)
        return ObjCRuntime.retain(copy.objcObject)!
    }

    // MARK: NSSecureCoding

    @ObjCClassMethod("supportsSecureCoding") static func supportsSecureCoding() -> Bool { true }

    /// The URL, method, headers, body and loading settings, by name.
    @ObjCMethod("encodeWithCoder:")
    func encode(with coder: NSObject) {
        coder.sendEncode(url(), forKey: "URL")
        coder.sendEncode(NSObject.string(request.method), forKey: "HTTPMethod")
        coder.sendEncode(allHTTPHeaderFields(), forKey: "allHTTPHeaderFields")
        coder.sendEncode(httpBody(), forKey: "HTTPBody")
        coder.sendEncode(double: request.timeout, forKey: "timeoutInterval")
        coder.sendEncode(integer: request.cachePolicy, forKey: "cachePolicy")
        coder.sendEncode(bool: request.handlesCookies, forKey: "HTTPShouldHandleCookies")
        coder.sendEncode(bool: request.allowsCellularAccess, forKey: "allowsCellularAccess")
    }

    @ObjCMethod("initWithCoder:")
    func initialize(coder: NSObject) -> Self {
        let decoded = Request(url: coder.sendDecodeObject(forKey: "URL")?.as(NSURL.self)?.url)
        if let method = coder.sendDecodeObject(forKey: "HTTPMethod") { decoded.method = method.stringValue }
        decoded.headers = coder.sendDecodeObject(forKey: "allHTTPHeaderFields")?.as(NSDictionary.self)?.strings
        decoded.body = coder.sendDecodeObject(forKey: "HTTPBody")?.as(NSData.self)?.data
        if coder.sendContainsValue(forKey: "timeoutInterval") { decoded.timeout = coder.sendDecodeDouble(forKey: "timeoutInterval") }
        decoded.cachePolicy = coder.sendDecodeInteger(forKey: "cachePolicy")
        if coder.sendContainsValue(forKey: "HTTPShouldHandleCookies") {
            decoded.handlesCookies = coder.sendDecodeBool(forKey: "HTTPShouldHandleCookies")
        }
        if coder.sendContainsValue(forKey: "allowsCellularAccess") {
            decoded.allowsCellularAccess = coder.sendDecodeBool(forKey: "allowsCellularAccess")
        }
        Requests.states.set(objcObject, decoded)
        return self
    }

    @ObjCMethod("mutableCopyWithZone:")
    func mutableCopy(zone: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer {
        let copy = Requests.object(request.copy(), mutable: true)
        RequestHints.copy(from: objcObject, to: copy)
        return ObjCRuntime.retain(copy.objcObject)!
    }

    @ObjCMethod("isEqual:")
    func isEqual(_ other: NSObject?) -> Bool {
        guard let other, let request = Requests.states.get(other.objcObject) else { return false }
        return request.isEqual(to: self.request)
    }

    @ObjCMethod("hash") func hash() -> UInt { UInt(bitPattern: request.hash) }

    @ObjCMethod("description")
    func description() -> String {
        let name = isKind(of: NSMutableURLRequest.objCClass) ? "NSMutableURLRequest" : "NSURLRequest"
        return "<\(name): \(objcObject)> { URL: \(request.url?.absoluteString ?? "(null)") }"
    }
}

/// NSMutableURLRequest.
@ObjCClass("NSMutableURLRequest")
open class NSMutableURLRequest: NSURLRequest {
    @ObjCMethod("setURL:") func setURL(_ url: NSURL?) { request.url = url?.url }
    @ObjCMethod("setHTTPMethod:") func setHTTPMethod(_ method: String?) { request.method = method ?? "GET" }
    @ObjCMethod("setAttribution:") func setAttribution(_ attribution: UInt) {}

    @ObjCMethod("setAllHTTPHeaderFields:")
    func setAllHTTPHeaderFields(_ fields: NSDictionary?) { request.headers = fields?.strings }

    @ObjCMethod("setValue:forHTTPHeaderField:")
    func setValue(_ value: String?, forHTTPHeaderField name: String) { request.setHeader(value, for: name) }

    @ObjCMethod("addValue:forHTTPHeaderField:")
    func addValue(_ value: String, forHTTPHeaderField name: String) { request.addHeader(value, for: name) }

    @ObjCMethod("setHTTPBody:") func setHTTPBody(_ body: NSData?) {
        if let stream = Requests.bodyStreams.removeValue(forKey: objcObject) { ObjCRuntime.release(stream) }
        request.body = body?.data
    }

    /// The body, read from the stream when the request is next used.
    @ObjCMethod("setHTTPBodyStream:") func setHTTPBodyStream(_ stream: NSObject?) {
        let request = request
        if let old = Requests.bodyStreams.removeValue(forKey: objcObject) { ObjCRuntime.release(old) }
        request.body = nil
        if let stream { Requests.bodyStreams[objcObject] = ObjCRuntime.retain(stream.objcObject) }
    }
    @ObjCMethod("setTimeoutInterval:") func setTimeoutInterval(_ timeout: Double) { request.timeout = timeout }
    @ObjCMethod("setCachePolicy:") func setCachePolicy(_ policy: UInt) { request.cachePolicy = Int(policy) }
    @ObjCMethod("setHTTPShouldHandleCookies:") func setHTTPShouldHandleCookies(_ value: Bool) { request.handlesCookies = value }
    @ObjCMethod("setHTTPShouldUsePipelining:") func setHTTPShouldUsePipelining(_ value: Bool) { request.usesPipelining = value }
    @ObjCMethod("setMainDocumentURL:") func setMainDocumentURL(_ url: NSURL?) { request.mainDocumentURL = url?.url }
    @ObjCMethod("setAllowsCellularAccess:") func setAllowsCellularAccess(_ value: Bool) { request.allowsCellularAccess = value }
    @ObjCMethod("setNetworkServiceType:") func setNetworkServiceType(_ value: UInt) { request.networkServiceType = Int(value) }

    /// Hints about the network that the loader has no use for, kept.
    @ObjCMethod("setAllowsExpensiveNetworkAccess:")
    func setAllowsExpensiveNetworkAccess(_ value: Bool) { RequestHints.setFlag(objcObject, "allowsExpensiveNetworkAccess", value) }
    @ObjCMethod("setAllowsConstrainedNetworkAccess:")
    func setAllowsConstrainedNetworkAccess(_ value: Bool) { RequestHints.setFlag(objcObject, "allowsConstrainedNetworkAccess", value) }
    @ObjCMethod("setAllowsUltraConstrainedNetworkAccess:")
    func setAllowsUltraConstrainedNetworkAccess(_ value: Bool) {
        RequestHints.setFlag(objcObject, "allowsUltraConstrainedNetworkAccess", value)
    }
    @ObjCMethod("setAssumesHTTP3Capable:")
    func setAssumesHTTP3Capable(_ value: Bool) { RequestHints.setFlag(objcObject, "assumesHTTP3Capable", value) }
    @ObjCMethod("setRequiresDNSSECValidation:")
    func setRequiresDNSSECValidation(_ value: Bool) { RequestHints.setFlag(objcObject, "requiresDNSSECValidation", value) }
    @ObjCMethod("setAllowsPersistentDNS:")
    func setAllowsPersistentDNS(_ value: Bool) { RequestHints.setFlag(objcObject, "allowsPersistentDNS", value) }
    @ObjCMethod("setCookiePartitionIdentifier:")
    func setCookiePartitionIdentifier(_ value: String?) { RequestHints.hints(objcObject).cookiePartition = value }
}

/// NSCoder's keyed messages.
extension NSObject {
    @ObjCMethod("encodeObject:forKey:") func sendEncode(_ object: NSObject?, forKey key: String)
    @ObjCMethod("encodeDouble:forKey:") func sendEncode(double value: Double, forKey key: String)
    @ObjCMethod("encodeInteger:forKey:") func sendEncode(integer value: Int, forKey key: String)
    @ObjCMethod("encodeBool:forKey:") func sendEncode(bool value: Bool, forKey key: String)
    @ObjCMethod("decodeObjectForKey:") func sendDecodeObject(forKey key: String) -> NSObject?
    @ObjCMethod("decodeDoubleForKey:") func sendDecodeDouble(forKey key: String) -> Double
    @ObjCMethod("decodeIntegerForKey:") func sendDecodeInteger(forKey key: String) -> Int
    @ObjCMethod("decodeBoolForKey:") func sendDecodeBool(forKey key: String) -> Bool
    @ObjCMethod("containsValueForKey:") func sendContainsValue(forKey key: String) -> Bool
}

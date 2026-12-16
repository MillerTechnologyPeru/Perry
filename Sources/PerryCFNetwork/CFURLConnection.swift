import HTTPTypes
import PerryObjCInterop
import PerryURLLoading

// Leopard's C interface uses the same requests and delivery machinery as
// NSURLConnection. The client record belongs to the caller and can be on
// its stack, so copy its callbacks and retain its context at creation.
@c(_CFURLRequestCreateMutableHTTPRequest)
public func CFURLRequestCreateMutableHTTPRequest(_ allocator: UnsafeRawPointer?, _ message: UnsafeMutableRawPointer?,
                                                 _ body: UnsafeMutableRawPointer?, _ policy: Int32,
                                                 _ timeout: Double, _ mainDocument: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    guard let message = HTTPMessages.message(message), let request = HTTPStreams.request(message) else { return nil }
    request.cachePolicy = Int(policy)
    request.timeout = timeout
    return ObjCRuntime.retain(Requests.object(request, mutable: true).objcObject)
}

@c(_CFURLRequestSetHTTPHeaderFieldValue)
public func CFURLRequestSetHTTPHeaderFieldValue(_ request: UnsafeMutableRawPointer?, _ field: UnsafeMutableRawPointer?,
                                                _ value: UnsafeMutableRawPointer?) {
    guard let request, let name = HTTPMessages.string(field) else { return }
    Requests.states.get(request)?.setHeader(HTTPMessages.string(value), for: name)
}

@c(_CFURLRequestSetMultipleHTTPHeaderFields)
public func CFURLRequestSetMultipleHTTPHeaderFields(_ request: UnsafeMutableRawPointer?, _ fields: UnsafeMutableRawPointer?) {
    guard let request, let state = Requests.states.get(request),
          let fields, let headers = NSObject(fields).as(NSDictionary.self) else { return }
    for (name, value) in headers.strings { state.setHeader(value, for: name) }
}

@c(_CFURLRequestSetHTTPRequestBody)
public func CFURLRequestSetHTTPRequestBody(_ request: UnsafeMutableRawPointer?, _ body: UnsafeMutableRawPointer?) {
    guard let request, let mutable = NSObject(request).as(NSMutableURLRequest.self) else { return }
    let data = body.flatMap { NSObject($0).as(NSData.self) }
    guard body == nil || data != nil else { return }
    mutable.setHTTPBody(data)
}

@c(_CFURLRequestSetShouldHandleHTTPCookies)
public func CFURLRequestSetShouldHandleHTTPCookies(_ request: UnsafeMutableRawPointer?, _ enabled: Bool) {
    guard let request else { return }
    Requests.states.get(request)?.handlesCookies = enabled
}

@c(_CFURLResponseGetHTTPResponse)
public func CFURLResponseGetHTTPResponse(_ object: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    guard let object, let response = Responses.response(object), response.statusCode > 0 else { return nil }
    var fields = HTTPFields()
    for (name, value) in response.headers {
        if let name = HTTPField.Name(name) { fields.append(HTTPField(name: name, value: value)) }
    }
    let status = HTTPResponse.Status(code: response.statusCode)
    let message = HTTPMessage(isRequest: false, head: .response(HTTPResponse(status: status, headerFields: fields)), version: "HTTP/1.1")
    return ObjCRuntime.autorelease(HTTPMessages.make(message))
}

private final class ConnectionClient {
    typealias Object = UnsafeMutableRawPointer?
    typealias Notify = @convention(c) (Object, Object, Object) -> Void
    let info: Object
    let release: (@convention(c) (Object) -> Void)?
    let response: Notify?
    let data: (@convention(c) (Object, Object, Int, Object) -> Void)?
    let finish: (@convention(c) (Object, Object) -> Void)?
    let fail: Notify?

    init(_ client: UnsafePointer<Object>) {
        let retain = unsafeBitCast(client[2], to: (@convention(c) (Object) -> Object)?.self)
        info = retain.map { $0(client[1]) } ?? client[1]
        release = unsafeBitCast(client[3], to: (@convention(c) (Object) -> Void)?.self)
        response = unsafeBitCast(client[6], to: Notify?.self)
        data = unsafeBitCast(client[7], to: (@convention(c) (Object, Object, Int, Object) -> Void)?.self)
        finish = unsafeBitCast(client[9], to: (@convention(c) (Object, Object) -> Void)?.self)
        fail = unsafeBitCast(client[10], to: Notify?.self)
    }

    deinit { release?(info) }
}

@ObjCClass("_PerryCFURLConnectionDelegate")
final class CFConnectionDelegate: NSObject {
    fileprivate static let clients = StateTable<ConnectionClient>()
    private var client: ConnectionClient? { Self.clients.get(objcObject) }

    @ObjCMethod("dealloc")
    func dealloc() {
        Self.clients.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: CFConnectionDelegate.objCClass.pointer)
    }

    @ObjCMethod("connection:didReceiveResponse:")
    func receive(_ connection: NSObject, response: NSObject) {
        guard let client else { return }
        client.response?(connection.objcObject, response.objcObject, client.info)
    }

    @ObjCMethod("connection:didReceiveData:")
    func receive(_ connection: NSObject, data: NSData) {
        guard let client else { return }
        client.data?(connection.objcObject, data.objcObject, Int(data.length()), client.info)
    }

    @ObjCMethod("connectionDidFinishLoading:")
    func finish(_ connection: NSObject) {
        guard let client else { return }
        client.finish?(connection.objcObject, client.info)
    }

    @ObjCMethod("connection:didFailWithError:")
    func fail(_ connection: NSObject, error: NSObject?) {
        guard let client else { return }
        client.fail?(connection.objcObject, error?.objcObject, client.info)
    }
}

@c(_CFURLConnectionCreate)
public func CFURLConnectionCreate(_ allocator: UnsafeRawPointer?, _ request: UnsafeMutableRawPointer?,
                                  _ client: UnsafePointer<UnsafeMutableRawPointer?>?) -> UnsafeMutableRawPointer? {
    guard let request, let load = Requests.states.get(request) else { return nil }
    let connection = NSURLConnection.objCClass.autoreleasedInstance()
    let delegate = CFConnectionDelegate.objCClass.autoreleasedInstance()
    if let client {
        guard client[0] == UnsafeMutableRawPointer(bitPattern: 1) else { return nil }
        CFConnectionDelegate.clients.set(delegate.objcObject, ConnectionClient(client))
    }
    Connections.states.set(connection.objcObject, ConnectionState(
        request: load.copy(), delegate: delegate, delivery: Connections.currentDelivery()))
    return ObjCRuntime.retain(connection.objcObject)
}

@c(_CFURLConnectionScheduleWithRunLoop)
public func CFURLConnectionScheduleWithRunLoop(_ connection: UnsafeMutableRawPointer?, _ loop: UnsafeRawPointer?, _ mode: UnsafeRawPointer?) {
    guard let connection, let state = Connections.states.get(connection) else { return }
    state.lock.withLock { state.delivery = Connections.currentDelivery() }
}

@c(_CFURLConnectionStart)
public func CFURLConnectionStart(_ connection: UnsafeMutableRawPointer?) {
    if let connection { Connections.start(connection) }
}

@c(_CFURLConnectionCancel)
public func CFURLConnectionCancel(_ connection: UnsafeMutableRawPointer?) {
    if let connection { NSObject(connection).as(NSURLConnection.self)?.cancel() }
}

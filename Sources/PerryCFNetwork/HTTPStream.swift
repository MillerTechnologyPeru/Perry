import FoundationEssentials
import Glibc
import HTTPTypes
import PerryObjCInterop
import PerryURLLoading

// HTTP read streams (CFReadStreamCreateForHTTPRequest and
// CFReadStreamCreateForStreamedHTTPRequest): a stream of callbacks, as
// CoreFoundation's CFReadStreamCreate makes them, over a session's data
// task. Opening starts the task. The stream opens once the response head
// is in, which kCFStreamPropertyHTTPResponseHeader then gives as a
// CFHTTPMessage; the body is read as it arrives, and a failed load is the
// stream's error.

/// What a stream asked of the network and what came back. The stream
/// owns it (the info of its callbacks); the session's events hold it too.
final class HTTPStreamState: @unchecked Sendable {
    let lock = Lock()
    let request: Request
    var shouldRedirect = true
    var response: HTTPMessage?
    var finalURL: URL?
    var buffer = Data()
    var finished = false
    /// The NSError a failed load made, retained.
    var failure: UnsafeMutableRawPointer?
    var session: Session?
    var task: Task?
    var started = false
    /// The stream, not retained: it owns this, and clears it as it goes.
    var stream: UnsafeMutableRawPointer?

    init(request: Request) { self.request = request }

    deinit {
        if let failure { ObjCRuntime.release(failure) }
    }

    /// Sends the request, the first time.
    func start() {
        let begin = lock.withLock { () -> Bool in
            defer { started = true }
            return !started
        }
        guard begin else { return }
        let session = Session(configuration: .makeDefault(), events: HTTPStreamEvents(state: self))
        let task = session.dataTask(request)
        lock.withLock {
            self.session = session
            self.task = task
        }
        task.resume()
    }

    /// Stops loading, and lets go of the session.
    func stop() {
        let (session, task) = lock.withLock { () -> (Session?, Task?) in
            defer {
                self.session = nil
                self.task = nil
                stream = nil
            }
            return (self.session, self.task)
        }
        task?.cancel()
        session?.invalidateAndCancel()
    }

    /// Tells the stream's client of `event`, if the stream is still there.
    func signal(_ event: UInt, error: UnsafeMutableRawPointer? = nil) {
        guard let signalEvent = HTTPStreams.signalEvent else { return }
        let stream = lock.withLock { stream.flatMap { ObjCRuntime.retain($0) } }
        guard let stream else { return }
        signalEvent(stream, event, error.map { UnsafeRawPointer($0) })
        ObjCRuntime.release(stream)
    }

    /// Reads what has come, waiting for some when there is none yet.
    /// -1 when the load failed.
    func read(_ bytes: UnsafeMutablePointer<UInt8>?, _ length: Int, atEnd: UnsafeMutablePointer<UInt8>?,
              error: UnsafeMutableRawPointer?) -> Int {
        while true {
            var more = false
            let result = lock.withLock { () -> Int? in
                if !buffer.isEmpty, let bytes {
                    let count = min(length, buffer.count)
                    buffer.copyBytes(to: bytes, count: count)
                    buffer.removeFirst(count)
                    atEnd?.pointee = finished && buffer.isEmpty && failure == nil ? 1 : 0
                    more = !buffer.isEmpty
                    return count
                }
                if let failure {
                    error?.storeBytes(of: ObjCRuntime.retain(failure), as: UnsafeMutableRawPointer?.self)
                    return -1
                }
                if finished {
                    atEnd?.pointee = 1
                    return 0
                }
                return nil
            }
            if let result {
                // A client reads once per event, so what is left asks for another.
                if more { signal(StreamSignals.hasBytesAvailable) }
                return result
            }
            usleep(2000)
        }
    }
}

/// The task's events, kept in the stream's state.
final class HTTPStreamEvents: SessionEvents, @unchecked Sendable {
    let state: HTTPStreamState

    init(state: HTTPStreamState) { self.state = state }

    func task(_ task: Task, didReceive response: Response, completion: @escaping @Sendable (Int) -> Void) {
        var fields = HTTPFields()
        for (name, value) in response.headers {
            if let name = HTTPField.Name(name) { fields.append(HTTPField(name: name, value: value)) }
        }
        let status = HTTPResponse.Status(code: max(0, min(response.statusCode, 999)),
                                         reasonPhrase: Response.localizedString(forStatusCode: response.statusCode))
        let message = HTTPMessage(isRequest: false, head: .response(HTTPResponse(status: status, headerFields: fields)),
                                  version: "HTTP/1.1")
        state.lock.withLock {
            state.response = message
            state.finalURL = response.url
        }
        state.signal(StreamSignals.openCompleted)
        completion(1)
    }

    func task(_ task: Task, didReceive data: Data) {
        state.lock.withLock { state.buffer.append(data) }
        state.signal(StreamSignals.hasBytesAvailable)
    }

    func task(_ task: Task, willRedirect response: Response, to request: Request,
              completion: @escaping @Sendable (Request?) -> Void) {
        // The first request's Host is not the next one's.
        request.setHeader(nil, for: "Host")
        completion(state.lock.withLock { state.shouldRedirect } ? request : nil)
    }

    func task(_ task: Task, didSend bytes: Int64, total: Int64, expected: Int64) {}
    func task(_ task: Task, didWrite bytes: Int64, total: Int64, expected: Int64) {}
    func task(_ task: Task, didFinishDownloadingTo location: URL) {}

    func task(_ task: Task, didCompleteWith error: Failure?) {
        guard let error, let object = Errors.object(error) else {
            // What is still buffered is read first; the read that empties it ends the stream.
            let drained = state.lock.withLock { () -> Bool in
                state.finished = true
                return state.buffer.isEmpty
            }
            state.signal(drained ? StreamSignals.endEncountered : StreamSignals.hasBytesAvailable)
            return
        }
        state.lock.withLock {
            state.failure = ObjCRuntime.retain(object.objcObject)
            state.finished = true
        }
        state.signal(StreamSignals.errorOccurred, error: object.objcObject)
    }

    func sessionDidBecomeInvalid(_ error: Failure?) {}

    func task(_ task: Task, didReceive challenge: Challenge, completion: @escaping @Sendable (Int, Credential?) -> Void) {
        let (disposition, credential) = CredentialStorage.defaultAnswer(challenge)
        completion(disposition, credential)
    }
}

/// CFStreamEventType's values.
enum StreamSignals {
    static let openCompleted: UInt = 1, hasBytesAvailable: UInt = 2, errorOccurred: UInt = 8, endEncountered: UInt = 16
}

/// The state a stream's callbacks have as their info.
private func httpStreamState(_ info: UnsafeMutableRawPointer?) -> HTTPStreamState? {
    info.map { Unmanaged<HTTPStreamState>.fromOpaque($0).takeUnretainedValue() }
}

enum HTTPStreams {
    typealias SignalEvent = @convention(c) (UnsafeMutableRawPointer?, UInt, UnsafeRawPointer?) -> Void
    typealias Create = @convention(c) (UnsafeRawPointer?, UnsafeRawPointer?, UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer?

    private static let coreFoundation = "/System/Library/Frameworks/CoreFoundation.framework/Versions/A/CoreFoundation"

    private static func function<T>(_ name: String, _ type: T.Type) -> T? {
        guard let lookup = providerSymbolLookup,
              let symbol = coreFoundation.withCString({ library in name.withCString { lookup(library, $0) } }) else { return nil }
        return unsafeBitCast(symbol, to: type)
    }

    static let signalEvent = function("_CFReadStreamSignalEvent", SignalEvent.self)
    static let create = function("_CFReadStreamCreate", Create.self)

    /// CFReadStreamCallBacks, version 2: version, create, finalize,
    /// copyDescription, open, openCompleted, read, getBuffer, canRead,
    /// close, copyProperty, setProperty, requestEvents, schedule and
    /// unschedule. The info is the state, +1, which finalize lets go of.
    nonisolated(unsafe) static let callbacks: UnsafeRawPointer = {
        let open: @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, UnsafeMutablePointer<UInt8>?,
                                  UnsafeMutableRawPointer?) -> UInt8 = { stream, _, complete, info in
            guard let state = httpStreamState(info) else { return 0 }
            state.lock.withLock { state.stream = stream }
            state.start()
            complete?.pointee = 0
            return 1
        }
        let read: @convention(c) (UnsafeMutableRawPointer?, UnsafeMutablePointer<UInt8>?, Int, UnsafeMutableRawPointer?,
                                  UnsafeMutablePointer<UInt8>?, UnsafeMutableRawPointer?) -> Int = { _, bytes, length, error, atEnd, info in
            httpStreamState(info)?.read(bytes, length, atEnd: atEnd, error: error) ?? -1
        }
        let canRead: @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> UInt8 = { _, _, info in
            guard let state = httpStreamState(info) else { return 0 }
            return state.lock.withLock { !state.buffer.isEmpty || state.finished } ? 1 : 0
        }
        let close: @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> Void = { _, info in httpStreamState(info)?.stop() }
        let finalize: @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> Void = { _, info in
            guard let info else { return }
            let state = Unmanaged<HTTPStreamState>.fromOpaque(info)
            state.takeUnretainedValue().stop()
            state.release()
        }
        let copyProperty: @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?)
            -> UnsafeMutableRawPointer? = { _, key, info in
            guard let state = httpStreamState(info), let name = HTTPMessages.string(key) else { return nil }
            switch name {
            case HTTPStreamProperties.kCFStreamPropertyHTTPResponseHeader:
                return state.lock.withLock { state.response }.map { HTTPMessages.make($0) }
            case HTTPStreamProperties.kCFStreamPropertyHTTPFinalURL:
                return state.lock.withLock { state.finalURL }.flatMap { NSURL.of($0) }.flatMap { ObjCRuntime.retain($0.objcObject) }
            default:
                return nil
            }
        }
        let setProperty: @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?,
                                         UnsafeMutableRawPointer?) -> UInt8 = { _, key, value, info in
            guard let state = httpStreamState(info), let name = HTTPMessages.string(key) else { return 0 }
            if name == HTTPStreamProperties.kCFStreamPropertyHTTPShouldAutoredirect, let value {
                typealias Truth = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer) -> Bool
                let on = unsafeBitCast(ObjCRuntime.msgSend, to: Truth.self)(value, ObjCRuntime.selector("boolValue"))
                state.lock.withLock { state.shouldRedirect = on }
            }
            return 1
        }
        let words = 15
        let table = UnsafeMutableRawPointer.allocate(byteCount: words * MemoryLayout<UnsafeRawPointer>.size,
                                                     alignment: MemoryLayout<UnsafeRawPointer>.alignment)
        table.initializeMemory(as: UnsafeRawPointer?.self, repeating: nil, count: words)
        let slots = table.assumingMemoryBound(to: UnsafeRawPointer?.self)
        table.storeBytes(of: 2, as: Int.self)
        slots[2] = unsafeBitCast(finalize, to: UnsafeRawPointer.self)
        slots[4] = unsafeBitCast(open, to: UnsafeRawPointer.self)
        slots[6] = unsafeBitCast(read, to: UnsafeRawPointer.self)
        slots[8] = unsafeBitCast(canRead, to: UnsafeRawPointer.self)
        slots[9] = unsafeBitCast(close, to: UnsafeRawPointer.self)
        slots[10] = unsafeBitCast(copyProperty, to: UnsafeRawPointer.self)
        slots[11] = unsafeBitCast(setProperty, to: UnsafeRawPointer.self)
        return UnsafeRawPointer(table)
    }()

    /// The request a CFHTTPMessage describes, to load.
    static func request(_ message: HTTPMessage) -> Request? {
        guard case .request(let head)? = message.head, let url = message.url else { return nil }
        let request = Request(url: url)
        request.method = head.method.rawValue
        for field in head.headerFields { request.addHeader(field.value, for: field.name.rawName) }
        if !message.body.isEmpty { request.body = message.body }
        return request
    }

    /// A +1 stream loading `request`, over a streamed body when there is one.
    static func stream(for request: UnsafeMutableRawPointer?, body: UnsafeMutableRawPointer? = nil) -> UnsafeMutableRawPointer? {
        guard let message = HTTPMessages.message(request), let load = self.request(message), let create else { return nil }
        if let body, let retained = ObjCRuntime.retain(body) { Requests.read(retained, into: load) }
        let state = HTTPStreamState(request: load)
        let info = Unmanaged.passRetained(state).toOpaque()
        guard let stream = create(nil, callbacks, info) else {
            Unmanaged<HTTPStreamState>.fromOpaque(info).release()
            return nil
        }
        return stream
    }
}

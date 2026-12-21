import Glibc

// AFCConnectionRef: iTunes makes one over the descriptor of a service
// connection (AMDServiceConnectionGetSocket), then creates operations on it.
// Like the other references it is a CFData of a number and a tag.

final class AFCConnection: @unchecked Sendable {
    let id: UInt32
    /// The reference the program holds (+1, ours).
    let object: CFRef
    /// The descriptor the connection runs on; a new one if the device closed it.
    nonisolated(unsafe) private(set) var socket: Int32
    /// What the program asked for in AFCConnectionCreate: a flag, a callback
    /// of its own and a context.
    let flag: Int
    let callback: Int
    let context: Int
    private let lock = Lock()
    private var valid = true
    nonisolated(unsafe) var ioTimeout: Int = 0
    /// Operations are carried out one at a time, in the order submitted.
    private let ioLock = Lock()
    private var packet: UInt64 = 0
    private var completed: [AFCOperation] = []
    private var source: RunLoopSource?

    private init(id: UInt32, object: CFRef, socket: Int32, flag: Int, callback: Int, context: Int) {
        (self.id, self.object, self.socket, self.flag, self.callback, self.context) = (id, object, socket, flag, callback, context)
    }

    nonisolated(unsafe) private static var open: [UInt32: AFCConnection] = [:]
    private static let tableLock = Lock()

    static func make(socket: Int32, flag: Int, callback: Int, context: Int) -> AFCConnection? {
        let id = Devices.newID()
        guard let object = CF.data(Devices.tag(.afc, id)) else { return nil }
        let made = AFCConnection(id: id, object: object, socket: socket, flag: flag, callback: callback, context: context)
        tableLock.withLock { open[id] = made }
        return made
    }

    static func find(_ reference: CFRef?) -> AFCConnection? {
        guard let id = Devices.number(.afc, of: reference) else { return nil }
        return tableLock.withLock { open[id] }
    }

    var isValid: Bool { lock.withLock { valid } }

    func invalidate() {
        lock.withLock { valid = false }
        unschedule()
    }

    /// Completions are reported to the program's callback on this run loop.
    func schedule(loop: CFRef?, mode: CFRef?) {
        let made = RunLoopSource(loop: loop, mode: mode) { [unowned self] in self.reportCompleted() }
        lock.withLock { source = made }
    }

    func unschedule() {
        let old = lock.withLock { () -> RunLoopSource? in
            defer { source = nil }
            return source
        }
        old?.cancel()
    }

    private func reportCompleted() {
        let done = lock.withLock { () -> [AFCOperation] in
            defer { completed.removeAll() }
            return completed
        }
        guard callback != 0 else { return }
        let call = unsafeBitCast(callback, to: (@convention(c) (CFRef?, Int32, CFRef?) -> Void).self)
        for operation in done { call(object, 1, operation.object) }
    }

    /// Sends the operation's request, reads its reply, and tells the program
    /// it is done.
    /// Runs the operation; if the device had closed the service (it does when a
    /// sync ends, while the program still holds the connection), starts it
    /// again on a new descriptor and tries once more.
    private func runReconnecting(_ operation: AFCOperation) {
        packet += 1
        operation.run(on: socket, packet: packet)
        guard operation.connectionFailed, let service = ServiceConnection.find(socket: socket),
              let fresh = service.restart() else { return }
        mobileTrace("AFC connection was closed by the device; reconnected")
        socket = fresh
        operation.resetForRetry()
        packet += 1
        operation.run(on: socket, packet: packet)
    }

    func perform(_ operation: AFCOperation) {
        ioLock.withLock { runReconnecting(operation) }
        let loop = lock.withLock { () -> RunLoopSource? in
            completed.append(operation)
            return source
        }
        if let loop { loop.signal() } else { reportCompleted() }
    }

    /// Carries the operation out now, on the calling thread, and waits.
    func perform(synchronously operation: AFCOperation) {
        ioLock.withLock { runReconnecting(operation) }
    }
}

/// An AFC request and, once carried out, its result: a status and maybe an
/// object, as AFCOperationGetResultStatus and GetResultObject give them.
final class AFCOperation: @unchecked Sendable {
    enum Kind { case deviceInfo, fileInfo, readDirectory, openFile, readData, plain }

    let id: UInt32
    /// The reference the program holds (+1, ours).
    let object: CFRef
    let operation: UInt64
    let kind: Kind
    let payload: [UInt8]
    nonisolated(unsafe) var context: Int
    /// Where a read's bytes are also copied, if the program gave a buffer.
    nonisolated(unsafe) var buffer: Int = 0
    /// Bytes sent after the request's own header, as a write's data.
    nonisolated(unsafe) var extra: [UInt8] = []
    private let lock = Lock()
    private var finished = false
    private var status: UInt32 = 0
    private var result: CFRef?

    nonisolated(unsafe) private static var open: [UInt32: AFCOperation] = [:]
    private static let tableLock = Lock()

    init?(operation: UInt64, kind: Kind, payload: [UInt8], context: Int) {
        let id = Devices.newID()
        guard let object = CF.data(Devices.tag(.afcOperation, id)) else { return nil }
        (self.id, self.object, self.operation, self.kind, self.context) = (id, object, operation, kind, context)
        self.payload = payload
        Self.tableLock.withLock { Self.open[id] = self }
    }

    static func find(_ reference: CFRef?) -> AFCOperation? {
        guard let id = Devices.number(.afcOperation, of: reference) else { return nil }
        return tableLock.withLock { open[id] }
    }

    /// AFCOperationGetResultStatus: 0 for success, or the device's status; an
    /// error until the operation is done.
    var resultStatus: UInt32 { lock.withLock { finished ? status : 0xE800_4016 } }

    var resultObject: CFRef? { lock.withLock { result } }

    /// True if the operation failed because the connection to the device was gone.
    var connectionFailed: Bool { lock.withLock { finished && status == 0xE800_400B } }

    func resetForRetry() { lock.withLock { (finished, status, result) = (false, 0, nil) } }

    private func finish(status: UInt32, result: CFRef?) {
        mobileTrace("AFC op \(operation) status \(String(status, radix: 16))")
        lock.withLock { (finished, self.status, self.result) = (true, status, result) }
    }

    /// The device's error for an AFC status, which MobileDevice reports as
    /// 0xE8004000 plus the status.
    private static func error(forDeviceStatus status: UInt64) -> UInt32 { status == 0 ? 0 : 0xE800_4000 | UInt32(truncatingIfNeeded: status) }

    func run(on socket: Int32, packet: UInt64) {
        var request = [UInt8]()
        request += Array("CFA6LPAA".utf8)
        let length = UInt64(40 + payload.count)
        let total = length + UInt64(extra.count)
        for value in [total, length, packet, operation] { withUnsafeBytes(of: value.littleEndian) { request += $0 } }
        request += payload
        request += extra
        guard AFCIO.writeAll(socket, request) else { return finish(status: 0xE800_400B, result: nil) }
        // The reply: a header, then its payload.
        guard let header = AFCIO.readAll(socket, count: 40), header.count == 40, header.prefix(8).elementsEqual(Array("CFA6LPAA".utf8)) else {
            return finish(status: 0xE800_400B, result: nil)
        }
        let entire = header.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 8, as: UInt64.self) }
        let code = header.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 32, as: UInt64.self) }
        let body = entire > 40 ? (AFCIO.readAll(socket, count: Int(entire) - 40) ?? []) : []
        mobileTrace("AFC op \(operation) -> reply \(code), \(body.count) bytes")
        if code == 1 {
            let device = body.count >= 8 ? body.withUnsafeBytes { $0.loadUnaligned(as: UInt64.self) } : 0
            // A status reply: success has kCFNull as its object.
            return finish(status: Self.error(forDeviceStatus: device), result: device == 0 ? CF.null() : nil)
        }
        if kind == .openFile, code == 0x0E, body.count >= 8 {
            let handle = body.withUnsafeBytes { $0.loadUnaligned(as: UInt64.self) }
            return finish(status: 0, result: AFCFile.make(handle: handle)?.object)
        }
        if kind == .readData, code == 2 {
            if buffer != 0, !body.isEmpty { body.withUnsafeBytes { UnsafeMutableRawPointer(bitPattern: buffer)?.copyMemory(from: $0.baseAddress!, byteCount: body.count) } }
            return finish(status: 0, result: CF.data(body))
        }
        guard code == 2 else { return finish(status: 0xE800_400B, result: nil) }
        let strings = body.split(separator: 0, omittingEmptySubsequences: true).map { String(decoding: $0, as: UTF8.self) }
        switch kind {
        case .readDirectory:
            finish(status: 0, result: CF.array(strings))
        case .deviceInfo, .fileInfo:
            var pairs: [(String, String)] = []
            var index = 0
            while index + 1 < strings.count { pairs.append((strings[index], strings[index + 1])); index += 2 }
            finish(status: 0, result: CF.dictionary(pairs))
        case .plain, .openFile, .readData:
            finish(status: 0, result: nil)
        }
    }
}

enum AFCIO {
    static func writeAll(_ fd: Int32, _ bytes: [UInt8]) -> Bool {
        var done = 0
        while done < bytes.count {
            let written = bytes.withUnsafeBytes { write(fd, $0.baseAddress! + done, bytes.count - done) }
            if written <= 0 { return false }
            done += written
        }
        return true
    }

    /// Reads exactly `count` bytes, giving up after 30 seconds of silence.
    static func readAll(_ fd: Int32, count: Int) -> [UInt8]? {
        var bytes = [UInt8](repeating: 0, count: count)
        var done = 0
        while done < count {
            var poll = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            guard Glibc.poll(&poll, 1, 30_000) > 0 else { return nil }
            let got = bytes.withUnsafeMutableBytes { read(fd, $0.baseAddress! + done, count - done) }
            if got <= 0 { return nil }
            done += got
        }
        return bytes
    }
}

/// AFCConnectionRef AFCConnectionCreate(CFAllocatorRef, int socket, Bool, callback, context):
/// a connection over the descriptor (+1).
@c(_AFCConnectionCreate)
public func AFCConnectionCreate(_ allocator: Int, _ socket: Int32, _ flag: Int, _ callback: Int, _ context: Int) -> CFRef? {
    mobileTrace("AFCConnectionCreate(socket \(socket), flag \(flag), callback \(String(callback, radix: 16)), context \(String(context, radix: 16)))")
    return AFCConnection.make(socket: socket, flag: flag, callback: callback, context: context)?.object
}

@c(_AFCConnectionIsValid)
public func AFCConnectionIsValid(_ connection: CFRef?) -> Int { AFCConnection.find(connection)?.isValid == true ? 1 : 0 }

@c(_AFCConnectionInvalidate)
public func AFCConnectionInvalidate(_ connection: CFRef?) {
    mobileTrace("AFCConnectionInvalidate")
    AFCConnection.find(connection)?.invalidate()
}

/// How long AFC waits on the device, in seconds; the program may have set it.
@c(_AFCConnectionGetIOTimeout)
public func AFCConnectionGetIOTimeout(_ connection: CFRef?) -> Int { AFCConnection.find(connection)?.ioTimeout ?? 0 }

/// The device's file system block size, which iTunes sizes its writes by.
@c(_AFCConnectionGetFSBlockSize)
public func AFCConnectionGetFSBlockSize(_ connection: CFRef?) -> Int { 4096 }

// MARK: - Operations

private func make(_ operation: UInt64, _ kind: AFCOperation.Kind, path: CFRef?, context: Int) -> CFRef? {
    let text = path.flatMap { CF.text(of: $0) }
    mobileTrace("AFC create op \(operation) \(text ?? "-")")
    return AFCOperation(operation: operation, kind: kind, payload: text.map { Array($0.utf8) + [0] } ?? [], context: context)?.object
}

private func littleEndian(_ value: UInt64) -> [UInt8] { withUnsafeBytes(of: value.littleEndian) { Array($0) } }

/// AFCFileDescriptorRef: a file open on the device, by the handle it gave.
final class AFCFile: @unchecked Sendable {
    let id: UInt32
    let object: CFRef
    let handle: UInt64

    nonisolated(unsafe) private static var open: [UInt32: AFCFile] = [:]
    private static let tableLock = Lock()

    static func make(handle: UInt64) -> AFCFile? {
        let id = Devices.newID()
        guard let object = CF.data(Devices.tag(.afcFile, id)) else { return nil }
        let made = AFCFile(id: id, object: object, handle: handle)
        tableLock.withLock { open[id] = made }
        return made
    }

    private init(id: UInt32, object: CFRef, handle: UInt64) { (self.id, self.object, self.handle) = (id, object, handle) }

    static func find(_ reference: CFRef?) -> AFCFile? {
        guard let id = Devices.number(.afcFile, of: reference) else { return nil }
        return tableLock.withLock { open[id] }
    }
}

/// AFCOperationRef AFCOperationCreateGetDeviceInfo(CFAllocatorRef, void *context).
@c(_AFCOperationCreateGetDeviceInfo)
public func AFCOperationCreateGetDeviceInfo(_ allocator: Int, _ context: Int) -> CFRef? { make(0x0B, .deviceInfo, path: nil, context: context) }

/// ... GetFileInfo(CFAllocatorRef, CFStringRef path, void *context).
@c(_AFCOperationCreateGetFileInfo)
public func AFCOperationCreateGetFileInfo(_ allocator: Int, _ path: CFRef?, _ context: Int) -> CFRef? { make(0x0A, .fileInfo, path: path, context: context) }

@c(_AFCOperationCreateReadDirectory)
public func AFCOperationCreateReadDirectory(_ allocator: Int, _ path: CFRef?, _ context: Int) -> CFRef? { make(0x03, .readDirectory, path: path, context: context) }

@c(_AFCOperationCreateMakeDirectory)
public func AFCOperationCreateMakeDirectory(_ allocator: Int, _ path: CFRef?, _ context: Int) -> CFRef? { make(0x09, .plain, path: path, context: context) }

@c(_AFCOperationCreateRemovePath)
public func AFCOperationCreateRemovePath(_ allocator: Int, _ path: CFRef?, _ context: Int) -> CFRef? { make(0x08, .plain, path: path, context: context) }

@c(_AFCOperationGetContext)
public func AFCOperationGetContext(_ operation: CFRef?) -> Int { AFCOperation.find(operation)?.context ?? 0 }

@c(_AFCOperationSetContext)
public func AFCOperationSetContext(_ operation: CFRef?, _ context: Int) { AFCOperation.find(operation)?.context = context }

@c(_AFCOperationGetResultStatus)
public func AFCOperationGetResultStatus(_ operation: CFRef?) -> UInt32 { AFCOperation.find(operation)?.resultStatus ?? 0xE800_4016 }

@c(_AFCOperationGetResultObject)
public func AFCOperationGetResultObject(_ operation: CFRef?) -> CFRef? { AFCOperation.find(operation)?.resultObject }

// MARK: - Connection calls

@c(_AFCConnectionSetCallBack)
public func AFCConnectionSetCallBack(_ connection: CFRef?, _ callback: Int, _ context: Int) {}

/// The program gives a secure context (SSL) to run the connection over; ours
/// has none, as libimobiledevice does that beneath the descriptor.
@c(_AFCConnectionSetSecureContext)
public func AFCConnectionSetSecureContext(_ connection: CFRef?, _ context: Int) {}

@c(_AFCConnectionSetDisposeSecureContextOnInvalidate)
public func AFCConnectionSetDisposeSecureContextOnInvalidate(_ connection: CFRef?, _ dispose: Int) {}

@c(_AFCConnectionScheduleWithRunLoop)
public func AFCConnectionScheduleWithRunLoop(_ connection: CFRef?, _ runLoop: CFRef?, _ mode: CFRef?) {
    mobileTrace("AFCConnectionScheduleWithRunLoop")
    AFCConnection.find(connection)?.schedule(loop: runLoop, mode: mode)
}

@c(_AFCConnectionUnscheduleFromRunLoop)
public func AFCConnectionUnscheduleFromRunLoop(_ connection: CFRef?, _ runLoop: CFRef?, _ mode: CFRef?) {
    AFCConnection.find(connection)?.unschedule()
}

/// int AFCConnectionSubmitOperation(AFCConnectionRef, AFCOperationRef): queues
/// the operation; the connection's callback hears of it when it is done.
@c(_AFCConnectionSubmitOperation)
public func AFCConnectionSubmitOperation(_ connection: CFRef?, _ operation: CFRef?) -> Int32 {
    guard let connection = AFCConnection.find(connection), connection.isValid, let operation = AFCOperation.find(operation) else {
        return Int32(bitPattern: 0xE800_400B)
    }
    var thread = pthread_t()
    let context = Unmanaged.passRetained(Pair(connection, operation)).toOpaque()
    let started = pthread_create(&thread, nil, { argument in
        let pair = Unmanaged<Pair>.fromOpaque(argument!).takeRetainedValue()
        pair.connection.perform(pair.operation)
        return nil
    }, context)
    if started != 0 {
        Unmanaged<Pair>.fromOpaque(context).release()
        return Int32(bitPattern: 0xE800_400B)
    }
    pthread_detach(thread)
    return 0
}

private final class Pair: @unchecked Sendable {
    let connection: AFCConnection
    let operation: AFCOperation
    init(_ connection: AFCConnection, _ operation: AFCOperation) { (self.connection, self.operation) = (connection, operation) }
}

/// int AFCConnectionProcessOperation(AFCConnectionRef, AFCOperationRef, double
/// timeout): carries the operation out and waits for its result.
@c(_AFCConnectionProcessOperation)
public func AFCConnectionProcessOperation(_ connection: CFRef?, _ operation: CFRef?, _ timeout: Double) -> Int32 {
    guard let connection = AFCConnection.find(connection), connection.isValid, let operation = AFCOperation.find(operation) else {
        return Int32(bitPattern: 0xE800_400B)
    }
    connection.perform(synchronously: operation)
    return 0
}

// MARK: - Files

/// AFCOperationRef AFCOperationCreateOpenFile(CFAllocatorRef, CFStringRef path,
/// mode, void *context): 1 is read, 2 write; the result is a file descriptor.
@c(_AFCOperationCreateOpenFile)
public func AFCOperationCreateOpenFile(_ allocator: Int, _ path: CFRef?, _ mode: Int, _ context: Int) -> CFRef? {
    guard let text = path.flatMap({ CF.text(of: $0) }) else { return nil }
    mobileTrace("AFC create open \(text) mode \(mode)")
    return AFCOperation(operation: 0x0D, kind: .openFile, payload: littleEndian(UInt64(mode)) + Array(text.utf8) + [0], context: context)?.object
}

/// ... CreateLockOperation(AFCFileDescriptorRef, Bool lock, void *context).
@c(_AFCFileDescriptorCreateLockOperation)
public func AFCFileDescriptorCreateLockOperation(_ file: CFRef?, _ lock: Int, _ context: Int) -> CFRef? {
    guard let file = AFCFile.find(file) else { return nil }
    mobileTrace("AFC create lock \(lock & 0xFF)")
    return AFCOperation(operation: 0x1B, kind: .plain, payload: littleEndian(file.handle) + littleEndian((lock & 0xFF) != 0 ? 6 : 5), context: context)?.object
}

@c(_AFCFileDescriptorCreateCloseOperation)
public func AFCFileDescriptorCreateCloseOperation(_ file: CFRef?, _ context: Int) -> CFRef? {
    guard let file = AFCFile.find(file) else { return nil }
    mobileTrace("AFC create close")
    return AFCOperation(operation: 0x14, kind: .plain, payload: littleEndian(file.handle), context: context)?.object
}

/// CFTypeID AFCFileDescriptorGetTypeID(void): our descriptors are CFData.
@c(_AFCFileDescriptorGetTypeID)
public func AFCFileDescriptorGetTypeID() -> Int { CF.dataTypeIdentifier }

/// ... CreateReadOperation(AFCFileDescriptorRef, void *buffer, CFAllocatorRef
/// deallocator, CFIndex length, void *context): the result object is the bytes
/// as CFData, which are also put in the buffer if there is one.
@c(_AFCFileDescriptorCreateReadOperation)
public func AFCFileDescriptorCreateReadOperation(_ file: CFRef?, _ buffer: Int, _ deallocator: Int, _ length: Int, _ context: Int) -> CFRef? {
    guard let file = AFCFile.find(file) else { return nil }
    mobileTrace("AFC create read \(length)")
    let made = AFCOperation(operation: 0x0F, kind: .readData, payload: littleEndian(file.handle) + littleEndian(UInt64(length)), context: context)
    made?.buffer = buffer
    return made?.object
}

/// ... CreateWriteOperation(AFCFileDescriptorRef, CFDataRef, void *context).
@c(_AFCFileDescriptorCreateWriteOperation)
public func AFCFileDescriptorCreateWriteOperation(_ file: CFRef?, _ data: CFRef?, _ context: Int) -> CFRef? {
    guard let file = AFCFile.find(file) else { return nil }
    let bytes = data.map { CF.bytes(of: $0) } ?? []
    mobileTrace("AFC create write \(bytes.count)")
    let made = AFCOperation(operation: 0x10, kind: .plain, payload: littleEndian(file.handle), context: context)
    made?.extra = bytes
    return made?.object
}

/// ... CreateSetPositionOperation(AFCFileDescriptorRef, whence, offset, context),
/// in the order the request carries them.
@c(_AFCFileDescriptorCreateSetPositionOperation)
public func AFCFileDescriptorCreateSetPositionOperation(_ file: CFRef?, _ whence: Int, _ offset: Int, _ context: Int) -> CFRef? {
    guard let file = AFCFile.find(file) else { return nil }
    mobileTrace("AFC create seek \(offset) \(whence)")
    return AFCOperation(operation: 0x11, kind: .plain, payload: littleEndian(file.handle) + littleEndian(UInt64(whence)) + littleEndian(UInt64(bitPattern: Int64(offset))), context: context)?.object
}

@c(_AFCOperationCreateRenamePath)
public func AFCOperationCreateRenamePath(_ allocator: Int, _ from: CFRef?, _ to: CFRef?, _ context: Int) -> CFRef? {
    guard let from = from.flatMap({ CF.text(of: $0) }), let to = to.flatMap({ CF.text(of: $0) }) else { return nil }
    mobileTrace("AFC create rename \(from) \(to)")
    return AFCOperation(operation: 0x18, kind: .plain, payload: Array(from.utf8) + [0] + Array(to.utf8) + [0], context: context)?.object
}

@c(_AFCOperationCreateRemovePathAndContents)
public func AFCOperationCreateRemovePathAndContents(_ allocator: Int, _ path: CFRef?, _ context: Int) -> CFRef? { make(0x22, .plain, path: path, context: context) }

/// ... CreateSetSizeOperation(AFCFileDescriptorRef, size, void *context).
@c(_AFCFileDescriptorCreateSetSizeOperation)
public func AFCFileDescriptorCreateSetSizeOperation(_ file: CFRef?, _ size: Int, _ context: Int) -> CFRef? {
    guard let file = AFCFile.find(file) else { return nil }
    mobileTrace("AFC create set size \(size)")
    return AFCOperation(operation: 0x15, kind: .plain, payload: littleEndian(file.handle) + littleEndian(UInt64(size)), context: context)?.object
}

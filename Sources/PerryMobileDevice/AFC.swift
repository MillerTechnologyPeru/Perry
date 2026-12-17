import Glibc

// AFCConnectionRef: iTunes makes one over the descriptor of a service
// connection (AMDServiceConnectionGetSocket), then creates operations on it.
// Like the other references it is a CFData of a number and a tag.

final class AFCConnection: @unchecked Sendable {
    let id: UInt32
    /// The reference the program holds (+1, ours).
    let object: CFRef
    let socket: Int32
    /// What the program asked for in AFCConnectionCreate: a flag, a callback
    /// of its own and a context.
    let flag: Int
    let callback: Int
    let context: Int
    private let lock = Lock()
    private var valid = true
    nonisolated(unsafe) var ioTimeout: Int = 0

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

    func invalidate() { lock.withLock { valid = false } }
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

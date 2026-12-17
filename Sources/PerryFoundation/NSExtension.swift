import CPerryFoundation
import FoundationEssentials
import Glibc
import PerryObjCInterop

// App extensions and the XPC connections an app talks to them over, in one
// process. Darwin runs each extension (an .appex in the app's PlugIns) as a
// process of its own and connects the app's NSExtensionContext to the
// extension's with an NSXPCConnection pair. Perry has no second Mach-O
// process to start, so the extension's executable is loaded into the app as
// a bundle, its context and request handler classes are made here, and the
// two contexts' connections point at each other: a message sent to one's
// remoteObjectProxy is delivered, as it stands, to the other's exported
// object. Arguments are not encoded and copied as XPC does, and a call
// returns once the exported object has handled it.

/// A mutex around some state.
final class XPCLock: @unchecked Sendable {
    private let mutex = UnsafeMutablePointer<pthread_mutex_t>.allocate(capacity: 1)

    init() { pthread_mutex_init(mutex, nil) }

    func with<Result>(_ body: () -> Result) -> Result {
        pthread_mutex_lock(mutex)
        defer { pthread_mutex_unlock(mutex) }
        return body()
    }
}

private func send(_ receiver: id?, _ name: String) -> id? { ObjC.send(receiver, ObjC.selector(name)) }

private func send(_ receiver: id?, _ name: String, _ argument: id?) -> id? {
    ObjC.send(receiver, ObjC.selector(name), argument)
}

private func classNamed(_ name: String) -> id? {
    name.withCString { ObjC.getClass($0) }.map { UnsafeMutableRawPointer($0) }
}

/// The object an Info.plist dictionary has for a key.
private func entry(_ dictionary: id?, _ key: String) -> id? {
    guard let dictionary else { return nil }
    let key = Strings.make(key)
    defer { ObjC.release(key) }
    return send(dictionary, "objectForKey:", key)
}

// MARK: - Interfaces

/// Protocol and argument configuration for an NSXPCInterface.
final class InterfaceStorage {
    var proto: id?
    let classMonitor = Monitor()
    var argumentClasses: [String: ObjCObject] = [:]
    /// xpc_type_t, by selector, argument and whether of the reply.
    var xpcTypes: [String: UnsafeMutableRawPointer] = [:]

    static func key(_ selector: UnsafeRawPointer?, _ argument: UInt, _ ofReply: Bool) -> String {
        let name = selector.map { String(cString: $0.assumingMemoryBound(to: CChar.self)) } ?? ""
        return "\(name) \(argument) \(ofReply)"
    }
}

@ObjCClass("NSXPCInterface")
public class NSXPCInterface: NSObject {
    nonisolated(unsafe) static var interfaceClass: Class!

    override public class func didDefineObjCClass(_ cls: ObjCClass) {
        NSObject.registerObjCCategoryStorageAllocated(cls)
        interfaceClass = cls.storage
    }

    @ObjCClassMethod("interfaceWithProtocol:")
    static func make(_ cls: ObjCClass, proto: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
        guard let object = Storage.allocate(cls.pointer) else { return nil }
        let storage = InterfaceStorage()
        storage.proto = proto
        Storage.set(object, storage)
        return ObjC.autorelease(object)
    }

    @ObjCMethod("protocol")
    func interfaceProtocol() -> UnsafeMutableRawPointer? {
        Storage.get(objcObject, as: InterfaceStorage.self)?.proto
    }

    @ObjCMethod("setProtocol:")
    func setProtocol(_ proto: UnsafeMutableRawPointer?) {
        Storage.get(objcObject, as: InterfaceStorage.self)?.proto = proto
    }

    @ObjCMethod("setClasses:forSelector:argumentIndex:ofReply:")
    func setClasses(_ classes: id?, selector: UnsafeRawPointer?, argument: UInt, ofReply: Bool) {
        guard let storage = Storage.get(objcObject, as: InterfaceStorage.self) else { return }
        let key = InterfaceStorage.key(selector, argument, ofReply)
        let copy = classes.flatMap { send($0, "copy") }
        storage.classMonitor.locked {
            storage.argumentClasses[key] = copy.map(ObjCObject.init)
        }
        ObjC.release(copy)
    }

    @ObjCMethod("setClass:forSelector:argumentIndex:ofReply:")
    func setClass(_ objectClass: id?, selector: UnsafeRawPointer?, argument: UInt, ofReply: Bool) {
        let classes = objectClass.flatMap { send(classNamed("NSSet"), "setWithObject:", $0) }
        setClasses(classes, selector: selector, argument: argument, ofReply: ofReply)
    }

    @ObjCMethod("classesForSelector:argumentIndex:ofReply:")
    func classes(selector: UnsafeRawPointer?, argument: UInt, ofReply: Bool) -> id? {
        guard let storage = Storage.get(objcObject, as: InterfaceStorage.self) else { return nil }
        let key = InterfaceStorage.key(selector, argument, ofReply)
        return storage.classMonitor.locked {
            ObjC.autorelease(ObjC.retain(storage.argumentClasses[key]?.id))
        }
    }

    @ObjCMethod("setInterface:forSelector:argumentIndex:ofReply:")
    func setInterface(_ interface: UnsafeMutableRawPointer?, selector: UnsafeRawPointer?, argument: UInt, ofReply: Bool) {}

    @ObjCMethod("interfaceForSelector:argumentIndex:ofReply:")
    func interface(selector: UnsafeRawPointer?, argument: UInt, ofReply: Bool) -> UnsafeMutableRawPointer? { nil }

    @ObjCMethod("setXPCType:forSelector:argumentIndex:ofReply:")
    func setXPCType(_ type: UnsafeMutableRawPointer?, selector: UnsafeRawPointer?, argument: UInt, ofReply: Bool) {
        Storage.get(objcObject, as: InterfaceStorage.self)?.xpcTypes[InterfaceStorage.key(selector, argument, ofReply)] = type
    }

    @ObjCMethod("XPCTypeForSelector:argumentIndex:ofReply:")
    func xpcType(selector: UnsafeRawPointer?, argument: UInt, ofReply: Bool) -> UnsafeMutableRawPointer? {
        Storage.get(objcObject, as: InterfaceStorage.self)?.xpcTypes[InterfaceStorage.key(selector, argument, ofReply)]
    }

    @ObjCMethod("dealloc")
    func dealloc() {
        Storage.set(objcObject, nil)
        ObjC.superDealloc(objcObject, from: NSXPCInterface.interfaceClass)
    }
}

// MARK: - Connections

/// A connection's two ends meet: each holds the other, and the proxy of one
/// sends to the exported object of the other.
final class ConnectionStorage {
    var remoteInterface: id?
    var exportedInterface: id?
    var exportedObject: id?
    var peer: ConnectionStorage?
    var interruptionHandler: id?
    var invalidationHandler: id?
    var invalidated = false
    var serviceName: String?
    private let queueMonitor = Monitor()
    private var queue: ObjCObject?
    #if arch(x86_64)
    private let namedLock = XPCLock()
    private var stream: NamedXPCStream?

    var namedStream: NamedXPCStream? {
        namedLock.with {
            if stream == nil, resumed, !invalidated, let serviceName {
                let descriptor = perry_xpc_connect(serviceName)
                if descriptor >= 0 { stream = NamedXPCStream(descriptor) }
            }
            return stream
        }
    }

    func attach(_ stream: NamedXPCStream) {
        namedLock.with { self.stream = stream }
    }

    func closeNamedStream() {
        namedLock.with {
            stream?.invalidate()
            stream = nil
        }
    }
    #endif
    /// The endpoint it was made with (retained), and the listener's state.
    var endpoint: ObjCObject?
    var listener: ListenerStorage?
    var resumed = false
    /// The listener's end, which this end keeps (+1) once accepted.
    var acceptedPeer: id?

    var callbackQueue: ObjCObject? { queueMonitor.locked { queue } }

    func setCallbackQueue(_ queue: id) {
        queueMonitor.locked { self.queue = ObjCObject(queue) }
    }

    @discardableResult
    func deliverOnQueue(_ body: @escaping () -> Void) -> Bool {
        guard let queue = callbackQueue else { return false }
        return DispatchedWork.async(queue.id, body)
    }

    func replace(_ old: inout id?, with new: id?) {
        _ = ObjC.retain(new)
        if let old { ObjC.release(old) }
        old = new
    }
}

/// What a remoteObjectProxy stands for: the connection it was asked of, and
/// the error handler it was asked with (retained).
final class ProxyStorage {
    let connection: ConnectionStorage
    let synchronous: Bool
    var errorHandler: id?

    init(_ connection: ConnectionStorage, errorHandler: id? = nil, synchronous: Bool = false) {
        self.connection = connection
        self.synchronous = synchronous
        self.errorHandler = errorHandler.flatMap { ObjC.retainBlock($0) }
    }

    deinit { if let errorHandler { ObjC.release(errorHandler) } }
}

/// The object remoteObjectProxy answers: whatever it is sent, the peer's
/// exported object is given.
@ObjCClass("PerryXPCProxy")
public class PerryXPCProxy: NSObject {
    nonisolated(unsafe) static var proxyClass: Class!

    override public class func didDefineObjCClass(_ cls: ObjCClass) {
        NSObject.registerObjCCategoryStorageAllocated(cls)
        proxyClass = cls.storage
    }

    static func make(for connection: ConnectionStorage, errorHandler: id? = nil, synchronous: Bool = false) -> id? {
        guard let object = Storage.allocate(UnsafeMutableRawPointer(proxyClass)) else { return nil }
        Storage.set(object, ProxyStorage(connection, errorHandler: errorHandler, synchronous: synchronous))
        return ObjC.autorelease(object)
    }

    private var target: id? {
        Storage.get(objcObject, as: ProxyStorage.self)?.connection.peer?.exportedObject
    }

    @ObjCMethod("forwardingTargetForSelector:")
    func forwardingTarget(_ selector: UnsafeRawPointer?) -> UnsafeMutableRawPointer? { target }

    /// Forward messages for a named service using its remote interface.
    @ObjCMethod("methodSignatureForSelector:")
    func methodSignature(_ selector: UnsafeRawPointer?) -> UnsafeMutableRawPointer? {
        guard let selector, let types = protocolTypes(selector) else { return nil }
        return MethodSignatures.make(String(cString: types))
    }

    @ObjCMethod("forwardInvocation:")
    func forwardInvocation(_ invocation: UnsafeMutableRawPointer?) {
        guard let storage = Storage.get(objcObject, as: ProxyStorage.self) else { return }
        #if arch(x86_64)
        if storage.connection.serviceName != nil, let invocation, let arguments = Invocations.storage(invocation) {
            if storage.synchronous {
                if !NamedXPC.call(arguments, on: storage.connection, synchronous: true) { Self.reportFailure(storage) }
            } else {
                _ = send(invocation, "retainArguments")
                let owned = ObjCObject(invocation)
                ItemProviderQueue.background {
                    if let arguments = Invocations.storage(owned.id),
                       !NamedXPC.call(arguments, on: storage.connection) { Self.reportFailure(storage) }
                }
            }
            return
        }
        #endif
        Self.reportFailure(storage)
    }

    private static func reportFailure(_ storage: ProxyStorage) {
        guard let handler = storage.errorHandler else { return }
        storage.errorHandler = nil
        let error = Errors.autoreleased(domain: Errors.cocoaDomain, code: 4099,
                                        description: "Couldn’t communicate with a helper application.")
            .map { ObjCObject($0) }
        let block = ObjCObject(objCOwned: handler)
        let deliver = {
            Blocks.invoke(block.id, as: (@convention(c) (id, id?) -> Void).self)(block.id, error?.id)
        }
        if !storage.connection.deliverOnQueue(deliver) { ItemProviderQueue.background(deliver) }
    }

    /// A selector's type encoding in the remote interface's protocol, or in
    /// a protocol it adopts.
    private func protocolTypes(_ selector: UnsafeRawPointer) -> UnsafePointer<CChar>? {
        guard let connection = Storage.get(objcObject, as: ProxyStorage.self)?.connection,
              let interface = connection.remoteInterface,
              let proto = Storage.get(interface, as: InterfaceStorage.self)?.proto,
              let copy = ObjC.protocolMethods else { return nil }
        let name = ObjC.registerName(selector.assumingMemoryBound(to: CChar.self))
        for required in [true, false] {
            var count: UInt32 = 0
            guard let list = copy(proto, required, true, &count) else { continue }
            defer { free(list) }
            let pair = 2 * MemoryLayout<UnsafeRawPointer>.size
            for index in 0..<Int(count) where list.load(fromByteOffset: index * pair, as: SEL?.self) == name {
                return list.load(fromByteOffset: index * pair + pair / 2, as: UnsafePointer<CChar>?.self)
            }
        }
        return nil
    }

    @ObjCMethod("respondsToSelector:")
    func responds(_ selector: UnsafeRawPointer?) -> Bool {
        guard let target, let selector else { return false }
        return ObjC.sendBool(target, ObjC.selector("respondsToSelector:"), UnsafeMutableRawPointer(mutating: selector))
    }

    /// A proxy conforms to the protocol of the interface it stands for, as
    /// Darwin's, which is made to adopt it, does: Swift casts it to that
    /// protocol.
    @ObjCMethod("conformsToProtocol:")
    func conforms(_ proto: UnsafeMutableRawPointer?) -> Bool {
        guard let proto else { return false }
        if let connection = Storage.get(objcObject, as: ProxyStorage.self)?.connection,
           let interface = connection.remoteInterface,
           let own = Storage.get(interface, as: InterfaceStorage.self)?.proto,
           own == proto || ObjC.sendBool(own, ObjC.selector("conformsToProtocol:"), proto) {
            return true
        }
        guard let target else { return false }
        return ObjC.sendBool(target, ObjC.selector("conformsToProtocol:"), proto)
    }

    @ObjCMethod("dealloc")
    func dealloc() {
        Storage.set(objcObject, nil)
        ObjC.superDealloc(objcObject, from: PerryXPCProxy.proxyClass)
    }
}

@ObjCClass("NSXPCConnection")
public class NSXPCConnection: NSObject {
    nonisolated(unsafe) static var connectionClass: Class!

    override public class func didDefineObjCClass(_ cls: ObjCClass) {
        NSObject.registerObjCCategoryStorageAllocated(cls)
        connectionClass = cls.storage
    }

    var storage: ConnectionStorage? { Storage.get(objcObject, as: ConnectionStorage.self) }

    /// A connection with no peer, +1.
    static func create() -> id? {
        guard let object = Storage.allocate(UnsafeMutableRawPointer(connectionClass)) else { return nil }
        Storage.set(object, ConnectionStorage())
        return object
    }

    // The initializers return Self: an init method's result is owned, and a
    // plain pointer would go back without the reference the receiver's
    // wrapper drops.
    private func ensureStorage() -> Self {
        if storage == nil { Storage.set(objcObject, ConnectionStorage()) }
        return self
    }

    @ObjCMethod("init") func initialize() -> Self { ensureStorage() }

    /// macOS's: no service of the name runs here, so nothing answers.
    @ObjCMethod("initWithServiceName:")
    func initialize(serviceName: UnsafeMutableRawPointer?) -> Self {
        let result = ensureStorage()
        storage?.serviceName = Strings.value(of: serviceName)
        return result
    }

    /// A connection to the listener whose endpoint it is, made when this end
    /// is resumed and the listener too.
    @ObjCMethod("initWithListenerEndpoint:")
    func initialize(endpoint: UnsafeMutableRawPointer?) -> Self {
        let result = ensureStorage()
        storage?.endpoint = endpoint.map { ObjCObject($0) }
        storage?.listener = NSXPCListenerEndpoint.listener(of: endpoint)
        return result
    }

    @ObjCMethod("initWithMachServiceName:options:")
    func initialize(machService: UnsafeMutableRawPointer?, options: UInt) -> Self {
        let result = ensureStorage()
        storage?.serviceName = Strings.value(of: machService)
        return result
    }

    @ObjCMethod("serviceName") func serviceName() -> String? { storage?.serviceName }
    @ObjCMethod("endpoint") func endpoint() -> UnsafeMutableRawPointer? { storage?.endpoint?.id }

    @ObjCMethod("_queue")
    func callbackQueue() -> UnsafeMutableRawPointer? {
        ObjC.autorelease(ObjC.retain(storage?.callbackQueue?.id))
    }

    @ObjCMethod("_setQueue:")
    func setCallbackQueue(_ queue: UnsafeMutableRawPointer?) {
        guard let queue else { Exceptions.raise(name: "NSInvalidArgumentException", reason: "An XPC connection requires a nonnull queue.") }
        storage?.setCallbackQueue(queue)
    }

    @ObjCClassMethod("currentConnection")
    static func currentConnection(_ cls: ObjCClass) -> UnsafeMutableRawPointer? {
        #if arch(x86_64)
        return NamedXPC.currentConnection
        #else
        return nil
        #endif
    }

    @ObjCMethod("remoteObjectInterface")
    func remoteObjectInterface() -> UnsafeMutableRawPointer? { storage?.remoteInterface }

    @ObjCMethod("setRemoteObjectInterface:")
    func setRemoteObjectInterface(_ interface: UnsafeMutableRawPointer?) {
        guard let storage else { return }
        storage.replace(&storage.remoteInterface, with: interface)
    }

    @ObjCMethod("exportedInterface")
    func exportedInterface() -> UnsafeMutableRawPointer? { storage?.exportedInterface }

    @ObjCMethod("setExportedInterface:")
    func setExportedInterface(_ interface: UnsafeMutableRawPointer?) {
        guard let storage else { return }
        storage.replace(&storage.exportedInterface, with: interface)
    }

    @ObjCMethod("exportedObject")
    func exportedObject() -> UnsafeMutableRawPointer? { storage?.exportedObject }

    @ObjCMethod("setExportedObject:")
    func setExportedObject(_ object: UnsafeMutableRawPointer?) {
        guard let storage else { return }
        storage.replace(&storage.exportedObject, with: object)
    }

    @ObjCMethod("interruptionHandler")
    func interruptionHandler() -> UnsafeMutableRawPointer? { storage?.interruptionHandler }

    @ObjCMethod("setInterruptionHandler:")
    func setInterruptionHandler(_ handler: UnsafeMutableRawPointer?) {
        guard let storage else { return }
        storage.replace(&storage.interruptionHandler, with: handler.flatMap { ObjC.retainBlock($0) })
    }

    @ObjCMethod("invalidationHandler")
    func invalidationHandler() -> UnsafeMutableRawPointer? { storage?.invalidationHandler }

    @ObjCMethod("setInvalidationHandler:")
    func setInvalidationHandler(_ handler: UnsafeMutableRawPointer?) {
        guard let storage else { return }
        storage.replace(&storage.invalidationHandler, with: handler.flatMap { ObjC.retainBlock($0) })
    }

    @ObjCMethod("remoteObjectProxy")
    func remoteObjectProxy() -> UnsafeMutableRawPointer? {
        storage.flatMap { PerryXPCProxy.make(for: $0) }
    }

    @ObjCMethod("remoteObjectProxyWithErrorHandler:")
    func remoteObjectProxy(errorHandler: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
        storage.flatMap { PerryXPCProxy.make(for: $0, errorHandler: errorHandler) }
    }

    @ObjCMethod("synchronousRemoteObjectProxyWithErrorHandler:")
    func synchronousRemoteObjectProxy(errorHandler: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
        storage.flatMap { PerryXPCProxy.make(for: $0, errorHandler: errorHandler, synchronous: true) }
    }

    /// Connects an endpoint's connection to its listener, once both are resumed.
    @ObjCMethod("resume")
    func resume() {
        guard let storage, !storage.resumed, !storage.invalidated else { return }
        storage.resumed = true
        #if arch(x86_64)
        if storage.serviceName != nil { _ = storage.namedStream }
        #endif
        guard let listener = storage.listener else { return }
        if listener.resumed {
            NSXPCListener.accept(objcObject, listener)
        } else {
            listener.pending.append(ObjCObject(objcObject))
        }
    }

    @ObjCMethod("activate") func activate() { resume() }
    @ObjCMethod("suspend") func suspend() {}

    /// Calls the block once the messages sent before it are: they all are,
    /// as they are delivered as they are sent, so on a background queue now.
    @ObjCMethod("scheduleSendBarrierBlock:")
    func scheduleSendBarrierBlock(_ block: UnsafeMutableRawPointer?) {
        guard let block = block.flatMap({ ObjC.retainBlock($0) }).map({ ObjCObject(objCOwned: $0) }) else { return }
        let deliver = {
            Blocks.invoke(block.id, as: (@convention(c) (id) -> Void).self)(block.id)
        }
        if storage?.deliverOnQueue(deliver) != true { ItemProviderQueue.background(deliver) }
    }

    @ObjCMethod("auditSessionIdentifier") func auditSessionIdentifier() -> Int32 { 0 }
    @ObjCMethod("auditToken") func auditToken() -> Int { 0 }

    /// Ask the launcher whether it attested the guest on this connection.
    @ObjCMethod("valueForEntitlement:")
    func valueForEntitlement(_ entitlement: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
        #if arch(x86_64)
        if let name = Strings.value(of: entitlement), let peer = storage?.namedStream?.credentials {
            return NamedXPCEntitlements.value(name, forPeer: peer.0)
        }
        #endif
        return nil
    }

    @ObjCMethod("processIdentifier") func processIdentifier() -> Int32 {
        #if arch(x86_64)
        if let peer = storage?.namedStream?.credentials { return peer.0 }
        #endif
        return getpid()
    }
    @ObjCMethod("effectiveUserIdentifier") func effectiveUserIdentifier() -> UInt32 {
        #if arch(x86_64)
        if let peer = storage?.namedStream?.credentials { return peer.1 }
        #endif
        return geteuid()
    }
    @ObjCMethod("effectiveGroupIdentifier") func effectiveGroupIdentifier() -> UInt32 {
        #if arch(x86_64)
        if let peer = storage?.namedStream?.credentials { return peer.2 }
        #endif
        return getegid()
    }

    @ObjCMethod("invalidate")
    func invalidate() {
        guard let storage, !storage.invalidated else { return }
        storage.invalidated = true
        #if arch(x86_64)
        storage.closeNamedStream()
        #endif
        storage.listener?.pending.removeAll { $0.id == objcObject }
        if let handler = storage.invalidationHandler {
            let block = ObjCObject(handler)
            let deliver = { Blocks.invoke(block.id, as: (@convention(c) (id) -> Void).self)(block.id) }
            if !storage.deliverOnQueue(deliver) { deliver() }
        }
    }

    @ObjCMethod("dealloc")
    func dealloc() {
        if let storage {
            #if arch(x86_64)
            storage.closeNamedStream()
            #endif
            storage.peer?.peer = nil
            storage.peer = nil
            for old in [storage.remoteInterface, storage.exportedInterface, storage.exportedObject,
                        storage.interruptionHandler, storage.invalidationHandler, storage.acceptedPeer] {
                if let old { ObjC.release(old) }
            }
        }
        Storage.set(objcObject, nil)
        ObjC.superDealloc(objcObject, from: NSXPCConnection.connectionClass)
    }
}

/// A listener's state, which its endpoints share.
final class ListenerStorage {
    /// The listener, unretained: its endpoints may outlive it.
    var object: id?
    /// Unretained, as the property is weak.
    var delegate: id?
    var resumed = false
    var invalidated = false
    #if arch(x86_64)
    var serviceName: String?
    var namedListener: NamedXPCListener?
    #endif
    /// Connections to an endpoint, resumed before the listener was.
    var pending: [ObjCObject] = []
}

/// Anonymous listeners join endpoints in this process. Named Mach service
/// listeners accept connections from other Perry processes.
@ObjCClass("NSXPCListener")
public class NSXPCListener: NSObject {
    nonisolated(unsafe) static var listenerClass: Class!

    override public class func didDefineObjCClass(_ cls: ObjCClass) {
        NSObject.registerObjCCategoryStorageAllocated(cls)
        listenerClass = cls.storage
    }

    var storage: ListenerStorage {
        if let storage = Storage.get(objcObject, as: ListenerStorage.self) { return storage }
        let storage = ListenerStorage()
        storage.object = objcObject
        Storage.set(objcObject, storage)
        return storage
    }

    private static func make(_ cls: ObjCClass) -> UnsafeMutableRawPointer? {
        guard let object = Storage.allocate(cls.pointer) else { return nil }
        let storage = ListenerStorage()
        storage.object = object
        Storage.set(object, storage)
        return ObjC.autorelease(object)
    }

    @ObjCClassMethod("anonymousListener")
    static func anonymous(_ cls: ObjCClass) -> UnsafeMutableRawPointer? { make(cls) }

    @ObjCClassMethod("serviceListener")
    static func service(_ cls: ObjCClass) -> UnsafeMutableRawPointer? { make(cls) }

    @ObjCMethod("init")
    func initialize() -> Self {
        _ = storage
        return self
    }

    @ObjCMethod("initWithMachServiceName:")
    func initialize(name: UnsafeMutableRawPointer?) -> Self {
        #if arch(x86_64)
        storage.serviceName = Strings.value(of: name)
        #else
        _ = storage
        #endif
        return self
    }

    @ObjCMethod("delegate") func delegate() -> UnsafeMutableRawPointer? { storage.delegate }
    @ObjCMethod("setDelegate:") func setDelegate(_ delegate: UnsafeMutableRawPointer?) { storage.delegate = delegate }

    /// A new endpoint each time, as on Darwin, each its own (not equal to another).
    @ObjCMethod("endpoint")
    func endpoint() -> UnsafeMutableRawPointer? { NSXPCListenerEndpoint.make(for: storage) }

    /// Accepts the connections made to its endpoints meanwhile.
    @ObjCMethod("resume")
    func resume() {
        let storage = self.storage
        guard !storage.resumed, !storage.invalidated else { return }
        storage.resumed = true
        #if arch(x86_64)
        NSXPCListener.resumeNamed(storage)
        #endif
        let pending = storage.pending
        storage.pending = []
        for connection in pending { NSXPCListener.accept(connection.id, storage) }
    }

    @ObjCMethod("activate") func activate() { resume() }
    @ObjCMethod("suspend") func suspend() {
        storage.resumed = false
        #if arch(x86_64)
        storage.namedListener?.invalidate()
        storage.namedListener = nil
        #endif
    }

    @ObjCMethod("invalidate")
    func invalidate() {
        let storage = self.storage
        storage.invalidated = true
        suspend()
        let pending = storage.pending
        storage.pending = []
        for connection in pending { _ = ObjC.send(connection.id, ObjC.selector("invalidate")) }
    }

    /// Makes the listener's end of a connection and asks the delegate to
    /// accept it: if it does, the two ends are joined (the client's keeps
    /// the listener's); if not, or there is no delegate, the client's end
    /// is invalidated.
    static func accept(_ client: id, _ listener: ListenerStorage) {
        guard let clientStorage = Storage.get(client, as: ConnectionStorage.self), !clientStorage.invalidated else { return }
        guard !listener.invalidated, let listenerObject = listener.object, let delegate = listener.delegate,
              let server = NSXPCConnection.create(), let serverStorage = Storage.get(server, as: ConnectionStorage.self) else {
            _ = ObjC.send(client, ObjC.selector("invalidate"))
            return
        }
        guard shouldAccept(listenerObject, delegate, server) else {
            ObjC.release(server)
            _ = ObjC.send(client, ObjC.selector("invalidate"))
            return
        }
        clientStorage.peer = serverStorage
        serverStorage.peer = clientStorage
        if let old = clientStorage.acceptedPeer { ObjC.release(old) }
        clientStorage.acceptedPeer = server
    }

    private static func shouldAccept(_ listener: id, _ delegate: id, _ server: id) -> Bool {
        let selector = ObjC.selector("listener:shouldAcceptNewConnection:")
        typealias ShouldAccept = @convention(c) (id?, SEL, id?, id?) -> Bool
        return ObjC.sendBool(delegate, ObjC.selector("respondsToSelector:"), UnsafeMutableRawPointer(mutating: selector))
            && unsafeBitCast(ObjC.msgSend, to: ShouldAccept.self)(delegate, selector, listener, server)
    }

    #if arch(x86_64)
    private static func resumeNamed(_ storage: ListenerStorage) {
        guard let name = storage.serviceName, let listener = NamedXPCListener(name) else { return }
        storage.namedListener = listener
        listener.start { [weak storage] stream in
            acceptNamed(storage, stream)
        }
    }

    private static func acceptNamed(_ storage: ListenerStorage?, _ stream: NamedXPCStream) {
        guard let storage, let listener = storage.object, let delegate = storage.delegate,
              let server = NSXPCConnection.create() else { return }
        let connection = ObjCObject(objCOwned: server)
        guard let serverStorage = Storage.get(server, as: ConnectionStorage.self) else { return }
        serverStorage.attach(stream)
        guard shouldAccept(listener, delegate, server) else {
            stream.invalidate()
            return
        }
        NamedXPC.serve(connection, stream)
    }
    #endif

    @ObjCMethod("dealloc")
    func dealloc() {
        if let storage = Storage.get(objcObject, as: ListenerStorage.self) {
            #if arch(x86_64)
            storage.namedListener?.invalidate()
            #endif
            storage.object = nil
            storage.invalidated = true
            storage.pending = []
        }
        Storage.set(objcObject, nil)
        ObjC.superDealloc(objcObject, from: NSXPCListener.listenerClass)
    }
}

// MARK: - Extension contexts

private let contextLock = XPCLock()
nonisolated(unsafe) private var contextConnections: [UInt: id] = [:]

/// What an extension and the app that hosts it share, one on each side:
/// the context gives the connection to the other.
@ObjCClass("NSExtensionContext")
open class NSExtensionContext: NSObject {
    nonisolated(unsafe) static var contextClass: Class!

    override public class func didDefineObjCClass(_ cls: ObjCClass) {
        contextClass = cls.storage
    }

    static func setConnection(_ connection: id?, of context: id) {
        contextLock.with {
            if let old = contextConnections[UInt(bitPattern: context)] { ObjC.release(old) }
            contextConnections[UInt(bitPattern: context)] = connection.flatMap { ObjC.retain($0) }
        }
    }

    @ObjCMethod("_auxiliaryConnection")
    func auxiliaryConnection() -> UnsafeMutableRawPointer? {
        contextLock.with { contextConnections[UInt(bitPattern: objcObject)] }
    }

    @ObjCClassMethod("_extensionAuxiliaryHostProtocol")
    static func auxiliaryHostProtocol(_ cls: ObjCClass) -> UnsafeMutableRawPointer? { nil }

    @ObjCClassMethod("_extensionAuxiliaryVendorProtocol")
    static func auxiliaryVendorProtocol(_ cls: ObjCClass) -> UnsafeMutableRawPointer? { nil }

    @ObjCMethod("inputItems")
    func inputItems() -> UnsafeMutableRawPointer? {
        send(classNamed("NSArray"), "array")
    }

    @ObjCMethod("completeRequestReturningItems:completionHandler:")
    func completeRequest(items: UnsafeMutableRawPointer?, completion: UnsafeMutableRawPointer?) {
        guard let completion else { return }
        Blocks.invoke(completion, as: (@convention(c) (id, Bool) -> Void).self)(completion, true)
    }

    @ObjCMethod("cancelRequestWithError:")
    func cancelRequest(error: UnsafeMutableRawPointer?) {}

    /// Asks the host app to open the URL: the app is the host here, so
    /// UIApplication opens it, when there is one; else the handler is told
    /// it wasn't opened.
    @ObjCMethod("openURL:completionHandler:")
    func openURL(_ url: UnsafeMutableRawPointer?, completionHandler: UnsafeMutableRawPointer?) {
        let selector = ObjC.selector("openURL:options:completionHandler:")
        if let url, let application = ObjC.send(classNamed("UIApplication"), ObjC.selector("sharedApplication")),
           ObjC.sendBool(application, ObjC.selector("respondsToSelector:"), UnsafeMutableRawPointer(mutating: selector)) {
            typealias Open = @convention(c) (id?, SEL, id?, id?, id?) -> Void
            let options = send(classNamed("NSDictionary"), "dictionary")
            unsafeBitCast(ObjC.msgSend, to: Open.self)(application, selector, url, options, completionHandler)
            return
        }
        guard let handler = completionHandler.flatMap({ ObjC.retainBlock($0) }).map({ ObjCObject(objCOwned: $0) }) else { return }
        ItemProviderQueue.background {
            Blocks.invoke(handler.id, as: (@convention(c) (id, Bool) -> Void).self)(handler.id, false)
        }
    }

    @ObjCMethod("dealloc")
    func dealloc() {
        NSExtensionContext.setConnection(nil, of: objcObject)
        contextLock.with { _ = contextConnections.removeValue(forKey: UInt(bitPattern: objcObject)) }
        ObjC.superDealloc(objcObject, from: NSExtensionContext.contextClass)
    }
}

// MARK: - Extensions

/// The extension a bundle in the app's PlugIns is.
final class ExtensionStorage {
    var identifier: String
    /// The NSBundle, retained.
    var bundle: id
    /// The bundle's NSExtension Info.plist entry, retained.
    var attributes: id?
    /// The contexts the app's side of each request holds, by request.
    var requests: [String: id] = [:]
    var blocks: [String: id] = [:]

    init(identifier: String, bundle: id, attributes: id?) {
        self.identifier = identifier
        self.bundle = bundle
        self.attributes = attributes
    }

    deinit {
        ObjC.release(bundle)
        if let attributes { ObjC.release(attributes) }
        for context in requests.values { ObjC.release(context) }
        for block in blocks.values { ObjC.release(block) }
    }
}

/// A request's completion, given to the main queue.
private final class RequestCompletion {
    let block: id
    let identifier: id

    init(_ block: id, _ identifier: id) {
        self.block = ObjC.retainBlock(block) ?? block
        self.identifier = ObjC.retain(identifier) ?? identifier
    }

    deinit {
        ObjC.release(block)
        ObjC.release(identifier)
    }
}

@ObjCClass("NSExtension")
public class NSExtension: NSObject {
    nonisolated(unsafe) static var extensionClass: Class!

    override public class func didDefineObjCClass(_ cls: ObjCClass) {
        NSObject.registerObjCCategoryStorageAllocated(cls)
        extensionClass = cls.storage
    }

    var storage: ExtensionStorage? { Storage.get(objcObject, as: ExtensionStorage.self) }

    @ObjCClassMethod("extensionInfoForCurrentProcess")
    static func extensionInfoForCurrentProcess() -> UnsafeMutableRawPointer? {
        guard let bundle = NSBundle.mainBundle(), let info = send(bundle, "infoDictionary") else { return nil }
        return entry(info, "NSExtension")
    }

    /// The extension that an app bundle at `path` is, if it names one.
    private static func make(path: String) -> id? {
        let pathString = Strings.make(path)
        defer { ObjC.release(pathString) }
        guard let bundle = send(classNamed("NSBundle"), "bundleWithPath:", pathString) else { return nil }
        guard let info = send(bundle, "infoDictionary"), let attributes = entry(info, "NSExtension") else { return nil }
        let identifier = send(bundle, "bundleIdentifier").flatMap { Strings.value(of: $0) } ?? path
        guard let object = Storage.allocate(UnsafeMutableRawPointer(extensionClass)) else { return nil }
        Storage.set(object, ExtensionStorage(identifier: identifier, bundle: ObjC.retain(bundle) ?? bundle,
                                             attributes: ObjC.retain(attributes)))
        return object
    }

    /// The bundles of the app's PlugIns folder.
    private static func plugInPaths() -> [String] {
        guard let main = send(classNamed("NSBundle"), "mainBundle"),
              let folder = send(main, "builtInPlugInsPath").flatMap({ Strings.value(of: $0) }),
              let names = try? FileManager.default.contentsOfDirectory(atPath: folder) else { return [] }
        return names.sorted().filter { $0.hasSuffix(".appex") }.map { folder + "/" + $0 }
    }

    @ObjCClassMethod("extensionWithIdentifier:error:")
    static func extensionWith(_ cls: ObjCClass, identifier: String, error: UnsafeMutablePointer<id?>?) -> UnsafeMutableRawPointer? {
        for path in plugInPaths() {
            guard let object = make(path: path) else { continue }
            if (Storage.get(object, as: ExtensionStorage.self)?.identifier) == identifier { return ObjC.autorelease(object) }
            ObjC.release(object)
        }
        error?.pointee = Errors.autoreleased(domain: Strings.autoreleased("NSCocoaErrorDomain"), code: 4,
                                              description: "The extension \(identifier) could not be found.")
        return nil
    }

    /// Calls the completion with the extension, or an error, as the real
    /// one does once it has looked.
    @ObjCClassMethod("extensionWithURL:completion:")
    static func extensionWith(_ cls: ObjCClass, url: UnsafeMutableRawPointer, completion: UnsafeMutableRawPointer) {
        let path = send(url, "path").flatMap { Strings.value(of: $0) } ?? ""
        let object = make(path: path)
        typealias Completion = @convention(c) (id, id?, id?) -> Void
        let error = object == nil
            ? Errors.autoreleased(domain: Strings.autoreleased("NSCocoaErrorDomain"), code: 4,
                                  description: "There is no extension at \(path).")
            : nil
        Blocks.invoke(completion, as: Completion.self)(completion, object.flatMap { ObjC.autorelease($0) }, error)
    }

    @ObjCMethod("identifier") func identifier() -> String? { storage?.identifier }

    @ObjCMethod("_extensionBundle")
    func extensionBundle() -> UnsafeMutableRawPointer? { storage.map { $0.bundle } }

    @ObjCMethod("_plugIn") func plugIn() -> UnsafeMutableRawPointer? { nil }

    @ObjCMethod("setRequestCompletionBlock:") func setRequestCompletionBlock(_ block: UnsafeMutableRawPointer?) {}
    @ObjCMethod("setRequestCancellationBlock:") func setRequestCancellationBlock(_ block: UnsafeMutableRawPointer?) {}
    @ObjCMethod("setRequestInterruptionBlock:") func setRequestInterruptionBlock(_ block: UnsafeMutableRawPointer?) {}
    @ObjCMethod("cancelExtensionRequestWithIdentifier:") func cancelExtensionRequest(_ identifier: UnsafeMutableRawPointer?) {}
    @ObjCMethod("_kill:") func kill(_ signal: Int32) {}

    private func contextClass(_ key: String) -> id? {
        guard let storage, let name = entry(storage.attributes, key).flatMap({ Strings.value(of: $0) }) else { return nil }
        return classNamed(name)
    }

    /// Starts a request: loads the extension, makes its context and the
    /// app's, joins their connections and hands the extension's context to
    /// its request handler. The app learns of the request's identifier on
    /// the main queue.
    @ObjCMethod("beginExtensionRequestWithOptions:inputItems:completion:")
    func beginExtensionRequest(options: Int, inputItems: UnsafeMutableRawPointer?, completion: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
        beginRequest(completion: completion)
    }

    @ObjCMethod("beginExtensionRequestWithInputItems:completion:")
    func beginExtensionRequest(inputItems: UnsafeMutableRawPointer?, completion: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
        beginRequest(completion: completion)
    }

    private func beginRequest(completion: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
        guard let storage else { return nil }
        _ = send(storage.bundle, "load")
        let base = classNamed("NSExtensionContext")
        let vendorClass = contextClass("NSExtensionContextClass") ?? base
        let hostClass = contextClass("NSExtensionContextHostClass") ?? base
        guard let vendorContext = send(send(vendorClass, "alloc"), "init"),
              let hostContext = send(send(hostClass, "alloc"), "init"),
              let hostConnection = NSXPCConnection.create(), let vendorConnection = NSXPCConnection.create(),
              let host = Storage.get(hostConnection, as: ConnectionStorage.self),
              let vendor = Storage.get(vendorConnection, as: ConnectionStorage.self) else { return nil }

        // The app's end speaks the extension's protocol and serves its own.
        host.replace(&host.remoteInterface, with: send(vendorClass, "_extensionAuxiliaryVendorProtocol"))
        host.replace(&host.exportedInterface, with: send(hostClass, "_extensionAuxiliaryHostProtocol"))
        host.replace(&host.exportedObject, with: hostContext)
        vendor.replace(&vendor.remoteInterface, with: send(hostClass, "_extensionAuxiliaryHostProtocol"))
        vendor.replace(&vendor.exportedInterface, with: send(vendorClass, "_extensionAuxiliaryVendorProtocol"))
        vendor.replace(&vendor.exportedObject, with: vendorContext)
        host.peer = vendor
        vendor.peer = host
        NSExtensionContext.setConnection(hostConnection, of: hostContext)
        NSExtensionContext.setConnection(vendorConnection, of: vendorContext)

        let identifier = send(classNamed("NSUUID"), "UUID")
        let key = identifier.flatMap { send($0, "UUIDString") }.flatMap { Strings.value(of: $0) } ?? UUID().uuidString
        storage.requests[key] = hostContext

        // The extension's request handler is told, as its process would be.
        if let handlerClass = contextClass("NSExtensionPrincipalClass") ?? send(storage.bundle, "principalClass"),
           let handler = send(send(handlerClass, "alloc"), "init") {
            _ = send(handler, "beginRequestWithExtensionContext:", vendorContext)
            storage.blocks[key] = handler
        }

        if let completion, let identifier, let queue = Dispatch.mainQueue, let async = Dispatch.async {
            let context = Unmanaged.passRetained(RequestCompletion(completion, identifier)).toOpaque()
            async(queue, context) { context in
                guard let context else { return }
                let request = Unmanaged<RequestCompletion>.fromOpaque(context).takeRetainedValue()
                Blocks.invoke(request.block, as: (@convention(c) (id, id, id?) -> Void).self)(request.block, request.identifier, nil)
            }
        }
        return identifier
    }

    @ObjCMethod("_extensionContextForUUID:")
    func extensionContext(forUUID uuid: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
        guard let storage, let uuid,
              let key = send(uuid, "UUIDString").flatMap({ Strings.value(of: $0) }),
              let context = storage.requests[key] else { return nil }
        return context
    }

    @ObjCMethod("dealloc")
    func dealloc() {
        Storage.set(objcObject, nil)
        ObjC.superDealloc(objcObject, from: NSExtension.extensionClass)
    }
}

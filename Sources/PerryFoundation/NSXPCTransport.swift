import CPerryFoundation
import FoundationEssentials
import Glibc
import PerryObjCInterop

#if arch(x86_64)
/// A local named XPC connection carries one outstanding request in each client
/// stream. Each peer derives its argument types from its own interface.
final class NamedXPCStream {
    private let descriptor: Int32
    private let requestLock = XPCLock()
    private let writeLock = XPCLock()
    static let maximumFrame = 16 * 1024 * 1024

    init(_ descriptor: Int32) { self.descriptor = descriptor }
    deinit { close(descriptor) }
    func invalidate() { _ = shutdown(descriptor, Int32(SHUT_RDWR)) }

    var credentials: (Int32, UInt32, UInt32)? {
        var pid: Int32 = 0
        var uid: UInt32 = 0, gid: UInt32 = 0
        return perry_xpc_peer(descriptor, &pid, &uid, &gid) ? (pid, uid, gid) : nil
    }

    private func receive(_ count: Int) -> Data? {
        var data = Data(count: count)
        let complete = data.withUnsafeMutableBytes { bytes in
            var offset = 0
            while offset < count {
                let length = recv(descriptor, bytes.baseAddress! + offset, count - offset, 0)
                if length < 0 && errno == EINTR { continue }
                guard length > 0 else { return false }
                offset += length
            }
            return true
        }
        return complete ? data : nil
    }

    private func send(_ data: Data) -> Bool {
        data.withUnsafeBytes { bytes in
            var offset = 0
            while offset < bytes.count {
                let length = Glibc.send(descriptor, bytes.baseAddress! + offset, bytes.count - offset, Int32(MSG_NOSIGNAL))
                if length < 0 && errno == EINTR { continue }
                guard length > 0 else { return false }
                offset += length
            }
            return true
        }
    }

    func read<Message: Decodable>(_ type: Message.Type) -> Message? {
        guard let prefix = receive(4) else { return nil }
        let size = Int(prefix.withUnsafeBytes { UInt32(littleEndian: $0.loadUnaligned(as: UInt32.self)) })
        guard (1...Self.maximumFrame).contains(size), let body = receive(size) else { return nil }
        return try? JSONDecoder().decode(type, from: body)
    }

    func write<Message: Encodable>(_ message: Message) -> Bool {
        guard let body = try? JSONEncoder().encode(message), body.count <= Self.maximumFrame else { return false }
        var size = UInt32(body.count).littleEndian
        return writeLock.with {
            let sent = withUnsafeBytes(of: &size) { send(Data($0)) } && send(body)
            if !sent { invalidate() }
            return sent
        }
    }

    func request<Request: Encodable, Response: Decodable>(_ call: Request, response: Response.Type,
                                                          timeoutSeconds: Int = 30) -> Response? {
        requestLock.with {
            guard write(call) else { return nil }
            var timeout = timeval(tv_sec: timeoutSeconds, tv_usec: 0)
            _ = setsockopt(descriptor, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
            guard let result = read(response) else {
                invalidate()
                return nil
            }
            return result
        }
    }
}

/// A launcher can supply an inherited socket to attest the guests it starts.
/// Neither the process name nor a claim sent by an XPC peer grants entitlements.
enum NamedXPCEntitlements {
    private struct Query: Encodable {
        let pid: Int32
        let name: String
    }

    nonisolated(unsafe) private static let verifier: NamedXPCStream? = {
        guard let setting = getenv("PERRY_XPC_ENTITLEMENT_FD"),
              let descriptor = Int32(String(cString: setting)), descriptor >= 3,
              perry_xpc_peer(descriptor, nil, nil, nil) else { return nil }
        var launcher: Int32 = 0
        guard perry_xpc_peer(descriptor, &launcher, nil, nil), launcher == getppid() else { return nil }
        guard fcntl(descriptor, F_SETFD, FD_CLOEXEC) == 0 else { return nil }
        return NamedXPCStream(descriptor)
    }()

    static func value(_ name: String, forPeer pid: Int32) -> id? {
        guard pid > 0, name.utf8.count <= 1024,
              let value = verifier?.request(Query(pid: pid, name: name), response: NamedXPCValue.self, timeoutSeconds: 3),
              let pointer = value.word(type: "@") else { return nil }
        return UnsafeMutableRawPointer(bitPattern: pointer)
    }
}

final class NamedXPCListener {
    private let descriptor: Int32

    init?(_ name: String) {
        descriptor = perry_xpc_listen(name)
        if descriptor < 0 { return nil }
    }

    deinit { close(descriptor) }
    func invalidate() { _ = shutdown(descriptor, Int32(SHUT_RDWR)) }

    func start(_ accept: @escaping (NamedXPCStream) -> Void) {
        ItemProviderQueue.background { [self] in
            while true {
                let socket = perry_xpc_accept(descriptor)
                if socket < 0 && errno == EINTR { continue }
                guard socket >= 0 else { break }
                let stream = NamedXPCStream(socket)
                ItemProviderQueue.background { accept(stream) }
            }
        }
    }
}

struct NamedXPCRequest: Codable {
    let selector: String
    let arguments: [NamedXPCValue]
}

enum NamedXPCResponse: Codable {
    case reply([NamedXPCValue])
    case failure
}

private enum NamedXPCDispatchData {
    private typealias Create = @convention(c) (UnsafeRawPointer?, Int, id?, id?) -> id?

    private static let create: Create? = {
        BundleLoading.lookupSymbol?("/usr/lib/system/libdispatch.dylib", "_dispatch_data_create")
            .map { unsafeBitCast($0, to: Create.self) }
    }()

    static func bytes(_ object: id) -> Data? {
        let length = ObjC.sendUInt(object, ObjC.selector("length"))
        guard length <= NamedXPCStream.maximumFrame else { return nil }
        if length == 0 { return Data() }
        guard let bytes = ObjC.sendPointer(object, ObjC.selector("bytes")) else { return nil }
        return Data(bytes: bytes, count: Int(length))
    }

    static func object(_ data: Data) -> id? {
        data.withUnsafeBytes { bytes in
            ObjC.autorelease(create?(bytes.baseAddress, bytes.count, nil, nil))
        }
    }
}

enum NamedXPCValue: Codable {
    case integer(UInt64)
    case plist(Data)
    case error(String, Int, Data?)
    case dispatchData(Data)
    case array([NamedXPCValue])
    case dictionary([String: NamedXPCValue])
    case null
    case nullObject

    init?(_ word: UInt, type: String, depth: Int = 0) {
        guard let code = type.drop(while: { "rnNoORVAj".contains($0) }).first else { return nil }
        if "cCBsSiIlLqQ".contains(code) {
            self = .integer(UInt64(word))
            return
        }
        guard code == "@", depth < 32 else { return nil }
        guard let object = UnsafeMutableRawPointer(bitPattern: word) else {
            self = .null
            return
        }
        if Nulls.isNull(object) {
            self = .nullObject
        } else if let error = Errors.parts(object), let domain = Strings.value(of: error.domain) {
            let info = PropertyLists.value(error.userInfo).map { Data(PropertyLists.binary($0)) }
            self = .error(domain, error.code, info)
        } else if let cls = ObjC.getClass("OS_dispatch_data"), ObjC.isKind(object, of: cls) {
            guard let data = NamedXPCDispatchData.bytes(object) else { return nil }
            self = .dispatchData(data)
        } else if ObjC.isKind(object, of: Arrays.arrayClass) {
            var elements: [NamedXPCValue] = []
            for element in Arrays.elements(object) {
                guard let value = NamedXPCValue(UInt(bitPattern: element), type: "@", depth: depth + 1) else { return nil }
                elements.append(value)
            }
            self = .array(elements)
        } else if ObjC.isKind(object, of: Dictionaries.dictionaryClass) {
            var entries: [String: NamedXPCValue] = [:]
            for (key, element) in Dictionaries.entries(object) {
                guard let name = Strings.value(of: key),
                      let value = NamedXPCValue(UInt(bitPattern: element), type: "@", depth: depth + 1) else { return nil }
                entries[name] = value
            }
            self = .dictionary(entries)
        } else if let value = PropertyLists.value(object) {
            self = .plist(Data(PropertyLists.binary(value)))
        } else {
            return nil
        }
    }

    func word(type: String, depth: Int = 0) -> UInt? {
        let encoding = type.drop(while: { "rnNoORVAj".contains($0) })
        guard let code = encoding.first else { return nil }
        if "cCBsSiIlLqQ".contains(code), case .integer(let value) = self { return UInt(exactly: value) }
        guard code == "@", !encoding.hasPrefix("@?"), depth < 32 else { return nil }
        let object: id?
        switch self {
        case .integer: return nil
        case .null: return 0
        case .nullObject: object = Nulls.null
        case .plist(let data): object = Self.plistObject(data)
        case .dispatchData(let data): object = NamedXPCDispatchData.object(data)
        case .array(let values):
            var elements: [id] = []
            for value in values {
                guard let word = value.word(type: "@", depth: depth + 1),
                      let element = UnsafeMutableRawPointer(bitPattern: word) else { return nil }
                elements.append(element)
            }
            object = Arrays.autoreleased(elements)
        case .dictionary(let values):
            var entries: [(key: id, value: id)] = []
            for (key, value) in values {
                guard let word = value.word(type: "@", depth: depth + 1),
                      let element = UnsafeMutableRawPointer(bitPattern: word) else { return nil }
                entries.append((Strings.autoreleased(key), element))
            }
            object = Dictionaries.autoreleased(entries)
        case .error(let domain, let code, let data):
            object = ObjC.autorelease(Errors.make(domain: Strings.autoreleased(domain), code: code,
                                                 userInfo: data.flatMap(Self.plistObject)))
        }
        guard let object else { return nil }
        if encoding.hasPrefix("@\""), let end = encoding.dropFirst(2).firstIndex(of: "\"") {
            let name = encoding.dropFirst(2)[..<end].prefix { $0 != "<" }
            if !name.isEmpty {
                guard let cls = String(name).withCString({ ObjC.getClass($0) }), ObjC.isKind(object, of: cls) else { return nil }
            }
        }
        return UInt(bitPattern: object)
    }

    private static func plistObject(_ data: Data) -> id? {
        guard let (value, _) = PropertyLists.parse(Array(data)) else { return nil }
        return PropertyLists.object(value, mutability: 0)
    }
}

enum NamedXPC {
    private static let connectionKey: pthread_key_t = {
        var key: pthread_key_t = 0
        precondition(pthread_key_create(&key, nil) == 0)
        return key
    }()

    static var currentConnection: id? { pthread_getspecific(connectionKey) }

    /// Every supported message returns void and has one final reply block.
    /// The block and its type string are never sent: the receiving protocol
    /// provides the block signature and a local block sends its arguments back.
    private struct Method {
        let types: String
        let arguments: [String]
        let replyTypes: String
        let reply: [String]

        init?(_ types: String) {
            guard let signature = MethodSignatureStorage(types), signature.parts.count >= 4,
                  String(cString: signature.parts[0]) == "v" else { return nil }
            let block = String(cString: signature.parts.last!)
            guard block.hasPrefix("@?<"), block.hasSuffix(">") else { return nil }
            let replyTypes = String(block.dropFirst(3).dropLast())
            guard let reply = MethodSignatureStorage(replyTypes), reply.parts.count >= 2,
                  String(cString: reply.parts[0]) == "v", String(cString: reply.parts[1]) == "@?",
                  reply.parts.count - 2 <= 4 else { return nil }
            let arguments = signature.parts.dropFirst(3).dropLast().map { String(cString: $0) }
            let replyArguments = reply.parts.dropFirst(2).map { String(cString: $0) }
            guard (arguments + replyArguments).allSatisfy(Self.supported) else { return nil }
            self.types = types
            self.arguments = arguments
            self.replyTypes = replyTypes
            self.reply = replyArguments
        }

        private static func supported(_ type: String) -> Bool {
            let simple = type.drop(while: { "rnNoORVAj".contains($0) })
            guard let first = simple.first else { return false }
            return "cCBsSiIlLqQ@".contains(first) && !simple.hasPrefix("@?")
        }
    }

    private final class Reply {
        let stream: NamedXPCStream
        let types: [String]
        private let lock = XPCLock()
        private var pending = true

        init(_ stream: NamedXPCStream, _ types: [String]) {
            self.stream = stream
            self.types = types
        }

        func finish(_ response: NamedXPCResponse) {
            lock.with {
                guard pending else { return }
                pending = false
                if !stream.write(response) {
                    _ = stream.write(NamedXPCResponse.failure)
                }
            }
        }

        deinit { finish(.failure) }
    }

    static func call(_ invocation: InvocationStorage, on connection: ConnectionStorage, synchronous: Bool = false) -> Bool {
        guard let rawSelector = invocation.object(at: 1) else { return false }
        let selector = UnsafeRawPointer(rawSelector).assumingMemoryBound(to: CChar.self)
        guard let method = method(connection.remoteInterface, selector),
              invocation.arguments.count == method.arguments.count + 3,
              let block = invocation.object(at: method.arguments.count + 2),
              let stream = connection.namedStream else { return false }
        var arguments: [NamedXPCValue] = []
        for (index, type) in method.arguments.enumerated() {
            let word = invocation.arguments[index + 2].withUnsafeBytes { $0.loadUnaligned(as: UInt.self) }
            guard let value = NamedXPCValue(word, type: type) else { return false }
            arguments.append(value)
        }
        let request = NamedXPCRequest(selector: String(cString: selector), arguments: arguments)
        guard case .reply(let response)? = stream.request(request, response: NamedXPCResponse.self),
              response.count == method.reply.count,
              let signature = MethodSignatures.make(method.replyTypes),
              let reply = NSInvocation.invocation(signature: signature),
              let storage = Invocations.storage(reply) else { return false }
        storage.setObject(block, at: 0)
        for (index, value) in response.enumerated() {
            guard let word = value.word(type: method.reply[index]) else { return false }
            set(word, at: index + 1, in: storage)
        }
        if !synchronous {
            _ = ObjC.send(reply, ObjC.selector("retainArguments"))
            let invocation = ObjCObject(reply)
            if connection.deliverOnQueue({ _ = ObjC.send(invocation.id, ObjC.selector("invoke")) }) { return true }
        }
        _ = ObjC.send(reply, ObjC.selector("invoke"))
        return true
    }

    private static func method(_ interface: id?, _ selector: SEL) -> Method? {
        guard let proto = Storage.get(interface, as: InterfaceStorage.self)?.proto,
              let types = ObjC.extendedProtocolTypes else { return nil }
        let selector = ObjC.registerName(selector)
        return (types(proto, selector, true, true) ?? types(proto, selector, false, true)).flatMap { Method(String(cString: $0)) }
    }

    private static func set(_ word: UInt, at index: Int, in invocation: InvocationStorage) {
        withUnsafeBytes(of: word) { bytes in
            invocation.arguments[index].withUnsafeMutableBytes { $0.copyMemory(from: bytes) }
        }
    }

    static func serve(_ connection: ObjCObject, _ stream: NamedXPCStream) {
        defer { _ = ObjC.send(connection.id, ObjC.selector("invalidate")) }
        while let request = stream.read(NamedXPCRequest.self) {
            let storage = Storage.get(connection.id, as: ConnectionStorage.self)
            let deliver = {
                ObjC.autoreleasepool {
                    let previous = currentConnection
                    pthread_setspecific(connectionKey, connection.id)
                    defer { pthread_setspecific(connectionKey, previous) }
                    guard let target = storage?.exportedObject,
                          invoke(request, target, interface: storage?.exportedInterface, stream: stream) else {
                        _ = stream.write(NamedXPCResponse.failure)
                        return
                    }
                }
            }
            if storage?.deliverOnQueue(deliver) != true { deliver() }
        }
    }

    private static func invoke(_ request: NamedXPCRequest, _ target: id, interface: id?, stream: NamedXPCStream) -> Bool {
        guard request.selector.utf8.count < 1024, !request.selector.utf8.contains(0) else { return false }
        let selector = ObjC.selector(request.selector)
        guard let method = method(interface, selector),
              ObjC.sendBool(target, ObjC.selector("respondsToSelector:"), UnsafeMutableRawPointer(mutating: selector)),
              request.arguments.count == method.arguments.count,
              let signature = MethodSignatures.make(method.types),
              let invocation = NSInvocation.invocation(signature: signature),
              let storage = Invocations.storage(invocation) else { return false }
        storage.setObject(target, at: 0)
        storage.setObject(UnsafeMutableRawPointer(mutating: selector), at: 1)
        for (index, value) in request.arguments.enumerated() {
            guard let word = value.word(type: method.arguments[index]) else { return false }
            set(word, at: index + 2, in: storage)
        }
        let context = Unmanaged.passRetained(Reply(stream, method.reply))
        guard let block = perry_xpc_reply_block(UInt32(method.reply.count), context.toOpaque(), { context, words in
            guard let context else { return }
            let reply = Unmanaged<Reply>.fromOpaque(context).takeUnretainedValue()
            var values: [NamedXPCValue] = []
            for (index, type) in reply.types.enumerated() {
                guard let value = NamedXPCValue(words![index], type: type) else {
                    reply.finish(.failure)
                    return
                }
                values.append(value)
            }
            reply.finish(.reply(values))
        }, { context in
            if let context { Unmanaged<Reply>.fromOpaque(context).release() }
        }) else {
            context.release()
            return false
        }
        defer { ObjC.release(block) }
        storage.setObject(block, at: method.arguments.count + 2)
        _ = ObjC.send(invocation, ObjC.selector("invoke"))
        return true
    }
}
#endif

import Glibc

// What the provider needs of CoreFoundation, from Perry's own provider: data
// for the objects it hands out, strings and property lists for what devices
// answer, and a run loop source to deliver device notifications on the
// thread that asked for them.

public typealias CFRef = UnsafeMutableRawPointer

private let coreFoundation = "/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation"

private func function<T>(_ name: String, as type: T.Type) -> T? {
    darwinSymbol(coreFoundation, name).map { unsafeBitCast($0, to: T.self) }
}

enum CF {
    static let utf8: UInt32 = 0x0800_0100
    /// kCFPropertyListXMLFormat_v1_0.
    static let xmlFormat: Int = 100

    private typealias DataCreate = @convention(c) (CFRef?, UnsafeRawPointer?, Int) -> CFRef?
    private typealias DataBytes = @convention(c) (CFRef?) -> UnsafeRawPointer?
    private typealias DataLength = @convention(c) (CFRef?) -> Int
    private typealias StringCreate = @convention(c) (CFRef?, UnsafePointer<CChar>?, UInt32) -> CFRef?
    private typealias StringGet = @convention(c) (CFRef?, UnsafeMutablePointer<CChar>?, Int, UInt32) -> UInt8
    private typealias PropertyListRead = @convention(c) (CFRef?, CFRef?, Int, UnsafeMutablePointer<Int>?, UnsafeMutablePointer<CFRef?>?) -> CFRef?
    private typealias PropertyListWrite = @convention(c) (CFRef?, CFRef?, Int, Int, UnsafeMutablePointer<CFRef?>?) -> CFRef?
    private typealias Retain = @convention(c) (CFRef?) -> CFRef?
    private typealias Release = @convention(c) (CFRef?) -> Void
    private typealias GetTypeID = @convention(c) (CFRef?) -> Int
    private typealias DictionaryGet = @convention(c) (CFRef?, CFRef?) -> CFRef?

    nonisolated(unsafe) private static let dataCreate = function("_CFDataCreate", as: DataCreate.self)
    nonisolated(unsafe) private static let dataBytes = function("_CFDataGetBytePtr", as: DataBytes.self)
    nonisolated(unsafe) private static let dataLength = function("_CFDataGetLength", as: DataLength.self)
    nonisolated(unsafe) private static let stringCreate = function("_CFStringCreateWithCString", as: StringCreate.self)
    nonisolated(unsafe) private static let stringGet = function("_CFStringGetCString", as: StringGet.self)
    nonisolated(unsafe) private static let propertyListRead = function("_CFPropertyListCreateWithData", as: PropertyListRead.self)
    nonisolated(unsafe) private static let propertyListWrite = function("_CFPropertyListCreateData", as: PropertyListWrite.self)
    nonisolated(unsafe) private static let retainFunction = function("_CFRetain", as: Retain.self)
    nonisolated(unsafe) private static let releaseFunction = function("_CFRelease", as: Release.self)
    nonisolated(unsafe) private static let typeIDFunction = function("_CFGetTypeID", as: GetTypeID.self)
    nonisolated(unsafe) private static let dictionaryGet = function("_CFDictionaryGetValue", as: DictionaryGet.self)

    /// A new CFData of the bytes (+1).
    static func data(_ bytes: [UInt8]) -> CFRef? {
        bytes.withUnsafeBytes { dataCreate?(nil, $0.baseAddress, bytes.count) }
    }

    /// The bytes of a CFData.
    static func bytes(of data: CFRef?) -> [UInt8] {
        guard let data, let pointer = dataBytes?(data), let count = dataLength?(data), count > 0 else { return [] }
        return Array(UnsafeRawBufferPointer(start: pointer, count: count))
    }

    /// A new CFString (+1).
    static func string(_ text: String) -> CFRef? {
        text.withCString { stringCreate?(nil, $0, utf8) }
    }

    /// A CFString's text, or nil if it is not one.
    static func text(of string: CFRef?) -> String? {
        guard let string, let get = stringGet else { return nil }
        var buffer = [CChar](repeating: 0, count: 4096)
        guard get(string, &buffer, buffer.count, utf8) != 0 else { return nil }
        return String(cString: buffer)
    }

    /// The value of a CFDictionary for a key, not retained.
    static func value(in dictionary: CFRef?, for key: CFRef?) -> CFRef? {
        guard let dictionary, let key else { return nil }
        return dictionaryGet?(dictionary, key)
    }

    /// The value of a CFDictionary for a string key, not retained.
    static func value(in dictionary: CFRef?, forKey key: String) -> CFRef? {
        guard let dictionary, let made = string(key) else { return nil }
        defer { release(made) }
        return dictionaryGet?(dictionary, made)
    }

    static func retain(_ object: CFRef?) { _ = retainFunction?(object) }
    static func release(_ object: CFRef?) { releaseFunction?(object) }

    /// A property list from its XML (+1), or nil.
    static func propertyList(xml: [UInt8]) -> CFRef? {
        guard let data = data(xml) else { return nil }
        defer { release(data) }
        return propertyListRead?(nil, data, 0, nil, nil)
    }

    /// A property list as XML, or nil.
    static func xml(of propertyList: CFRef?) -> [UInt8]? {
        guard let propertyList, let data = propertyListWrite?(nil, propertyList, xmlFormat, 0, nil) else { return nil }
        defer { release(data) }
        return bytes(of: data)
    }
}

/// A CFRunLoopSource that calls back on the run loop of the thread that made
/// it, which another thread signals.
final class RunLoopSource: @unchecked Sendable {
    private typealias GetCurrent = @convention(c) () -> CFRef?
    private typealias SourceCreate = @convention(c) (CFRef?, Int, UnsafeMutableRawPointer?) -> CFRef?
    private typealias AddSource = @convention(c) (CFRef?, CFRef?, CFRef?) -> Void
    private typealias SourceCall = @convention(c) (CFRef?) -> Void
    private typealias Perform = @convention(c) (UnsafeMutableRawPointer?) -> Void

    nonisolated(unsafe) private static let getCurrent = function("_CFRunLoopGetCurrent", as: GetCurrent.self)
    nonisolated(unsafe) private static let create = function("_CFRunLoopSourceCreate", as: SourceCreate.self)
    nonisolated(unsafe) private static let add = function("_CFRunLoopAddSource", as: AddSource.self)
    nonisolated(unsafe) private static let remove = function("_CFRunLoopRemoveSource", as: AddSource.self)
    nonisolated(unsafe) private static let signalSource = function("_CFRunLoopSourceSignal", as: SourceCall.self)
    nonisolated(unsafe) private static let invalidate = function("_CFRunLoopSourceInvalidate", as: SourceCall.self)
    nonisolated(unsafe) private static let wake = function("_CFRunLoopWakeUp", as: SourceCall.self)
    /// kCFRunLoopCommonModes, a CFStringRef variable.
    nonisolated(unsafe) private static let commonModes: CFRef? = darwinSymbol(coreFoundation, "_kCFRunLoopCommonModes")
        .flatMap { $0.load(as: CFRef?.self) }

    private let runLoop: CFRef?
    private let source: CFRef?
    private let box: Unmanaged<Box>

    private final class Box {
        let perform: () -> Void
        init(_ perform: @escaping () -> Void) { self.perform = perform }
    }

    /// Calls `perform` on the current thread's run loop after each `signal`.
    init?(perform: @escaping () -> Void) {
        guard let getCurrent = Self.getCurrent, let create = Self.create, let add = Self.add, let modes = Self.commonModes,
              let loop = getCurrent() else { return nil }
        let box = Unmanaged.passRetained(Box(perform))
        // A version 0 CFRunLoopSourceContext: version, info, retain, release,
        // copyDescription, equal, hash, schedule, cancel, perform.
        let call: Perform = { info in
            guard let info else { return }
            Unmanaged<Box>.fromOpaque(info).takeUnretainedValue().perform()
        }
        var context = [Int](repeating: 0, count: 10)
        context[1] = Int(bitPattern: box.toOpaque())
        context[9] = Int(bitPattern: unsafeBitCast(call, to: UnsafeRawPointer.self))
        let made = context.withUnsafeMutableBytes { create(nil, 0, $0.baseAddress) }
        guard let made else {
            box.release()
            return nil
        }
        add(loop, made, modes)
        (runLoop, source, self.box) = (loop, made, box)
    }

    /// Asks the run loop to call `perform`; any thread may.
    func signal() {
        Self.signalSource?(source)
        Self.wake?(runLoop)
    }

    /// Takes the source off the run loop. Idempotent callers only.
    func cancel() {
        if let modes = Self.commonModes { Self.remove?(runLoop, source, modes) }
        Self.invalidate?(source)
        CF.release(source)
        box.release()
    }
}

import Glibc
import PerryInterface
import PerryNetworkManager
import PerryObjCInterop

// libPerryMobileWiFi: the provider for MobileWiFi, iOS's private framework
// for Wi-Fi, over NetworkManager. AirPort Utility for iOS uses it, as its Mac
// app uses CoreWLAN. PerryProviderPlugin generates the entry points from the
// module's declarations; this file binds libobjc first and holds the
// Foundation and CoreFoundation calls the framework makes.

private let libobjc = "/usr/lib/libobjc.A.dylib"
private let coreFoundation = "/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation"

func providerWillStart(_ info: perry_startup_info) -> Bool {
    guard info.version >= 2, let lookup = info.lookup_symbol else { return false }
    func symbol(_ library: String, _ name: String) -> UnsafeMutableRawPointer? {
        library.withCString { library in name.withCString { lookup(library, $0) } }
    }
    guard ObjCRuntime.load({ symbol(libobjc, $0) }) else {
        let line = "perry: MobileWiFi: *** MobileWiFi needs libPerryobjc, which is missing or incomplete\n"
        line.withCString { _ = write(2, $0, strlen($0)) }
        abort()
    }
    RunLoopCalls.lookup = { symbol(coreFoundation, $0) }
    return true
}

/// CoreFoundation's run loop functions, looked up when first needed.
struct RunLoopCalls {
    typealias Create = @convention(c) (UnsafeRawPointer?, Int, UnsafeRawPointer?) -> UnsafeMutableRawPointer?
    typealias InMode = @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> Void
    typealias On = @convention(c) (UnsafeMutableRawPointer?) -> Void
    let create: Create
    let add: InMode
    let remove: InMode
    let signal: On
    let wakeUp: On

    nonisolated(unsafe) static var lookup: ((String) -> UnsafeMutableRawPointer?)?
    nonisolated(unsafe) static let shared: RunLoopCalls? = {
        guard let create = lookup?("_CFRunLoopSourceCreate"), let add = lookup?("_CFRunLoopAddSource"), let remove = lookup?("_CFRunLoopRemoveSource"),
              let signal = lookup?("_CFRunLoopSourceSignal"), let wakeUp = lookup?("_CFRunLoopWakeUp") else { return nil }
        return RunLoopCalls(create: unsafeBitCast(create, to: Create.self), add: unsafeBitCast(add, to: InMode.self),
                            remove: unsafeBitCast(remove, to: InMode.self), signal: unsafeBitCast(signal, to: On.self),
                            wakeUp: unsafeBitCast(wakeUp, to: On.self))
    }()
}

/// A recursive mutex.
final class Lock: @unchecked Sendable {
    private let mutex = UnsafeMutablePointer<pthread_mutex_t>.allocate(capacity: 1)

    init() {
        var attributes = pthread_mutexattr_t()
        pthread_mutexattr_init(&attributes)
        pthread_mutexattr_settype(&attributes, Int32(PTHREAD_MUTEX_RECURSIVE))
        pthread_mutex_init(mutex, &attributes)
        pthread_mutexattr_destroy(&attributes)
    }

    func withLock<T>(_ body: () throws -> T) rethrows -> T {
        pthread_mutex_lock(mutex)
        defer { pthread_mutex_unlock(mutex) }
        return try body()
    }
}

/// Swift state for an object, from creation until -dealloc.
final class StateTable<State: AnyObject>: @unchecked Sendable {
    private let lock = Lock()
    private var states: [UnsafeMutableRawPointer: State] = [:]

    subscript(object: UnsafeMutableRawPointer?) -> State? { object.flatMap { object in lock.withLock { states[object] } } }
    func set(_ object: UnsafeMutableRawPointer, _ state: State) { lock.withLock { states[object] = state } }
    func remove(_ object: UnsafeMutableRawPointer) { _ = lock.withLock { states.removeValue(forKey: object) } }
}

// MARK: - Foundation, as this provider calls it

extension NSObject {
    @ObjCMethod("new") func newInstance() -> NSObject
    @ObjCMethod("copy") func copied() -> NSObject
}

@ObjCWrapper("NSData")
class NSData: NSObject {
    @ObjCClassMethod("dataWithBytes:length:") static func make(bytes: UnsafeRawPointer?, length: UInt) -> NSData

    static func of(_ bytes: [UInt8]) -> NSData { bytes.withUnsafeBytes { make(bytes: $0.baseAddress, length: UInt($0.count)) } }
}

@ObjCWrapper("NSNumber")
class NSNumber: NSObject {
    @ObjCClassMethod("numberWithInteger:") static func make(integer: Int) -> NSNumber
    @ObjCMethod("integerValue") func integerValue() -> Int
}

@ObjCWrapper("NSMutableArray")
class NSMutableArray: NSObject {
    @ObjCClassMethod("array") static func empty() -> NSMutableArray
    @ObjCMethod("addObject:") func add(_ object: NSObject)

    static func of(_ objects: [NSObject]) -> NSMutableArray {
        let array = empty()
        objects.forEach(array.add)
        return array
    }
}

@ObjCWrapper("NSMutableDictionary")
class NSMutableDictionary: NSObject {
    @ObjCClassMethod("dictionary") static func empty() -> NSMutableDictionary
    @ObjCMethod("setObject:forKey:") func set(_ object: NSObject, forKey key: String)
    @ObjCMethod("objectForKey:") func object(forKey key: String) -> NSObject?

    static func of(_ fields: [(String, NSObject)]) -> NSMutableDictionary {
        let dictionary = empty()
        for (key, value) in fields { dictionary.set(value, forKey: key) }
        return dictionary
    }

    func string(_ key: String) -> String? { object(forKey: key).map { String(objCArgument: $0.objcObject) } }
    func integer(_ key: String) -> Int? { object(forKey: key)?.unsafeCast(to: NSNumber.self).integerValue() }
}

extension String {
    /// An NSString of the string, as an object.
    var objCObject: NSObject { NSObject(objCArgument()!) }
}

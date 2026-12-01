import Glibc
import PerryInterface
import PerryObjCInterop

// libPerryIOBluetooth: the provider for IOBluetooth, classic Bluetooth, over
// BlueZ through PureSwift's DBus package's BlueZ clients: the host
// controller is BlueZ's first adapter, devices are its devices, inquiries
// are its discovery. PerryProviderPlugin generates its entry points from
// the module's Objective-C declarations; this file binds libobjc and
// libdispatch first.

private let libobjc = "/usr/lib/libobjc.A.dylib"
private let libSystem = "/usr/lib/libSystem.B.dylib"

func providerWillStart(_ info: perry_startup_info) -> Bool {
    guard info.version >= 2, let lookup = info.lookup_symbol else { return false }
    func symbol(_ library: String, _ name: String) -> UnsafeMutableRawPointer? {
        library.withCString { library in name.withCString { lookup(library, $0) } }
    }
    guard ObjCRuntime.load({ symbol(libobjc, $0) }), Dispatch.load({ symbol(libSystem, $0) }) else {
        bluetoothFatal("IOBluetooth needs libPerryobjc and libPerrySystem, which are missing or incomplete")
    }
    return true
}

/// With PERRY_BLUETOOTH_TRACE set, what is asked of BlueZ, on stderr.
nonisolated(unsafe) private let tracing = getenv("PERRY_BLUETOOTH_TRACE") != nil

func bluetoothTrace(_ message: @autoclosure () -> String) {
    guard tracing else { return }
    let line = "perry: IOBluetooth: \(message())\n"
    line.withCString { _ = write(2, $0, strlen($0)) }
}

func bluetoothFatal(_ message: String) -> Never {
    let line = "perry: IOBluetooth: *** \(message)\n"
    line.withCString { _ = write(2, $0, strlen($0)) }
    abort()
}

/// libdispatch: delegates hear on the main queue, as IOBluetooth's do on
/// the main run loop.
enum Dispatch {
    typealias Function = @convention(c) (UnsafeMutableRawPointer?) -> Void
    typealias Async = @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, Function) -> Void
    nonisolated(unsafe) static var async: Async!
    nonisolated(unsafe) static var main: UnsafeMutableRawPointer!

    static func load(_ lookup: (String) -> UnsafeMutableRawPointer?) -> Bool {
        guard let async = lookup("_dispatch_async_f"), let main = lookup("__dispatch_main_q") else { return false }
        self.async = unsafeBitCast(async, to: Async.self)
        self.main = main
        return true
    }

    final class Work {
        let body: () -> Void
        init(_ body: @escaping () -> Void) { self.body = body }
    }

    private static let run: Function = { context in
        guard let context else { return }
        ObjCRuntime.autoreleasepool { Unmanaged<Work>.fromOpaque(context).takeRetainedValue().body() }
    }

    static func onMain(_ body: @escaping () -> Void) {
        async(main, Unmanaged.passRetained(Work(body)).toOpaque(), run)
    }
}

/// A value carried across concurrency domains that the provider keeps
/// consistent itself: Objective-C objects, reached from the main queue and
/// BlueZ's tasks alike.
struct Unchecked<Value>: @unchecked Sendable {
    let value: Value
    init(_ value: Value) { self.value = value }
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

/// An async call's result, waited for: IOBluetooth's calls answer at once.
enum Blocking {
    private final class Box<T>: @unchecked Sendable { var value: T? }

    static func wait<T: Sendable>(_ body: @escaping @Sendable () async -> T) -> T {
        let box = Box<T>()
        let semaphore = UnsafeMutablePointer<sem_t>.allocate(capacity: 1)
        sem_init(semaphore, 0, 0)
        let signal = Unchecked(semaphore)
        Task.detached {
            box.value = await body()
            sem_post(signal.value)
        }
        while sem_wait(semaphore) != 0 {}
        sem_destroy(semaphore)
        semaphore.deallocate()
        return box.value!
    }
}

/// IOReturn values.
enum IOReturn {
    static let success: Int32 = 0
    static let error = Int32(bitPattern: 0xE000_02BC)
    static let noDevice = Int32(bitPattern: 0xE000_02C0)
    static let badArgument = Int32(bitPattern: 0xE000_02C2)
    static let unsupported = Int32(bitPattern: 0xE000_02C7)
    static let notReady = Int32(bitPattern: 0xE000_02D8)
    static let notFound = Int32(bitPattern: 0xE000_02F0)
}

// MARK: - Foundation, as this provider calls it

@ObjCWrapper("NSData")
class NSData: NSObject {
    @ObjCClassMethod("dataWithBytes:length:") static func make(bytes: UnsafeRawPointer?, length: UInt) -> NSData
    @ObjCMethod("bytes") func bytes() -> UnsafeRawPointer?
    @ObjCMethod("length") func length() -> UInt

    var array: [UInt8] {
        let count = Int(length())
        guard count > 0, let bytes = bytes() else { return [] }
        return Array(UnsafeRawBufferPointer(start: bytes, count: count))
    }
}

@ObjCWrapper("NSArray")
class NSArray: NSObject {
    @ObjCMethod("count") func count() -> UInt
    @ObjCMethod("objectAtIndex:") func object(at index: UInt) -> NSObject

    var elements: [NSObject] { (0..<count()).map { object(at: $0) } }
}

@ObjCWrapper("NSMutableArray")
class NSMutableArray: NSArray {
    @ObjCClassMethod("array") static func empty() -> NSMutableArray
    @ObjCMethod("addObject:") func add(_ object: NSObject)

    static func of(_ objects: [NSObject]) -> NSMutableArray {
        let array = empty()
        objects.forEach(array.add)
        return array
    }
}

@ObjCWrapper("NSNumber")
class NSNumber: NSObject {
    @ObjCMethod("unsignedIntValue") func unsignedIntValue() -> UInt32
}

@ObjCWrapper("NSDate")
class NSDate: NSObject {
    @ObjCClassMethod("dateWithTimeIntervalSince1970:") static func make(since1970 seconds: Double) -> NSDate
}

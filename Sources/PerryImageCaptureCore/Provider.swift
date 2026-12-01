import Glibc
import PerryInterface
import PerryObjCInterop

// libPerryImageCaptureCore: the provider for ImageCaptureCore, whose cameras
// are libgphoto2's, opened at run time: the device browser lists the PTP and
// mass storage cameras libgphoto2 detects (polled while it browses), a
// camera device's session lists its folders and files, and its files are
// downloaded to disk. With no libgphoto2 or no camera there are no
// devices, as on a Mac with nothing plugged in. Set PERRY_ICA_DISK to a
// directory to have it appear as a camera, libgphoto2's directory browser,
// and PERRY_ICA_TRACE to trace what is asked of libgphoto2 on stderr.
// PerryProviderPlugin generates the provider's entry points from the
// module's Objective-C declarations; this file binds libobjc and
// libdispatch first.

private let libobjc = "/usr/lib/libobjc.A.dylib"
private let libSystem = "/usr/lib/libSystem.B.dylib"

func providerWillStart(_ info: perry_startup_info) -> Bool {
    guard info.version >= 2, let lookup = info.lookup_symbol else { return false }
    func symbol(_ library: String, _ name: String) -> UnsafeMutableRawPointer? {
        library.withCString { library in name.withCString { lookup(library, $0) } }
    }
    guard ObjCRuntime.load({ symbol(libobjc, $0) }), Dispatch.load({ symbol(libSystem, $0) }) else {
        cameraFatal("ImageCaptureCore needs libPerryobjc and libPerrySystem, which are missing or incomplete")
    }
    return true
}

private let tracing = getenv("PERRY_ICA_TRACE") != nil

func cameraTrace(_ message: @autoclosure () -> String) {
    guard tracing else { return }
    let line = "perry: ImageCaptureCore: \(message())\n"
    line.withCString { _ = write(2, $0, strlen($0)) }
}

func cameraFatal(_ message: String) -> Never {
    let line = "perry: ImageCaptureCore: *** \(message)\n"
    line.withCString { _ = write(2, $0, strlen($0)) }
    abort()
}

/// libdispatch: delegates hear on the main queue, as ImageCaptureCore's do.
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

/// A value carried across threads that the provider keeps consistent itself:
/// Objective-C objects, reached from the main queue and the worker alike.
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

/// Messages to delegates, which may not answer them: arguments are the
/// words objects, BOOLs and pointers are passed as.
enum Delegates {
    static func word(_ object: NSObject?) -> UInt { UInt(bitPattern: object?.objcObject) }
    static func word(_ flag: Bool) -> UInt { flag ? 1 : 0 }

    static func responds(_ target: NSObject, _ selector: UnsafeRawPointer) -> Bool {
        typealias Responds = @convention(c) (UnsafeMutableRawPointer?, UnsafeRawPointer, UnsafeRawPointer) -> Bool
        return unsafeBitCast(ObjCRuntime.msgSend, to: Responds.self)(target.objcObject, ObjCRuntime.selector("respondsToSelector:"), selector)
    }

    static func send(_ target: NSObject?, _ selector: String, _ words: UInt...) {
        send(target, ObjCRuntime.selector(selector), words)
    }

    /// Sends the selector with up to four word arguments if the target answers it.
    static func send(_ target: NSObject?, _ selector: UnsafeRawPointer, _ words: [UInt]) {
        guard let target, responds(target, selector) else { return }
        let object = target.objcObject
        switch words.count {
        case 0:
            unsafeBitCast(ObjCRuntime.msgSend, to: (@convention(c) (UnsafeMutableRawPointer?, UnsafeRawPointer) -> Void).self)(object, selector)
        case 1:
            unsafeBitCast(ObjCRuntime.msgSend, to: (@convention(c) (UnsafeMutableRawPointer?, UnsafeRawPointer, UInt) -> Void).self)(object, selector, words[0])
        case 2:
            unsafeBitCast(ObjCRuntime.msgSend, to: (@convention(c) (UnsafeMutableRawPointer?, UnsafeRawPointer, UInt, UInt) -> Void).self)(
                object, selector, words[0], words[1])
        case 3:
            unsafeBitCast(ObjCRuntime.msgSend, to: (@convention(c) (UnsafeMutableRawPointer?, UnsafeRawPointer, UInt, UInt, UInt) -> Void).self)(
                object, selector, words[0], words[1], words[2])
        default:
            unsafeBitCast(ObjCRuntime.msgSend, to: (@convention(c) (UnsafeMutableRawPointer?, UnsafeRawPointer, UInt, UInt, UInt, UInt) -> Void).self)(
                object, selector, words[0], words[1], words[2], words[3])
        }
    }
}

// MARK: - Foundation, as this provider calls it

@ObjCWrapper("NSArray")
class NSArray: NSObject {
    @ObjCMethod("count") func count() -> UInt
    @ObjCMethod("objectAtIndex:") func object(at index: UInt) -> NSObject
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

@ObjCWrapper("NSDictionary")
class NSDictionary: NSObject {
    @ObjCMethod("objectForKey:") func object(forKey key: String) -> NSObject?
}

@ObjCWrapper("NSMutableDictionary")
class NSMutableDictionary: NSDictionary {
    @ObjCClassMethod("dictionary") static func empty() -> NSMutableDictionary
    @ObjCClassMethod("dictionaryWithDictionary:") static func copy(of dictionary: NSObject) -> NSMutableDictionary
    @ObjCMethod("setObject:forKey:") func set(_ object: NSObject, forKey key: String)
}

@ObjCWrapper("NSNumber")
class NSNumber: NSObject {
    @ObjCMethod("boolValue") func boolValue() -> Bool
}

@ObjCWrapper("NSDate")
class NSDate: NSObject {
    @ObjCClassMethod("dateWithTimeIntervalSince1970:") static func make(since1970 seconds: Double) -> NSDate
}

@ObjCWrapper("NSURL")
class NSURL: NSObject {
    @ObjCMethod("path") func path() -> String?
}

@ObjCWrapper("NSError")
class NSError: NSObject {
    @ObjCClassMethod("errorWithDomain:code:userInfo:") static func make(domain: String, code: Int, userInfo: NSObject?) -> NSError
}

extension NSObject {
    static func string(_ value: String) -> NSObject { NSObject(objCReturnValue: value.objCArgument()) }
}

/// ImageCaptureCore's errors, in its domain.
enum ICError {
    static let domain = "com.apple.ImageCaptureCore"
    static let failedToOpenSession = -9927
    static let downloadFailed = -9934
    static let sessionNotOpened = -9958
    static let downloadPathInvalid = -21100
    static let downloadFileWritable = -21099

    static func make(_ code: Int) -> NSError { NSError.make(domain: domain, code: code, userInfo: nil) }
}

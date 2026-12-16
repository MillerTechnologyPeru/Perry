import Glibc
import PerryInterface
import PerryObjCInterop

// libPerryCoreMIDI: the provider for CoreMIDI, over the ALSA sequencer:
// the system's sources and destinations are the sequencer's ports that can
// be read from and written to, a client's ports are ports of the
// provider's own sequencer clients, and what is sent and received crosses
// as sequencer events. With no libasound or no sequencer there are no
// sources or destinations, as on a Mac with no MIDI devices.
// PerryProviderPlugin generates the provider's entry points from the
// module's declarations; this file binds libobjc and libSystem first.

private let libobjc = "/usr/lib/libobjc.A.dylib"
private let libSystem = "/usr/lib/libSystem.B.dylib"

func providerWillStart(_ info: perry_startup_info) -> Bool {
    guard info.version >= 2, let lookup = info.lookup_symbol else { return false }
    func symbol(_ library: String, _ name: String) -> UnsafeMutableRawPointer? {
        library.withCString { library in name.withCString { lookup(library, $0) } }
    }
    guard ObjCRuntime.load({ symbol(libobjc, $0) }), LibSystem.load({ symbol(libSystem, $0) }) else {
        midiFatal("CoreMIDI needs libPerryobjc and libPerrySystem, which are missing or incomplete")
    }
    MIDIBlockRuntime.load { symbol(libSystem, $0) }
    return true
}

/// With PERRY_MIDI_TRACE set, what is asked of the sequencer, on stderr.
private let tracing = getenv("PERRY_MIDI_TRACE") != nil

func midiTrace(_ message: @autoclosure () -> String) {
    guard tracing else { return }
    let line = "perry: CoreMIDI: \(message())\n"
    line.withCString { _ = write(2, $0, strlen($0)) }
}

func midiFatal(_ message: String) -> Never {
    let line = "perry: CoreMIDI: *** \(message)\n"
    line.withCString { _ = write(2, $0, strlen($0)) }
    abort()
}

/// What of libSystem the provider calls: libdispatch, on whose queues the
/// app's callbacks run (notifications on the main queue, as on the run
/// loop of the thread that made the client; read procs on a serial queue
/// of their own, as on CoreMIDI's thread), and the host clock that
/// timestamps are of.
enum LibSystem {
    typealias Function = @convention(c) (UnsafeMutableRawPointer?) -> Void
    typealias Async = @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, Function) -> Void
    typealias QueueCreate = @convention(c) (UnsafePointer<CChar>?, UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer?
    typealias AbsoluteTime = @convention(c) () -> UInt64
    typealias TimebaseInfo = @convention(c) (UnsafeMutablePointer<UInt32>) -> Int32

    nonisolated(unsafe) static var async: Async!
    nonisolated(unsafe) static var main: UnsafeMutableRawPointer!
    nonisolated(unsafe) static var readQueue: UnsafeMutableRawPointer!
    nonisolated(unsafe) static var absoluteTime: AbsoluteTime!
    /// The host clock's ticks, as nanoseconds: numer / denom.
    nonisolated(unsafe) static var numer: UInt64 = 1
    nonisolated(unsafe) static var denom: UInt64 = 1

    static func load(_ lookup: (String) -> UnsafeMutableRawPointer?) -> Bool {
        guard let async = lookup("_dispatch_async_f"), let main = lookup("__dispatch_main_q"),
              let create = lookup("_dispatch_queue_create"), let time = lookup("_mach_absolute_time"),
              let timebase = lookup("_mach_timebase_info") else { return false }
        self.async = unsafeBitCast(async, to: Async.self)
        self.main = main
        absoluteTime = unsafeBitCast(time, to: AbsoluteTime.self)
        var info: (UInt32, UInt32) = (1, 1)
        withUnsafeMutableBytes(of: &info) { _ = unsafeBitCast(timebase, to: TimebaseInfo.self)($0.baseAddress!.assumingMemoryBound(to: UInt32.self)) }
        if info.0 != 0, info.1 != 0 { (numer, denom) = (UInt64(info.0), UInt64(info.1)) }
        readQueue = "com.apple.coremidi.read".withCString { unsafeBitCast(create, to: QueueCreate.self)($0, nil) }
        return readQueue != nil
    }

    final class Work {
        let body: () -> Void
        init(_ body: @escaping () -> Void) { self.body = body }
    }

    private static let run: Function = { context in
        guard let context else { return }
        ObjCRuntime.autoreleasepool { Unmanaged<Work>.fromOpaque(context).takeRetainedValue().body() }
    }

    static func onMain(_ body: @escaping () -> Void) { async(main, Unmanaged.passRetained(Work(body)).toOpaque(), run) }

    static func onReadQueue(_ body: @escaping () -> Void) { async(readQueue, Unmanaged.passRetained(Work(body)).toOpaque(), run) }

    static func now() -> UInt64 { absoluteTime() }

    static func nanoseconds(_ ticks: UInt64) -> UInt64 {
        let product = ticks.multipliedFullWidth(by: numer)
        return denom.dividingFullWidth((product.high, product.low)).quotient
    }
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

/// OSStatus values CoreMIDI answers.
enum MIDIStatus {
    static let noErr: Int32 = 0
    static let paramErr: Int32 = -50
    static let wrongEndpointType: Int32 = -10832
    static let noConnection: Int32 = -10833
    static let unknownProperty: Int32 = -10835
    static let wrongPropertyType: Int32 = -10836
    static let objectNotFound: Int32 = -10842
}

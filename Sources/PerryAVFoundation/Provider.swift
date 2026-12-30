import Glibc
import PerryInterface
import PerryObjCInterop

// libPerryAVFoundation: the provider for AVFoundation, and for CoreMedia,
// CoreVideo and MediaToolbox, whose times, pixel buffers and audio taps
// are what AVFoundation's players hand out. PerryProviderPlugin
// generates its entry points from the module's Objective-C declarations;
// this file binds libobjc first.

private let libobjc = "/usr/lib/libobjc.A.dylib"

func providerWillStart(_ info: perry_startup_info) -> Bool {
    guard info.version >= 2, let lookup = info.lookup_symbol else { return false }
    func symbol(_ library: String, _ name: String) -> UnsafeMutableRawPointer? {
        library.withCString { library in name.withCString { lookup(library, $0) } }
    }
    guard ObjCRuntime.load({ symbol(libobjc, $0) }) else {
        let line = "perry: AVFoundation: *** AVFoundation needs libPerryobjc, which is missing or incomplete\n"
        line.withCString { _ = write(2, $0, strlen($0)) }
        abort()
    }
    Background.prepareThread = symbol("/usr/lib/libSystem.B.dylib", "perry_pthread_prepare_current")
        .map { unsafeBitCast($0, to: Background.PrepareThread.self) }
    Players.load(symbol)
    VideoGL.lookup = lookup
    return true
}

/// Capture clients can look up the delegate protocols and add them to a
/// dynamically created class before opening a device. Both callbacks are
/// optional and take an output, a CMSampleBufferRef and a connection.
func providerDidStart(_ info: perry_startup_info) {
    let types = "v@:@^{opaqueCMSampleBuffer=}@"
    let output = ObjCProtocolMethod("captureOutput:didOutputSampleBuffer:fromConnection:", types: types, isRequired: false)
    let drop = ObjCProtocolMethod("captureOutput:didDropSampleBuffer:fromConnection:", types: types, isRequired: false)
    ObjCRuntime.defineProtocol(named: "AVCaptureVideoDataOutputSampleBufferDelegate", adopting: ["NSObject"], methods: [output, drop])
    ObjCRuntime.defineProtocol(named: "AVCaptureAudioDataOutputSampleBufferDelegate", adopting: ["NSObject"], methods: [output])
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

/// Swift state per Objective-C object, from creation until -dealloc.
final class StateTable<State: AnyObject>: @unchecked Sendable {
    private let lock = Lock()
    private var states: [UnsafeMutableRawPointer: State] = [:]

    subscript(object: UnsafeMutableRawPointer?) -> State? {
        guard let object else { return nil }
        return lock.withLock { states[object] }
    }

    func set(_ object: UnsafeMutableRawPointer, _ state: State) { lock.withLock { states[object] = state } }
    func remove(_ object: UnsafeMutableRawPointer) { _ = lock.withLock { states.removeValue(forKey: object) } }
}

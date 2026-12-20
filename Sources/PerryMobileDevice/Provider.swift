import Glibc
import PerryInterface

// libPerryMobileDevice: the provider for
// /System/Library/PrivateFrameworks/MobileDevice.framework, which programs
// such as iTunes use to find, pair with and talk to iPhones, iPads and iPod
// touches over USB. Apple's talks to the usbmuxd of Mac OS X; this one speaks
// to Linux's usbmuxd through libimobiledevice, opened when the first device
// call is made, so a machine without it only loses the devices.
//
// Devices, and the connections to their services, are CFData objects that
// hold a number, so that a program retains, releases and compares them as it
// does Apple's. They come out of CoreFoundation's provider, looked up at start.

/// The AMDevice error codes (MobileDevice's kAMD...Error), as far as this
/// provider reports them.
enum AMDError {
    static let success: Int32 = 0
    private static func code(_ low: UInt32) -> Int32 { Int32(bitPattern: 0xE800_0000 | low) }
    static let undefined = code(0x01)
    static let invalidArgument = code(0x07)
    static let notFound = code(0x08)
    static let notConnected = code(0x0B)
    static let timeout = code(0x0C)
    static let invalidResponse = code(0x13)
    static let getProhibited = code(0x16)
    static let passwordProtected = code(0x1A)
    static let invalidHostID = code(0x1C)
    static let sessionInactive = code(0x1E)
    static let missingPairRecord = code(0x25)
    static let startService = code(0x32)
    static let mux = code(0x35)
}

nonisolated(unsafe) private var lookupSymbol: (@convention(c) (UnsafePointer<CChar>?, UnsafePointer<CChar>?) -> UnsafeMutableRawPointer?)?

func providerWillStart(_ info: perry_startup_info) -> Bool {
    guard info.version >= 2, let lookup = info.lookup_symbol else { return false }
    lookupSymbol = lookup
    return true
}

/// The folder this library is in: programs that run helpers with no
/// environment (iTunes' AirTraffic helper) still find files placed beside it.
let providerDirectory: String? = {
    let here: @convention(c) () -> Void = {}
    let address = UInt(bitPattern: unsafeBitCast(here, to: UnsafeRawPointer.self))
    guard let file = fopen("/proc/self/maps", "r") else { return nil }
    defer { fclose(file) }
    var buffer = [CChar](repeating: 0, count: 4096)
    while fgets(&buffer, Int32(buffer.count), file) != nil {
        let line = String(cString: buffer)
        let parts = line.split(separator: " ", maxSplits: 5, omittingEmptySubsequences: true)
        guard parts.count == 6, let range = parts.first else { continue }
        let bounds = range.split(separator: "-")
        guard bounds.count == 2, let low = UInt(bounds[0], radix: 16), let high = UInt(bounds[1], radix: 16),
              address >= low, address < high else { continue }
        var path = String(parts[5])
        while path.first == " " { path.removeFirst() }
        while let last = path.last, last == "\n" || last == " " { path.removeLast() }
        guard let slash = path.lastIndex(of: "/") else { return nil }
        return String(path[..<slash])
    }
    return nil
}()

/// With PERRY_MOBILEDEVICE_TRACE set, or a file named mobiledevice-trace beside
/// this library (for helpers started with no environment), what programs ask
/// of devices and what libimobiledevice answers, on stderr.
nonisolated(unsafe) private let tracing = getenv("PERRY_MOBILEDEVICE_TRACE") != nil
    || providerDirectory.map { access($0 + "/mobiledevice-trace", F_OK) == 0 } ?? false

func mobileTrace(_ message: @autoclosure () -> String) {
    guard tracing else { return }
    let line = "perry: MobileDevice: \(message())\n"
    line.withCString { _ = write(2, $0, strlen($0)) }
}

/// A function of a Darwin library, looked up as the program's own calls would
/// reach it.
func darwinSymbol(_ library: String, _ name: String) -> UnsafeMutableRawPointer? {
    guard let lookup = lookupSymbol else { return nil }
    return library.withCString { library in name.withCString { lookup(library, $0) } }
}

/// A mutex, for the tables a program's threads and libimobiledevice's share.
final class Lock: @unchecked Sendable {
    private var mutex = pthread_mutex_t()
    init() { pthread_mutex_init(&mutex, nil) }
    deinit { pthread_mutex_destroy(&mutex) }
    func withLock<T>(_ body: () throws -> T) rethrows -> T {
        pthread_mutex_lock(&mutex)
        defer { pthread_mutex_unlock(&mutex) }
        return try body()
    }
}

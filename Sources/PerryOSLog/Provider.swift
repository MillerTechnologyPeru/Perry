import Glibc
import PerryInterface
import PerryObjCInterop

// libPerryOSLog: the provider for OSLog.framework. Its store holds what
// this process has logged with os_log and Logger, which libdispatch's
// provider keeps as it writes each message; Linux has no unified log to
// read other processes' or older messages from, so the system scope, the
// local store and log archives fail as unsupported.

private let libobjc = "/usr/lib/libobjc.A.dylib"
private let libdispatch = "/usr/lib/system/libdispatch.dylib"

func providerWillStart(_ info: perry_startup_info) -> Bool {
    guard info.version >= 2, let lookup = info.lookup_symbol else { return false }
    func symbol(_ library: String, _ name: String) -> UnsafeMutableRawPointer? {
        library.withCString { library in name.withCString { lookup(library, $0) } }
    }
    guard ObjCRuntime.load({ symbol(libobjc, $0) }),
          let records = symbol(libdispatch, "perry_os_log_records"),
          let record = symbol(libdispatch, "perry_os_log_record") else {
        let line = "perry: OSLog: *** OSLog needs libPerryobjc and libPerrydispatch, which are missing or incomplete\n"
        line.withCString { _ = write(2, $0, strlen($0)) }
        abort()
    }
    Messages.records = unsafeBitCast(records, to: Messages.Records.self)
    Messages.record = unsafeBitCast(record, to: Messages.Record.self)
    return true
}

// MARK: - Foundation, as this provider calls it

@ObjCWrapper("NSDate")
class NSDate: NSObject {
    @ObjCClassMethod("dateWithTimeIntervalSince1970:") static func make(timeIntervalSince1970: Double) -> NSDate
    @ObjCMethod("timeIntervalSince1970") func timeIntervalSince1970() -> Double
}

@ObjCWrapper("NSNumber")
class NSNumber: NSObject {
    @ObjCClassMethod("numberWithLongLong:") static func make(longLong: Int64) -> NSNumber
    @ObjCClassMethod("numberWithUnsignedLongLong:") static func make(unsignedLongLong: UInt64) -> NSNumber
    @ObjCClassMethod("numberWithDouble:") static func make(double: Double) -> NSNumber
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

@ObjCWrapper("NSError")
class NSError: NSObject {
    @ObjCClassMethod("errorWithDomain:code:userInfo:") static func make(domain: String, code: Int, userInfo: NSObject?) -> NSError

    /// NSFeatureUnsupportedError, for stores Linux has nothing to read.
    static var unsupported: NSError { make(domain: "NSCocoaErrorDomain", code: 3328, userInfo: nil) }
}

@ObjCWrapper("NSProcessInfo")
class NSProcessInfo: NSObject {
    @ObjCClassMethod("processInfo") static func current() -> NSProcessInfo
    @ObjCMethod("processName") func processName() -> String
    @ObjCMethod("processIdentifier") func processIdentifier() -> Int32
}

@ObjCWrapper("NSEnumerator")
class NSEnumerator: NSObject {}

extension NSObject {
    @ObjCMethod("evaluateWithObject:") func evaluate(with object: NSObject?) -> Bool
}

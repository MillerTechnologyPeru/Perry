import Glibc
import PerryInterface
import PerryObjCInterop

// libPerryOpenDirectory: the provider for OpenDirectory, whose local node is
// this system's users and groups (getpwent and getgrent, so what the name
// service switch serves is served here too). PerryProviderPlugin generates
// the provider's entry points from the module's declarations; this file
// binds libobjc.
//
// The nodes are /Local/Default and /Search (with /Contacts, which is empty);
// users and groups are the record types with records; the others are
// supported and have none. Records answer the attributes a Mac's local
// records do (names, ids, home and shell, a generated UID, membership), and
// are read-only: changes are refused as for an unprivileged user.

private let libobjc = "/usr/lib/libobjc.A.dylib"

func providerWillStart(_ info: perry_startup_info) -> Bool {
    guard info.version >= 2, let lookup = info.lookup_symbol else { return false }
    guard ObjCRuntime.load({ name in libobjc.withCString { library in name.withCString { lookup(library, $0) } } }) else {
        directoryFatal("OpenDirectory needs libPerryobjc, which is missing or incomplete")
    }
    return true
}

func directoryFatal(_ message: String) -> Never {
    let line = "perry: OpenDirectory: *** \(message)\n"
    line.withCString { _ = write(2, $0, strlen($0)) }
    abort()
}

// MARK: - Foundation, as this provider calls it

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

    static func of(strings: [String]) -> NSMutableArray { of(strings.map(NSObject.string)) }
}

@ObjCWrapper("NSMutableDictionary")
class NSMutableDictionary: NSObject {
    @ObjCClassMethod("dictionary") static func empty() -> NSMutableDictionary
    @ObjCMethod("setObject:forKey:") func set(_ object: NSObject, forKey key: String)
}

@ObjCWrapper("NSError")
class NSError: NSObject {
    @ObjCClassMethod("errorWithDomain:code:userInfo:") static func make(domain: String, code: Int, userInfo: NSObject?) -> NSError
}

extension NSObject {
    static func string(_ value: String) -> NSObject { NSObject(objCReturnValue: value.objCArgument()) }
    var stringValue: String { String(objCArgument: objcObject) }
}

public typealias ErrorOut = UnsafeMutablePointer<UnsafeMutableRawPointer?>?

/// OpenDirectory's errors, in its domain.
enum ODError {
    static let domain = "com.apple.OpenDirectory"
    static let nodeUnknownName = 2000
    static let recordPermission = 4001
    static let recordInvalidType = 4100
    static let attributeUnknownType = 4200
    static let credentialsInvalid = 5000
    static let credentialsMethodNotSupported = 5100
    static let unsupported = 10000

    /// Sets the out error, if there is one, to this error.
    static func fail(_ error: ErrorOut, _ code: Int) {
        error?.pointee = NSError.make(domain: domain, code: code, userInfo: nil).objcObject
    }
}


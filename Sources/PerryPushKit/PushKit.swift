import Glibc
import PerryObjCInterop
import PushKitPrivate

// PKPushRegistry and what it would give its delegate. No token is ever
// made and no push arrives.

@ObjCWrapper("NSArray")
class NSArray: NSObject {
    @ObjCMethod("count") func count() -> UInt
    @ObjCMethod("objectAtIndex:") func object(at index: UInt) -> NSObject
}

@ObjCWrapper("NSMutableArray")
class NSMutableArray: NSArray {
    @ObjCClassMethod("array") static func empty() -> NSMutableArray
    @ObjCMethod("addObject:") func add(_ value: String)
}

@ObjCWrapper("NSSet")
class NSSet: NSObject {
    @ObjCClassMethod("setWithArray:") static func make(_ array: NSArray) -> NSSet
    @ObjCMethod("allObjects") func allObjects() -> NSArray
}

@ObjCWrapper("NSData")
class NSData: NSObject {
    @ObjCClassMethod("dataWithBytes:length:") static func make(bytes: UnsafeRawPointer?, length: UInt) -> NSData
}

extension NSObject {
    @ObjCMethod("new") func newInstance() -> NSObject
}

/// The push types; their values are their names.
@ObjCConstants
enum PushTypes {
    static let PKPushTypeVoIP = "PKPushTypeVoIP"
    static let PKPushTypeComplication = "PKPushTypeComplication"
    static let PKPushTypeFileProvider = "PKPushTypeFileProvider"
}

/// ApplePushService environment names used in local configuration.
@ObjCConstants
enum APSEnvironments {
    static let APSEnvironmentDevelopment = "development"
    static let APSEnvironmentProduction = "production"
}

@ObjCClass("PKPushRegistry")
open class PKPushRegistry: NSObject {
    private let registration = PushRegistration()
    private let recipient = WeakObject()

    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCMethod("initWithQueue:")
    public required init(queue: UnsafeMutableRawPointer?) { super.init() }
    /// Kept weakly and never called while the service is unavailable.
    @ObjCMethod("delegate") func getDelegate() -> NSObject? { recipient.object.map { NSObject($0) } }
    @ObjCMethod("setDelegate:") func setDelegate(_ value: NSObject?) { recipient.object = value?.objcObject }

    @ObjCMethod("desiredPushTypes") func desiredPushTypes() -> NSObject? {
        guard let types = registration.desiredTypes else { return nil }
        let array = NSMutableArray.empty()
        types.sorted().forEach(array.add)
        return NSSet.make(array)
    }

    @ObjCMethod("setDesiredPushTypes:") func setDesiredPushTypes(_ value: NSSet?) {
        guard let value else { registration.desiredTypes = nil; return }
        let elements = value.allObjects()
        registration.desiredTypes = Set((0..<elements.count()).map {
            String.objCValue(argument: elements.object(at: $0).objcObject)
        })
    }

    @ObjCMethod("pushTokenForType:") func pushToken(forType type: String) -> NSObject? {
        registration.token(forType: type).map { bytes in
            bytes.withUnsafeBytes { NSData.make(bytes: $0.baseAddress, length: UInt($0.count)) }
        }
    }
}

@ObjCClass("PKPushCredentials")
open class PKPushCredentials: NSObject {
    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCMethod("token") func token() -> NSObject {
        UnavailablePush.token.withUnsafeBytes { NSData.make(bytes: $0.baseAddress, length: UInt($0.count)) }
    }
    @ObjCMethod("type") func type() -> String { UnavailablePush.type }
}

@ObjCClass("PKPushPayload")
open class PKPushPayload: NSObject {
    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCMethod("dictionaryPayload") func dictionaryPayload() -> NSObject {
        precondition(UnavailablePush.payload.isEmpty)
        return NSObject(ObjCClass(named: "NSDictionary").pointer).newInstance()
    }
    @ObjCMethod("type") func type() -> String { UnavailablePush.type }
}

@ObjCClass("PKVoIPPushMetadata")
open class PKVoIPPushMetadata: NSObject {
    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCMethod("mustReport") func mustReport() -> Bool { UnavailablePush.mustReport }
}

@ObjCProtocol("PKPushRegistryDelegate")
protocol PKPushRegistryDelegate: NSObjectProtocol {
    @ObjCRequired("pushRegistry:didUpdatePushCredentials:forType:")
    func pushRegistry(_ registry: PKPushRegistry, didUpdate credentials: PKPushCredentials, forType type: String)
    @ObjCOptional("pushRegistry:didReceiveIncomingPushWithPayload:forType:")
    func pushRegistry(_ registry: PKPushRegistry, didReceive payload: PKPushPayload, forType type: String)
    @ObjCOptional("pushRegistry:didReceiveIncomingPushWithPayload:forType:withCompletionHandler:")
    func pushRegistry(_ registry: PKPushRegistry, didReceive payload: PKPushPayload, forType type: String, completion: ObjCBlock)
    @ObjCOptional("pushRegistry:didReceiveIncomingVoIPPushWithPayload:metadata:withCompletionHandler:")
    func pushRegistry(_ registry: PKPushRegistry, didReceiveVoIP payload: PKPushPayload, metadata: PKVoIPPushMetadata, completion: ObjCBlock)
    @ObjCOptional("pushRegistry:didInvalidatePushTokenForType:")
    func pushRegistry(_ registry: PKPushRegistry, didInvalidatePushTokenForType type: String)
}

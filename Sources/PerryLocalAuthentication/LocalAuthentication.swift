import Glibc
import PerryObjCInterop
import LocalAuthenticationPrivate

// LAContext, over the portable context of LocalAuthenticationPrivate: a
// device with no passcode, biometrics or companion device.

@ObjCWrapper("NSError")
class NSError: NSObject {
    @ObjCClassMethod("errorWithDomain:code:userInfo:") static func make(domain: String, code: Int, userInfo: NSObject?) -> NSError
}

@ObjCWrapper("NSArray")
class NSArray: NSObject {
    @ObjCMethod("count") func count() -> UInt
}

@ObjCWrapper("NSMutableArray")
class NSMutableArray: NSArray {
    @ObjCClassMethod("array") static func empty() -> NSMutableArray
    @ObjCMethod("addObject:") func add(_ value: NSObject)
}

@ObjCWrapper("NSSet")
class NSSet: NSObject {
    @ObjCClassMethod("setWithArray:") static func make(_ array: NSArray) -> NSSet
}

@ObjCWrapper("NSData")
class NSData: NSObject {
    @ObjCClassMethod("dataWithBytes:length:") static func make(bytes: UnsafeRawPointer?, length: UInt) -> NSData
}

@ObjCConstants
enum AuthenticationConstants {
    static let LAErrorDomain: String = AuthenticationFailure.domain
    static let LATouchIDAuthenticationMaximumAllowableReuseDuration: Double = 300
}

/// A failure as an error object.
func objcError(_ failure: Failure?) -> UnsafeMutableRawPointer? {
    failure.map { NSError.make(domain: $0.domain, code: $0.code, userInfo: nil).objcObject }
}

/// Bytes as an NSData.
func objcData(_ bytes: [UInt8]?) -> NSData? {
    bytes.map { bytes in bytes.withUnsafeBytes { NSData.make(bytes: $0.baseAddress, length: UInt($0.count)) } }
}

/// Calls a block of `void (^)(BOOL, NSError *)`.
func reply(_ block: ObjCBlock?, _ success: Bool, _ failure: Failure?) {
    guard let block else { return }
    block.function(as: (@convention(c) (UnsafeMutableRawPointer?, Bool, UnsafeMutableRawPointer?) -> Void).self)(block.object, success, objcError(failure))
}

/// Calls a block of `void (^)(NSError *)`.
func complete(_ block: ObjCBlock?, _ failure: Failure?) {
    guard let block else { return }
    block.function(as: (@convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> Void).self)(block.object, objcError(failure))
}

/// Calls a block of `void (^)(id, NSError *)`. The value is kept until the
/// block returns: one made for the call has no other owner, and the block
/// retains it.
func complete(_ block: ObjCBlock?, _ value: NSObject?, _ failure: Failure?) {
    guard let block else { return }
    withExtendedLifetime(value) {
        block.function(as: (@convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> Void).self)(block.object, value?.objcObject, objcError(failure))
    }
}

/// The environment the context, the domain state and the environment class share.
nonisolated(unsafe) let sharedEnvironment = EnvironmentModel()

@ObjCClass("LAContext")
open class LAContext: NSObject {
    private let context = AuthenticationContext()

    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCMethod("canEvaluatePolicy:error:")
    func canEvaluate(policy: Int, error: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Bool {
        let failure = context.failure(forPolicy: policy)
        error?.pointee = objcError(failure)
        return failure == nil
    }

    /// The reply, `void (^)(BOOL, NSError *)`, is called at once with the outcome.
    @ObjCMethod("evaluatePolicy:localizedReason:reply:")
    func evaluate(policy: Int, localizedReason: String?, reply block: ObjCBlock?) {
        context.evaluate(policy: policy) { reply(block, $0, $1) }
    }

    @ObjCMethod("evaluateAccessControl:operation:localizedReason:reply:")
    func evaluateAccessControl(_ accessControl: UnsafeMutableRawPointer?, operation: Int, localizedReason: String?, reply block: ObjCBlock?) {
        context.evaluateAccessControl { reply(block, $0, $1) }
    }

    @ObjCMethod("invalidate") func invalidate() { context.invalidate() }
    @ObjCMethod("biometryType") func biometryType() -> Int { sharedEnvironment.snapshot.biometryType }
    @ObjCMethod("evaluatedPolicyDomainState") func evaluatedPolicyDomainState() -> NSObject? { nil }
    @ObjCMethod("domainState") func domainState() -> LADomainState { LADomainState(snapshot: sharedEnvironment.snapshot) }
    @ObjCMethod("localizedFallbackTitle") func localizedFallbackTitle() -> String? { context.fallbackTitle }
    @ObjCMethod("setLocalizedFallbackTitle:") func setLocalizedFallbackTitle(_ value: String?) { context.fallbackTitle = value }
    @ObjCMethod("localizedCancelTitle") func localizedCancelTitle() -> String? { context.cancelTitle }
    @ObjCMethod("setLocalizedCancelTitle:") func setLocalizedCancelTitle(_ value: String?) { context.cancelTitle = value }
    @ObjCMethod("localizedReason") func localizedReason() -> String { context.reason }
    @ObjCMethod("setLocalizedReason:") func setLocalizedReason(_ value: String?) { context.reason = value ?? "" }
    @ObjCMethod("touchIDAuthenticationAllowableReuseDuration") func allowableReuseDuration() -> Double { context.reuseDuration }
    @ObjCMethod("setTouchIDAuthenticationAllowableReuseDuration:") func setAllowableReuseDuration(_ value: Double) { context.reuseDuration = value }
    @ObjCMethod("interactionNotAllowed") func interactionNotAllowed() -> Bool { context.interactionNotAllowed }
    @ObjCMethod("setInteractionNotAllowed:") func setInteractionNotAllowed(_ value: Bool) { context.interactionNotAllowed = value }
    @ObjCMethod("maxBiometryFailures") func maxBiometryFailures() -> NSObject? { nil }
    @ObjCMethod("setMaxBiometryFailures:") func setMaxBiometryFailures(_ value: NSObject?) {}

    @ObjCMethod("setCredential:type:")
    func setCredential(_ credential: NSObject?, type: Int) -> Bool { context.setCredential(credential.map { _ in [] }, type: type) }
    @ObjCMethod("isCredentialSet:") func isCredentialSet(_ type: Int) -> Bool { context.isCredentialSet(type: type) }
}

@ObjCClass("LADomainStateBiometry")
open class LADomainStateBiometry: NSObject {
    private var kind = 0
    private var hash: [UInt8]?

    @ObjCMethod("init")
    public required override init() { super.init() }
    convenience init(snapshot: EnvironmentSnapshot) {
        self.init()
        kind = snapshot.biometryType
        hash = snapshot.biometryStateHash
    }
    @ObjCMethod("biometryType") func biometryType() -> Int { kind }
    @ObjCMethod("stateHash") func stateHash() -> NSData? { objcData(hash) }
}

@ObjCClass("LADomainStateCompanion")
open class LADomainStateCompanion: NSObject {
    private var types: [Int] = []

    @ObjCMethod("init")
    public required override init() { super.init() }
    convenience init(snapshot: EnvironmentSnapshot) {
        self.init()
        types = snapshot.companionTypes
    }
    @ObjCMethod("availableCompanionTypes") func availableCompanionTypes() -> NSSet { NSSet.make(NSMutableArray.empty()) }
    @ObjCMethod("stateHash") func stateHash() -> NSData? { types.isEmpty ? nil : objcData(types.map { UInt8(truncatingIfNeeded: $0) }) }
    @ObjCMethod("stateHashForCompanionType:") func stateHash(forType type: Int) -> NSData? { types.contains(type) ? objcData([UInt8(truncatingIfNeeded: type)]) : nil }
}

@ObjCClass("LADomainState")
open class LADomainState: NSObject {
    private var biometryPart = LADomainStateBiometry()
    private var companionPart = LADomainStateCompanion()

    @ObjCMethod("init")
    public required override init() { super.init() }
    convenience init(snapshot: EnvironmentSnapshot) {
        self.init()
        biometryPart = LADomainStateBiometry(snapshot: snapshot)
        companionPart = LADomainStateCompanion(snapshot: snapshot)
    }
    @ObjCMethod("biometry") func biometry() -> LADomainStateBiometry { biometryPart }
    @ObjCMethod("companion") func companion() -> LADomainStateCompanion { companionPart }
    @ObjCMethod("stateHash") func stateHash() -> NSData? { nil }
}

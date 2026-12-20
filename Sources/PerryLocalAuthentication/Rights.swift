import PerryObjCInterop
import LocalAuthenticationPrivate

// Requirements, rights, the right store, keys and secrets, over the portable
// models of LocalAuthenticationPrivate. Nothing can be authorized, so the keys
// and the secret fail.

@ObjCClass("LAAuthenticationRequirement")
open class LAAuthenticationRequirement: NSObject {
    var kind = RightRequirement.standard

    @ObjCMethod("init")
    public required override init() { super.init() }
    convenience init(kind: RightRequirement) {
        self.init()
        self.kind = kind
    }
    @ObjCClassMethod("defaultRequirement") static func defaultRequirement() -> LAAuthenticationRequirement { LAAuthenticationRequirement(kind: .standard) }
    @ObjCClassMethod("biometryRequirement") static func biometryRequirement() -> LAAuthenticationRequirement { LAAuthenticationRequirement(kind: .biometry) }
    @ObjCClassMethod("biometryCurrentSetRequirement") static func biometryCurrentSetRequirement() -> LAAuthenticationRequirement { LAAuthenticationRequirement(kind: .biometryCurrentSet) }
    @ObjCClassMethod("biometryRequirementWithFallback:")
    static func biometryRequirement(fallback: LABiometryFallbackRequirement) -> LAAuthenticationRequirement {
        LAAuthenticationRequirement(kind: fallback.passcode ? .biometryWithPasscodeFallback : .biometryWithDefaultFallback)
    }
}

@ObjCClass("LABiometryFallbackRequirement")
open class LABiometryFallbackRequirement: NSObject {
    var passcode = false

    @ObjCMethod("init")
    public required override init() { super.init() }
    @ObjCClassMethod("defaultRequirement") static func defaultRequirement() -> LABiometryFallbackRequirement { LABiometryFallbackRequirement() }
    @ObjCClassMethod("devicePasscodeRequirement") static func devicePasscodeRequirement() -> LABiometryFallbackRequirement {
        let made = LABiometryFallbackRequirement()
        made.passcode = true
        return made
    }
}

@ObjCClass("LARight")
open class LARight: NSObject {
    var model = RightModel()

    @ObjCMethod("init")
    public required override init() { super.init() }
    @ObjCMethod("initWithRequirement:")
    public required init(requirement: LAAuthenticationRequirement) {
        super.init()
        model = RightModel(requirement: requirement.kind)
    }

    @ObjCMethod("state") func state() -> Int { model.phase.rawValue }
    @ObjCMethod("tag") func tag() -> Int { model.tag }
    @ObjCMethod("setTag:") func setTag(_ value: Int) { model.tag = value }

    @ObjCMethod("authorizeWithLocalizedReason:completion:")
    func authorize(localizedReason: String?, completion: ObjCBlock?) { model.authorize { complete(completion, $0) } }
    @ObjCMethod("checkCanAuthorizeWithCompletion:")
    func checkCanAuthorize(completion: ObjCBlock?) { model.checkCanAuthorize { complete(completion, $0) } }
    @ObjCMethod("deauthorizeWithCompletion:")
    func deauthorize(completion: ObjCBlock?) {
        model.deauthorize {
            guard let completion else { return }
            completion.function(as: (@convention(c) (UnsafeMutableRawPointer?) -> Void).self)(completion.object)
        }
    }
}

@ObjCClass("LAPersistedRight")
open class LAPersistedRight: LARight {
    var saved: PersistedRightModel?
    private var keyObject = LAPrivateKey()
    private var secretObject = LASecret()

    @ObjCMethod("init")
    public required override init() { super.init() }
    public required init(requirement: LAAuthenticationRequirement) { super.init(requirement: requirement) }
    convenience init(saved: PersistedRightModel) {
        self.init()
        self.saved = saved
        model = saved.right
        secretObject.saved = saved
    }
    @ObjCMethod("key") func key() -> LAPrivateKey { keyObject }
    @ObjCMethod("secret") func secret() -> LASecret { secretObject }
}

@ObjCClass("LASecret")
open class LASecret: NSObject {
    var saved: PersistedRightModel?

    @ObjCMethod("init")
    public required override init() { super.init() }
    @ObjCMethod("loadDataWithCompletion:")
    func loadData(completion: ObjCBlock?) {
        guard let saved else { complete(completion, nil, AuthenticationFailure.authenticationFailed.error); return }
        saved.loadSecret { bytes, failure in complete(completion, objcData(bytes)?.objcObject, failure) }
    }
}

private let unauthorized = AuthenticationFailure.authenticationFailed.error

@ObjCClass("LAPrivateKey")
open class LAPrivateKey: NSObject {
    private let counterpart = LAPublicKey()

    @ObjCMethod("init")
    public required override init() { super.init() }
    @ObjCMethod("publicKey") func publicKey() -> LAPublicKey { counterpart }
    @ObjCMethod("signData:secKeyAlgorithm:completion:")
    func sign(_ data: NSObject?, algorithm: UnsafeMutableRawPointer?, completion: ObjCBlock?) { complete(completion, nil, unauthorized) }
    @ObjCMethod("canSignUsingSecKeyAlgorithm:") func canSign(_ algorithm: UnsafeMutableRawPointer?) -> Bool { false }
    @ObjCMethod("decryptData:secKeyAlgorithm:completion:")
    func decrypt(_ data: NSObject?, algorithm: UnsafeMutableRawPointer?, completion: ObjCBlock?) { complete(completion, nil, unauthorized) }
    @ObjCMethod("canDecryptUsingSecKeyAlgorithm:") func canDecrypt(_ algorithm: UnsafeMutableRawPointer?) -> Bool { false }
    @ObjCMethod("exchangeKeysWithPublicKey:secKeyAlgorithm:secKeyParameters:completion:")
    func exchangeKeys(_ publicKey: NSObject?, algorithm: UnsafeMutableRawPointer?, parameters: NSObject?, completion: ObjCBlock?) { complete(completion, nil, unauthorized) }
    @ObjCMethod("canExchangeKeysUsingSecKeyAlgorithm:") func canExchangeKeys(_ algorithm: UnsafeMutableRawPointer?) -> Bool { false }
}

@ObjCClass("LAPublicKey")
open class LAPublicKey: NSObject {
    @ObjCMethod("init")
    public required override init() { super.init() }
    @ObjCMethod("exportBytesWithCompletion:") func exportBytes(completion: ObjCBlock?) { complete(completion, nil, unauthorized) }
    @ObjCMethod("encryptData:secKeyAlgorithm:completion:")
    func encrypt(_ data: NSObject?, algorithm: UnsafeMutableRawPointer?, completion: ObjCBlock?) { complete(completion, nil, unauthorized) }
    @ObjCMethod("canEncryptUsingSecKeyAlgorithm:") func canEncrypt(_ algorithm: UnsafeMutableRawPointer?) -> Bool { false }
    @ObjCMethod("verifyData:signature:secKeyAlgorithm:completion:")
    func verify(_ data: NSObject?, signature: NSObject?, algorithm: UnsafeMutableRawPointer?, completion: ObjCBlock?) { complete(completion, unauthorized) }
    @ObjCMethod("canVerifyUsingSecKeyAlgorithm:") func canVerify(_ algorithm: UnsafeMutableRawPointer?) -> Bool { false }
}

nonisolated(unsafe) private let sharedModel = RightStoreModel()

@ObjCClass("LARightStore")
open class LARightStore: NSObject {
    nonisolated(unsafe) static var shared = LARightStore()

    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCClassMethod("sharedStore") static func sharedStore() -> LARightStore { shared }

    @ObjCMethod("rightForIdentifier:completion:")
    func right(identifier: String, completion: ObjCBlock?) {
        guard let found = sharedModel.right(forIdentifier: identifier) else {
            complete(completion, nil, unauthorized)
            return
        }
        complete(completion, LAPersistedRight(saved: found).objcObject, nil)
    }
    @ObjCMethod("saveRight:identifier:completion:")
    func save(_ right: LARight, identifier: String, completion: ObjCBlock?) {
        complete(completion, LAPersistedRight(saved: sharedModel.save(right.model, identifier: identifier)).objcObject, nil)
    }
    @ObjCMethod("saveRight:identifier:secret:completion:")
    func save(_ right: LARight, identifier: String, secret: NSObject?, completion: ObjCBlock?) {
        complete(completion, LAPersistedRight(saved: sharedModel.save(right.model, identifier: identifier, secret: [])).objcObject, nil)
    }
    @ObjCMethod("removeRight:completion:")
    func remove(_ right: LAPersistedRight, completion: ObjCBlock?) {
        complete(completion, right.saved.flatMap { sharedModel.remove(identifier: $0.identifier) ? nil : unauthorized } ?? unauthorized)
    }
    @ObjCMethod("removeRightForIdentifier:completion:")
    func remove(identifier: String, completion: ObjCBlock?) { complete(completion, sharedModel.remove(identifier: identifier) ? nil : unauthorized) }
    @ObjCMethod("removeAllRightsWithCompletion:")
    func removeAll(completion: ObjCBlock?) {
        sharedModel.removeAll()
        complete(completion, nil as Failure?)
    }
}

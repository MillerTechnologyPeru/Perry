import PerryObjCInterop
import LocalAuthenticationPrivate

// LAEnvironment and the snapshot it reports: the environment of a device with
// a passcode mechanism that is not set, and no biometry or companion.

@ObjCClass("LAEnvironmentMechanism")
open class LAEnvironmentMechanism: NSObject {
    var usable = false
    var name = ""
    var icon = ""

    @ObjCMethod("init")
    public required override init() { super.init() }
    @ObjCMethod("isUsable") func isUsable() -> Bool { usable }
    @ObjCMethod("localizedName") func localizedName() -> String { name }
    @ObjCMethod("iconSystemName") func iconSystemName() -> String { icon }
}

@ObjCClass("LAEnvironmentMechanismBiometry")
open class LAEnvironmentMechanismBiometry: LAEnvironmentMechanism {
    var snapshot = EnvironmentSnapshot()

    @ObjCMethod("init")
    public required override init() { super.init() }
    @ObjCMethod("biometryType") func biometryType() -> Int { snapshot.biometryType }
    @ObjCMethod("isEnrolled") func isEnrolled() -> Bool { snapshot.biometryEnrolled }
    @ObjCMethod("isLockedOut") func isLockedOut() -> Bool { snapshot.biometryLockedOut }
    @ObjCMethod("stateHash") func stateHash() -> NSData? { objcData(snapshot.biometryStateHash ?? []) }
    @ObjCMethod("builtInSensorInaccessible") func builtInSensorInaccessible() -> Bool { false }
}

@ObjCClass("LAEnvironmentMechanismCompanion")
open class LAEnvironmentMechanismCompanion: LAEnvironmentMechanism {
    var kind = 1

    @ObjCMethod("init")
    public required override init() { super.init() }
    @ObjCMethod("type") func type() -> Int { kind }
    @ObjCMethod("stateHash") func stateHash() -> NSData? { objcData([UInt8(truncatingIfNeeded: kind)]) }
}

@ObjCClass("LAEnvironmentMechanismUserPassword")
open class LAEnvironmentMechanismUserPassword: LAEnvironmentMechanism {
    var passcodeSet = false

    @ObjCMethod("init")
    public required override init() { super.init() }
    @ObjCMethod("isSet") func isSet() -> Bool { passcodeSet }
}

@ObjCClass("LAEnvironmentState")
open class LAEnvironmentState: NSObject {
    var biometryPart: LAEnvironmentMechanismBiometry?
    var passwordPart = LAEnvironmentMechanismUserPassword()
    var companionParts: [LAEnvironmentMechanismCompanion] = []

    @ObjCMethod("init")
    public required override init() { super.init() }
    convenience init(snapshot: EnvironmentSnapshot) {
        self.init()
        if snapshot.biometryType != 0 {
            let biometry = LAEnvironmentMechanismBiometry()
            biometry.snapshot = snapshot
            biometry.usable = snapshot.biometryEnrolled && !snapshot.biometryLockedOut
            biometry.name = "Biometry"
            biometry.icon = "touchid"
            biometryPart = biometry
        }
        passwordPart.passcodeSet = snapshot.passcodeIsSet
        passwordPart.usable = snapshot.passcodeIsSet
        passwordPart.name = "Passcode"
        passwordPart.icon = "lock"
        companionParts = snapshot.companionTypes.map {
            let companion = LAEnvironmentMechanismCompanion()
            companion.kind = $0
            companion.usable = true
            companion.name = "Companion"
            companion.icon = "applewatch"
            return companion
        }
    }

    @ObjCMethod("biometry") func biometry() -> LAEnvironmentMechanismBiometry? { biometryPart }
    @ObjCMethod("userPassword") func userPassword() -> LAEnvironmentMechanismUserPassword { passwordPart }
    @ObjCMethod("companions") func companions() -> NSArray {
        let array = NSMutableArray.empty()
        companionParts.forEach { array.add($0) }
        return array
    }
    @ObjCMethod("allMechanisms") func allMechanisms() -> NSArray {
        let array = NSMutableArray.empty()
        if let biometryPart { array.add(biometryPart) }
        array.add(passwordPart)
        companionParts.forEach { array.add($0) }
        return array
    }
    @ObjCMethod("copyWithZone:") func copy(zone: UnsafeMutableRawPointer?) -> NSObject { self }
}

@ObjCClass("LAEnvironment")
open class LAEnvironment: NSObject {
    nonisolated(unsafe) static var current = LAEnvironment()

    @ObjCMethod("init")
    public required override init() { super.init() }
    @ObjCClassMethod("currentUser") static func currentUser() -> LAEnvironment { current }
    @ObjCMethod("state") func state() -> LAEnvironmentState { LAEnvironmentState(snapshot: sharedEnvironment.snapshot) }
    /// Observers are accepted; the environment of this provider never changes.
    @ObjCMethod("addObserver:") func addObserver(_ observer: NSObject?) {}
    @ObjCMethod("removeObserver:") func removeObserver(_ observer: NSObject?) {}
}

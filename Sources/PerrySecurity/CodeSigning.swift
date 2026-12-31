import FoundationEssentials
import Glibc
import PerryObjCInterop

// Code signing, as an app asks about its own: there is no code signature
// to check here, so the app's code (SecCode, SecStaticCode) is valid for
// any requirement (SecRequirement), as an untampered signed app is. Its
// signing information is what the app's embedded provisioning profile
// says: its team identifier and bundle identifier. A requirement keeps its
// compiled form (CodeRequirements.swift): the data it was made with, or its
// text's, compiled.

@ObjCClass("__SecCode")
final class SecCodeObject: NSObject {}

@ObjCClass("__SecRequirement")
final class SecRequirementObject: NSObject {
    /// Each requirement's compiled form; none for text the compiler here
    /// doesn't cover.
    static let data = StateTable<RequirementData>()

    @ObjCMethod("dealloc")
    func dealloc() {
        SecRequirementObject.data.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: SecRequirementObject.objCClass.pointer)
    }
}

final class RequirementData {
    let bytes: [UInt8]?
    init(_ bytes: [UInt8]?) { self.bytes = bytes }
}

/// A requirement of the compiled form.
private func requirement(_ bytes: [UInt8]?, _ out: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard let out else { return errSecParam }
    let object = SecRequirementObject.objCClass.ownedInstance()
    SecRequirementObject.data.set(object, RequirementData(bytes))
    out.pointee = object
    return errSecSuccess
}

/// errSecSuccess, errSecParam.
private let errSecSuccess: Int32 = 0
private let errSecParam: Int32 = -50

private func give(_ cls: ObjCClass, _ out: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard let out else { return errSecParam }
    out.pointee = cls.ownedInstance()
    return errSecSuccess
}

@c(_SecCodeCopySelf)
public func SecCodeCopySelf(_ flags: UInt32, _ out: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    give(SecCodeObject.objCClass, out)
}

@c(_SecCodeCopyStaticCode)
public func SecCodeCopyStaticCode(_ code: UnsafeMutableRawPointer?, _ flags: UInt32,
                                  _ out: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    give(SecCodeObject.objCClass, out)
}

@c(_SecStaticCodeCreateWithPath)
public func SecStaticCodeCreateWithPath(_ path: UnsafeMutableRawPointer?, _ flags: UInt32,
                                        _ out: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    give(SecCodeObject.objCClass, out)
}

@c(_SecCodeCopyGuestWithAttributes)
public func SecCodeCopyGuestWithAttributes(_ host: UnsafeMutableRawPointer?, _ attributes: UnsafeMutableRawPointer?, _ flags: UInt32,
                                           _ out: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    give(SecCodeObject.objCClass, out)
}

@c(_SecRequirementCreateWithString)
public func SecRequirementCreateWithString(_ text: UnsafeMutableRawPointer?, _ flags: UInt32,
                                           _ out: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard let text else { return errSecParam }
    return requirement(RequirementCompiler.compile(String(objCArgument: text)), out)
}

@c(_SecRequirementCreateWithStringAndErrors)
public func SecRequirementCreateWithStringAndErrors(_ text: UnsafeMutableRawPointer?, _ flags: UInt32,
                                                    _ errors: UnsafeMutablePointer<UnsafeMutableRawPointer?>?,
                                                    _ out: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    errors?.pointee = nil
    return SecRequirementCreateWithString(text, flags, out)
}

@c(_SecRequirementCreateWithData)
public func SecRequirementCreateWithData(_ data: UnsafeMutableRawPointer?, _ flags: UInt32,
                                         _ out: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard let data else { return errSecParam }
    return requirement(Array(NSData(data).data), out)
}

/// The code's designated requirement, which Sparkle reads to check that an
/// update is signed as the running app is; this code meets any requirement.
@c(_SecCodeCopyDesignatedRequirement)
public func SecCodeCopyDesignatedRequirement(_ code: UnsafeMutableRawPointer?, _ flags: UInt32,
                                             _ out: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard code != nil else { return errSecParam }
    let designated = NSBundle.main().bundleIdentifier().map { "identifier \"\($0)\"" } ?? "always"
    return requirement(RequirementCompiler.compile(designated), out)
}

@c(_SecCodeCheckValidity)
public func SecCodeCheckValidity(_ code: UnsafeMutableRawPointer?, _ flags: UInt32, _ requirement: UnsafeMutableRawPointer?) -> Int32 {
    code == nil ? errSecParam : errSecSuccess
}

@c(_SecCodeCheckValidityWithErrors)
public func SecCodeCheckValidityWithErrors(_ code: UnsafeMutableRawPointer?, _ flags: UInt32, _ requirement: UnsafeMutableRawPointer?,
                                           _ errors: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    errors?.pointee = nil
    return SecCodeCheckValidity(code, flags, requirement)
}

@c(_SecStaticCodeCheckValidity)
public func SecStaticCodeCheckValidity(_ code: UnsafeMutableRawPointer?, _ flags: UInt32, _ requirement: UnsafeMutableRawPointer?) -> Int32 {
    code == nil ? errSecParam : errSecSuccess
}

@c(_SecStaticCodeCheckValidityWithErrors)
public func SecStaticCodeCheckValidityWithErrors(_ code: UnsafeMutableRawPointer?, _ flags: UInt32, _ requirement: UnsafeMutableRawPointer?,
                                                 _ errors: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    errors?.pointee = nil
    return SecStaticCodeCheckValidity(code, flags, requirement)
}

/// The signing information: the identifier, the team identifier from the
/// provisioning profile, and the Info.plist.
@c(_SecCodeCopySigningInformation)
public func SecCodeCopySigningInformation(_ code: UnsafeMutableRawPointer?, _ flags: UInt32,
                                          _ out: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard code != nil, let out else { return errSecParam }
    let bundle = NSBundle.main()
    var entries: [(String, NSObject)] = []
    if let identifier = bundle.bundleIdentifier() { entries.append((CodeSigningKeys.kSecCodeInfoIdentifier, NSObject.string(identifier))) }
    if let team = Signing.teamIdentifier { entries.append((CodeSigningKeys.kSecCodeInfoTeamIdentifier, NSObject.string(team))) }
    let info = NSMutableDictionary.of(entries)
    out.pointee = ObjCRuntime.retain(info.objcObject)
    return errSecSuccess
}

@ObjCConstants
enum CodeSigningKeys {
    static let kSecCodeInfoIdentifier = "identifier"
    static let kSecCodeInfoTeamIdentifier = "teamid"
    static let kSecCodeInfoPList = "info-plist"
    static let kSecCodeInfoFlags = "flags"
    static let kSecCodeInfoFormat = "format"
    static let kSecCodeInfoEntitlementsDict = "entitlements-dict"
    static let kSecCodeInfoCertificates = "certificates"
    static let kSecGuestAttributePid = "pid"
}

enum Signing {
    /// The team identifier in the app's embedded provisioning profile,
    /// whose property list sits in the clear inside its signature.
    nonisolated(unsafe) static let teamIdentifier: String? = {
        let bundle = NSBundle.main().bundlePath()
        for name in ["/Contents/embedded.provisionprofile", "/embedded.mobileprovision"] {
            guard let file = fopen(bundle + name, "rb") else { continue }
            defer { fclose(file) }
            var bytes: [UInt8] = []
            var buffer = [UInt8](repeating: 0, count: 16_384)
            while true {
                let count = fread(&buffer, 1, buffer.count, file)
                if count <= 0 { break }
                bytes += buffer[0..<count]
            }
            let text = String(decoding: bytes, as: UTF8.self)
            // The standard library's search: String.range(of:) is Foundation's, beyond
            // FoundationEssentials.
            guard let key = text.firstRange(of: "<key>TeamIdentifier</key>"),
                  let open = text[key.upperBound...].firstRange(of: "<string>"),
                  let close = text[open.upperBound...].firstRange(of: "</string>") else { continue }
            return String(text[open.upperBound..<close.lowerBound])
        }
        return nil
    }()
}

@ObjCWrapper("NSURL")
final class SecurityURL: NSObject {
    @ObjCMethod("isFileURL") func isFileURL() -> Bool
}

/// Perry opens bundles in place. Its file URLs are never relocated by
/// macOS App Translocation. The return value reports query success.
@c(_SecTranslocateIsTranslocatedURL)
public func SecTranslocateIsTranslocatedURL(_ path: UnsafeMutableRawPointer?,
                                           _ translocated: UnsafeMutablePointer<Bool>?,
                                           _ error: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Bool {
    guard let path, let translocated,
          let url = NSObject(objCArgument: path).as(SecurityURL.self), url.isFileURL() else { return false }
    translocated.pointee = false
    return true
}

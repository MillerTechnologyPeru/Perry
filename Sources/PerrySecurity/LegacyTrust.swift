import FoundationEssentials
import Glibc
import PerryObjCInterop
import SwiftASN1
import X509

// Security's API from before SecTrustEvaluateWithError and SecItem, over
// the certificates, policies and trusts of Certificates.swift, as macOS
// answers it:
//
// - A certificate from a CSSM_DATA, and its DER bytes, at an address that
//   lasts as the certificate does; its issuer's and subject's content, the
//   DER of their names as the certificate has them.
// - Policy searches by CSSM object identifier: SSL, X.509, and the CRL and
//   OCSP revocation policies, each found once; another identifier is
//   searched for and not found. An SSL policy's value is its
//   CSSM_APPLE_TP_SSL_OPTIONS (the server's name and the client flag).
// - A trust's result, with its chain and the evidence of each certificate
//   (in the input, an anchor, a root, expired or not yet valid, and the
//   leaf's failure as CSSM reports it), evaluating it first if need be; its
//   CSSM result code. Keychains and parameters are taken and change
//   nothing, there being no keychains and no CSSM actions here.
// - Trust settings: the system's are its anchors, each trusted with no
//   constraints; the user and the administrator have none.
// - The keychain search list is empty, as there are no keychain files; a
//   keychain opens by its path, as macOS opens one lazily; there are no
//   identity preferences.

private let errSecParam: Int32 = -50
private let itemNotFound: Int32 = -25300           // errSecItemNotFound
private let unknownFormat: Int32 = -25257          // errSecUnknownFormat
private let policyNotFound: Int32 = -25241         // errSecPolicyNotFound
private let noTrustSettings: Int32 = -25263        // errSecNoTrustSettings

/// CSSM's codes for the trust failures Security reports.
private func cssmCode(_ status: Int32) -> Int32 {
    switch status {
    case 0: return 0
    case Status.hostNameMismatch: return -2_147_408_896      // CSSMERR_APPLETP_HOSTNAME_MISMATCH
    case Status.certificateExpired: return -2_147_409_654    // CSSMERR_TP_CERT_EXPIRED
    case Status.certificateNotValidYet: return -2_147_409_653 // CSSMERR_TP_CERT_NOT_VALID_YET
    default: return -2_147_409_622                            // CSSMERR_TP_NOT_TRUSTED
    }
}

// MARK: - Certificates

/// CSSM_DATA: its length (size_t), then a pointer to the bytes.
private func cssmData(_ data: UnsafeRawPointer?) -> Data? {
    guard let data, let bytes = data.load(fromByteOffset: MemoryLayout<Int>.size, as: UnsafeRawPointer?.self) else { return nil }
    let length = data.load(as: Int.self)
    return Data(bytes: bytes, count: length)
}

/// (CSSM_DATA *, CSSM_CERT_TYPE, CSSM_CERT_ENCODING, SecCertificateRef *):
/// the certificate of DER bytes.
@c(_SecCertificateCreateFromData)
public func SecCertificateCreateFromData(_ data: UnsafeRawPointer?, _ type: UInt32, _ encoding: UInt32,
                                         _ certificate: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard let certificate else { return errSecParam }
    certificate.pointee = nil
    guard let der = cssmData(data) else { return errSecParam }
    guard let state = CertificateState(der: der) else { return unknownFormat }
    certificate.pointee = Certificates.object(state)
    return 0
}

/// The DER bytes into a CSSM_DATA, at an address that lasts as the
/// certificate does.
@c(_SecCertificateGetData)
public func SecCertificateGetData(_ certificate: UnsafeMutableRawPointer?, _ data: UnsafeMutableRawPointer?) -> Int32 {
    guard let state = Certificates.state(certificate), let data else { return errSecParam }
    let bytes = state.bytes
    data.storeBytes(of: state.der.count, as: Int.self)
    data.storeBytes(of: UnsafeRawPointer(bytes.baseAddress), toByteOffset: MemoryLayout<Int>.size, as: UnsafeRawPointer?.self)
    return 0
}

private func nameContent(_ certificate: UnsafeMutableRawPointer?, issuer: Bool) -> UnsafeMutableRawPointer? {
    guard let state = Certificates.state(certificate) else { return nil }
    var serializer = DER.Serializer()
    guard (try? serializer.serialize(issuer ? state.certificate.issuer : state.certificate.subject)) != nil else { return nil }
    return ObjCRuntime.retain(NSData.of(Data(serializer.serializedBytes)).objcObject)
}

/// The DER of the issuer's name (+1), as the certificate has it.
@c(_SecCertificateCopyNormalizedIssuerContent)
public func SecCertificateCopyNormalizedIssuerContent(_ certificate: UnsafeMutableRawPointer?,
                                                      _ error: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> UnsafeMutableRawPointer? {
    error?.pointee = nil
    return nameContent(certificate, issuer: true)
}

@c(_SecCertificateCopyNormalizedSubjectContent)
public func SecCertificateCopyNormalizedSubjectContent(_ certificate: UnsafeMutableRawPointer?,
                                                       _ error: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> UnsafeMutableRawPointer? {
    error?.pointee = nil
    return nameContent(certificate, issuer: false)
}

// MARK: - Policy searches

final class PolicySearchState {
    let oid: [UInt8]
    var done = false
    init(oid: [UInt8]) { self.oid = oid }
}

@ObjCClass("__SecPolicySearch")
final class SecPolicySearchObject: NSObject {
    static let states = StateTable<PolicySearchState>()

    @ObjCMethod("dealloc")
    func dealloc() {
        SecPolicySearchObject.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: SecPolicySearchObject.objCClass.pointer)
    }
}

/// The policy of a CSSM object identifier's DER bytes.
private func policy(for oid: [UInt8]) -> PolicyState? {
    let apple: [UInt8] = [0x2A, 0x86, 0x48, 0x86, 0xF7, 0x63, 0x64, 0x01]
    guard oid.count == 9, Array(oid.prefix(8)) == apple else { return nil }
    switch oid[8] {
    case 0x02: return PolicyState(oid: ItemKeys.kSecPolicyAppleX509Basic, ssl: false, server: false, hostname: nil)
    case 0x03: return PolicyState(oid: ItemKeys.kSecPolicyAppleSSL, ssl: true, server: true, hostname: nil)
    case 0x06: return PolicyState(oid: "1.2.840.113635.100.1.20", ssl: false, server: false, hostname: nil)   // CRL
    case 0x07: return PolicyState(oid: "1.2.840.113635.100.1.21", ssl: false, server: false, hostname: nil)   // OCSP
    default: return nil
    }
}

/// (CSSM_CERT_TYPE, const CSSM_OID *, const CSSM_DATA *value, SecPolicySearchRef *).
@c(_SecPolicySearchCreate)
public func SecPolicySearchCreate(_ certificateType: UInt32, _ oid: UnsafeRawPointer?, _ value: UnsafeRawPointer?,
                                  _ search: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard let search else { return errSecParam }
    search.pointee = nil
    guard let bytes = cssmData(oid) else { return errSecParam }
    let object = SecPolicySearchObject.objCClass.ownedInstance()
    SecPolicySearchObject.states.set(object, PolicySearchState(oid: Array(bytes)))
    search.pointee = object
    return 0
}

/// The policy the search is for, once; then errSecPolicyNotFound.
@c(_SecPolicySearchCopyNext)
public func SecPolicySearchCopyNext(_ search: UnsafeMutableRawPointer?, _ policyOut: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard let state = SecPolicySearchObject.states[search], let policyOut else { return errSecParam }
    policyOut.pointee = nil
    guard !state.done, let found = policy(for: state.oid) else { return policyNotFound }
    state.done = true
    policyOut.pointee = Policies.object(found)
    return 0
}

/// An SSL policy's CSSM_APPLE_TP_SSL_OPTIONS: version 1, the server name's
/// length and bytes, and flags (CSSM_APPLE_TP_SSL_CLIENT 1).
@c(_SecPolicySetValue)
public func SecPolicySetValue(_ policy: UnsafeMutableRawPointer?, _ value: UnsafeRawPointer?) -> Int32 {
    guard let state = SecPolicyObject.states[policy], let options = cssmData(value) else { return errSecParam }
    let word = MemoryLayout<Int>.size
    guard state.ssl, options.count >= 8 + 2 * word else { return errSecParam }
    return options.withUnsafeBytes { raw -> Int32 in
        guard raw.loadUnaligned(as: UInt32.self) == 1 else { return errSecParam }
        let length = Int(raw.loadUnaligned(fromByteOffset: 4, as: UInt32.self))
        if let name = raw.loadUnaligned(fromByteOffset: 8, as: UnsafeRawPointer?.self), length > 0 {
            // The length may count a terminating NUL.
            let bytes = UnsafeRawBufferPointer(start: name, count: length).prefix { $0 != 0 }
            state.hostname = String(decoding: bytes, as: UTF8.self)
        } else {
            state.hostname = nil
        }
        state.server = raw.loadUnaligned(fromByteOffset: 8 + word, as: UInt32.self) & 1 == 0
        return 0
    }
}

// MARK: - Trust results

private func evaluatedTrust(_ object: UnsafeMutableRawPointer?) -> TrustState? {
    guard let state = SecTrustObject.states[object] else { return nil }
    if state.result == 0 { state.evaluate() }
    return state
}

/// CSSM_TP_APPLE_EVIDENCE_INFO, 48 bytes on 64-bit: StatusBits, then
/// NumStatusCodes, StatusCodes, Index, DlDbHandle and UniqueRecord.
private func evidence(for state: TrustState) -> UnsafeMutableRawPointer? {
    let chain = state.chain
    guard !chain.isEmpty else { return nil }
    let word = MemoryLayout<Int>.size
    let entrySize = word == 8 ? 48 : 28
    let codes = state.status == 0 ? 0 : 1
    guard let block = calloc(1, chain.count * entrySize + codes * 4) else { return nil }
    let codeArea = block + chain.count * entrySize
    if codes == 1 { codeArea.storeBytes(of: cssmCode(state.status), as: Int32.self) }
    let date = state.verifyDate ?? Date()
    let anchorDERs = Set((state.anchors ?? []).compactMap { Certificates.state($0)?.der } + (state.anchorsOnly ? [] : SystemAnchors.certificates))
    for (index, object) in chain.enumerated() {
        guard let certificate = Certificates.state(object) else { continue }
        var bits: UInt32 = 0
        if date > certificate.certificate.notValidAfter { bits |= 0x1 }     // CSSM_CERT_STATUS_EXPIRED
        if date < certificate.certificate.notValidBefore { bits |= 0x2 }    // CSSM_CERT_STATUS_NOT_VALID_YET
        if state.certificates.contains(object) { bits |= 0x4 }              // CSSM_CERT_STATUS_IS_IN_INPUT_CERTS
        if anchorDERs.contains(certificate.der) { bits |= 0x8 }             // CSSM_CERT_STATUS_IS_IN_ANCHORS
        if certificate.certificate.issuer == certificate.certificate.subject { bits |= 0x10 }   // CSSM_CERT_STATUS_IS_ROOT
        let entry = block + index * entrySize
        entry.storeBytes(of: bits, as: UInt32.self)
        if index == 0, codes == 1 {
            entry.storeBytes(of: UInt32(1), toByteOffset: 4, as: UInt32.self)
            entry.storeBytes(of: UnsafeRawPointer(codeArea), toByteOffset: word == 8 ? 8 : 8, as: UnsafeRawPointer?.self)
        }
        entry.storeBytes(of: UInt32(index), toByteOffset: word == 8 ? 16 : 12, as: UInt32.self)
    }
    return block
}

/// (trust, SecTrustResultType *, CFArrayRef *chain, CSSM_TP_APPLE_EVIDENCE_INFO
/// **): the result, the chain (+1) and its evidence, which lasts until the
/// next result or the trust goes.
@c(_SecTrustGetResult)
public func SecTrustGetResult(_ trust: UnsafeMutableRawPointer?, _ result: UnsafeMutablePointer<UInt32>?,
                              _ chain: UnsafeMutablePointer<UnsafeMutableRawPointer?>?,
                              _ statusChain: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard let state = evaluatedTrust(trust) else { return errSecParam }
    result?.pointee = state.result
    chain?.pointee = ObjCRuntime.retain(NSMutableArray.of(state.chain.map(NSObject.init)).objcObject)
    if let statusChain {
        free(state.evidence)
        state.evidence = evidence(for: state)
        statusChain.pointee = state.evidence
    }
    return 0
}

@c(_SecTrustGetCssmResultCode)
public func SecTrustGetCssmResultCode(_ trust: UnsafeMutableRawPointer?, _ code: UnsafeMutablePointer<Int32>?) -> Int32 {
    guard let state = evaluatedTrust(trust), let code else { return errSecParam }
    code.pointee = cssmCode(state.status)
    return 0
}

@c(_SecTrustSetKeychains)
public func SecTrustSetKeychains(_ trust: UnsafeMutableRawPointer?, _ keychains: UnsafeMutableRawPointer?) -> Int32 {
    SecTrustObject.states[trust] == nil ? errSecParam : 0
}

@c(_SecTrustSetParameters)
public func SecTrustSetParameters(_ trust: UnsafeMutableRawPointer?, _ action: UInt32, _ actionData: UnsafeMutableRawPointer?) -> Int32 {
    SecTrustObject.states[trust] == nil ? errSecParam : 0
}

/// Taken, and not checked: no log here keeps certificates' timestamps.
@c(_SecTrustSetSignedCertificateTimestamps)
public func SecTrustSetSignedCertificateTimestamps(_ trust: UnsafeMutableRawPointer?, _ timestamps: UnsafeMutableRawPointer?) -> Int32 {
    SecTrustObject.states[trust] == nil || timestamps == nil ? errSecParam : 0
}

// MARK: - Trust settings

/// kSecTrustSettingsDomainSystem: the anchors; the user's and the
/// administrator's domains have no settings.
@c(_SecTrustSettingsCopyCertificates)
public func SecTrustSettingsCopyCertificates(_ domain: UInt32, _ certificates: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard domain == 2 else {
        certificates?.pointee = nil
        return noTrustSettings
    }
    return SecTrustCopyAnchorCertificates(certificates)
}

/// A system anchor's settings: none, an empty array, which is trust as a
/// root. Any other certificate has none: errSecItemNotFound.
@c(_SecTrustSettingsCopyTrustSettings)
public func SecTrustSettingsCopyTrustSettings(_ certificate: UnsafeMutableRawPointer?, _ domain: UInt32,
                                              _ settings: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard let settings else { return errSecParam }
    settings.pointee = nil
    guard let state = Certificates.state(certificate) else { return errSecParam }
    guard domain == 2, SystemAnchors.certificates.contains(state.der) else { return itemNotFound }
    settings.pointee = ObjCRuntime.retain(NSMutableArray.of([]).objcObject)
    return 0
}

// MARK: - Keychains and identities

@ObjCClass("__SecKeychain")
final class SecKeychainObject: NSObject {}

@c(_SecKeychainCopySearchList)
public func SecKeychainCopySearchList(_ list: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard let list else { return errSecParam }
    list.pointee = ObjCRuntime.retain(NSMutableArray.of([]).objcObject)
    return 0
}

@c(_SecKeychainOpen)
public func SecKeychainOpen(_ path: UnsafePointer<CChar>?, _ keychain: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard path != nil, let keychain else { return errSecParam }
    keychain.pointee = SecKeychainObject.objCClass.ownedInstance()
    return 0
}

@c(_SecIdentityCopyPreference)
public func SecIdentityCopyPreference(_ name: UnsafeMutableRawPointer?, _ keyUsage: UInt32, _ validIssuers: UnsafeMutableRawPointer?,
                                      _ identity: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    identity?.pointee = nil
    return itemNotFound
}

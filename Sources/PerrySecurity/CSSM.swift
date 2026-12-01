// CDSA, the Common Data Security Architecture under Security's oldest API:
// its CSSM add-in modules (the CSP that keys sign with, the CL that parses
// certificates) and their handles. There are none here: keys sign and
// certificates are parsed by Security's own API (SecKeyCreateSignature,
// SecCertificateCopyValues). So no key, certificate or keychain gives out a
// CSSM handle, key or credentials (errSecUnimplemented), and a CSSM call,
// having no handle it could have been given, fails as macOS fails a call of
// a handle it never gave: CSSMERR_CSSM_INVALID_CONTEXT_HANDLE,
// CSSMERR_CSSM_INVALID_ADDIN_HANDLE, CSSMERR_CSP_INVALID_CONTEXT_HANDLE or
// CSSMERR_CL_INVALID_CL_HANDLE, as the call is of a context, a module, a
// CSP context or the CL.

private let errSecUnimplemented: Int32 = -4
private let invalidContextHandle: Int32 = -2_147_418_048     // CSSMERR_CSSM_INVALID_CONTEXT_HANDLE
private let invalidAddinHandle: Int32 = -2_147_418_032       // CSSMERR_CSSM_INVALID_ADDIN_HANDLE
private let invalidCSPContextHandle: Int32 = -2_147_416_000  // CSSMERR_CSP_INVALID_CONTEXT_HANDLE
private let invalidCLHandle: Int32 = -2_147_417_855          // CSSMERR_CL_INVALID_CL_HANDLE

public typealias CSSMHandle = UInt

// MARK: - Handles from Security's objects

@c(_SecKeyGetCSPHandle)
public func SecKeyGetCSPHandle(_ key: UnsafeMutableRawPointer?, _ handle: UnsafeMutablePointer<CSSMHandle>?) -> Int32 { errSecUnimplemented }

@c(_SecKeyGetCSSMKey)
public func SecKeyGetCSSMKey(_ key: UnsafeMutableRawPointer?, _ cssmKey: UnsafeMutablePointer<UnsafeRawPointer?>?) -> Int32 { errSecUnimplemented }

@c(_SecKeyGetCredentials)
public func SecKeyGetCredentials(_ key: UnsafeMutableRawPointer?, _ operation: UInt32, _ credentialType: UInt32,
                                 _ credentials: UnsafeMutablePointer<UnsafeRawPointer?>?) -> Int32 { errSecUnimplemented }

@c(_SecCertificateGetCLHandle)
public func SecCertificateGetCLHandle(_ certificate: UnsafeMutableRawPointer?, _ handle: UnsafeMutablePointer<CSSMHandle>?) -> Int32 {
    errSecUnimplemented
}

/// The subject as a CSSM_X509_NAME, the CL's parse of it: there is no CL.
@c(_SecCertificateGetSubject)
public func SecCertificateGetSubject(_ certificate: UnsafeMutableRawPointer?, _ subject: UnsafeMutablePointer<UnsafeRawPointer?>?) -> Int32 {
    errSecUnimplemented
}

// MARK: - Contexts

@c(_CSSM_CSP_CreateSignatureContext)
public func CSSM_CSP_CreateSignatureContext(_ csp: CSSMHandle, _ algorithm: UInt32, _ credentials: UnsafeRawPointer?, _ key: UnsafeRawPointer?,
                                            _ context: UnsafeMutablePointer<CSSMHandle>?) -> Int32 { invalidAddinHandle }

@c(_CSSM_UpdateContextAttributes)
public func CSSM_UpdateContextAttributes(_ context: CSSMHandle, _ count: UInt32, _ attributes: UnsafeRawPointer?) -> Int32 {
    invalidContextHandle
}

@c(_CSSM_DeleteContext)
public func CSSM_DeleteContext(_ context: CSSMHandle) -> Int32 { invalidContextHandle }

@c(_CSSM_SignData)
public func CSSM_SignData(_ context: CSSMHandle, _ data: UnsafeRawPointer?, _ count: UInt32, _ digestAlgorithm: UInt32,
                          _ signature: UnsafeMutableRawPointer?) -> Int32 { invalidCSPContextHandle }

// MARK: - The certificate library

@c(_CSSM_CL_CertCache)
public func CSSM_CL_CertCache(_ cl: CSSMHandle, _ certificate: UnsafeRawPointer?, _ cache: UnsafeMutablePointer<CSSMHandle>?) -> Int32 {
    invalidCLHandle
}

@c(_CSSM_CL_CertGetFirstCachedFieldValue)
public func CSSM_CL_CertGetFirstCachedFieldValue(_ cl: CSSMHandle, _ cache: CSSMHandle, _ field: UnsafeRawPointer?,
                                                 _ results: UnsafeMutablePointer<CSSMHandle>?, _ count: UnsafeMutablePointer<UInt32>?,
                                                 _ value: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 { invalidCLHandle }

@c(_CSSM_CL_CertAbortQuery)
public func CSSM_CL_CertAbortQuery(_ cl: CSSMHandle, _ results: CSSMHandle) -> Int32 { invalidCLHandle }

@c(_CSSM_CL_CertAbortCache)
public func CSSM_CL_CertAbortCache(_ cl: CSSMHandle, _ cache: CSSMHandle) -> Int32 { invalidCLHandle }

@c(_CSSM_CL_FreeFieldValue)
public func CSSM_CL_FreeFieldValue(_ cl: CSSMHandle, _ field: UnsafeRawPointer?, _ value: UnsafeMutableRawPointer?) -> Int32 {
    invalidCLHandle
}

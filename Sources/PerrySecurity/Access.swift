import PerryObjCInterop

// SecAccess and SecTrustedApplication: which programs may use an item of a
// keychain file without asking. They are made as given, for programs that
// attach one to what they add; the keychain here keeps each program's items
// apart already, and takes an item's access without keeping it.

private let badParameter: Int32 = 4   // what macOS answers for a NULL name or result

@ObjCClass("__SecTrustedApplication")
final class SecTrustedApplicationObject: NSObject {
    @ObjCMethod("_cfTypeID") func cfTypeID() -> UInt { TypeIDs.trustedApplication }
}

@ObjCClass("__SecAccess")
final class SecAccessObject: NSObject {
    @ObjCMethod("_cfTypeID") func cfTypeID() -> UInt { TypeIDs.access }
}

@c(_SecTrustedApplicationGetTypeID) public func SecTrustedApplicationGetTypeID() -> UInt { TypeIDs.trustedApplication }
@c(_SecAccessGetTypeID) public func SecAccessGetTypeID() -> UInt { TypeIDs.access }

/// A null path names the calling application. The per-application keychain
/// can represent that identity, but cannot authorize an external executable.
@c(_SecTrustedApplicationCreateFromPath)
public func SecTrustedApplicationCreateFromPath(_ path: UnsafePointer<CChar>?, _ application: SecOut?) -> Int32 {
    guard let application else { return -50 } // errSecParam
    application.pointee = nil
    guard path == nil else { return -4 } // errSecUnimplemented
    application.pointee = SecTrustedApplicationObject.objCClass.ownedInstance()
    return 0
}

/// OSStatus SecTrustedApplicationCreateApplicationGroup(const char *group,
/// SecCertificateRef anchor, SecTrustedApplicationRef *): the programs of one
/// of Apple's groups, such as "AirPort" (+1).
@c(_SecTrustedApplicationCreateApplicationGroup)
public func SecTrustedApplicationCreateApplicationGroup(_ group: UnsafePointer<CChar>?, _ anchor: UnsafeMutableRawPointer?, _ application: SecOut?) -> Int32 {
    application?.pointee = SecTrustedApplicationObject.objCClass.ownedInstance()
    return 0
}

/// OSStatus SecAccessCreate(CFStringRef descriptor, CFArrayRef trustedlist,
/// SecAccessRef *): an item's access, shown to users by `descriptor` (+1).
@c(_SecAccessCreate)
public func SecAccessCreate(_ descriptor: UnsafeMutableRawPointer?, _ trusted: UnsafeMutableRawPointer?, _ access: SecOut?) -> Int32 {
    guard descriptor != nil, let access else { return badParameter }
    access.pointee = SecAccessObject.objCClass.ownedInstance()
    return 0
}

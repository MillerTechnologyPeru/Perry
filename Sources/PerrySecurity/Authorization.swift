import PerryObjCInterop

// Authorization Services: references to authorization sessions, and the
// rights asked of them. There is no administrator to ask for a password
// here, so a session is made and freed, but rights are not granted: asked
// for without interaction, errAuthorizationInteractionNotAllowed; with it,
// errAuthorizationDenied, as when the user can't authenticate. A session
// asked for no rights is made at once.

private let success: Int32 = 0
private let invalidSet: Int32 = -60001             // errAuthorizationInvalidSet
private let invalidRef: Int32 = -60002             // errAuthorizationInvalidRef
private let denied: Int32 = -60005                 // errAuthorizationDenied
private let interactionNotAllowed: Int32 = -60007  // errAuthorizationInteractionNotAllowed

/// kAuthorizationFlagInteractionAllowed and kAuthorizationFlagExtendRights.
private let interactionAllowed: UInt32 = 1 << 0, extendRights: UInt32 = 1 << 1

@ObjCClass("__AuthorizationRef")
final class AuthorizationObject: NSObject {
    /// The references made and not yet freed.
    static let live = StateTable<Live>()
}

final class Live {}

/// AuthorizationRights: a count, then a pointer to the items.
private func rightCount(_ rights: UnsafeRawPointer?) -> Int {
    guard let rights else { return 0 }
    return Int(rights.load(as: UInt32.self))
}

/// Whether the rights asked for are granted; the status when they aren't.
private func grant(_ rights: UnsafeRawPointer?, _ flags: UInt32) -> Int32 {
    guard rightCount(rights) > 0, flags & extendRights != 0 else { return success }
    return flags & interactionAllowed == 0 ? interactionNotAllowed : denied
}

@c(_AuthorizationCreate)
public func AuthorizationCreate(_ rights: UnsafeRawPointer?, _ environment: UnsafeRawPointer?, _ flags: UInt32,
                                _ authorization: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    authorization?.pointee = nil
    let status = grant(rights, flags)
    guard status == success else { return status }
    // Asked for no reference, the rights alone are checked.
    guard let authorization else { return success }
    let object = AuthorizationObject.objCClass.ownedInstance()
    AuthorizationObject.live.set(object, Live())
    authorization.pointee = object
    return success
}

@c(_AuthorizationFree)
public func AuthorizationFree(_ authorization: UnsafeMutableRawPointer?, _ flags: UInt32) -> Int32 {
    guard let authorization, AuthorizationObject.live[authorization] != nil else { return invalidRef }
    AuthorizationObject.live.remove(authorization)
    ObjCRuntime.release(authorization)
    return success
}

/// (authorization, rights, environment, flags, AuthorizationRights
/// **authorizedRights): granted only when no rights are asked to be extended.
@c(_AuthorizationCopyRights)
public func AuthorizationCopyRights(_ authorization: UnsafeMutableRawPointer?, _ rights: UnsafeRawPointer?, _ environment: UnsafeRawPointer?,
                                    _ flags: UInt32, _ authorizedRights: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    authorizedRights?.pointee = nil
    guard let authorization, AuthorizationObject.live[authorization] != nil else { return invalidRef }
    guard rights != nil else { return invalidSet }
    return grant(rights, flags)
}

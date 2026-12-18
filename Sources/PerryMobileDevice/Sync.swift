import Glibc

// The AMS calls iTunes makes before it syncs or backs up a device. Apple's
// answer to each comes from helper programs (AppleMobileSync, AppleMobileBackup)
// that this provider does not run, so what iTunes is told is that sync
// services are off, no data class has any settings yet, and there are no
// backups on this computer to restore from. Each returns 0 on success and
// writes its answer through the pointer it was given.

@c(_AMSIsSyncServicesEnabled)
public func AMSIsSyncServicesEnabled(_ enabled: UnsafeMutablePointer<UInt8>?) -> Int32 {
    mobileTrace("AMSIsSyncServicesEnabled -> 0 (off)")
    enabled?.pointee = 0
    return 0
}

@c(_AMSGetDataClassInfoForTarget)
public func AMSGetDataClassInfoForTarget(_ target: Int, _ info: UnsafeMutablePointer<UnsafeRawPointer?>?) -> Int32 {
    mobileTrace("AMSGetDataClassInfoForTarget -> 0 (empty)")
    guard target != 0, let info else { return 3 }
    info.pointee = CF.dictionary([]).map { UnsafeRawPointer($0) }
    return 0
}

@c(_AMSCopySourcesForRestoreCompatibleWith)
public func AMSCopySourcesForRestoreCompatibleWith(_ device: Int, _ sources: UnsafeMutablePointer<UnsafeRawPointer?>?) -> Int32 {
    mobileTrace("AMSCopySourcesForRestoreCompatibleWith -> 0 (none)")
    guard let sources else { return 3 }
    sources.pointee = CF.array([]).map { UnsafeRawPointer($0) }
    return 0
}

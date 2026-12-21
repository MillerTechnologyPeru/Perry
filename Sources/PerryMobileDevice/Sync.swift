import Glibc

// The AMS calls iTunes makes before it syncs or backs up a device. Apple's
// answer to each comes from helper programs (AppleMobileSync, AppleMobileBackup)
// that this provider does not run, so what iTunes is told is that sync
// services are off, no data class has any settings yet, and there are no
// backups on this computer to restore from. Each returns 0 on success and
// writes its answer through the pointer it was given.

@c(_AMSIsSyncServicesEnabled)
public func AMSIsSyncServicesEnabled(_ enabled: UnsafeMutablePointer<UInt8>?) -> Int32 {
    mobileTrace("AMSIsSyncServicesEnabled -> 1 (on)")
    enabled?.pointee = 1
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
    guard let sources else { return 3 }
    // The backups on this computer, each as its Info.plist.
    var found: [CFRef] = []
    let root = backupRoot()
    if let handle = opendir(root) {
        while let entry = readdir(handle) {
            let name = withUnsafePointer(to: entry.pointee.d_name) { $0.withMemoryRebound(to: CChar.self, capacity: 256) { String(cString: $0) } }
            guard name.count == 40, let bytes = readFile(root + "/" + name + "/Info.plist"), let info = CF.propertyList(xml: bytes) else { continue }
            found.append(info)
        }
        closedir(handle)
    }
    mobileTrace("AMSCopySourcesForRestoreCompatibleWith -> \(found.count) backups")
    let array = CF.array(objects: found)
    found.forEach { CF.release($0) }
    sources.pointee = array.map { UnsafeRawPointer($0) }
    return 0
}

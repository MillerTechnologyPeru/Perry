import Glibc
import PerryObjCInterop

// Mac apps' alone: armv7 runs only iOS apps, so it has none of this.
#if !arch(arm)
// More of Launch Services: items' information and kinds, and the handlers
// for URLs and content types, of which there are none here, as no other
// app is installed; opening a URL in one fails the same way.

/// The quarantine properties' keys, which a downloaded file's
/// NSURLQuarantinePropertiesKey dictionary holds.
@ObjCConstants
enum QuarantineConstants {
    static let kLSQuarantineAgentNameKey = "LSQuarantineAgentName"
    static let kLSQuarantineAgentBundleIdentifierKey = "LSQuarantineAgentBundleIdentifier"
    static let kLSQuarantineTimeStampKey = "LSQuarantineTimeStamp"
    static let kLSQuarantineTypeKey = "LSQuarantineType"
    static let kLSQuarantineTypeWebDownload = "LSQuarantineTypeWebDownload"
    static let kLSQuarantineTypeOtherDownload = "LSQuarantineTypeOtherDownload"
    static let kLSQuarantineDataURLKey = "LSQuarantineDataURL"
    static let kLSQuarantineOriginURLKey = "LSQuarantineOriginURL"
}

private let applicationNotFound: Int32 = -10814   // kLSApplicationNotFoundErr

private func noApplication(_ what: String) -> Int32 {
    let line = "perry: CoreServices: no app here to open \(what)\n"
    line.withCString { _ = write(2, $0, strlen($0)) }
    return applicationNotFound
}

/// The 64-bit CoreServices provider has no registered application database.
@c(_LSFindApplicationForInfo)
public func LSFindApplicationForInfo(_ creator: UInt32, _ bundleIdentifier: UnsafeRawPointer?, _ name: UnsafeRawPointer?,
                                     _ ref: UnsafeMutableRawPointer?, _ url: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    url?.pointee = nil
    return applicationNotFound
}

@c(_LSGetApplicationForInfo)
public func LSGetApplicationForInfo(_ type: UInt32, _ creator: UInt32, _ fileExtension: UnsafeRawPointer?,
                                   _ roles: UInt32, _ ref: UnsafeMutableRawPointer?,
                                   _ url: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    url?.pointee = nil
    return applicationNotFound
}

@c(_LSCopyDefaultApplicationURLForURL)
public func LSCopyDefaultApplicationURLForURL(_ url: UnsafeMutableRawPointer?, _ roles: UInt32,
                                              _ error: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> UnsafeMutableRawPointer? {
    error?.pointee = nil
    return nil
}

@c(_LSCopyDefaultApplicationURLForContentType)
public func LSCopyDefaultApplicationURLForContentType(_ type: UnsafeMutableRawPointer?, _ roles: UInt32,
                                                      _ error: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> UnsafeMutableRawPointer? {
    error?.pointee = nil
    return nil
}

/// PyObjC imports this private enumeration entry point during CoreServices
/// setup. With no Launch Services database the caller owns an empty array.
@c(__LSCopyAllApplicationURLs)
public func copyAllApplicationURLs(_ urls: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) {
    urls?.pointee = NSMutableArray.empty().objCOwnedReturnValue()
}

@c(_LSCopyApplicationURLsForURL)
public func LSCopyApplicationURLsForURL(_ url: UnsafeMutableRawPointer?, _ roles: UInt32) -> UnsafeMutableRawPointer? {
    guard url != nil else { return nil }
    // There are no registered external handlers. Callers enumerate and
    // release the result even when no applications match the URL.
    return NSMutableArray.empty().objCOwnedReturnValue()
}

@c(_LSCopyAllHandlersForURLScheme)
public func LSCopyAllHandlersForURLScheme(_ scheme: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? { nil }

/// The bundle identifiers apps set as schemes' handlers, by lowercased
/// scheme, for this process alone.
nonisolated(unsafe) private var schemeHandlers: [String: String] = [:]

/// OSStatus LSSetDefaultHandlerForURLScheme(CFStringRef scheme, CFStringRef bundleID).
@c(_LSSetDefaultHandlerForURLScheme)
public func LSSetDefaultHandlerForURLScheme(_ scheme: UnsafeMutableRawPointer?, _ bundleIdentifier: UnsafeMutableRawPointer?) -> Int32 {
    guard let scheme, let bundleIdentifier else { return -50 }
    schemeHandlers[String(objCArgument: scheme).lowercased()] = String(objCArgument: bundleIdentifier)
    return 0
}

/// CFStringRef LSCopyDefaultHandlerForURLScheme(CFStringRef scheme): the
/// handler set for it, or NULL.
@c(_LSCopyDefaultHandlerForURLScheme)
public func LSCopyDefaultHandlerForURLScheme(_ scheme: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    guard let scheme, let handler = schemeHandlers[String(objCArgument: scheme).lowercased()] else { return nil }
    return NSObject.string(handler).objCOwnedReturnValue()
}

/// OSStatus LSSetDefaultRoleHandlerForContentType(CFStringRef type,
/// LSRolesMask, CFStringRef bundleID): kept for this process alone.
@c(_LSSetDefaultRoleHandlerForContentType)
public func LSSetDefaultRoleHandlerForContentType(_ type: UnsafeMutableRawPointer?, _ roles: UInt32, _ bundleIdentifier: UnsafeMutableRawPointer?) -> Int32 {
    guard type != nil, bundleIdentifier != nil else { return -50 }
    return 0
}

/// Electron's launch of Launch Services' connection: nothing to connect.
@c(__LSSetApplicationLaunchServicesServerConnectionStatus)
public func LSSetApplicationLaunchServicesServerConnectionStatus(_ status: UInt64, _ block: UnsafeRawPointer?) {}

@c(_LSCopyAllRoleHandlersForContentType)
public func LSCopyAllRoleHandlersForContentType(_ type: UnsafeMutableRawPointer?, _ roles: UInt32) -> UnsafeMutableRawPointer? { nil }

@c(_LSCopyDefaultRoleHandlerForContentType)
public func LSCopyDefaultRoleHandlerForContentType(_ type: UnsafeMutableRawPointer?, _ roles: UInt32) -> UnsafeMutableRawPointer? { nil }

/// OSStatus LSOpenFromURLSpec(const LSLaunchURLSpec *, CFURLRef *launched):
/// the spec starts with the application's URL, then the URLs to open.
@c(_LSOpenFromURLSpec)
public func LSOpenFromURLSpec(_ spec: UnsafeRawPointer?, _ launched: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    launched?.pointee = nil
    guard let spec else { return -50 }
    let urls = spec.loadUnaligned(fromByteOffset: 8, as: UInt.self)
    let text = UnsafeMutableRawPointer(bitPattern: urls).map { NSObject($0).describedByObject() } ?? "an app"
    return noApplication(text)
}

/// OSStatus LSOpenURLsWithRole(CFArrayRef, LSRolesMask, const AEKeyDesc *,
/// const LSApplicationParameters *, ProcessSerialNumber *, CFIndex).
@c(_LSOpenURLsWithRole)
public func LSOpenURLsWithRole(_ urls: UnsafeMutableRawPointer?, _ roles: UInt32, _ event: UnsafeRawPointer?, _ parameters: UnsafeRawPointer?,
                               _ processes: UnsafeMutableRawPointer?, _ maximum: Int) -> Int32 {
    noApplication(urls.map { NSObject($0).describedByObject() } ?? "URLs")
}

/// An item's path, its name's extension and whether it's a folder.
private func itemFacts(_ path: String) -> (leaf: String, pathExtension: String, stat: stat?) {
    let leaf = String(path.split(separator: "/").last ?? "/")
    let dot = leaf.lastIndex(of: ".").flatMap { $0 == leaf.startIndex ? nil : $0 }
    let pathExtension = dot.map { String(leaf[leaf.index(after: $0)...]) } ?? ""
    var info = stat()
    return (leaf, pathExtension, lstat(path, &info) == 0 ? info : nil)
}

/// OSStatus LSCopyItemInfoForURL(CFURLRef, LSRequestedInfo, LSItemInfoRecord *):
/// the record is { flags, filetype, creator, CFStringRef extension } packed
/// to 2 bytes. Types and creators are 0, as files here have none.
@c(_LSCopyItemInfoForURL)
public func LSCopyItemInfoForURL(_ url: UnsafeMutableRawPointer?, _ requested: UInt32, _ record: UnsafeMutableRawPointer?) -> Int32 {
    guard let url, let record else { return -50 }
    return copyItemInfo(at: DisplayNameURL(url).path(), requested: requested, into: record)
}

#if !arch(arm)
@c(_LSCopyItemInfoForRef)
public func LSCopyItemInfoForRef(_ ref: UnsafeRawPointer?, _ requested: UInt32, _ record: UnsafeMutableRawPointer?) -> Int32 {
    guard let path = FileRefs.path(of: ref), let record else { return -50 }
    return copyItemInfo(at: path, requested: requested, into: record)
}
#endif

private func copyItemInfo(at path: String?, requested: UInt32, into record: UnsafeMutableRawPointer) -> Int32 {
    #if arch(i386) || arch(powerpc)
    // The 32-bit Mac record also has an icon name pointer and a kind ID.
    let recordSize = 24
    #else
    let recordSize = 20
    #endif
    record.initializeMemory(as: UInt8.self, repeating: 0, count: recordSize)
    guard let path else { return -43 }
    let facts = itemFacts(path)
    guard let info = facts.stat else { return -43 }   // fnfErr
    let mode = info.st_mode & 0o170000
    var flags: UInt32 = 0
    if requested & 0x7D != 0 {   // any of the flags
        if mode == 0o040000 {   // a folder
            flags |= 0x8   // kLSItemInfoIsContainer
            let pathExtension = facts.pathExtension.lowercased()
            if ["app", "bundle", "framework", "plugin", "kext", "pkg", "rtfd", "xcodeproj", "bbprojectd"].contains(pathExtension) {
                flags |= 0x2   // kLSItemInfoIsPackage
            }
            if pathExtension == "app" { flags |= 0x4 | 0x80 }   // kLSItemInfoIsApplication, kLSItemInfoIsNativeApp
        } else {
            flags |= 0x1   // kLSItemInfoIsPlainFile
        }
        if mode == 0o120000 { flags |= 0x20 }   // kLSItemInfoIsSymlink
        if facts.leaf.hasPrefix(".") { flags |= 0x40 }   // kLSItemInfoIsInvisible
        if path == "/" { flags |= 0x1000 }   // kLSItemInfoIsVolume
    }
    #if !arch(arm)
    if requested & 0x40 != 0, hasHiddenExtension(at: path) { flags |= 0x0010_0000 } // kLSItemInfoExtensionIsHidden
    #endif
    record.storeBytes(of: flags, as: UInt32.self)
    if requested & 0x1 != 0, !facts.pathExtension.isEmpty {   // kLSRequestExtension
        let pathExtension = NSObject.string(facts.pathExtension).objCOwnedReturnValue()
        record.storeBytes(of: UInt(bitPattern: pathExtension), toByteOffset: 12, as: UInt.self)
    }
    return 0
}

/// OSStatus LSCopyKindStringForTypeInfo(OSType, OSType creator, CFStringRef
/// extension, CFStringRef *): the kind the Finder shows, from the type
/// database's description of the extension's type.
@c(_LSCopyKindStringForTypeInfo)
public func LSCopyKindStringForTypeInfo(_ type: UInt32, _ creator: UInt32, _ pathExtension: UnsafeMutableRawPointer?,
                                        _ kind: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard let kind else { return -50 }
    let result: String
    if type == 0x666F_6C64 {   // 'fold'
        result = "Folder"
    } else if type == 0x4150_504C {   // 'APPL'
        result = "Application"
    } else if let pathExtension {
        let name = String(objCArgument: pathExtension)
        let record = Database.preferred(tag: name, tagClass: TagClass.filenameExtension, conformingTo: nil)
        result = record.dynamic || record.description == nil ? "\(name.uppercased()) Document" : record.description!
    } else {
        result = "Document"
    }
    kind.pointee = NSObject.string(result).objCOwnedReturnValue()
    return 0
}

/// OSStatus LSGetExtensionInfo(UniCharCount, const UniChar[], UniCharCount *start):
/// where the name's extension starts, after its last period, or
/// kLSInvalidExtensionIndex when it has none (no period, or only a leading
/// or trailing one).
@c(_LSGetExtensionInfo)
public func LSGetExtensionInfo(_ length: Int, _ name: UnsafePointer<UInt16>?, _ start: UnsafeMutablePointer<Int>?) -> Int32 {
    guard let start, length >= 0, length == 0 || name != nil else { return -50 }
    start.pointee = -1   // kLSInvalidExtensionIndex, ULONG_MAX
    guard let name, length > 0 else { return 0 }
    let units = UnsafeBufferPointer(start: name, count: length)
    if let dot = units.lastIndex(of: 0x2E), dot > 0, dot < length - 1 {
        start.pointee = dot + 1
    }
    return 0
}

// Launch Services' notifications, private: of apps launching, quitting and coming
// to the front. Perry has none to send yet; a request is taken, with an
// identifier of its own, and nothing is ever called.

nonisolated(unsafe) private var notificationRequests: Int = 0

/// _LSScheduleNotificationFunction(session, function, context, flags,
/// run loop, mode): a request for notifications, which _LSModifyNotification
/// then says which of to send. Never zero.
@c(__LSScheduleNotificationFunction)
public func _LSScheduleNotificationFunction(_ session: Int32, _ function: UnsafeRawPointer?, _ context: UnsafeMutableRawPointer?,
                                            _ flags: UInt32, _ runLoop: UnsafeMutableRawPointer?,
                                            _ mode: UnsafeMutableRawPointer?) -> Int {
    notificationRequests += 1
    return notificationRequests
}

/// _LSGetCurrentApplicationASN(): the current app's serial number as Launch
/// Services' object. None here.
@c(__LSGetCurrentApplicationASN)
public func _LSGetCurrentApplicationASN() -> UnsafeMutableRawPointer? { nil }

/// _LSModifyNotification(request, count, notifications, ...): the
/// notifications a request is for. Taken, as there are none to send.
@c(__LSModifyNotification)
public func _LSModifyNotification(_ request: Int, _ count: UInt32, _ notifications: UnsafePointer<UInt32>?,
                                  _ a: UnsafeRawPointer?, _ b: UnsafeRawPointer?, _ c: UnsafeRawPointer?,
                                  _ d: UnsafeRawPointer?) -> Int32 {
    0
}
#endif

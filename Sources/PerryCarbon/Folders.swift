import CPerryCarbon
import GraphiteCore
import GraphiteFiles
import Synchronization

// The rest of the Folder Manager: the descriptors of the folders FindFolder
// knows, which a program may add to; the routings of files of a type from
// one folder to another, which it may set and ask for; the procedures it
// registers to hear of folders changing; and what asks which folder a
// place is, or is inside.

private struct FolderDescriptor {
    var flags: UInt32
    var folderClass: UInt32
    var location: UInt32
    var badgeSignature: UInt32
    var badgeType: UInt32
    var name: PascalString
}

private struct FolderRoute: Hashable {
    var fileType: UInt32
    var from: UInt32
}

private struct FolderState {
    /// In the order added.
    var types: [UInt32] = []
    var descriptors: [UInt32: FolderDescriptor] = [:]
    var routeOrder: [FolderRoute] = []
    var routes: [FolderRoute: (to: UInt32, flags: UInt32)] = [:]
    var procedures: [(procedure: UInt, refCon: UInt)] = []

    init() {
        // The folders FindFolder finds here, each in the user's folder or
        // its Library.
        let known: [(String, String, String)] = [
            ("cusr", "", "root"), ("dlib", "Library", "cusr"), ("pref", "Preferences", "dlib"), ("asup", "Application Support", "dlib"),
            ("cach", "Caches", "dlib"), ("font", "Fonts", "dlib"), ("fnts", "Fonts", "dlib"), ("fram", "Frameworks", "dlib"),
            ("logs", "Logs", "dlib"), ("ssnd", "Sounds", "dlib"), ("docs", "Documents", "cusr"), ("desk", "Desktop", "cusr"),
            ("µdoc", "Music", "cusr"), ("pdoc", "Pictures", "cusr"), ("mdoc", "Movies", "cusr"), ("down", "Downloads", "cusr"),
            ("trsh", ".Trash", "cusr"), ("sdat", "Shared", "cusr"), ("apps", "Applications", "cusr"), ("temp", "tmp", "root"),
            ("chew", "tmp", "root"),
        ]
        for (type, name, location) in known {
            let code = FourCharCode(stringLiteral: type).rawValue
            types.append(code)
            descriptors[code] = FolderDescriptor(flags: 0, folderClass: FourCharCode("relf").rawValue,
                                                 location: FourCharCode(stringLiteral: location).rawValue, badgeSignature: 0, badgeType: 0,
                                                 name: PascalString(name) ?? PascalString())
        }
    }
}

private let folderState = Mutex(FolderState())

/// A path with no empty names, "." or "..".
private func standardized(_ path: String) -> String {
    var names: [Substring] = []
    for name in path.split(separator: "/") where name != "." {
        if name == ".." { _ = names.popLast() } else { names.append(name) }
    }
    return "/" + names.joined(separator: "/")
}

/// A folder type's folder, if it is there.
private func folderPath(_ volume: Int16, _ type: UInt32) -> String? {
    try? CoreServicesFiles.folder(volume: volume, type: type, create: false)
}

// MARK: - Finding folders

/// OSErr FindFolderExtended(FSVolumeRefNum, OSType folderType, Boolean
/// createFolder, UInt32 flags, void *data, FSVolumeRefNum *foundVRefNum,
/// SInt32 *foundDirID): FindFolder, its flags and data for folders of
/// kinds there are none of.
@c(_FindFolderExtended)
public func FindFolderExtended(_ volume: Int16, _ type: UInt32, _ create: UInt8, _ flags: UInt32, _ data: UnsafeMutableRawPointer?,
                               _ foundVolume: UnsafeMutablePointer<Int16>?, _ foundDirectory: UnsafeMutablePointer<Int32>?) -> Int16 {
    FindFolder(volume, type, create, foundVolume, foundDirectory)
}

/// OSErr FSFindFolderExtended(FSVolumeRefNum, OSType, Boolean, UInt32
/// flags, void *data, FSRef *foundRef).
@c(_FSFindFolderExtended)
public func FSFindFolderExtended(_ volume: Int16, _ type: UInt32, _ create: UInt8, _ flags: UInt32, _ data: UnsafeMutableRawPointer?,
                                 _ ref: UnsafeMutableRawPointer?) -> Int16 {
    do {
        return CoreServicesFiles.store(try CoreServicesFiles.folder(volume: volume, type: type, create: create != 0), in: ref)
    } catch {
        return error.osErr
    }
}

/// OSErr ReleaseFolder(FSVolumeRefNum, OSType): nothing is held of a
/// folder found.
@c(_ReleaseFolder) public func ReleaseFolder(_ volume: Int16, _ type: UInt32) -> Int16 { 0 }

/// OSErr InvalidateFolderDescriptorCache(FSVolumeRefNum, SInt32 dirID):
/// folders are looked for each time.
@c(_InvalidateFolderDescriptorCache) public func InvalidateFolderDescriptorCache(_ volume: Int16, _ directory: Int32) -> Int16 { 0 }

// MARK: - Descriptors

/// OSErr AddFolderDescriptor(FolderType, FolderDescFlags, FolderClass,
/// FolderLocation, OSType badgeSignature, OSType badgeType,
/// ConstStrFileNameParam name, Boolean replaceFlag): duplicateFolderDescErr
/// for a type there is one of, unless it is to be replaced.
@c(_AddFolderDescriptor)
public func AddFolderDescriptor(_ type: UInt32, _ flags: UInt32, _ folderClass: UInt32, _ location: UInt32, _ badgeSignature: UInt32,
                                _ badgeType: UInt32, _ folderName: UnsafePointer<UInt8>?, _ replace: UInt8) -> Int16 {
    let descriptor = FolderDescriptor(flags: flags, folderClass: folderClass, location: location, badgeSignature: badgeSignature,
                                      badgeType: badgeType, name: name(folderName))
    return folderState.withLock { state in
        if state.descriptors[type] != nil {
            guard replace != 0 else { return -4271 }            // duplicateFolderDescErr
        } else {
            state.types.append(type)
        }
        state.descriptors[type] = descriptor
        return 0
    }
}

/// OSErr GetFolderDescriptor(FolderType, Size descSize, FolderDesc *):
/// badFolderDescErr for a type with none.
@c(_GetFolderDescriptor)
public func GetFolderDescriptor(_ type: UInt32, _ size: Int, _ descriptor: UnsafeMutableRawPointer?) -> Int16 {
    // FolderDesc: its size, its type, flags, class and location, its
    // badge's signature and type, four bytes kept, and a Str63.
    let full = 96
    guard let descriptor, size >= 4 else { return MacError.parameter.osErr }
    guard let found = folderState.withLock({ $0.descriptors[type] }) else { return -4270 }   // badFolderDescErr
    var bytes = [UInt8](repeating: 0, count: full)
    bytes.withUnsafeMutableBytes { buffer in
        buffer.storeBytes(of: full, as: Int.self)
        for (index, value) in [type, found.flags, found.folderClass, found.location, found.badgeSignature, found.badgeType].enumerated() {
            buffer.storeBytes(of: value, toByteOffset: MemoryLayout<Int>.size + 4 * index, as: UInt32.self)
        }
    }
    let nameAt = MemoryLayout<Int>.size + 28
    let text = Array(found.name.bytes.prefix(63))
    bytes[nameAt] = UInt8(text.count)
    bytes.replaceSubrange(nameAt + 1 ..< nameAt + 1 + text.count, with: text)
    descriptor.copyMemory(from: bytes, byteCount: min(size, full))
    return 0
}

/// OSErr GetFolderTypes(UInt32 requestedTypeCount, UInt32 *totalTypeCount,
/// FolderType *theTypes): the types with descriptors, as many as asked for.
@c(_GetFolderTypes)
public func GetFolderTypes(_ requested: UInt32, _ total: UnsafeMutablePointer<UInt32>?, _ types: UnsafeMutablePointer<UInt32>?) -> Int16 {
    let all = folderState.withLock { $0.types }
    total?.pointee = UInt32(all.count)
    if let types {
        for (index, type) in all.prefix(Int(requested)).enumerated() { types[index] = type }
    }
    return 0
}

/// OSErr RemoveFolderDescriptor(FolderType): no error for a type that has
/// none.
@c(_RemoveFolderDescriptor)
public func RemoveFolderDescriptor(_ type: UInt32) -> Int16 {
    folderState.withLock { state in
        state.descriptors.removeValue(forKey: type)
        state.types.removeAll { $0 == type }
        return 0
    }
}

/// A folder type's name: its folder's if it is there, else its
/// descriptor's.
private func folderName(_ volume: Int16, _ type: UInt32) -> String? {
    if let path = folderPath(volume, type), let leaf = path.split(separator: "/").last { return FileNames.hfs(String(leaf)) }
    guard let name = folderState.withLock({ $0.descriptors[type]?.name }), !name.bytes.isEmpty else { return nil }
    return name.description
}

/// OSErr GetFolderName(FSVolumeRefNum, OSType, FSVolumeRefNum
/// *foundVRefNum, StrFileName).
@c(_GetFolderName)
public func GetFolderName(_ volume: Int16, _ type: UInt32, _ foundVolume: UnsafeMutablePointer<Int16>?, _ folder: UnsafeMutablePointer<UInt8>?) -> Int16 {
    guard let text = folderName(volume, type) else { return MacError.fileNotFound.osErr }
    foundVolume?.pointee = fileSystem.volume.reference
    store(PascalString(text) ?? PascalString(), at: folder, capacity: 64)
    return 0
}

/// OSStatus GetFolderNameUnicode(FSVolumeRefNum, OSType, FSVolumeRefNum
/// *foundVRefNum, HFSUniStr255 *).
@c(_GetFolderNameUnicode)
public func GetFolderNameUnicode(_ volume: Int16, _ type: UInt32, _ foundVolume: UnsafeMutablePointer<Int16>?,
                                 _ folder: UnsafeMutablePointer<HFSUniStr255>?) -> Int32 {
    guard let text = folderName(volume, type) else { return Int32(MacError.fileNotFound.osErr) }
    foundVolume?.pointee = fileSystem.volume.reference
    store(text, in: folder)
    return 0
}

// MARK: - Which folder a place is

/// The first folder type, of those with descriptors, whose folder a path is.
private func identify(_ path: String, _ volume: Int16) -> UInt32? {
    let (types, descriptors) = folderState.withLock { ($0.types, $0.descriptors) }
    let place = standardized(path)
    return types.first { type in
        // kFolderNeverMatchedInIdentifyFolder.
        guard descriptors[type].map({ $0.flags & 0x100 == 0 }) ?? true else { return false }
        return folderPath(volume, type).map { standardized($0) == place } ?? false
    }
}

/// OSErr IdentifyFolder(FSVolumeRefNum, SInt32 dirID, FolderType *):
/// fnfErr for a folder that is none of FindFolder's. A volume's own folder
/// is told as its desktop ('dtop').
@c(_IdentifyFolder)
public func IdentifyFolder(_ volume: Int16, _ directory: Int32, _ type: UnsafeMutablePointer<UInt32>?) -> Int16 {
    guard let path = fileSystem.path(ofDirectory: DirectoryID(UInt32(bitPattern: directory))) else { return MacError.directoryNotFound.osErr }
    guard let found = identify(path, volume) ?? (directory == 2 ? 0x6474_6F70 : nil) else { return MacError.fileNotFound.osErr }
    type?.pointee = found
    return 0
}

private func enclosed(_ path: String?, _ volume: Int16, _ type: UInt32, _ result: UnsafeMutablePointer<UInt8>?) -> Int16 {
    guard let result, let path else { return MacError.parameter.osErr }
    result.pointee = 0
    guard let folder = folderPath(volume, type).map({ standardized($0) }) else { return MacError.fileNotFound.osErr }
    let place = standardized(path)
    guard fileSystem.lookUp(place) != nil else { return MacError.fileNotFound.osErr }
    result.pointee = place == folder || place.hasPrefix(folder == "/" ? "/" : folder + "/") ? 1 : 0
    return 0
}

/// OSErr DetermineIfPathIsEnclosedByFolder(FSVolumeRefNum domainOrVRefNum,
/// OSType folderType, const UInt8 *utf8Path, Boolean pathIsRealPath,
/// Boolean *outResult): whether a path is a special folder or in one.
@c(_DetermineIfPathIsEnclosedByFolder)
public func DetermineIfPathIsEnclosedByFolder(_ volume: Int16, _ type: UInt32, _ path: UnsafePointer<CChar>?, _ isReal: UInt8,
                                              _ result: UnsafeMutablePointer<UInt8>?) -> Int16 {
    enclosed(path.map { String(cString: $0) }, volume, type, result)
}

/// OSErr FSDetermineIfRefIsEnclosedByFolder(FSVolumeRefNum, OSType, const
/// FSRef *, Boolean *outResult).
@c(_FSDetermineIfRefIsEnclosedByFolder)
public func FSDetermineIfRefIsEnclosedByFolder(_ volume: Int16, _ type: UInt32, _ ref: UnsafeRawPointer?, _ result: UnsafeMutablePointer<UInt8>?) -> Int16 {
    enclosed(CoreServicesFiles.path(of: ref), volume, type, result)
}

/// OSErr FSpDetermineIfSpecIsEnclosedByFolder(FSVolumeRefNum, OSType,
/// const FSSpec *, Boolean *outResult).
@c(_FSpDetermineIfSpecIsEnclosedByFolder)
public func FSpDetermineIfSpecIsEnclosedByFolder(_ volume: Int16, _ type: UInt32, _ spec: UnsafePointer<FSSpec>?,
                                                 _ result: UnsafeMutablePointer<UInt8>?) -> Int16 {
    enclosed(path(of: spec), volume, type, result)
}

// MARK: - Routings

/// OSErr AddFolderRouting(OSType fileType, FolderType routeFromFolder,
/// FolderType routeToFolder, RoutingFlags, Boolean replaceFlag):
/// duplicateRoutingErr for a file type and folder routed already.
@c(_AddFolderRouting)
public func AddFolderRouting(_ fileType: UInt32, _ from: UInt32, _ to: UInt32, _ flags: UInt32, _ replace: UInt8) -> Int16 {
    folderState.withLock { state in
        let route = FolderRoute(fileType: fileType, from: from)
        if state.routes[route] != nil {
            guard replace != 0 else { return -4274 }            // duplicateRoutingErr
        } else {
            state.routeOrder.append(route)
        }
        state.routes[route] = (to, flags)
        return 0
    }
}

/// OSErr RemoveFolderRouting(OSType fileType, FolderType routeFromFolder):
/// routingNotFoundErr for none.
@c(_RemoveFolderRouting)
public func RemoveFolderRouting(_ fileType: UInt32, _ from: UInt32) -> Int16 {
    folderState.withLock { state in
        let route = FolderRoute(fileType: fileType, from: from)
        guard state.routes.removeValue(forKey: route) != nil else { return -4275 }   // routingNotFoundErr
        state.routeOrder.removeAll { $0 == route }
        return 0
    }
}

/// OSErr FindFolderRouting(OSType fileType, FolderType routeFromFolder,
/// FolderType *routeToFolder, RoutingFlags *).
@c(_FindFolderRouting)
public func FindFolderRouting(_ fileType: UInt32, _ from: UInt32, _ to: UnsafeMutablePointer<UInt32>?, _ flags: UnsafeMutablePointer<UInt32>?) -> Int16 {
    guard let found = folderState.withLock({ $0.routes[FolderRoute(fileType: fileType, from: from)] }) else { return -4275 }
    to?.pointee = found.to
    flags?.pointee = found.flags
    return 0
}

/// OSErr GetFolderRoutings(UInt32 requestedRoutingCount, UInt32
/// *totalRoutingCount, Size routingSize, FolderRouting *): each a record of
/// its size, the file type, the folders from and to, and the flags.
@c(_GetFolderRoutings)
public func GetFolderRoutings(_ requested: UInt32, _ total: UnsafeMutablePointer<UInt32>?, _ size: Int, _ routings: UnsafeMutableRawPointer?) -> Int16 {
    let (order, routes) = folderState.withLock { ($0.routeOrder, $0.routes) }
    total?.pointee = UInt32(order.count)
    let full = MemoryLayout<Int>.size + 16
    guard let routings, size >= full else { return routings == nil ? 0 : MacError.parameter.osErr }
    for (index, route) in order.prefix(Int(requested)).enumerated() {
        let record = routings + index * size
        guard let to = routes[route] else { continue }
        record.storeBytes(of: full, as: Int.self)
        for (field, value) in [route.fileType, route.from, to.to, to.flags].enumerated() {
            record.storeBytes(of: value, toByteOffset: MemoryLayout<Int>.size + 4 * field, as: UInt32.self)
        }
    }
    return 0
}

// MARK: - Notification

private typealias FolderNotification = @convention(c) (UInt32, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> Int32

/// OSErr FolderManagerRegisterNotificationProc(FolderManagerNotificationUPP,
/// void *refCon, UInt32 options): a procedure told of what
/// FolderManagerRegisterCallNotificationProcs is told.
@c(_FolderManagerRegisterNotificationProc)
public func FolderManagerRegisterNotificationProc(_ procedure: UnsafeMutableRawPointer?, _ refCon: UnsafeMutableRawPointer?, _ options: UInt32) -> Int16 {
    guard let procedure else { return MacError.parameter.osErr }
    folderState.withLock { $0.procedures.append((UInt(bitPattern: procedure), UInt(bitPattern: refCon))) }
    return 0
}

/// OSErr FolderManagerUnregisterNotificationProc(
/// FolderManagerNotificationUPP, void *refCon).
@c(_FolderManagerUnregisterNotificationProc)
public func FolderManagerUnregisterNotificationProc(_ procedure: UnsafeMutableRawPointer?, _ refCon: UnsafeMutableRawPointer?) -> Int16 {
    folderState.withLock { state in
        let key = (UInt(bitPattern: procedure), UInt(bitPattern: refCon))
        guard let index = state.procedures.firstIndex(where: { $0 == key }) else { return MacError.parameter.osErr }
        state.procedures.remove(at: index)
        return 0
    }
}

/// OSStatus FolderManagerRegisterCallNotificationProcs(OSType message,
/// void *arg, UInt32 options): tells each procedure registered, and
/// answers with the first error one gives.
@c(_FolderManagerRegisterCallNotificationProcs)
public func FolderManagerRegisterCallNotificationProcs(_ message: UInt32, _ argument: UnsafeMutableRawPointer?, _ options: UInt32) -> Int32 {
    var result: Int32 = 0
    for (procedure, refCon) in folderState.withLock({ $0.procedures }) {
        guard let pointer = UnsafeMutableRawPointer(bitPattern: procedure) else { continue }
        let status = unsafeBitCast(pointer, to: FolderNotification.self)(message, argument, UnsafeMutableRawPointer(bitPattern: refCon))
        if result == 0 { result = status }
    }
    return result
}

@c(_NewFolderManagerNotificationUPP)
public func NewFolderManagerNotificationUPP(_ procedure: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? { procedure }
@c(_DisposeFolderManagerNotificationUPP) public func DisposeFolderManagerNotificationUPP(_ procedure: UnsafeMutableRawPointer?) {}

@c(_InvokeFolderManagerNotificationUPP)
public func InvokeFolderManagerNotificationUPP(_ message: UInt32, _ argument: UnsafeMutableRawPointer?, _ refCon: UnsafeMutableRawPointer?,
                                               _ procedure: UnsafeMutableRawPointer?) -> Int32 {
    guard let procedure else { return 0 }
    return unsafeBitCast(procedure, to: FolderNotification.self)(message, argument, refCon)
}

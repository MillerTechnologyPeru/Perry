import CPerryCarbon
import Glibc
import GraphiteCore
import GraphiteFiles

// The Alias Manager's calls by FSSpec, and the rest of those by FSRef.
// An alias record is CoreServices' FSNewAlias's: its user type (4 bytes),
// its size (2), then Graphite's record of the item's path and its device
// and inode, by which an item that moved is found. There are no alias
// files: nothing is one, and resolving one gives the item itself.

private let aliasHeaderSize = 6

/// The record a handle has.
private func storage(_ alias: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    alias?.assumingMemoryBound(to: UnsafeMutableRawPointer?.self).pointee
}

private func alias(at record: UnsafeRawPointer?) -> Alias? {
    guard let record else { return nil }
    let size = Int(record.loadUnaligned(fromByteOffset: 4, as: UInt16.self))
    guard size > aliasHeaderSize else { return nil }
    return try? Alias(record: UnsafeRawBufferPointer(start: record + aliasHeaderSize, count: size - aliasHeaderSize))
}

/// An alias record's bytes, with a user type.
private func bytes(of alias: Alias, userType: UInt32 = 0) -> [UInt8]? {
    let record = alias.record
    let size = aliasHeaderSize + record.count
    guard size <= 0xFFFF else { return nil }
    var bytes = [UInt8](repeating: 0, count: aliasHeaderSize)
    bytes.withUnsafeMutableBytes {
        $0.storeBytes(of: userType, as: UInt32.self)
        $0.storeBytes(of: UInt16(size), toByteOffset: 4, as: UInt16.self)
    }
    return bytes + record
}

private func make(_ made: Alias?, in alias: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int16 {
    guard let alias else { return MacError.parameter.osErr }
    alias.pointee = nil
    guard let made else { return MacError.fileNotFound.osErr }
    guard let bytes = bytes(of: made) else { return MacError.parameter.osErr }
    guard let handle = Handles.make(bytes) else { return MacError.memoryFull.osErr }
    alias.pointee = handle
    return 0
}

/// Where an alias's item is now, and whether the alias had it elsewhere:
/// the alias is made one of where it is, as resolving one that needs
/// updating leaves it.
private func resolve(_ handle: UnsafeMutableRawPointer?) throws(MacError) -> (path: String, changed: Bool) {
    guard let handle, let record = storage(handle), let alias = alias(at: record) else { throw .parameter }
    let found = try alias.resolve(in: fileSystem)
    if found.changed, let moved = try? Alias(target: found.path),
       let new = bytes(of: moved, userType: record.loadUnaligned(as: UInt32.self)) {
        _ = Handles.set(handle, to: new)
    }
    return found
}

private func isFolder(_ path: String) -> Bool {
    var status = stat()
    return stat(path, &status) == 0 && status.st_mode & S_IFMT == S_IFDIR
}

// MARK: - Making aliases

/// OSErr NewAlias(const FSSpec *fromFile, const FSSpec *target,
/// AliasHandle *): an alias of the target, by its path whatever it is
/// relative to. fnfErr for a target that isn't there.
@c(_NewAlias)
public func NewAlias(_ from: UnsafePointer<FSSpec>?, _ target: UnsafePointer<FSSpec>?, _ alias: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int16 {
    make(path(of: target).flatMap { fileSystem.lookUp($0) }.flatMap { try? Alias(target: $0) }, in: alias)
}

/// OSErr NewAliasMinimal(const FSSpec *target, AliasHandle *).
@c(_NewAliasMinimal)
public func NewAliasMinimal(_ target: UnsafePointer<FSSpec>?, _ alias: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int16 {
    NewAlias(nil, target, alias)
}

/// OSErr NewAliasMinimalFromFullPath(short fullPathLength, const void
/// *fullPath, ConstStr32Param zoneName, ConstStr31Param serverName,
/// AliasHandle *): an alias of a full path, its names between colons from
/// the volume's, whether or not anything is there.
@c(_NewAliasMinimalFromFullPath)
public func NewAliasMinimalFromFullPath(_ length: Int16, _ fullPath: UnsafeRawPointer?, _ zone: UnsafePointer<UInt8>?, _ server: UnsafePointer<UInt8>?,
                                        _ alias: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int16 {
    guard let fullPath, length > 0 else { return MacError.parameter.osErr }
    let text = PascalString(bytes: Array(UnsafeRawBufferPointer(start: fullPath, count: Int(length)))).description
    var names = text.split(separator: ":", omittingEmptySubsequences: true).map { FileNames.posix(String($0)) }
    guard !names.isEmpty else { return MacError.parameter.osErr }
    let volume = names.removeFirst()
    let root = volume == fileSystem.volume.name ? "" : "/Volumes/" + volume
    let path = names.isEmpty ? (root.isEmpty ? "/" : root) : root + "/" + names.joined(separator: "/")
    return make(Alias(path: path, isDirectory: text.hasSuffix(":")), in: alias)
}

private func newAlias(parent: UnsafeRawPointer?, _ length: Int, _ name: UnsafePointer<UInt16>?,
                      _ alias: UnsafeMutablePointer<UnsafeMutableRawPointer?>?, _ isDirectory: UnsafeMutablePointer<UInt8>?) -> Int16 {
    guard let folder = CoreServicesFiles.path(of: parent), let leaf = unicodeName(length, name) else { return MacError.parameter.osErr }
    let path = folder == "/" ? "/" + leaf : folder + "/" + leaf
    isDirectory?.pointee = isFolder(path) ? 1 : 0
    return make(try? Alias(target: path), in: alias)
}

/// OSErr FSNewAliasUnicode(const FSRef *fromFile, const FSRef
/// *targetParentRef, UniCharCount targetNameLength, const UniChar
/// *targetName, AliasHandle *, Boolean *isDirectory).
@c(_FSNewAliasUnicode)
public func FSNewAliasUnicode(_ from: UnsafeRawPointer?, _ parent: UnsafeRawPointer?, _ length: Int, _ name: UnsafePointer<UInt16>?,
                              _ alias: UnsafeMutablePointer<UnsafeMutableRawPointer?>?, _ isDirectory: UnsafeMutablePointer<UInt8>?) -> Int16 {
    newAlias(parent: parent, length, name, alias, isDirectory)
}

/// OSErr FSNewAliasMinimalUnicode(const FSRef *targetParentRef,
/// UniCharCount, const UniChar *, AliasHandle *, Boolean *isDirectory).
@c(_FSNewAliasMinimalUnicode)
public func FSNewAliasMinimalUnicode(_ parent: UnsafeRawPointer?, _ length: Int, _ name: UnsafePointer<UInt16>?,
                                     _ alias: UnsafeMutablePointer<UnsafeMutableRawPointer?>?, _ isDirectory: UnsafeMutablePointer<UInt8>?) -> Int16 {
    newAlias(parent: parent, length, name, alias, isDirectory)
}

/// OSStatus FSNewAliasFromPath(const char *fromFilePath, const char
/// *targetPath, OptionBits, AliasHandle *, Boolean *isDirectory).
@c(_FSNewAliasFromPath)
public func FSNewAliasFromPath(_ from: UnsafePointer<CChar>?, _ target: UnsafePointer<CChar>?, _ flags: UInt32,
                               _ alias: UnsafeMutablePointer<UnsafeMutableRawPointer?>?, _ isDirectory: UnsafeMutablePointer<UInt8>?) -> Int32 {
    guard let target else { return Int32(MacError.parameter.osErr) }
    let path = String(cString: target)
    isDirectory?.pointee = isFolder(path) ? 1 : 0
    return Int32(make(try? Alias(target: path), in: alias))
}

// MARK: - Resolving aliases

/// OSErr ResolveAliasWithMountFlags(const FSSpec *fromFile, AliasHandle,
/// FSSpec *target, Boolean *wasChanged, unsigned long mountFlags): where
/// the alias's item is now; fnfErr, with the spec of where it was, if it
/// is nowhere.
@c(_ResolveAliasWithMountFlags)
public func ResolveAliasWithMountFlags(_ from: UnsafePointer<FSSpec>?, _ handle: UnsafeMutableRawPointer?, _ target: UnsafeMutablePointer<FSSpec>?,
                                       _ changed: UnsafeMutablePointer<UInt8>?, _ flags: UInt) -> Int16 {
    changed?.pointee = 0
    guard let alias = alias(at: storage(handle)) else { return MacError.parameter.osErr }
    do {
        let (path, moved) = try resolve(handle)
        store(fileSystem.spec(forPath: path), in: target)
        changed?.pointee = moved ? 1 : 0
        return 0
    } catch {
        store(fileSystem.spec(forPath: alias.path), in: target)
        return error.osErr
    }
}

/// OSErr ResolveAlias(const FSSpec *fromFile, AliasHandle, FSSpec *target,
/// Boolean *wasChanged).
@c(_ResolveAlias)
public func ResolveAlias(_ from: UnsafePointer<FSSpec>?, _ handle: UnsafeMutableRawPointer?, _ target: UnsafeMutablePointer<FSSpec>?,
                         _ changed: UnsafeMutablePointer<UInt8>?) -> Int16 {
    ResolveAliasWithMountFlags(from, handle, target, changed, 0)
}

/// OSErr FollowFinderAlias(const FSSpec *fromFile, AliasHandle, Boolean
/// logon, FSSpec *target, Boolean *wasChanged): as the Finder resolves one.
@c(_FollowFinderAlias)
public func FollowFinderAlias(_ from: UnsafePointer<FSSpec>?, _ handle: UnsafeMutableRawPointer?, _ logon: UInt8,
                              _ target: UnsafeMutablePointer<FSSpec>?, _ changed: UnsafeMutablePointer<UInt8>?) -> Int16 {
    ResolveAliasWithMountFlags(from, handle, target, changed, 0)
}

/// OSErr FSFollowFinderAlias(FSRef *fromFile, AliasHandle, Boolean logon,
/// FSRef *target, Boolean *wasChanged).
@c(_FSFollowFinderAlias)
public func FSFollowFinderAlias(_ from: UnsafeMutableRawPointer?, _ handle: UnsafeMutableRawPointer?, _ logon: UInt8,
                                _ target: UnsafeMutableRawPointer?, _ changed: UnsafeMutablePointer<UInt8>?) -> Int16 {
    changed?.pointee = 0
    do {
        let (path, moved) = try resolve(handle)
        changed?.pointee = moved ? 1 : 0
        return CoreServicesFiles.store(path, in: target)
    } catch {
        return error.osErr
    }
}

/// OSErr MatchAlias(const FSSpec *fromFile, unsigned long rulesMask,
/// AliasHandle, short *aliasCount, FSSpecArrayPtr, Boolean *needsUpdate,
/// AliasFilterUPP, void *yourDataPtr): the items an alias may be of, which
/// is the one it resolves to; the filter isn't asked about it.
@c(_MatchAlias)
public func MatchAlias(_ from: UnsafePointer<FSSpec>?, _ rules: UInt, _ handle: UnsafeMutableRawPointer?, _ count: UnsafeMutablePointer<Int16>?,
                       _ list: UnsafeMutablePointer<FSSpec>?, _ needsUpdate: UnsafeMutablePointer<UInt8>?, _ filter: UnsafeMutableRawPointer?,
                       _ data: UnsafeMutableRawPointer?) -> Int16 {
    needsUpdate?.pointee = 0
    guard let count, count.pointee >= 1, list != nil else { return MacError.parameter.osErr }
    count.pointee = 0
    do {
        let (path, moved) = try resolve(handle)
        store(fileSystem.spec(forPath: path), in: list)
        count.pointee = 1
        needsUpdate?.pointee = moved ? 1 : 0
        return 0
    } catch {
        // An item that is nowhere is still listed, where it was.
        if error == .fileNotFound, let alias = alias(at: storage(handle)) {
            store(fileSystem.spec(forPath: alias.path), in: list)
            count.pointee = 1
        }
        return error.osErr
    }
}

@c(_MatchAliasNoUI)
public func MatchAliasNoUI(_ from: UnsafePointer<FSSpec>?, _ rules: UInt, _ handle: UnsafeMutableRawPointer?, _ count: UnsafeMutablePointer<Int16>?,
                           _ list: UnsafeMutablePointer<FSSpec>?, _ needsUpdate: UnsafeMutablePointer<UInt8>?, _ filter: UnsafeMutableRawPointer?,
                           _ data: UnsafeMutableRawPointer?) -> Int16 {
    MatchAlias(from, rules, handle, count, list, needsUpdate, filter, data)
}

private typealias RefFilter = @convention(c) (UnsafeRawPointer?, UnsafeMutablePointer<UInt8>?, UnsafeMutableRawPointer?) -> UInt8

private func matchRefs(_ handle: UnsafeMutableRawPointer?, _ count: UnsafeMutablePointer<Int16>?, _ list: UnsafeMutableRawPointer?,
                       _ needsUpdate: UnsafeMutablePointer<UInt8>?, filter: RefFilter?, _ data: UnsafeMutableRawPointer?) -> Int16 {
    needsUpdate?.pointee = 0
    guard let count, count.pointee >= 1, let list else { return MacError.parameter.osErr }
    count.pointee = 0
    do {
        let (path, moved) = try resolve(handle)
        let stored = CoreServicesFiles.store(path, in: list)
        guard stored == 0 else { return stored }
        // The filter says true for an item to leave out.
        var quit: UInt8 = 0
        if let filter, filter(UnsafeRawPointer(list), &quit, data) != 0 { return MacError.fileNotFound.osErr }
        count.pointee = 1
        needsUpdate?.pointee = moved ? 1 : 0
        return 0
    } catch {
        return error.osErr
    }
}

/// OSErr FSMatchAlias(const FSRef *fromFile, unsigned long rulesMask,
/// AliasHandle, short *aliasCount, FSRef *aliasList, Boolean *needsUpdate,
/// AliasFilterUPP, void *yourDataPtr): its filter, which is given a
/// catalog parameter block, isn't asked.
@c(_FSMatchAlias)
public func FSMatchAlias(_ from: UnsafeRawPointer?, _ rules: UInt, _ handle: UnsafeMutableRawPointer?, _ count: UnsafeMutablePointer<Int16>?,
                         _ list: UnsafeMutableRawPointer?, _ needsUpdate: UnsafeMutablePointer<UInt8>?, _ filter: UnsafeMutableRawPointer?,
                         _ data: UnsafeMutableRawPointer?) -> Int16 {
    matchRefs(handle, count, list, needsUpdate, filter: nil, data)
}

@c(_FSMatchAliasNoUI)
public func FSMatchAliasNoUI(_ from: UnsafeRawPointer?, _ rules: UInt, _ handle: UnsafeMutableRawPointer?, _ count: UnsafeMutablePointer<Int16>?,
                             _ list: UnsafeMutableRawPointer?, _ needsUpdate: UnsafeMutablePointer<UInt8>?, _ filter: UnsafeMutableRawPointer?,
                             _ data: UnsafeMutableRawPointer?) -> Int16 {
    matchRefs(handle, count, list, needsUpdate, filter: nil, data)
}

/// OSStatus FSMatchAliasBulk(const FSRef *fromFile, unsigned long
/// rulesMask, AliasHandle, short *aliasCount, FSRef *aliasList, Boolean
/// *needsUpdate, FSAliasFilterProcPtr, void *yourDataPtr): its filter is
/// given the item's FSRef.
@c(_FSMatchAliasBulk)
public func FSMatchAliasBulk(_ from: UnsafeRawPointer?, _ rules: UInt, _ handle: UnsafeMutableRawPointer?, _ count: UnsafeMutablePointer<Int16>?,
                             _ list: UnsafeMutableRawPointer?, _ needsUpdate: UnsafeMutablePointer<UInt8>?, _ filter: UnsafeMutableRawPointer?,
                             _ data: UnsafeMutableRawPointer?) -> Int32 {
    Int32(matchRefs(handle, count, list, needsUpdate, filter: filter.map { unsafeBitCast($0, to: RefFilter.self) }, data))
}

// MARK: - Updating aliases

/// An alias made one of another item, its user type kept.
private func update(_ handle: UnsafeMutableRawPointer?, to target: String?, _ changed: UnsafeMutablePointer<UInt8>?) -> Int16 {
    changed?.pointee = 0
    guard let handle, let record = storage(handle) else { return MacError.parameter.osErr }
    guard let target = target.flatMap({ fileSystem.lookUp($0) }), let made = try? Alias(target: target) else { return MacError.fileNotFound.osErr }
    let userType = record.loadUnaligned(as: UInt32.self)
    guard let new = bytes(of: made, userType: userType) else { return MacError.parameter.osErr }
    // An alias brought up to date is reported changed, whatever it had.
    guard new == Handles.bytes(handle) || Handles.set(handle, to: new) else { return MacError.memoryFull.osErr }
    changed?.pointee = 1
    return 0
}

/// OSErr UpdateAlias(const FSSpec *fromFile, const FSSpec *target,
/// AliasHandle, Boolean *wasChanged).
@c(_UpdateAlias)
public func UpdateAlias(_ from: UnsafePointer<FSSpec>?, _ target: UnsafePointer<FSSpec>?, _ handle: UnsafeMutableRawPointer?,
                        _ changed: UnsafeMutablePointer<UInt8>?) -> Int16 {
    update(handle, to: path(of: target), changed)
}

/// OSErr FSUpdateAlias(const FSRef *fromFile, const FSRef *target,
/// AliasHandle, Boolean *wasChanged).
@c(_FSUpdateAlias)
public func FSUpdateAlias(_ from: UnsafeRawPointer?, _ target: UnsafeRawPointer?, _ handle: UnsafeMutableRawPointer?,
                          _ changed: UnsafeMutablePointer<UInt8>?) -> Int16 {
    update(handle, to: CoreServicesFiles.path(of: target), changed)
}

// MARK: - What an alias says

/// The names of an alias's path, the item's last.
private func names(of alias: Alias) -> [String] {
    alias.path.split(separator: "/").map { FileNames.hfs(String($0)) }
}

/// OSErr GetAliasInfo(AliasHandle, AliasInfoType index, Str63): the item's
/// name (0), a folder's that many above it, or the volume's (-1), its
/// server's (-2) or its zone's (-3), of which there are none. Empty past
/// the volume's own folder.
@c(_GetAliasInfo)
public func GetAliasInfo(_ handle: UnsafeMutableRawPointer?, _ index: Int16, _ string: UnsafeMutablePointer<UInt8>?) -> Int16 {
    guard let alias = alias(at: storage(handle)), index >= -3 else { return MacError.parameter.osErr }
    let names = names(of: alias)
    let text: String
    switch index {
    case -1: text = fileSystem.volume.name
    case -3, -2: text = ""
    default: text = Int(index) < names.count ? names[names.count - 1 - Int(index)] : ""
    }
    store(PascalString(text) ?? PascalString(), at: string, capacity: 64)
    return 0
}

/// OSStatus FSCopyAliasInfo(AliasHandle, HFSUniStr255 *targetName,
/// HFSUniStr255 *volumeName, CFStringRef *pathString, FSAliasInfoBitmap
/// *whichInfo, FSAliasInfo *): what the alias has of its item without
/// resolving it: its name, its path, whether it is a folder, its node.
@c(_FSCopyAliasInfo)
public func FSCopyAliasInfo(_ handle: UnsafeMutableRawPointer?, _ targetName: UnsafeMutablePointer<HFSUniStr255>?,
                            _ volumeName: UnsafeMutablePointer<HFSUniStr255>?, _ pathString: UnsafeMutablePointer<UnsafeMutableRawPointer?>?,
                            _ which: UnsafeMutablePointer<UInt32>?, _ info: UnsafeMutableRawPointer?) -> Int32 {
    guard let alias = alias(at: storage(handle)) else { return Int32(MacError.parameter.osErr) }
    store(alias.path.split(separator: "/").last.map(String.init) ?? fileSystem.volume.name, in: targetName)
    store(fileSystem.volume.name, in: volumeName)
    pathString?.pointee = carbon_copy_string(alias.path)
    var valid: UInt32 = 0
    if let info {
        // FSAliasInfo, its fields at two-byte alignment: parentDirID at
        // 24, nodeID at 28, isDirectory at 40 of 42 bytes.
        memset(info, 0, 42)
        if let inode = alias.inode {
            info.storeBytes(of: UInt32(truncatingIfNeeded: inode), toByteOffset: 28, as: UInt32.self)
            let parent = alias.path.split(separator: "/").dropLast().joined(separator: "/")
            if let id = fileSystem.directoryID(ofFolder: "/" + parent) {
                info.storeBytes(of: id.rawValue, toByteOffset: 24, as: UInt32.self)
                valid |= 0x10                                   // kFSAliasInfoIDs
            }
            info.storeBytes(of: UInt8(alias.isDirectory ? 1 : 0), toByteOffset: 40, as: UInt8.self)
            valid |= 0x08                                       // kFSAliasInfoIsDirectory
        }
    }
    which?.pointee = valid
    return 0
}

/// Size GetAliasSizeFromPtr(const AliasRecord *).
@c(_GetAliasSizeFromPtr)
public func GetAliasSizeFromPtr(_ record: UnsafeRawPointer?) -> Int {
    record.map { Int($0.loadUnaligned(fromByteOffset: 4, as: UInt16.self)) } ?? 0
}

/// OSType GetAliasUserTypeFromPtr(const AliasRecord *): the four bytes a
/// program keeps for itself at a record's start.
@c(_GetAliasUserTypeFromPtr)
public func GetAliasUserTypeFromPtr(_ record: UnsafeRawPointer?) -> UInt32 {
    record.map { $0.loadUnaligned(as: UInt32.self) } ?? 0
}

@c(_GetAliasUserType)
public func GetAliasUserType(_ handle: UnsafeMutableRawPointer?) -> UInt32 {
    GetAliasUserTypeFromPtr(UnsafeRawPointer(storage(handle)))
}

@c(_SetAliasUserTypeWithPtr)
public func SetAliasUserTypeWithPtr(_ record: UnsafeMutableRawPointer?, _ type: UInt32) {
    record?.storeBytes(of: type, as: UInt32.self)
}

@c(_SetAliasUserType)
public func SetAliasUserType(_ handle: UnsafeMutableRawPointer?, _ type: UInt32) {
    SetAliasUserTypeWithPtr(storage(handle), type)
}

// MARK: - Alias files

/// OSErr IsAliasFile(const FSSpec *, Boolean *aliasFileFlag, Boolean
/// *folderFlag): nothing is an alias file here.
@c(_IsAliasFile)
public func IsAliasFile(_ spec: UnsafePointer<FSSpec>?, _ isAlias: UnsafeMutablePointer<UInt8>?, _ folder: UnsafeMutablePointer<UInt8>?) -> Int16 {
    isAlias?.pointee = 0
    folder?.pointee = 0
    guard let path = path(of: spec) else { return MacError.parameter.osErr }
    guard let found = fileSystem.lookUp(path) else { return MacError.fileNotFound.osErr }
    folder?.pointee = isFolder(found) ? 1 : 0
    return 0
}

/// OSErr ResolveAliasFileWithMountFlags(FSSpec *, Boolean
/// resolveAliasChains, Boolean *targetIsFolder, Boolean *wasAliased,
/// unsigned long mountFlags): the item itself, as it is no alias.
@c(_ResolveAliasFileWithMountFlags)
public func ResolveAliasFileWithMountFlags(_ spec: UnsafeMutablePointer<FSSpec>?, _ chains: UInt8, _ targetIsFolder: UnsafeMutablePointer<UInt8>?,
                                           _ wasAliased: UnsafeMutablePointer<UInt8>?, _ flags: UInt) -> Int16 {
    IsAliasFile(spec, wasAliased, targetIsFolder)
}

@c(_ResolveAliasFile)
public func ResolveAliasFile(_ spec: UnsafeMutablePointer<FSSpec>?, _ chains: UInt8, _ targetIsFolder: UnsafeMutablePointer<UInt8>?,
                             _ wasAliased: UnsafeMutablePointer<UInt8>?) -> Int16 {
    IsAliasFile(spec, wasAliased, targetIsFolder)
}

@c(_ResolveAliasFileWithMountFlagsNoUI)
public func ResolveAliasFileWithMountFlagsNoUI(_ spec: UnsafeMutablePointer<FSSpec>?, _ chains: UInt8, _ targetIsFolder: UnsafeMutablePointer<UInt8>?,
                                               _ wasAliased: UnsafeMutablePointer<UInt8>?, _ flags: UInt) -> Int16 {
    IsAliasFile(spec, wasAliased, targetIsFolder)
}

// MARK: - Procedure pointers

@c(_NewAliasFilterUPP) public func NewAliasFilterUPP(_ procedure: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? { procedure }
@c(_DisposeAliasFilterUPP) public func DisposeAliasFilterUPP(_ procedure: UnsafeMutableRawPointer?) {}

@c(_InvokeAliasFilterUPP)
public func InvokeAliasFilterUPP(_ block: UnsafeMutableRawPointer?, _ quit: UnsafeMutablePointer<UInt8>?, _ data: UnsafeMutableRawPointer?,
                                 _ procedure: UnsafeMutableRawPointer?) -> UInt8 {
    guard let procedure else { return 0 }
    typealias Filter = @convention(c) (UnsafeMutableRawPointer?, UnsafeMutablePointer<UInt8>?, UnsafeMutableRawPointer?) -> UInt8
    return unsafeBitCast(procedure, to: Filter.self)(block, quit, data)
}

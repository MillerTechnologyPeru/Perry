#if canImport(Glibc)
import Glibc
#endif
import CPerryCarbon
import GraphiteCore
import GraphiteFiles
import Synchronization

// The catalog by FSRef and by file ID: FSGetCatalogInfo with an FSSpec and a
// parent that name what this File Manager does, the parameter blocks of
// FSCreateFileUnicode and its kin (PBGetCatalogInfo, PBCreateFileUnicode,
// PBMoveObject...), the iterators' PBGetCatalogInfoBulk, file IDs, and
// searches of a volume by name, size, date and Finder info.
// FSRefs are CoreServices'; what is read from them here is read from their
// paths, and an item's IDs and Finder info are the ones the File Manager here
// keeps for it, not CoreServices'.

/// FSCatalogInfo's offsets (2-byte packed) from its Finder info on, which
/// follows an FSPermissionInfo that ends in a pointer, and its size.
enum CatalogRecord {
    static let finderInfo = 68 + MemoryLayout<UnsafeRawPointer>.size
    static let extendedFinderInfo = finderInfo + 16
    static let size = finderInfo + 72
}

// FSCatalogInfo's bitmap.
private let infoNodeFlags: UInt32 = 0x0002
private let infoVolume: UInt32 = 0x0004
private let infoParentID: UInt32 = 0x0008
private let infoNodeID: UInt32 = 0x0010
private let infoFinderInfo: UInt32 = 0x0800
private let infoFinderXInfo: UInt32 = 0x1000

/// FSGetCatalogInfo's catalog information as CoreServices makes it, with
/// what is File Manager's own set over it: the volume, the IDs of the item
/// and its folder, and its Finder info.
private func catalogInformation(of path: String, ref: UnsafeRawPointer, which: UInt32, info: UnsafeMutableRawPointer?,
                                name: UnsafeMutablePointer<HFSUniStr255>?) -> Int16 {
    guard let catalog = CoreServicesFiles.catalogInfo else { return MacError.unimplemented.osErr }
    let error = catalog(ref, which, info, name, nil, nil)
    guard error == 0 else { return error }
    guard let info, let item = try? fileSystem.catalogInfo(at: path) else { return 0 }
    // CoreServices names the mounted volume a path is on; only the first
    // volume's number is File Manager's own.
    if which & infoVolume != 0, info.load(fromByteOffset: 2, as: Int16.self) == -100 {
        info.storeBytes(of: fileSystem.volume.reference, toByteOffset: 2, as: Int16.self)
    }
    if which & infoParentID != 0 { info.storeBytes(of: item.parentID.rawValue, toByteOffset: 4, as: UInt32.self) }
    if which & infoNodeID != 0 { info.storeBytes(of: item.nodeID, toByteOffset: 8, as: UInt32.self) }
    if which & (infoFinderInfo | infoFinderXInfo) != 0 {
        let bytes = item.finderInfo.bytes
        if which & infoFinderInfo != 0 { for index in 0 ..< 16 { info.storeBytes(of: bytes[index], toByteOffset: CatalogRecord.finderInfo + index, as: UInt8.self) } }
        if which & infoFinderXInfo != 0 { for index in 0 ..< 16 { info.storeBytes(of: bytes[16 + index], toByteOffset: CatalogRecord.extendedFinderInfo + index, as: UInt8.self) } }
    }
    return 0
}

/// OSErr FSGetCatalogInfo(const FSRef *, FSCatalogInfoBitmap whichInfo,
/// FSCatalogInfo *, HFSUniStr255 *outName, FSSpec *fsSpec, FSRef
/// *parentRef).
@c(_FSGetCatalogInfo)
public func FSGetCatalogInfo(_ ref: UnsafeRawPointer?, _ which: UInt32, _ info: UnsafeMutableRawPointer?, _ name: UnsafeMutablePointer<HFSUniStr255>?,
                             _ spec: UnsafeMutablePointer<FSSpec>?, _ parent: UnsafeMutableRawPointer?) -> Int16 {
    guard let ref, let path = CoreServicesFiles.path(of: ref) else { return MacError.parameter.osErr }
    let error = catalogInformation(of: path, ref: ref, which: which, info: info, name: name)
    guard error == 0 else { return error }
    if let spec { store(fileSystem.spec(forPath: path), in: spec) }
    if let parent {
        let folder = path == "/" ? "/" : String(path[..<(path.lastIndex(of: "/") ?? path.startIndex)])
        return CoreServicesFiles.store(folder.isEmpty ? "/" : folder, in: parent)
    }
    return 0
}

private func getCatalogInfo(_ block: UnsafeMutablePointer<FSRefParam>) -> Int16 {
    FSGetCatalogInfo(block.pointee.ref, block.pointee.whichInfo, block.pointee.catInfo, block.pointee.outName, block.pointee.spec, block.pointee.parentRef)
}

private func setCatalogInfo(_ block: UnsafeMutablePointer<FSRefParam>) -> Int16 {
    FSSetCatalogInfo(block.pointee.ref, block.pointee.whichInfo, block.pointee.catInfo)
}

private func createFile(_ block: UnsafeMutablePointer<FSRefParam>) -> Int16 {
    FSCreateFileUnicode(block.pointee.ref, Int(block.pointee.nameLength), block.pointee.name, block.pointee.whichInfo, block.pointee.catInfo,
                        block.pointee.newRef, block.pointee.spec)
}

private func createDirectory(_ block: UnsafeMutablePointer<FSRefParam>) -> Int16 {
    FSCreateDirectoryUnicode(block.pointee.ref, Int(block.pointee.nameLength), block.pointee.name, block.pointee.whichInfo, block.pointee.catInfo,
                             block.pointee.newRef, block.pointee.spec, &block.pointee.ioDirID)
}

private func deleteObject(_ block: UnsafeMutablePointer<FSRefParam>) -> Int16 {
    FSDeleteObject(block.pointee.ref)
}

private func moveObject(_ block: UnsafeMutablePointer<FSRefParam>) -> Int16 {
    FSMoveObject(block.pointee.ref, block.pointee.parentRef, block.pointee.newRef)
}

private func renameObject(_ block: UnsafeMutablePointer<FSRefParam>) -> Int16 {
    FSRenameUnicode(block.pointee.ref, Int(block.pointee.nameLength), block.pointee.name, block.pointee.textEncodingHint, block.pointee.newRef)
}

/// PBMakeFSRef's: the FSRef of an item by volume, folder ID and name.
private func makeRef(_ block: UnsafeMutablePointer<FSRefParam>) -> Int16 {
    resultCode { () throws(MacError) in
        let item = try existingItem(volume: block.pointee.ioVRefNum, directory: Int32(bitPattern: block.pointee.ioDirID),
                                    name: block.pointee.ioNamePtr)
        let error = CoreServicesFiles.store(item.path, in: block.pointee.newRef)
        if error != 0 { throw MacError(Int32(error)) }
    }
}

/// OSErr FSExchangeObjects(const FSRef *, const FSRef *): two files'
/// contents, resource forks and Finder info traded.
@c(_FSExchangeObjects)
public func FSExchangeObjects(_ ref: UnsafeRawPointer?, _ other: UnsafeRawPointer?) -> Int16 {
    guard let first = CoreServicesFiles.path(of: ref), let second = CoreServicesFiles.path(of: other) else { return MacError.parameter.osErr }
    return resultCode { () throws(MacError) in
        try fileSystem.exchange(fileSystem.spec(forPath: first), with: fileSystem.spec(forPath: second))
    }
}

private func exchangeObjects(_ block: UnsafeMutablePointer<FSRefParam>) -> Int16 {
    FSExchangeObjects(block.pointee.ref, block.pointee.parentRef)
}

// MARK: - Iterators

private func openIterator(_ block: UnsafeMutablePointer<FSCatalogBulkParam>) -> Int16 {
    var iterator: UnsafeMutableRawPointer?
    let error = FSOpenIterator(block.pointee.container, block.pointee.iteratorFlags, &iterator)
    block.pointee.iterator = iterator
    return error
}

private func closeIterator(_ block: UnsafeMutablePointer<FSCatalogBulkParam>) -> Int16 {
    FSCloseIterator(block.pointee.iterator)
}

private func bulkInformation(_ block: UnsafeMutablePointer<FSCatalogBulkParam>) -> Int16 {
    var count = 0
    var changed: UInt8 = 0
    let error = FSGetCatalogInfoBulk(block.pointee.iterator, Int(block.pointee.maximumItems), &count, &changed, block.pointee.whichInfo,
                                     block.pointee.catalogInfo, block.pointee.refs?.assumingMemoryBound(to: FSRef.self), block.pointee.specs,
                                     block.pointee.names)
    block.pointee.actualItems = UInt(count)
    block.pointee.containerChanged = changed
    return error
}

// MARK: - File IDs

/// The files given IDs: a file's ID is its number in its volume, its inode
/// here. A Mac finds a file by its number whether or not an ID was made for
/// it, so a path stays known by its ID once it has been, for as long as the
/// program runs; what making and deleting an ID change is only whether
/// making it again is fidExists.
private final class FileIDs: @unchecked Sendable {
    private let state = Mutex<(paths: [UInt32: String], made: Set<UInt32>)>(([:], []))

    func register(_ id: UInt32, path: String) -> Bool {
        state.withLock { state in
            state.paths[id] = path
            return state.made.insert(id).inserted
        }
    }

    func path(of id: UInt32) -> String? { state.withLock { $0.paths[id] } }

    func remove(_ id: UInt32) { state.withLock { _ = $0.made.remove(id) } }
}

private let fileIDs = FileIDs()

/// fidNotFoundErr, fidExistsErr and notAFileErr.
private let fileIDNotFound = MacError(-1300), fileIDExists = MacError(-1301), notAFile = MacError(-1302)

private func createFileID(_ block: UnsafeMutablePointer<FIDParam>) -> Int16 {
    resultCode { () throws(MacError) in
        let item = try existingItem(volume: block.pointee.header.ioVRefNum, directory: block.pointee.ioSrcDirID,
                                    name: block.pointee.header.ioNamePtr.map { UnsafePointer($0) })
        let info = try fileSystem.catalogInfo(at: item.path)
        guard !info.isDirectory else { throw notAFile }
        block.pointee.ioFileID = Int32(bitPattern: info.nodeID)
        guard fileIDs.register(info.nodeID, path: item.path) else { throw fileIDExists }
    }
}

private func resolveFileID(_ block: UnsafeMutablePointer<FIDParam>) -> Int16 {
    resultCode { () throws(MacError) in
        guard let path = fileIDs.path(of: UInt32(bitPattern: block.pointee.ioFileID)), itemExists(path) else { throw fileIDNotFound }
        let spec = fileSystem.spec(forPath: path)
        block.pointee.ioSrcDirID = Int32(bitPattern: spec.parent.rawValue)
        if let storage = block.pointee.header.ioNamePtr { store(spec.name, at: storage, capacity: 32) }
    }
}

private func deleteFileID(_ block: UnsafeMutablePointer<FIDParam>) -> Int16 {
    resultCode { () throws(MacError) in
        // Deleting the ID of a file that is there is no error, twice over.
        let id = UInt32(bitPattern: block.pointee.ioFileID)
        guard let path = fileIDs.path(of: id), itemExists(path) else { throw fileIDNotFound }
        fileIDs.remove(id)
    }
}

private func itemExists(_ path: String) -> Bool {
    access(path, F_OK) == 0
}

/// The path a node ID names, a folder's by the table of folders, a file's by
/// the IDs given to files.
private func path(ofNode id: UInt32) -> String? {
    fileSystem.path(ofDirectory: DirectoryID(id)) ?? fileIDs.path(of: id)
}

/// OSStatus FSResolveNodeID(FSVolumeRefNum, UInt32 nodeID, FSRef *newRef).
@c(_FSResolveNodeID)
public func FSResolveNodeID(_ volume: Int16, _ nodeID: UInt32, _ ref: UnsafeMutableRawPointer?) -> Int32 {
    guard volume == 0 || volume == fileSystem.volume.reference else { return Int32(MacError.noSuchVolume.code) }
    guard let path = path(ofNode: nodeID), itemExists(path) else { return Int32(MacError.fileNotFound.code) }
    return Int32(CoreServicesFiles.store(path, in: ref))
}

private func resolveNode(_ block: UnsafeMutablePointer<FSRefParam>) -> Int16 {
    Int16(truncatingIfNeeded: FSResolveNodeID(block.pointee.ioVRefNum, block.pointee.ioDirID, block.pointee.newRef))
}

// MARK: - Searches

/// What a search looks for: PBCatSearch's criteria, as the bits of
/// ioSearchBits it understands: a partial or a full name, attributes, Finder
/// info, the sizes of the forks, the dates of creation and modification, and
/// the negation of them all. A search is by a lower bound and an upper bound
/// (or a mask) in two catalog records.
private struct Criteria {
    var bits: UInt32
    var name: String?
    var attributes: (value: UInt8, mask: UInt8) = (0, 0)
    var finder: (value: [UInt8], mask: [UInt8]) = ([], [])
    var dataLength: ClosedRange<Int64>?
    var dataPhysical: ClosedRange<Int64>?
    var resourceLength: ClosedRange<Int64>?
    var resourcePhysical: ClosedRange<Int64>?
    var created: ClosedRange<UInt32>?
    var modified: ClosedRange<UInt32>?

    private func matches(_ name: String, _ info: CatalogInfo) -> Bool {
        if bits & 0x01 != 0, let wanted = self.name {
            if !wanted.isEmpty, !name.lowercased().contains(wanted.lowercased()) { return false }
        }
        if bits & 0x02 != 0, let wanted = self.name, name.lowercased() != wanted.lowercased() { return false }
        if bits & 0x04 != 0 {
            let value: UInt8 = (info.isLocked ? 0x01 : 0) | (info.isDirectory ? 0x10 : 0)
            if value & attributes.mask != attributes.value & attributes.mask { return false }
        }
        if bits & 0x08 != 0 {
            let bytes = info.finderInfo.bytes
            for index in 0 ..< min(16, finder.value.count) where bytes[index] & finder.mask[index] != finder.value[index] & finder.mask[index] {
                return false
            }
        }
        if bits & 0x20 != 0, let range = dataLength, !range.contains(info.dataLogicalSize) { return false }
        if bits & 0x40 != 0, let range = dataPhysical, !range.contains(info.dataPhysicalSize) { return false }
        if bits & 0x80 != 0, let range = resourceLength, !range.contains(info.resourceLogicalSize) { return false }
        if bits & 0x100 != 0, let range = resourcePhysical, !range.contains(info.resourcePhysicalSize) { return false }
        if bits & 0x200 != 0, let range = created, !range.contains(info.created.classicSeconds) { return false }
        if bits & 0x400 != 0, let range = modified, !range.contains(info.contentModified.classicSeconds) { return false }
        return true
    }

    func accepts(_ name: String, _ info: CatalogInfo) -> Bool {
        matches(name, info) != (bits & 0x4000 != 0)
    }
}

/// Where a search has got to: the items still to visit, deepest last. It
/// stays out of the kernel's own trees, which are no part of a disk, and
/// follows no symbolic link, since one may lead back to a folder above it.
private struct SearchWalk {
    var pending: [String]

    init() {
        let names = (try? fileSystem.contents(ofFolder: "/")) ?? []
        pending = names.reversed().map { "/" + $0 }
    }

    mutating func next() -> String? {
        let kernel: Set<String> = ["/proc", "/sys", "/dev"]
        while let path = pending.popLast() {
            if kernel.contains(path) { continue }
            var status = stat()
            if lstat(path, &status) == 0, status.st_mode & S_IFMT == S_IFDIR, let inside = try? fileSystem.contents(ofFolder: path) {
                for name in inside.reversed() { pending.append(path + "/" + name) }
            }
            return path
        }
        return nil
    }
}

/// The searches under way, by the number each keeps in its ioCatPosition.
private let searches = Mutex<(next: Int32, walks: [Int32: SearchWalk])>((1, [:]))

/// PBCatSearch's: the volume from its root, from the position the block's
/// ioCatPosition holds, until it has the matches asked for or the search is
/// out of items or time.
private func catalogSearch(_ block: UnsafeMutablePointer<CSParam>) -> Int16 {
    // A search with room for no match finds none, and that is no error.
    guard block.pointee.ioReqMatchCount > 0 else {
        block.pointee.ioActMatchCount = 0
        return 0
    }
    guard let matches = block.pointee.ioMatchPtr else { return MacError.parameter.osErr }
    guard block.pointee.ioSearchInfo1 != nil, let upper = block.pointee.ioSearchInfo2 else { return MacError.parameter.osErr }
    let lower = block.pointee.ioSearchInfo1!
    var criteria = Criteria(bits: UInt32(bitPattern: block.pointee.ioSearchBits))
    criteria.name = lower.pointee.header.ioNamePtr.map { pascalString(at: UnsafeRawPointer($0)).string }
    criteria.attributes = (UInt8(bitPattern: lower.pointee.ioFlAttrib), UInt8(bitPattern: upper.pointee.ioFlAttrib))
    criteria.finder = (withUnsafeBytes(of: &lower.pointee.ioFlFndrInfo) { Array($0) }, withUnsafeBytes(of: &upper.pointee.ioFlFndrInfo) { Array($0) })
    func range(_ low: Int32, _ high: Int32) -> ClosedRange<Int64> { Int64(low) ... max(Int64(low), Int64(high)) }
    criteria.dataLength = range(lower.pointee.ioFlLgLen, upper.pointee.ioFlLgLen)
    criteria.dataPhysical = range(lower.pointee.ioFlPyLen, upper.pointee.ioFlPyLen)
    criteria.resourceLength = range(lower.pointee.ioFlRLgLen, upper.pointee.ioFlRLgLen)
    criteria.resourcePhysical = range(lower.pointee.ioFlRPyLen, upper.pointee.ioFlRPyLen)
    criteria.created = lower.pointee.ioFlCrDat ... max(lower.pointee.ioFlCrDat, upper.pointee.ioFlCrDat)
    criteria.modified = lower.pointee.ioFlMdDat ... max(lower.pointee.ioFlMdDat, upper.pointee.ioFlMdDat)

    // The time allowed is the Time Manager's: milliseconds, or microseconds
    // when negative, and none at all when zero.
    let allowed = block.pointee.ioSearchTime
    let deadline = allowed == 0 ? Double.infinity : allowed > 0 ? Double(allowed) / 1000 : Double(-Int64(allowed)) / 1_000_000
    var clock = timespec()
    clock_gettime(CLOCK_MONOTONIC, &clock)
    let start = Double(clock.tv_sec) + Double(clock.tv_nsec) / 1e9
    // A position of zero starts over; one this search was given carries on.
    var key = block.pointee.ioCatPosition.initialize
    var walk = searches.withLock { $0.walks.removeValue(forKey: key) } ?? SearchWalk()
    var found: Int32 = 0
    var exhausted = true
    var visited = 0
    while let path = walk.next() {
        visited += 1
        if let info = try? fileSystem.catalogInfo(at: path) {
            let name = path.split(separator: "/").last.map(String.init) ?? path
            if criteria.accepts(name, info) {
                store(fileSystem.spec(forPath: path), in: matches + Int(found))
                found += 1
                if found == block.pointee.ioReqMatchCount { exhausted = false; break }
            }
        }
        if visited % 64 == 0 {
            clock_gettime(CLOCK_MONOTONIC, &clock)
            if Double(clock.tv_sec) + Double(clock.tv_nsec) / 1e9 - start > deadline { exhausted = false; break }
        }
    }
    block.pointee.ioActMatchCount = found
    if exhausted {
        block.pointee.ioCatPosition.initialize = 0
        return MacError.endOfFile.osErr
    }
    searches.withLock {
        if key == 0 { key = $0.next; $0.next = $0.next == Int32.max ? 1 : $0.next + 1 }
        $0.walks[key] = walk
    }
    block.pointee.ioCatPosition.initialize = key
    return 0
}

@c(_PBGetCatalogInfoSync) public func PBGetCatalogInfoSync(_ block: UnsafeMutablePointer<FSRefParam>?) -> Int16 { perform(block, asynchronous: false, getCatalogInfo) }
@c(_PBGetCatalogInfoAsync) public func PBGetCatalogInfoAsync(_ block: UnsafeMutablePointer<FSRefParam>?) -> Int16 { perform(block, asynchronous: true, getCatalogInfo) }
@c(_PBSetCatalogInfoSync) public func PBSetCatalogInfoSync(_ block: UnsafeMutablePointer<FSRefParam>?) -> Int16 { perform(block, asynchronous: false, setCatalogInfo) }
@c(_PBSetCatalogInfoAsync) public func PBSetCatalogInfoAsync(_ block: UnsafeMutablePointer<FSRefParam>?) -> Int16 { perform(block, asynchronous: true, setCatalogInfo) }
@c(_PBCreateFileUnicodeSync) public func PBCreateFileUnicodeSync(_ block: UnsafeMutablePointer<FSRefParam>?) -> Int16 { perform(block, asynchronous: false, createFile) }
@c(_PBCreateFileUnicodeAsync) public func PBCreateFileUnicodeAsync(_ block: UnsafeMutablePointer<FSRefParam>?) -> Int16 { perform(block, asynchronous: true, createFile) }
@c(_PBCreateDirectoryUnicodeSync) public func PBCreateDirectoryUnicodeSync(_ block: UnsafeMutablePointer<FSRefParam>?) -> Int16 { perform(block, asynchronous: false, createDirectory) }
@c(_PBCreateDirectoryUnicodeAsync) public func PBCreateDirectoryUnicodeAsync(_ block: UnsafeMutablePointer<FSRefParam>?) -> Int16 { perform(block, asynchronous: true, createDirectory) }
@c(_PBDeleteObjectSync) public func PBDeleteObjectSync(_ block: UnsafeMutablePointer<FSRefParam>?) -> Int16 { perform(block, asynchronous: false, deleteObject) }
@c(_PBDeleteObjectAsync) public func PBDeleteObjectAsync(_ block: UnsafeMutablePointer<FSRefParam>?) -> Int16 { perform(block, asynchronous: true, deleteObject) }
@c(_PBMoveObjectSync) public func PBMoveObjectSync(_ block: UnsafeMutablePointer<FSRefParam>?) -> Int16 { perform(block, asynchronous: false, moveObject) }
@c(_PBMoveObjectAsync) public func PBMoveObjectAsync(_ block: UnsafeMutablePointer<FSRefParam>?) -> Int16 { perform(block, asynchronous: true, moveObject) }
@c(_PBRenameUnicodeSync) public func PBRenameUnicodeSync(_ block: UnsafeMutablePointer<FSRefParam>?) -> Int16 { perform(block, asynchronous: false, renameObject) }
@c(_PBRenameUnicodeAsync) public func PBRenameUnicodeAsync(_ block: UnsafeMutablePointer<FSRefParam>?) -> Int16 { perform(block, asynchronous: true, renameObject) }
@c(_PBMakeFSRefSync) public func PBMakeFSRefSync(_ block: UnsafeMutablePointer<FSRefParam>?) -> Int16 { perform(block, asynchronous: false, makeRef) }
@c(_PBMakeFSRefAsync) public func PBMakeFSRefAsync(_ block: UnsafeMutablePointer<FSRefParam>?) -> Int16 { perform(block, asynchronous: true, makeRef) }
@c(_PBExchangeObjectsSync) public func PBExchangeObjectsSync(_ block: UnsafeMutablePointer<FSRefParam>?) -> Int16 { perform(block, asynchronous: false, exchangeObjects) }
@c(_PBExchangeObjectsAsync) public func PBExchangeObjectsAsync(_ block: UnsafeMutablePointer<FSRefParam>?) -> Int16 { perform(block, asynchronous: true, exchangeObjects) }
@c(_PBFSResolveNodeIDSync) public func PBFSResolveNodeIDSync(_ block: UnsafeMutablePointer<FSRefParam>?) -> Int16 { perform(block, asynchronous: false, resolveNode) }
@c(_PBFSResolveNodeIDAsync) public func PBFSResolveNodeIDAsync(_ block: UnsafeMutablePointer<FSRefParam>?) -> Int16 { perform(block, asynchronous: true, resolveNode) }
@c(_PBOpenIteratorSync) public func PBOpenIteratorSync(_ block: UnsafeMutablePointer<FSCatalogBulkParam>?) -> Int16 { perform(block, asynchronous: false, openIterator) }
@c(_PBOpenIteratorAsync) public func PBOpenIteratorAsync(_ block: UnsafeMutablePointer<FSCatalogBulkParam>?) -> Int16 { perform(block, asynchronous: true, openIterator) }
@c(_PBCloseIteratorSync) public func PBCloseIteratorSync(_ block: UnsafeMutablePointer<FSCatalogBulkParam>?) -> Int16 { perform(block, asynchronous: false, closeIterator) }
@c(_PBCloseIteratorAsync) public func PBCloseIteratorAsync(_ block: UnsafeMutablePointer<FSCatalogBulkParam>?) -> Int16 { perform(block, asynchronous: true, closeIterator) }
@c(_PBGetCatalogInfoBulkSync) public func PBGetCatalogInfoBulkSync(_ block: UnsafeMutablePointer<FSCatalogBulkParam>?) -> Int16 { perform(block, asynchronous: false, bulkInformation) }
@c(_PBGetCatalogInfoBulkAsync) public func PBGetCatalogInfoBulkAsync(_ block: UnsafeMutablePointer<FSCatalogBulkParam>?) -> Int16 { perform(block, asynchronous: true, bulkInformation) }
@c(_PBCreateFileIDRefSync) public func PBCreateFileIDRefSync(_ block: UnsafeMutablePointer<FIDParam>?) -> Int16 { perform(block, asynchronous: false, createFileID) }
@c(_PBCreateFileIDRefAsync) public func PBCreateFileIDRefAsync(_ block: UnsafeMutablePointer<FIDParam>?) -> Int16 { perform(block, asynchronous: true, createFileID) }
@c(_PBResolveFileIDRefSync) public func PBResolveFileIDRefSync(_ block: UnsafeMutablePointer<FIDParam>?) -> Int16 { perform(block, asynchronous: false, resolveFileID) }
@c(_PBResolveFileIDRefAsync) public func PBResolveFileIDRefAsync(_ block: UnsafeMutablePointer<FIDParam>?) -> Int16 { perform(block, asynchronous: true, resolveFileID) }
@c(_PBDeleteFileIDRefSync) public func PBDeleteFileIDRefSync(_ block: UnsafeMutablePointer<FIDParam>?) -> Int16 { perform(block, asynchronous: false, deleteFileID) }
@c(_PBDeleteFileIDRefAsync) public func PBDeleteFileIDRefAsync(_ block: UnsafeMutablePointer<FIDParam>?) -> Int16 { perform(block, asynchronous: true, deleteFileID) }
@c(_PBCatSearchSync) public func PBCatSearchSync(_ block: UnsafeMutablePointer<CSParam>?) -> Int16 { perform(block, asynchronous: false, catalogSearch) }
@c(_PBCatSearchAsync) public func PBCatSearchAsync(_ block: UnsafeMutablePointer<CSParam>?) -> Int16 { perform(block, asynchronous: true, catalogSearch) }

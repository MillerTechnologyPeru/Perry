#if canImport(Glibc)
import Glibc
#endif
import CPerryCarbon
import GraphiteCore
import GraphiteFiles

// The File Manager's calls on files by volume, folder ID and name: HCreate
// and its kin, FSpGetFInfo and the other calls of a spec, and the parameter
// blocks of the same (PBHCreate, PBHOpen, PBHGetFInfo, PBDirCreate...), each
// with its asynchronous form. They are Graphite's File Manager's: its
// results for creating, deleting, renaming, moving and locking are the ones
// Mac OS 9.2.2 gives.

private func pascal(_ storage: UnsafePointer<UInt8>?) -> PascalString {
    storage.map { pascalString(at: UnsafeRawPointer($0)) } ?? PascalString()
}

private func finderBytes(_ info: UnsafeRawPointer?) -> [UInt8]? {
    info.map { source in (0 ..< 16).map { source.load(fromByteOffset: $0, as: UInt8.self) } }
}

private func store(finder bytes: [UInt8], at destination: UnsafeMutableRawPointer) {
    for (index, byte) in bytes.prefix(16).enumerated() { destination.storeBytes(of: byte, toByteOffset: index, as: UInt8.self) }
}

/// A file's Finder info with its first 16 bytes replaced: a file's other 16,
/// its extended Finder info, stay.
private func replacingFinderInfo(of path: String, with bytes: [UInt8]) throws(MacError) {
    var all = try fileSystem.finderInfo(at: path).bytes
    for (index, byte) in bytes.prefix(16).enumerated() { all[index] = byte }
    try fileSystem.setFinderInfo(FinderInfo(bytes: all), at: path)
}

/// A modification date set, in the seconds from 1904 a block holds.
private func setModificationDate(_ seconds: UInt32, at path: String) {
    guard seconds != 0 else { return }
    let unix = MacDate(classicSeconds: seconds).unixTime
    var times = [timeval(tv_sec: Int(unix), tv_usec: 0), timeval(tv_sec: Int(unix), tv_usec: 0)]
    _ = utimes(path, &times)
}

// MARK: - By name

/// OSErr HCreate(short vRefNum, long dirID, ConstStr255Param fileName,
/// OSType creator, OSType fileType).
@c(_HCreate)
public func HCreate(_ volume: Int16, _ directory: Int32, _ fileName: UnsafePointer<UInt8>?, _ creator: UInt32, _ type: UInt32) -> Int16 {
    resultCode { () throws(MacError) in
        let item = try namedItem(volume: volume, directory: directory, name: fileName)
        try fileSystem.createFile(item.spec, creator: FourCharCode(creator), type: FourCharCode(type))
    }
}

/// OSErr HDelete(short vRefNum, long dirID, ConstStr255Param fileName).
@c(_HDelete)
public func HDelete(_ volume: Int16, _ directory: Int32, _ fileName: UnsafePointer<UInt8>?) -> Int16 {
    resultCode { () throws(MacError) in
        try fileSystem.delete(try namedItem(volume: volume, directory: directory, name: fileName).spec)
    }
}

/// OSErr HRename(short vRefNum, long dirID, ConstStr255Param oldName,
/// ConstStr255Param newName).
@c(_HRename)
public func HRename(_ volume: Int16, _ directory: Int32, _ oldName: UnsafePointer<UInt8>?, _ newName: UnsafePointer<UInt8>?) -> Int16 {
    resultCode { () throws(MacError) in
        try fileSystem.rename(try namedItem(volume: volume, directory: directory, name: oldName).spec, to: pascal(newName))
    }
}

/// OSErr HOpen(short vRefNum, long dirID, ConstStr255Param fileName, SInt8
/// permission, short *refNum): the data fork.
@c(_HOpen)
public func HOpen(_ volume: Int16, _ directory: Int32, _ fileName: UnsafePointer<UInt8>?, _ permission: Int8, _ reference: UnsafeMutablePointer<Int16>?) -> Int16 {
    open(forkPath(volume, directory, fileName), .data, permission, reference)
}

/// OSErr HOpenDF: the same.
@c(_HOpenDF)
public func HOpenDF(_ volume: Int16, _ directory: Int32, _ fileName: UnsafePointer<UInt8>?, _ permission: Int8, _ reference: UnsafeMutablePointer<Int16>?) -> Int16 {
    open(forkPath(volume, directory, fileName), .data, permission, reference)
}

/// OSErr HOpenRF: the resource fork, empty for a file that has none.
@c(_HOpenRF)
public func HOpenRF(_ volume: Int16, _ directory: Int32, _ fileName: UnsafePointer<UInt8>?, _ permission: Int8, _ reference: UnsafeMutablePointer<Int16>?) -> Int16 {
    open(forkPath(volume, directory, fileName), .resource, permission, reference)
}

/// The path of a file to open: nil, which open refuses as paramErr, for a
/// folder that isn't there.
private func forkPath(_ volume: Int16, _ directory: Int32, _ name: UnsafePointer<UInt8>?) -> String? {
    try? existingItem(volume: volume, directory: directory, name: name).path
}

/// OSErr HGetFInfo(short vRefNum, long dirID, ConstStr255Param fileName,
/// FInfo *fndrInfo).
@c(_HGetFInfo)
public func HGetFInfo(_ volume: Int16, _ directory: Int32, _ fileName: UnsafePointer<UInt8>?, _ info: UnsafeMutableRawPointer?) -> Int16 {
    resultCode { () throws(MacError) in
        let item = try existingItem(volume: volume, directory: directory, name: fileName)
        guard let info else { throw .parameter }
        store(finder: try fileSystem.finderInfo(at: item.path).bytes, at: info)
    }
}

/// OSErr HSetFInfo(short vRefNum, long dirID, ConstStr255Param fileName,
/// const FInfo *fndrInfo).
@c(_HSetFInfo)
public func HSetFInfo(_ volume: Int16, _ directory: Int32, _ fileName: UnsafePointer<UInt8>?, _ info: UnsafeRawPointer?) -> Int16 {
    resultCode { () throws(MacError) in
        let item = try existingItem(volume: volume, directory: directory, name: fileName)
        guard let bytes = finderBytes(info) else { throw .parameter }
        try replacingFinderInfo(of: item.path, with: bytes)
    }
}

/// OSErr HSetFLock(short vRefNum, long dirID, ConstStr255Param fileName).
@c(_HSetFLock)
public func HSetFLock(_ volume: Int16, _ directory: Int32, _ fileName: UnsafePointer<UInt8>?) -> Int16 {
    resultCode { () throws(MacError) in
        try fileSystem.lock(try existingItem(volume: volume, directory: directory, name: fileName).spec)
    }
}

/// OSErr HRstFLock(short vRefNum, long dirID, ConstStr255Param fileName).
@c(_HRstFLock)
public func HRstFLock(_ volume: Int16, _ directory: Int32, _ fileName: UnsafePointer<UInt8>?) -> Int16 {
    resultCode { () throws(MacError) in
        try fileSystem.unlock(try existingItem(volume: volume, directory: directory, name: fileName).spec)
    }
}

// MARK: - By spec

/// A spec's name where the spec keeps it, for the calls that take a name
/// by pointer.
private func specName(_ spec: UnsafePointer<FSSpec>) -> UnsafePointer<UInt8> {
    (UnsafeRawPointer(spec) + MemoryLayout<FSSpec>.offset(of: \.name)!).assumingMemoryBound(to: UInt8.self)
}

/// OSErr FSpGetFInfo(const FSSpec *, FInfo *fndrInfo).
@c(_FSpGetFInfo)
public func FSpGetFInfo(_ spec: UnsafePointer<FSSpec>?, _ info: UnsafeMutableRawPointer?) -> Int16 {
    guard let spec else { return MacError.parameter.osErr }
    return HGetFInfo(spec.pointee.vRefNum, spec.pointee.parID, specName(spec), info)
}

/// OSErr FSpSetFInfo(const FSSpec *, const FInfo *fndrInfo).
@c(_FSpSetFInfo)
public func FSpSetFInfo(_ spec: UnsafePointer<FSSpec>?, _ info: UnsafeRawPointer?) -> Int16 {
    guard let spec else { return MacError.parameter.osErr }
    return HSetFInfo(spec.pointee.vRefNum, spec.pointee.parID, specName(spec), info)
}

/// OSErr FSpSetFLock(const FSSpec *).
@c(_FSpSetFLock)
public func FSpSetFLock(_ spec: UnsafePointer<FSSpec>?) -> Int16 {
    guard let spec else { return MacError.parameter.osErr }
    return resultCode { () throws(MacError) in try fileSystem.lock(fileSpec(spec)) }
}

/// OSErr FSpRstFLock(const FSSpec *).
@c(_FSpRstFLock)
public func FSpRstFLock(_ spec: UnsafePointer<FSSpec>?) -> Int16 {
    guard let spec else { return MacError.parameter.osErr }
    return resultCode { () throws(MacError) in try fileSystem.unlock(fileSpec(spec)) }
}

/// OSErr FSpCatMove(const FSSpec *source, const FSSpec *dest): the item
/// into the folder the second names.
@c(_FSpCatMove)
public func FSpCatMove(_ source: UnsafePointer<FSSpec>?, _ destination: UnsafePointer<FSSpec>?) -> Int16 {
    guard let source, let destination else { return MacError.parameter.osErr }
    return resultCode { () throws(MacError) in try fileSystem.catMove(fileSpec(source), into: fileSpec(destination)) }
}

/// OSErr FSpExchangeFiles(const FSSpec *source, const FSSpec *dest).
@c(_FSpExchangeFiles)
public func FSpExchangeFiles(_ source: UnsafePointer<FSSpec>?, _ destination: UnsafePointer<FSSpec>?) -> Int16 {
    guard let source, let destination else { return MacError.parameter.osErr }
    return resultCode { () throws(MacError) in try fileSystem.exchange(fileSpec(source), with: fileSpec(destination)) }
}

/// OSErr CatMove(short vRefNum, long dirID, ConstStr255Param oldName, long
/// newDirID, ConstStr255Param newName): into the folder a name and ID name.
@c(_CatMove)
public func CatMove(_ volume: Int16, _ directory: Int32, _ oldName: UnsafePointer<UInt8>?, _ newDirectory: Int32, _ newName: UnsafePointer<UInt8>?) -> Int16 {
    resultCode { () throws(MacError) in
        let item = try namedItem(volume: volume, directory: directory, name: oldName)
        let folder = try namedItem(volume: volume, directory: newDirectory, name: newName)
        try fileSystem.catMove(item.spec, into: folder.spec)
    }
}

// MARK: - File parameter blocks

/// A block seen as the one with the same fields in another call's kind.
private func view<From, To>(_ block: UnsafeMutablePointer<From>, as _: To.Type) -> UnsafeMutablePointer<To> {
    UnsafeMutableRawPointer(block).assumingMemoryBound(to: To.self)
}

private func create(_ block: UnsafeMutablePointer<HFileParam>) -> Int16 {
    resultCode { () throws(MacError) in
        let item = try namedItem(block.pointee.header, directory: block.pointee.ioDirID)
        try fileSystem.createFile(item.spec, creator: FourCharCode(0), type: FourCharCode(0))
    }
}

private func createDirectory(_ block: UnsafeMutablePointer<HFileParam>) -> Int16 {
    resultCode { () throws(MacError) in
        let item = try namedItem(block.pointee.header, directory: block.pointee.ioDirID)
        block.pointee.ioDirID = Int32(bitPattern: try fileSystem.createDirectory(item.spec).rawValue)
    }
}

private func delete(_ block: UnsafeMutablePointer<HFileParam>) -> Int16 {
    resultCode { () throws(MacError) in
        try fileSystem.delete(try namedItem(block.pointee.header, directory: block.pointee.ioDirID).spec)
    }
}

/// PBHRename's: the new name is in ioMisc.
private func rename(_ block: UnsafeMutablePointer<HFileParam>) -> Int16 {
    resultCode { () throws(MacError) in
        let item = try namedItem(block.pointee.header, directory: block.pointee.ioDirID)
        let new = view(block, as: HIOParam.self).pointee.ioMisc?.assumingMemoryBound(to: UInt8.self)
        try fileSystem.rename(item.spec, to: pascal(new))
    }
}

private func lock(_ block: UnsafeMutablePointer<HFileParam>, _ locked: Bool) -> Int16 {
    resultCode { () throws(MacError) in
        let item = try existingItem(block.pointee.header, directory: block.pointee.ioDirID)
        if locked { try fileSystem.lock(item.spec) } else { try fileSystem.unlock(item.spec) }
    }
}

/// PBHOpen's: the file named, or with a negative index... no: by name; the
/// permission in ioPermssn, the reference number in ioFRefNum.
private func open(_ block: UnsafeMutablePointer<HFileParam>, _ kind: ForkKind) -> Int16 {
    let path = try? existingItem(block.pointee.header, directory: block.pointee.ioDirID).path
    return open(path, kind, block.pointee.ioPermssn, &block.pointee.ioFRefNum)
}

/// PBHOpenDeny's: the access it asks for is in ioDenyModes' low bits, read 1
/// and write 2; what it denies others, in bits 4 and 5, is not enforced.
private func openDeny(_ block: UnsafeMutablePointer<AccessParam>, _ kind: ForkKind) -> Int16 {
    let path = try? existingItem(block.pointee.header, directory: block.pointee.ioDirID).path
    let modes = Int8(truncatingIfNeeded: block.pointee.ioDenyModes & 0x03)
    return open(path, kind, modes, &block.pointee.ioRefNum)
}

/// A file's information by name, by index among the files of a folder (the
/// folder's files in the order PBGetCatInfo counts, folders left out) or, for
/// a negative index, by the reference number of an open fork.
private func fileInformation(_ block: UnsafeMutablePointer<HFileParam>) -> Int16 {
    resultCode { () throws(MacError) in
        let index = block.pointee.ioFDirIndex
        var path: String
        if index < 0 {
            guard let fork = fileSystem.fork(block.pointee.ioFRefNum) else { throw .referenceNumber }
            path = fork.path
        } else if index > 0 {
            guard let folder = fileSystem.folder(volume: block.pointee.header.ioVRefNum, directory: block.pointee.ioDirID) else { throw .directoryNotFound }
            let names = try fileSystem.contents(ofFolder: folder, includingHidden: false)
            let files = names.map { folder == "/" ? "/" + $0 : folder + "/" + $0 }
                .filter { (try? fileSystem.catalogInfo(at: $0).isDirectory) == false }
            guard Int(index) <= files.count else { throw .fileNotFound }
            path = files[Int(index) - 1]
        } else {
            path = try existingItem(block.pointee.header, directory: block.pointee.ioDirID).path
        }
        let info = try fileSystem.catalogInfo(at: path)
        guard !info.isDirectory else { throw .fileNotFound }
        if index != 0, let storage = block.pointee.header.ioNamePtr {
            store(fileSystem.spec(forPath: path).name, at: storage, capacity: 32)
        }
        block.pointee.header.ioVRefNum = fileSystem.volume.reference
        block.pointee.ioFlAttrib = attributes(of: info, path: path)
        block.pointee.ioFlVersNum = 0
        withUnsafeMutableBytes(of: &block.pointee.ioFlFndrInfo) { store(finder: info.finderInfo.bytes, at: $0.baseAddress!) }
        block.pointee.ioDirID = Int32(bitPattern: info.nodeID)
        block.pointee.ioFlStBlk = 0
        block.pointee.ioFlLgLen = Int32(clamping: info.dataLogicalSize)
        block.pointee.ioFlPyLen = Int32(clamping: info.dataPhysicalSize)
        block.pointee.ioFlRStBlk = 0
        block.pointee.ioFlRLgLen = Int32(clamping: info.resourceLogicalSize)
        block.pointee.ioFlRPyLen = Int32(clamping: info.resourcePhysicalSize)
        block.pointee.ioFlCrDat = info.created.classicSeconds
        block.pointee.ioFlMdDat = info.contentModified.classicSeconds
    }
}

/// PBHSetFInfo's: the Finder info and the modification date of the file.
private func setFileInformation(_ block: UnsafeMutablePointer<HFileParam>) -> Int16 {
    resultCode { () throws(MacError) in
        let item = try existingItem(block.pointee.header, directory: block.pointee.ioDirID)
        let bytes = withUnsafeBytes(of: &block.pointee.ioFlFndrInfo) { Array($0) }
        try replacingFinderInfo(of: item.path, with: bytes)
        setModificationDate(block.pointee.ioFlMdDat, at: item.path)
    }
}

/// PBCatMove's: the item into the folder ioNewName and ioNewDirID name.
private func catalogMove(_ block: UnsafeMutablePointer<CMovePBRec>) -> Int16 {
    resultCode { () throws(MacError) in
        let item = try namedItem(volume: block.pointee.header.ioVRefNum, directory: block.pointee.ioDirID,
                                 name: block.pointee.header.ioNamePtr.map { UnsafePointer($0) })
        let folder = try namedItem(volume: block.pointee.header.ioVRefNum, directory: block.pointee.ioNewDirID,
                                   name: block.pointee.ioNewName.map { UnsafePointer($0) })
        try fileSystem.catMove(item.spec, into: folder.spec)
    }
}

/// PBHMoveRename's: the item into the folder, then to the name ioCopyName
/// gives it, if it has one.
private func moveRename(_ block: UnsafeMutablePointer<CopyParam>) -> Int16 {
    resultCode { () throws(MacError) in
        let item = try namedItem(volume: block.pointee.header.ioVRefNum, directory: block.pointee.ioDirID,
                                 name: block.pointee.header.ioNamePtr.map { UnsafePointer($0) })
        let folder = try namedItem(volume: block.pointee.header.ioVRefNum, directory: block.pointee.ioNewDirID,
                                   name: block.pointee.ioNewName.map { UnsafePointer($0) })
        var moved = try fileSystem.catMove(item.spec, into: folder.spec)
        if let copyName = block.pointee.ioCopyName, copyName.pointee > 0 {
            moved = try fileSystem.rename(moved, to: pascal(copyName))
        }
    }
}

/// PBHCopyFile's is AppleShare's: a local volume doesn't have it.
private func unsupportedCall<Block>(_ block: UnsafeMutablePointer<Block>) -> Int16 {
    MacError.parameter.osErr
}

/// PBSetCatInfo's: a file's or folder's Finder info, and its modification
/// date; its name and folder ID are what name it.
private func setCatalogInformation(_ block: UnsafeMutablePointer<CInfoPB>) -> Int16 {
    resultCode { () throws(MacError) in
        let item = try existingItem(block.pointee.header, directory: block.pointee.ioDirID)
        var all = try fileSystem.finderInfo(at: item.path).bytes
        withUnsafeBytes(of: &block.pointee.ioFlFndrInfo) { for index in 0 ..< 16 { all[index] = $0[index] } }
        withUnsafeBytes(of: &block.pointee.ioFlXFndrInfo) { for index in 0 ..< 16 { all[16 + index] = $0[index] } }
        try fileSystem.setFinderInfo(FinderInfo(bytes: all), at: item.path)
        setModificationDate(block.pointee.ioFlMdDat, at: item.path)
    }
}

/// PBExchangeFiles': the files two names and folder IDs name.
private func exchangeFiles(_ block: UnsafeMutablePointer<CMovePBRec>) -> Int16 {
    resultCode { () throws(MacError) in
        let first = try existingItem(volume: block.pointee.header.ioVRefNum, directory: block.pointee.ioDirID,
                                     name: block.pointee.header.ioNamePtr.map { UnsafePointer($0) })
        let second = try existingItem(volume: block.pointee.header.ioVRefNum, directory: block.pointee.ioNewDirID,
                                      name: block.pointee.ioNewName.map { UnsafePointer($0) })
        try fileSystem.exchange(first.spec, with: second.spec)
    }
}

/// PBMakeFSSpec's: FSMakeFSSpec by block, the spec in ioMisc.
private func makeSpec(_ block: UnsafeMutablePointer<HIOParam>) -> Int16 {
    let spec = block.pointee.ioMisc?.assumingMemoryBound(to: FSSpec.self)
    return view(block, as: HFileParam.self).pointee.ioDirID == 0 && spec == nil
        ? MacError.parameter.osErr
        : FSMakeFSSpec(block.pointee.header.ioVRefNum, view(block, as: HFileParam.self).pointee.ioDirID,
                       block.pointee.header.ioNamePtr.map { UnsafePointer($0) }, spec)
}

// MARK: - Exports

@c(_PBHCreateSync) public func PBHCreateSync(_ block: UnsafeMutablePointer<HFileParam>?) -> Int16 { perform(block, asynchronous: false, create) }
@c(_PBHCreateAsync) public func PBHCreateAsync(_ block: UnsafeMutablePointer<HFileParam>?) -> Int16 { perform(block, asynchronous: true, create) }
@c(_PBDirCreateSync) public func PBDirCreateSync(_ block: UnsafeMutablePointer<HFileParam>?) -> Int16 { perform(block, asynchronous: false, createDirectory) }
@c(_PBDirCreateAsync) public func PBDirCreateAsync(_ block: UnsafeMutablePointer<HFileParam>?) -> Int16 { perform(block, asynchronous: true, createDirectory) }
@c(_PBHDeleteSync) public func PBHDeleteSync(_ block: UnsafeMutablePointer<HFileParam>?) -> Int16 { perform(block, asynchronous: false, delete) }
@c(_PBHDeleteAsync) public func PBHDeleteAsync(_ block: UnsafeMutablePointer<HFileParam>?) -> Int16 { perform(block, asynchronous: true, delete) }
@c(_PBHRenameSync) public func PBHRenameSync(_ block: UnsafeMutablePointer<HFileParam>?) -> Int16 { perform(block, asynchronous: false, rename) }
@c(_PBHRenameAsync) public func PBHRenameAsync(_ block: UnsafeMutablePointer<HFileParam>?) -> Int16 { perform(block, asynchronous: true, rename) }
@c(_PBHSetFLockSync) public func PBHSetFLockSync(_ block: UnsafeMutablePointer<HFileParam>?) -> Int16 { perform(block, asynchronous: false) { lock($0, true) } }
@c(_PBHSetFLockAsync) public func PBHSetFLockAsync(_ block: UnsafeMutablePointer<HFileParam>?) -> Int16 { perform(block, asynchronous: true) { lock($0, true) } }
@c(_PBHRstFLockSync) public func PBHRstFLockSync(_ block: UnsafeMutablePointer<HFileParam>?) -> Int16 { perform(block, asynchronous: false) { lock($0, false) } }
@c(_PBHRstFLockAsync) public func PBHRstFLockAsync(_ block: UnsafeMutablePointer<HFileParam>?) -> Int16 { perform(block, asynchronous: true) { lock($0, false) } }
@c(_PBHOpenSync) public func PBHOpenSync(_ block: UnsafeMutablePointer<HFileParam>?) -> Int16 { perform(block, asynchronous: false) { open($0, .data) } }
@c(_PBHOpenAsync) public func PBHOpenAsync(_ block: UnsafeMutablePointer<HFileParam>?) -> Int16 { perform(block, asynchronous: true) { open($0, .data) } }
@c(_PBHOpenDFSync) public func PBHOpenDFSync(_ block: UnsafeMutablePointer<HFileParam>?) -> Int16 { perform(block, asynchronous: false) { open($0, .data) } }
@c(_PBHOpenDFAsync) public func PBHOpenDFAsync(_ block: UnsafeMutablePointer<HFileParam>?) -> Int16 { perform(block, asynchronous: true) { open($0, .data) } }
@c(_PBHOpenRFSync) public func PBHOpenRFSync(_ block: UnsafeMutablePointer<HFileParam>?) -> Int16 { perform(block, asynchronous: false) { open($0, .resource) } }
@c(_PBHOpenRFAsync) public func PBHOpenRFAsync(_ block: UnsafeMutablePointer<HFileParam>?) -> Int16 { perform(block, asynchronous: true) { open($0, .resource) } }
@c(_PBHOpenDenySync) public func PBHOpenDenySync(_ block: UnsafeMutablePointer<AccessParam>?) -> Int16 { perform(block, asynchronous: false) { openDeny($0, .data) } }
@c(_PBHOpenDenyAsync) public func PBHOpenDenyAsync(_ block: UnsafeMutablePointer<AccessParam>?) -> Int16 { perform(block, asynchronous: true) { openDeny($0, .data) } }
@c(_PBHOpenRFDenySync) public func PBHOpenRFDenySync(_ block: UnsafeMutablePointer<AccessParam>?) -> Int16 { perform(block, asynchronous: false) { openDeny($0, .resource) } }
@c(_PBHOpenRFDenyAsync) public func PBHOpenRFDenyAsync(_ block: UnsafeMutablePointer<AccessParam>?) -> Int16 { perform(block, asynchronous: true) { openDeny($0, .resource) } }
@c(_PBHGetFInfoSync) public func PBHGetFInfoSync(_ block: UnsafeMutablePointer<HFileParam>?) -> Int16 { perform(block, asynchronous: false, fileInformation) }
@c(_PBHGetFInfoAsync) public func PBHGetFInfoAsync(_ block: UnsafeMutablePointer<HFileParam>?) -> Int16 { perform(block, asynchronous: true, fileInformation) }
@c(_PBHSetFInfoSync) public func PBHSetFInfoSync(_ block: UnsafeMutablePointer<HFileParam>?) -> Int16 { perform(block, asynchronous: false, setFileInformation) }
@c(_PBHSetFInfoAsync) public func PBHSetFInfoAsync(_ block: UnsafeMutablePointer<HFileParam>?) -> Int16 { perform(block, asynchronous: true, setFileInformation) }
@c(_PBCatMoveSync) public func PBCatMoveSync(_ block: UnsafeMutablePointer<CMovePBRec>?) -> Int16 { perform(block, asynchronous: false, catalogMove) }
@c(_PBCatMoveAsync) public func PBCatMoveAsync(_ block: UnsafeMutablePointer<CMovePBRec>?) -> Int16 { perform(block, asynchronous: true, catalogMove) }
@c(_PBHMoveRenameSync) public func PBHMoveRenameSync(_ block: UnsafeMutablePointer<CopyParam>?) -> Int16 { perform(block, asynchronous: false, moveRename) }
@c(_PBHMoveRenameAsync) public func PBHMoveRenameAsync(_ block: UnsafeMutablePointer<CopyParam>?) -> Int16 { perform(block, asynchronous: true, moveRename) }
@c(_PBHCopyFileSync) public func PBHCopyFileSync(_ block: UnsafeMutablePointer<CopyParam>?) -> Int16 { perform(block, asynchronous: false, unsupportedCall) }
@c(_PBHCopyFileAsync) public func PBHCopyFileAsync(_ block: UnsafeMutablePointer<CopyParam>?) -> Int16 { perform(block, asynchronous: true, unsupportedCall) }
@c(_PBFSCopyFileSync) public func PBFSCopyFileSync(_ block: UnsafeMutablePointer<CopyParam>?) -> Int16 { perform(block, asynchronous: false, unsupportedCall) }
@c(_PBFSCopyFileAsync) public func PBFSCopyFileAsync(_ block: UnsafeMutablePointer<CopyParam>?) -> Int16 { perform(block, asynchronous: true, unsupportedCall) }
@c(_PBSetCatInfoSync) public func PBSetCatInfoSync(_ block: UnsafeMutablePointer<CInfoPB>?) -> Int16 { perform(block, asynchronous: false, setCatalogInformation) }
@c(_PBSetCatInfoAsync) public func PBSetCatInfoAsync(_ block: UnsafeMutablePointer<CInfoPB>?) -> Int16 { perform(block, asynchronous: true, setCatalogInformation) }
@c(_PBExchangeFilesSync) public func PBExchangeFilesSync(_ block: UnsafeMutablePointer<CMovePBRec>?) -> Int16 { perform(block, asynchronous: false, exchangeFiles) }
@c(_PBExchangeFilesAsync) public func PBExchangeFilesAsync(_ block: UnsafeMutablePointer<CMovePBRec>?) -> Int16 { perform(block, asynchronous: true, exchangeFiles) }
@c(_PBMakeFSSpecSync) public func PBMakeFSSpecSync(_ block: UnsafeMutablePointer<HIOParam>?) -> Int16 { perform(block, asynchronous: false, makeSpec) }
@c(_PBMakeFSSpecAsync) public func PBMakeFSSpecAsync(_ block: UnsafeMutablePointer<HIOParam>?) -> Int16 { perform(block, asynchronous: true, makeSpec) }

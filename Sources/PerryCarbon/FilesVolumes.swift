#if canImport(Glibc)
import Glibc
#endif
import CPerryCarbon
import GraphiteCore
import GraphiteFiles
import Synchronization

// The File Manager's calls on volumes: PBHGetVInfo and its kin in their
// asynchronous forms, PBXGetVolInfo, PBFlushVol, unmounting and ejecting,
// and CoreServices' FSGetVolumeInfo and FSGetVolumeParms with their
// parameter blocks. There is the startup volume, "Macintosh HD" (-100), and
// the discs mounted after it (-101 and down).

// MARK: - FSGetVolumeInfo

// FSVolumeInfoBitmap.
private let volumeCreateDate: UInt32 = 0x0001
private let volumeModifyDate: UInt32 = 0x0002
private let volumeBackupDate: UInt32 = 0x0004
private let volumeCheckedDate: UInt32 = 0x0008
private let volumeFileCount: UInt32 = 0x0010
private let volumeFolderCount: UInt32 = 0x0020
private let volumeSizes: UInt32 = 0x0040
private let volumeBlocks: UInt32 = 0x0080
private let volumeNextAllocation: UInt32 = 0x0100
private let volumeResourceClump: UInt32 = 0x0200
private let volumeDataClump: UInt32 = 0x0400
private let volumeNextID: UInt32 = 0x0800
private let volumeFinderInfo: UInt32 = 0x1000
private let volumeFlags: UInt32 = 0x2000
private let volumeFileSystem: UInt32 = 0x4000
private let volumeDrive: UInt32 = 0x8000

/// What a program sets of a volume that this one keeps while it runs: its
/// backup date and Finder info, which FSSetVolumeInfo gives it.
private final class VolumeSettings: @unchecked Sendable {
    private let state = Mutex<[Int16: (backup: UTCDateTime, finder: [UInt8])]>([:])

    func settings(for volume: Int16) -> (backup: UTCDateTime, finder: [UInt8]) {
        state.withLock { $0[volume] } ?? (UTCDateTime(), [UInt8](repeating: 0, count: 32))
    }

    func set(_ settings: (backup: UTCDateTime, finder: [UInt8]), for volume: Int16) {
        state.withLock { $0[volume] = settings }
    }
}

private let volumeSettings = VolumeSettings()

/// A date as CoreServices keeps it, from the seconds a block holds.
private func utcDate(_ seconds: UInt32) -> UTCDateTime {
    UTCDateTime(highSeconds: 0, lowSeconds: seconds, fraction: 0)
}

/// The volume a number or an index names: its number, name, mount point.
func volume(_ volume: Int16, index: Int) throws(MacError) -> (number: Int16, disc: Disc?) {
    let found = try disc(volume: volume, index: index)
    return (found.map { firstDiscVolume - Int16($0.index) } ?? fileSystem.volume.reference, found)
}

/// OSErr FSGetVolumeInfo(FSVolumeRefNum volume, ItemCount volumeIndex,
/// FSVolumeRefNum *actualVolume, FSVolumeInfoBitmap whichInfo, FSVolumeInfo
/// *info, HFSUniStr255 *volumeName, FSRef *rootDirectory): a volume by its
/// number, or by its index from 1.
@c(_FSGetVolumeInfo)
public func FSGetVolumeInfo(_ volumeNumber: Int16, _ index: Int, _ actual: UnsafeMutablePointer<Int16>?, _ which: UInt32,
                            _ info: UnsafeMutablePointer<FSVolumeInfo>?, _ name: UnsafeMutablePointer<HFSUniStr255>?,
                            _ root: UnsafeMutableRawPointer?) -> Int16 {
    let found: (number: Int16, disc: Disc?)
    do { found = try volume(volumeNumber, index: index) } catch { return error.osErr }
    actual?.pointee = found.number
    let path = found.disc?.mount ?? fileSystem.volume.spacePath
    if let name { store(found.disc?.name ?? fileSystem.volume.name, in: name) }
    if let root {
        let rootPath = found.disc?.mount ?? "/"
        let error = CoreServicesFiles.store(rootPath, in: root)
        if error != 0 { return error }
    }
    guard let info else { return 0 }
    var volumeInfo = FSVolumeInfo()
    let space = Volume.Space(path: path) ?? Volume.Space(total: 0, free: 0)
    let blocks = space.blocks
    let settings = volumeSettings.settings(for: found.number)
    let created = utcDate(MacDate(unixTime: 0).classicSeconds), modified = utcDate(MacDate.now.classicSeconds)
    if which & volumeCreateDate != 0 { volumeInfo.createDate = created }
    if which & volumeModifyDate != 0 { volumeInfo.modifyDate = modified }
    if which & volumeBackupDate != 0 { volumeInfo.backupDate = settings.backup }
    if which & volumeCheckedDate != 0 { volumeInfo.checkedDate = created }
    if which & volumeSizes != 0 {
        volumeInfo.totalBytes = space.total
        volumeInfo.freeBytes = space.free
    }
    if which & volumeBlocks != 0 {
        volumeInfo.blockSize = blocks.blockSize
        volumeInfo.totalBlocks = blocks.blocks
        volumeInfo.freeBlocks = blocks.freeBlocks
    }
    if which & volumeResourceClump != 0 { volumeInfo.rsrcClumpSize = blocks.blockSize }
    if which & volumeDataClump != 0 { volumeInfo.dataClumpSize = blocks.blockSize }
    if which & volumeFinderInfo != 0 {
        withUnsafeMutableBytes(of: &volumeInfo.finderInfo) { for (index, byte) in settings.finder.prefix(32).enumerated() { $0[index] = byte } }
    }
    if which & volumeFlags != 0 { volumeInfo.flags = found.disc == nil ? 0 : 0x8080 }
    if which & volumeFileSystem != 0 {
        volumeInfo.filesystemID = 0
        volumeInfo.signature = 0x482B
    }
    if which & volumeDrive != 0 {
        volumeInfo.driveNumber = 1
        volumeInfo.driverRefNum = -1
    }
    _ = volumeFileCount | volumeFolderCount | volumeNextAllocation | volumeNextID
    info.pointee = volumeInfo
    return 0
}

/// OSErr FSSetVolumeInfo(FSVolumeRefNum, FSVolumeInfoBitmap whichInfo, const
/// FSVolumeInfo *): its backup date, Finder info and flags, which are the
/// ones a program may set; a disc is locked.
@c(_FSSetVolumeInfo)
public func FSSetVolumeInfo(_ volumeNumber: Int16, _ which: UInt32, _ info: UnsafePointer<FSVolumeInfo>?) -> Int16 {
    let found: (number: Int16, disc: Disc?)
    do { found = try volume(volumeNumber, index: 0) } catch { return error.osErr }
    guard found.disc == nil else { return MacError.writeProtected.osErr }
    guard let info else { return MacError.parameter.osErr }
    guard which & ~0x3004 == 0 else { return MacError.parameter.osErr }
    var settings = volumeSettings.settings(for: found.number)
    if which & volumeBackupDate != 0 { settings.backup = info.pointee.backupDate }
    if which & volumeFinderInfo != 0 {
        settings.finder = withUnsafeBytes(of: info.pointee.finderInfo) { Array($0) }
    }
    volumeSettings.set(settings, for: found.number)
    return 0
}

/// OSStatus FSFlushVolume(FSVolumeRefNum).
@c(_FSFlushVolume)
public func FSFlushVolume(_ volumeNumber: Int16) -> Int32 {
    Int32(FlushVol(nil, volumeNumber))
}

/// The parameters of a volume, version 4's GetVolParmsInfoBuffer: a local,
/// fixed disk that keeps no desktop database; a disc's, of an ejectable,
/// removable one.
private func volumeParameters(_ volumeNumber: Int16) throws(MacError) -> GetVolParmsInfoBuffer {
    let found = try disc(volume: volumeNumber, index: 0)
    var parameters = GetVolParmsInfoBuffer()
    parameters.vMVersion = 4
    parameters.vMAttrib = Int32(bitPattern: 1 << 31 | 1 << 20 | 1 << 17)
    parameters.vMDeviceID = UnsafeMutableRawPointer(deviceNames[0])
    parameters.vMMaxNameLength = 255
    if let found, found.index + 1 < deviceNames.count {
        parameters.vMDeviceID = UnsafeMutableRawPointer(deviceNames[found.index + 1])
        // bIsEjectable (0) and bIsRemovable (11).
        parameters.vMExtendedAttributes = 1 << 0 | 1 << 11
    }
    return parameters
}

/// OSStatus FSGetVolumeParms(FSVolumeRefNum, GetVolParmsInfoBuffer *buffer,
/// ByteCount bufferSize).
@c(_FSGetVolumeParms)
public func FSGetVolumeParms(_ volumeNumber: Int16, _ buffer: UnsafeMutableRawPointer?, _ size: Int) -> Int32 {
    guard let buffer else { return Int32(MacError.parameter.code) }
    do {
        var parameters = try volumeParameters(volumeNumber)
        let count = max(0, min(size, MemoryLayout<GetVolParmsInfoBuffer>.size))
        withUnsafeBytes(of: &parameters) { buffer.copyMemory(from: $0.baseAddress!, byteCount: count) }
        return 0
    } catch {
        return Int32(error.code)
    }
}

private func volumeInformation(_ block: UnsafeMutablePointer<FSVolumeInfoParam>) -> Int16 {
    var actual: Int16 = 0
    let error = FSGetVolumeInfo(block.pointee.header.ioVRefNum, Int(block.pointee.volumeIndex), &actual, block.pointee.whichInfo,
                                block.pointee.volumeInfo, block.pointee.volumeName, block.pointee.ref)
    if error == 0 { block.pointee.header.ioVRefNum = actual }
    return error
}

private func setVolumeInformation(_ block: UnsafeMutablePointer<FSVolumeInfoParam>) -> Int16 {
    FSSetVolumeInfo(block.pointee.header.ioVRefNum, block.pointee.whichInfo, block.pointee.volumeInfo)
}

@c(_PBGetVolumeInfoSync) public func PBGetVolumeInfoSync(_ block: UnsafeMutablePointer<FSVolumeInfoParam>?) -> Int16 { perform(block, asynchronous: false, volumeInformation) }
@c(_PBGetVolumeInfoAsync) public func PBGetVolumeInfoAsync(_ block: UnsafeMutablePointer<FSVolumeInfoParam>?) -> Int16 { perform(block, asynchronous: true, volumeInformation) }
@c(_PBSetVolumeInfoSync) public func PBSetVolumeInfoSync(_ block: UnsafeMutablePointer<FSVolumeInfoParam>?) -> Int16 { perform(block, asynchronous: false, setVolumeInformation) }
@c(_PBSetVolumeInfoAsync) public func PBSetVolumeInfoAsync(_ block: UnsafeMutablePointer<FSVolumeInfoParam>?) -> Int16 { perform(block, asynchronous: true, setVolumeInformation) }

// MARK: - Parameter blocks

/// PBXGetVolInfo's: PBHGetVInfo's, with the sizes in bytes.
private func extendedVolumeInformation(_ block: UnsafeMutablePointer<XVolumeParam>) -> Int16 {
    let raw = UnsafeMutableRawPointer(block).assumingMemoryBound(to: HVolumeParam.self)
    let error = PBHGetVInfoSync(raw)
    guard error == 0 else { return error }
    let found = try? disc(volume: block.pointee.header.ioVRefNum, index: 0)
    let space = Volume.Space(path: found?.mount ?? fileSystem.volume.spacePath) ?? Volume.Space(total: 0, free: 0)
    block.pointee.ioVTotalBytes = space.total
    block.pointee.ioVFreeBytes = space.free
    return 0
}

/// PBFlushVol's: the volume by name or number.
private func flushVolume(_ block: UnsafeMutablePointer<IOParam>) -> Int16 {
    FlushVol(block.pointee.ioNamePtr.map { UnsafePointer($0) }, block.pointee.ioVRefNum)
}

private func flushVolume(_ block: UnsafeMutablePointer<FSVolumeInfoParam>) -> Int16 {
    FlushVol(nil, block.pointee.header.ioVRefNum)
}

/// The volume a call to unmount or eject names, by name or number.
func namedVolume(_ name: UnsafePointer<UInt8>?, _ number: Int16) throws(MacError) -> (number: Int16, disc: Disc?) {
    if let name, name.pointee > 0 {
        let wanted = pascalString(at: UnsafeRawPointer(name)).bytes
        let first = Array(fileSystem.volume.name.utf8)
        if wanted == first || wanted == first + [UInt8(ascii: ":")] { return (fileSystem.volume.reference, nil) }
        var index = 2
        while let found = try? disc(volume: 0, index: index) {
            let discName = Array(found.name.utf8)
            if wanted == discName || wanted == discName + [UInt8(ascii: ":")] { return (firstDiscVolume - Int16(found.index), found) }
            index += 1
        }
        throw .noSuchVolume
    }
    return try volume(number, index: 0)
}

/// OSErr UnmountVol(ConstStr63Param volName, short vRefNum): the startup
/// volume is in use, and a disc is the system's to take away.
@c(_UnmountVol)
public func UnmountVol(_ volumeName: UnsafePointer<UInt8>?, _ volumeNumber: Int16) -> Int16 {
    resultCode { () throws(MacError) in
        let found = try namedVolume(volumeName, volumeNumber)
        throw found.disc == nil ? .fileBusy : .permission
    }
}

/// OSErr Eject(ConstStr63Param volName, short vRefNum).
@c(_Eject)
public func Eject(_ volumeName: UnsafePointer<UInt8>?, _ volumeNumber: Int16) -> Int16 {
    UnmountVol(volumeName, volumeNumber)
}

@c(_PBUnmountVol)
public func PBUnmountVol(_ block: UnsafeMutablePointer<IOParam>?) -> Int16 {
    perform(block, asynchronous: false) { UnmountVol($0.pointee.ioNamePtr.map { UnsafePointer($0) }, $0.pointee.ioVRefNum) }
}

/// The mount information of a volume, which only a server's has: a local
/// volume is not one.
private func mountInformation<Block>(_ block: UnsafeMutablePointer<Block>) -> Int16 {
    MacError.parameter.osErr
}

@c(_PBGetVolMountInfoSize) public func PBGetVolMountInfoSize(_ block: UnsafeMutablePointer<IOParam>?) -> Int16 { perform(block, asynchronous: false, mountInformation) }
@c(_PBGetVolMountInfo) public func PBGetVolMountInfo(_ block: UnsafeMutablePointer<IOParam>?) -> Int16 { perform(block, asynchronous: false, mountInformation) }
@c(_PBVolumeMount) public func PBVolumeMount(_ block: UnsafeMutablePointer<IOParam>?) -> Int16 { perform(block, asynchronous: false, mountInformation) }

/// OSStatus FSGetVolumeMountInfoSize(FSVolumeRefNum, ByteCount *size).
@c(_FSGetVolumeMountInfoSize)
public func FSGetVolumeMountInfoSize(_ volumeNumber: Int16, _ size: UnsafeMutablePointer<Int>?) -> Int32 {
    size?.pointee = 0
    do { _ = try volume(volumeNumber, index: 0) } catch { return Int32(error.code) }
    return Int32(MacError.parameter.code)
}

/// OSStatus FSGetVolumeMountInfo(FSVolumeRefNum, BytePtr buffer, ByteCount
/// bufferSize, ByteCount *actualSize).
@c(_FSGetVolumeMountInfo)
public func FSGetVolumeMountInfo(_ volumeNumber: Int16, _ buffer: UnsafeMutableRawPointer?, _ bufferSize: Int, _ actual: UnsafeMutablePointer<Int>?) -> Int32 {
    actual?.pointee = 0
    do { _ = try volume(volumeNumber, index: 0) } catch { return Int32(error.code) }
    return Int32(MacError.parameter.code)
}

/// OSStatus FSVolumeMount(BytePtr buffer, FSVolumeRefNum *mountedVolume).
@c(_FSVolumeMount)
public func FSVolumeMount(_ buffer: UnsafeMutableRawPointer?, _ mounted: UnsafeMutablePointer<Int16>?) -> Int32 {
    Int32(MacError.parameter.code)
}

/// OSStatus FSUnmountVolumeSync(FSVolumeRefNum, OptionBits flags, pid_t
/// *dissenter).
@c(_FSUnmountVolumeSync)
public func FSUnmountVolumeSync(_ volumeNumber: Int16, _ flags: UInt32, _ dissenter: UnsafeMutablePointer<Int32>?) -> Int32 {
    dissenter?.pointee = -1
    return Int32(UnmountVol(nil, volumeNumber))
}

/// OSStatus FSEjectVolumeSync.
@c(_FSEjectVolumeSync)
public func FSEjectVolumeSync(_ volumeNumber: Int16, _ flags: UInt32, _ dissenter: UnsafeMutablePointer<Int32>?) -> Int32 {
    FSUnmountVolumeSync(volumeNumber, flags, dissenter)
}

/// The volume operations: a token a program makes for asynchronous
/// mounting, unmounting and ejecting, none of which is done here; the
/// calls are refused when they are made, as those that can't be started are.
@c(_FSCreateVolumeOperation)
public func FSCreateVolumeOperation(_ operation: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard let operation else { return Int32(MacError.parameter.code) }
    operation.pointee = malloc(16)
    return operation.pointee == nil ? Int32(MacError.memoryFull.code) : 0
}

@c(_FSDisposeVolumeOperation)
public func FSDisposeVolumeOperation(_ operation: UnsafeMutableRawPointer?) -> Int32 {
    guard let operation else { return Int32(MacError.parameter.code) }
    free(operation)
    return 0
}

/// OSStatus FSCancelVolumeOperation(FSVolumeOperation): none was started, so
/// none is under way.
@c(_FSCancelVolumeOperation)
public func FSCancelVolumeOperation(_ operation: UnsafeMutableRawPointer?) -> Int32 {
    Int32(MacError.parameter.code)
}

@c(_FSUnmountVolumeAsync)
public func FSUnmountVolumeAsync(_ volumeNumber: Int16, _ flags: UInt32, _ operation: UnsafeMutableRawPointer?, _ clientData: UnsafeMutableRawPointer?,
                                 _ callback: UnsafeMutableRawPointer?, _ runLoop: UnsafeMutableRawPointer?, _ mode: UnsafeMutableRawPointer?) -> Int32 {
    guard operation != nil else { return Int32(MacError.parameter.code) }
    return Int32(UnmountVol(nil, volumeNumber))
}

@c(_FSEjectVolumeAsync)
public func FSEjectVolumeAsync(_ volumeNumber: Int16, _ flags: UInt32, _ operation: UnsafeMutableRawPointer?, _ clientData: UnsafeMutableRawPointer?,
                               _ callback: UnsafeMutableRawPointer?, _ runLoop: UnsafeMutableRawPointer?, _ mode: UnsafeMutableRawPointer?) -> Int32 {
    FSUnmountVolumeAsync(volumeNumber, flags, operation, clientData, callback, runLoop, mode)
}

/// OSStatus FSMountLocalVolumeSync(CFStringRef diskID, CFURLRef mountDir,
/// FSVolumeRefNum *mountedVolumeRefNum, OptionBits flags): discs are
/// mounted by the system.
@c(_FSMountLocalVolumeSync)
public func FSMountLocalVolumeSync(_ diskID: UnsafeRawPointer?, _ mountDirectory: UnsafeRawPointer?, _ mounted: UnsafeMutablePointer<Int16>?, _ flags: UInt32) -> Int32 {
    Int32(MacError.parameter.code)
}

@c(_FSMountLocalVolumeAsync)
public func FSMountLocalVolumeAsync(_ diskID: UnsafeRawPointer?, _ mountDirectory: UnsafeRawPointer?, _ flags: UInt32, _ operation: UnsafeMutableRawPointer?,
                                    _ clientData: UnsafeMutableRawPointer?, _ callback: UnsafeMutableRawPointer?, _ runLoop: UnsafeMutableRawPointer?,
                                    _ mode: UnsafeMutableRawPointer?) -> Int32 {
    Int32(MacError.parameter.code)
}

@c(_FSMountServerVolumeSync)
public func FSMountServerVolumeSync(_ url: UnsafeRawPointer?, _ mountDirectory: UnsafeRawPointer?, _ user: UnsafeRawPointer?, _ password: UnsafeRawPointer?,
                                    _ mounted: UnsafeMutablePointer<Int16>?, _ flags: UInt32) -> Int32 {
    Int32(MacError.parameter.code)
}

@c(_FSMountServerVolumeAsync)
public func FSMountServerVolumeAsync(_ url: UnsafeRawPointer?, _ mountDirectory: UnsafeRawPointer?, _ user: UnsafeRawPointer?, _ password: UnsafeRawPointer?,
                                     _ flags: UInt32, _ operation: UnsafeMutableRawPointer?, _ clientData: UnsafeMutableRawPointer?,
                                     _ callback: UnsafeMutableRawPointer?, _ runLoop: UnsafeMutableRawPointer?, _ mode: UnsafeMutableRawPointer?) -> Int32 {
    Int32(MacError.parameter.code)
}

@c(_PBXGetVolInfoSync) public func PBXGetVolInfoSync(_ block: UnsafeMutablePointer<XVolumeParam>?) -> Int16 { perform(block, asynchronous: false, extendedVolumeInformation) }
@c(_PBXGetVolInfoAsync) public func PBXGetVolInfoAsync(_ block: UnsafeMutablePointer<XVolumeParam>?) -> Int16 { perform(block, asynchronous: true, extendedVolumeInformation) }
@c(_PBFlushVolSync) public func PBFlushVolSync(_ block: UnsafeMutablePointer<IOParam>?) -> Int16 { perform(block, asynchronous: false, flushVolume) }
@c(_PBFlushVolAsync) public func PBFlushVolAsync(_ block: UnsafeMutablePointer<IOParam>?) -> Int16 { perform(block, asynchronous: true, flushVolume) }
@c(_PBFlushVolumeSync) public func PBFlushVolumeSync(_ block: UnsafeMutablePointer<FSVolumeInfoParam>?) -> Int16 { perform(block, asynchronous: false, flushVolume) }
@c(_PBFlushVolumeAsync) public func PBFlushVolumeAsync(_ block: UnsafeMutablePointer<FSVolumeInfoParam>?) -> Int16 { perform(block, asynchronous: true, flushVolume) }

/// PBSetVInfo's: the volume's name and dates are the file system's.
private func setVolumeName(_ block: UnsafeMutablePointer<HVolumeParam>) -> Int16 {
    MacError.writeProtected.osErr
}

@c(_PBSetVInfoSync) public func PBSetVInfoSync(_ block: UnsafeMutablePointer<HVolumeParam>?) -> Int16 { perform(block, asynchronous: false, setVolumeName) }
@c(_PBSetVInfoAsync) public func PBSetVInfoAsync(_ block: UnsafeMutablePointer<HVolumeParam>?) -> Int16 { perform(block, asynchronous: true, setVolumeName) }

// The synchronous calls of Files.swift, asynchronously.
@c(_PBHGetVInfoAsync) public func PBHGetVInfoAsync(_ block: UnsafeMutablePointer<HVolumeParam>?) -> Int16 { asynchronously(block, PBHGetVInfoSync) }
@c(_PBHGetVolAsync) public func PBHGetVolAsync(_ block: UnsafeMutablePointer<WDPBRec>?) -> Int16 { asynchronously(block, PBHGetVolSync) }
@c(_PBHSetVolAsync) public func PBHSetVolAsync(_ block: UnsafeMutablePointer<WDPBRec>?) -> Int16 { asynchronously(block, PBHSetVolSync) }
@c(_PBHGetVolParmsAsync) public func PBHGetVolParmsAsync(_ block: UnsafeMutablePointer<HIOParam>?) -> Int16 { asynchronously(block, PBHGetVolParmsSync) }
@c(_PBHGetDirAccessAsync) public func PBHGetDirAccessAsync(_ block: UnsafeMutablePointer<AccessParam>?) -> Int16 { asynchronously(block, PBHGetDirAccessSync) }

#if canImport(Glibc)
import Glibc
#endif
import CPerryCarbon
import GraphiteCore
import GraphiteFiles

// The File Manager's calls on forks by FSRef and by reference number, made
// with a parameter block (PBOpenFork, PBReadFork, PBGetForkSize...) or
// without (FSGetForkCBInfo, FSDeleteFork, FSCreateFileAndOpenForkUnicode).
// They are Files.swift's FSOpenFork, FSReadFork and the others, for a block.

/// A block's reference number as the open forks' table has it: no number
/// out of its range is open.
func reference(_ number: FSIORefNum) -> Int16 { Int16(exactly: number) ?? -1 }

private func openFork(_ block: UnsafeMutablePointer<FSForkIOParam>) -> Int16 {
    FSOpenFork(block.pointee.ref, Int(block.pointee.forkNameLength), block.pointee.forkName, block.pointee.permissions, &block.pointee.forkRefNum)
}

private func closeFork(_ block: UnsafeMutablePointer<FSForkIOParam>) -> Int16 {
    FSCloseFork(reference(block.pointee.forkRefNum))
}

private func readFork(_ block: UnsafeMutablePointer<FSForkIOParam>) -> Int16 {
    var count: UInt = 0
    let error = FSReadFork(reference(block.pointee.forkRefNum), block.pointee.positionMode, block.pointee.positionOffset,
                           UInt(block.pointee.requestCount), block.pointee.buffer, &count)
    block.pointee.actualCount = UInt32(count)
    return error
}

private func writeFork(_ block: UnsafeMutablePointer<FSForkIOParam>) -> Int16 {
    var count: UInt = 0
    let error = FSWriteFork(reference(block.pointee.forkRefNum), block.pointee.positionMode, block.pointee.positionOffset,
                            UInt(block.pointee.requestCount), UnsafeRawPointer(block.pointee.buffer), &count)
    block.pointee.actualCount = UInt32(count)
    return error
}

private func forkSize(_ block: UnsafeMutablePointer<FSForkIOParam>) -> Int16 {
    FSGetForkSize(reference(block.pointee.forkRefNum), &block.pointee.positionOffset)
}

private func setForkSize(_ block: UnsafeMutablePointer<FSForkIOParam>) -> Int16 {
    FSSetForkSize(reference(block.pointee.forkRefNum), block.pointee.positionMode, block.pointee.positionOffset)
}

private func forkPosition(_ block: UnsafeMutablePointer<FSForkIOParam>) -> Int16 {
    FSGetForkPosition(reference(block.pointee.forkRefNum), &block.pointee.positionOffset)
}

private func setForkPosition(_ block: UnsafeMutablePointer<FSForkIOParam>) -> Int16 {
    FSSetForkPosition(reference(block.pointee.forkRefNum), block.pointee.positionMode, block.pointee.positionOffset)
}

private func flushFork(_ block: UnsafeMutablePointer<FSForkIOParam>) -> Int16 {
    FSFlushFork(reference(block.pointee.forkRefNum))
}

private func allocateFork(_ block: UnsafeMutablePointer<FSForkIOParam>) -> Int16 {
    FSAllocateFork(reference(block.pointee.forkRefNum), block.pointee.allocationFlags, block.pointee.positionMode, block.pointee.positionOffset,
                   block.pointee.allocationAmount, &block.pointee.allocationAmount)
}

private func createFork(_ block: UnsafeMutablePointer<FSForkIOParam>) -> Int16 {
    FSCreateFork(block.pointee.ref, Int(block.pointee.forkNameLength), block.pointee.forkName)
}

private func deleteFork(_ block: UnsafeMutablePointer<FSForkIOParam>) -> Int16 {
    FSDeleteFork(block.pointee.ref, Int(block.pointee.forkNameLength), block.pointee.forkName)
}

private func iterateForks(_ block: UnsafeMutablePointer<FSForkIOParam>) -> Int16 {
    var size: Int64 = 0, physical: UInt64 = 0
    let error = FSIterateForks(block.pointee.ref, &block.pointee.forkIterator, block.pointee.outForkName, &size, &physical)
    if error == 0 {
        block.pointee.positionOffset = size
        block.pointee.allocationAmount = physical
    }
    return error
}

/// OSErr FSDeleteFork(const FSRef *, UniCharCount forkNameLength, const
/// UniChar *forkName): a file's resource fork, made empty; its data fork is
/// the file's, which is not deleted alone.
@c(_FSDeleteFork)
public func FSDeleteFork(_ ref: UnsafeRawPointer?, _ nameLength: Int, _ forkName: UnsafePointer<UInt16>?) -> Int16 {
    guard let path = CoreServicesFiles.path(of: ref) else { return MacError.parameter.osErr }
    guard let info = try? fileSystem.catalogInfo(at: path), !info.isDirectory else { return MacError.fileNotFound.osErr }
    if nameLength == 0 { return MacError.parameter.osErr }
    guard info.resourceLogicalSize > 0 else { return MacError.forkNotFound.osErr }
    return osErr { () throws(MacError) in
        let (reference, fork) = try fileSystem.open(path, fork: .resource, permission: .readWrite)
        defer { try? fileSystem.close(reference) }
        try fork.setSize(0)
    }
}

/// OSStatus FSCreateFileAndOpenForkUnicode(const FSRef *parentRef,
/// UniCharCount nameLength, const UniChar *name, FSCatalogInfoBitmap
/// whichInfo, const FSCatalogInfo *, UniCharCount forkNameLength, const
/// UniChar *forkName, SInt8 permissions, FSIORefNum *forkRefNum, FSRef
/// *newRef): the file made and a fork of it opened; the file is deleted
/// again if the fork can't be opened.
@c(_FSCreateFileAndOpenForkUnicode)
public func FSCreateFileAndOpenForkUnicode(_ parent: UnsafeRawPointer?, _ length: Int, _ name: UnsafePointer<UInt16>?, _ which: UInt32,
                                           _ info: UnsafeRawPointer?, _ forkNameLength: Int, _ forkName: UnsafePointer<UInt16>?, _ permission: Int8,
                                           _ reference: UnsafeMutablePointer<FSIORefNum>?, _ newRef: UnsafeMutableRawPointer?) -> Int32 {
    var ref = FSRef()
    let created = withUnsafeMutableBytes(of: &ref) { FSCreateFileUnicode(parent, length, name, which, info, $0.baseAddress, nil) }
    guard created == 0 else { return Int32(created) }
    let opened = withUnsafeBytes(of: &ref) { FSOpenFork($0.baseAddress, forkNameLength, forkName, permission, reference) }
    if opened != 0 {
        _ = withUnsafeBytes(of: &ref) { FSDeleteObject($0.baseAddress) }
        return Int32(opened)
    }
    if let newRef { withUnsafeBytes(of: &ref) { newRef.copyMemory(from: $0.baseAddress!, byteCount: $0.count) } }
    return 0
}

private func createFileAndOpenFork(_ block: UnsafeMutablePointer<FSRefForkIOParam>) -> Int16 {
    Int16(truncatingIfNeeded: FSCreateFileAndOpenForkUnicode(
        block.pointee.parentRef, Int(block.pointee.nameLength), block.pointee.name, block.pointee.whichInfo, block.pointee.catInfo,
        Int(block.pointee.forkNameLength), block.pointee.forkName, block.pointee.permissions, &block.pointee.forkRefNum, block.pointee.newRef))
}

/// What the open fork a reference number names is, as FSGetForkCBInfo and
/// PBGetForkCBInfo give it: by the number if there is one, else the next
/// open fork after the iterator's, counted by number, of the volume if
/// there is one.
private func forkControlBlock(desired: Int16, volume: Int16, iterator: UnsafeMutablePointer<Int16>?, actual: UnsafeMutablePointer<Int16>?,
                              info: UnsafeMutablePointer<FSForkInfo>?, ref: UnsafeMutableRawPointer?,
                              name: UnsafeMutablePointer<HFSUniStr255>?) -> Int16 {
    let reference: Int16
    if desired != 0 {
        reference = desired
    } else {
        guard let iterator else { return MacError.parameter.osErr }
        guard let next = fileSystem.openForks.keys.sorted().first(where: { $0 > iterator.pointee }) else { return MacError.noMoreItems.osErr }
        reference = next
        iterator.pointee = next
    }
    guard let fork = fileSystem.fork(reference) else { return MacError.referenceNumber.osErr }
    guard volume == 0 || volume == fileSystem.volume.reference else { return MacError.referenceNumber.osErr }
    actual?.pointee = reference
    let catalog = try? fileSystem.catalogInfo(at: fork.path)
    if let info {
        var record = FSForkInfo()
        // kFSForkInfoWritable (bit 0 of the permissions) and the fork's kind.
        record.flags = (fork.canWrite ? 0x01 : 0) | (fork.kind == .resource ? 0x02 : 0)
        record.permissions = fork.canWrite ? (fork.canRead ? 3 : 2) : 1
        record.volume = fileSystem.volume.reference
        record.nodeID = catalog?.nodeID ?? 0
        record.forkID = fork.kind == .resource ? 1 : 0
        record.currentPosition = UInt64(fork.position)
        record.logicalEOF = UInt64(fork.size)
        record.physicalEOF = UInt64((fork.size + 511) / 512 * 512)
        info.pointee = record
    }
    if let ref, let error = Optional(CoreServicesFiles.store(fork.path, in: ref)), error != 0 { return error }
    if let name { store(fork.kind == .resource ? resourceForkName : "", in: name) }
    return 0
}

/// OSErr FSGetForkCBInfo(FSIORefNum desiredRefNum, FSVolumeRefNum volume,
/// short *iterator, FSIORefNum *actualRefNum, FSForkInfo *forkInfo, FSRef
/// *ref, HFSUniStr255 *outForkName).
@c(_FSGetForkCBInfo)
public func FSGetForkCBInfo(_ desired: Int16, _ volume: Int16, _ iterator: UnsafeMutablePointer<Int16>?, _ actual: UnsafeMutablePointer<FSIORefNum>?,
                            _ info: UnsafeMutablePointer<FSForkInfo>?, _ ref: UnsafeMutableRawPointer?, _ name: UnsafeMutablePointer<HFSUniStr255>?) -> Int16 {
    var found: Int16 = 0
    let error = forkControlBlock(desired: desired, volume: volume, iterator: iterator, actual: &found, info: info, ref: ref, name: name)
    if found != 0 { actual?.pointee = FSIORefNum(found) }
    return error
}

private func forkControlBlock(_ block: UnsafeMutablePointer<FSForkCBInfoParam>) -> Int16 {
    var position = reference(block.pointee.iterator)
    let error = forkControlBlock(desired: reference(block.pointee.desiredRefNum), volume: block.pointee.volumeRefNum, iterator: &position,
                                 actual: &block.pointee.actualRefNum, info: block.pointee.forkInfo, ref: block.pointee.ref, name: block.pointee.forkName)
    block.pointee.iterator = FSIORefNum(position)
    return error
}

@c(_PBOpenForkSync) public func PBOpenForkSync(_ block: UnsafeMutablePointer<FSForkIOParam>?) -> Int16 { perform(block, asynchronous: false, openFork) }
@c(_PBOpenForkAsync) public func PBOpenForkAsync(_ block: UnsafeMutablePointer<FSForkIOParam>?) -> Int16 { perform(block, asynchronous: true, openFork) }
@c(_PBCloseForkSync) public func PBCloseForkSync(_ block: UnsafeMutablePointer<FSForkIOParam>?) -> Int16 { perform(block, asynchronous: false, closeFork) }
@c(_PBCloseForkAsync) public func PBCloseForkAsync(_ block: UnsafeMutablePointer<FSForkIOParam>?) -> Int16 { perform(block, asynchronous: true, closeFork) }
@c(_PBReadForkSync) public func PBReadForkSync(_ block: UnsafeMutablePointer<FSForkIOParam>?) -> Int16 { perform(block, asynchronous: false, readFork) }
@c(_PBReadForkAsync) public func PBReadForkAsync(_ block: UnsafeMutablePointer<FSForkIOParam>?) -> Int16 { perform(block, asynchronous: true, readFork) }
@c(_PBWriteForkSync) public func PBWriteForkSync(_ block: UnsafeMutablePointer<FSForkIOParam>?) -> Int16 { perform(block, asynchronous: false, writeFork) }
@c(_PBWriteForkAsync) public func PBWriteForkAsync(_ block: UnsafeMutablePointer<FSForkIOParam>?) -> Int16 { perform(block, asynchronous: true, writeFork) }
@c(_PBGetForkSizeSync) public func PBGetForkSizeSync(_ block: UnsafeMutablePointer<FSForkIOParam>?) -> Int16 { perform(block, asynchronous: false, forkSize) }
@c(_PBGetForkSizeAsync) public func PBGetForkSizeAsync(_ block: UnsafeMutablePointer<FSForkIOParam>?) -> Int16 { perform(block, asynchronous: true, forkSize) }
@c(_PBSetForkSizeSync) public func PBSetForkSizeSync(_ block: UnsafeMutablePointer<FSForkIOParam>?) -> Int16 { perform(block, asynchronous: false, setForkSize) }
@c(_PBSetForkSizeAsync) public func PBSetForkSizeAsync(_ block: UnsafeMutablePointer<FSForkIOParam>?) -> Int16 { perform(block, asynchronous: true, setForkSize) }
@c(_PBGetForkPositionSync) public func PBGetForkPositionSync(_ block: UnsafeMutablePointer<FSForkIOParam>?) -> Int16 { perform(block, asynchronous: false, forkPosition) }
@c(_PBGetForkPositionAsync) public func PBGetForkPositionAsync(_ block: UnsafeMutablePointer<FSForkIOParam>?) -> Int16 { perform(block, asynchronous: true, forkPosition) }
@c(_PBSetForkPositionSync) public func PBSetForkPositionSync(_ block: UnsafeMutablePointer<FSForkIOParam>?) -> Int16 { perform(block, asynchronous: false, setForkPosition) }
@c(_PBSetForkPositionAsync) public func PBSetForkPositionAsync(_ block: UnsafeMutablePointer<FSForkIOParam>?) -> Int16 { perform(block, asynchronous: true, setForkPosition) }
@c(_PBFlushForkSync) public func PBFlushForkSync(_ block: UnsafeMutablePointer<FSForkIOParam>?) -> Int16 { perform(block, asynchronous: false, flushFork) }
@c(_PBFlushForkAsync) public func PBFlushForkAsync(_ block: UnsafeMutablePointer<FSForkIOParam>?) -> Int16 { perform(block, asynchronous: true, flushFork) }
@c(_PBAllocateForkSync) public func PBAllocateForkSync(_ block: UnsafeMutablePointer<FSForkIOParam>?) -> Int16 { perform(block, asynchronous: false, allocateFork) }
@c(_PBAllocateForkAsync) public func PBAllocateForkAsync(_ block: UnsafeMutablePointer<FSForkIOParam>?) -> Int16 { perform(block, asynchronous: true, allocateFork) }
@c(_PBCreateForkSync) public func PBCreateForkSync(_ block: UnsafeMutablePointer<FSForkIOParam>?) -> Int16 { perform(block, asynchronous: false, createFork) }
@c(_PBCreateForkAsync) public func PBCreateForkAsync(_ block: UnsafeMutablePointer<FSForkIOParam>?) -> Int16 { perform(block, asynchronous: true, createFork) }
@c(_PBDeleteForkSync) public func PBDeleteForkSync(_ block: UnsafeMutablePointer<FSForkIOParam>?) -> Int16 { perform(block, asynchronous: false, deleteFork) }
@c(_PBDeleteForkAsync) public func PBDeleteForkAsync(_ block: UnsafeMutablePointer<FSForkIOParam>?) -> Int16 { perform(block, asynchronous: true, deleteFork) }
@c(_PBIterateForksSync) public func PBIterateForksSync(_ block: UnsafeMutablePointer<FSForkIOParam>?) -> Int16 { perform(block, asynchronous: false, iterateForks) }
@c(_PBIterateForksAsync) public func PBIterateForksAsync(_ block: UnsafeMutablePointer<FSForkIOParam>?) -> Int16 { perform(block, asynchronous: true, iterateForks) }
@c(_PBGetForkCBInfoSync) public func PBGetForkCBInfoSync(_ block: UnsafeMutablePointer<FSForkCBInfoParam>?) -> Int16 { perform(block, asynchronous: false, forkControlBlock) }
@c(_PBGetForkCBInfoAsync) public func PBGetForkCBInfoAsync(_ block: UnsafeMutablePointer<FSForkCBInfoParam>?) -> Int16 { perform(block, asynchronous: true, forkControlBlock) }
@c(_PBCreateFileAndOpenForkUnicodeSync) public func PBCreateFileAndOpenForkUnicodeSync(_ block: UnsafeMutablePointer<FSRefForkIOParam>?) -> Int16 { perform(block, asynchronous: false, createFileAndOpenFork) }
@c(_PBCreateFileAndOpenForkUnicodeAsync) public func PBCreateFileAndOpenForkUnicodeAsync(_ block: UnsafeMutablePointer<FSRefForkIOParam>?) -> Int16 { perform(block, asynchronous: true, createFileAndOpenFork) }

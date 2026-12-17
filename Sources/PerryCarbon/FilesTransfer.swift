#if canImport(Glibc)
import Glibc
#endif
import CPerryCarbon
import GraphiteCore
import GraphiteFiles

// The File Manager's calls on an open file by reference number, made with a
// parameter block: PBWrite, PBClose, the end of file and the mark, space,
// the control block, the locks of ranges. PBReadSync and PBReadAsync are
// with the reading of Files.swift.

/// The offset a block's positioning mode and offset name.
private func position(_ block: UnsafeMutablePointer<IOParam>) -> ForkPosition {
    ForkPosition(mode: UInt16(bitPattern: block.pointee.ioPosMode), offset: Int64(block.pointee.ioPosOffset))
}

/// A block's write: at where its mode says, its count, leaving the mark
/// after what was written in its offset.
private func write(_ block: UnsafeMutablePointer<IOParam>) -> Int16 {
    block.pointee.ioActCount = 0
    guard let fork = fileSystem.fork(block.pointee.ioRefNum) else { return MacError.referenceNumber.osErr }
    guard block.pointee.ioReqCount >= 0 else { return MacError.parameter.osErr }
    if block.pointee.ioReqCount == 0 {
        // A seek: the mark where the mode and offset say.
        let error = osErr { () throws(MacError) in _ = try fork.seek(position(block)) }
        block.pointee.ioPosOffset = Int32(clamping: fork.position)
        return error
    }
    let (count, error) = write(fork, UnsafeRawPointer(block.pointee.ioBuffer), Int(block.pointee.ioReqCount), at: position(block))
    block.pointee.ioActCount = Int32(count)
    block.pointee.ioPosOffset = Int32(clamping: fork.position)
    return error
}

private func close(_ block: UnsafeMutablePointer<IOParam>) -> Int16 {
    FSClose(block.pointee.ioRefNum)
}

/// PBGetEOF's: the end of the file in ioMisc.
private func endOfFile(_ block: UnsafeMutablePointer<IOParam>) -> Int16 {
    guard let fork = fileSystem.fork(block.pointee.ioRefNum) else { return MacError.referenceNumber.osErr }
    block.pointee.ioMisc = UnsafeMutableRawPointer(bitPattern: Int(Int32(clamping: fork.size)))
    return 0
}

/// PBSetEOF's: the end of the file from ioMisc.
private func setEndOfFile(_ block: UnsafeMutablePointer<IOParam>) -> Int16 {
    SetEOF(block.pointee.ioRefNum, Int32(truncatingIfNeeded: Int(bitPattern: block.pointee.ioMisc)))
}

/// PBGetFPos's: the mark in ioPosOffset, in ioActCount and ioReqCount no
/// bytes: GetFPos's does not read or write.
private func markPosition(_ block: UnsafeMutablePointer<IOParam>) -> Int16 {
    guard let fork = fileSystem.fork(block.pointee.ioRefNum) else { return MacError.referenceNumber.osErr }
    block.pointee.ioReqCount = 0
    block.pointee.ioActCount = 0
    block.pointee.ioPosMode = 0
    block.pointee.ioPosOffset = Int32(clamping: fork.position)
    return 0
}

private func setMarkPosition(_ block: UnsafeMutablePointer<IOParam>) -> Int16 {
    SetFPos(block.pointee.ioRefNum, block.pointee.ioPosMode, block.pointee.ioPosOffset)
}

/// PBAllocate's: ioReqCount bytes for the file to grow into, the count
/// allocated in ioActCount. Linux's file systems give them as the file is
/// written.
private func allocate(_ block: UnsafeMutablePointer<IOParam>) -> Int16 {
    guard let fork = fileSystem.fork(block.pointee.ioRefNum) else { return MacError.referenceNumber.osErr }
    guard block.pointee.ioReqCount >= 0 else { return MacError.parameter.osErr }
    do {
        block.pointee.ioActCount = Int32(clamping: try fork.allocate(UInt64(block.pointee.ioReqCount)))
        return 0
    } catch {
        block.pointee.ioActCount = 0
        return error.osErr
    }
}

private func flushFile(_ block: UnsafeMutablePointer<IOParam>) -> Int16 {
    guard let fork = fileSystem.fork(block.pointee.ioRefNum) else { return MacError.referenceNumber.osErr }
    return osErr { () throws(MacError) in try fork.flush() }
}

/// What an open fork's control block says, by reference number or by index:
/// the open forks counted from 1 in the order of their numbers.
private func controlBlock(_ block: UnsafeMutablePointer<FCBPBRec>) -> Int16 {
    let reference: Int16
    if block.pointee.ioFCBIndx > 0 {
        let numbers = fileSystem.openForks.keys.sorted()
        guard Int(block.pointee.ioFCBIndx) <= numbers.count else { return MacError.referenceNumber.osErr }
        reference = numbers[Int(block.pointee.ioFCBIndx) - 1]
    } else {
        reference = block.pointee.ioRefNum
    }
    guard let fork = fileSystem.fork(reference) else { return MacError.referenceNumber.osErr }
    let info = try? fileSystem.catalogInfo(at: fork.path)
    block.pointee.ioRefNum = reference
    if let storage = block.pointee.header.ioNamePtr {
        store(fileSystem.spec(forPath: fork.path).name, at: storage, capacity: 32)
    }
    block.pointee.ioFCBFlNm = Int32(bitPattern: info?.nodeID ?? 0)
    // kioFCBWriteMask (0x0100) for a fork open to write, kioFCBResourceMask (0x0200).
    block.pointee.ioFCBFlags = (fork.canWrite ? 0x0100 : 0) | (fork.kind == .resource ? 0x0200 : 0)
    block.pointee.ioFCBStBlk = 0
    block.pointee.ioFCBEOF = Int32(clamping: fork.size)
    block.pointee.ioFCBPLen = Int32(clamping: (fork.size + 511) / 512 * 512)
    block.pointee.ioFCBCrPs = Int32(clamping: fork.position)
    block.pointee.ioFCBVRefNum = fileSystem.volume.reference
    block.pointee.ioFCBClpSiz = 512
    block.pointee.ioFCBParID = Int32(bitPattern: info?.parentID.rawValue ?? 0)
    return 0
}

/// PBLockRange's and PBUnlockRange's: a file's ranges are locked against
/// other programs, of which there are none; the call checks the fork is open
/// and the range makes sense.
private func rangeLock(_ block: UnsafeMutablePointer<IOParam>) -> Int16 {
    guard fileSystem.fork(block.pointee.ioRefNum) != nil else { return MacError.referenceNumber.osErr }
    guard block.pointee.ioReqCount >= 0 else { return MacError.parameter.osErr }
    block.pointee.ioActCount = block.pointee.ioReqCount
    return 0
}

/// PBXLockRange's and PBXUnlockRange's, with a 64-bit range.
private func rangeLock(_ block: UnsafeMutablePointer<FSRangeLockParam>) -> Int16 {
    guard let fork = fileSystem.fork(reference(block.pointee.forkRefNum)) else { return MacError.referenceNumber.osErr }
    block.pointee.rangeStart = UInt64(max(0, offset(of: fork, block.pointee.positionMode, block.pointee.positionOffset)))
    return 0
}

@c(_PBWriteSync) public func PBWriteSync(_ block: UnsafeMutablePointer<IOParam>?) -> Int16 { perform(block, asynchronous: false, write) }
@c(_PBWriteAsync) public func PBWriteAsync(_ block: UnsafeMutablePointer<IOParam>?) -> Int16 { perform(block, asynchronous: true, write) }
@c(_PBCloseSync) public func PBCloseSync(_ block: UnsafeMutablePointer<IOParam>?) -> Int16 { perform(block, asynchronous: false, close) }
@c(_PBCloseAsync) public func PBCloseAsync(_ block: UnsafeMutablePointer<IOParam>?) -> Int16 { perform(block, asynchronous: true, close) }
@c(_PBGetEOFSync) public func PBGetEOFSync(_ block: UnsafeMutablePointer<IOParam>?) -> Int16 { perform(block, asynchronous: false, endOfFile) }
@c(_PBGetEOFAsync) public func PBGetEOFAsync(_ block: UnsafeMutablePointer<IOParam>?) -> Int16 { perform(block, asynchronous: true, endOfFile) }
@c(_PBSetEOFSync) public func PBSetEOFSync(_ block: UnsafeMutablePointer<IOParam>?) -> Int16 { perform(block, asynchronous: false, setEndOfFile) }
@c(_PBSetEOFAsync) public func PBSetEOFAsync(_ block: UnsafeMutablePointer<IOParam>?) -> Int16 { perform(block, asynchronous: true, setEndOfFile) }
@c(_PBGetFPosSync) public func PBGetFPosSync(_ block: UnsafeMutablePointer<IOParam>?) -> Int16 { perform(block, asynchronous: false, markPosition) }
@c(_PBGetFPosAsync) public func PBGetFPosAsync(_ block: UnsafeMutablePointer<IOParam>?) -> Int16 { perform(block, asynchronous: true, markPosition) }
@c(_PBSetFPosSync) public func PBSetFPosSync(_ block: UnsafeMutablePointer<IOParam>?) -> Int16 { perform(block, asynchronous: false, setMarkPosition) }
@c(_PBSetFPosAsync) public func PBSetFPosAsync(_ block: UnsafeMutablePointer<IOParam>?) -> Int16 { perform(block, asynchronous: true, setMarkPosition) }
@c(_PBAllocateSync) public func PBAllocateSync(_ block: UnsafeMutablePointer<IOParam>?) -> Int16 { perform(block, asynchronous: false, allocate) }
@c(_PBAllocateAsync) public func PBAllocateAsync(_ block: UnsafeMutablePointer<IOParam>?) -> Int16 { perform(block, asynchronous: true, allocate) }
@c(_PBAllocContigSync) public func PBAllocContigSync(_ block: UnsafeMutablePointer<IOParam>?) -> Int16 { perform(block, asynchronous: false, allocate) }
@c(_PBAllocContigAsync) public func PBAllocContigAsync(_ block: UnsafeMutablePointer<IOParam>?) -> Int16 { perform(block, asynchronous: true, allocate) }
@c(_PBFlushFileSync) public func PBFlushFileSync(_ block: UnsafeMutablePointer<IOParam>?) -> Int16 { perform(block, asynchronous: false, flushFile) }
@c(_PBFlushFileAsync) public func PBFlushFileAsync(_ block: UnsafeMutablePointer<IOParam>?) -> Int16 { perform(block, asynchronous: true, flushFile) }
@c(_PBGetFCBInfoSync) public func PBGetFCBInfoSync(_ block: UnsafeMutablePointer<FCBPBRec>?) -> Int16 { perform(block, asynchronous: false, controlBlock) }
@c(_PBGetFCBInfoAsync) public func PBGetFCBInfoAsync(_ block: UnsafeMutablePointer<FCBPBRec>?) -> Int16 { perform(block, asynchronous: true, controlBlock) }
@c(_PBLockRangeSync) public func PBLockRangeSync(_ block: UnsafeMutablePointer<IOParam>?) -> Int16 { perform(block, asynchronous: false) { rangeLock($0) } }
@c(_PBLockRangeAsync) public func PBLockRangeAsync(_ block: UnsafeMutablePointer<IOParam>?) -> Int16 { perform(block, asynchronous: true) { rangeLock($0) } }
@c(_PBUnlockRangeSync) public func PBUnlockRangeSync(_ block: UnsafeMutablePointer<IOParam>?) -> Int16 { perform(block, asynchronous: false) { rangeLock($0) } }
@c(_PBUnlockRangeAsync) public func PBUnlockRangeAsync(_ block: UnsafeMutablePointer<IOParam>?) -> Int16 { perform(block, asynchronous: true) { rangeLock($0) } }

/// OSErr Allocate(short refNum, long *count).
@c(_Allocate)
public func Allocate(_ reference: Int16, _ count: UnsafeMutablePointer<Int32>?) -> Int16 {
    guard let count, let fork = fileSystem.fork(reference) else { return MacError.referenceNumber.osErr }
    guard count.pointee >= 0 else { return MacError.parameter.osErr }
    do {
        count.pointee = Int32(clamping: try fork.allocate(UInt64(count.pointee)))
        return 0
    } catch {
        count.pointee = 0
        return error.osErr
    }
}

/// OSErr AllocContig: the same.
@c(_AllocContig)
public func AllocContig(_ reference: Int16, _ count: UnsafeMutablePointer<Int32>?) -> Int16 {
    Allocate(reference, count)
}

/// OSErr GetVRefNum(short fileRefNum, short *vRefNum): the volume of an
/// open file.
@c(_GetVRefNum)
public func GetVRefNum(_ reference: Int16, _ volume: UnsafeMutablePointer<Int16>?) -> Int16 {
    guard fileSystem.fork(reference) != nil else { return MacError.referenceNumber.osErr }
    volume?.pointee = fileSystem.volume.reference
    return 0
}

/// OSErr PBWaitIOComplete(ParmBlkPtr, Duration timeout): a call is done
/// before it returns, so it is its result.
@c(_PBWaitIOComplete)
public func PBWaitIOComplete(_ block: UnsafeMutableRawPointer?, _ timeout: Int32) -> Int16 {
    guard let block else { return MacError.parameter.osErr }
    return result(of: block)
}

@c(_PBXLockRangeSync) public func PBXLockRangeSync(_ block: UnsafeMutablePointer<FSRangeLockParam>?) -> Int32 { Int32(perform(block, asynchronous: false) { rangeLock($0) }) }
@c(_PBXLockRangeAsync) public func PBXLockRangeAsync(_ block: UnsafeMutablePointer<FSRangeLockParam>?) -> Int32 { Int32(perform(block, asynchronous: true) { rangeLock($0) }) }
@c(_PBXUnlockRangeSync) public func PBXUnlockRangeSync(_ block: UnsafeMutablePointer<FSRangeLockParam>?) -> Int32 { Int32(perform(block, asynchronous: false) { rangeLock($0) }) }
@c(_PBXUnlockRangeAsync) public func PBXUnlockRangeAsync(_ block: UnsafeMutablePointer<FSRangeLockParam>?) -> Int32 { Int32(perform(block, asynchronous: true) { rangeLock($0) }) }

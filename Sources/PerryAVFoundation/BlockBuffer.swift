import Glibc
import PerryObjCInterop

// CMBlockBuffer, as Darwin makes it: a run of bytes made of pieces of
// memory blocks, one after another. A block is the program's memory, or
// memory allocated for the buffer, now or when it is first needed, by the
// block allocator or the program's custom block source; when no buffer
// refers to it any longer it is handed back the same way, unless the
// allocator is kCFAllocatorNull. A buffer made by reference to another
// refers to the other's blocks, so both see the same bytes. A contiguous
// buffer made from a range that is in one block refers to that block too;
// one made from a range across blocks, or asked always to copy, has a
// block of its own with the bytes copied into it. CFAllocators are
// CoreFoundation's, found when first needed.

private let success: Int32 = 0
private let structureAllocationFailed: Int32 = -12700
private let blockAllocationFailed: Int32 = -12701
private let badCustomBlockSource: Int32 = -12702
private let badOffsetParameter: Int32 = -12703
private let badLengthParameter: Int32 = -12704
private let badPointerParameter: Int32 = -12705
private let unallocatedBlock: Int32 = -12707

/// kCMBlockBufferAssureMemoryNowFlag and kCMBlockBufferAlwaysCopyDataFlag.
private let assureMemoryNow: UInt32 = 1 << 0, alwaysCopyData: UInt32 = 1 << 1

/// CoreFoundation's allocators, which allocate and free blocks.
enum Allocators {
    typealias Allocate = @convention(c) (UnsafeRawPointer?, Int, UInt) -> UnsafeMutableRawPointer?
    typealias Deallocate = @convention(c) (UnsafeRawPointer?, UnsafeMutableRawPointer?) -> Void

    nonisolated(unsafe) private static var loaded = false
    nonisolated(unsafe) private static var allocateFunction: Allocate?
    nonisolated(unsafe) private static var deallocateFunction: Deallocate?
    nonisolated(unsafe) private static var nullAllocator: UnsafeRawPointer?
    private static let lock = Lock()

    private static func load() {
        lock.withLock {
            guard !loaded, let lookup = VideoGL.lookup else { return }
            loaded = true
            func find(_ name: String) -> UnsafeMutableRawPointer? {
                "/System/Library/Frameworks/CoreFoundation.framework/Versions/A/CoreFoundation".withCString { library in
                    name.withCString { lookup(library, $0) }
                }
            }
            allocateFunction = find("_CFAllocatorAllocate").map { unsafeBitCast($0, to: Allocate.self) }
            deallocateFunction = find("_CFAllocatorDeallocate").map { unsafeBitCast($0, to: Deallocate.self) }
            nullAllocator = find("_kCFAllocatorNull")?.load(as: UnsafeRawPointer?.self)
        }
    }

    /// Whether the allocator is kCFAllocatorNull, which allocates and frees nothing.
    static func isNull(_ allocator: UnsafeRawPointer?) -> Bool {
        load()
        return allocator != nil && allocator == nullAllocator
    }

    static func allocate(_ allocator: UnsafeRawPointer?, _ size: Int) -> UnsafeMutableRawPointer? {
        load()
        if isNull(allocator) { return nil }
        guard let allocateFunction else { return malloc(max(size, 1)) }
        return allocateFunction(allocator, size, 0)
    }

    static func deallocate(_ allocator: UnsafeRawPointer?, _ memory: UnsafeMutableRawPointer) {
        load()
        if isNull(allocator) { return }
        guard let deallocateFunction else { return free(memory) }
        deallocateFunction(allocator, memory)
    }
}

/// CMBlockBufferCustomBlockSource, which Darwin packs to four bytes: the
/// version, then AllocateBlock, FreeBlock and the refCon.
struct CustomBlockSource {
    typealias Allocate = @convention(c) (UnsafeMutableRawPointer?, Int) -> UnsafeMutableRawPointer?
    typealias Free = @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, Int) -> Void

    var allocate: Allocate?
    var free: Free?
    var refCon: UnsafeMutableRawPointer?

    static func read(_ source: UnsafeRawPointer?) -> (CustomBlockSource?, valid: Bool) {
        guard let source else { return (nil, true) }
        let word = MemoryLayout<UnsafeRawPointer>.size
        guard source.loadUnaligned(as: UInt32.self) == 0 else { return (nil, false) }
        let allocate = source.loadUnaligned(fromByteOffset: 4, as: UnsafeMutableRawPointer?.self)
        let free = source.loadUnaligned(fromByteOffset: 4 + word, as: UnsafeMutableRawPointer?.self)
        let refCon = source.loadUnaligned(fromByteOffset: 4 + 2 * word, as: UnsafeMutableRawPointer?.self)
        return (CustomBlockSource(allocate: allocate.map { unsafeBitCast($0, to: Allocate.self) },
                                  free: free.map { unsafeBitCast($0, to: Free.self) }, refCon: refCon), true)
    }
}

/// A block of memory, which the buffers referring to it share.
final class MemoryBlock: @unchecked Sendable {
    private(set) var memory: UnsafeMutableRawPointer?
    let length: Int
    private let allocator: UnsafeRawPointer?
    private let source: CustomBlockSource?
    private let lock = Lock()

    init(memory: UnsafeMutableRawPointer?, length: Int, allocator: UnsafeRawPointer?, source: CustomBlockSource?) {
        (self.memory, self.length, self.allocator, self.source) = (memory, length, allocator, source)
    }

    /// The memory, allocated if it isn't yet; nil when it can't be.
    func assure() -> UnsafeMutableRawPointer? {
        lock.withLock {
            if memory == nil {
                if let source {
                    memory = source.allocate?(source.refCon, length)
                } else {
                    memory = Allocators.allocate(allocator, length)
                }
            }
            return memory
        }
    }

    deinit {
        guard let memory else { return }
        if let source {
            source.free?(source.refCon, memory, length)
        } else {
            Allocators.deallocate(allocator, memory)
        }
    }
}

/// A piece of a block: its bytes from the offset, of the length.
struct BlockSegment {
    var block: MemoryBlock
    var offset: Int
    var length: Int
}

final class BlockBufferState: @unchecked Sendable {
    private let lock = Lock()
    private var segments: [BlockSegment] = []

    var length: Int { lock.withLock { segments.reduce(0) { $0 + $1.length } } }

    func append(_ appended: [BlockSegment]) { lock.withLock { segments += appended } }

    /// The pieces of the range, which must be in the buffer.
    func slice(_ offset: Int, _ length: Int) -> [BlockSegment] {
        lock.withLock {
            var result: [BlockSegment] = []
            var start = 0
            for segment in segments {
                let end = start + segment.length
                let low = max(offset, start), high = min(offset + length, end)
                if low < high {
                    result.append(BlockSegment(block: segment.block, offset: segment.offset + low - start, length: high - low))
                }
                start = end
            }
            return result
        }
    }

    /// Whether the range is in the buffer: within it and, unless it is
    /// empty, starting before its end.
    func contains(_ offset: Int, _ length: Int) -> Bool {
        let total = self.length
        return offset >= 0 && length >= 0 && offset + length <= total
    }

    func assure() -> Bool {
        lock.withLock { segments.allSatisfy { $0.block.assure() != nil } }
    }

    /// Each piece of the range, with its memory; nil if a block isn't allocated.
    func pieces(_ offset: Int, _ length: Int) -> [UnsafeMutableRawBufferPointer]? {
        var pieces: [UnsafeMutableRawBufferPointer] = []
        for segment in slice(offset, length) {
            guard let memory = segment.block.memory else { return nil }
            pieces.append(UnsafeMutableRawBufferPointer(start: memory + segment.offset, count: segment.length))
        }
        return pieces
    }
}

@ObjCClass("__PerryCMBlockBuffer")
open class BlockBuffer: NSObject {
    static let states = StateTable<BlockBufferState>()

    static func make(_ state: BlockBufferState) -> UnsafeMutableRawPointer? {
        let buffer = NSObject(objCClass.pointer).newInstance()
        states.set(buffer.objcObject, state)
        return buffer.objCOwnedReturnValue()
    }

    @ObjCMethod("_cfTypeID") func cfTypeID() -> UInt { MediaTypeIDs.blockBuffer }

    @ObjCMethod("dealloc")
    func dealloc() {
        BlockBuffer.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: BlockBuffer.objCClass.pointer)
    }
}

/// The block for a memory block argument: the memory, or one to be
/// allocated; or the error the arguments are.
private func block(_ memory: UnsafeMutableRawPointer?, _ blockLength: Int, _ allocator: UnsafeRawPointer?, _ source: UnsafeRawPointer?,
                   _ offset: Int, _ dataLength: Int, _ flags: UInt32) -> Result<BlockSegment, CMError> {
    let (custom, valid) = CustomBlockSource.read(source)
    guard valid else { return .failure(CMError(badCustomBlockSource)) }
    guard blockLength > 0, offset >= 0, dataLength >= 0, offset + dataLength <= blockLength else { return .failure(CMError(badLengthParameter)) }
    let block = MemoryBlock(memory: memory, length: blockLength, allocator: allocator, source: custom)
    if flags & assureMemoryNow != 0, block.assure() == nil { return .failure(CMError(blockAllocationFailed)) }
    return .success(BlockSegment(block: block, offset: offset, length: dataLength))
}

struct CMError: Error {
    let status: Int32
    init(_ status: Int32) { self.status = status }
}

@c(_CMBlockBufferCreateEmpty)
public func CMBlockBufferCreateEmpty(_ allocator: UnsafeRawPointer?, _ capacity: UInt32, _ flags: UInt32,
                                     _ out: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard let out else { return badPointerParameter }
    out.pointee = BlockBuffer.make(BlockBufferState())
    return out.pointee == nil ? structureAllocationFailed : success
}

@c(_CMBlockBufferCreateWithMemoryBlock)
public func CMBlockBufferCreateWithMemoryBlock(_ allocator: UnsafeRawPointer?, _ memoryBlock: UnsafeMutableRawPointer?, _ blockLength: Int,
                                               _ blockAllocator: UnsafeRawPointer?, _ customBlockSource: UnsafeRawPointer?,
                                               _ offsetToData: Int, _ dataLength: Int, _ flags: UInt32,
                                               _ out: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard let out else { return badPointerParameter }
    switch block(memoryBlock, blockLength, blockAllocator, customBlockSource, offsetToData, dataLength, flags) {
    case .failure(let error): return error.status
    case .success(let segment):
        let state = BlockBufferState()
        state.append([segment])
        out.pointee = BlockBuffer.make(state)
        return success
    }
}

@c(_CMBlockBufferAppendMemoryBlock)
public func CMBlockBufferAppendMemoryBlock(_ buffer: UnsafeMutableRawPointer?, _ memoryBlock: UnsafeMutableRawPointer?, _ blockLength: Int,
                                           _ blockAllocator: UnsafeRawPointer?, _ customBlockSource: UnsafeRawPointer?,
                                           _ offsetToData: Int, _ dataLength: Int, _ flags: UInt32) -> Int32 {
    guard let state = BlockBuffer.states[buffer] else { return badPointerParameter }
    switch block(memoryBlock, blockLength, blockAllocator, customBlockSource, offsetToData, dataLength, flags) {
    case .failure(let error): return error.status
    case .success(let segment):
        state.append([segment])
        return success
    }
}

/// The range of the target: dataLength 0 is the rest of it.
private func reference(_ target: UnsafeMutableRawPointer?, _ offset: Int, _ dataLength: Int) -> Result<[BlockSegment], CMError> {
    guard let state = BlockBuffer.states[target] else { return .failure(CMError(badPointerParameter)) }
    let total = state.length
    guard offset >= 0, offset <= total else { return .failure(CMError(badOffsetParameter)) }
    let length = dataLength == 0 ? total - offset : dataLength
    guard state.contains(offset, length) else { return .failure(CMError(badLengthParameter)) }
    return .success(state.slice(offset, length))
}

@c(_CMBlockBufferCreateWithBufferReference)
public func CMBlockBufferCreateWithBufferReference(_ allocator: UnsafeRawPointer?, _ target: UnsafeMutableRawPointer?, _ offsetToData: Int,
                                                   _ dataLength: Int, _ flags: UInt32,
                                                   _ out: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard let out else { return badPointerParameter }
    switch reference(target, offsetToData, dataLength) {
    case .failure(let error): return error.status
    case .success(let segments):
        let state = BlockBufferState()
        state.append(segments)
        out.pointee = BlockBuffer.make(state)
        return success
    }
}

@c(_CMBlockBufferAppendBufferReference)
public func CMBlockBufferAppendBufferReference(_ buffer: UnsafeMutableRawPointer?, _ target: UnsafeMutableRawPointer?, _ offsetToData: Int,
                                               _ dataLength: Int, _ flags: UInt32) -> Int32 {
    guard let state = BlockBuffer.states[buffer] else { return badPointerParameter }
    switch reference(target, offsetToData, dataLength) {
    case .failure(let error): return error.status
    case .success(let segments):
        state.append(segments)
        return success
    }
}

/// The range in one block, unless it is across blocks or always to be
/// copied: then a new block, with the range's bytes.
@c(_CMBlockBufferCreateContiguous)
public func CMBlockBufferCreateContiguous(_ allocator: UnsafeRawPointer?, _ source: UnsafeMutableRawPointer?, _ blockAllocator: UnsafeRawPointer?,
                                          _ customBlockSource: UnsafeRawPointer?, _ offsetToData: Int, _ dataLength: Int, _ flags: UInt32,
                                          _ out: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard let out else { return badPointerParameter }
    let segments: [BlockSegment]
    switch reference(source, offsetToData, dataLength) {
    case .failure(let error): return error.status
    case .success(let found): segments = found
    }
    let state = BlockBufferState()
    if segments.count <= 1, flags & alwaysCopyData == 0 {
        state.append(segments)
    } else {
        let length = segments.reduce(0) { $0 + $1.length }
        let segment: BlockSegment
        switch block(nil, length, blockAllocator, customBlockSource, 0, length, 0) {
        case .failure(let error): return error.status
        case .success(let made): segment = made
        }
        guard let memory = segment.block.assure() else { return blockAllocationFailed }
        var written = 0
        for piece in segments {
            guard let bytes = piece.block.memory else { return unallocatedBlock }
            (memory + written).copyMemory(from: bytes + piece.offset, byteCount: piece.length)
            written += piece.length
        }
        state.append([segment])
    }
    out.pointee = BlockBuffer.make(state)
    return success
}

@c(_CMBlockBufferAssureBlockMemory)
public func CMBlockBufferAssureBlockMemory(_ buffer: UnsafeMutableRawPointer?) -> Int32 {
    guard let state = BlockBuffer.states[buffer] else { return badPointerParameter }
    return state.assure() ? success : blockAllocationFailed
}

@c(_CMBlockBufferGetDataLength)
public func CMBlockBufferGetDataLength(_ buffer: UnsafeMutableRawPointer?) -> Int { BlockBuffer.states[buffer]?.length ?? 0 }

@c(_CMBlockBufferIsEmpty)
public func CMBlockBufferIsEmpty(_ buffer: UnsafeMutableRawPointer?) -> UInt8 { (BlockBuffer.states[buffer]?.length ?? 0) == 0 ? 1 : 0 }

/// The bytes at the offset, as far as its block has them, and the
/// buffer's length; a block not yet allocated has none.
@c(_CMBlockBufferGetDataPointer)
public func CMBlockBufferGetDataPointer(_ buffer: UnsafeMutableRawPointer?, _ offset: Int, _ lengthAtOffset: UnsafeMutablePointer<Int>?,
                                        _ totalLength: UnsafeMutablePointer<Int>?,
                                        _ dataPointer: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard let state = BlockBuffer.states[buffer] else { return badPointerParameter }
    let total = state.length
    guard offset >= 0, offset < total, let segment = state.slice(offset, 1).first else { return badOffsetParameter }
    totalLength?.pointee = total
    guard let memory = segment.block.memory else {
        lengthAtOffset?.pointee = 0
        dataPointer?.pointee = nil
        return unallocatedBlock
    }
    // The piece of the block from the offset to the end of its segment.
    let rest = state.slice(offset, total - offset).first?.length ?? 1
    lengthAtOffset?.pointee = rest
    dataPointer?.pointee = memory + segment.offset
    return success
}

/// Whether the range is in one block; a length of 0 is the rest of the buffer.
@c(_CMBlockBufferIsRangeContiguous)
public func CMBlockBufferIsRangeContiguous(_ buffer: UnsafeMutableRawPointer?, _ offset: Int, _ length: Int) -> UInt8 {
    guard let state = BlockBuffer.states[buffer] else { return 0 }
    let total = state.length
    let length = length == 0 ? total - offset : length
    guard state.contains(offset, length) else { return 0 }
    return state.slice(offset, length).count <= 1 ? 1 : 0
}

/// The range's checks: in the buffer, and its blocks allocated if asked.
private func range(_ buffer: UnsafeMutableRawPointer?, _ offset: Int, _ length: Int,
                   assuring: Bool) -> Result<[UnsafeMutableRawBufferPointer], CMError> {
    guard let state = BlockBuffer.states[buffer] else { return .failure(CMError(badPointerParameter)) }
    guard offset >= 0, offset <= state.length else { return .failure(CMError(badOffsetParameter)) }
    guard state.contains(offset, length) else { return .failure(CMError(badLengthParameter)) }
    if assuring { _ = state.assure() }
    guard let pieces = state.pieces(offset, length) else { return .failure(CMError(unallocatedBlock)) }
    return .success(pieces)
}

/// The bytes written into the range, its blocks allocated if they aren't.
@c(_CMBlockBufferReplaceDataBytes)
public func CMBlockBufferReplaceDataBytes(_ source: UnsafeRawPointer?, _ destination: UnsafeMutableRawPointer?, _ offset: Int,
                                          _ length: Int) -> Int32 {
    guard let source else { return badPointerParameter }
    switch range(destination, offset, length, assuring: true) {
    case .failure(let error): return error.status
    case .success(let pieces):
        var read = 0
        for piece in pieces {
            piece.baseAddress?.copyMemory(from: source + read, byteCount: piece.count)
            read += piece.count
        }
        return success
    }
}

@c(_CMBlockBufferCopyDataBytes)
public func CMBlockBufferCopyDataBytes(_ buffer: UnsafeMutableRawPointer?, _ offset: Int, _ length: Int,
                                       _ destination: UnsafeMutableRawPointer?) -> Int32 {
    guard let destination else { return badPointerParameter }
    switch range(buffer, offset, length, assuring: false) {
    case .failure(let error): return error.status
    case .success(let pieces):
        var written = 0
        for piece in pieces {
            if let bytes = piece.baseAddress { (destination + written).copyMemory(from: bytes, byteCount: piece.count) }
            written += piece.count
        }
        return success
    }
}

@c(_CMBlockBufferFillDataBytes)
public func CMBlockBufferFillDataBytes(_ fillByte: CChar, _ buffer: UnsafeMutableRawPointer?, _ offset: Int, _ length: Int) -> Int32 {
    switch range(buffer, offset, length, assuring: true) {
    case .failure(let error): return error.status
    case .success(let pieces):
        for piece in pieces { piece.baseAddress.map { _ = memset($0, Int32(fillByte), piece.count) } }
        return success
    }
}

/// The bytes of the range: one block's, in place, else copied into the
/// temporary block given.
@c(_CMBlockBufferAccessDataBytes)
public func CMBlockBufferAccessDataBytes(_ buffer: UnsafeMutableRawPointer?, _ offset: Int, _ length: Int,
                                         _ temporaryBlock: UnsafeMutableRawPointer?,
                                         _ returnedPointer: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard let returnedPointer else { return badPointerParameter }
    switch range(buffer, offset, length, assuring: false) {
    case .failure(let error): return error.status
    case .success(let pieces):
        if pieces.count == 1 {
            returnedPointer.pointee = pieces[0].baseAddress
            return success
        }
        guard let temporaryBlock else { return badPointerParameter }
        returnedPointer.pointee = temporaryBlock
        return CMBlockBufferCopyDataBytes(buffer, offset, length, temporaryBlock)
    }
}

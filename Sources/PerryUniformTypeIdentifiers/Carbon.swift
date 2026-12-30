import Glibc
import GraphiteCore
import GraphiteEvents
import PerryObjCInterop

// Mac apps' alone: armv7 runs only iOS apps, so it has none of this.
#if !arch(arm)
// The rest of CoreServices' Carbon utilities that older Mac programs call:
// the math functions that SDKs before 10.7 bound through CoreServices (its
// vecLib), the Memory Manager's pointers and handles, the Code Fragment
// Manager's lookups (which find nothing), Launch Services' display names,
// and the Time Manager's clock.

@ObjCWrapper("NSURL")
class DisplayNameURL: NSObject {
    @ObjCMethod("path") func path() -> String?
    @ObjCMethod("isFileURL") func isFileURL() -> Bool
}

// MARK: - Script Manager

/// smKCHRCache returns a stable pointer. Some callers read the packed
/// keyboard resource directly, including its native-endian table count.
/// Graphite distinguishes plain, Shift and Caps Lock and has no dead keys.
private let keyboardResource: Int = {
    let modifiers: [UInt16] = [0, 0x200, 0x400]
    let bytes = UnsafeMutablePointer<UInt8>.allocate(capacity: 260 + 128 * modifiers.count + 2)
    bytes.initialize(repeating: 0, count: 260 + 128 * modifiers.count + 2)
    for flags in 0..<256 {
        bytes[2 + flags] = flags & 2 != 0 ? 1 : (flags & 4 != 0 ? 2 : 0)
    }
    UnsafeMutableRawPointer(bytes).storeBytes(of: UInt16(modifiers.count), toByteOffset: 258, as: UInt16.self)
    for (table, modifier) in modifiers.enumerated() {
        for key in 0..<128 {
            bytes[260 + table * 128 + key] = UInt8(truncatingIfNeeded: KeyboardLayout.us.keyTranslate(modifier | UInt16(key)))
        }
    }
    return Int(bitPattern: bytes)
}()

/// CoreServices exposes the same script settings as Carbon.
@DarwinC("_GetScriptManagerVariable")
public func GetScriptManagerVariable(_ selector: Int16) -> Int {
    if selector == 38 { return keyboardResource } // smKCHRCache
    return ScriptManager.managerVariable(ScriptManagerVariable(rawValue: selector))
}

#if arch(x86_64) || arch(arm64)
/// Carbon re-exports CoreServices on 64-bit Macs. Use the same U.S.
/// mapping as smKCHRCache, which has no pending dead keys.
@DarwinC("_KeyTranslate")
public func KeyTranslate(_ table: UnsafeRawPointer?, _ keyCode: UInt16, _ state: UnsafeMutablePointer<UInt32>?) -> UInt32 {
    state?.pointee = 0
    return KeyboardLayout.us.keyTranslate(keyCode)
}
#endif

// MARK: - Power Manager

/// Some SDKs bind this through CoreServices. Match Carbon's unimpErr when
/// the host cannot be asked to postpone sleep.
@DarwinC("_UpdateSystemActivity")
public func UpdateSystemActivity(_ activity: UInt8) -> Int32 { -4 }

// MARK: - Math

@DarwinC("_exp2") public func darwinExp2(_ x: Double) -> Double { exp2(x) }
@DarwinC("_exp2f") public func darwinExp2f(_ x: Float) -> Float { exp2f(x) }
@DarwinC("_fmax") public func darwinFmax(_ x: Double, _ y: Double) -> Double { fmax(x, y) }
@DarwinC("_fmin") public func darwinFmin(_ x: Double, _ y: Double) -> Double { fmin(x, y) }
@DarwinC("_fmaxf") public func darwinFmaxf(_ x: Float, _ y: Float) -> Float { fmaxf(x, y) }
@DarwinC("_fminf") public func darwinFminf(_ x: Float, _ y: Float) -> Float { fminf(x, y) }
@DarwinC("_nextafterf") public func darwinNextafterf(_ x: Float, _ y: Float) -> Float { nextafterf(x, y) }
@DarwinC("_nextafter") public func darwinNextafter(_ x: Double, _ y: Double) -> Double { nextafter(x, y) }

// MARK: - Memory Manager

/// Ptr NewPtr(Size), NewPtrClear and DisposePtr: blocks from malloc, which
/// MemError reports on (memFullErr when one couldn't be had).
nonisolated(unsafe) private var lastMemoryError: Int16 = 0

/// The blocks the Memory Manager has given: pointers with their sizes, for
/// GetPtrSize, and the handles there are, for RecoverHandle and the calls
/// that say whether a block is one of its own. Programs allocate from any
/// thread.
private enum Blocks {
    nonisolated(unsafe) private static let lock: UnsafeMutablePointer<pthread_mutex_t> = {
        let lock = UnsafeMutablePointer<pthread_mutex_t>.allocate(capacity: 1)
        pthread_mutex_init(lock, nil)
        return lock
    }()
    /// A pointer's size, and the most it has been, which is the room it has.
    nonisolated(unsafe) private static var pointers: [UInt: (size: Int, room: Int)] = [:]
    nonisolated(unsafe) private static var handles: Set<UInt> = []

    private static func locked<T>(_ body: () -> T) -> T {
        pthread_mutex_lock(lock)
        defer { pthread_mutex_unlock(lock) }
        return body()
    }

    static func add(pointer: UnsafeMutableRawPointer, size: Int) { locked { pointers[UInt(bitPattern: pointer)] = (size, size) } }
    /// False if the pointer hasn't the room.
    static func resize(pointer: UnsafeMutableRawPointer, to size: Int) -> Bool {
        locked {
            guard let room = pointers[UInt(bitPattern: pointer)]?.room, size <= room else { return false }
            pointers[UInt(bitPattern: pointer)] = (size, room)
            return true
        }
    }
    static func remove(pointer: UnsafeMutableRawPointer) { locked { pointers[UInt(bitPattern: pointer)] = nil } }
    static func size(ofPointer pointer: UnsafeMutableRawPointer) -> Int? { locked { pointers[UInt(bitPattern: pointer)]?.size } }
    static func add(handle: UnsafeMutableRawPointer) { locked { _ = handles.insert(UInt(bitPattern: handle)) } }
    static func remove(handle: UnsafeMutableRawPointer) { locked { _ = handles.remove(UInt(bitPattern: handle)) } }
    static func has(handle: UnsafeMutableRawPointer) -> Bool { locked { handles.contains(UInt(bitPattern: handle)) } }
    static func handle(where match: (UnsafeMutableRawPointer) -> Bool) -> UnsafeMutableRawPointer? {
        locked { handles.lazy.compactMap { UnsafeMutableRawPointer(bitPattern: $0) }.first(where: match) }
    }
}

@c(_NewPtr)
public func NewPtr(_ size: Int) -> UnsafeMutableRawPointer? {
    let block = size >= 0 ? malloc(max(size, 1)) : nil
    lastMemoryError = block == nil ? -108 : 0
    if let block { Blocks.add(pointer: block, size: size) }
    return block
}

@c(_NewPtrClear)
public func NewPtrClear(_ size: Int) -> UnsafeMutableRawPointer? {
    let block = size >= 0 ? calloc(1, max(size, 1)) : nil
    lastMemoryError = block == nil ? -108 : 0
    if let block { Blocks.add(pointer: block, size: size) }
    return block
}

@c(_DisposePtr)
public func DisposePtr(_ block: UnsafeMutableRawPointer?) {
    if let block { Blocks.remove(pointer: block) }
    free(block)
    lastMemoryError = 0
}

@c(_MemError) public func MemError() -> Int16 { lastMemoryError }

/// A Handle: a pointer to a master pointer, the block's address, which the
/// block's size and classic lock and purge flags follow it.
private struct MasterPointer {
    var block: UnsafeMutableRawPointer?
    var size: Int
    var state: UInt8 = 0
}

private func newHandle(_ size: Int, clear: Bool) -> UnsafeMutablePointer<MasterPointer>? {
    guard size >= 0, let block = clear ? calloc(1, max(size, 1)) : malloc(max(size, 1)) else {
        lastMemoryError = -108                                  // memFullErr
        return nil
    }
    let handle = UnsafeMutablePointer<MasterPointer>.allocate(capacity: 1)
    handle.initialize(to: MasterPointer(block: block, size: size))
    Blocks.add(handle: UnsafeMutableRawPointer(handle))
    lastMemoryError = 0
    return handle
}

private func master(_ handle: UnsafeMutableRawPointer?) -> UnsafeMutablePointer<MasterPointer>? {
    handle?.assumingMemoryBound(to: MasterPointer.self)
}

@c(_NewHandle)
public func NewHandle(_ size: Int) -> UnsafeMutableRawPointer? { newHandle(size, clear: false).map(UnsafeMutableRawPointer.init) }

@c(_NewHandleClear)
public func NewHandleClear(_ size: Int) -> UnsafeMutableRawPointer? { newHandle(size, clear: true).map(UnsafeMutableRawPointer.init) }

/// Handle TempNewHandle(Size, OSErr *resultCode).
@c(_TempNewHandle)
public func TempNewHandle(_ size: Int, _ result: UnsafeMutablePointer<Int16>?) -> UnsafeMutableRawPointer? {
    let handle = newHandle(size, clear: false)
    result?.pointee = lastMemoryError
    return handle.map(UnsafeMutableRawPointer.init)
}

@c(_DisposeHandle)
public func DisposeHandle(_ handle: UnsafeMutableRawPointer?) {
    lastMemoryError = 0
    guard let handle = master(handle) else { return }
    Blocks.remove(handle: UnsafeMutableRawPointer(handle))
    free(handle.pointee.block)
    handle.deinitialize(count: 1)
    handle.deallocate()
}

@c(_TempDisposeHandle)
public func TempDisposeHandle(_ handle: UnsafeMutableRawPointer?, _ result: UnsafeMutablePointer<Int16>?) {
    DisposeHandle(handle)
    result?.pointee = 0
}

private func updateHandleState(_ handle: UnsafeMutableRawPointer?, _ update: (UInt8) -> UInt8) {
    guard let entry = master(handle) else { lastMemoryError = -109; return }
    entry.pointee.state = update(entry.pointee.state)
    lastMemoryError = 0
}

@c(_HGetState)
public func HGetState(_ handle: UnsafeMutableRawPointer?) -> Int8 {
    guard let entry = master(handle) else { lastMemoryError = -109; return 0 }
    lastMemoryError = 0
    return Int8(bitPattern: entry.pointee.state)
}

@c(_HSetState)
public func HSetState(_ handle: UnsafeMutableRawPointer?, _ state: Int8) {
    updateHandleState(handle) { _ in UInt8(bitPattern: state) }
}

@c(_HLock) public func HLock(_ handle: UnsafeMutableRawPointer?) { updateHandleState(handle) { $0 | 0x80 } }
@c(_HUnlock) public func HUnlock(_ handle: UnsafeMutableRawPointer?) { updateHandleState(handle) { $0 & ~0x80 } }
@c(_HLockHi) public func HLockHi(_ handle: UnsafeMutableRawPointer?) { HLock(handle) }
/// void HPurge(Handle): nothing is purged, and a handle's state doesn't say
/// it may be, as Mac OS X's doesn't.
@c(_HPurge) public func HPurge(_ handle: UnsafeMutableRawPointer?) { updateHandleState(handle) { $0 } }
@c(_HNoPurge) public func HNoPurge(_ handle: UnsafeMutableRawPointer?) { updateHandleState(handle) { $0 & ~0x40 } }

@c(_TempHLock)
public func TempHLock(_ handle: UnsafeMutableRawPointer?, _ result: UnsafeMutablePointer<Int16>?) {
    HLock(handle)
    result?.pointee = lastMemoryError
}

@c(_TempHUnlock)
public func TempHUnlock(_ handle: UnsafeMutableRawPointer?, _ result: UnsafeMutablePointer<Int16>?) {
    HUnlock(handle)
    result?.pointee = lastMemoryError
}

@c(_GetHandleSize)
public func GetHandleSize(_ handle: UnsafeMutableRawPointer?) -> Int {
    guard let handle = master(handle) else {
        lastMemoryError = -109
        return 0
    }
    // An empty handle has no size: nilHandleErr.
    lastMemoryError = handle.pointee.block == nil ? -109 : 0
    return handle.pointee.size
}

/// void SetHandleSize(Handle, Size): the block grown or shrunk, its master
/// pointer moved to wherever it now is.
@c(_SetHandleSize)
public func SetHandleSize(_ handle: UnsafeMutableRawPointer?, _ size: Int) {
    guard let handle = master(handle), size >= 0 else {
        lastMemoryError = handle == nil ? -109 : -50
        return
    }
    guard let block = realloc(handle.pointee.block, max(size, 1)) else {
        lastMemoryError = -108
        return
    }
    handle.pointee.block = block
    handle.pointee.size = size
    lastMemoryError = 0
}

/// Search or replace bytes of a movable handle. Both input strings can
/// point into the handle itself, so copy them before resizing the block.
@c(_Munger)
public func Munger(_ handle: UnsafeMutableRawPointer?, _ offset: Int, _ target: UnsafeRawPointer?, _ length: Int,
                   _ replacement: UnsafeRawPointer?, _ replacementLength: Int) -> Int {
    guard let pointer = master(handle), let block = pointer.pointee.block else {
        lastMemoryError = -109
        return -1
    }
    guard length >= 0, replacementLength >= 0 else {
        lastMemoryError = -50
        return -1
    }
    var bytes = Array(UnsafeRawBufferPointer(start: block, count: pointer.pointee.size))
    let search = target.map { Array(UnsafeRawBufferPointer(start: $0, count: length)) }
    let insert = replacement.map { Array(UnsafeRawBufferPointer(start: $0, count: replacementLength)) }
    lastMemoryError = 0
    guard let result = munger(&bytes, offset: offset, target: search, length: length, replacement: insert) else { return -1 }
    if insert != nil {
        if bytes.count != pointer.pointee.size { SetHandleSize(handle, bytes.count) }
        guard lastMemoryError == 0, let output = pointer.pointee.block else { return -1 }
        if !bytes.isEmpty { bytes.withUnsafeBytes { output.copyMemory(from: $0.baseAddress!, byteCount: bytes.count) } }
    }
    return result
}

/// OSErr PtrAndHand(const void *, Handle, long): appends the bytes to the
/// handle's block.
@c(_PtrAndHand)
public func PtrAndHand(_ bytes: UnsafeRawPointer?, _ handle: UnsafeMutableRawPointer?, _ size: Int) -> Int16 {
    guard let entry = master(handle), size >= 0 else { return handle == nil ? -109 : -50 }
    let old = entry.pointee.size
    SetHandleSize(handle, old + size)
    guard lastMemoryError == 0 else { return lastMemoryError }
    if let bytes, size > 0, let block = entry.pointee.block { (block + old).copyMemory(from: bytes, byteCount: size) }
    return 0
}

/// OSErr PtrToHand(const void *, Handle *, long): a new handle holding a
/// copy of the bytes.
@c(_PtrToHand)
public func PtrToHand(_ bytes: UnsafeRawPointer?, _ result: UnsafeMutablePointer<UnsafeMutableRawPointer?>?, _ size: Int) -> Int16 {
    guard let result, size >= 0 else { return -50 }
    guard let handle = NewHandle(size) else {
        result.pointee = nil
        return -108   // memFullErr
    }
    if let bytes, size > 0, let block = master(handle)?.pointee.block { block.copyMemory(from: bytes, byteCount: size) }
    result.pointee = handle
    return 0
}

/// OSErr PtrToXHand(const void *, Handle, long): the handle's block replaced
/// by a copy of the bytes.
@c(_PtrToXHand)
public func PtrToXHand(_ bytes: UnsafeRawPointer?, _ handle: UnsafeMutableRawPointer?, _ size: Int) -> Int16 {
    guard let entry = master(handle), size >= 0 else { return handle == nil ? -109 : -50 }
    SetHandleSize(handle, size)
    guard lastMemoryError == 0 else { return lastMemoryError }
    if let bytes, size > 0, let block = entry.pointee.block { block.copyMemory(from: bytes, byteCount: size) }
    return 0
}

/// Duplicates the handle, leaving the original allocated for its owner.
@c(_HandToHand)
public func HandToHand(_ handle: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int16 {
    guard let handle, let source = master(handle.pointee) else {
        lastMemoryError = -109
        return lastMemoryError
    }
    var copy: UnsafeMutableRawPointer?
    let result = PtrToHand(source.pointee.block, &copy, source.pointee.size)
    if result == 0 { handle.pointee = copy }
    return result
}

/// OSErr HandAndHand(Handle a, Handle b): appends a's bytes to b's.
@c(_HandAndHand)
public func HandAndHand(_ source: UnsafeMutableRawPointer?, _ destination: UnsafeMutableRawPointer?) -> Int16 {
    guard let from = master(source) else { return -109 }
    return PtrAndHand(from.pointee.block, destination, from.pointee.size)
}

/// Size MaxBlock(void): the largest block that could be had, for programs
/// sizing their buffers by it: 64 MB, which malloc gives as it's used.
@c(_MaxBlock) public func MaxBlock() -> Int { 64 << 20 }

// MARK: The rest of the Memory Manager

/// Size GetPtrSize(Ptr): what NewPtr was asked for; 0, with memWZErr, for
/// a block that isn't one of the Memory Manager's.
@c(_GetPtrSize)
public func GetPtrSize(_ pointer: UnsafeMutableRawPointer?) -> Int {
    guard let pointer, let size = Blocks.size(ofPointer: pointer) else {
        lastMemoryError = -111                                  // memWZErr
        return 0
    }
    lastMemoryError = 0
    return size
}

/// void SetPtrSize(Ptr, Size): a pointer's block can't move, so it grows
/// no larger than it has been: memFullErr past that.
@c(_SetPtrSize)
public func SetPtrSize(_ pointer: UnsafeMutableRawPointer?, _ size: Int) {
    guard let pointer, Blocks.size(ofPointer: pointer) != nil else { lastMemoryError = -111; return }
    lastMemoryError = size >= 0 && Blocks.resize(pointer: pointer, to: size) ? 0 : -108
}

/// Handle NewEmptyHandle(void): a handle with no block, for
/// ReallocateHandle to give one.
@c(_NewEmptyHandle)
public func NewEmptyHandle() -> UnsafeMutableRawPointer? {
    let handle = UnsafeMutablePointer<MasterPointer>.allocate(capacity: 1)
    handle.initialize(to: MasterPointer(block: nil, size: 0))
    Blocks.add(handle: UnsafeMutableRawPointer(handle))
    lastMemoryError = 0
    return UnsafeMutableRawPointer(handle)
}

/// void EmptyHandle(Handle): frees the handle's block and keeps the
/// handle, as purging does; memPurErr for a locked one.
@c(_EmptyHandle)
public func EmptyHandle(_ handle: UnsafeMutableRawPointer?) {
    guard let entry = master(handle) else { lastMemoryError = -109; return }
    guard entry.pointee.state & 0x80 == 0 else { lastMemoryError = -112; return }   // memPurErr
    free(entry.pointee.block)
    entry.pointee.block = nil
    entry.pointee.size = 0
    lastMemoryError = 0
}

/// void ReallocateHandle(Handle, Size): a new block of the size for the
/// handle, what it had freed, locked or not; its lock and purge flags are
/// cleared.
@c(_ReallocateHandle)
public func ReallocateHandle(_ handle: UnsafeMutableRawPointer?, _ size: Int) {
    guard let entry = master(handle) else { lastMemoryError = -109; return }
    guard size >= 0, let block = malloc(max(size, 1)) else { lastMemoryError = -108; return }
    free(entry.pointee.block)
    entry.pointee.block = block
    entry.pointee.size = size
    entry.pointee.state &= 0x20                                 // a resource's handle stays one
    lastMemoryError = 0
}

/// Handle RecoverHandle(Ptr): the handle whose block a pointer is.
@c(_RecoverHandle)
public func RecoverHandle(_ pointer: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    guard let pointer else { lastMemoryError = -109; return nil }
    let found = Blocks.handle { $0.assumingMemoryBound(to: MasterPointer.self).pointee.block == pointer }
    lastMemoryError = found == nil ? -111 : 0
    return found
}

@c(_HSetRBit) public func HSetRBit(_ handle: UnsafeMutableRawPointer?) { updateHandleState(handle) { $0 | 0x20 } }
@c(_HClrRBit) public func HClrRBit(_ handle: UnsafeMutableRawPointer?) { updateHandleState(handle) { $0 & ~0x20 } }

/// void MoveHHi(Handle): blocks don't move here.
@c(_MoveHHi)
public func MoveHHi(_ handle: UnsafeMutableRawPointer?) { lastMemoryError = master(handle) == nil ? -109 : 0 }

/// Boolean IsHandleValid(Handle): whether it is a handle there is, with a block.
@c(_IsHandleValid)
public func IsHandleValid(_ handle: UnsafeMutableRawPointer?) -> UInt8 {
    guard let handle, Blocks.has(handle: handle) else { return 0 }
    return master(handle)?.pointee.block == nil ? 0 : 1
}

@c(_IsPointerValid)
public func IsPointerValid(_ pointer: UnsafeMutableRawPointer?) -> UInt8 {
    pointer.flatMap { Blocks.size(ofPointer: $0) } == nil ? 0 : 1
}

@c(_IsHeapValid) public func IsHeapValid() -> UInt8 { 1 }
@c(_CheckAllHeaps) public func CheckAllHeaps() -> UInt8 { 1 }

// There is no heap to compact, purge or reserve from: malloc gives memory
// as it is used, so every question of how much there is has MaxBlock's
// answer, and nothing can be purged.

@c(_CompactMem) public func CompactMem(_ needed: Int) -> Int { lastMemoryError = 0; return MaxBlock() }
@c(_PurgeMem) public func PurgeMem(_ needed: Int) { lastMemoryError = 0 }
@c(_ReserveMem) public func ReserveMem(_ needed: Int) { lastMemoryError = 0 }
@c(_MoreMasters) public func MoreMasters() { lastMemoryError = 0 }

/// Size MaxMem(Size *grow): the heap can't grow, having no end.
@c(_MaxMem)
public func MaxMem(_ grow: UnsafeMutablePointer<Int>?) -> Int {
    grow?.pointee = 0
    lastMemoryError = 0
    return MaxBlock()
}

@c(_TempMaxMem)
public func TempMaxMem(_ grow: UnsafeMutablePointer<Int>?) -> Int {
    grow?.pointee = 0
    return MaxBlock()
}

@c(_TempFreeMem) public func TempFreeMem() -> Int { MaxBlock() }

/// void PurgeSpace(long *total, long *contig): what purging would leave
/// free, which is what is free now.
@c(_PurgeSpace)
public func PurgeSpace(_ total: UnsafeMutablePointer<Int>?, _ contiguous: UnsafeMutablePointer<Int>?) {
    total?.pointee = MaxBlock()
    contiguous?.pointee = MaxBlock()
    lastMemoryError = 0
}

@c(_PurgeSpaceTotal) public func PurgeSpaceTotal() -> Int { MaxBlock() }
@c(_PurgeSpaceContiguous) public func PurgeSpaceContiguous() -> Int { MaxBlock() }

/// long StackSpace(void): the room left on the stack, which a program
/// checks before deep recursion. Where the stack is in its limit isn't
/// known: half the limit, which a thread is unlikely to have used.
@c(_StackSpace)
public func StackSpace() -> Int {
    var limit = rlimit()
    guard getrlimit(Int32(RLIMIT_STACK.rawValue), &limit) == 0, limit.rlim_cur < rlim_t(Int32.max) else { return 4 << 20 }
    return Int(limit.rlim_cur / 2)
}

/// Ptr TopMem(void) and TempTopMem: the end of memory, the address space's.
@c(_TopMem) public func TopMem() -> UnsafeMutableRawPointer? { UnsafeMutableRawPointer(bitPattern: UInt(Int.max)) }
@c(_TempTopMem) public func TempTopMem() -> UnsafeMutableRawPointer? { TopMem() }

/// Handle GZSaveHnd(void): the handle a grow zone function must leave
/// alone; none, as no grow zone function is ever called.
@c(_GZSaveHnd) public func GZSaveHnd() -> UnsafeMutableRawPointer? { nil }

// Virtual memory's holding and paging calls: all memory stays where it is.

@c(_HoldMemory) public func HoldMemory(_ address: UnsafeMutableRawPointer?, _ count: UInt) -> Int16 { 0 }
@c(_UnholdMemory) public func UnholdMemory(_ address: UnsafeMutableRawPointer?, _ count: UInt) -> Int16 { 0 }
@c(_MakeMemoryResident) public func MakeMemoryResident(_ address: UnsafeMutableRawPointer?, _ count: UInt) -> Int16 { 0 }
@c(_MakeMemoryNonResident) public func MakeMemoryNonResident(_ address: UnsafeMutableRawPointer?, _ count: UInt) -> Int16 { 0 }
@c(_ReleaseMemoryData) public func ReleaseMemoryData(_ address: UnsafeMutableRawPointer?, _ count: UInt) -> Int16 { 0 }
@c(_FlushMemory) public func FlushMemory(_ address: UnsafeMutableRawPointer?, _ count: UInt) -> Int16 { 0 }

@c(_BlockMoveUncached)
public func BlockMoveUncached(_ source: UnsafeRawPointer?, _ destination: UnsafeMutableRawPointer?, _ count: Int) {
    if let source, let destination, count > 0 { memmove(destination, source, count) }
}

@c(_BlockMoveDataUncached)
public func BlockMoveDataUncached(_ source: UnsafeRawPointer?, _ destination: UnsafeMutableRawPointer?, _ count: Int) {
    BlockMoveUncached(source, destination, count)
}

@c(_BlockZeroUncached)
public func BlockZeroUncached(_ destination: UnsafeMutableRawPointer?, _ count: Int) {
    if let destination, count > 0 { memset(destination, 0, count) }
}

// The zones: there is one heap, which a program may ask for and set but
// can't look inside.

nonisolated(unsafe) private var applicationZone: UnsafeMutableRawPointer? = calloc(1, 64)
nonisolated(unsafe) private var systemZone: UnsafeMutableRawPointer? = calloc(1, 64)

@c(_LMGetApplZone) public func LMGetApplZone() -> UnsafeMutableRawPointer? { applicationZone }
@c(_LMSetApplZone) public func LMSetApplZone(_ zone: UnsafeMutableRawPointer?) { applicationZone = zone }
@c(_LMGetSysZone) public func LMGetSysZone() -> UnsafeMutableRawPointer? { systemZone }
@c(_LMSetSysZone) public func LMSetSysZone(_ zone: UnsafeMutableRawPointer?) { systemZone = zone }
@c(_LMGetMemErr) public func LMGetMemErr() -> Int16 { lastMemoryError }
@c(_LMSetMemErr) public func LMSetMemErr(_ error: Int16) { lastMemoryError = error }

// Procedure pointers are the procedures themselves.

@c(_NewPurgeUPP) public func NewPurgeUPP(_ procedure: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? { procedure }
@c(_DisposePurgeUPP) public func DisposePurgeUPP(_ procedure: UnsafeMutableRawPointer?) {}
@c(_NewUserFnUPP) public func NewUserFnUPP(_ procedure: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? { procedure }
@c(_DisposeUserFnUPP) public func DisposeUserFnUPP(_ procedure: UnsafeMutableRawPointer?) {}

@c(_InvokePurgeUPP)
public func InvokePurgeUPP(_ block: UnsafeMutableRawPointer?, _ procedure: UnsafeMutableRawPointer?) {
    guard let procedure else { return }
    unsafeBitCast(procedure, to: (@convention(c) (UnsafeMutableRawPointer?) -> Void).self)(block)
}

@c(_InvokeUserFnUPP)
public func InvokeUserFnUPP(_ parameter: UnsafeMutableRawPointer?, _ procedure: UnsafeMutableRawPointer?) {
    guard let procedure else { return }
    unsafeBitCast(procedure, to: (@convention(c) (UnsafeMutableRawPointer?) -> Void).self)(parameter)
}

@c(_InvokeGrowZoneUPP)
public func InvokeGrowZoneUPP(_ needed: Int, _ procedure: UnsafeMutableRawPointer?) -> Int {
    guard let procedure else { return 0 }
    return unsafeBitCast(procedure, to: (@convention(c) (Int) -> Int).self)(needed)
}

// MARK: - Code Fragment Manager

/// OSErr GetSharedLibrary(ConstStr63Param, CFragArchitecture,
/// CFragLoadOptions, CFragConnectionID *, Ptr *mainAddr, Str255 errName):
/// no code fragments are found here, cfragNoLibraryErr; programs fall back
/// to what they link.
@c(_GetSharedLibrary)
public func GetSharedLibrary(_ name: UnsafeRawPointer?, _ architecture: UInt32, _ options: UInt32,
                             _ connection: UnsafeMutablePointer<UnsafeMutableRawPointer?>?,
                             _ mainAddress: UnsafeMutablePointer<UnsafeMutableRawPointer?>?,
                             _ errorName: UnsafeMutablePointer<UInt8>?) -> Int16 {
    connection?.pointee = nil
    mainAddress?.pointee = nil
    errorName?.pointee = 0
    return -2804
}

/// OSErr FindSymbol(CFragConnectionID, ConstStr255Param, Ptr *,
/// CFragSymbolClass *): cfragNoSymbolErr, there being no fragments.
@c(_FindSymbol)
public func FindSymbol(_ connection: UnsafeMutableRawPointer?, _ name: UnsafeRawPointer?,
                       _ address: UnsafeMutablePointer<UnsafeMutableRawPointer?>?, _ symbolClass: UnsafeMutablePointer<UInt8>?) -> Int16 {
    address?.pointee = nil
    return -2802
}

// MARK: - Bits

/// BitTst, BitSet and BitClr number bits from the high bit of the first
/// byte, as 68K's did.
@c(_BitTst)
public func BitTst(_ bytes: UnsafeRawPointer?, _ bit: Int) -> UInt8 {
    guard let bytes else { return 0 }
    return bytes.load(fromByteOffset: bit >> 3, as: UInt8.self) & (0x80 >> UInt8(bit & 7)) != 0 ? 1 : 0
}

@c(_BitSet)
public func BitSet(_ bytes: UnsafeMutableRawPointer?, _ bit: Int) {
    guard let bytes else { return }
    let byte = bytes.load(fromByteOffset: bit >> 3, as: UInt8.self)
    bytes.storeBytes(of: byte | (0x80 >> UInt8(bit & 7)), toByteOffset: bit >> 3, as: UInt8.self)
}

@c(_BitClr)
public func BitClr(_ bytes: UnsafeMutableRawPointer?, _ bit: Int) {
    guard let bytes else { return }
    let byte = bytes.load(fromByteOffset: bit >> 3, as: UInt8.self)
    bytes.storeBytes(of: byte & ~(0x80 >> UInt8(bit & 7)), toByteOffset: bit >> 3, as: UInt8.self)
}

// MARK: - Launch Services

/// OSStatus LSCopyDisplayNameForURL(CFURLRef, CFStringRef *): the item's
/// name as Finder shows it, without an app's ".app".
@c(_LSCopyDisplayNameForURL)
public func LSCopyDisplayNameForURL(_ url: UnsafeMutableRawPointer?, _ name: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard let url, let name else { return -50 }
    name.pointee = nil
    guard let path = DisplayNameURL(url).path() else { return -43 }
    name.pointee = displayName(at: path)
    return 0
}

@c(_LSCopyDisplayNameForRef)
public func LSCopyDisplayNameForRef(_ ref: UnsafeRawPointer?, _ name: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard let ref, let name else { return -50 }
    name.pointee = nil
    guard let path = FileRefs.path(of: ref) else { return -43 }
    name.pointee = displayName(at: path)
    return 0
}

// Finder's ordinary flags store extension visibility in bit 4.
private let hideExtensionFlag: UInt16 = 0x0010
private let extensionVisibilityLock = Lock()

func hasHiddenExtension(at path: String) -> Bool {
    extensionVisibilityLock.withLock {
        ((try? catalogFileSystem.finderInfo(at: path))?.flags ?? 0) & hideExtensionFlag != 0
    }
}

@c(_LSSetExtensionHiddenForURL)
public func LSSetExtensionHiddenForURL(_ url: UnsafeMutableRawPointer?, _ hide: UInt8) -> Int32 {
    guard let url else { return -50 }
    let file = DisplayNameURL(url)
    guard file.isFileURL(), let path = file.path() else { return -50 }
    return setExtensionHidden(at: path, hide != 0)
}

@c(_LSSetExtensionHiddenForRef)
public func LSSetExtensionHiddenForRef(_ ref: UnsafeRawPointer?, _ hide: UInt8) -> Int32 {
    guard let path = FileRefs.path(of: ref) else { return -50 }
    return setExtensionHidden(at: path, hide != 0)
}

private func setExtensionHidden(at path: String, _ hide: Bool) -> Int32 {
    extensionVisibilityLock.withLock {
        do throws(MacError) {
            var info = try catalogFileSystem.finderInfo(at: path)
            let flags = hide ? info.flags | hideExtensionFlag : info.flags & ~hideExtensionFlag
            if flags != info.flags {
                info.flags = flags
                try catalogFileSystem.setFinderInfo(info, at: path)
            }
            return 0
        } catch {
            return error.code
        }
    }
}

private func displayName(at path: String) -> UnsafeMutableRawPointer? {
    var leaf = String(path.split(separator: "/").last ?? "/")
    if leaf.hasSuffix(".app") || hasHiddenExtension(at: path),
       let dot = leaf.lastIndex(of: "."), dot != leaf.startIndex {
        leaf.removeSubrange(dot...)
    }
    return NSObject.string(leaf).objCOwnedReturnValue()
}

/// OSStatus LSCopyItemAttribute(const FSRef *, LSRolesMask, CFStringRef
/// attribute, CFTypeRef *value): an item's content type (by its extension;
/// a folder's is public.folder), extension or display name, +1;
/// kLSAttributeNotAvailableErr for the others.
@c(_LSCopyItemAttribute)
public func LSCopyItemAttribute(_ ref: UnsafeRawPointer?, _ roles: UInt32, _ attribute: UnsafeMutableRawPointer?,
                                _ value: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard let path = FileRefs.path(of: ref), let attribute, let value else { return -50 }
    value.pointee = nil
    let leaf = String(path.split(separator: "/").last ?? "/")
    let dot = leaf.lastIndex(of: ".")
    let pathExtension = dot.map { String(leaf[leaf.index(after: $0)...]) } ?? ""
    let result: String
    switch String(objCArgument: attribute) {
    case "LSItemContentType":
        result = FileRefs.isDirectory(path) && pathExtension.isEmpty
            ? "public.folder" : Database.preferred(tag: pathExtension, tagClass: TagClass.filenameExtension, conformingTo: nil).identifier
    case "LSItemExtension":
        result = pathExtension
    case "LSItemDisplayName":
        result = leaf
    default:
        return -10662   // kLSAttributeNotAvailableErr
    }
    value.pointee = NSObject.string(result).objCOwnedReturnValue()
    return 0
}

// MARK: - Time Manager

/// AbsoluteTime UpTime(void): nanoseconds since boot, as an UnsignedWide
/// (on Intel, low word first: a UInt64), which AbsoluteToDuration turns to milliseconds
/// (positive) or, for under one, negative microseconds.
@c(_UpTime)
public func UpTime() -> UInt64 {
    var time = timespec()
    clock_gettime(CLOCK_MONOTONIC, &time)
    return UInt64(time.tv_sec) * 1_000_000_000 + UInt64(time.tv_nsec)
}

/// AbsoluteTime and Nanoseconds are both nanoseconds here.
@DarwinC("_AbsoluteToNanoseconds") public func AbsoluteToNanoseconds(_ time: UInt64) -> UInt64 { time }
@DarwinC("_NanosecondsToAbsolute") public func NanosecondsToAbsolute(_ time: UInt64) -> UInt64 { time }

/// AbsoluteTime AddAbsoluteToAbsolute(AbsoluteTime, AbsoluteTime) and
/// SubAbsoluteFromAbsolute(AbsoluteTime left, AbsoluteTime right).
@DarwinC("_AddAbsoluteToAbsolute")
public func AddAbsoluteToAbsolute(_ first: UInt64, _ second: UInt64) -> UInt64 { first &+ second }
@DarwinC("_SubAbsoluteFromAbsolute")
public func SubAbsoluteFromAbsolute(_ left: UInt64, _ right: UInt64) -> UInt64 { left &- right }

@DarwinC("_AbsoluteToDuration")
public func AbsoluteToDuration(_ time: UInt64) -> Int32 {
    if time >= 1_000_000 { return Int32(clamping: time / 1_000_000) }
    return -Int32(clamping: time / 1_000)
}
#endif

import CPerryCarbon
import Synchronization

// LowMem.h: the Mac's low-memory globals, which a program reads and sets with
// LMGet and LMSet calls. They are the program's own variables here, with the
// values a Mac starts with; the resource manager's ResLoad and ResErr are its own.

private struct Globals {
    var memTop: UnsafeMutableRawPointer? = nil
    var bufPtr: UnsafeMutableRawPointer? = nil
    var heapEnd: UnsafeMutableRawPointer? = nil
    var cPUFlag: UInt8 = 0
    var rndSeed: Int32 = 0
    var sEvtEnb: UInt8 = 0
    var bootDrive: Int16 = 0
    var sdVolume: UInt8 = 0
    var soundPtr: UnsafeMutableRawPointer? = nil
    var soundBase: UnsafeMutableRawPointer? = nil
    var soundLevel: UInt8 = 0
    var curPitch: Int16 = 0
    var scrDmpEnb: UInt8 = 0
    var bufTgFNum: Int32 = 0
    var bufTgFFlg: Int16 = 0
    var bufTgFBkNum: Int16 = 0
    var bufTgDate: Int32 = 0
    var minStack: Int32 = 0
    var defltStack: Int32 = 0
    var gZRootHnd: UnsafeMutableRawPointer? = nil
    var gZMoveHnd: UnsafeMutableRawPointer? = nil
    var toExtFS: UnsafeMutableRawPointer? = nil
    var jStash: UnsafeMutableRawPointer? = nil
    var curApRefNum: Int16 = 0
    var curStackBase: UnsafeMutableRawPointer? = nil
    var curPageOption: Int16 = 0
    var printErr: Int16 = 0
    var apFontID: Int16 = 3
    var oneOne: Int32 = 0x0001_0001
    var minusOne: Int32 = -1
    var sysMap: Int16 = 2
    var resLoad: UInt8 = 1
    var resErr: Int16 = 0
    var tmpResLoad: UInt8 = 0
    var intlSpec: UnsafeMutableRawPointer? = nil
    var sysFontFam: Int16 = 0
    var sysFontSize: Int16 = 12
    var toolScratch: UnsafeMutableRawPointer? = nil
    var highHeapMark: UnsafeMutableRawPointer? = nil
    var stackLowPoint: UnsafeMutableRawPointer? = nil
    var diskFormatingHFSDefaults: UnsafeMutableRawPointer? = nil
    var curApName = [UInt8](repeating: 0, count: 32)
    var sysResName = [UInt8](repeating: 0, count: 16)
    var finderName = [UInt8](repeating: 0, count: 16)
    var level2Vectors = [UnsafeMutableRawPointer?](repeating: nil, count: 8)
}

private let lock = Mutex(())
nonisolated(unsafe) private var storage = Globals(
    curApName: pascal("Application", size: 32), sysResName: pascal("System", size: 16), finderName: pascal("Finder", size: 16))

/// Reads or changes the globals, one caller at a time.
private func withGlobals<Result>(_ body: (inout Globals) -> Result) -> Result {
    lock.withLock { _ in body(&storage) }
}

private func pascal(_ text: String, size: Int) -> [UInt8] {
    var bytes = [UInt8](repeating: 0, count: size)
    let characters = Array(text.utf8.prefix(size - 1))
    bytes[0] = UInt8(characters.count)
    bytes.replaceSubrange(1 ..< 1 + characters.count, with: characters)
    return bytes
}

// MARK: - The scalars

@c(_LMGetMemTop) public func LMGetMemTop() -> UnsafeMutableRawPointer? { withGlobals { $0.memTop } }
@c(_LMSetMemTop) public func LMSetMemTop(_ value: UnsafeMutableRawPointer?) { withGlobals { $0.memTop = value } }

@c(_LMGetBufPtr) public func LMGetBufPtr() -> UnsafeMutableRawPointer? { withGlobals { $0.bufPtr } }
@c(_LMSetBufPtr) public func LMSetBufPtr(_ value: UnsafeMutableRawPointer?) { withGlobals { $0.bufPtr = value } }

@c(_LMGetHeapEnd) public func LMGetHeapEnd() -> UnsafeMutableRawPointer? { withGlobals { $0.heapEnd } }
@c(_LMSetHeapEnd) public func LMSetHeapEnd(_ value: UnsafeMutableRawPointer?) { withGlobals { $0.heapEnd = value } }

@c(_LMGetCPUFlag) public func LMGetCPUFlag() -> UInt8 { withGlobals { $0.cPUFlag } }
@c(_LMSetCPUFlag) public func LMSetCPUFlag(_ value: UInt8) { withGlobals { $0.cPUFlag = value } }

@c(_LMGetRndSeed) public func LMGetRndSeed() -> Int32 { withGlobals { $0.rndSeed } }
@c(_LMSetRndSeed) public func LMSetRndSeed(_ value: Int32) { withGlobals { $0.rndSeed = value } }

@c(_LMGetSEvtEnb) public func LMGetSEvtEnb() -> UInt8 { withGlobals { $0.sEvtEnb } }
@c(_LMSetSEvtEnb) public func LMSetSEvtEnb(_ value: UInt8) { withGlobals { $0.sEvtEnb = value } }

@c(_LMGetBootDrive) public func LMGetBootDrive() -> Int16 { withGlobals { $0.bootDrive } }
@c(_LMSetBootDrive) public func LMSetBootDrive(_ value: Int16) { withGlobals { $0.bootDrive = value } }

@c(_LMGetSdVolume) public func LMGetSdVolume() -> UInt8 { withGlobals { $0.sdVolume } }
@c(_LMSetSdVolume) public func LMSetSdVolume(_ value: UInt8) { withGlobals { $0.sdVolume = value } }

@c(_LMGetSoundPtr) public func LMGetSoundPtr() -> UnsafeMutableRawPointer? { withGlobals { $0.soundPtr } }
@c(_LMSetSoundPtr) public func LMSetSoundPtr(_ value: UnsafeMutableRawPointer?) { withGlobals { $0.soundPtr = value } }

@c(_LMGetSoundBase) public func LMGetSoundBase() -> UnsafeMutableRawPointer? { withGlobals { $0.soundBase } }
@c(_LMSetSoundBase) public func LMSetSoundBase(_ value: UnsafeMutableRawPointer?) { withGlobals { $0.soundBase = value } }

@c(_LMGetSoundLevel) public func LMGetSoundLevel() -> UInt8 { withGlobals { $0.soundLevel } }
@c(_LMSetSoundLevel) public func LMSetSoundLevel(_ value: UInt8) { withGlobals { $0.soundLevel = value } }

@c(_LMGetCurPitch) public func LMGetCurPitch() -> Int16 { withGlobals { $0.curPitch } }
@c(_LMSetCurPitch) public func LMSetCurPitch(_ value: Int16) { withGlobals { $0.curPitch = value } }

@c(_LMGetScrDmpEnb) public func LMGetScrDmpEnb() -> UInt8 { withGlobals { $0.scrDmpEnb } }
@c(_LMSetScrDmpEnb) public func LMSetScrDmpEnb(_ value: UInt8) { withGlobals { $0.scrDmpEnb = value } }

@c(_LMGetBufTgFNum) public func LMGetBufTgFNum() -> Int32 { withGlobals { $0.bufTgFNum } }
@c(_LMSetBufTgFNum) public func LMSetBufTgFNum(_ value: Int32) { withGlobals { $0.bufTgFNum = value } }

@c(_LMGetBufTgFFlg) public func LMGetBufTgFFlg() -> Int16 { withGlobals { $0.bufTgFFlg } }
@c(_LMSetBufTgFFlg) public func LMSetBufTgFFlg(_ value: Int16) { withGlobals { $0.bufTgFFlg = value } }

@c(_LMGetBufTgFBkNum) public func LMGetBufTgFBkNum() -> Int16 { withGlobals { $0.bufTgFBkNum } }
@c(_LMSetBufTgFBkNum) public func LMSetBufTgFBkNum(_ value: Int16) { withGlobals { $0.bufTgFBkNum = value } }

@c(_LMGetBufTgDate) public func LMGetBufTgDate() -> Int32 { withGlobals { $0.bufTgDate } }
@c(_LMSetBufTgDate) public func LMSetBufTgDate(_ value: Int32) { withGlobals { $0.bufTgDate = value } }

@c(_LMGetMinStack) public func LMGetMinStack() -> Int32 { withGlobals { $0.minStack } }
@c(_LMSetMinStack) public func LMSetMinStack(_ value: Int32) { withGlobals { $0.minStack = value } }

@c(_LMGetDefltStack) public func LMGetDefltStack() -> Int32 { withGlobals { $0.defltStack } }
@c(_LMSetDefltStack) public func LMSetDefltStack(_ value: Int32) { withGlobals { $0.defltStack = value } }

@c(_LMGetGZRootHnd) public func LMGetGZRootHnd() -> UnsafeMutableRawPointer? { withGlobals { $0.gZRootHnd } }
@c(_LMSetGZRootHnd) public func LMSetGZRootHnd(_ value: UnsafeMutableRawPointer?) { withGlobals { $0.gZRootHnd = value } }

@c(_LMGetGZMoveHnd) public func LMGetGZMoveHnd() -> UnsafeMutableRawPointer? { withGlobals { $0.gZMoveHnd } }
@c(_LMSetGZMoveHnd) public func LMSetGZMoveHnd(_ value: UnsafeMutableRawPointer?) { withGlobals { $0.gZMoveHnd = value } }

@c(_LMGetToExtFS) public func LMGetToExtFS() -> UnsafeMutableRawPointer? { withGlobals { $0.toExtFS } }
@c(_LMSetToExtFS) public func LMSetToExtFS(_ value: UnsafeMutableRawPointer?) { withGlobals { $0.toExtFS = value } }

@c(_LMGetJStash) public func LMGetJStash() -> UnsafeMutableRawPointer? { withGlobals { $0.jStash } }
@c(_LMSetJStash) public func LMSetJStash(_ value: UnsafeMutableRawPointer?) { withGlobals { $0.jStash = value } }

@c(_LMGetCurApRefNum) public func LMGetCurApRefNum() -> Int16 { withGlobals { $0.curApRefNum } }
@c(_LMSetCurApRefNum) public func LMSetCurApRefNum(_ value: Int16) { withGlobals { $0.curApRefNum = value } }

@c(_LMGetCurStackBase) public func LMGetCurStackBase() -> UnsafeMutableRawPointer? { withGlobals { $0.curStackBase } }
@c(_LMSetCurStackBase) public func LMSetCurStackBase(_ value: UnsafeMutableRawPointer?) { withGlobals { $0.curStackBase = value } }

@c(_LMGetCurPageOption) public func LMGetCurPageOption() -> Int16 { withGlobals { $0.curPageOption } }
@c(_LMSetCurPageOption) public func LMSetCurPageOption(_ value: Int16) { withGlobals { $0.curPageOption = value } }

@c(_LMGetPrintErr) public func LMGetPrintErr() -> Int16 { withGlobals { $0.printErr } }
@c(_LMSetPrintErr) public func LMSetPrintErr(_ value: Int16) { withGlobals { $0.printErr = value } }

@c(_LMGetApFontID) public func LMGetApFontID() -> Int16 { withGlobals { $0.apFontID } }
@c(_LMSetApFontID) public func LMSetApFontID(_ value: Int16) { withGlobals { $0.apFontID = value } }

@c(_LMGetOneOne) public func LMGetOneOne() -> Int32 { withGlobals { $0.oneOne } }
@c(_LMSetOneOne) public func LMSetOneOne(_ value: Int32) { withGlobals { $0.oneOne = value } }

@c(_LMGetMinusOne) public func LMGetMinusOne() -> Int32 { withGlobals { $0.minusOne } }
@c(_LMSetMinusOne) public func LMSetMinusOne(_ value: Int32) { withGlobals { $0.minusOne = value } }

@c(_LMGetSysMap) public func LMGetSysMap() -> Int16 { withGlobals { $0.sysMap } }
@c(_LMSetSysMap) public func LMSetSysMap(_ value: Int16) { withGlobals { $0.sysMap = value } }

@c(_LMGetResLoad) public func LMGetResLoad() -> UInt8 { withGlobals { $0.resLoad } }
@c(_LMSetResLoad) public func LMSetResLoad(_ value: UInt8) {
    withGlobals { $0.resLoad = value }
    SetResLoad(value)
}

@c(_LMGetResErr) public func LMGetResErr() -> Int16 { ResError() }
@c(_LMSetResErr) public func LMSetResErr(_ value: Int16) { withGlobals { $0.resErr = value } }

@c(_LMGetTmpResLoad) public func LMGetTmpResLoad() -> UInt8 { withGlobals { $0.tmpResLoad } }
@c(_LMSetTmpResLoad) public func LMSetTmpResLoad(_ value: UInt8) { withGlobals { $0.tmpResLoad = value } }

@c(_LMGetIntlSpec) public func LMGetIntlSpec() -> UnsafeMutableRawPointer? { withGlobals { $0.intlSpec } }
@c(_LMSetIntlSpec) public func LMSetIntlSpec(_ value: UnsafeMutableRawPointer?) { withGlobals { $0.intlSpec = value } }

@c(_LMGetSysFontFam) public func LMGetSysFontFam() -> Int16 { withGlobals { $0.sysFontFam } }
@c(_LMSetSysFontFam) public func LMSetSysFontFam(_ value: Int16) { withGlobals { $0.sysFontFam = value } }

@c(_LMGetSysFontSize) public func LMGetSysFontSize() -> Int16 { withGlobals { $0.sysFontSize } }
@c(_LMSetSysFontSize) public func LMSetSysFontSize(_ value: Int16) { withGlobals { $0.sysFontSize = value } }

@c(_LMGetToolScratch) public func LMGetToolScratch() -> UnsafeMutableRawPointer? { withGlobals { $0.toolScratch } }
@c(_LMSetToolScratch) public func LMSetToolScratch(_ value: UnsafeMutableRawPointer?) { withGlobals { $0.toolScratch = value } }

@c(_LMGetHighHeapMark) public func LMGetHighHeapMark() -> UnsafeMutableRawPointer? { withGlobals { $0.highHeapMark } }
@c(_LMSetHighHeapMark) public func LMSetHighHeapMark(_ value: UnsafeMutableRawPointer?) { withGlobals { $0.highHeapMark = value } }

@c(_LMGetStackLowPoint) public func LMGetStackLowPoint() -> UnsafeMutableRawPointer? { withGlobals { $0.stackLowPoint } }
@c(_LMSetStackLowPoint) public func LMSetStackLowPoint(_ value: UnsafeMutableRawPointer?) { withGlobals { $0.stackLowPoint = value } }

@c(_LMGetDiskFormatingHFSDefaults) public func LMGetDiskFormatingHFSDefaults() -> UnsafeMutableRawPointer? { withGlobals { $0.diskFormatingHFSDefaults } }
@c(_LMSetDiskFormatingHFSDefaults) public func LMSetDiskFormatingHFSDefaults(_ value: UnsafeMutableRawPointer?) { withGlobals { $0.diskFormatingHFSDefaults = value } }

// MARK: - Names and vectors

/// The Pascal string a name's copy lives in: it stays where it is until it is set again.
nonisolated(unsafe) private let nameStorage = UnsafeMutablePointer<UInt8>.allocate(capacity: 96)

private func name(_ keyPath: KeyPath<Globals, [UInt8]>, slot: Int) -> UnsafeMutablePointer<UInt8> {
    let destination = nameStorage + slot * 32
    withGlobals { destination.update(from: $0[keyPath: keyPath], count: $0[keyPath: keyPath].count) }
    return destination
}

/// The name given, at most `size - 1` characters.
private func copy(_ source: UnsafePointer<UInt8>?, size: Int) -> [UInt8] {
    guard let source else { return [UInt8](repeating: 0, count: size) }
    var bytes = [UInt8](repeating: 0, count: size)
    let count = min(Int(source.pointee), size - 1)
    bytes[0] = UInt8(count)
    for index in 0 ..< count { bytes[index + 1] = source[index + 1] }
    return bytes
}

@c(_LMGetCurApName) public func LMGetCurApName() -> UnsafeMutablePointer<UInt8> { name(\.curApName, slot: 0) }
@c(_LMSetCurApName) public func LMSetCurApName(_ value: UnsafePointer<UInt8>?) { withGlobals { $0.curApName = copy(value, size: 32) } }
@c(_LMGetSysResName) public func LMGetSysResName() -> UnsafeMutablePointer<UInt8> { name(\.sysResName, slot: 1) }
@c(_LMSetSysResName) public func LMSetSysResName(_ value: UnsafePointer<UInt8>?) { withGlobals { $0.sysResName = copy(value, size: 16) } }
@c(_LMGetFinderName) public func LMGetFinderName() -> UnsafeMutablePointer<UInt8> { name(\.finderName, slot: 2) }
@c(_LMSetFinderName) public func LMSetFinderName(_ value: UnsafePointer<UInt8>?) { withGlobals { $0.finderName = copy(value, size: 16) } }

/// The level 2 device table's vectors, by number from 0 to 7.
@c(_LMGetLvl2DT)
public func LMGetLvl2DT(_ vector: Int16) -> UnsafeMutableRawPointer? {
    guard (0 ..< 8).contains(Int(vector)) else { return nil }
    return withGlobals { $0.level2Vectors[Int(vector)] }
}

@c(_LMSetLvl2DT)
public func LMSetLvl2DT(_ value: UnsafeMutableRawPointer?, _ vector: Int16) {
    guard (0 ..< 8).contains(Int(vector)) else { return }
    withGlobals { $0.level2Vectors[Int(vector)] = value }
}

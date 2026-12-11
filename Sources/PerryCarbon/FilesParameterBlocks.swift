#if canImport(Glibc)
import Glibc
#endif
import CPerryCarbon
import GraphiteCore
import GraphiteFiles
import Synchronization

// What the File Manager's parameter-block calls have in common: a call made
// with a block names its item by a volume, a folder's ID and a name; its
// result is the function's and the block's ioResult; and its asynchronous
// form is the same call whose completion routine is called when it is done.
// Calls here are done before they return, in the calling thread: ioResult is
// ioInProgress (1) only while the call runs.

/// ioInProgress: the result of a call that isn't done.
let ioInProgress: Int16 = 1

/// The header every parameter block starts with.
private func header(of block: UnsafeMutableRawPointer) -> UnsafeMutablePointer<ParamHeader> {
    block.assumingMemoryBound(to: ParamHeader.self)
}

/// A call made with a parameter block: the block's result is the call's.
/// An asynchronous call sets ioInProgress first, and calls the block's
/// completion routine after its result is in. The call itself then returns
/// noErr, as a Mac's does for a call it has taken: PBHGetFInfoAsync of a
/// file that isn't there returns noErr on Mac OS 9.2.2, with fnfErr in
/// ioResult.
@discardableResult
func perform<Block>(_ block: UnsafeMutablePointer<Block>?, asynchronous: Bool, _ call: (UnsafeMutablePointer<Block>) -> Int16) -> Int16 {
    guard let block else { return MacError.parameter.osErr }
    let raw = UnsafeMutableRawPointer(block)
    if asynchronous {
        header(of: raw).pointee.ioResult = ioInProgress
        header(of: raw).pointee.qLink = nil
    }
    let result = call(block)
    header(of: raw).pointee.ioResult = result
    // An asynchronous call answers that it was taken; what came of it is
    // in ioResult.
    guard asynchronous else { return result }
    complete(raw)
    return 0
}

/// Calls a block's completion routine, if it has one, now that its result is
/// set.
func complete(_ block: UnsafeMutableRawPointer) {
    // The result, then the completion routine, which may look at it.
    atomicMemoryFence(ordering: .sequentiallyConsistent)
    guard let completion = header(of: block).pointee.ioCompletion else { return }
    InvokeIOCompletionUPP(block.assumingMemoryBound(to: IOParam.self), completion)
}

/// A block's own result, for a call that set it itself.
func result(of block: UnsafeMutableRawPointer) -> Int16 {
    header(of: block).pointee.ioResult
}

/// Makes a synchronous call's block call, asynchronous: its result is
/// whatever the synchronous call left in ioResult.
func asynchronously<Block>(_ block: UnsafeMutablePointer<Block>?, _ call: (UnsafeMutablePointer<Block>?) -> Int16) -> Int16 {
    perform(block, asynchronous: true) { call($0) }
}

// MARK: - Items

/// An item a call names: its spec, its path, and whether it is there.
struct NamedItem {
    var spec: FileSpec
    var path: String
    var exists: Bool
}

/// The item a name names in a volume's folder, as FSMakeFSSpec finds it:
/// dirNFErr for a folder that isn't there, nsvErr for no such volume.
func namedItem(volume: Int16, directory: Int32, name: UnsafePointer<UInt8>?) throws(MacError) -> NamedItem {
    let leaf = name.map { pascalString(at: UnsafeRawPointer($0)) } ?? PascalString()
    let (spec, exists) = try fileSystem.makeSpec(volume: volume, directory: directory, name: leaf)
    guard let path = fileSystem.path(of: spec) else { throw .directoryNotFound }
    return NamedItem(spec: spec, path: path, exists: exists)
}

/// The same for an item that must be there: fnfErr if it isn't.
func existingItem(volume: Int16, directory: Int32, name: UnsafePointer<UInt8>?) throws(MacError) -> NamedItem {
    let item = try namedItem(volume: volume, directory: directory, name: name)
    guard item.exists else { throw .fileNotFound }
    return item
}

/// The item a block names: its ioVRefNum, ioDirID and ioNamePtr.
func existingItem(_ header: ParamHeader, directory: Int32) throws(MacError) -> NamedItem {
    try existingItem(volume: header.ioVRefNum, directory: directory, name: header.ioNamePtr.map { UnsafePointer($0) })
}

func namedItem(_ header: ParamHeader, directory: Int32) throws(MacError) -> NamedItem {
    try namedItem(volume: header.ioVRefNum, directory: directory, name: header.ioNamePtr.map { UnsafePointer($0) })
}

/// The result of a throwing call that has no value to give back.
func resultCode(_ call: () throws(MacError) -> Void) -> Int16 {
    osErr(call)
}

/// What a file's information gives a catalog block's attributes byte:
/// bit 0 for locked, 1 and 2 for a resource and a data fork open (a file's
/// forks open here are looked for by path), 4 for a folder.
func attributes(of info: CatalogInfo, path: String) -> Int8 {
    var attributes: Int8 = 0
    if info.isLocked { attributes |= 0x01 }
    if info.isDirectory {
        attributes |= 0x10
    } else {
        let real = realPath(path)
        for (_, fork) in fileSystem.openForks where realPath(fork.path) == real {
            attributes |= fork.kind == .resource ? 0x04 : 0x08
        }
    }
    return attributes
}

/// A path as the file system names it, for comparing files that are open.
func realPath(_ path: String) -> String {
    guard let resolved = Glibc.realpath(path, nil) else { return path }
    defer { free(resolved) }
    return String(cString: resolved)
}

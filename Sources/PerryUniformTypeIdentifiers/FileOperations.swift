import Glibc
import PerryObjCInterop

#if !arch(arm)
@ObjCConstants
enum FileOperationKeys {
    static let kFSOperationBytesCompleteKey = "kFSOperationBytesCompleteKey"
    static let kFSOperationTotalBytesKey = "kFSOperationTotalBytesKey"
}

@ObjCWrapper("NSFileManager")
private class CopyFileManager: NSObject {
    @ObjCClassMethod("defaultManager") static func shared() -> CopyFileManager
    @ObjCMethod("copyItemAtPath:toPath:error:")
    func copy(_ source: String, _ destination: String, _ error: UnsafeRawPointer?) -> Bool
    @ObjCMethod("removeItemAtPath:error:")
    func remove(_ path: String, _ error: UnsafeRawPointer?) -> Bool
}

private struct FileOperationRunLoop: Sendable {
    typealias SourceAction = @convention(c) (UnsafeMutableRawPointer?) -> Void
    let create: @convention(c) (UnsafeRawPointer?, Int, UnsafeRawPointer?) -> UnsafeMutableRawPointer?
    let add: @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> Void
    let signal: SourceAction
    let invalidate: SourceAction
    let wake: SourceAction

    static let functions: Self? = {
        guard let lookup = providerSymbolLookup else { return nil }
        func resolve<T>(_ name: String, as type: T.Type) -> T? {
            let library = "/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation"
            return library.withCString { library in
                name.withCString { lookup(library, $0).map { unsafeBitCast($0, to: type) } }
            }
        }
        guard let create = resolve("_CFRunLoopSourceCreate", as: (@convention(c) (UnsafeRawPointer?, Int, UnsafeRawPointer?) -> UnsafeMutableRawPointer?).self),
              let add = resolve("_CFRunLoopAddSource", as: (@convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> Void).self),
              let signal = resolve("_CFRunLoopSourceSignal", as: SourceAction.self),
              let invalidate = resolve("_CFRunLoopSourceInvalidate", as: SourceAction.self),
              let wake = resolve("_CFRunLoopWakeUp", as: SourceAction.self) else { return nil }
        return Self(create: create, add: add, signal: signal, invalidate: invalidate, wake: wake)
    }()

    func makeSource(_ copy: PendingFileCopy) -> UnsafeMutableRawPointer? {
        let owner = Unmanaged.passUnretained(copy).toOpaque()
        let retain: @convention(c) (UnsafeRawPointer?) -> UnsafeRawPointer? = { info in
            guard let info else { return nil }
            _ = Unmanaged<PendingFileCopy>.fromOpaque(info).retain()
            return info
        }
        let release: @convention(c) (UnsafeRawPointer?) -> Void = { info in
            if let info { Unmanaged<PendingFileCopy>.fromOpaque(info).release() }
        }
        let perform: SourceAction = { info in
            guard let info else { return }
            let copy = Unmanaged<PendingFileCopy>.fromOpaque(info).takeUnretainedValue()
            copy.deliver()
        }
        // CFRunLoopSourceContext version 0.
        var words = [UInt](repeating: 0, count: 10)
        words[1] = UInt(bitPattern: owner)
        words[2] = unsafeBitCast(retain, to: UInt.self)
        words[3] = unsafeBitCast(release, to: UInt.self)
        words[9] = unsafeBitCast(perform, to: UInt.self)
        return words.withUnsafeBufferPointer { create(nil, 0, $0.baseAddress) }
    }
}

private final class FileOperationState {
    let lock = Lock()
    var schedule: (loop: NSObject, mode: NSObject)?
    var started = false
    var canceled = false
}

@ObjCClass("PerryFSFileOperation")
final class FileOperation: NSObject {
    fileprivate static let states = StateTable<FileOperationState>()

    @ObjCMethod("dealloc")
    func dealloc() {
        Self.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: Self.objCClass.pointer)
    }
}

public typealias FSPathFileOperationCallback = @convention(c) (
    UnsafeMutableRawPointer?, UnsafePointer<CChar>?, UInt32, Int32,
    UnsafeMutableRawPointer?, UnsafeMutableRawPointer?
) -> Void

private final class PendingFileCopy {
    let operation: NSObject
    let state: FileOperationState
    let loop: NSObject
    let api: FileOperationRunLoop
    let sourcePath: String
    let directory: String
    let name: String
    let callback: FSPathFileOperationCallback?
    let info: UnsafeRawPointer?
    let releaseInfo: (@convention(c) (UnsafeRawPointer?) -> Void)?
    var source: UnsafeMutableRawPointer?
    var result: (status: Int32, size: Int64)?

    init(operation: NSObject, state: FileOperationState, loop: NSObject, api: FileOperationRunLoop,
         sourcePath: String, directory: String, name: String, callback: FSPathFileOperationCallback?,
         context: UnsafeRawPointer?) {
        self.operation = operation
        self.state = state
        self.loop = loop
        self.api = api
        self.sourcePath = sourcePath
        self.directory = directory
        self.name = name
        self.callback = callback
        typealias Retain = @convention(c) (UnsafeRawPointer?) -> UnsafeRawPointer?
        let word = MemoryLayout<UnsafeRawPointer>.size
        let original = context?.load(fromByteOffset: word, as: UnsafeRawPointer?.self)
        if let retain = context?.load(fromByteOffset: 2 * word, as: Retain?.self) {
            info = retain(original)
        } else {
            info = original
        }
        releaseInfo = context?.load(fromByteOffset: 3 * word, as: (@convention(c) (UnsafeRawPointer?) -> Void)?.self)
    }

    deinit {
        if let releaseInfo { releaseInfo(info) }
    }

    var target: String { directory + "/" + name }

    func run() {
        let completed = ObjCRuntime.autoreleasepool { copy() }
        state.lock.withLock { result = completed }
        api.signal(source)
        api.wake(loop.objcObject)
    }

    private func copy() -> (Int32, Int64) {
        var attributes = stat()
        guard lstat(sourcePath, &attributes) == 0 else { return (Self.status(errno), 0) }
        let kind = attributes.st_mode & S_IFMT
        let size = kind == S_IFREG ? Int64(attributes.st_size) : 0
        if state.lock.withLock({ state.canceled }) { return (-128, size) }
        if kind == S_IFDIR, let source = Self.resolvedPath(sourcePath), let destination = Self.resolvedPath(directory),
           source == "/" || destination == source || destination.hasPrefix(source + "/") {
            return (-50, size)
        }
        var stagingPath = Array((directory + "/.perry-copy-XXXXXX").utf8CString)
        guard let staging = stagingPath.withUnsafeMutableBufferPointer({ buffer -> String? in
            guard let path = mkdtemp(buffer.baseAddress!) else { return nil }
            return String(cString: path)
        }) else { return (Self.status(errno), size) }

        let manager = CopyFileManager.shared()
        defer { _ = manager.remove(staging, nil) }
        let temporaryItem = staging + "/" + name
        guard manager.copy(sourcePath, temporaryItem, nil) else { return (-36, size) }

        // Keep the destination absent until the entire item is copied. The
        // exclusive rename also protects an item created during the copy.
        typealias RenameExclusive = @convention(c) (Int32, UnsafePointer<CChar>, Int32, UnsafePointer<CChar>, UInt32) -> Int32
        guard let symbol = dlsym(nil, "renameat2") else { return (-4, size) }
        let rename = unsafeBitCast(symbol, to: RenameExclusive.self)
        let status: Int32 = state.lock.withLock {
            guard !state.canceled else { return -128 }
            return temporaryItem.withCString { temporaryItem in
                target.withCString { target in
                    rename(AT_FDCWD, temporaryItem, AT_FDCWD, target, 1) == 0 ? 0 : Self.status(errno)
                }
            }
        }
        return (status, size)
    }

    private static func resolvedPath(_ path: String) -> String? {
        guard let resolved = realpath(path, nil) else { return nil }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    private static func status(_ error: Int32) -> Int32 {
        switch error {
        case ENOENT: -43
        case EEXIST, ENOTEMPTY: -48
        case EACCES, EPERM, EROFS: -54
        case ENOSPC: -34
        case ENOTDIR: -120
        default: -36
        }
    }

    func deliver() {
        guard let completed = state.lock.withLock({ () -> (status: Int32, size: Int64)? in
            defer { result = nil }
            return result
        }) else { return }
        api.invalidate(source)
        defer { ObjCRuntime.release(source) }
        let dictionary = NSMutableDictionary.of([
            (FileOperationKeys.kFSOperationBytesCompleteKey, MetadataNumber.make(completed.status == 0 ? completed.size : 0)),
            (FileOperationKeys.kFSOperationTotalBytesKey, MetadataNumber.make(completed.size)),
        ])
        let item = completed.status == 0 ? target : sourcePath
        item.withCString {
            callback?(operation.objcObject, $0, 3, completed.status, dictionary.objcObject,
                      UnsafeMutableRawPointer(mutating: info))
        }
    }
}

@c(_FSFileOperationCreate)
public func FSFileOperationCreate(_ allocator: UnsafeRawPointer?) -> UnsafeMutableRawPointer? {
    let object = FileOperation()
    FileOperation.states.set(object.objcObject, FileOperationState())
    return object.objCOwnedReturnValue()
}

@c(_FSFileOperationScheduleWithRunLoop)
public func FSFileOperationScheduleWithRunLoop(_ operation: UnsafeMutableRawPointer?,
                                                _ loop: UnsafeMutableRawPointer?,
                                                _ mode: UnsafeMutableRawPointer?) -> Int32 {
    guard let state = FileOperation.states[operation], let loop, let mode else { return -50 }
    return state.lock.withLock {
        guard !state.started else { return -50 }
        state.schedule = (NSObject(loop), NSObject(mode))
        return 0
    }
}

@c(_FSFileOperationCancel)
public func FSFileOperationCancel(_ operation: UnsafeMutableRawPointer?) -> Int32 {
    guard let state = FileOperation.states[operation] else { return -50 }
    state.lock.withLock { state.canceled = true }
    return 0
}

@c(_FSPathCopyObjectAsync)
public func FSPathCopyObjectAsync(_ operation: UnsafeMutableRawPointer?, _ source: UnsafePointer<CChar>?,
                                   _ destination: UnsafePointer<CChar>?, _ targetName: UnsafeMutableRawPointer?,
                                   _ options: UInt32, _ callback: FSPathFileOperationCallback?,
                                   _ interval: Double, _ context: UnsafeRawPointer?) -> Int32 {
    guard let operation, let state = FileOperation.states[operation], let source, let destination,
          (context?.load(as: Int.self) ?? 0) == 0 else { return -50 }
    guard options == 0, let api = FileOperationRunLoop.functions else { return -4 }
    let original = String(cString: source)
    let directory = String(cString: destination)
    let name = targetName.map { String(objCArgument: $0) }
        ?? String(original.split(separator: "/").last ?? "")
    guard original.hasPrefix("/"), directory.hasPrefix("/"), !name.isEmpty,
          name != ".", name != "..", !name.contains("/"), !name.contains("\0") else { return -50 }

    return state.lock.withLock {
        guard !state.started, !state.canceled, let schedule = state.schedule else { return -50 }
        let copy = PendingFileCopy(operation: NSObject(operation), state: state, loop: schedule.loop,
                                   api: api, sourcePath: original, directory: directory, name: name,
                                   callback: callback, context: context)
        guard let runLoopSource = api.makeSource(copy) else { return -108 }
        copy.source = runLoopSource
        api.add(schedule.loop.objcObject, runLoopSource, schedule.mode.objcObject)
        let owner = Unmanaged.passRetained(copy).toOpaque()
        var thread = pthread_t()
        let status = pthread_create(&thread, nil, { argument in
            guard let argument else { return nil }
            Unmanaged<PendingFileCopy>.fromOpaque(argument).takeRetainedValue().run()
            return nil
        }, owner)
        guard status == 0 else {
            Unmanaged<PendingFileCopy>.fromOpaque(owner).release()
            api.invalidate(runLoopSource)
            ObjCRuntime.release(runLoopSource)
            return -108
        }
        pthread_detach(thread)
        state.started = true
        return 0
    }
}
#endif

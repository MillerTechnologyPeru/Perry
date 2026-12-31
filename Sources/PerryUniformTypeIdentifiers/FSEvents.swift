import Glibc
import PerryObjCInterop

// Mac apps' alone: armv7 runs only iOS apps, so it has none of this.
#if !arch(arm)
// Live file events for run-loop and dispatch clients using the C string path format.
// Directory watches include descendants without following directory symlinks.
// History and device-relative paths are unsupported.
import Dispatch

private typealias Pointer = UnsafeMutableRawPointer
private typealias StreamCallback = @convention(c) (Pointer, Pointer?, Int, Pointer, UnsafePointer<UInt32>, UnsafePointer<UInt64>) -> Void
private typealias ReleaseInfo = @convention(c) (Pointer?) -> Void

private final class EventStream {
    let handle = Pointer.allocate(byteCount: 16, alignment: 16)
    let paths: [String]
    var exclusions: [String] = []
    var fileEvents = false
    var references = 1
    var started = false
    var invalidated = false
    var queue: NSObject?
    var loop: NSObject?
    var mode: NSObject?
    var watch: FileWatch?
    var callback: StreamCallback?
    var info: Pointer?
    var release: ReleaseInfo?
    var latest: UInt64 = 0

    init(paths: [String]) { self.paths = paths }

    deinit {
        release?(info)
        handle.deallocate()
    }

    func configure(_ function: UnsafeRawPointer, _ context: UnsafeRawPointer?) {
        callback = darwinCallable(unsafeBitCast(function, to: StreamCallback.self))
        guard let context else { return }
        // FSEventStreamContext contains a CFIndex followed by four pointers.
        let fields = context.assumingMemoryBound(to: Pointer?.self)
        info = fields[1]
        if let retain = fields[2] {
            typealias RetainInfo = @convention(c) (Pointer?) -> Pointer?
            info = darwinCallable(unsafeBitCast(retain, to: RetainInfo.self))(info)
        }
        if let function = fields[3] {
            release = darwinCallable(unsafeBitCast(function, to: ReleaseInfo.self))
        }
    }

    func update() {
        watch = nil
        guard started, !invalidated, callback != nil else { return }
        if let queue, let symbol = providerSymbolLookup?("/usr/lib/libSystem.B.dylib", "_dispatch_async_f") {
            watch = FileWatch(self, .queue(queue, unsafeBitCast(symbol, to: FileWatch.Async.self)))
        } else if let loop, let symbol = providerSymbolLookup?("/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation", "_perry_CFRunLoopPerformFunction") {
            watch = FileWatch(self, .loop(loop, unsafeBitCast(symbol, to: FileWatch.Perform.self)))
        }
    }
}

private final class FileWatch: @unchecked Sendable {
    typealias Invoke = @convention(c) (Pointer?) -> Void
    typealias Perform = @convention(c) (Pointer, Invoke, Pointer) -> UInt8
    typealias Async = @convention(c) (Pointer, Pointer, Invoke) -> Void
    enum Destination {
        case loop(NSObject, Perform)
        case queue(NSObject, Async)
    }
    let destination: Destination
    weak var stream: EventStream?
    let source: DispatchSourceRead
    private var roots: [Int32: String]
    private static let mask = IN_CREATE | IN_DELETE | IN_MODIFY | IN_ATTRIB | IN_MOVED_FROM | IN_MOVED_TO | IN_MOVE_SELF | IN_DELETE_SELF
    // Bound the per-stream share of the user's inotify watch quota.
    private static let directoryLimit = 4096

    // inotify reports MOVED_TO for both a new name and an atomic replacement.
    // Remember a bounded number of file names during the existing directory
    // scan. Untracked destinations retain the ordinary rename notification.
    private struct KnownFiles {
        // Swift String equality merges canonically equivalent Unicode spellings.
        // Keep the UTF-8 names distinct just as inotify does on the host.
        var kinds: [Int32: [[UInt8]: UInt32]] = [:]
        var count = 0

        mutating func add(_ name: String, in wd: Int32, kind: UInt32) {
            let key = Array(name.utf8)
            guard count < 65536 || kinds[wd]?[key] != nil else { return }
            if kinds[wd, default: [:]].updateValue(kind, forKey: key) == nil { count += 1 }
        }

        mutating func remove(_ name: String, in wd: Int32) {
            if kinds[wd]?.removeValue(forKey: Array(name.utf8)) != nil { count -= 1 }
        }

        mutating func forget(_ wd: Int32) {
            count -= kinds.removeValue(forKey: wd)?.count ?? 0
        }
    }

    private var files: KnownFiles?
    private let exclusions: [String]

    private static func excluded(_ path: String, by exclusions: [String]) -> Bool {
        exclusions.contains { $0 == "/" || path.utf8.elementsEqual($0.utf8) || path.utf8.starts(with: ($0 + "/").utf8) }
    }

    private static func addTree(_ path: String, fd: Int32, to roots: inout [Int32: String], files: inout KnownFiles?, excluding exclusions: [String], discovered: Batch? = nil) {
        var pending = [path]
        var needsScan = false
        func report(_ entry: String, kind: UInt32) {
            guard let discovered, !needsScan else { return }
            if discovered.changes.count < directoryLimit {
                discovered.changes.append((entry, kind | 0x100)) // ItemCreated
            } else {
                discovered.changes.append((path, 0x1)) // MustScanSubDirs
                needsScan = true
            }
        }
        while let directory = pending.popLast(), roots.count < Self.directoryLimit {
            let wd = inotify_add_watch(fd, directory, UInt32(Self.mask | IN_ONLYDIR | IN_DONT_FOLLOW))
            guard wd >= 0, roots[wd] == nil else { continue }
            roots[wd] = directory
            // The incoming event already names the root. Descendants can
            // predate their watches, including folders with no children.
            if directory != path { report(directory, kind: 0x20000) }
            guard let entries = opendir(directory) else { continue }
            defer { closedir(entries) }
            let prefix = directory.hasSuffix("/") ? directory : directory + "/"
            while roots.count + pending.count < Self.directoryLimit, let entry = readdir(entries) {
                let kind = entry.pointee.d_type
                let leaf = kind == DT_REG || kind == DT_LNK
                guard kind == DT_DIR || kind == DT_UNKNOWN || (leaf && files != nil) else { continue }
                let name = withUnsafePointer(to: &entry.pointee.d_name) {
                    $0.withMemoryRebound(to: CChar.self, capacity: 256) { String(cString: $0) }
                }
                if name != "." && name != ".." && !Self.excluded(prefix + name, by: exclusions) {
                    // Report a link itself, never register a watch on its target.
                    if leaf {
                        let itemKind: UInt32 = kind == DT_LNK ? 0x40000 : 0x10000
                        files?.add(name, in: wd, kind: itemKind)
                        report(prefix + name, kind: itemKind)
                    } else {
                        pending.append(prefix + name)
                    }
                }
            }
        }
    }

    private func removeTree(_ path: String, fd: Int32) {
        let prefix = path + "/"
        for (wd, directory) in roots where directory.utf8.elementsEqual(path.utf8) || directory.utf8.starts(with: prefix.utf8) {
            files?.forget(wd)
            roots[wd] = nil
            _ = inotify_rm_watch(fd, wd)
        }
    }
    let fileEvents: Bool

    private func inputSource(_ name: String) {
        guard case let .loop(loop, _) = destination else { return }
        guard let symbol = name.withCString({ providerSymbolLookup?("/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation", $0) }) else { return }
        unsafeBitCast(symbol, to: Invoke.self)(loop.objcObject)
    }

    init?(_ stream: EventStream, _ destination: Destination) {
        let fd = inotify_init1(Int32(IN_NONBLOCK | IN_CLOEXEC))
        guard fd >= 0 else { return nil }
        var roots = [Int32: String]()
        var files = stream.fileEvents ? KnownFiles() : nil
        exclusions = stream.exclusions
        for path in stream.paths where path.hasPrefix("/") && !Self.excluded(path, by: exclusions) {
            Self.addTree(path, fd: fd, to: &roots, files: &files, excluding: exclusions)
            // An explicitly requested root can also be a regular file.
            let wd = inotify_add_watch(fd, path, UInt32(Self.mask))
            if wd >= 0 { roots[wd] = path }
        }
        guard !roots.isEmpty else { close(fd); return nil }
        self.files = files
        self.roots = roots
        self.fileEvents = stream.fileEvents
        self.stream = stream
        self.destination = destination
        source = DispatchSource.makeReadSource(fileDescriptor: fd)
        inputSource("_perry_CFRunLoopAddInputSource")
        source.setEventHandler { [weak self] in self?.readChanges(fd) }
        source.setCancelHandler { close(fd) }
        source.activate()
    }

    deinit {
        source.cancel()
        inputSource("_perry_CFRunLoopRemoveInputSource")
    }

    private final class Batch {
        weak var watch: FileWatch?
        var changes: [(String, UInt32)] = []
        init(_ watch: FileWatch) { self.watch = watch }
    }

    private func readChanges(_ fd: Int32) {
        let batch = Batch(self)
        let buffer = Pointer.allocate(byteCount: 16384, alignment: MemoryLayout<inotify_event>.alignment)
        defer { buffer.deallocate() }
        let size = read(fd, buffer, 16384)
        let header = MemoryLayout<inotify_event>.size
        var offset = 0
        while offset + header <= size {
            let event = buffer.load(fromByteOffset: offset, as: inotify_event.self)
            let mask = Int32(bitPattern: event.mask)
            offset += header
            let name = buffer.advanced(by: offset).assumingMemoryBound(to: CChar.self)
            offset += Int(event.len)
            guard offset <= size else { break }
            if mask & IN_Q_OVERFLOW != 0 {
                files = nil
                for root in stream?.paths ?? [] { batch.changes.append((root, 0x5)) } // MustScanSubDirs | KernelDropped
                continue
            }
            if mask & IN_IGNORED != 0 {
                files?.forget(event.wd)
                roots[event.wd] = nil
                continue
            }
            guard var path = roots[event.wd] else { continue }
            let child = event.len > 0 ? (path.hasSuffix("/") ? "" : "/") + String(cString: name) : ""
            // Filter before coalescing a file event into its parent directory.
            let fullPath = path + child
            if Self.excluded(fullPath, by: exclusions) { continue }
            let isDirectory = mask & IN_ISDIR != 0 && !child.isEmpty
            if isDirectory, mask & (IN_MOVED_FROM | IN_DELETE) != 0 {
                removeTree(fullPath, fd: fd)
            }
            // A parent scan may have installed this watch and reported
            // the child while its own create notification was queued.
            if fileEvents, isDirectory, mask & IN_CREATE != 0,
               roots.values.contains(where: { $0.utf8.elementsEqual(fullPath.utf8) }) { continue }
            // Queue the parent before any children discovered during registration.
            defer {
                if isDirectory, mask & (IN_MOVED_TO | IN_CREATE) != 0 {
                    Self.addTree(fullPath, fd: fd, to: &roots, files: &files, excluding: exclusions,
                                 discovered: fileEvents ? batch : nil)
                }
            }
            // Without FileEvents the client rescans the watched directory.
            if !fileEvents {
                if !path.hasSuffix("/") { path += "/" }
                batch.changes.append((path, 0))
                continue
            }
            var flags: UInt32 = mask & IN_ISDIR != 0 ? 0x20000 : 0x10000
            var replaced = false
            if mask & IN_ISDIR == 0 && event.len > 0 {
                let filename = String(cString: name)
                // Removed names can no longer be inspected. Keep the type from
                // the scan or last arrival, including for the old side of a rename.
                let previous = files?.kinds[event.wd]?[Array(filename.utf8)]
                flags = previous ?? flags
                if mask & (IN_DELETE | IN_MOVED_FROM) != 0 {
                    files?.remove(filename, in: event.wd)
                } else if mask & (IN_CREATE | IN_MOVED_TO) != 0 {
                    let known = previous != nil
                    // A create queued during the scan may already be reported.
                    if known && mask & IN_CREATE != 0 { continue }
                    replaced = known && mask & IN_MOVED_TO != 0
                    var status = stat()
                    flags = lstat(fullPath, &status) == 0 && status.st_mode & S_IFMT == S_IFLNK ? 0x40000 : 0x10000
                    files?.add(filename, in: event.wd, kind: flags)
                }
            }
            if mask & IN_CREATE != 0 { flags |= 0x100 }
            if mask & (IN_DELETE | IN_DELETE_SELF) != 0 { flags |= 0x200 }
            if mask & IN_ATTRIB != 0 { flags |= 0x400 }
            if mask & (IN_MOVE_SELF | IN_MOVED_FROM | IN_MOVED_TO) != 0 { flags |= 0x800 }
            if replaced || mask & IN_MODIFY != 0 { flags |= 0x1000 }
            batch.changes.append((fullPath, flags))
        }
        guard !batch.changes.isEmpty else { return }
        let retained = Unmanaged.passRetained(batch)
        let invoke: Invoke = { context in
            guard let context else { return }
            let batch = Unmanaged<Batch>.fromOpaque(context).takeRetainedValue()
            batch.watch?.deliver(batch)
        }
        switch destination {
        case let .loop(loop, perform):
            if perform(loop.objcObject, invoke, retained.toOpaque()) == 0 { retained.release() }
        case let .queue(queue, submit):
            submit(queue.objcObject, retained.toOpaque(), invoke)
        }
    }

    private func deliver(_ batch: Batch) {
        guard let stream, let callback = stream.callback else { return }
        for (path, flags) in batch.changes {
            // The preceding callback may have stopped or released this stream.
            guard let id = withStreams({ states -> UInt64? in
                guard states[stream.handle]?.watch === self else { return nil }
                currentID &+= 1
                stream.latest = currentID
                return currentID
            }) else { break }
            path.withCString { string in
                var name = string, bits = flags, number = id
                withUnsafeMutablePointer(to: &name) {
                    callback(stream.handle, stream.info, 1, Pointer($0), &bits, &number)
                }
            }
        }
    }
}

nonisolated(unsafe) private var currentID: UInt64 = 0
nonisolated(unsafe) private var streams: [UnsafeMutableRawPointer: EventStream] = [:]
nonisolated(unsafe) private let streamsLock: UnsafeMutablePointer<pthread_mutex_t> = {
    let lock = UnsafeMutablePointer<pthread_mutex_t>.allocate(capacity: 1)
    pthread_mutex_init(lock, nil)
    return lock
}()

private func withStreams<T>(_ body: (inout [UnsafeMutableRawPointer: EventStream]) -> T) -> T {
    pthread_mutex_lock(streamsLock)
    defer { pthread_mutex_unlock(streamsLock) }
    return body(&streams)
}

/// The strings of a CFArray of paths.
private func pathStrings(_ array: UnsafeMutableRawPointer?) -> [String] {
    guard let array else { return [] }
    return NSObject(objcObject: array, ownership: .retain).unsafeCast(to: NSArray.self).elements.map(\.stringValue)
}

private func makeStream(_ paths: Pointer?, callback: UnsafeRawPointer? = nil,
                        context: UnsafeRawPointer? = nil, flags: UInt32 = 0) -> Pointer {
    let stream = EventStream(paths: pathStrings(paths))
    stream.fileEvents = flags & 0x10 != 0
    // CFTypes and ExtendedData have different callback payloads.
    if let callback, flags & 0x41 == 0 { stream.configure(callback, context) }
    withStreams { $0[stream.handle] = stream }
    return stream.handle
}

/// FSEventStreamRef FSEventStreamCreate(CFAllocatorRef, FSEventStreamCallback,
/// FSEventStreamContext *, CFArrayRef pathsToWatch, FSEventStreamEventId
/// sinceWhen, CFTimeInterval latency, FSEventStreamCreateFlags).
@DarwinC("_FSEventStreamCreate")
public func FSEventStreamCreate(_ allocator: UnsafeRawPointer?, _ callback: UnsafeRawPointer?, _ context: UnsafeRawPointer?,
                                _ paths: UnsafeMutableRawPointer?, _ since: UInt64, _ latency: Double, _ flags: UInt32)
    -> UnsafeMutableRawPointer? {
    makeStream(paths, callback: callback, context: context, flags: flags)
}

/// The same, for paths relative to a device's root.
@DarwinC("_FSEventStreamCreateRelativeToDevice")
public func FSEventStreamCreateRelativeToDevice(_ allocator: UnsafeRawPointer?, _ callback: UnsafeRawPointer?,
                                                _ context: UnsafeRawPointer?, _ device: Int32,
                                                _ paths: UnsafeMutableRawPointer?, _ since: UInt64, _ latency: Double,
                                                _ flags: UInt32) -> UnsafeMutableRawPointer? {
    makeStream(paths)
}

/// The paths the stream watches, as a new CFArray.
@c(_FSEventStreamCopyPathsBeingWatched)
public func FSEventStreamCopyPathsBeingWatched(_ stream: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    let paths = stream.flatMap { handle in withStreams { $0[handle]?.paths } } ?? []
    return ObjCRuntime.retain(NSMutableArray.of(paths.map(NSObject.string)).objcObject)
}

@c(_FSEventStreamRetain)
public func FSEventStreamRetain(_ stream: UnsafeMutableRawPointer?) {
    guard let stream else { return }
    withStreams { $0[stream]?.references += 1 }
}

@c(_FSEventStreamRelease)
public func FSEventStreamRelease(_ stream: UnsafeMutableRawPointer?) {
    guard let stream else { return }
    // Release user context outside the registry lock.
    let removed = withStreams { states -> EventStream? in
        guard let state = states[stream] else { return nil }
        state.references -= 1
        return state.references == 0 ? states.removeValue(forKey: stream) : nil
    }
    withExtendedLifetime(removed) {}
}

@c(_FSEventStreamScheduleWithRunLoop)
public func FSEventStreamScheduleWithRunLoop(_ stream: UnsafeMutableRawPointer?, _ runLoop: UnsafeRawPointer?, _ mode: UnsafeRawPointer?) {
    guard let stream, let runLoop, let mode else { return }
    withStreams { states in
        guard let state = states[stream] else { return }
        guard !state.invalidated, state.callback != nil else { return }
        state.queue = nil
        state.loop = NSObject(UnsafeMutableRawPointer(mutating: runLoop))
        state.mode = NSObject(UnsafeMutableRawPointer(mutating: mode))
        state.update()
    }
}

@c(_FSEventStreamUnscheduleFromRunLoop)
public func FSEventStreamUnscheduleFromRunLoop(_ stream: UnsafeMutableRawPointer?, _ runLoop: UnsafeRawPointer?, _ mode: UnsafeRawPointer?) {
    guard let stream, let runLoop, let mode else { return }
    withStreams { states in
        guard let state = states[stream] else { return }
        guard state.loop?.objcObject == Pointer(mutating: runLoop), state.mode?.objcObject == Pointer(mutating: mode) else { return }
        state.loop = nil
        state.mode = nil
        state.update()
    }
}

@c(_FSEventStreamSetDispatchQueue)
public func FSEventStreamSetDispatchQueue(_ stream: UnsafeMutableRawPointer?, _ queue: UnsafeRawPointer?) {
    guard let stream else { return }
    withStreams { states in
        guard let state = states[stream], !state.invalidated, state.callback != nil else { return }
        if let queue {
            state.loop = nil
            state.mode = nil
            state.queue = NSObject(objcObject: Pointer(mutating: queue), ownership: .retain)
        } else {
            guard state.queue != nil else { return }
            state.queue = nil
        }
        state.update()
    }
}

@c(_FSEventStreamSetExclusionPaths)
public func FSEventStreamSetExclusionPaths(_ stream: UnsafeMutableRawPointer?, _ paths: UnsafeMutableRawPointer?) -> Bool {
    guard let stream else { return false }
    let exclusions = pathStrings(paths)
    // Match the one-to-eight path limit in the Darwin FSEvents framework.
    guard (1...8).contains(exclusions.count) else { return false }
    let trimmed = exclusions.map { path in
        var name = path
        while name.count > 1 && name.hasSuffix("/") { name.removeLast() }
        return name
    }
    return withStreams { states in
        guard let state = states[stream], !state.invalidated else { return false }
        if state.exclusions != trimmed {
            state.exclusions = trimmed
            state.update()
        }
        return true
    }
}

@c(_FSEventStreamStart)
public func FSEventStreamStart(_ stream: UnsafeMutableRawPointer?) -> Bool {
    guard let stream else { return false }
    return withStreams { streams -> Bool in
        guard let state = streams[stream] else { return false }
        guard !state.invalidated else { return false }
        if state.started { return true }
        state.started = true
        state.update()
        return true
    }
}

@c(_FSEventStreamStop)
public func FSEventStreamStop(_ stream: UnsafeMutableRawPointer?) {
    guard let stream else { return }
    withStreams {
        $0[stream]?.started = false
        $0[stream]?.watch = nil
    }
}

@c(_FSEventStreamInvalidate)
public func FSEventStreamInvalidate(_ stream: UnsafeMutableRawPointer?) {
    guard let stream else { return }
    withStreams {
        guard let state = $0[stream] else { return }
        state.invalidated = true
        state.queue = nil
        state.watch = nil
        state.loop = nil
        state.mode = nil
    }
}

// Synchronous flushing and history replay are unsupported.
@c(_FSEventStreamFlushAsync)
public func FSEventStreamFlushAsync(_ stream: UnsafeMutableRawPointer?) -> UInt64 { 0 }

@c(_FSEventStreamFlushSync)
public func FSEventStreamFlushSync(_ stream: UnsafeMutableRawPointer?) {}

@c(_FSEventStreamGetLatestEventId)
public func FSEventStreamGetLatestEventId(_ stream: UnsafeMutableRawPointer?) -> UInt64 {
    guard let stream else { return 0 }
    return withStreams { $0[stream]?.latest ?? 0 }
}

@c(_FSEventsGetCurrentEventId)
public func FSEventsGetCurrentEventId() -> UInt64 { withStreams { _ in currentID } }

@c(_FSEventStreamShow)
public func FSEventStreamShow(_ stream: UnsafeMutableRawPointer?) {}
#endif

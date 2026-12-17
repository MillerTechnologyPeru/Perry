import Glibc

#if !arch(arm)
/// CarbonCore's named seeds share a value across processes of the same user.
/// Locking covers the check and the write as one operation.
private final class CoreServicesSeed: @unchecked Sendable {
    static let handles = StateTable<CoreServicesSeed>()
    static let handleLock = Lock()
    nonisolated(unsafe) private static var nextHandle: UInt = 1

    private let descriptor: Int32
    private let lock = Lock()

    init(_ descriptor: Int32) { self.descriptor = descriptor }
    deinit { close(descriptor) }

    func access(_ operation: Int32, _ body: (UInt32) -> Int32) -> Int32 {
        lock.withLock {
            while flock(descriptor, operation) != 0 {
                if errno != EINTR { return -50 }
            }
            defer { _ = flock(descriptor, LOCK_UN) }
            var value: UInt32 = 0
            let size = MemoryLayout<UInt32>.size
            var count: Int
            repeat { count = pread(descriptor, &value, size, 0) } while count < 0 && errno == EINTR
            guard count == 0 || count == size else { return -50 }
            return body(UInt32(littleEndian: value))
        }
    }

    func write(expected: UInt32, newValue: UInt32) -> Int32 {
        access(LOCK_EX) { current in
            guard current == expected else { return -50 }
            var value = newValue.littleEndian
            let size = MemoryLayout<UInt32>.size
            var count: Int
            repeat { count = pwrite(descriptor, &value, size, 0) } while count < 0 && errno == EINTR
            return count == size ? 0 : -50
        }
    }

    static func register(_ seed: CoreServicesSeed) -> UnsafeMutableRawPointer {
        handleLock.withLock {
            let handle = UnsafeMutableRawPointer(bitPattern: nextHandle)!
            nextHandle += 1
            handles.set(handle, seed)
            return handle
        }
    }

    private static func directory(at parent: Int32, name: String) -> Int32? {
        guard mkdirat(parent, name, 0o700) == 0 || errno == EEXIST else { return nil }
        let descriptor = openat(parent, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard descriptor >= 0 else { return nil }
        var info = stat()
        guard fstat(descriptor, &info) == 0, info.st_uid == getuid(), info.st_mode & 0o077 == 0 else {
            close(descriptor)
            return nil
        }
        return descriptor
    }

    static func openNamed(_ name: UnsafePointer<CChar>) -> CoreServicesSeed? {
        let length = strnlen(name, 1024)
        // Darwin forms a notification name in a 1024-byte buffer.
        let prefix = "user.uid.\(getuid()).carboncore.csSeed-"
        guard length + prefix.utf8.count < 1024 else { return nil }
        let runtime = getenv("XDG_RUNTIME_DIR").map { String(cString: $0) } ?? ""
        let base = runtime.isEmpty ? "/tmp" : runtime
        guard var parent = directory(at: AT_FDCWD, name: "\(base)/perry-seeds-\(getuid())") else { return nil }
        defer { close(parent) }

        // Encode the raw name without allowing it to create path components.
        // Split long names across directories to stay within NAME_MAX.
        let digits = Array("0123456789abcdef".utf8)
        let bytes = UnsafeRawBufferPointer(start: name, count: length)
        let encoded = bytes.flatMap { [digits[Int($0 >> 4)], digits[Int($0 & 15)]] }
        for start in stride(from: 0, to: encoded.count, by: 200) {
            let component = String(decoding: encoded[start..<min(start + 200, encoded.count)], as: UTF8.self)
            guard let child = directory(at: parent, name: component) else { return nil }
            close(parent)
            parent = child
        }

        let descriptor = openat(parent, "value", O_RDWR | O_CREAT | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK, 0o600)
        guard descriptor >= 0 else { return nil }
        var info = stat()
        guard fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              info.st_uid == getuid(), info.st_mode & 0o077 == 0 else {
            close(descriptor)
            return nil
        }
        return CoreServicesSeed(descriptor)
    }
}

@c(__CSCreateSeed)
public func CSCreateSeed(_ name: UnsafePointer<CChar>?, _ options: UInt32,
                         _ result: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard let name, let result, let seed = CoreServicesSeed.openNamed(name) else { return -37 }
    result.pointee = CoreServicesSeed.register(seed)
    return 0
}

@c(__CSReadSeed)
public func CSReadSeed(_ handle: UnsafeMutableRawPointer?, _ value: UnsafeMutablePointer<UInt32>?) -> Int32 {
    guard let value, let seed = CoreServicesSeed.handles[handle] else { return -50 }
    return seed.access(LOCK_SH) {
        value.pointee = $0
        return 0
    }
}

@c(__CSWriteSeed)
public func CSWriteSeed(_ handle: UnsafeMutableRawPointer?, _ expected: UInt32, _ value: UInt32) -> Int32 {
    guard let seed = CoreServicesSeed.handles[handle] else { return -50 }
    return seed.write(expected: expected, newValue: value)
}

@c(__CSDestroySeed)
public func CSDestroySeed(_ handle: UnsafeMutableRawPointer?) -> Int32 {
    CoreServicesSeed.handleLock.withLock {
        guard let handle, CoreServicesSeed.handles[handle] != nil else { return -50 }
        CoreServicesSeed.handles.remove(handle)
        return 0
    }
}
#endif

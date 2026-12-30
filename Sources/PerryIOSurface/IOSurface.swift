import Glibc
import PerryObjCInterop

// IOSurface: a surface is memory laid out for an image, as macOS lays it out:
// rows of bytes per row (the width's elements, rounded up to 128 bytes,
// unless given), in an allocation of whole pages (unless given). The pages
// are the program's, as libSystem's vm_page_size gives them (16 KB for arm64,
// 4 KB for Intel), and the memory is aligned to them and to the host's,
// whichever is larger. A planar surface's planes each start on a page of
// their own, unless their offsets are given. Width and height
// are required; an element is a byte unless said otherwise. Locking for
// writing changes the surface's seed, which readers compare; values set on
// a surface are kept with it, apart from the properties it was made with.

public typealias Ref = UnsafeMutableRawPointer

let surfaceTypeID: UInt = 0x11a
private let rowAlignment = 128

/// The program's page size, which surfaces are laid out in: libSystem's
/// vm_page_size, else the architecture's.
enum Pages {
    #if arch(arm64)
    nonisolated(unsafe) static var size = 16384
    #else
    nonisolated(unsafe) static var size = 4096
    #endif

    /// The alignment the memory is allocated with: the program's pages and
    /// the host's, which may be larger (64 KB on some arm64 kernels).
    static var alignment: Int { max(size, Int(sysconf(Int32(_SC_PAGESIZE)))) }
}
/// kIOReturnSuccess and kIOReturnBadArgument.
private let success: Int32 = 0
private let badArgument = Int32(bitPattern: 0xE000_02C2)

@ObjCConstants
enum IOSurfaceKeys {
    // Swift clients such as Telegram import these names for the same dictionary keys.
    static let IOSurfacePropertyKeyBytesPerElement = "IOSurfaceBytesPerElement"
    static let IOSurfacePropertyKeyBytesPerRow = "IOSurfaceBytesPerRow"
    static let IOSurfacePropertyKeyHeight = "IOSurfaceHeight"
    static let IOSurfacePropertyKeyPixelFormat = "IOSurfacePixelFormat"
    static let IOSurfacePropertyKeyWidth = "IOSurfaceWidth"

    static let kIOSurfaceAllocSize = "IOSurfaceAllocSize"
    static let kIOSurfaceBytesPerElement = "IOSurfaceBytesPerElement"
    static let kIOSurfaceBytesPerRow = "IOSurfaceBytesPerRow"
    static let kIOSurfaceHeight = "IOSurfaceHeight"
    static let kIOSurfacePixelFormat = "IOSurfacePixelFormat"
    static let kIOSurfacePlaneBytesPerElement = "IOSurfacePlaneBytesPerElement"
    static let kIOSurfacePlaneBytesPerRow = "IOSurfacePlaneBytesPerRow"
    static let kIOSurfacePlaneHeight = "IOSurfacePlaneHeight"
    static let kIOSurfacePlaneInfo = "IOSurfacePlaneInfo"
    static let kIOSurfacePlaneOffset = "IOSurfacePlaneOffset"
    static let kIOSurfacePlaneSize = "IOSurfacePlaneSize"
    static let kIOSurfacePlaneWidth = "IOSurfacePlaneWidth"
    static let kIOSurfaceWidth = "IOSurfaceWidth"
}

// MARK: Foundation, as the surfaces read their properties

@ObjCWrapper("NSDictionary")
class NSDictionary: NSObject {
    @ObjCMethod("objectForKey:") func object(forKey key: String) -> NSObject?
}

@ObjCWrapper("NSArray")
class NSArray: NSObject {
    @ObjCMethod("count") func count() -> UInt
    @ObjCMethod("objectAtIndex:") func object(at index: UInt) -> NSObject
}

@ObjCWrapper("NSNumber")
class NSNumber: NSObject {
    @ObjCMethod("longLongValue") func longLongValue() -> Int64
}

extension NSObject {
    @ObjCMethod("new") func newInstance() -> NSObject
    @ObjCMethod("respondsToSelector:") func responds(to selector: UnsafeRawPointer?) -> Bool
}

/// A property's whole number, or nil for none or not a number.
private func number(_ dictionary: NSDictionary, _ key: String) -> Int? {
    guard let value = dictionary.object(forKey: key), value.responds(to: ObjCRuntime.selector("longLongValue")) else { return nil }
    return Int(truncatingIfNeeded: value.as(NSNumber.self)?.longLongValue() ?? 0)
}

private func round(_ value: Int, to multiple: Int) -> Int { (value + multiple - 1) / multiple * multiple }

// MARK: Surfaces

final class Lock: @unchecked Sendable {
    private var mutex = pthread_mutex_t()
    init() { pthread_mutex_init(&mutex, nil) }
    deinit { pthread_mutex_destroy(&mutex) }
    func withLock<Result>(_ body: () throws -> Result) rethrows -> Result {
        pthread_mutex_lock(&mutex)
        defer { pthread_mutex_unlock(&mutex) }
        return try body()
    }
}

struct Plane {
    var width = 0, height = 0, bytesPerElement = 0, bytesPerRow = 0, offset = 0, size = 0
}

/// A surface, which each IOSurface object for it shares.
final class Surface: @unchecked Sendable {
    let id: UInt32
    let width: Int, height: Int, bytesPerElement: Int, bytesPerRow: Int, allocSize: Int
    let pixelFormat: UInt32
    let planes: [Plane]
    let memory: UnsafeMutableRawPointer
    /// The memory's file, which another process maps to share the surface,
    /// with a page after the memory that describes the surface.
    let fd: Int32
    let mapped: Int
    let lock = Lock()
    var seed: UInt32 = 1
    var purgeability: UInt32 = 0
    var locks = 0
    var useCount = 0
    var values: [String: Ref] = [:]

    nonisolated(unsafe) static var lastID: UInt32 = 0
    static let idLock = Lock()

    init?(_ properties: NSDictionary) {
        guard let width = number(properties, "IOSurfaceWidth"), let height = number(properties, "IOSurfaceHeight"),
              width > 0, height > 0 else { return nil }
        let bytesPerElement = max(number(properties, "IOSurfaceBytesPerElement") ?? 1, 1)
        let bytesPerRow = number(properties, "IOSurfaceBytesPerRow") ?? round(width * bytesPerElement, to: rowAlignment)
        var planes: [Plane] = []
        var end = bytesPerRow * height
        if let info = properties.object(forKey: "IOSurfacePlaneInfo")?.as(NSArray.self), info.count() > 0 {
            var next = 0
            end = 0
            for index in 0..<info.count() {
                guard let description = info.object(at: index).as(NSDictionary.self) else { return nil }
                var plane = Plane()
                plane.width = number(description, "IOSurfacePlaneWidth") ?? 0
                plane.height = number(description, "IOSurfacePlaneHeight") ?? 0
                plane.bytesPerElement = max(number(description, "IOSurfacePlaneBytesPerElement") ?? 1, 1)
                plane.bytesPerRow = number(description, "IOSurfacePlaneBytesPerRow")
                    ?? round(plane.width * plane.bytesPerElement, to: rowAlignment)
                plane.offset = number(description, "IOSurfacePlaneOffset") ?? round(next, to: Pages.size)
                plane.size = number(description, "IOSurfacePlaneSize") ?? plane.bytesPerRow * plane.height
                guard plane.width > 0, plane.height > 0, plane.offset >= 0, plane.size >= 0 else { return nil }
                next = plane.offset + plane.size
                end = max(end, next)
                planes.append(plane)
            }
        }
        let allocSize = number(properties, "IOSurfaceAllocSize") ?? round(end, to: Pages.size)
        guard allocSize > 0 else { return nil }
        // The memory holds what the planes or rows need, however small the
        // allocation size given.
        let alignment = Pages.alignment
        let bytes = round(max(allocSize, end, 1), to: alignment)
        let file = Surface.makeFile()
        guard file >= 0 else { return nil }
        guard ftruncate(file, off_t(bytes + Surface.descriptionSize)) == 0, let memory = Surface.map(file, bytes) else {
            close(file)
            return nil
        }
        (self.width, self.height, self.bytesPerElement, self.bytesPerRow) = (width, height, bytesPerElement, bytesPerRow)
        (self.allocSize, self.planes, self.memory, self.fd, self.mapped) = (allocSize, planes, memory, file, bytes)
        pixelFormat = UInt32(truncatingIfNeeded: number(properties, "IOSurfacePixelFormat") ?? 0)
        // Ids are the process's and its count, so that surfaces of two
        // processes don't share one.
        id = Surface.idLock.withLock {
            Surface.lastID &+= 1
            return (UInt32(truncatingIfNeeded: getpid()) << 16) | (Surface.lastID & 0xffff)
        }
        writeDescription()
    }

    /// The surface another process made, from its memory's file.
    init?(file other: Int32) {
        var status = stat()
        guard fstat(other, &status) == 0, Int(status.st_size) > Surface.descriptionSize else { return nil }
        let bytes = Int(status.st_size) - Surface.descriptionSize
        var words = [Int64](repeating: 0, count: Surface.descriptionWords)
        guard pread(other, &words, words.count * 8, off_t(bytes)) == words.count * 8, words[0] == Surface.magic else { return nil }
        let count = Int(words[8])
        guard count >= 0, count <= Surface.maxPlanes else { return nil }
        var planes: [Plane] = []
        for index in 0..<count {
            let base = 9 + index * 6
            planes.append(Plane(width: Int(words[base]), height: Int(words[base + 1]), bytesPerElement: Int(words[base + 2]),
                                bytesPerRow: Int(words[base + 3]), offset: Int(words[base + 4]), size: Int(words[base + 5])))
        }
        let file = fcntl(other, F_DUPFD_CLOEXEC, 0)
        guard file >= 0 else { return nil }
        guard let memory = Surface.map(file, bytes) else {
            close(file)
            return nil
        }
        (id, pixelFormat) = (UInt32(truncatingIfNeeded: words[1]), UInt32(truncatingIfNeeded: words[7]))
        (width, height, bytesPerElement) = (Int(words[2]), Int(words[3]), Int(words[4]))
        (bytesPerRow, allocSize) = (Int(words[5]), Int(words[6]))
        (self.planes, self.memory, self.fd, self.mapped) = (planes, memory, file, bytes)
    }

    /// An anonymous file for a surface's memory, or -1.
    private static func makeFile() -> Int32 {
        typealias MemfdCreate = @convention(c) (UnsafePointer<CChar>, UInt32) -> Int32
        guard let function = dlsym(UnsafeMutableRawPointer(bitPattern: 0), "memfd_create") else { return -1 }
        return unsafeBitCast(function, to: MemfdCreate.self)("perry-iosurface", 1)    // MFD_CLOEXEC
    }

    static let magic: Int64 = 0x5052_5953_5552_4631   // "PRYSURF1"
    static let maxPlanes = 4
    static let descriptionWords = 9 + maxPlanes * 6
    static let descriptionSize = 4096

    /// The layout, in the page after the memory, for the process that gets the file.
    private func writeDescription() {
        var words = [Int64](repeating: 0, count: Surface.descriptionWords)
        words[0] = Surface.magic
        words[1] = Int64(id)
        (words[2], words[3], words[4], words[5], words[6]) = (Int64(width), Int64(height), Int64(bytesPerElement), Int64(bytesPerRow), Int64(allocSize))
        words[7] = Int64(pixelFormat)
        words[8] = Int64(min(planes.count, Surface.maxPlanes))
        for (index, plane) in planes.prefix(Surface.maxPlanes).enumerated() {
            let base = 9 + index * 6
            (words[base], words[base + 1], words[base + 2]) = (Int64(plane.width), Int64(plane.height), Int64(plane.bytesPerElement))
            (words[base + 3], words[base + 4], words[base + 5]) = (Int64(plane.bytesPerRow), Int64(plane.offset), Int64(plane.size))
        }
        _ = pwrite(fd, words, words.count * 8, off_t(mapped))
    }

    /// The file's first `bytes`, shared, at an address aligned to the pages.
    private static func map(_ file: Int32, _ bytes: Int) -> UnsafeMutableRawPointer? {
        let alignment = Pages.alignment
        let reserved = mmap(nil, bytes + alignment, PROT_NONE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0)
        guard let reserved, reserved != MAP_FAILED else { return nil }
        let start = (Int(bitPattern: reserved) + alignment - 1) / alignment * alignment
        let placed = mmap(UnsafeMutableRawPointer(bitPattern: start), bytes, PROT_READ | PROT_WRITE, MAP_SHARED | MAP_FIXED, file, 0)
        guard let placed, placed != MAP_FAILED else {
            munmap(reserved, bytes + alignment)
            return nil
        }
        let before = start - Int(bitPattern: reserved)
        if before > 0 { munmap(reserved, before) }
        let after = alignment - before
        if after > 0 { munmap(UnsafeMutableRawPointer(bitPattern: start + bytes), after) }
        return placed
    }

    deinit {
        munmap(memory, mapped)
        close(fd)
        values.values.forEach { ObjCRuntime.release($0) }
    }

    /// A plane's layout: a non-planar surface's plane 0 is the surface.
    func plane(_ index: Int) -> Plane? {
        if planes.isEmpty {
            return index == 0 ? Plane(width: width, height: height, bytesPerElement: bytesPerElement, bytesPerRow: bytesPerRow,
                                      offset: 0, size: allocSize) : nil
        }
        return index >= 0 && index < planes.count ? planes[index] : nil
    }
}

/// IOSurface objects' surfaces: an object for a surface found by its port
/// shares it.
final class SurfaceTable: @unchecked Sendable {
    private let lock = Lock()
    private var surfaces: [Ref: Surface] = [:]
    private var ports: [UInt32: Surface] = [:]
    private var registrations = 0

    subscript(object: Ref?) -> Surface? {
        guard let object else { return nil }
        return lock.withLock { surfaces[object] }
    }

    func set(_ object: Ref, _ surface: Surface) { lock.withLock { surfaces[object] = surface } }
    func remove(_ object: Ref) { _ = lock.withLock { surfaces.removeValue(forKey: object) } }

    // Mach rights can disappear without another lookup of the same name.
    // Periodically drop stale mappings while keeping live ports' attachments.
    func set(port: UInt32, _ surface: Surface) {
        var retired: [Surface] = []
        lock.withLock {
            registrations += 1
            if registrations >= 32, let file = MachPorts.file {
                registrations = 0
                typealias PortFile = @convention(c) (UInt32) -> Int32
                let descriptor = unsafeBitCast(file, to: PortFile.self)
                let stale = ports.compactMap { name, state in
                    sameFile(descriptor(name), state.fd) ? nil : name
                }
                for name in stale {
                    if let old = ports.removeValue(forKey: name) { retired.append(old) }
                }
            }
            if let old = ports.updateValue(surface, forKey: port) { retired.append(old) }
        }
        // Releasing attached objects can reenter IOSurface.
        withExtendedLifetime(retired) {}
    }

    func surface(id: UInt32) -> Surface? {
        lock.withLock { surfaces.values.first { $0.id == id } }
    }

    func surface(port: UInt32) -> Surface? { lock.withLock { ports[port] } }
}

let surfaces = SurfaceTable()

@ObjCClass("IOSurface")
public final class IOSurfaceObject: NSObject {
    @ObjCMethod("initWithProperties:")
    func initialize(properties: NSDictionary?) -> Self? {
        guard let properties, let surface = Surface(properties) else { return nil }
        surfaces.set(objcObject, surface)
        return self
    }

    @ObjCMethod("lockWithOptions:seed:")
    func lock(options: UInt32, seed: UnsafeMutablePointer<UInt32>?) -> Int32 {
        IOSurfaceLock(objcObject, options, seed)
    }

    @ObjCMethod("unlockWithOptions:seed:")
    func unlock(options: UInt32, seed: UnsafeMutablePointer<UInt32>?) -> Int32 {
        IOSurfaceUnlock(objcObject, options, seed)
    }

    @ObjCMethod("allocationSize") func allocationSize() -> Int { IOSurfaceGetAllocSize(objcObject) }
    @ObjCMethod("baseAddress") func baseAddress() -> UnsafeMutableRawPointer? { IOSurfaceGetBaseAddress(objcObject) }

    @ObjCMethod("dealloc")
    func dealloc() {
        surfaces.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: IOSurfaceObject.objCClass.pointer)
    }

    @ObjCMethod("_cfTypeID") func cfTypeID() -> UInt { surfaceTypeID }
}

/// A new object (+1) for a surface.
private func object(for surface: Surface) -> Ref {
    let instance = NSObject(IOSurfaceObject.objCClass.pointer).newInstance()
    let object = withExtendedLifetime(instance) { ObjCRuntime.retain(instance.objcObject)! }
    surfaces.set(object, surface)
    return object
}

enum MachPorts {
    /// perry_mach_port_set_fd and perry_mach_port_fd: a port that carries a file.
    nonisolated(unsafe) static var setFile: UnsafeMutableRawPointer?
    nonisolated(unsafe) static var file: UnsafeMutableRawPointer?
    nonisolated(unsafe) static var allocate: UnsafeMutableRawPointer?
    nonisolated(unsafe) static var taskSelf: UnsafeMutableRawPointer?

    /// A new port (a receive right, which names it in this process), or 0.
    static func make() -> UInt32 {
        guard let allocate, let taskSelf else { return 0 }
        typealias Allocate = @convention(c) (UInt32, Int32, UnsafeMutablePointer<UInt32>?) -> Int32
        var name: UInt32 = 0
        let task = taskSelf.load(as: UInt32.self)
        return unsafeBitCast(allocate, to: Allocate.self)(task, 1, &name) == 0 ? name : 0    // MACH_PORT_RIGHT_RECEIVE
    }
}

@c(_IOSurfaceGetTypeID) public func IOSurfaceGetTypeID() -> UInt { surfaceTypeID }

@c(_IOSurfaceCreate)
public func IOSurfaceCreate(_ properties: Ref?) -> Ref? {
    guard let properties, let surface = Surface(NSDictionary(objCArgument: properties)) else { return nil }
    return object(for: surface)
}

/// A property's value rounded as surfaces round it: bytes per row (a
/// plane's too) to 128 bytes; other properties as they are.
@c(_IOSurfaceAlignProperty)
public func IOSurfaceAlignProperty(_ property: Ref?, _ value: Int) -> Int {
    guard let property else { return value }
    let name = String(objCArgument: property)
    guard name == "IOSurfaceBytesPerRow" || name == "IOSurfacePlaneBytesPerRow", value > 0 else { return value }
    return round(value, to: rowAlignment)
}

// MARK: Layout

@c(_IOSurfaceGetID) public func IOSurfaceGetID(_ surface: Ref?) -> UInt32 { surfaces[surface]?.id ?? 0 }
@c(_IOSurfaceGetWidth) public func IOSurfaceGetWidth(_ surface: Ref?) -> Int { surfaces[surface]?.width ?? 0 }
@c(_IOSurfaceGetHeight) public func IOSurfaceGetHeight(_ surface: Ref?) -> Int { surfaces[surface]?.height ?? 0 }
@c(_IOSurfaceGetBytesPerElement) public func IOSurfaceGetBytesPerElement(_ surface: Ref?) -> Int { surfaces[surface]?.bytesPerElement ?? 0 }
@c(_IOSurfaceGetBytesPerRow) public func IOSurfaceGetBytesPerRow(_ surface: Ref?) -> Int { surfaces[surface]?.bytesPerRow ?? 0 }
@c(_IOSurfaceGetAllocSize) public func IOSurfaceGetAllocSize(_ surface: Ref?) -> Int { surfaces[surface]?.allocSize ?? 0 }
@c(_IOSurfaceGetPixelFormat) public func IOSurfaceGetPixelFormat(_ surface: Ref?) -> UInt32 { surfaces[surface]?.pixelFormat ?? 0 }
@c(_IOSurfaceGetPlaneCount) public func IOSurfaceGetPlaneCount(_ surface: Ref?) -> Int { surfaces[surface]?.planes.count ?? 0 }
@c(_IOSurfaceGetBaseAddress) public func IOSurfaceGetBaseAddress(_ surface: Ref?) -> Ref? { surfaces[surface]?.memory }

@c(_IOSurfaceGetWidthOfPlane)
public func IOSurfaceGetWidthOfPlane(_ surface: Ref?, _ index: Int) -> Int { surfaces[surface]?.plane(index)?.width ?? 0 }

@c(_IOSurfaceGetHeightOfPlane)
public func IOSurfaceGetHeightOfPlane(_ surface: Ref?, _ index: Int) -> Int { surfaces[surface]?.plane(index)?.height ?? 0 }

@c(_IOSurfaceGetBytesPerElementOfPlane)
public func IOSurfaceGetBytesPerElementOfPlane(_ surface: Ref?, _ index: Int) -> Int { surfaces[surface]?.plane(index)?.bytesPerElement ?? 0 }

@c(_IOSurfaceGetBytesPerRowOfPlane)
public func IOSurfaceGetBytesPerRowOfPlane(_ surface: Ref?, _ index: Int) -> Int { surfaces[surface]?.plane(index)?.bytesPerRow ?? 0 }

/// A plane's first byte; NULL for no such plane.
@c(_IOSurfaceGetBaseAddressOfPlane)
public func IOSurfaceGetBaseAddressOfPlane(_ surface: Ref?, _ index: Int) -> Ref? {
    guard let state = surfaces[surface], let plane = state.plane(index) else { return nil }
    return state.memory + plane.offset
}

// MARK: Locking and use

/// Nonvolatile (0) and volatile (1) retain the pixels until an explicit
/// empty (2). Keep-current (3) only queries the previous state.
@c(_IOSurfaceSetPurgeable)
public func IOSurfaceSetPurgeable(_ surface: Ref?, _ newState: UInt32, _ oldState: UnsafeMutablePointer<UInt32>?) -> Int32 {
    guard let state = surfaces[surface], newState <= 3 else { return badArgument }
    state.lock.withLock {
        oldState?.pointee = state.purgeability
        guard newState != 3 else { return }
        if newState == 2 {
            // Drop the shared memfd pages, leaving the layout following
            // the pixels intact. Never round a partial page into the layout.
            if state.mapped % Pages.alignment != 0 || madvise(state.memory, state.mapped, MADV_REMOVE) != 0 {
                memset(state.memory, 0, state.mapped)
            }
            state.seed &+= 1
        }
        state.purgeability = newState
    }
    return success
}

/// kIOSurfaceLockReadOnly (1) leaves the seed; a lock for writing changes it.
@c(_IOSurfaceLock)
public func IOSurfaceLock(_ surface: Ref?, _ options: UInt32, _ seed: UnsafeMutablePointer<UInt32>?) -> Int32 {
    guard let state = surfaces[surface] else { return badArgument }
    state.lock.withLock {
        state.locks += 1
        if options & 1 == 0 { state.seed &+= 1 }
        seed?.pointee = state.seed
    }
    return success
}

/// The seed, which each lock for writing changes: a reader that saw it can
/// tell whether the surface has been written since.
@c(_IOSurfaceGetSeed)
public func IOSurfaceGetSeed(_ surface: Ref?) -> UInt32 {
    guard let state = surfaces[surface] else { return 0 }
    return state.lock.withLock { state.seed }
}

/// kIOReturnBadArgument for a surface that isn't locked.
@c(_IOSurfaceUnlock)
public func IOSurfaceUnlock(_ surface: Ref?, _ options: UInt32, _ seed: UnsafeMutablePointer<UInt32>?) -> Int32 {
    guard let state = surfaces[surface] else { return badArgument }
    return state.lock.withLock {
        guard state.locks > 0 else { return badArgument }
        state.locks -= 1
        seed?.pointee = state.seed
        return success
    }
}

@c(_IOSurfaceIncrementUseCount)
public func IOSurfaceIncrementUseCount(_ surface: Ref?) {
    guard let state = surfaces[surface] else { return }
    state.lock.withLock { state.useCount += 1 }
}

@c(_IOSurfaceDecrementUseCount)
public func IOSurfaceDecrementUseCount(_ surface: Ref?) {
    guard let state = surfaces[surface] else { return }
    state.lock.withLock { state.useCount = max(state.useCount - 1, 0) }
}

@c(_IOSurfaceIsInUse)
public func IOSurfaceIsInUse(_ surface: Ref?) -> UInt8 {
    guard let state = surfaces[surface] else { return 0 }
    return state.lock.withLock { state.useCount > 0 ? 1 : 0 }
}

// MARK: Values

@c(_IOSurfaceSetValue)
public func IOSurfaceSetValue(_ surface: Ref?, _ key: Ref?, _ value: Ref?) {
    guard let state = surfaces[surface], let key else { return }
    let name = String(objCArgument: key)
    let retained = value.flatMap { ObjCRuntime.retain($0) }
    state.lock.withLock {
        if let old = state.values[name] { ObjCRuntime.release(old) }
        state.values[name] = retained
    }
}

@c(_IOSurfaceRemoveValue)
public func IOSurfaceRemoveValue(_ surface: Ref?, _ key: Ref?) {
    IOSurfaceSetValue(surface, key, nil)
}

/// The value set under a key (+1), or NULL.
@c(_IOSurfaceCopyValue)
public func IOSurfaceCopyValue(_ surface: Ref?, _ key: Ref?) -> Ref? {
    guard let state = surfaces[surface], let key else { return nil }
    let name = String(objCArgument: key)
    return state.lock.withLock { state.values[name].flatMap { ObjCRuntime.retain($0) } }
}

// MARK: Mach ports

/// A port naming the surface, whose receive right the caller has. Another
/// object for the surface is found from it, in this process.
@c(_IOSurfaceCreateMachPort)
public func IOSurfaceCreateMachPort(_ surface: Ref?) -> UInt32 {
    guard let state = surfaces[surface] else { return 0 }
    let port = MachPorts.make()
    guard port != 0 else { return 0 }
    // The port carries the surface's memory, for another process that gets it.
    if let setFile = MachPorts.setFile {
        typealias SetFile = @convention(c) (UInt32, Int32) -> Int32
        let copy = fcntl(state.fd, F_DUPFD_CLOEXEC, 0)
        if copy >= 0, unsafeBitCast(setFile, to: SetFile.self)(port, copy) != 0 { close(copy) }
    }
    surfaces.set(port: port, state)
    return port
}

private func sameFile(_ first: Int32, _ second: Int32) -> Bool {
    var a = stat(), b = stat()
    return fstat(first, &a) == 0 && fstat(second, &b) == 0 && a.st_dev == b.st_dev && a.st_ino == b.st_ino
}

/// Only resolve surfaces already mapped by this process. An ID alone
/// cannot grant access to memory owned by another process.
@c(_IOSurfaceLookup)
public func IOSurfaceLookup(_ id: UInt32) -> Ref? {
    guard id != 0, let state = surfaces.surface(id: id) else { return nil }
    return object(for: state)
}

/// A new object (+1) for the surface a port names, or NULL.
@c(_IOSurfaceLookupFromMachPort)
public func IOSurfaceLookupFromMachPort(_ port: UInt32) -> Ref? {
    guard port != 0 else { return nil }
    typealias PortFile = @convention(c) (UInt32) -> Int32
    let descriptor = MachPorts.file.map { unsafeBitCast($0, to: PortFile.self)(port) }
    // A name is used again once its port is gone: the surface noted for it
    // is the port's only if the port still carries that surface's memory.
    if let state = surfaces.surface(port: port), descriptor.map({ sameFile($0, state.fd) }) ?? true {
        return object(for: state)
    }
    // A port another process made: its memory's file, mapped here once.
    guard let descriptor else { return nil }
    guard descriptor >= 0, let state = Surface(file: descriptor) else { return nil }
    surfaces.set(port: port, state)
    return object(for: state)
}

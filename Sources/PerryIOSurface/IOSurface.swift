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
    let lock = Lock()
    var seed: UInt32 = 1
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
        var allocated: UnsafeMutableRawPointer?
        guard posix_memalign(&allocated, alignment, bytes) == 0, let memory = allocated else { return nil }
        memset(memory, 0, bytes)
        (self.width, self.height, self.bytesPerElement, self.bytesPerRow) = (width, height, bytesPerElement, bytesPerRow)
        (self.allocSize, self.planes, self.memory) = (allocSize, planes, memory)
        pixelFormat = UInt32(truncatingIfNeeded: number(properties, "IOSurfacePixelFormat") ?? 0)
        id = Surface.idLock.withLock {
            Surface.lastID &+= 1
            return Surface.lastID
        }
    }

    deinit {
        free(memory)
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

    subscript(object: Ref?) -> Surface? {
        guard let object else { return nil }
        return lock.withLock { surfaces[object] }
    }

    func set(_ object: Ref, _ surface: Surface) { lock.withLock { surfaces[object] = surface } }
    func remove(_ object: Ref) { _ = lock.withLock { surfaces.removeValue(forKey: object) } }
    func set(port: UInt32, _ surface: Surface) { lock.withLock { ports[port] = surface } }
    func surface(port: UInt32) -> Surface? { lock.withLock { ports[port] } }
}

let surfaces = SurfaceTable()

@ObjCClass("IOSurface")
public final class IOSurfaceObject: NSObject {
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
    if port != 0 { surfaces.set(port: port, state) }
    return port
}

/// A new object (+1) for the surface a port names, or NULL.
@c(_IOSurfaceLookupFromMachPort)
public func IOSurfaceLookupFromMachPort(_ port: UInt32) -> Ref? {
    guard port != 0, let state = surfaces.surface(port: port) else { return nil }
    return object(for: state)
}

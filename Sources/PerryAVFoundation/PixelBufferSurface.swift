import PerryObjCInterop

// CVPixelBufferCreateWithIOSurface: a pixel buffer whose memory is an
// IOSurface's, as Darwin makes one: its size, format, rows and planes are
// the surface's, the buffer keeps the surface and counts as one of its
// users while it lasts, and CVPixelBufferGetIOSurface gives the surface
// back. IOSurface's functions are its provider's, found the first time a
// buffer is made over a surface.

enum Surfaces {
    typealias Size = @convention(c) (UnsafeMutableRawPointer?) -> Int
    typealias Format = @convention(c) (UnsafeMutableRawPointer?) -> UInt32
    typealias Address = @convention(c) (UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer?
    typealias PlaneSize = @convention(c) (UnsafeMutableRawPointer?, Int) -> Int
    typealias PlaneAddress = @convention(c) (UnsafeMutableRawPointer?, Int) -> UnsafeMutableRawPointer?
    typealias Use = @convention(c) (UnsafeMutableRawPointer?) -> Void

    struct Functions {
        var width: Size, height: Size, bytesPerRow: Size, allocSize: Size, planeCount: Size
        var pixelFormat: Format
        var baseAddress: Address
        var widthOfPlane: PlaneSize, heightOfPlane: PlaneSize, bytesPerRowOfPlane: PlaneSize
        var baseAddressOfPlane: PlaneAddress
        var incrementUseCount: Use, decrementUseCount: Use
    }

    nonisolated(unsafe) private static var loaded: Functions??
    private static let lock = Lock()

    /// IOSurface's functions; nil when its provider hasn't them.
    static var functions: Functions? {
        lock.withLock {
            if let loaded { return loaded }
            let found = load()
            loaded = .some(found)
            return found
        }
    }

    private static func load() -> Functions? {
        guard let lookup = VideoGL.lookup else { return nil }
        func find<T>(_ name: String, _: T.Type) -> T? {
            "/System/Library/Frameworks/IOSurface.framework/Versions/A/IOSurface".withCString { library in
                name.withCString { lookup(library, $0) }
            }.map { unsafeBitCast($0, to: T.self) }
        }
        guard let width = find("_IOSurfaceGetWidth", Size.self), let height = find("_IOSurfaceGetHeight", Size.self),
              let bytesPerRow = find("_IOSurfaceGetBytesPerRow", Size.self), let allocSize = find("_IOSurfaceGetAllocSize", Size.self),
              let planeCount = find("_IOSurfaceGetPlaneCount", Size.self), let pixelFormat = find("_IOSurfaceGetPixelFormat", Format.self),
              let baseAddress = find("_IOSurfaceGetBaseAddress", Address.self),
              let widthOfPlane = find("_IOSurfaceGetWidthOfPlane", PlaneSize.self),
              let heightOfPlane = find("_IOSurfaceGetHeightOfPlane", PlaneSize.self),
              let bytesPerRowOfPlane = find("_IOSurfaceGetBytesPerRowOfPlane", PlaneSize.self),
              let baseAddressOfPlane = find("_IOSurfaceGetBaseAddressOfPlane", PlaneAddress.self),
              let incrementUseCount = find("_IOSurfaceIncrementUseCount", Use.self),
              let decrementUseCount = find("_IOSurfaceDecrementUseCount", Use.self)
        else { return nil }
        return Functions(width: width, height: height, bytesPerRow: bytesPerRow, allocSize: allocSize, planeCount: planeCount,
                         pixelFormat: pixelFormat, baseAddress: baseAddress, widthOfPlane: widthOfPlane, heightOfPlane: heightOfPlane,
                         bytesPerRowOfPlane: bytesPerRowOfPlane, baseAddressOfPlane: baseAddressOfPlane,
                         incrementUseCount: incrementUseCount, decrementUseCount: decrementUseCount)
    }
}

private let cvSuccess: Int32 = 0, cvInvalidArgument: Int32 = -6661, cvAllocationFailed: Int32 = -6662

/// CVReturn CVPixelBufferCreateWithIOSurface(CFAllocatorRef, IOSurfaceRef,
/// CFDictionaryRef pixelBufferAttributes, CVPixelBufferRef *): the buffer
/// (+1) over the surface.
@c(_CVPixelBufferCreateWithIOSurface)
public func CVPixelBufferCreateWithIOSurface(_ allocator: UnsafeRawPointer?, _ surface: UnsafeMutableRawPointer?,
                                             _ attributes: UnsafeRawPointer?,
                                             _ out: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard let out else { return cvInvalidArgument }
    out.pointee = nil
    guard let surface else { return cvInvalidArgument }
    guard let io = Surfaces.functions else { return cvAllocationFailed }
    let state = PixelBufferState()
    (state.width, state.height, state.format) = (io.width(surface), io.height(surface), io.pixelFormat(surface))
    guard state.width > 0, state.height > 0 else { return cvInvalidArgument }
    (state.bytes, state.count, state.bytesPerRow) = (io.baseAddress(surface), io.allocSize(surface), io.bytesPerRow(surface))
    state.planes = (0..<io.planeCount(surface)).map {
        PixelBufferPlane(bytes: io.baseAddressOfPlane(surface, $0), width: io.widthOfPlane(surface, $0),
                         height: io.heightOfPlane(surface, $0), bytesPerRow: io.bytesPerRowOfPlane(surface, $0))
    }
    state.surface = ObjCRuntime.retain(surface)
    io.incrementUseCount(surface)
    state.release = {
        io.decrementUseCount(surface)
        ObjCRuntime.release(surface)
    }
    let buffer = NSObject(PixelBuffer.objCClass.pointer).newInstance()
    PixelBuffer.states.set(buffer.objcObject, state)
    _ = ObjCRuntime.retain(buffer.objcObject)
    out.pointee = buffer.objcObject
    return cvSuccess
}

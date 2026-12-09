import CPerryGeometry
import CPerryMetal
import Glibc
import PerryObjCInterop

// Textures over IOSurfaces. A surface is memory the program can see, and a
// texture here is the GPU's own, so the two are kept alike by copying: the
// surface's pixels into the texture when it is made, and the texture's back
// into the surface once a command buffer that renders to it completes. The
// copy back locks the surface for writing, which changes its seed, so a
// layer showing the surface draws it again.

/// IOSurface's functions, looked up when a texture first needs them.
enum IOSurfaces {
    typealias PlaneNumber = @convention(c) (UnsafeMutableRawPointer?, Int) -> Int
    typealias PlaneAddress = @convention(c) (UnsafeMutableRawPointer?, Int) -> UnsafeMutableRawPointer?
    typealias Lock = @convention(c) (UnsafeMutableRawPointer?, UInt32, UnsafeMutablePointer<UInt32>?) -> Int32

    nonisolated(unsafe) static var lookup: ((String) -> UnsafeMutableRawPointer?)?

    struct Functions {
        let bytesPerRow: PlaneNumber
        let height: PlaneNumber
        let baseAddress: PlaneAddress
        let lock: Lock
        let unlock: Lock
    }

    nonisolated(unsafe) static let functions: Functions? = {
        func bind<T>(_ name: String, _: T.Type) -> T? { lookup?("_" + name).map { unsafeBitCast($0, to: T.self) } }
        guard let bytesPerRow = bind("IOSurfaceGetBytesPerRowOfPlane", PlaneNumber.self),
              let height = bind("IOSurfaceGetHeightOfPlane", PlaneNumber.self),
              let baseAddress = bind("IOSurfaceGetBaseAddressOfPlane", PlaneAddress.self),
              let lock = bind("IOSurfaceLock", Lock.self), let unlock = bind("IOSurfaceUnlock", Lock.self) else {
            metalWarning("IOSurface's functions are missing: textures over surfaces are not kept with them")
            return nil
        }
        return Functions(bytesPerRow: bytesPerRow, height: height, baseAddress: baseAddress, lock: lock, unlock: unlock)
    }()
}

extension MTLTexture {
    /// The surface's plane, as memory and its rows, and the region of the
    /// texture it covers: no taller than either.
    private func surfaceLayout(_ functions: IOSurfaces.Functions) -> (UnsafeMutableRawPointer, UInt, MTLRegion, Int)? {
        guard let surface, let base = functions.baseAddress(surface, surfacePlane) else { return nil }
        let bytesPerRow = functions.bytesPerRow(surface, surfacePlane)
        let height = min(functions.height(surface, surfacePlane), Int(descriptor.height))
        guard bytesPerRow > 0, height > 0, descriptor.width > 0 else { return nil }
        let region = MTLRegion(origin: MTLOrigin(x: 0, y: 0, z: 0),
                               size: MTLSize(width: UInt(descriptor.width), height: UInt(height), depth: 1))
        return (base, UInt(bytesPerRow), region, bytesPerRow * height)
    }

    /// The surface's pixels into the texture.
    func loadFromSurface() {
        guard let functions = IOSurfaces.functions, let (base, bytesPerRow, region, count) = surfaceLayout(functions) else { return }
        let (_, message) = M2V.call {
            M2V.api.texture_replace_region(handle, region, 0, 0, base, count, UInt64(bytesPerRow), 0, $0)
        }
        if let message { metalWarning("a texture over an IOSurface: its pixels not loaded: \(message)") }
    }

    /// The texture's pixels into the surface, under a lock for writing.
    func storeToSurface() {
        guard let functions = IOSurfaces.functions, let surface,
              let (base, bytesPerRow, region, count) = surfaceLayout(functions) else { return }
        _ = functions.lock(surface, 0, nil)
        defer { _ = functions.unlock(surface, 0, nil) }
        let (_, message) = M2V.call {
            M2V.api.texture_get_bytes(handle, base, count, UInt64(bytesPerRow), 0, region, 0, 0, $0)
        }
        if let message { metalWarning("a texture over an IOSurface: its pixels not stored: \(message)") }
    }
}

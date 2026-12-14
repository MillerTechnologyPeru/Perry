import Glibc
import PerryObjCInterop

/// Mutable surfaces and image queues can change pixels without changing
/// the layer's contents object. Their seed identifies the current frame.
enum SurfaceContents {
    nonisolated(unsafe) static var lookup: ((String) -> UnsafeMutableRawPointer?)?

    /// IOSurface's CFTypeID, which its objects answer _cfTypeID with.
    private static let typeID: UInt = 0x11a

    private typealias Number = @convention(c) (UnsafeMutableRawPointer?) -> Int
    private typealias Address = @convention(c) (UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer?
    private typealias Seed = @convention(c) (UnsafeMutableRawPointer?) -> UInt32
    private typealias Format = @convention(c) (UnsafeMutableRawPointer?) -> UInt32

    private struct Functions {
        let width: Number, height: Number, bytesPerRow: Number
        let baseAddress: Address
        let seed: Seed
        let pixelFormat: Format
    }

    nonisolated(unsafe) private static let functions: Functions? = {
        func bind<T>(_ name: String, _: T.Type) -> T? { lookup?("_" + name).map { unsafeBitCast($0, to: T.self) } }
        guard let width = bind("IOSurfaceGetWidth", Number.self), let height = bind("IOSurfaceGetHeight", Number.self),
              let bytesPerRow = bind("IOSurfaceGetBytesPerRow", Number.self),
              let baseAddress = bind("IOSurfaceGetBaseAddress", Address.self), let seed = bind("IOSurfaceGetSeed", Seed.self),
              let pixelFormat = bind("IOSurfaceGetPixelFormat", Format.self) else { return nil }
        return Functions(width: width, height: height, bytesPerRow: bytesPerRow, baseAddress: baseAddress, seed: seed,
                         pixelFormat: pixelFormat)
    }()

    private typealias TypeID = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer) -> UInt

    /// The object, if it is an IOSurface.
    private static func surface(_ contents: NSObject) -> UnsafeMutableRawPointer? {
        guard contents.responds(to: "_cfTypeID") else { return nil }
        let object = contents.objcObject
        let type = unsafeBitCast(ObjCRuntime.msgSend, to: TypeID.self)(object, ObjCRuntime.selector("_cfTypeID"))
        return type == typeID ? object : nil
    }

    static func seed(of contents: NSObject) -> UInt32? {
        if let queue = LegacyImageQueue.state(contents.objcObject) { return queue.seed }
        guard let surface = surface(contents), let functions else { return nil }
        return functions.seed(surface)
    }

    /// An image (+1) of the surface's pixels, of 32-bit elements: BGRA
    /// ('BGRA', as Ghostty's are) or RGBA, alpha premultiplied.
    static func image(of contents: NSObject) -> CGRef? {
        if let queue = LegacyImageQueue.state(contents.objcObject) { return queue.copyImage() }
        guard let surface = surface(contents), let functions, let base = functions.baseAddress(surface) else { return nil }
        let width = functions.width(surface), height = functions.height(surface), bytesPerRow = functions.bytesPerRow(surface)
        guard width > 0, height > 0, bytesPerRow >= width * 4 else { return nil }
        // kCGImageAlphaPremultipliedFirst with kCGBitmapByteOrder32Little
        // for BGRA in memory, else kCGImageAlphaPremultipliedLast with
        // kCGBitmapByteOrder32Big for RGBA.
        let info: UInt32 = functions.pixelFormat(surface) == 0x5247_4241 ? 0x4001 : 0x2002
        let colorSpace = CG.colorSpaceCreateDeviceRGB()
        defer { CG.release(colorSpace) }
        let context = CG.bitmapContextCreate(base, width, height, 8, bytesPerRow, colorSpace, info)
        defer { CG.release(context) }
        return CG.bitmapContextCreateImage(context)
    }
}

import CPerryGeometry
import PerryObjCInterop

#if arch(i386) || arch(powerpc)
@ObjCClass("NSPICTImageRep")
open class NSPICTImageRep: NSImageRep {
    private typealias Ref = UnsafeMutableRawPointer
    private typealias CreateWorld = @convention(c) (
        UnsafeMutablePointer<Ref?>, UInt32, UnsafeRawPointer, Ref?, Ref?,
        UInt32, Ref, Int32
    ) -> Int16
    private typealias GetWorld = @convention(c) (UnsafeMutablePointer<Ref?>, UnsafeMutablePointer<Ref?>) -> Void
    private typealias SetWorld = @convention(c) (Ref?, Ref?) -> Void
    private typealias Dispose = @convention(c) (Ref) -> Void
    private typealias Draw = @convention(c) (UnsafeRawPointer, UnsafeRawPointer) -> Void

    private var data: NSData?
    private var image: Ref?

    public required init() { super.init() }

    @ObjCMethod("initWithData:")
    public required init(data: NSObject?) {
        super.init()
        guard let data = data?.as(NSData.self) else { return }
        self.data = data
        image = Self.decode(data.byteArray)
        if let image {
            pixelsWide = CG.imageGetWidth(image)
            pixelsHigh = CG.imageGetHeight(image)
            size = CGSize(width: CGFloat(pixelsWide), height: CGFloat(pixelsHigh))
        }
    }

    deinit { if let image { CG.release(image) } }

    @ObjCClassMethod("imageRepWithData:")
    static func imageRep(data: NSObject?) -> NSPICTImageRep? {
        let rep = NSPICTImageRep(data: data)
        return rep.image == nil ? nil : rep
    }

    @ObjCMethod("PICTRepresentation")
    func pictRepresentation() -> NSObject? { data }

    @ObjCMethod("CGImage")
    func cgImage() -> UnsafeMutableRawPointer? { image }

    @ObjCMethod("draw")
    func draw() -> Bool { draw(in: CGRect(origin: .zero, size: size)) }

    @ObjCMethod("drawInRect:")
    func draw(in rect: CGRect) -> Bool {
        guard let image, let context = NSGraphicsContext.currentCG else { return false }
        CG.drawImage(context, rect, image)
        return true
    }

    private static func decode(_ bytes: [UInt8]) -> Ref? {
        let carbon = "/System/Library/Frameworks/Carbon.framework/Versions/A/Carbon"
        func resolve<T>(_ name: String, as type: T.Type) -> T? {
            Symbols.symbol(carbon, name).map { unsafeBitCast($0, to: type) }
        }
        func word(_ offset: Int) -> Int {
            Int(Int16(bitPattern: UInt16(bytes[offset]) << 8 | UInt16(bytes[offset + 1])))
        }
        func hasHeader(_ offset: Int) -> Bool {
            bytes.count >= offset + 14 && (word(offset + 10) == 0x11 || word(offset + 10) == 0x1101)
        }

        let start = hasHeader(0) ? 0 : 512
        guard hasHeader(start), CG.ready,
              let newWorld = resolve("_NewGWorldFromPtr", as: CreateWorld.self),
              let getWorld = resolve("_GetGWorld", as: GetWorld.self),
              let setWorld = resolve("_SetGWorld", as: SetWorld.self),
              let disposeWorld = resolve("_DisposeGWorld", as: Dispose.self),
              let draw = resolve("_DrawPicture", as: Draw.self) else { return nil }

        let height = word(start + 6) - word(start + 2)
        let width = word(start + 8) - word(start + 4)
        guard width > 0, width <= 4095, height > 0, height <= Int16.max,
              width * height <= 16 * 1024 * 1024, let space = CG.colorSpaceCreateDeviceRGB() else { return nil }
        defer { CG.release(space) }

        let stride = width * 4
        var pixels = [UInt8](repeating: 255, count: stride * height)
        let bounds: [Int16] = [0, 0, Int16(height), Int16(width)]
        return pixels.withUnsafeMutableBytes { pixels in
            bounds.withUnsafeBytes { bounds in
                var world: Ref?
                guard newWorld(&world, 32, bounds.baseAddress!, nil, nil, 0, pixels.baseAddress!, Int32(stride)) == 0,
                      let world else { return nil }
                var previousPort: Ref?
                var previousDevice: Ref?
                getWorld(&previousPort, &previousDevice)
                setWorld(world, nil)
                defer {
                    setWorld(previousPort, previousDevice)
                    disposeWorld(world)
                }
                // The Carbon renderer obtains the picture length from a Handle.
                typealias NewHandle = @convention(c) (Int) -> UnsafeMutablePointer<Ref?>?
                guard let allocate = resolve("_NewHandle", as: NewHandle.self),
                      let dispose = resolve("_DisposeHandle", as: Dispose.self),
                      let handle = allocate(bytes.count - start) else { return nil }
                defer { dispose(Ref(handle)) }
                guard let storage = handle.pointee else { return nil }
                bytes.withUnsafeBytes { storage.copyMemory(from: $0.baseAddress! + start, byteCount: $0.count - start) }
                draw(UnsafeRawPointer(handle), bounds.baseAddress!)
                // QuickDraw stores pixels as xRGB byte order.
                guard let context = CG.bitmapContextCreate(pixels.baseAddress, width, height, 8, stride, space,
                                                           6 | (4 << 12)) else { return nil }
                defer { CG.release(context) }
                return CG.bitmapContextCreateImage(context)
            }
        }
    }
}
#endif

import CPerryGeometry
import PerryObjCInterop

// CVPixelBufferCreateWithBytes and CVPixelBufferCreateWithPlanarBytes: a
// pixel buffer over the program's own memory, as Darwin makes one: the
// pixels stay where the program put them, rows its stride apart, and when
// the buffer goes the memory is handed back through the program's release
// callback. A planar buffer's base address is the description of its planes
// the program gives, if it gives one, and its size that description's. And
// the chroma siting keys and values a buffer's attachments are described
// with.

/// void (*CVPixelBufferReleaseBytesCallback)(void *releaseRefCon, const void *baseAddress).
public typealias PixelBufferReleaseBytes = @convention(c) (UnsafeMutableRawPointer?, UnsafeRawPointer?) -> Void

private let cvSuccess: Int32 = 0, cvInvalidArgument: Int32 = -6661

/// CVReturn CVPixelBufferCreateWithBytes(CFAllocatorRef, size_t width,
/// size_t height, OSType pixelFormatType, void *baseAddress, size_t
/// bytesPerRow, CVPixelBufferReleaseBytesCallback, void *releaseRefCon,
/// CFDictionaryRef pixelBufferAttributes, CVPixelBufferRef *): the buffer
/// (+1) over the memory, in any format, which is taken as it is given.
@c(_CVPixelBufferCreateWithBytes)
public func CVPixelBufferCreateWithBytes(_ allocator: UnsafeRawPointer?, _ width: Int, _ height: Int, _ format: UInt32,
                                         _ baseAddress: UnsafeMutableRawPointer?, _ bytesPerRow: Int,
                                         _ releaseCallback: PixelBufferReleaseBytes?, _ releaseRefCon: UnsafeMutableRawPointer?,
                                         _ attributes: UnsafeRawPointer?,
                                         _ out: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard let out else { return cvInvalidArgument }
    out.pointee = nil
    guard let baseAddress, width > 0, height > 0, bytesPerRow > 0, height <= Int.max / bytesPerRow else { return cvInvalidArgument }
    let buffer = NSObject(PixelBuffer.objCClass.pointer).newInstance()
    let state = PixelBufferState()
    (state.width, state.height, state.format) = (width, height, format)
    (state.bytes, state.count, state.bytesPerRow) = (baseAddress, bytesPerRow * height, bytesPerRow)
    #if PERRY_COREVIDEO
    let storage = MediaPixelBufferStorage.wrapping(width: width, height: height, format: format, address: baseAddress,
                                                    bytesPerRow: bytesPerRow)
    #endif
    state.release = {
        #if PERRY_COREVIDEO
        storage?.unlock()
        #endif
        releaseCallback?(releaseRefCon, UnsafeRawPointer(baseAddress))
    }
    PixelBuffer.states.set(buffer.objcObject, state)
    _ = ObjCRuntime.retain(buffer.objcObject)
    out.pointee = buffer.objcObject
    return cvSuccess
}

/// void (*CVPixelBufferReleasePlanarBytesCallback)(void *releaseRefCon,
/// const void *dataPtr, size_t dataSize, size_t numberOfPlanes, const void
/// *planeAddresses[]).
public typealias PixelBufferReleasePlanarBytes = @convention(c) (UnsafeMutableRawPointer?, UnsafeRawPointer?, Int, Int,
                                                                 UnsafeMutablePointer<UnsafeRawPointer?>?) -> Void

/// CVReturn CVPixelBufferCreateWithPlanarBytes(CFAllocatorRef, size_t width,
/// size_t height, OSType pixelFormatType, void *dataPtr, size_t dataSize,
/// size_t numberOfPlanes, void *planeBaseAddress[], size_t planeWidth[],
/// size_t planeHeight[], size_t planeBytesPerRow[],
/// CVPixelBufferReleasePlanarBytesCallback, void *releaseRefCon,
/// CFDictionaryRef pixelBufferAttributes, CVPixelBufferRef *): the buffer
/// (+1) over the planes, which there must be some of; else the out
/// parameter is left as it was, as Darwin leaves it.
@c(_CVPixelBufferCreateWithPlanarBytes)
public func CVPixelBufferCreateWithPlanarBytes(_ allocator: UnsafeRawPointer?, _ width: Int, _ height: Int, _ format: UInt32,
                                               _ dataPointer: UnsafeMutableRawPointer?, _ dataSize: Int, _ planeCount: Int,
                                               _ planeBaseAddresses: UnsafePointer<UnsafeMutableRawPointer?>?,
                                               _ planeWidths: UnsafePointer<Int>?, _ planeHeights: UnsafePointer<Int>?,
                                               _ planeBytesPerRow: UnsafePointer<Int>?,
                                               _ releaseCallback: PixelBufferReleasePlanarBytes?, _ releaseRefCon: UnsafeMutableRawPointer?,
                                               _ attributes: UnsafeRawPointer?,
                                               _ out: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard let out, width > 0, height > 0, planeCount > 0, let planeBaseAddresses, let planeWidths, let planeHeights, let planeBytesPerRow
    else { return cvInvalidArgument }
    let planes = (0..<planeCount).map {
        PixelBufferPlane(bytes: planeBaseAddresses[$0], width: planeWidths[$0], height: planeHeights[$0], bytesPerRow: planeBytesPerRow[$0])
    }
    let buffer = NSObject(PixelBuffer.objCClass.pointer).newInstance()
    let state = PixelBufferState()
    (state.width, state.height, state.format, state.planes) = (width, height, format, planes)
    (state.bytes, state.count) = (dataPointer, dataPointer == nil ? 0 : dataSize)
    #if PERRY_COREVIDEO
    let mediaPlanes = planes.compactMap { plane -> MediaPixelBufferStorage.Plane? in
        guard let address = plane.bytes else { return nil }
        return .init(address: address, width: plane.width, height: plane.height, bytesPerRow: plane.bytesPerRow)
    }
    let storage = mediaPlanes.count == planes.count
        ? MediaPixelBufferStorage.wrapping(width: width, height: height, format: format, data: dataPointer, size: dataSize,
                                           planes: mediaPlanes) : nil
    #endif
    state.release = {
        #if PERRY_COREVIDEO
        storage?.unlock()
        #endif
        guard let releaseCallback else { return }
        // The callback is given the plane addresses as the program gave them.
        var addresses = planes.map { UnsafeRawPointer($0.bytes) }
        addresses.withUnsafeMutableBufferPointer {
            releaseCallback(releaseRefCon, UnsafeRawPointer(dataPointer), dataSize, planeCount, $0.baseAddress)
        }
    }
    PixelBuffer.states.set(buffer.objcObject, state)
    _ = ObjCRuntime.retain(buffer.objcObject)
    out.pointee = buffer.objcObject
    return cvSuccess
}

/// kCVImageBufferChromaLocationTopFieldKey and BottomFieldKey, and the
/// sitings they take, with Darwin's values.
@ObjCConstants
enum ChromaLocations {
    static let kCVImageBufferChromaLocationTopFieldKey = "CVImageBufferChromaLocationTopField"
    static let kCVImageBufferChromaLocationBottomFieldKey = "CVImageBufferChromaLocationBottomField"
    static let kCVImageBufferChromaLocation_Left = "Left"
    static let kCVImageBufferChromaLocation_Center = "Center"
    static let kCVImageBufferChromaLocation_TopLeft = "TopLeft"
    static let kCVImageBufferChromaLocation_Top = "Top"
    static let kCVImageBufferChromaLocation_BottomLeft = "BottomLeft"
    static let kCVImageBufferChromaLocation_Bottom = "Bottom"
    static let kCVImageBufferChromaLocation_DV420 = "DV 4:2:0"
}

@ObjCConstants
enum PixelFormatDescriptionKeys {
    static let kCVPixelFormatCGImageCompatibility = "CGImageCompatibility"
    static let kCVPixelFormatCGBitmapInfo = "CGBitmapInfo"
    static let kCVPixelFormatBlockWidth = "BlockWidth"
    static let kCVPixelFormatBitsPerBlock = "BitsPerBlock"
}

private let formatLock = Lock()
nonisolated(unsafe) private var registeredFormats: [UInt32: NSObject] = [:]

@c(_CVPixelFormatDescriptionRegisterDescriptionWithPixelFormatType)
public func CVPixelFormatDescriptionRegisterDescriptionWithPixelFormatType(_ description: UnsafeMutableRawPointer?, _ format: UInt32) {
    guard let copy = FormatValues.copy(description) else { return }
    formatLock.withLock { registeredFormats[format] = copy }
}

@c(_CVPixelFormatDescriptionCreateWithPixelFormatType)
public func CVPixelFormatDescriptionCreateWithPixelFormatType(_ allocator: UnsafeRawPointer?, _ format: UInt32)
    -> UnsafeMutableRawPointer? {
    if let registered = formatLock.withLock({ registeredFormats[format] }) {
        return registered.objCOwnedReturnValue()
    }
    let bitmapInfo: Int
    switch format {
    case 32: bitmapInfo = 2 | (4 << 12) // 32ARGB, premultiplied first, 32-bit big endian
    case PixelBuffer.bgra: bitmapInfo = 2 | (2 << 12) // 32BGRA, premultiplied first, 32-bit little endian
    default: return nil
    }
    let description = FormatValues.dictionary()
    description.sendSetFormatValue(FormatValues.boolean(true), forKey: "CGImageCompatibility")
    description.sendSetFormatValue(FormatValues.number(bitmapInfo), forKey: "CGBitmapInfo")
    description.sendSetFormatValue(FormatValues.number(1), forKey: "BlockWidth")
    description.sendSetFormatValue(FormatValues.number(32), forKey: "BitsPerBlock")
    return description.objCOwnedReturnValue()
}

@c(_CVImageBufferGetColorSpace)
public func CVImageBufferGetColorSpace(_ buffer: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    CVBufferGetAttachment(buffer, "CGColorSpace".objCArgument(), nil)
}

// Type IDs still distinguish the legacy OpenGL object kinds when an image
// consumer also accepts CPU pixel buffers.
@c(_CVOpenGLTextureGetTypeID)
public func CVOpenGLTextureGetTypeID() -> UInt { 0x4356_0002 }

@c(_CVOpenGLBufferGetTypeID)
public func CVOpenGLBufferGetTypeID() -> UInt { 0x4356_0003 }

@DarwinC("_CVImageBufferGetEncodedSize")
public func CVImageBufferGetEncodedSize(_ buffer: UnsafeMutableRawPointer?) -> CGSize {
    guard let state = PixelBuffer.states[buffer] else { return CGSize(width: 0, height: 0) }
    return CGSize(width: .init(state.width), height: .init(state.height))
}

@c(_CVImageBufferHasCleanRect)
public func CVImageBufferHasCleanRect(_ buffer: UnsafeMutableRawPointer?) -> Bool {
    CVBufferGetAttachment(buffer, "CVCleanAperture".objCArgument(), nil) != nil
}

@c(_CVImageBufferGetCleanRect)
public func CVImageBufferGetCleanRect(_ buffer: UnsafeMutableRawPointer?) -> CGRect {
    let size = CVImageBufferGetEncodedSize(buffer)
    guard let aperture = CVBufferGetAttachment(buffer, "CVCleanAperture".objCArgument(), nil) else {
        return CGRect(origin: CGPoint(x: 0, y: 0), size: size)
    }
    let dictionary = NSObject(aperture)
    let width = dictionary.sendFormatValue(forKey: "Width")?.sendFormatDouble() ?? Double(size.width)
    let height = dictionary.sendFormatValue(forKey: "Height")?.sendFormatDouble() ?? Double(size.height)
    let horizontal = dictionary.sendFormatValue(forKey: "HorizontalOffset")?.sendFormatDouble() ?? 0
    let vertical = dictionary.sendFormatValue(forKey: "VerticalOffset")?.sendFormatDouble() ?? 0
    let x = (Double(size.width) - width) / 2 + horizontal
    let y = (Double(size.height) - height) / 2 + vertical
    return CGRect(origin: CGPoint(x: .init(x), y: .init(y)), size: CGSize(width: .init(width), height: .init(height)))
}

@c(_CVImageBufferIsFlipped)
public func CVImageBufferIsFlipped(_ buffer: UnsafeMutableRawPointer?) -> Bool { false }

extension NSObject {
    @ObjCMethod("containsObject:") fileprivate func containsPixelBufferFormat(_ value: NSObject) -> Bool
    @ObjCMethod("boolValue") fileprivate func pixelBufferAttributeIsSet() -> Bool
}

@c(_CVPixelBufferIsCompatibleWithAttributes)
public func CVPixelBufferIsCompatibleWithAttributes(_ buffer: UnsafeMutableRawPointer?,
                                                    _ attributes: UnsafeMutableRawPointer?) -> Bool {
    guard let state = PixelBuffer.states[buffer] else { return false }
    guard let attributes else { return true }
    let requirements = NSObject(attributes)
    if let width = requirements.sendPixelBufferAttribute(forKey: "Width")?.sendPixelBufferInteger(), width != state.width {
        return false
    }
    if let height = requirements.sendPixelBufferAttribute(forKey: "Height")?.sendPixelBufferInteger(), height != state.height {
        return false
    }
    if let alignment = requirements.sendPixelBufferAttribute(forKey: "BytesPerRowAlignment")?.sendPixelBufferInteger(),
       alignment > 0, state.rowBytes % alignment != 0 { return false }
    if requirements.sendPixelBufferAttribute(forKey: "IOSurfaceProperties") != nil && state.surface == nil { return false }
    if let formats = requirements.sendPixelBufferAttribute(forKey: "PixelFormatType") {
        if formats.responds(to: "containsObject:") {
            if !formats.containsPixelBufferFormat(FormatValues.number(Int(Int32(bitPattern: state.format)))) { return false }
        } else if !formats.responds(to: "integerValue") ||
                    UInt32(truncatingIfNeeded: formats.sendPixelBufferInteger()) != state.format {
            return false
        }
    }
    let rgb = state.format == 32 || state.format == PixelBuffer.bgra
    return rgb || (requirements.sendPixelBufferAttribute(forKey: "CGImageCompatibility")?.pixelBufferAttributeIsSet() != true &&
                   requirements.sendPixelBufferAttribute(forKey: "CGBitmapContextCompatibility")?.pixelBufferAttributeIsSet() != true)
}

@c(_CVOpenGLBufferRelease)
public func CVOpenGLBufferRelease(_ buffer: UnsafeMutableRawPointer?) {
    CVBufferRelease(buffer)
}

@c(_CVPixelBufferCreateFromCVImageBufferRef)
public func CVPixelBufferCreateFromCVImageBufferRef(_ allocator: UnsafeRawPointer?, _ image: UnsafeMutableRawPointer?,
                                                    _ result: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard let result else { return cvInvalidArgument }
    result.pointee = nil
    guard let image, PixelBuffer.states[image] != nil else { return cvInvalidArgument }
    result.pointee = CVPixelBufferRetain(image)
    return cvSuccess
}

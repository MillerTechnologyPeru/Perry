import CPerryMedia
import Glibc
import PerryObjCInterop

// AVPlayerItemVideoOutput and CoreVideo: a player item's frames as pixel
// buffers, for a program that draws the video itself, as an engine does to
// put a movie on a texture. The output takes the newest frame GStreamer
// has decoded when the program asks whether there is one; the frame is
// copied into a pixel buffer, 32-bit BGRA, top row first, whatever
// attributes were asked for.
//
// A pixel buffer is made into an OpenGL ES texture through a texture
// cache, as on iOS, where the texture shares the buffer's memory: here the
// pixels are uploaded to a new texture, in the context current on the
// calling thread, each time one is made. A Metal texture is made the same
// way: a new texture of the cache's device, with the buffer's pixels where
// they are four bytes each as the texture's are.

// MARK: - Pixel buffers

/// A plane of a planar buffer: its memory, of rows bytesPerRow apart.
struct PixelBufferPlane {
    var bytes: UnsafeMutableRawPointer?
    var width = 0
    var height = 0
    var bytesPerRow = 0
}

final class PixelBufferState {
    var width = 0
    var height = 0
    var format: UInt32 = PixelBuffer.bgra
    var bytes: UnsafeMutableRawPointer?
    var count = 0
    /// The rows' stride, when it isn't four bytes a pixel: a buffer made
    /// over the program's own memory (CVPixelBufferCreateWithBytes).
    var bytesPerRow = 0
    /// Hands the program's memory back, in place of keeping it.
    var release: (() -> Void)?
    /// A planar buffer's planes; a buffer that isn't planar has none, its
    /// pixels being at bytes.
    var planes: [PixelBufferPlane] = []
    /// The IOSurface whose memory the buffer is (CVPixelBufferCreateWithIOSurface).
    var surface: UnsafeMutableRawPointer?
    /// The pool the buffer was made from, which counts it while it lasts.
    var pool: PixelBufferPoolState?
    let attachments = BufferAttachments()

    /// A planar buffer's description of its planes is bytes; it is rows of
    /// the height, as Darwin divides it.
    var rowBytes: Int {
        guard planes.isEmpty else { return bytesPerRow > 0 ? bytesPerRow : (height > 0 ? count / height : 0) }
        return bytesPerRow > 0 ? bytesPerRow : width * 4
    }

    /// The plane's, for a planar buffer; a buffer that isn't planar is its
    /// own plane 0.
    func plane(_ index: Int) -> PixelBufferPlane? {
        #if PERRY_COREVIDEO
        return planes.indices.contains(index) ? planes[index] : nil
        #else
        guard !planes.isEmpty else { return index == 0 ? PixelBufferPlane(bytes: bytes, width: width, height: height, bytesPerRow: rowBytes) : nil }
        return planes.indices.contains(index) ? planes[index] : nil
        #endif
    }

    deinit {
        pool?.returned()
        if let release {
            release()
        } else if let bytes {
            PixelBuffer.recycle(bytes, count: count)
        }
    }
}

/// A CVPixelBuffer: an object, as it is retained and released as any
/// CoreFoundation one.
@ObjCClass("__PerryCVPixelBuffer")
open class PixelBuffer: NSObject {
    static let states = StateTable<PixelBufferState>()
    /// kCVPixelFormatType_32BGRA.
    static let bgra: UInt32 = 0x4247_5241

    // A movie's frames are all one size and come and go many times a
    // second: their memory is kept to be used again.
    nonisolated(unsafe) private static var spare: [(bytes: UnsafeMutableRawPointer, count: Int)] = []
    private static let spareLock = Lock()

    static func recycle(_ bytes: UnsafeMutableRawPointer, count: Int) {
        let kept = spareLock.withLock { () -> Bool in
            guard spare.count < 4 else { return false }
            spare.append((bytes, count))
            return true
        }
        if !kept { free(bytes) }
    }

    private static func memory(count: Int) -> UnsafeMutableRawPointer? {
        let reused = spareLock.withLock { () -> UnsafeMutableRawPointer? in
            guard let index = spare.firstIndex(where: { $0.count == count }) else {
                // Another size of frame now: the old ones' memory goes.
                for other in spare { free(other.bytes) }
                spare.removeAll()
                return nil
            }
            return spare.remove(at: index).bytes
        }
        return reused ?? malloc(max(count, 1))
    }

    /// A buffer of the given format, or nil if it cannot be allocated.
    static func make(width: Int, height: Int, format: UInt32, rowAlignment: Int? = nil) -> PixelBuffer? {
        #if PERRY_COREVIDEO
        guard let storage = MediaPixelBufferStorage.make(width: width, height: height, format: format, rowAlignment: rowAlignment) else { return nil }
        return make(storage: storage, width: width, height: height, format: format)
        #else
        guard width > 0, height > 0, let bytes = memory(count: width * height * 4) else { return nil }
        let buffer = NSObject(objCClass.pointer).newInstance().unsafeCast(to: PixelBuffer.self)
        let state = PixelBufferState()
        (state.width, state.height, state.format, state.bytes, state.count) = (width, height, format, bytes, width * height * 4)
        states.set(buffer.objcObject, state)
        return buffer
        #endif
    }

    #if PERRY_COREVIDEO
    static func make(storage: MediaPixelBufferStorage, width: Int, height: Int, format: UInt32) -> PixelBuffer {
        let buffer = NSObject(objCClass.pointer).newInstance().unsafeCast(to: PixelBuffer.self)
        let state = PixelBufferState()
        (state.width, state.height, state.format) = (width, height, format)
        (state.bytes, state.count, state.bytesPerRow) = (storage.address, storage.dataSize, storage.bytesPerRow)
        state.planes = storage.planes.map {
            PixelBufferPlane(bytes: $0.address, width: $0.width, height: $0.height, bytesPerRow: $0.bytesPerRow)
        }
        // The native buffer stays locked until the Darwin object is released.
        state.release = { withExtendedLifetime(storage) {} }
        states.set(buffer.objcObject, state)
        return buffer
    }
    #endif

    func copyPackedFrame(from source: UnsafeRawPointer, count: Int, swappingRedAndBlue: Bool = false) -> Bool {
        guard let state = Self.states[objcObject], state.format == Self.bgra, let destination = state.bytes else { return false }
        return PackedPixelFrame.copy(from: source, count: count, to: destination, capacity: state.count,
                                     width: state.width, height: state.height, bytesPerRow: state.rowBytes,
                                     swappingRedAndBlue: swappingRedAndBlue)
    }

    @ObjCMethod("_cfTypeID") func cfTypeID() -> UInt { MediaTypeIDs.pixelBuffer }

    @ObjCMethod("dealloc")
    func dealloc() {
        PixelBuffer.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: PixelBuffer.objCClass.pointer)
    }
}

private let cvSuccess: Int32 = 0, cvError: Int32 = -6660, cvInvalidArgument: Int32 = -6661, cvAllocationFailed: Int32 = -6662

@c(_CVPixelBufferCreateResolvedAttributesDictionary)
public func CVPixelBufferCreateResolvedAttributesDictionary(_ allocator: UnsafeRawPointer?,
    _ dictionaries: UnsafeMutableRawPointer?, _ out: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard let out else { return cvInvalidArgument }
    out.pointee = nil
    guard let dictionaries, ObjCRuntime.isKind(dictionaries, of: NSArray.objCClass.pointer) else { return cvInvalidArgument }
    let inputs = NSArray(dictionaries)
    let dictionaryClass = ObjCClass(named: "NSDictionary").pointer
    let merged = NSObject(ObjCClass(named: "NSMutableDictionary").pointer).newInstance()
    for index in 0..<inputs.sendAttachmentCount() {
        guard let input = inputs.sendAttachmentKey(at: index), ObjCRuntime.isKind(input, of: dictionaryClass) else {
            return cvInvalidArgument
        }
        let dictionary = NSObject(input)
        let keys = dictionary.sendAttachmentKeys()
        for offset in 0..<keys.sendAttachmentCount() {
            guard let key = keys.sendAttachmentKey(at: offset), let value = dictionary.sendAttachment(forKey: key) else { continue }
            if let previous = merged.sendAttachment(forKey: key), !NSObject(previous).equalPixelBufferAttribute(value) {
                return -6682  // kCVReturnInvalidPixelBufferAttributes
            }
            merged.sendSetAttachment(value, forKey: key)
        }
    }
    guard let result = merged.sendCopyAttachments() else { return cvAllocationFailed }
    out.pointee = result
    return cvSuccess
}

extension NSObject {
    @ObjCMethod("isEqual:") fileprivate func equalPixelBufferAttribute(_ object: UnsafeMutableRawPointer) -> Bool
}

@c(_CVPixelBufferCreate)
public func CVPixelBufferCreate(_ allocator: UnsafeRawPointer?, _ width: Int, _ height: Int, _ format: UInt32, _ attributes: UnsafeRawPointer?,
                                _ out: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard let out else { return cvInvalidArgument }
    out.pointee = nil
    #if PERRY_COREVIDEO
    let alignment = attributes.flatMap {
        NSObject(UnsafeMutableRawPointer(mutating: $0)).sendPixelBufferAttribute(forKey: "BytesPerRowAlignment")?.sendPixelBufferInteger()
    }
    #else
    let alignment: Int? = nil
    #endif
    guard let buffer = PixelBuffer.make(width: width, height: height, format: format, rowAlignment: alignment) else { return cvAllocationFailed }
    _ = ObjCRuntime.retain(buffer.objcObject)
    out.pointee = buffer.objcObject
    return cvSuccess
}

@c(_CVPixelBufferGetWidth) public func CVPixelBufferGetWidth(_ buffer: UnsafeMutableRawPointer?) -> Int { PixelBuffer.states[buffer]?.width ?? 0 }
@c(_CVPixelBufferGetHeight) public func CVPixelBufferGetHeight(_ buffer: UnsafeMutableRawPointer?) -> Int { PixelBuffer.states[buffer]?.height ?? 0 }
@c(_CVPixelBufferGetBytesPerRow) public func CVPixelBufferGetBytesPerRow(_ buffer: UnsafeMutableRawPointer?) -> Int {
    PixelBuffer.states[buffer]?.rowBytes ?? 0
}
@c(_CVPixelBufferGetDataSize) public func CVPixelBufferGetDataSize(_ buffer: UnsafeMutableRawPointer?) -> Int { PixelBuffer.states[buffer]?.count ?? 0 }
@c(_CVPixelBufferGetPixelFormatType) public func CVPixelBufferGetPixelFormatType(_ buffer: UnsafeMutableRawPointer?) -> UInt32 {
    PixelBuffer.states[buffer]?.format ?? 0
}
@c(_CVPixelBufferGetBaseAddress) public func CVPixelBufferGetBaseAddress(_ buffer: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    PixelBuffer.states[buffer]?.bytes
}
// A planar buffer's planes are its own; a buffer that isn't planar is its
// own plane 0, and has no others.
@c(_CVPixelBufferGetWidthOfPlane) public func CVPixelBufferGetWidthOfPlane(_ buffer: UnsafeMutableRawPointer?, _ plane: Int) -> Int {
    PixelBuffer.states[buffer]?.plane(plane)?.width ?? 0
}
@c(_CVPixelBufferGetHeightOfPlane) public func CVPixelBufferGetHeightOfPlane(_ buffer: UnsafeMutableRawPointer?, _ plane: Int) -> Int {
    PixelBuffer.states[buffer]?.plane(plane)?.height ?? 0
}
@c(_CVPixelBufferGetBytesPerRowOfPlane) public func CVPixelBufferGetBytesPerRowOfPlane(_ buffer: UnsafeMutableRawPointer?, _ plane: Int) -> Int {
    PixelBuffer.states[buffer]?.plane(plane)?.bytesPerRow ?? 0
}
@c(_CVPixelBufferGetBaseAddressOfPlane)
public func CVPixelBufferGetBaseAddressOfPlane(_ buffer: UnsafeMutableRawPointer?, _ plane: Int) -> UnsafeMutableRawPointer? {
    PixelBuffer.states[buffer]?.plane(plane)?.bytes
}

@c(_CVPixelBufferIsPlanar) public func CVPixelBufferIsPlanar(_ buffer: UnsafeMutableRawPointer?) -> UInt8 {
    PixelBuffer.states[buffer]?.planes.isEmpty == false ? 1 : 0
}
@c(_CVPixelBufferGetPlaneCount) public func CVPixelBufferGetPlaneCount(_ buffer: UnsafeMutableRawPointer?) -> Int {
    PixelBuffer.states[buffer]?.planes.count ?? 0
}
/// The memory is the buffer's own, there whether locked or not.
@c(_CVPixelBufferLockBaseAddress) public func CVPixelBufferLockBaseAddress(_ buffer: UnsafeMutableRawPointer?, _ flags: UInt64) -> Int32 {
    PixelBuffer.states[buffer] == nil ? cvInvalidArgument : cvSuccess
}
@c(_CVPixelBufferUnlockBaseAddress) public func CVPixelBufferUnlockBaseAddress(_ buffer: UnsafeMutableRawPointer?, _ flags: UInt64) -> Int32 {
    PixelBuffer.states[buffer] == nil ? cvInvalidArgument : cvSuccess
}
@c(_CVPixelBufferGetIOSurface) public func CVPixelBufferGetIOSurface(_ buffer: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    PixelBuffer.states[buffer]?.surface
}

@c(_CVPixelBufferRetain) public func CVPixelBufferRetain(_ buffer: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    if let buffer { _ = ObjCRuntime.retain(buffer) }
    return buffer
}
@c(_CVPixelBufferRelease) public func CVPixelBufferRelease(_ buffer: UnsafeMutableRawPointer?) {
    if let buffer { ObjCRuntime.release(buffer) }
}
@c(_CVBufferRetain) public func CVBufferRetain(_ buffer: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? { CVPixelBufferRetain(buffer) }
@c(_CVBufferRelease) public func CVBufferRelease(_ buffer: UnsafeMutableRawPointer?) { CVPixelBufferRelease(buffer) }

@ObjCConstants
enum CoreVideoConstants {
    static let kCVPixelBufferPixelFormatTypeKey = "PixelFormatType"
    static let kCVPixelBufferWidthKey = "Width"
    static let kCVPixelBufferHeightKey = "Height"
    static let kCVPixelBufferBytesPerRowAlignmentKey = "BytesPerRowAlignment"
    static let kCVPixelBufferIOSurfacePropertiesKey = "IOSurfaceProperties"
    static let kCVPixelBufferOpenGLESCompatibilityKey = "OpenGLESCompatibility"
    static let kCVPixelBufferOpenGLCompatibilityKey = "OpenGLCompatibility"
    static let kCVPixelBufferMetalCompatibilityKey = "MetalCompatibility"
    static let kCVPixelBufferCGImageCompatibilityKey = "CGImageCompatibility"
    static let kCVPixelBufferCGBitmapContextCompatibilityKey = "CGBitmapContextCompatibility"
}

// MARK: - OpenGL ES textures

/// The program's own OpenGL ES functions, found when a texture is first
/// made: UIKit's provider has them, entered as the program enters them, so
/// the calling thread has its context.
enum VideoGL {
    typealias Lookup = @convention(c) (UnsafePointer<CChar>?, UnsafePointer<CChar>?) -> UnsafeMutableRawPointer?
    typealias Names = @convention(c) (Int32, UnsafeMutablePointer<UInt32>?) -> Void
    typealias Bind = @convention(c) (UInt32, UInt32) -> Void
    typealias Parameter = @convention(c) (UInt32, UInt32, Int32) -> Void
    typealias Image = @convention(c) (UInt32, Int32, Int32, Int32, Int32, Int32, UInt32, UInt32, UnsafeRawPointer?) -> Void
    typealias GetInteger = @convention(c) (UInt32, UnsafeMutablePointer<Int32>?) -> Void

    nonisolated(unsafe) static var lookup: Lookup?
    nonisolated(unsafe) static var genTextures: Names?
    nonisolated(unsafe) static var deleteTextures: Names?
    nonisolated(unsafe) static var bindTexture: Bind?
    nonisolated(unsafe) static var texParameteri: Parameter?
    nonisolated(unsafe) static var texImage2D: Image?
    nonisolated(unsafe) static var getIntegerv: GetInteger?
    nonisolated(unsafe) private static var loaded = false
    private static let lock = Lock()

    static func load() -> Bool {
        lock.withLock {
            if !loaded, let lookup {
                loaded = true
                func find<T>(_ name: String, _: T.Type) -> T? {
                    "/System/Library/Frameworks/OpenGLES.framework/OpenGLES".withCString { library in
                        name.withCString { lookup(library, $0) }
                    }.map { unsafeBitCast($0, to: T.self) }
                }
                genTextures = find("_glGenTextures", Names.self)
                deleteTextures = find("_glDeleteTextures", Names.self)
                bindTexture = find("_glBindTexture", Bind.self)
                texParameteri = find("_glTexParameteri", Parameter.self)
                texImage2D = find("_glTexImage2D", Image.self)
                getIntegerv = find("_glGetIntegerv", GetInteger.self)
            }
            return genTextures != nil && deleteTextures != nil && bindTexture != nil && texParameteri != nil && texImage2D != nil
                && getIntegerv != nil
        }
    }
}

final class TextureState {
    var name: UInt32 = 0
    var target: UInt32 = 0x0DE1

    /// The texture goes with the last reference to it, which a program
    /// drops on the thread it draws from.
    deinit {
        guard name != 0, let delete = VideoGL.deleteTextures else { return }
        var name = name
        delete(1, &name)
    }
}

@ObjCClass("__PerryCVOpenGLESTexture")
open class VideoTexture: NSObject {
    static let states = StateTable<TextureState>()

    @ObjCMethod("dealloc")
    func dealloc() {
        VideoTexture.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: VideoTexture.objCClass.pointer)
    }
}

/// A texture cache keeps nothing: each texture is made new.
@ObjCClass("__PerryCVOpenGLESTextureCache")
open class VideoTextureCache: NSObject {
}

@c(_CVOpenGLESTextureCacheCreate)
public func CVOpenGLESTextureCacheCreate(_ allocator: UnsafeRawPointer?, _ cacheAttributes: UnsafeRawPointer?, _ context: UnsafeRawPointer?,
                                         _ textureAttributes: UnsafeRawPointer?, _ out: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard let out else { return cvInvalidArgument }
    out.pointee = nil
    guard VideoGL.load() else { return cvError }
    let cache = NSObject(VideoTextureCache.objCClass.pointer).newInstance()
    _ = ObjCRuntime.retain(cache.objcObject)
    out.pointee = cache.objcObject
    return cvSuccess
}

@c(_CVOpenGLESTextureCacheFlush) public func CVOpenGLESTextureCacheFlush(_ cache: UnsafeMutableRawPointer?, _ options: UInt64) {}

/// The buffer's pixels on a new texture, in the format and type asked for
/// (BGRA bytes, for a BGRA buffer). The texture bound before stays bound.
@c(_CVOpenGLESTextureCacheCreateTextureFromImage)
public func CVOpenGLESTextureCacheCreateTextureFromImage(_ allocator: UnsafeRawPointer?, _ cache: UnsafeMutableRawPointer?,
                                                         _ image: UnsafeMutableRawPointer?, _ attributes: UnsafeRawPointer?, _ target: UInt32,
                                                         _ internalFormat: Int32, _ width: Int32, _ height: Int32,
                                                         _ formatAndType: CVTextureFormatAndType, _ planeIndex: Int,
                                                         _ out: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard let out else { return cvInvalidArgument }
    out.pointee = nil
    guard let buffer = PixelBuffer.states[image], let bytes = buffer.bytes, Int(width) <= buffer.width, Int(height) <= buffer.height,
          width > 0, height > 0, buffer.rowBytes >= Int(width) * 4 else { return cvInvalidArgument }
    guard VideoGL.load(), let genTextures = VideoGL.genTextures, let bindTexture = VideoGL.bindTexture,
          let texParameteri = VideoGL.texParameteri, let texImage2D = VideoGL.texImage2D, let getIntegerv = VideoGL.getIntegerv else {
        return cvError
    }
    var name: UInt32 = 0
    genTextures(1, &name)
    guard name != 0 else { return cvError }
    // GL_TEXTURE_BINDING_2D; GL_TEXTURE_MIN_FILTER and MAG to GL_LINEAR,
    // GL_TEXTURE_WRAP_S and T to GL_CLAMP_TO_EDGE, as a texture with one
    // level of any size needs.
    var bound: Int32 = 0
    getIntegerv(0x8069, &bound)
    bindTexture(target, name)
    texParameteri(target, 0x2801, 0x2601)
    texParameteri(target, 0x2800, 0x2601)
    texParameteri(target, 0x2802, 0x812F)
    texParameteri(target, 0x2803, 0x812F)
    // Apple's OpenGL ES takes GL_RGBA as the internal format of GL_BGRA
    // pixels; others want GL_BGRA for both.
    let internalFormat = formatAndType.format == 0x80E1 && internalFormat == 0x1908 ? Int32(0x80E1) : internalFormat
    // Rows that are longer than the texture's (a buffer over the program's
    // own memory, or a texture of part of the buffer) are packed first:
    // OpenGL ES 2 has no row length to unpack with.
    let rowLength = Int(width) * 4
    if buffer.rowBytes == rowLength {
        texImage2D(target, 0, internalFormat, width, height, 0, formatAndType.format, formatAndType.type, UnsafeRawPointer(bytes))
    } else {
        var packed = [UInt8](repeating: 0, count: rowLength * Int(height))
        packed.withUnsafeMutableBytes { rows in
            for row in 0..<Int(height) {
                (rows.baseAddress! + row * rowLength).copyMemory(from: bytes + row * buffer.rowBytes, byteCount: rowLength)
            }
            texImage2D(target, 0, internalFormat, width, height, 0, formatAndType.format, formatAndType.type, UnsafeRawPointer(rows.baseAddress))
        }
    }
    bindTexture(target, UInt32(bitPattern: bound))
    let texture = NSObject(VideoTexture.objCClass.pointer).newInstance()
    let state = TextureState()
    (state.name, state.target) = (name, target)
    VideoTexture.states.set(texture.objcObject, state)
    _ = ObjCRuntime.retain(texture.objcObject)
    out.pointee = texture.objcObject
    return cvSuccess
}

@c(_CVOpenGLESTextureGetName) public func CVOpenGLESTextureGetName(_ texture: UnsafeMutableRawPointer?) -> UInt32 {
    VideoTexture.states[texture]?.name ?? 0
}
@c(_CVOpenGLESTextureGetTarget) public func CVOpenGLESTextureGetTarget(_ texture: UnsafeMutableRawPointer?) -> UInt32 {
    VideoTexture.states[texture]?.target ?? 0x0DE1
}
/// A frame's first row is its top one.
@c(_CVOpenGLESTextureIsFlipped) public func CVOpenGLESTextureIsFlipped(_ texture: UnsafeMutableRawPointer?) -> UInt8 { 1 }

// MARK: - Pixel buffer pools

final class PixelBufferPoolState: @unchecked Sendable {
    var width = 0
    var height = 0
    var format: UInt32 = PixelBuffer.bgra
    #if PERRY_COREVIDEO
    var mediaPool: MediaPixelBufferPool?
    #endif
    private let lock = Lock()
    /// The pool's buffers that are still in use.
    private var outstanding = 0

    /// One more buffer, unless there are already the threshold's.
    func take(threshold: Int?) -> Bool {
        lock.withLock {
            if let threshold, outstanding >= threshold { return false }
            outstanding += 1
            return true
        }
    }

    func returned() { lock.withLock { outstanding -= 1 } }
}

/// A pool of pixel buffers of one size and format. It keeps none itself:
/// buffers' memory is kept to be used again wherever they are made. It
/// counts its buffers while they last, which the allocation threshold a
/// buffer is asked for with limits.
@ObjCClass("__PerryCVPixelBufferPool")
open class PixelBufferPool: NSObject {
    static let states = StateTable<PixelBufferPoolState>()

    @ObjCMethod("dealloc")
    func dealloc() {
        PixelBufferPool.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: PixelBufferPool.objCClass.pointer)
    }
}

extension NSObject {
    @ObjCMethod("objectForKey:") func sendPixelBufferAttribute(forKey key: String) -> NSObject?
    @ObjCMethod("integerValue") func sendPixelBufferInteger() -> Int
    @ObjCMethod("newTextureWithDescriptor:") func sendNewTexture(descriptor: NSObject) -> NSObject?
}

/// The pool's buffers are of the width, height and format the attributes
/// give.
@c(_CVPixelBufferPoolCreate)
public func CVPixelBufferPoolCreate(_ allocator: UnsafeRawPointer?, _ poolAttributes: UnsafeMutableRawPointer?,
                                    _ pixelBufferAttributes: UnsafeMutableRawPointer?,
                                    _ out: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard let out else { return cvInvalidArgument }
    out.pointee = nil
    let attributes = pixelBufferAttributes.map { NSObject($0) }
    let state = PixelBufferPoolState()
    state.width = attributes?.sendPixelBufferAttribute(forKey: "Width")?.sendPixelBufferInteger() ?? 0
    state.height = attributes?.sendPixelBufferAttribute(forKey: "Height")?.sendPixelBufferInteger() ?? 0
    if let format = attributes?.sendPixelBufferAttribute(forKey: "PixelFormatType")?.sendPixelBufferInteger() {
        state.format = UInt32(truncatingIfNeeded: format)
    }
    #if PERRY_COREVIDEO
    let alignment = attributes?.sendPixelBufferAttribute(forKey: "BytesPerRowAlignment")?.sendPixelBufferInteger()
    let minimum = poolAttributes.flatMap { NSObject($0).sendPixelBufferAttribute(forKey: "MinimumBufferCount")?.sendPixelBufferInteger() }
    guard let mediaPool = MediaPixelBufferPool(width: state.width, height: state.height, format: state.format,
                                                rowAlignment: alignment, minimumCount: minimum) else { return -6682 }
    state.mediaPool = mediaPool
    #endif
    let pool = NSObject(PixelBufferPool.objCClass.pointer).newInstance()
    PixelBufferPool.states.set(pool.objcObject, state)
    _ = ObjCRuntime.retain(pool.objcObject)
    out.pointee = pool.objcObject
    return cvSuccess
}

@c(_CVPixelBufferPoolCreatePixelBuffer)
public func CVPixelBufferPoolCreatePixelBuffer(_ allocator: UnsafeRawPointer?, _ pool: UnsafeMutableRawPointer?,
                                               _ out: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard let out else { return cvInvalidArgument }
    out.pointee = nil
    return CVPixelBufferPoolCreatePixelBufferWithAuxAttributes(allocator, pool, nil, out)
}

/// kCVReturnWouldExceedAllocationThreshold.
private let cvWouldExceedAllocationThreshold: Int32 = -6689

/// A buffer of the pool's, unless kCVPixelBufferPoolAllocationThresholdKey
/// gives a number of buffers the pool already has in use.
@c(_CVPixelBufferPoolCreatePixelBufferWithAuxAttributes)
public func CVPixelBufferPoolCreatePixelBufferWithAuxAttributes(_ allocator: UnsafeRawPointer?, _ pool: UnsafeMutableRawPointer?,
                                                                _ auxAttributes: UnsafeMutableRawPointer?,
                                                                _ out: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard let out else { return cvInvalidArgument }
    out.pointee = nil
    guard let state = PixelBufferPool.states[pool] else { return cvInvalidArgument }
    let threshold = auxAttributes.flatMap { NSObject($0).sendPixelBufferAttribute(forKey: "BufferPoolAllocationThreshold")?.sendPixelBufferInteger() }
    guard state.take(threshold: threshold) else { return cvWouldExceedAllocationThreshold }
    #if PERRY_COREVIDEO
    if let storage = state.mediaPool?.makeBuffer() {
        let buffer = PixelBuffer.make(storage: storage, width: state.width, height: state.height, format: state.format)
        _ = ObjCRuntime.retain(buffer.objcObject)
        out.pointee = buffer.objcObject
    }
    let result: Int32 = out.pointee == nil ? cvAllocationFailed : cvSuccess
    #else
    let result = CVPixelBufferCreate(allocator, state.width, state.height, state.format, nil, out)
    #endif
    if let buffer = out.pointee, let made = PixelBuffer.states[buffer] {
        made.pool = state
    } else {
        state.returned()
    }
    return result
}

@ObjCConstants
enum PixelBufferPoolConstants {
    static let kCVPixelBufferPoolMinimumBufferCountKey = "MinimumBufferCount"
    static let kCVPixelBufferPoolMaximumBufferAgeKey = "MaximumBufferAge"
    static let kCVPixelBufferPoolAllocationThresholdKey = "BufferPoolAllocationThreshold"
}

@c(_CVPixelBufferPoolFlush) public func CVPixelBufferPoolFlush(_ pool: UnsafeMutableRawPointer?, _ options: UInt64) {
    #if PERRY_COREVIDEO
    PixelBufferPool.states[pool]?.mediaPool?.flush(flags: options)
    #endif
}
@c(_CVPixelBufferPoolRetain) public func CVPixelBufferPoolRetain(_ pool: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    if let pool { _ = ObjCRuntime.retain(pool) }
    return pool
}
@c(_CVPixelBufferPoolRelease) public func CVPixelBufferPoolRelease(_ pool: UnsafeMutableRawPointer?) {
    if let pool { ObjCRuntime.release(pool) }
}

// MARK: - Metal textures

final class MetalTextureCacheState {
    /// The device the cache's textures are made by.
    var device: NSObject?
}

/// A Metal texture cache, which keeps its device and no textures.
@ObjCClass("__PerryCVMetalTextureCache")
open class MetalTextureCache: NSObject {
    static let states = StateTable<MetalTextureCacheState>()

    @ObjCMethod("dealloc")
    func dealloc() {
        MetalTextureCache.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: MetalTextureCache.objCClass.pointer)
    }
}

final class MetalTextureState {
    var texture: NSObject?
}

/// A CVMetalTexture: the Metal texture made of a pixel buffer.
@ObjCClass("__PerryCVMetalTexture")
open class MetalTexture: NSObject {
    static let states = StateTable<MetalTextureState>()

    @ObjCMethod("dealloc")
    func dealloc() {
        MetalTexture.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: MetalTexture.objCClass.pointer)
    }
}

@ObjCWrapper("MTLTextureDescriptor")
class MetalTextureDescriptor: NSObject {
    @ObjCClassMethod("texture2DDescriptorWithPixelFormat:width:height:mipmapped:")
    static func texture2D(pixelFormat: UInt, width: UInt, height: UInt, mipmapped: Bool) -> MetalTextureDescriptor
}

@c(_CVMetalTextureCacheCreate)
public func CVMetalTextureCacheCreate(_ allocator: UnsafeRawPointer?, _ cacheAttributes: UnsafeRawPointer?, _ device: UnsafeMutableRawPointer?,
                                      _ textureAttributes: UnsafeRawPointer?, _ out: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard let out else { return cvInvalidArgument }
    out.pointee = nil
    guard let device else { return cvInvalidArgument }
    let cache = NSObject(MetalTextureCache.objCClass.pointer).newInstance()
    let state = MetalTextureCacheState()
    state.device = NSObject(device)
    MetalTextureCache.states.set(cache.objcObject, state)
    _ = ObjCRuntime.retain(cache.objcObject)
    out.pointee = cache.objcObject
    return cvSuccess
}

/// The pixels go to the whole of a texture's first level: an MTLRegion is
/// six words, which the call takes by reference on 64-bit ARM and as six
/// arguments on 32-bit.
private func replaceTexture(_ texture: NSObject, width: Int, height: Int, bytes: UnsafeRawPointer, bytesPerRow: Int) {
    let selector = ObjCSelector("replaceRegion:mipmapLevel:withBytes:bytesPerRow:")
    #if arch(arm64)
    typealias Send = @convention(c) (UnsafeMutableRawPointer?, UnsafeRawPointer?, UnsafeRawPointer, UInt, UnsafeRawPointer?, UInt) -> Void
    var region: (UInt, UInt, UInt, UInt, UInt, UInt) = (0, 0, 0, UInt(width), UInt(height), 1)
    withUnsafeBytes(of: &region) {
        unsafeBitCast(ObjCRuntime.msgSend, to: Send.self)(texture.objcObject, selector.pointer, $0.baseAddress!, 0, bytes, UInt(bytesPerRow))
    }
    #else
    typealias Send = @convention(c) (UnsafeMutableRawPointer?, UnsafeRawPointer?, UInt, UInt, UInt, UInt, UInt, UInt, UInt, UnsafeRawPointer?,
                                     UInt) -> Void
    unsafeBitCast(ObjCRuntime.msgSend, to: Send.self)(texture.objcObject, selector.pointer, 0, 0, 0, UInt(width), UInt(height), 1, 0, bytes,
                                                      UInt(bytesPerRow))
    #endif
}

/// A new texture of the format and size asked for, with the buffer's
/// pixels when they are the texture's size and four bytes each as its
/// format's are (MTLPixelFormat RGBA8 70, 71 and BGRA8 80, 81); otherwise
/// the texture is left as it is made.
@c(_CVMetalTextureCacheCreateTextureFromImage)
public func CVMetalTextureCacheCreateTextureFromImage(_ allocator: UnsafeRawPointer?, _ cache: UnsafeMutableRawPointer?,
                                                      _ image: UnsafeMutableRawPointer?, _ attributes: UnsafeRawPointer?, _ format: UInt,
                                                      _ width: Int, _ height: Int, _ planeIndex: Int,
                                                      _ out: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard let out else { return cvInvalidArgument }
    out.pointee = nil
    guard let device = MetalTextureCache.states[cache]?.device, width > 0, height > 0 else { return cvInvalidArgument }
    let descriptor = MetalTextureDescriptor.texture2D(pixelFormat: format, width: UInt(width), height: UInt(height), mipmapped: false)
    guard let texture = device.sendNewTexture(descriptor: descriptor) else { return cvAllocationFailed }
    if let pixels = PixelBuffer.states[image], let bytes = pixels.bytes, planeIndex == 0, pixels.width == width, pixels.height == height,
       pixels.rowBytes >= width * 4, [70, 71, 80, 81].contains(format) {
        replaceTexture(texture, width: width, height: height, bytes: bytes, bytesPerRow: pixels.rowBytes)
    }
    let made = NSObject(MetalTexture.objCClass.pointer).newInstance()
    let state = MetalTextureState()
    state.texture = texture
    MetalTexture.states.set(made.objcObject, state)
    _ = ObjCRuntime.retain(made.objcObject)
    out.pointee = made.objcObject
    return cvSuccess
}

@c(_CVMetalTextureCacheFlush) public func CVMetalTextureCacheFlush(_ cache: UnsafeRawPointer?, _ options: UInt64) {}
@c(_CVMetalTextureGetTexture) public func CVMetalTextureGetTexture(_ texture: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    MetalTexture.states[texture]?.texture?.objcObject
}
/// The pixels' top row is the texture's first, as Metal has it: not flipped.
@c(_CVMetalTextureIsFlipped) public func CVMetalTextureIsFlipped(_ texture: UnsafeMutableRawPointer?) -> UInt8 { 0 }

// MARK: - AVPlayerItemVideoOutput

final class ItemOutputState {
    /// The item the output was added to; not retained.
    var item: UnsafeMutableRawPointer?
    /// The newest frame, until the program copies it.
    var pending: PixelBuffer?
    let lock = Lock()
    var delegate: UnsafeMutableRawPointer?
    var suppressesPlayerRendering = false
}

@ObjCClass("AVPlayerItemOutput")
open class AVPlayerItemOutput: NSObject {
    static let states = StateTable<ItemOutputState>()

    static func state(for object: UnsafeMutableRawPointer) -> ItemOutputState {
        if let state = states[object] { return state }
        let state = ItemOutputState()
        states.set(object, state)
        return state
    }

    var output: ItemOutputState { AVPlayerItemOutput.state(for: objcObject) }

    @ObjCMethod("dealloc")
    func dealloc() {
        AVPlayerItemOutput.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: AVPlayerItemOutput.objCClass.pointer)
    }

    /// The item's time now, whatever the host's time asked about.
    var itemTime: CMTime {
        guard let item = output.item, AVPlayerItem.states[item] != nil else { return .invalid }
        return AVPlayerItem(item).currentTime()
    }

    @ObjCMethod("itemTimeForHostTime:") func itemTime(forHostTime time: Double) -> CMTime { itemTime }
    @ObjCMethod("itemTimeForMachAbsoluteTime:") func itemTime(forMachAbsoluteTime time: Int64) -> CMTime { itemTime }
    @ObjCMethod("suppressesPlayerRendering") func suppressesPlayerRendering() -> Bool { output.suppressesPlayerRendering }
    @ObjCMethod("setSuppressesPlayerRendering:") func setSuppressesPlayerRendering(_ suppresses: Bool) { output.suppressesPlayerRendering = suppresses }
}

@ObjCClass("AVPlayerItemVideoOutput")
open class AVPlayerItemVideoOutput: AVPlayerItemOutput {
    @ObjCMethod("initWithPixelBufferAttributes:")
    func initialize(pixelBufferAttributes attributes: NSObject?) -> Self {
        _ = output
        return self
    }

    @ObjCMethod("initWithOutputSettings:")
    func initialize(outputSettings settings: NSObject?) -> Self {
        _ = output
        return self
    }

    /// The delegate is kept; it is not told of media data changing, as
    /// frames are there to be asked for while the item plays.
    @ObjCMethod("setDelegate:queue:") func setDelegate(_ delegate: NSObject?, queue: UnsafeMutableRawPointer?) { output.delegate = delegate?.objcObject }
    @ObjCMethod("delegate") func delegate() -> NSObject? { output.delegate.map { NSObject($0) } }
    @ObjCMethod("delegateQueue") func delegateQueue() -> UnsafeMutableRawPointer? { nil }
    @ObjCMethod("requestNotificationOfMediaDataChangeWithAdvanceInterval:") func requestNotificationOfMediaDataChange(withAdvanceInterval interval: Double) {}

    /// Takes the newest frame the item's pipeline has decoded, if there is
    /// one, as the frame waiting to be copied. With the lock held.
    private func pull(_ state: ItemOutputState) {
        guard let item = state.item, AVPlayerItem.states[item] != nil, let pipeline = AVPlayerItem(item).pipeline else { return }
        let swapped = pipeline.format != "BGRA"
        var made: PixelBuffer?
        _ = pipeline.pullFrame { width, height, bytes, count in
            guard let buffer = PixelBuffer.make(width: width, height: height, format: PixelBuffer.bgra),
                  buffer.copyPackedFrame(from: bytes, count: count, swappingRedAndBlue: swapped) else { return }
            made = buffer
        }
        if let made { state.pending = made }
    }

    @ObjCMethod("hasNewPixelBufferForItemTime:")
    func hasNewPixelBuffer(forItemTime time: CMTime) -> Bool {
        let state = output
        return state.lock.withLock {
            pull(state)
            return state.pending != nil
        }
    }

    /// The newest frame, which becomes the caller's; nil when there has
    /// been none since the last one copied.
    @ObjCMethod("copyPixelBufferForItemTime:itemTimeForDisplay:")
    func copyPixelBuffer(forItemTime time: CMTime, itemTimeForDisplay display: UnsafeMutablePointer<CMTime>?) -> PixelBuffer? {
        let state = output
        return state.lock.withLock {
            if state.pending == nil { pull(state) }
            display?.pointee = time
            defer { state.pending = nil }
            return state.pending
        }
    }
}

// MARK: - MediaToolbox

// Audio processing taps, which a program puts on a track to take its
// samples: none can be made, as assets have no audio tracks (their sound
// plays as GStreamer plays it).

@c(_MTAudioProcessingTapCreate)
public func MTAudioProcessingTapCreate(_ allocator: UnsafeRawPointer?, _ callbacks: UnsafeRawPointer?, _ flags: UInt32,
                                       _ out: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    out?.pointee = nil
    return -12780    // kMTAudioProcessingTapError_InvalidArgument
}

@c(_MTAudioProcessingTapGetStorage) public func MTAudioProcessingTapGetStorage(_ tap: UnsafeRawPointer?) -> UnsafeMutableRawPointer? { nil }

@c(_MTAudioProcessingTapGetSourceAudio)
public func MTAudioProcessingTapGetSourceAudio(_ tap: UnsafeRawPointer?, _ frames: Int, _ bufferList: UnsafeMutableRawPointer?,
                                               _ flags: UnsafeMutablePointer<UInt32>?, _ timeRange: UnsafeMutablePointer<CMTimeRange>?,
                                               _ framesOut: UnsafeMutablePointer<Int>?) -> Int32 {
    framesOut?.pointee = 0
    return -12780
}

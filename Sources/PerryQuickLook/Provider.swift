import CPerryGeometry
import Glibc
import PerryInterface
import PerryObjCInterop

// libPerryQuickLook: the provider for QuickLook's thumbnails (QLThumbnail),
// which Electron's nativeImage.createThumbnailFromPath asks for. A file that
// ImageIO reads is its own thumbnail, fitted to the size asked for; Linux
// has no Quick Look generators for other documents, which macOS answers
// with a generic icon, so these have no image. PerryProviderPlugin generates
// the provider's entry points from the module's declarations; this file
// binds libobjc, libdispatch and CoreGraphics (ImageIO's functions are its).

private let libobjc = "/usr/lib/libobjc.A.dylib"
private let libSystem = "/usr/lib/libSystem.B.dylib"
private let coreGraphics = "/System/Library/Frameworks/CoreGraphics.framework/Versions/A/CoreGraphics"

func providerWillStart(_ info: perry_startup_info) -> Bool {
    guard info.version >= 2, let lookup = info.lookup_symbol else { return false }
    func symbol(_ library: String, _ name: String) -> UnsafeMutableRawPointer? {
        library.withCString { library in name.withCString { lookup(library, $0) } }
    }
    guard ObjCRuntime.load({ symbol(libobjc, $0) }) else {
        quickLookFatal("QuickLook needs libPerryobjc, which is missing or incomplete")
    }
    Dispatch.async = symbol(libSystem, "_dispatch_async").map { unsafeBitCast($0, to: Dispatch.Async.self) }
    ImageIO.functions = ImageIO.bind { symbol(coreGraphics, $0) }
    return true
}

func quickLookFatal(_ message: String) -> Never {
    let line = "perry: QuickLook: *** \(message)\n"
    line.withCString { _ = write(2, $0, strlen($0)) }
    abort()
}

/// libdispatch's dispatch_async, which runs a thumbnail's block on its queue.
enum Dispatch {
    typealias Async = @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> Void
    nonisolated(unsafe) static var async: Async?
}

/// ImageIO's functions, in libPerryCoreGraphics; nil without them.
struct ImageIO {
    typealias Ref = UnsafeMutableRawPointer
    typealias SourceCreate = @convention(c) (Ref?, Ref?) -> Ref?
    typealias ImageCreate = @convention(c) (Ref?, Int, Ref?) -> Ref?
    typealias Size = @convention(c) (Ref?) -> Int

    let sourceCreateWithURL: SourceCreate
    let imageCreate: ImageCreate
    let thumbnailCreate: ImageCreate
    let imageWidth: Size, imageHeight: Size

    nonisolated(unsafe) static var functions: ImageIO?

    static func bind(_ lookup: (String) -> UnsafeMutableRawPointer?) -> ImageIO? {
        guard let source = lookup("_CGImageSourceCreateWithURL"), let image = lookup("_CGImageSourceCreateImageAtIndex"),
              let thumbnail = lookup("_CGImageSourceCreateThumbnailAtIndex"),
              let width = lookup("_CGImageGetWidth"), let height = lookup("_CGImageGetHeight") else { return nil }
        return ImageIO(sourceCreateWithURL: unsafeBitCast(source, to: SourceCreate.self),
                       imageCreate: unsafeBitCast(image, to: ImageCreate.self),
                       thumbnailCreate: unsafeBitCast(thumbnail, to: ImageCreate.self),
                       imageWidth: unsafeBitCast(width, to: Size.self), imageHeight: unsafeBitCast(height, to: Size.self))
    }
}

// MARK: - Foundation, as this provider calls it

@ObjCWrapper("NSDictionary")
class NSDictionary: NSObject {
    @ObjCMethod("objectForKey:") func object(forKey key: String) -> NSObject?
}

@ObjCWrapper("NSMutableDictionary")
class NSMutableDictionary: NSObject {
    @ObjCClassMethod("dictionary") static func empty() -> NSMutableDictionary
    @ObjCMethod("setObject:forKey:") func set(_ object: NSObject, forKey key: String)
}

@ObjCWrapper("NSNumber")
class NSNumber: NSObject {
    @ObjCClassMethod("numberWithInteger:") static func make(integer: Int) -> NSNumber
    @ObjCMethod("doubleValue") func doubleValue() -> Double
}

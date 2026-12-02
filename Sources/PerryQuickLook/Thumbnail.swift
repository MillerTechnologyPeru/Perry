import CPerryGeometry
import PerryObjCInterop

// QLThumbnailRef: the thumbnail of a file, made when it is created, as on a
// Mac, where the image is there before the completion block runs. The image
// is the file's own, fitted into the size asked for times the scale factor
// option, never enlarged; there is none for a file ImageIO does not read.

enum ThumbnailTypes {
    static let thumbnail: UInt = 0x514C_0001
}

@ObjCClass("__QLThumbnail")
final class QLThumbnail: NSObject {
    var url: NSObject?
    var size = CGSize(width: 0, height: 0)
    var options: NSObject?
    var image: UnsafeMutableRawPointer?
    var cancelled = false

    @ObjCMethod("init") public required override init() { super.init() }

    deinit {
        if let url { ObjCRuntime.release(url.objcObject) }
        if let options { ObjCRuntime.release(options.objcObject) }
        if let image { ObjCRuntime.release(image) }
    }

    @ObjCMethod("_cfTypeID") func cfTypeID() -> UInt { ThumbnailTypes.thumbnail }

    /// The file's image, fitted into the box; nil if there is none.
    static func render(_ url: UnsafeMutableRawPointer, box: CGSize) -> UnsafeMutableRawPointer? {
        guard let imageIO = ImageIO.functions, box.width >= 1, box.height >= 1,
              let source = imageIO.sourceCreateWithURL(url, nil) else { return nil }
        defer { ObjCRuntime.release(source) }
        guard let image = imageIO.imageCreate(source, 0, nil) else { return nil }
        let width = Double(imageIO.imageWidth(image)), height = Double(imageIO.imageHeight(image))
        guard width > 0, height > 0 else {
            ObjCRuntime.release(image)
            return nil
        }
        let fit = min(1, Double(box.width) / width, Double(box.height) / height)
        guard fit < 1 else { return image }
        ObjCRuntime.release(image)
        let options = NSMutableDictionary.empty()
        options.set(NSNumber.make(integer: max(1, Int((max(width, height) * fit).rounded()))), forKey: "kCGImageSourceThumbnailMaxPixelSize")
        return imageIO.thumbnailCreate(source, 0, options.objcObject)
    }
}

@c(_QLThumbnailGetTypeID) public func QLThumbnailGetTypeID() -> UInt { ThumbnailTypes.thumbnail }

/// A new thumbnail (+1) of the file at the URL, no more than the size
/// asked for; nil without a URL.
@c(_QLThumbnailCreate)
public func QLThumbnailCreate(_ allocator: UnsafeRawPointer?, _ url: UnsafeMutableRawPointer?, _ size: CGSize,
                              _ options: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    guard let url else { return nil }
    let thumbnail = QLThumbnail()
    thumbnail.url = NSObject(ObjCRuntime.retain(url)!)
    thumbnail.size = size
    var scale = 1.0
    if let options {
        thumbnail.options = NSObject(ObjCRuntime.retain(options)!)
        if let factor = NSDictionary(objCArgument: options).object(forKey: "QLThumbnailOptionScaleFactor")?.as(NSNumber.self) {
            scale = factor.doubleValue()
        }
    }
    thumbnail.image = QLThumbnail.render(url, box: CGSize(width: size.width * scale, height: size.height * scale))
    return thumbnail.objCOwnedReturnValue()
}

@c(_QLThumbnailCopyDocumentURL)
public func QLThumbnailCopyDocumentURL(_ thumbnail: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    thumbnail.flatMap { NSObject(objCArgument: $0).unsafeCast(to: QLThumbnail.self).url?.objCOwnedReturnValue() }
}

@c(_QLThumbnailGetMaximumSize)
public func QLThumbnailGetMaximumSize(_ thumbnail: UnsafeMutableRawPointer?) -> CGSize {
    thumbnail.map { NSObject(objCArgument: $0).unsafeCast(to: QLThumbnail.self).size } ?? CGSize(width: 0, height: 0)
}

@c(_QLThumbnailCopyOptions)
public func QLThumbnailCopyOptions(_ thumbnail: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    thumbnail.flatMap { NSObject(objCArgument: $0).unsafeCast(to: QLThumbnail.self).options?.objCOwnedReturnValue() }
}

/// Runs the block on the queue; the image is already made.
@c(_QLThumbnailDispatchAsync)
public func QLThumbnailDispatchAsync(_ thumbnail: UnsafeMutableRawPointer?, _ queue: UnsafeMutableRawPointer?, _ block: UnsafeMutableRawPointer?) {
    guard let queue, let block else { return }
    Dispatch.async?(queue, block)
}

/// The image (+1), or nil if there is none.
@c(_QLThumbnailCopyImage)
public func QLThumbnailCopyImage(_ thumbnail: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    thumbnail.flatMap { NSObject(objCArgument: $0).unsafeCast(to: QLThumbnail.self).image.flatMap { ObjCRuntime.retain($0) } }
}

/// The part of the image that has content: not given.
@c(_QLThumbnailGetContentRect)
public func QLThumbnailGetContentRect(_ thumbnail: UnsafeMutableRawPointer?) -> CGRect {
    CGRect(origin: CGPoint(x: 0, y: 0), size: CGSize(width: 0, height: 0))
}

@c(_QLThumbnailCancel)
public func QLThumbnailCancel(_ thumbnail: UnsafeMutableRawPointer?) {
    thumbnail.map { NSObject(objCArgument: $0).unsafeCast(to: QLThumbnail.self).cancelled = true }
}

@c(_QLThumbnailIsCancelled)
public func QLThumbnailIsCancelled(_ thumbnail: UnsafeMutableRawPointer?) -> Bool {
    thumbnail.map { NSObject(objCArgument: $0).unsafeCast(to: QLThumbnail.self).cancelled } ?? false
}

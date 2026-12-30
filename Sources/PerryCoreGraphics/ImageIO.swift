import CPerryImageIO
import Glibc
import PerryObjCInterop

// ImageIO: image sources read PNG, JPEG, GIF, WebP, HEIF, TIFF, BMP and ICO
// through the codecs in CPerryImageIO; image destinations write PNG, JPEG and
// GIF.
// Sources decode when first asked about an image; images with alpha come
// out premultiplied (RGBA), opaque JPEGs as RGBX, as on iOS.

enum ImageTypes {
    static let png = "public.png", jpeg = "public.jpeg", gif = "com.compuserve.gif", webp = "org.webmproject.webp"
    static let heic = "public.heic", heif = "public.heif", tiff = "public.tiff", pdf = "com.adobe.pdf"
    static let bmp = "com.microsoft.bmp", ico = "com.microsoft.ico", cur = "com.microsoft.cur"
    static let icns = "com.apple.icns", astc = "org.khronos.astc"
    static let readableFormats: [(type: String, extensions: [String])] = [
        (jpeg, ["jpg", "jpeg", "jpe"]), (png, ["png"]), (gif, ["gif"]),
        (heic, ["heic"]), (heif, ["heif", "avif"]), (webp, ["webp"]),
        (tiff, ["tiff", "tif"]), (pdf, ["pdf"]), (bmp, ["bmp"]),
        (ico, ["ico"]), (cur, ["cur"]), (icns, ["icns"]), (astc, ["astc"]),
    ]
    static let readable = readableFormats.map(\.type)
    static let writable = [jpeg, png, gif, tiff]

    /// The type the bytes start like.
    static func sniff(_ bytes: [UInt8]) -> String? {
        if bytes.starts(with: [0x89, 0x50, 0x4e, 0x47]) { return png }
        if bytes.starts(with: [0xff, 0xd8, 0xff]) { return jpeg }
        if bytes.starts(with: Array("GIF8".utf8)) { return gif }
        if bytes.starts(with: [0x49, 0x49, 0x2a, 0x00]) || bytes.starts(with: [0x4d, 0x4d, 0x00, 0x2a]) { return tiff }
        if bytes.starts(with: Array("%PDF".utf8)) { return pdf }
        if bytes.starts(with: Array("icns".utf8)) { return icns }
        if bytes.starts(with: [0x13, 0xab, 0xa1, 0x5c]) { return astc }
        // A bitmap file's header, then its DIB header's size, one of the
        // versions there are.
        if bytes.count >= 18, bytes.starts(with: Array("BM".utf8)),
           [12, 40, 52, 56, 64, 108, 124].contains(Int(bytes[14]) | Int(bytes[15]) << 8 | Int(bytes[16]) << 16 | Int(bytes[17]) << 24) {
            return bmp
        }
        // An icon or cursor directory: a zero word, its kind and at least
        // one entry, whose image starts past the directory.
        if bytes.count >= 22, bytes[0] == 0, bytes[1] == 0, bytes[2] == 1 || bytes[2] == 2, bytes[3] == 0 {
            let count = Int(bytes[4]) | Int(bytes[5]) << 8
            let offset = Int(bytes[18]) | Int(bytes[19]) << 8 | Int(bytes[20]) << 16 | Int(bytes[21]) << 24
            if count > 0, offset >= 6 + 16 * count { return bytes[2] == 1 ? ico : cur }
        }
        if bytes.count >= 12, bytes.starts(with: Array("RIFF".utf8)), Array(bytes[8..<12]) == Array("WEBP".utf8) { return webp }
        if bytes.count >= 12, Array(bytes[4..<8]) == Array("ftyp".utf8) {
            let brand = String(decoding: bytes[8..<12], as: UTF8.self)
            if ["heic", "heix", "hevc", "heim", "heis"].contains(brand) { return heic }
            if ["mif1", "msf1", "avif"].contains(brand) { return heif }
        }
        return nil
    }
}

/// Property keys and the option keys sources and destinations take.
@ObjCConstants
enum ImagePropertyKeys {
    static let kCGImagePropertyPixelWidth = "PixelWidth"
    static let kCGImagePropertyPixelHeight = "PixelHeight"
    static let kCGImagePropertyDPIWidth = "DPIWidth"
    static let kCGImagePropertyDPIHeight = "DPIHeight"
    static let kCGImagePropertyDepth = "Depth"
    static let kCGImagePropertyOrientation = "Orientation"
    static let kCGImagePropertyIsFloat = "IsFloat"
    static let kCGImagePropertyIsIndexed = "IsIndexed"
    static let kCGImagePropertyHasAlpha = "HasAlpha"
    static let kCGImagePropertyColorModel = "ColorModel"
    static let kCGImagePropertyProfileName = "ProfileName"
    static let kCGImagePropertyFileSize = "FileSize"
    static let kCGImagePropertyFileContentsDictionary = "FileContents"
    static let kCGImagePropertyColorModelRGB = "RGB"
    static let kCGImagePropertyColorModelGray = "Gray"
    static let kCGImagePropertyColorModelCMYK = "CMYK"
    static let kCGImagePropertyColorModelLab = "Lab"
    static let kCGImagePropertyTIFFDictionary = "{TIFF}"
    static let kCGImagePropertyGIFDictionary = "{GIF}"
    static let kCGImagePropertyJFIFDictionary = "{JFIF}"
    static let kCGImagePropertyExifDictionary = "{Exif}"
    static let kCGImagePropertyExifAuxDictionary = "{ExifAux}"
    static let kCGImagePropertyPNGDictionary = "{PNG}"
    static let kCGImagePropertyIPTCDictionary = "{IPTC}"
    static let kCGImagePropertyGPSDictionary = "{GPS}"
    static let kCGImagePropertyRawDictionary = "{Raw}"
    static let kCGImagePropertyCIFFDictionary = "{CIFF}"
    static let kCGImagePropertyMakerAppleDictionary = "{MakerApple}"
    static let kCGImageProperty8BIMDictionary = "{8BIM}"
    static let kCGImagePropertyDNGDictionary = "{DNG}"
    static let kCGImagePropertyWebPDictionary = "{WebP}"
    static let kCGImagePropertyHEICSDictionary = "{HEICS}"
    static let kCGImagePropertyTGADictionary = "{TGA}"
    static let kCGImagePropertyGIFLoopCount = "LoopCount"
    static let kCGImagePropertyGIFDelayTime = "DelayTime"
    static let kCGImagePropertyGIFUnclampedDelayTime = "UnclampedDelayTime"
    static let kCGImagePropertyGIFImageColorMap = "ImageColorMap"
    static let kCGImagePropertyHEICSLoopCount = "LoopCount"
    static let kCGImagePropertyHEICSDelayTime = "DelayTime"
    static let kCGImagePropertyHEICSUnclampedDelayTime = "UnclampedDelayTime"
    static let kCGImagePropertyWebPLoopCount = "LoopCount"
    static let kCGImagePropertyWebPDelayTime = "DelayTime"
    static let kCGImagePropertyWebPUnclampedDelayTime = "UnclampedDelayTime"
    static let kCGImagePropertyGIFHasGlobalColorMap = "HasGlobalColorMap"
    static let kCGImagePropertyGIFCanvasPixelWidth = "CanvasPixelWidth"
    static let kCGImagePropertyGIFCanvasPixelHeight = "CanvasPixelHeight"
    static let kCGImagePropertyGIFFrameInfoArray = "FrameInfo"
    static let kCGImagePropertyPNGGamma = "Gamma"
    static let kCGImagePropertyPNGInterlaceType = "InterlaceType"
    static let kCGImagePropertyPNGXPixelsPerMeter = "XPixelsPerMeter"
    static let kCGImagePropertyPNGYPixelsPerMeter = "YPixelsPerMeter"
    static let kCGImagePropertyPNGsRGBIntent = "sRGBIntent"
    static let kCGImagePropertyPNGChromaticities = "Chromaticities"
    static let kCGImagePropertyIPTCImageOrientation = "ImageOrientation"
    static let kCGImagePropertyIPTCOriginatingProgram = "OriginatingProgram"
    static let kCGImagePropertyIPTCObjectName = "ObjectName"
    static let kCGImagePropertyPNGAuthor = "Author"
    static let kCGImagePropertyPNGCopyright = "Copyright"
    static let kCGImagePropertyPNGCreationTime = "CreationTime"
    static let kCGImagePropertyPNGDescription = "Description"
    static let kCGImagePropertyPNGSoftware = "Software"
    static let kCGImagePropertyPNGTitle = "Title"
    static let kCGImagePropertyAPNGLoopCount = "LoopCount"
    static let kCGImagePropertyAPNGDelayTime = "DelayTime"
    static let kCGImagePropertyAPNGUnclampedDelayTime = "UnclampedDelayTime"
    static let kCGImagePropertyJFIFVersion = "JFIFVersion"
    static let kCGImagePropertyJFIFXDensity = "XDensity"
    static let kCGImagePropertyJFIFYDensity = "YDensity"
    static let kCGImagePropertyJFIFDensityUnit = "DensityUnit"
    static let kCGImagePropertyJFIFIsProgressive = "IsProgressive"
    static let kCGImagePropertyTIFFOrientation = "Orientation"
    static let kCGImagePropertyTIFFMake = "Make"
    static let kCGImagePropertyTIFFModel = "Model"
    static let kCGImagePropertyTIFFSoftware = "Software"
    static let kCGImagePropertyTIFFDateTime = "DateTime"
    static let kCGImagePropertyTIFFCompression = "Compression"
    static let kCGImagePropertyTIFFCopyright = "Copyright"
    static let kCGImagePropertyTIFFDocumentName = "DocumentName"
    static let kCGImagePropertyTIFFImageDescription = "ImageDescription"
    static let kCGImagePropertyTIFFXResolution = "XResolution"
    static let kCGImagePropertyTIFFYResolution = "YResolution"
    static let kCGImagePropertyTIFFResolutionUnit = "ResolutionUnit"
    static let kCGImagePropertyExifDateTimeOriginal = "DateTimeOriginal"
    static let kCGImagePropertyExifDateTimeDigitized = "DateTimeDigitized"
    static let kCGImagePropertyExifPixelXDimension = "PixelXDimension"
    static let kCGImagePropertyExifPixelYDimension = "PixelYDimension"
    static let kCGImagePropertyExifColorSpace = "ColorSpace"
    static let kCGImagePropertyExifUserComment = "UserComment"
    static let kCGImageSourceTypeIdentifierHint = "kCGImageSourceTypeIdentifierHint"
    static let kCGImageSourceShouldCache = "kCGImageSourceShouldCache"
    static let kCGImageSourceShouldCacheImmediately = "kCGImageSourceShouldCacheImmediately"
    static let kCGImageSourceShouldAllowFloat = "kCGImageSourceShouldAllowFloat"
    static let kCGImageSourceCreateThumbnailFromImageIfAbsent = "kCGImageSourceCreateThumbnailFromImageIfAbsent"
    static let kCGImageSourceCreateThumbnailFromImageAlways = "kCGImageSourceCreateThumbnailFromImageAlways"
    static let kCGImageSourceThumbnailMaxPixelSize = "kCGImageSourceThumbnailMaxPixelSize"
    static let kCGImageSourceCreateThumbnailWithTransform = "kCGImageSourceCreateThumbnailWithTransform"
    static let kCGImageSourceSubsampleFactor = "kCGImageSourceSubsampleFactor"
    /// Decode requests (iOS 17): images here are decoded at standard
    /// dynamic range whatever is asked.
    static let kCGImageSourceDecodeRequest = "kCGImageSourceDecodeRequest"
    static let kCGImageSourceDecodeToHDR = "kCGImageSourceDecodeToHDR"
    static let kCGImageSourceDecodeToSDR = "kCGImageSourceDecodeToSDR"
    static let kCGImageDestinationLossyCompressionQuality = "kCGImageDestinationLossyCompressionQuality"
    static let kCGImageDestinationBackgroundColor = "kCGImageDestinationBackgroundColor"
    static let kCGImageDestinationImageMaxPixelSize = "kCGImageDestinationImageMaxPixelSize"
    static let kCGImageDestinationEmbedThumbnail = "kCGImageDestinationEmbedThumbnail"
    static let kCGImageDestinationOptimizeColorForSharing = "kCGImageDestinationOptimizeColorForSharing"
    static let kCGImageDestinationMergeMetadata = "kCGImageDestinationMergeMetadata"
    static let kCGImageDestinationMetadata = "kCGImageDestinationMetadata"
    /// Encode requests (iOS 17): images here are encoded at standard
    /// dynamic range whatever is asked.
    static let kCGImageDestinationEncodeRequest = "kCGImageDestinationEncodeRequest"
    static let kCGImageDestinationEncodeToSDR = "kCGImageDestinationEncodeToSDR"
    static let kCGImageDestinationEncodeToISOHDR = "kCGImageDestinationEncodeToISOHDR"
    static let kCGImageDestinationEncodeToISOGainmap = "kCGImageDestinationEncodeToISOGainmap"
    static let kCGImageDestinationDateTime = "kCGImageDestinationDateTime"
    static let kCGImageDestinationOrientation = "kCGImageDestinationOrientation"
}

// MARK: - Sources

final class SourceState: @unchecked Sendable {
    var bytes: [UInt8]
    var complete: Bool
    private var decodedType: String?
    private var decoded: (images: [Bitmap], info: perry_decoded)?
    /// Each frame's delay, kept when the codec's buffers are freed.
    private(set) var delays: [Double] = []
    private var resolutions: [(Double, Double)] = []
    private var failed = false

    init(bytes: [UInt8], complete: Bool = true) {
        self.bytes = bytes
        self.complete = complete
    }

    var type: String? { ImageTypes.sniff(bytes) }

    /// The decoded file, decoding it once.
    var contents: (images: [Bitmap], info: perry_decoded)? {
        if let decoded, decodedType == type { return decoded }
        guard !failed, let type else { return nil }
        var info = perry_decoded()
        let ok = bytes.withUnsafeBufferPointer { buffer -> Int32 in
            guard let base = buffer.baseAddress else { return 0 }
            switch type {
            case ImageTypes.png: return perry_png_decode(base, buffer.count, &info)
            case ImageTypes.jpeg: return perry_jpeg_decode(base, buffer.count, &info)
            case ImageTypes.gif: return perry_gif_decode(base, buffer.count, &info)
            case ImageTypes.webp: return perry_webp_decode(base, buffer.count, &info)
            case ImageTypes.tiff: return perry_tiff_decode(base, buffer.count, &info)
            case ImageTypes.pdf: return perry_pdf_decode(base, buffer.count, &info)
            case ImageTypes.bmp: return perry_bmp_decode(base, buffer.count, &info)
            case ImageTypes.ico, ImageTypes.cur: return perry_ico_decode(base, buffer.count, &info)
            case ImageTypes.icns: return perry_icns_decode(base, buffer.count, &info)
            case ImageTypes.astc: return perry_astc_decode(base, buffer.count, &info)
            default: return perry_heif_decode(base, buffer.count, &info)
            }
        }
        guard ok != 0 else {
            if complete { failed = true }
            return nil
        }
        var images: [Bitmap] = []
        delays = []
        resolutions = []
        for index in 0..<Int(info.count) {
            let frame = info.frames[index]
            images.append(Bitmap(width: Int(frame.width), height: Int(frame.height), straight: frame.rgba))
            delays.append(frame.delay)
            resolutions.append(frame.dpi_x > 0 ? (frame.dpi_x, frame.dpi_y) : (info.dpi_x, info.dpi_y))
        }
        perry_decoded_free(&info)
        decoded = (images, info)
        decodedType = type
        return decoded
    }

    /// CGImageSourceStatus: complete 0, incomplete -1, unknown type -3, invalid data -4.
    var status: Int32 {
        guard let _ = type else { return bytes.isEmpty ? -2 : -4 }
        if contents != nil { return 0 }
        return complete ? -4 : -1
    }

    func properties(at index: Int) -> NSMutableDictionary? {
        guard let (images, info) = contents, images.indices.contains(index) else { return nil }
        let image = images[index], (dpiX, dpiY) = resolutions.indices.contains(index) ? resolutions[index] : (info.dpi_x, info.dpi_y)
        var entries: [(String, NSObject)] = [("PixelWidth", .number(image.width)), ("PixelHeight", .number(image.height)),
                                             ("Depth", .number(Int(info.depth))),
                                             ("ColorModel", .string(info.components == 1 ? "Gray" : "RGB")),
                                             ("DPIWidth", .number(dpiX)), ("DPIHeight", .number(dpiY))]
        if info.has_alpha != 0 { entries.append(("HasAlpha", NSNumber.make(bool: true))) }
        if info.orientation > 1 {
            entries.append(("Orientation", .number(Int(info.orientation))))
            entries.append(("{TIFF}", NSMutableDictionary.of([("Orientation", .number(Int(info.orientation)))])))
        }
        switch type {
        case ImageTypes.gif:
            let delay = delays[index]
            entries.append(("{GIF}", NSMutableDictionary.of([("DelayTime", .number(delay < 0.011 ? 0.1 : delay)),
                                                             ("UnclampedDelayTime", .number(delay))])))
        case ImageTypes.png:
            entries.append(("{PNG}", NSMutableDictionary.of([("InterlaceType", .number(0))])))
        case ImageTypes.jpeg:
            entries.append(("{JFIF}", NSMutableDictionary.of([("DensityUnit", .number(1)), ("XDensity", .number(info.dpi_x)),
                                                              ("YDensity", .number(info.dpi_y))])))
            if let payload = jpegExif, let cameraTags = jpegCameraExif(payload) {
                entries.append(("{Exif}", NSMutableDictionary.of([("PerryJPEGExif", NSData.of(cameraTags))])))
            }
        default: break
        }
        return NSMutableDictionary.of(entries)
    }

    var containerProperties: NSMutableDictionary {
        var entries: [(String, NSObject)] = [("FileSize", .number(bytes.count))]
        if type == ImageTypes.gif, let (images, info) = contents {
            var gif: [(String, NSObject)] = [("HasGlobalColorMap", NSNumber.make(bool: true))]
            if info.loop_count >= 0 { gif.append(("LoopCount", .number(Int(info.loop_count)))) }
            if let first = images.first {
                gif.append(("CanvasPixelWidth", .number(first.width)))
                gif.append(("CanvasPixelHeight", .number(first.height)))
            }
            entries.append(("{GIF}", NSMutableDictionary.of(gif)))
        }
        return NSMutableDictionary.of(entries)
    }

    /// The image (+1): with alpha, premultiplied RGBA; without, RGBX.
    func image(at index: Int) -> Ref? {
        guard let (images, info) = contents, images.indices.contains(index) else { return nil }
        let opaque = info.has_alpha == 0
        return Images.make(images[index], format: opaque ? .rgbx : .rgbaPremultiplied, typeIdentifier: type)
    }
}

@ObjCClass("CGImageSource")
public final class CGImageSourceObject: NSObject {
    static let states = StateTable<SourceState>()

    @ObjCMethod("dealloc")
    func dealloc() {
        CGImageSourceObject.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: CGImageSourceObject.objCClass.pointer)
    }

    @ObjCMethod("_cfTypeID") func cfTypeID() -> UInt { TypeIDs.imageSource }
}

enum Sources {
    static func state(_ source: Ref?) -> SourceState? { CGImageSourceObject.states[source] }
    static func make(_ state: SourceState) -> Ref { makeObject(CGImageSourceObject.objCClass, CGImageSourceObject.states, state) }
}

@c(_CGImageSourceGetTypeID) public func CGImageSourceGetTypeID() -> UInt { TypeIDs.imageSource }

@c(_CGImageSourceCopyTypeIdentifiers)
public func CGImageSourceCopyTypeIdentifiers() -> Ref? { NSMutableArray.of(ImageTypes.readable.map(NSObject.string)).objCOwnedReturnValue() }

/// Filename extensions ImageIO advertises for one supported type or for all types.
@c(_CGImageSourceCopyTypeExtensions)
public func CGImageSourceCopyTypeExtensions(_ type: Ref?) -> Ref? {
    let identifier = type.map { String(objCArgument: $0) }
    let extensions = ImageTypes.readableFormats.filter { identifier == nil || $0.type == identifier }.flatMap(\.extensions)
    return NSMutableArray.of(extensions.map(NSObject.string)).objCOwnedReturnValue()
}

@c(_CGImageSourceGetTypeWithExtension)
public func CGImageSourceGetTypeWithExtension(_ fileExtension: Ref?, _ hint: Ref?) -> Ref? {
    guard let fileExtension else { return nil }
    let name = String(objCArgument: fileExtension).lowercased()
    let suffix = name.hasPrefix(".") ? String(name.dropFirst()) : name
    let identifiers = ImageTypes.readableFormats.filter { $0.extensions.contains(suffix) }.map(\.type)
    let preferred = hint.map { String(objCArgument: $0) }
    return (preferred.flatMap { identifiers.contains($0) ? $0 : nil } ?? identifiers.first).map { ConstantStrings.make($0) }
}

@c(_CGImageSourceGetTypeWithData)
public func CGImageSourceGetTypeWithData(_ data: Ref?, _ hint: Ref?) -> Ref? {
    guard let data else { return nil }
    return ImageTypes.sniff(NSData(objCArgument: data).array).map { ConstantStrings.make($0) }
}

@c(_CGImageSourceGetTypeWithDataProvider)
public func CGImageSourceGetTypeWithDataProvider(_ provider: Ref?, _ hint: Ref?) -> Ref? {
    guard let bytes = DataProviders.bytes(provider) else { return nil }
    return ImageTypes.sniff(bytes).map { ConstantStrings.make($0) }
}

@c(_CGImageSourceGetTypeWithURL)
public func CGImageSourceGetTypeWithURL(_ url: Ref?, _ hint: Ref?) -> Ref? {
    guard let source = CGImageSourceCreateWithURL(url, nil) else { return nil }
    defer { ObjCRuntime.release(source) }
    return CGImageSourceGetType(source)
}

@c(_CGImageSourceCreateWithData)
public func CGImageSourceCreateWithData(_ data: Ref?, _ options: Ref?) -> Ref? {
    guard let data else { return nil }
    return Sources.make(SourceState(bytes: NSData(objCArgument: data).array))
}

@c(_CGImageSourceCreateWithURL)
public func CGImageSourceCreateWithURL(_ url: Ref?, _ options: Ref?) -> Ref? {
    guard let url, let path = NSURL(objCArgument: url).path(), let data = NSData.make(contentsOfFile: path) else { return nil }
    return Sources.make(SourceState(bytes: data.array))
}

@c(_CGImageSourceCreateWithDataProvider)
public func CGImageSourceCreateWithDataProvider(_ provider: Ref?, _ options: Ref?) -> Ref? {
    guard let bytes = DataProviders.bytes(provider) else { return nil }
    return Sources.make(SourceState(bytes: bytes))
}

@c(_CGImageSourceCreateIncremental)
public func CGImageSourceCreateIncremental(_ options: Ref?) -> Ref { Sources.make(SourceState(bytes: [], complete: false)) }

@c(_CGImageSourceUpdateData)
public func CGImageSourceUpdateData(_ source: Ref?, _ data: Ref?, _ final: Bool) {
    guard let state = Sources.state(source), let data else { return }
    state.bytes = NSData(objCArgument: data).array
    state.complete = final
}

@c(_CGImageSourceGetType)
public func CGImageSourceGetType(_ source: Ref?) -> Ref? {
    Sources.state(source)?.type.map { ConstantStrings.make($0) }
}

@c(_CGImageSourceGetCount)
public func CGImageSourceGetCount(_ source: Ref?) -> Int { Sources.state(source)?.contents?.images.count ?? 0 }

@c(_CGImageSourceGetStatus) public func CGImageSourceGetStatus(_ source: Ref?) -> Int32 { Sources.state(source)?.status ?? -4 }

/// Sources here keep their decoded images for good; nothing to drop.
@c(_CGImageSourceRemoveCacheAtIndex) public func CGImageSourceRemoveCacheAtIndex(_ source: Ref?, _ index: Int) {}

@c(_CGImageSourceGetStatusAtIndex)
public func CGImageSourceGetStatusAtIndex(_ source: Ref?, _ index: Int) -> Int32 {
    guard let state = Sources.state(source) else { return -4 }
    return (state.contents?.images.indices.contains(index) ?? false) ? 0 : state.status == 0 ? -4 : state.status
}

@c(_CGImageSourceGetPrimaryImageIndex) public func CGImageSourceGetPrimaryImageIndex(_ source: Ref?) -> Int { 0 }

@c(_CGImageSourceCopyProperties)
public func CGImageSourceCopyProperties(_ source: Ref?, _ options: Ref?) -> Ref? {
    Sources.state(source)?.containerProperties.objCOwnedReturnValue() ?? nil
}

@c(_CGImageSourceCopyPropertiesAtIndex)
public func CGImageSourceCopyPropertiesAtIndex(_ source: Ref?, _ index: Int, _ options: Ref?) -> Ref? {
    Sources.state(source)?.properties(at: index)?.objCOwnedReturnValue() ?? nil
}

/// The first Exif APP1 payload, copied for QuickTime's user-data bridge.
@c(_PerryCGImageSourceCopyJPEGExif)
public func PerryCGImageSourceCopyJPEGExif(_ source: Ref?) -> Ref? {
    guard let exif = Sources.state(source)?.jpegExif else { return nil }
    return NSData.of(exif).objCOwnedReturnValue()
}

extension SourceState {
    var jpegExif: [UInt8]? {
        guard type == ImageTypes.jpeg else { return nil }
        var offset = 2
        while offset < bytes.count, bytes[offset] == 0xff {
            repeat { offset += 1 } while offset < bytes.count && bytes[offset] == 0xff
            guard offset + 2 < bytes.count, bytes[offset] != 0xda, bytes[offset] != 0xd9 else { break }
            let marker = bytes[offset]
            let length = Int(bytes[offset + 1]) * 256 + Int(bytes[offset + 2])
            let end = offset + 1 + length
            guard length >= 2, end <= bytes.count else { break }
            let payload = bytes[offset + 3..<end]
            if marker == 0xe1, payload.starts(with: [69, 120, 105, 102, 0, 0]) { return Array(payload) }
            offset = end
        }
        return nil
    }
}

private func jpegCameraExif(_ bytes: [UInt8], orientation: UInt16 = 0) -> [UInt8]? {
    var payload: UnsafeMutablePointer<UInt8>?
    let length = bytes.withUnsafeBufferPointer {
        perry_jpeg_copy_camera_exif($0.baseAddress, $0.count, orientation, &payload)
    }
    guard let payload else { return nil }
    defer { free(payload) }
    return Array(UnsafeBufferPointer(start: payload, count: length))
}

@c(_CGImageSourceCreateImageAtIndex)
public func CGImageSourceCreateImageAtIndex(_ source: Ref?, _ index: Int, _ options: Ref?) -> Ref? {
    Sources.state(source)?.image(at: index)
}

/// Files here carry no thumbnails, so the image itself is the thumbnail,
/// scaled to fit the largest size asked for, never enlarged.
@c(_CGImageSourceCreateThumbnailAtIndex)
public func CGImageSourceCreateThumbnailAtIndex(_ source: Ref?, _ index: Int, _ options: Ref?) -> Ref? {
    guard let state = Sources.state(source), let (images, info) = state.contents, images.indices.contains(index) else { return nil }
    let options = Options(options)
    var bitmap = images[index]
    if let maximum = options.number("kCGImageSourceThumbnailMaxPixelSize"), maximum > 0 {
        let scale = min(1, maximum / Double(max(bitmap.width, bitmap.height)))
        if scale < 1 {
            func size(_ value: Int) -> Int { max(1, Int((Double(value) * scale).rounded(.toNearestOrAwayFromZero))) }
            bitmap = bitmap.resized(width: size(bitmap.width), height: size(bitmap.height))
        }
    }
    return Images.make(bitmap, format: info.has_alpha == 0 ? .rgbx : .rgbaPremultiplied)
}

// MARK: - Destinations

final class DestinationState: @unchecked Sendable {
    let type: String
    let capacity: Int
    enum Output {
        case data(NSMutableData)
        case path(String)
        case consumer(NSObject)
    }
    let output: Output
    var images: [(bitmap: Bitmap, options: Options)] = []
    var properties = Options(nil)

    init(type: String, capacity: Int, output: Output) {
        self.type = type
        self.capacity = capacity
        self.output = output
    }

    func write(_ bytes: [UInt8]) -> Bool {
        switch output {
        case .data(let data):
            data.replace(with: bytes)
            return true
        case .path(let path):
            return NSData.of(bytes).write(toFile: path, atomically: true)
        case .consumer(let consumer):
            return DataConsumers.state(consumer.objcObject)?.write(bytes) ?? false
        }
    }

    func encode() -> [UInt8]? {
        guard let first = images.first else { return nil }
        if type == ImageTypes.tiff { return tiffFile() }
        var out: UnsafeMutablePointer<UInt8>?
        var size = 0
        let ok: Int32
        switch type {
        case ImageTypes.png:
            let pixels = first.bitmap.straight
            ok = perry_png_encode(pixels, Int32(first.bitmap.width), Int32(first.bitmap.height), first.bitmap.isOpaque ? 0 : 1, &out, &size)
        case ImageTypes.jpeg:
            // JPEG has no alpha: composite onto white, as the encoder sees it.
            var pixels = first.bitmap.pixels
            for index in stride(from: 0, to: pixels.count, by: 4) {
                let a = Int(pixels[index + 3])
                for c in 0..<3 { pixels[index + c] = UInt8(min(255, Int(pixels[index + c]) + (255 - a))) }
                pixels[index + 3] = 255
            }
            let quality = Int32(((first.options.number("kCGImageDestinationLossyCompressionQuality")
                ?? properties.number("kCGImageDestinationLossyCompressionQuality") ?? 0.8) * 100).rounded())
            let orientation = first.options.number("Orientation") ?? properties.number("Orientation")
            var exif: [UInt8] = []
            if let quickTimeExif = first.options.dictionary?.object("PerryJPEGExif")?.as(NSData.self),
               quickTimeExif.length() <= 65_533 {
                exif = quickTimeExif.array
            } else if let exifProperties = first.options.dictionary?.object("{Exif}")?.as(NSDictionary.self),
                      let cameraExif = exifProperties.object("PerryJPEGExif")?.as(NSData.self),
                      cameraExif.length() <= 65_533 {
                let suppliedOrientation = orientation.flatMap(UInt16.init(exactly:)) ?? 0
                exif = suppliedOrientation == 0 ? cameraExif.array
                    : jpegCameraExif(cameraExif.array, orientation: suppliedOrientation) ?? []
            }
            let encodedOrientation = orientation.flatMap(Int32.init(exactly:)) ?? 1
            ok = exif.withUnsafeBufferPointer {
                perry_jpeg_encode(pixels, Int32(first.bitmap.width), Int32(first.bitmap.height), max(1, min(100, quality)),
                                  encodedOrientation, $0.baseAddress, $0.count, &out, &size)
            }
        default:
            let straight = images.map { $0.bitmap.straight }
            var frames: [perry_frame] = []
            var buffers: [UnsafeMutablePointer<UInt8>] = []
            for (index, image) in images.enumerated() {
                let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: straight[index].count)
                buffer.initialize(from: straight[index], count: straight[index].count)
                buffers.append(buffer)
                let delay = image.options.nested("{GIF}").number("DelayTime") ?? 0
                var frame = perry_frame()
                (frame.rgba, frame.delay) = (buffer, delay)
                (frame.width, frame.height) = (Int32(image.bitmap.width), Int32(image.bitmap.height))
                frames.append(frame)
            }
            let loop = Int32(properties.nested("{GIF}").number("LoopCount") ?? -1)
            ok = perry_gif_encode(frames, Int32(frames.count), loop, &out, &size)
            buffers.forEach { $0.deallocate() }
        }
        guard ok != 0, let out else { return nil }
        defer { free(out) }
        return Array(UnsafeBufferPointer(start: out, count: size))
    }
}

extension DestinationState {
    /// The images as a TIFF file, one directory each in their order:
    /// little-endian, 8 bits a sample, RGB or RGB with its alpha multiplied
    /// in, one strip, not compressed whatever compression is asked for, at
    /// 72 pixels an inch.
    func tiffFile() -> [UInt8] {
        var file: [UInt8] = [0x49, 0x49, 42, 0, 0, 0, 0, 0]
        func put16(_ value: Int, at offset: Int) { for byte in 0..<2 { file[offset + byte] = UInt8(truncatingIfNeeded: value >> (8 * byte)) } }
        func put32(_ value: Int, at offset: Int) { for byte in 0..<4 { file[offset + byte] = UInt8(truncatingIfNeeded: value >> (8 * byte)) } }
        func add16(_ value: Int) { file += [UInt8](repeating: 0, count: 2); put16(value, at: file.count - 2) }
        func add32(_ value: Int) { file += [UInt8](repeating: 0, count: 4); put32(value, at: file.count - 4) }
        var link = 4   // where the next directory's offset goes
        for image in images {
            let bitmap = image.bitmap
            let samples = bitmap.isOpaque ? 3 : 4
            let strip = file.count
            if samples == 4 {
                file += bitmap.pixels
            } else {
                file.reserveCapacity(file.count + bitmap.width * bitmap.height * 3)
                for index in stride(from: 0, to: bitmap.pixels.count, by: 4) { file += bitmap.pixels[index..<index + 3] }
            }
            let stripLength = file.count - strip
            if file.count % 2 == 1 { file.append(0) }
            let bits = file.count
            for _ in 0..<samples { add16(8) }
            let resolution = file.count
            add32(72); add32(1)
            // Tag, type (3 a short, 4 a long, 5 a rational), count and the value or where it is.
            var entries: [(tag: Int, type: Int, count: Int, value: Int)] = [
                (256, 4, 1, bitmap.width), (257, 4, 1, bitmap.height), (258, 3, samples, bits), (259, 3, 1, 1), (262, 3, 1, 2),
                (273, 4, 1, strip), (277, 3, 1, samples), (278, 4, 1, bitmap.height), (279, 4, 1, stripLength),
                (282, 5, 1, resolution), (283, 5, 1, resolution), (284, 3, 1, 1), (296, 3, 1, 2),
            ]
            if samples == 4 { entries.append((338, 3, 1, 1)) }   // ExtraSamples: associated alpha
            put32(file.count, at: link)
            add16(entries.count)
            for entry in entries {
                add16(entry.tag); add16(entry.type); add32(entry.count); add32(entry.value)
            }
            link = file.count
            add32(0)
        }
        return file
    }
}

@ObjCClass("CGImageDestination")
public final class CGImageDestinationObject: NSObject {
    static let states = StateTable<DestinationState>()

    @ObjCMethod("dealloc")
    func dealloc() {
        CGImageDestinationObject.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: CGImageDestinationObject.objCClass.pointer)
    }

    @ObjCMethod("_cfTypeID") func cfTypeID() -> UInt { TypeIDs.imageDestination }
}

enum Destinations {
    static func state(_ destination: Ref?) -> DestinationState? { CGImageDestinationObject.states[destination] }

    static func make(type: Ref?, capacity: Int, output: DestinationState.Output) -> Ref? {
        guard let type, ImageTypes.writable.contains(String(objCArgument: type)), capacity > 0 else { return nil }
        return makeObject(CGImageDestinationObject.objCClass, CGImageDestinationObject.states,
                          DestinationState(type: String(objCArgument: type), capacity: capacity, output: output))
    }
}

@c(_CGImageDestinationGetTypeID) public func CGImageDestinationGetTypeID() -> UInt { TypeIDs.imageDestination }

@c(_CGImageDestinationCopyTypeIdentifiers)
public func CGImageDestinationCopyTypeIdentifiers() -> Ref? {
    NSMutableArray.of(ImageTypes.writable.map(NSObject.string)).objCOwnedReturnValue()
}

@c(_CGImageDestinationCreateWithData)
public func CGImageDestinationCreateWithData(_ data: Ref?, _ type: Ref?, _ count: Int, _ options: Ref?) -> Ref? {
    guard let data else { return nil }
    return Destinations.make(type: type, capacity: count, output: .data(NSMutableData(objCArgument: data)))
}

@c(_CGImageDestinationCreateWithDataConsumer)
public func CGImageDestinationCreateWithDataConsumer(_ consumer: Ref?, _ type: Ref?, _ count: Int, _ options: Ref?) -> Ref? {
    guard let consumer, DataConsumers.state(consumer) != nil else { return nil }
    return Destinations.make(type: type, capacity: count, output: .consumer(NSObject(consumer)))
}

@c(_CGImageDestinationCreateWithURL)
public func CGImageDestinationCreateWithURL(_ url: Ref?, _ type: Ref?, _ count: Int, _ options: Ref?) -> Ref? {
    guard let url, let path = NSURL(objCArgument: url).path() else { return nil }
    return Destinations.make(type: type, capacity: count, output: .path(path))
}

@c(_CGImageDestinationSetProperties)
public func CGImageDestinationSetProperties(_ destination: Ref?, _ properties: Ref?) {
    Destinations.state(destination)?.properties = Options(properties)
}

@c(_CGImageDestinationAddImage)
public func CGImageDestinationAddImage(_ destination: Ref?, _ image: Ref?, _ properties: Ref?) {
    guard let state = Destinations.state(destination), let image = Images.state(image), state.images.count < state.capacity else { return }
    var bitmap = image.bitmap
    if let maximum = Options(properties).number("kCGImageDestinationImageMaxPixelSize"), maximum > 0 {
        let scale = min(1, maximum / Double(max(bitmap.width, bitmap.height)))
        if scale < 1 {
            bitmap = bitmap.resized(width: max(1, Int((Double(bitmap.width) * scale).rounded())),
                                    height: max(1, Int((Double(bitmap.height) * scale).rounded())))
        }
    }
    state.images.append((bitmap, Options(properties)))
}

@c(_CGImageDestinationAddImageFromSource)
public func CGImageDestinationAddImageFromSource(_ destination: Ref?, _ source: Ref?, _ index: Int, _ properties: Ref?) {
    guard let image = CGImageSourceCreateImageAtIndex(source, index, nil) else { return }
    defer { ObjCRuntime.release(image) }
    CGImageDestinationAddImage(destination, image, properties)
}

/// Encodes and writes the images; false when there are none or the
/// encoder fails.
@c(_CGImageDestinationFinalize)
public func CGImageDestinationFinalize(_ destination: Ref?) -> Bool {
    guard let state = Destinations.state(destination), let bytes = state.encode() else { return false }
    return state.write(bytes)
}

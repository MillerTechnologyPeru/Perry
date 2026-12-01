import Glibc
import PerryInterface
import PerryObjCInterop

// libPerryMediaAccessibility: the provider for MediaAccessibility, whose
// caption appearance answers are macOS's defaults, as on a Mac whose
// captions were never restyled: Linux has no caption preferences to read.
// PerryProviderPlugin generates the provider's entry points from the
// module's declarations; this file binds libobjc first, and CoreGraphics
// and CoreText when a color or font is first asked for, so a program that
// asks for neither doesn't load them.

private let libobjc = "/usr/lib/libobjc.A.dylib"
private let coreGraphics = "/System/Library/Frameworks/CoreGraphics.framework/Versions/A/CoreGraphics"
private let coreText = "/System/Library/Frameworks/CoreText.framework/Versions/A/CoreText"

typealias Lookup = @convention(c) (UnsafePointer<CChar>?, UnsafePointer<CChar>?) -> UnsafeMutableRawPointer?

/// The loader's lookup, kept for binding CoreGraphics and CoreText later.
nonisolated(unsafe) private var symbolLookup: Lookup?

func providerWillStart(_ info: perry_startup_info) -> Bool {
    guard info.version >= 2, let lookup = info.lookup_symbol else { return false }
    symbolLookup = lookup
    guard ObjCRuntime.load({ symbol(libobjc, $0) }) else {
        mediaAccessibilityFatal("MediaAccessibility needs libPerryobjc, which is missing or incomplete")
    }
    return true
}

private func symbol(_ library: String, _ name: String) -> UnsafeMutableRawPointer? {
    guard let lookup = symbolLookup else { return nil }
    return library.withCString { library in name.withCString { lookup(library, $0) } }
}

func mediaAccessibilityWarning(_ message: String) {
    let line = "perry: MediaAccessibility: \(message)\n"
    line.withCString { _ = write(2, $0, strlen($0)) }
}

func mediaAccessibilityFatal(_ message: String) -> Never {
    let line = "perry: MediaAccessibility: *** \(message)\n"
    line.withCString { _ = write(2, $0, strlen($0)) }
    abort()
}

/// CoreGraphics' colors, bound at the first color asked for; nil, with a
/// warning, without libPerryCoreGraphics.
struct CoreGraphics {
    typealias ColorSpaceCreate = @convention(c) () -> UnsafeMutableRawPointer?
    typealias ColorCreate = @convention(c) (UnsafeMutableRawPointer?, UnsafePointer<Double>?) -> UnsafeMutableRawPointer?

    let colorSpaceCreateDeviceRGB: ColorSpaceCreate
    let colorCreate: ColorCreate

    static let functions: CoreGraphics? = {
        guard let space = symbol(coreGraphics, "_CGColorSpaceCreateDeviceRGB"), let color = symbol(coreGraphics, "_CGColorCreate") else {
            mediaAccessibilityWarning("no CoreGraphics to make caption colors with")
            return nil
        }
        return CoreGraphics(colorSpaceCreateDeviceRGB: unsafeBitCast(space, to: ColorSpaceCreate.self),
                            colorCreate: unsafeBitCast(color, to: ColorCreate.self))
    }()

    /// A device RGB color, +1.
    func color(_ red: Double, _ green: Double, _ blue: Double, _ alpha: Double) -> UnsafeMutableRawPointer? {
        guard let space = colorSpaceCreateDeviceRGB() else { return nil }
        defer { ObjCRuntime.release(space) }
        return [red, green, blue, alpha].withUnsafeBufferPointer { colorCreate(space, $0.baseAddress) }
    }
}

/// CoreText's font descriptors, bound at the first font asked for; nil,
/// with a warning, without CoreText's provider.
struct CoreText {
    typealias DescriptorCreate = @convention(c) (UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer?

    let descriptorCreateWithAttributes: DescriptorCreate

    static let functions: CoreText? = {
        guard let create = symbol(coreText, "_CTFontDescriptorCreateWithAttributes") else {
            mediaAccessibilityWarning("no CoreText to make caption fonts with")
            return nil
        }
        return CoreText(descriptorCreateWithAttributes: unsafeBitCast(create, to: DescriptorCreate.self))
    }()
}

@ObjCWrapper("NSMutableDictionary")
class NSMutableDictionary: NSObject {
    @ObjCClassMethod("dictionary") static func empty() -> NSMutableDictionary
    @ObjCMethod("setObject:forKey:") func set(_ object: NSObject, forKey key: String)
}

@ObjCWrapper("NSNumber")
class NSNumber: NSObject {
    @ObjCClassMethod("numberWithInteger:") static func make(integer: Int) -> NSNumber
}

extension NSObject {
    static func string(_ value: String) -> NSObject { NSObject(objCReturnValue: value.objCArgument()) }
}

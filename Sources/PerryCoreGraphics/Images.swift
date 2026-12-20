import CPerryCoreGraphics
import CoreGraphicsPrivate
import struct Foundation.Data
import Glibc
import PerryObjCInterop
import Silica

// Color spaces, colors, data providers and images. Pixels in any of the
// 8-bit formats CGImageCreate takes convert to and from premultiplied RGBA,
// in which contexts draw and codecs exchange images.

enum TypeIDs {
    static let colorSpace: UInt = 73, color: UInt = 74, image: UInt = 75, dataProvider: UInt = 76, context: UInt = 77
    static let imageSource: UInt = 78, imageDestination: UInt = 79
    static let font: UInt = 80, dataConsumer: UInt = 81, pdfDocument: UInt = 82, pdfPage: UInt = 83
    static let layer: UInt = 85, pdfStructureElement: UInt = 86, renderingBufferProvider: UInt = 87
    static let gradient: UInt = 88, function: UInt = 89, shading: UInt = 90
}

// MARK: - Pixel formats

/// A pixel layout: components per color, CGBitmapInfo's alpha and byte order.
struct PixelFormat: Equatable {
    var bitsPerComponent: Int
    var bitsPerPixel: Int
    var colorComponents: Int
    var bitmapInfo: UInt32

    /// CGImageAlphaInfo: none 0, premultiplied last 1, premultiplied first 2,
    /// last 3, first 4, skip last 5, skip first 6, only 7.
    var alphaInfo: UInt32 { bitmapInfo & 0x1f }
    var byteOrder: UInt32 { bitmapInfo & 0x7000 }
    var bytesPerPixel: Int { bitsPerPixel / 8 }
    var hasAlpha: Bool { [1, 2, 3, 4, 7].contains(alphaInfo) }

    /// kCGBitmapByteOrder32Host: 32-bit words in the machine's byte order.
#if _endian(little)
    static let byteOrder32Host: UInt32 = 0x2000
#else
    static let byteOrder32Host: UInt32 = 0x4000
#endif

    /// Whether the pixels are Cairo's ARGB32 (RGB24 with alpha skipped):
    /// 8-bit RGB with premultiplied or skipped alpha first in 32-bit words of
    /// the machine's byte order. That is B, G, R, A in memory on a
    /// little-endian machine, and A, R, G, B on a big-endian one, where
    /// kCGBitmapByteOrderDefault's bytes are those too.
    var isNativeARGB: Bool {
        guard bitsPerComponent == 8, bitsPerPixel == 32, colorComponents == 3, alphaInfo == 2 || alphaInfo == 6 else {
            return false
        }
#if _endian(little)
        return byteOrder == 0x2000
#else
        return byteOrder == 0x4000 || byteOrder == 0
#endif
    }

    static let rgbaPremultiplied = PixelFormat(bitsPerComponent: 8, bitsPerPixel: 32, colorComponents: 3, bitmapInfo: 1)
    static let rgbx = PixelFormat(bitsPerComponent: 8, bitsPerPixel: 32, colorComponents: 3, bitmapInfo: 5)

    var isSupported: Bool {
        guard bitsPerComponent == 8 || bitsPerComponent == 16 else { return false }
        let channels = colorComponents + (alphaInfo == 0 ? 0 : alphaInfo == 7 ? 1 - colorComponents : 1)
        return channels > 0 && channels * bitsPerComponent == bitsPerPixel
    }

    /// Byte positions in memory order of the channels as listed: the byte
    /// orders reverse each 16- or 32-bit word.
    private func memoryIndex(_ channel: Int) -> Int {
        let componentBytes = bitsPerComponent / 8
        let offset = channel * componentBytes
        switch byteOrder {
        case 0x2000: return bytesPerPixel - componentBytes - offset + (componentBytes == 2 ? 1 : 0)
        case 0x1000 where bytesPerPixel == 2: return 1 - offset
        default: return offset
        }
    }

    /// The pixel at `pointer` as premultiplied RGBA.
    func read(_ pointer: UnsafeRawPointer) -> (UInt8, UInt8, UInt8, UInt8) {
        func channel(_ index: Int) -> UInt8 { pointer.load(fromByteOffset: memoryIndex(index), as: UInt8.self) }
        var color: [UInt8] = []
        var alpha: UInt8 = 255
        switch alphaInfo {
        case 2, 4, 6:
            if alphaInfo != 6 { alpha = channel(0) }
            color = (0..<colorComponents).map { channel($0 + 1) }
        case 1, 3, 5:
            color = (0..<colorComponents).map(channel)
            if alphaInfo != 5 { alpha = channel(colorComponents) }
        case 7:
            alpha = channel(0)
            color = [0, 0, 0]
        default:
            color = (0..<colorComponents).map(channel)
        }
        if color.count == 1 { color = [color[0], color[0], color[0]] }
        if alphaInfo == 3 || alphaInfo == 4 {
            color = color.map { UInt8((Int($0) * Int(alpha) + 127) / 255) }
        }
        return (color[0], color[1], color[2], alpha)
    }

    /// Stores premultiplied RGBA at `pointer` in this format.
    func write(_ pixel: (UInt8, UInt8, UInt8, UInt8), to pointer: UnsafeMutableRawPointer) {
        let (r, g, b, a) = pixel
        var color: [UInt8]
        if colorComponents == 1 {
            color = [UInt8((Int(r) * 299 + Int(g) * 587 + Int(b) * 114 + 500) / 1000)]
        } else {
            color = [r, g, b]
        }
        if (alphaInfo == 3 || alphaInfo == 4) && a > 0 {
            color = color.map { UInt8(min(255, (Int($0) * 255 + Int(a) / 2) / Int(a))) }
        }
        var channels: [UInt8]
        switch alphaInfo {
        case 2, 4: channels = [a] + color
        case 6: channels = [255] + color
        case 1, 3: channels = color + [a]
        case 5: channels = color + [255]
        case 7: channels = [a]
        default: channels = color
        }
        for (index, value) in channels.enumerated() { pointer.storeBytes(of: value, toByteOffset: memoryIndex(index), as: UInt8.self) }
    }
}

/// Premultiplied RGBA pixels, rows from the top.
struct Bitmap {
    var width: Int
    var height: Int
    var pixels: [UInt8]

    init(width: Int, height: Int, pixels: [UInt8]? = nil) {
        self.width = width
        self.height = height
        self.pixels = pixels ?? [UInt8](repeating: 0, count: width * height * 4)
    }

    /// From straight RGBA, as codecs produce.
    init(width: Int, height: Int, straight: UnsafePointer<UInt8>) {
        self.init(width: width, height: height)
        for index in 0..<(width * height) {
            let a = Int(straight[index * 4 + 3])
            for c in 0..<3 { pixels[index * 4 + c] = UInt8((Int(straight[index * 4 + c]) * a + 127) / 255) }
            pixels[index * 4 + 3] = UInt8(a)
        }
    }

    /// Straight RGBA, for encoders.
    var straight: [UInt8] {
        var out = pixels
        for index in 0..<(width * height) {
            let a = Int(pixels[index * 4 + 3])
            guard a > 0, a < 255 else { continue }
            for c in 0..<3 { out[index * 4 + c] = UInt8(min(255, (Int(pixels[index * 4 + c]) * 255 + a / 2) / a)) }
        }
        return out
    }

    var isOpaque: Bool { stride(from: 3, to: pixels.count, by: 4).allSatisfy { pixels[$0] == 255 } }

    func pixel(_ x: Int, _ y: Int) -> (UInt8, UInt8, UInt8, UInt8) {
        let i = (y * width + x) * 4
        return (pixels[i], pixels[i + 1], pixels[i + 2], pixels[i + 3])
    }

    /// Resized: averaging when shrinking, nearest pixel when growing.
    func resized(width newWidth: Int, height newHeight: Int) -> Bitmap {
        guard newWidth != width || newHeight != height else { return self }
        var out = Bitmap(width: newWidth, height: newHeight)
        let sx = Double(width) / Double(newWidth), sy = Double(height) / Double(newHeight)
        for y in 0..<newHeight {
            for x in 0..<newWidth {
                let x0 = Int(Double(x) * sx), y0 = Int(Double(y) * sy)
                let x1 = max(x0 + 1, min(width, Int((Double(x + 1) * sx).rounded(.up))))
                let y1 = max(y0 + 1, min(height, Int((Double(y + 1) * sy).rounded(.up))))
                var sums = [0, 0, 0, 0]
                for yy in y0..<min(y1, height) {
                    for xx in x0..<min(x1, width) {
                        let i = (yy * width + xx) * 4
                        for c in 0..<4 { sums[c] += Int(pixels[i + c]) }
                    }
                }
                let count = max(1, (min(y1, height) - y0) * (min(x1, width) - x0))
                let o = (y * newWidth + x) * 4
                for c in 0..<4 { out.pixels[o + c] = UInt8((sums[c] + count / 2) / count) }
            }
        }
        return out
    }
}

// MARK: - Color spaces

final class ColorSpaceState: @unchecked Sendable {
    let descriptor: ColorSpaceDescriptor
    var model: Int32 { descriptor.model }
    var name: String? { descriptor.name }
    var iccData: [UInt8]? { descriptor.profile }
    var components: Int { descriptor.components }
    /// An indexed or pattern space's retained base space and color table.
    let base: Ref?
    let table: [UInt8]

    init(descriptor: ColorSpaceDescriptor, base: Ref? = nil, table: [UInt8] = []) {
        self.descriptor = descriptor
        self.base = base.flatMap { ObjCRuntime.retain($0) }
        self.table = table
    }

    convenience init(model: Int32, name: String?, base: Ref? = nil, table: [UInt8] = [], iccData: [UInt8]? = nil) {
        let descriptor = if let iccData {
            ColorSpaceDescriptor(model: model, name: name, profile: iccData)
        } else if let name, let named = ColorSpaceDescriptor(named: name) {
            named
        } else {
            ColorSpaceDescriptor(model: model, name: name)
        }
        self.init(descriptor: descriptor, base: base, table: table)
    }

    deinit { ObjCRuntime.release(base) }
}

@ObjCClass("CGColorSpace")
public final class CGColorSpaceObject: NSObject {
    static let states = StateTable<ColorSpaceState>()

    @ObjCMethod("dealloc")
    func dealloc() {
        CGColorSpaceObject.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: CGColorSpaceObject.objCClass.pointer)
    }

    @ObjCMethod("_cfTypeID") func cfTypeID() -> UInt { TypeIDs.colorSpace }

    @ObjCMethod("isEqual:")
    func isEqual(_ other: NSObject?) -> Bool {
        CGColorSpaceEqualToColorSpace(objcObject, other?.objcObject)
    }
}

enum ColorSpaces {
    static func make(model: Int32, name: String?) -> Ref { make(ColorSpaceState(model: model, name: name)) }

    static func make(_ state: ColorSpaceState) -> Ref { makeObject(CGColorSpaceObject.objCClass, CGColorSpaceObject.states, state) }

    static func state(_ space: Ref?) -> ColorSpaceState? { CGColorSpaceObject.states[space] }
}

/// Color space names.
@ObjCConstants
enum ColorSpaceNames {
    static let kCGColorWhite = "kCGColorWhite"
    static let kCGColorBlack = "kCGColorBlack"
    static let kCGColorClear = "kCGColorClear"
    static let kCGColorSpaceGenericGray = "kCGColorSpaceGenericGray"
    static let kCGColorSpaceGenericRGB = "kCGColorSpaceGenericRGB"
    static let kCGColorSpaceGenericCMYK = "kCGColorSpaceGenericCMYK"
    static let kCGColorSpaceDisplayP3 = "kCGColorSpaceDisplayP3"
    static let kCGColorSpaceGenericRGBLinear = "kCGColorSpaceGenericRGBLinear"
    static let kCGColorSpaceAdobeRGB1998 = "kCGColorSpaceAdobeRGB1998"
    static let kCGColorSpaceSRGB = "kCGColorSpaceSRGB"
    static let kCGColorSpaceGenericGrayGamma2_2 = "kCGColorSpaceGenericGrayGamma2_2"
    static let kCGColorSpaceGenericXYZ = "kCGColorSpaceGenericXYZ"
    static let kCGColorSpaceGenericLab = "kCGColorSpaceGenericLab"
    static let kCGColorSpaceACESCGLinear = "kCGColorSpaceACESCGLinear"
    static let kCGColorSpaceITUR_709 = "kCGColorSpaceITUR_709"
    static let kCGColorSpaceITUR_709_PQ = "kCGColorSpaceITUR_709_PQ"
    static let kCGColorSpaceITUR_709_HLG = "kCGColorSpaceITUR_709_HLG"
    static let kCGColorSpaceITUR_2020 = "kCGColorSpaceITUR_2020"
    static let kCGColorSpaceITUR_2020_sRGBGamma = "kCGColorSpaceITUR_2020_sRGBGamma"
    static let kCGColorSpaceROMMRGB = "kCGColorSpaceROMMRGB"
    static let kCGColorSpaceDCIP3 = "kCGColorSpaceDCIP3"
    static let kCGColorSpaceLinearITUR_2020 = "kCGColorSpaceLinearITUR_2020"
    static let kCGColorSpaceExtendedITUR_2020 = "kCGColorSpaceExtendedITUR_2020"
    static let kCGColorSpaceExtendedLinearITUR_2020 = "kCGColorSpaceExtendedLinearITUR_2020"
    static let kCGColorSpaceLinearDisplayP3 = "kCGColorSpaceLinearDisplayP3"
    static let kCGColorSpaceExtendedDisplayP3 = "kCGColorSpaceExtendedDisplayP3"
    static let kCGColorSpaceExtendedLinearDisplayP3 = "kCGColorSpaceExtendedLinearDisplayP3"
    static let kCGColorSpaceITUR_2100_PQ = "kCGColorSpaceITUR_2100_PQ"
    static let kCGColorSpaceITUR_2100_HLG = "kCGColorSpaceITUR_2100_HLG"
    static let kCGColorSpaceDisplayP3_PQ = "kCGColorSpaceDisplayP3_PQ"
    static let kCGColorSpaceDisplayP3_HLG = "kCGColorSpaceDisplayP3_HLG"
    static let kCGColorSpaceITUR_2020_PQ = "kCGColorSpaceITUR_2100_PQ"
    static let kCGColorSpaceITUR_2020_HLG = "kCGColorSpaceITUR_2100_HLG"
    static let kCGColorSpaceDisplayP3_PQ_EOTF = "kCGColorSpaceDisplayP3_PQ"
    static let kCGColorSpaceITUR_2020_PQ_EOTF = "kCGColorSpaceITUR_2100_PQ"
    static let kCGColorSpaceExtendedSRGB = "kCGColorSpaceExtendedSRGB"
    static let kCGColorSpaceLinearSRGB = "kCGColorSpaceLinearSRGB"
    static let kCGColorSpaceExtendedLinearSRGB = "kCGColorSpaceExtendedLinearSRGB"
    static let kCGColorSpaceExtendedGray = "kCGColorSpaceExtendedGray"
    static let kCGColorSpaceLinearGray = "kCGColorSpaceLinearGray"
    static let kCGColorSpaceExtendedLinearGray = "kCGColorSpaceExtendedLinearGray"
    static let kCGColorSpaceCoreMedia709 = "kCGColorSpaceCoreMedia709"
    static let kCGColorSpaceExtendedRange = "kCGColorSpaceExtendedRange"
}

@c(_CGColorSpaceGetTypeID) public func CGColorSpaceGetTypeID() -> UInt { TypeIDs.colorSpace }
@c(_CGColorSpaceCreateDeviceRGB) public func CGColorSpaceCreateDeviceRGB() -> Ref { ColorSpaces.make(ColorSpaceState(descriptor: .device(model: 1)!)) }

@c(_CGColorSpaceCreateDisplayRGB) public func CGColorSpaceCreateDisplayRGB() -> Ref { CGColorSpaceCreateDeviceRGB() }
@c(_CGColorSpaceCreateDeviceGray) public func CGColorSpaceCreateDeviceGray() -> Ref { ColorSpaces.make(ColorSpaceState(descriptor: .device(model: 0)!)) }
@c(_CGColorSpaceCreateDeviceCMYK) public func CGColorSpaceCreateDeviceCMYK() -> Ref { ColorSpaces.make(ColorSpaceState(descriptor: .device(model: 2)!)) }

/// Calibrated spaces, by white and black points, gamma and a matrix: drawn
/// as device RGB and gray are, colors passing through unconverted.
@c(_CGColorSpaceCreateCalibratedRGB)
public func CGColorSpaceCreateCalibratedRGB(_ whitePoint: UnsafePointer<CGFloat>?, _ blackPoint: UnsafePointer<CGFloat>?,
                                            _ gamma: UnsafePointer<CGFloat>?, _ matrix: UnsafePointer<CGFloat>?) -> Ref? {
    guard whitePoint != nil else { return nil }
    let values = gamma.map { Array(UnsafeBufferPointer(start: $0, count: 3)).map { Double($0) } } ?? [1, 1, 1]
    let matrix = matrix.map { Array(UnsafeBufferPointer(start: $0, count: 9)).map { Double($0) } }
    guard let profile = ICCProfiles.calibratedRGB(gamma: values, matrix: matrix) else { return nil }
    return ColorSpaces.make(ColorSpaceState(model: 1, name: nil, iccData: profile))
}

@DarwinC("_CGColorSpaceCreateCalibratedGray")
public func CGColorSpaceCreateCalibratedGray(_ whitePoint: UnsafePointer<CGFloat>?, _ blackPoint: UnsafePointer<CGFloat>?,
                                             _ gamma: CGFloat) -> Ref? {
    guard whitePoint != nil, let profile = ICCProfiles.calibratedGray(gamma: Double(gamma)) else { return nil }
    return ColorSpaces.make(ColorSpaceState(model: 0, name: nil, iccData: profile))
}

@c(_CGColorSpaceCreateLab)
public func CGColorSpaceCreateLab(_ whitePoint: UnsafePointer<CGFloat>?, _ blackPoint: UnsafePointer<CGFloat>?, _ range: UnsafePointer<CGFloat>?) -> Ref? {
    guard whitePoint != nil else { return nil }
    return ColorSpaces.make(model: 3, name: nil)
}

@c(_CGColorSpaceCreateWithName)
public func CGColorSpaceCreateWithName(_ name: Ref?) -> Ref? {
    guard let name, let descriptor = ColorSpaceDescriptor(named: String(objCArgument: name)) else { return nil }
    return ColorSpaces.make(ColorSpaceState(descriptor: descriptor))
}

@c(_CGColorSpaceGetNumberOfComponents)
public func CGColorSpaceGetNumberOfComponents(_ space: Ref?) -> Int { ColorSpaces.state(space)?.components ?? 0 }

@c(_CGColorSpaceEqualToColorSpace)
public func CGColorSpaceEqualToColorSpace(_ first: Ref?, _ second: Ref?) -> Bool {
    guard let first, let second else { return false }
    if first == second { return true }
    guard let a = ColorSpaces.state(first), let b = ColorSpaces.state(second) else { return false }
    return a.model == b.model && a.name == b.name && a.iccData == b.iccData && a.table == b.table
        && (a.base == b.base || CGColorSpaceEqualToColorSpace(a.base, b.base))
}

@c(_CGColorSpaceGetModel) public func CGColorSpaceGetModel(_ space: Ref?) -> Int32 { ColorSpaces.state(space)?.model ?? -1 }

/// Whether the space uses an ITU-R BT.2100 transfer function, PQ or HLG,
/// as the spaces named for it do.
@c(_CGColorSpaceUsesITUR_2100TF)
public func CGColorSpaceUsesITUR_2100TF(_ space: Ref?) -> Bool {
    ColorSpaces.state(space)?.descriptor.usesITUR2100TransferFunction ?? false
}

/// Whether the space uses the hybrid log-gamma transfer function, as the
/// spaces named for HLG do.
@c(_CGColorSpaceIsHLGBased)
public func CGColorSpaceIsHLGBased(_ space: Ref?) -> Bool {
    ColorSpaces.state(space)?.descriptor.isHLGBased ?? false
}

@c(_CGColorSpaceIsPQBased)
public func CGColorSpaceIsPQBased(_ space: Ref?) -> Bool { ColorSpaces.state(space)?.descriptor.isPQBased ?? false }

@c(_CGColorSpaceIsHDR)
public func CGColorSpaceIsHDR(_ space: Ref?) -> Bool { ColorSpaces.state(space)?.descriptor.isHDR ?? false }

@c(_CGColorSpaceIsWideGamutRGB)
public func CGColorSpaceIsWideGamutRGB(_ space: Ref?) -> Bool { ColorSpaces.state(space)?.descriptor.isWideGamutRGB ?? false }

@c(_CGColorSpaceUsesExtendedRange)
public func CGColorSpaceUsesExtendedRange(_ space: Ref?) -> Bool { ColorSpaces.state(space)?.descriptor.usesExtendedRange ?? false }

@c(_CGColorSpaceSupportsOutput)
public func CGColorSpaceSupportsOutput(_ space: Ref?) -> Bool { ColorSpaces.state(space)?.descriptor.supportsOutput ?? false }

@c(_CGColorSpaceCreateLinearized)
public func CGColorSpaceCreateLinearized(_ space: Ref?) -> Ref? {
    ColorSpaces.state(space)?.descriptor.linearized.map { ColorSpaces.make(ColorSpaceState(descriptor: $0)) }
}

@c(_CGColorSpaceCreateExtended)
public func CGColorSpaceCreateExtended(_ space: Ref?) -> Ref? {
    ColorSpaces.state(space)?.descriptor.extended.map { ColorSpaces.make(ColorSpaceState(descriptor: $0)) }
}

@c(_CGColorSpaceCreateExtendedLinearized)
public func CGColorSpaceCreateExtendedLinearized(_ space: Ref?) -> Ref? {
    ColorSpaces.state(space)?.descriptor.extendedLinearized.map { ColorSpaces.make(ColorSpaceState(descriptor: $0)) }
}

@c(_CGColorSpaceCreateCopyWithStandardRange)
public func CGColorSpaceCreateCopyWithStandardRange(_ space: Ref?) -> Ref? {
    guard let descriptor = ColorSpaces.state(space)?.descriptor else { return nil }
    return descriptor.standardRange == descriptor ? ObjCRuntime.retain(space) : ColorSpaces.make(ColorSpaceState(descriptor: descriptor.standardRange))
}

private func colorSpaceName(_ space: Ref?) -> String? { ColorSpaces.state(space)?.name }

@c(_CGColorSpaceCopyName)
public func CGColorSpaceCopyName(_ space: Ref?) -> Ref? { colorSpaceName(space).flatMap { $0.objCOwnedReturnValue() } }

@c(_CGColorSpaceGetName)
public func CGColorSpaceGetName(_ space: Ref?) -> Ref? {
    colorSpaceName(space).map { ConstantStrings.make($0) }
}

@c(_CGColorSpaceRetain) public func CGColorSpaceRetain(_ space: Ref?) -> Ref? { ObjCRuntime.retain(space) }
@c(_CGColorSpaceRelease) public func CGColorSpaceRelease(_ space: Ref?) { ObjCRuntime.release(space) }

// MARK: - Colors

final class ColorState: @unchecked Sendable {
    let space: Ref
    let value: ColorValue
    let pattern: Ref?
    var components: [Double] { value.components }

    init(space: Ref, value: ColorValue, pattern: Ref? = nil) {
        self.space = ObjCRuntime.retain(space)!
        self.value = value
        self.pattern = ObjCRuntime.retain(pattern)
    }

    deinit {
        ObjCRuntime.release(space)
        ObjCRuntime.release(pattern)
    }

    /// As red, green, blue and alpha.
    var rgba: (Double, Double, Double, Double) {
        let state = ColorSpaces.state(space)
        return value.rgba(indexedTable: state?.table ?? [], base: ColorSpaces.state(state?.base)?.descriptor) ?? (0, 0, 0, value.alpha)
    }
}

@ObjCClass("CGColor")
public final class CGColorObject: NSObject {
    static let states = StateTable<ColorState>()

    @ObjCMethod("dealloc")
    func dealloc() {
        CGColorObject.states.remove(objcObject)
        ComponentBuffers.remove(for: objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: CGColorObject.objCClass.pointer)
    }

    @ObjCMethod("_cfTypeID") func cfTypeID() -> UInt { TypeIDs.color }

    @ObjCMethod("isEqual:")
    func isEqual(_ other: NSObject?) -> Bool {
        guard let other = CGColorObject.states[other?.objcObject], let mine = CGColorObject.states[objcObject] else { return false }
        return (other === mine) || (other.value == mine.value && other.pattern == mine.pattern &&
            CGColorSpaceEqualToColorSpace(other.space, mine.space))
    }
}

enum Colors {
    static func make(_ space: Ref, _ value: ColorValue, pattern: Ref? = nil) -> Ref {
        makeObject(CGColorObject.objCClass, CGColorObject.states, ColorState(space: space, value: value, pattern: pattern))
    }

    static func make(_ space: Ref, _ components: [Double], headroom: Float? = nil, pattern: Ref? = nil) -> Ref? {
        guard let state = ColorSpaces.state(space) else { return nil }
        let base = ColorSpaces.state(state.base)
        let indexedCount = base.map { $0.components > 0 ? state.table.count / $0.components : 0 }
        guard let value = ColorValue(space: state.descriptor, components: components, contentHeadroom: headroom,
                                     componentSpace: state.model == 6 ? base?.descriptor : nil, indexedCount: indexedCount) else { return nil }
        return make(space, value, pattern: pattern)
    }

    static func named(_ spaceName: String, _ components: [Double]) -> Ref {
        let space = CGColorSpaceCreateWithName(NSObject.string(spaceName).objcObject)!
        defer { ObjCRuntime.release(space) }
        return make(space, components)!
    }

    static func state(_ color: Ref?) -> ColorState? { CGColorObject.states[color] }
}

@c(_CGColorGetTypeID) public func CGColorGetTypeID() -> UInt { TypeIDs.color }

@c(_CGColorCreate)
public func CGColorCreate(_ space: Ref?, _ components: UnsafePointer<CGFloat>?) -> Ref? {
    guard let space, let components, let state = ColorSpaces.state(space), state.model != 6 else { return nil }
    return Colors.make(space, UnsafeBufferPointer(start: components, count: state.components + 1).map { Double($0) })
}

@DarwinC("_CGColorCreateGenericRGB")
public func CGColorCreateGenericRGB(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat) -> Ref {
    Colors.named("kCGColorSpaceGenericRGB", [Double(r), Double(g), Double(b), Double(a)])
}

@DarwinC("_CGColorCreateSRGB")
public func CGColorCreateSRGB(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat) -> Ref {
    Colors.named("kCGColorSpaceSRGB", [Double(r), Double(g), Double(b), Double(a)])
}

@DarwinC("_CGColorCreateGenericGray")
public func CGColorCreateGenericGray(_ gray: CGFloat, _ a: CGFloat) -> Ref {
    Colors.named("kCGColorSpaceGenericGray", [Double(gray), Double(a)])
}

@DarwinC("_CGColorCreateGenericGrayGamma2_2")
public func CGColorCreateGenericGrayGamma2_2(_ gray: CGFloat, _ a: CGFloat) -> Ref {
    Colors.named("kCGColorSpaceGenericGrayGamma2_2", [Double(gray), Double(a)])
}

@DarwinC("_CGColorCreateGenericCMYK")
public func CGColorCreateGenericCMYK(_ c: CGFloat, _ m: CGFloat, _ y: CGFloat, _ k: CGFloat, _ a: CGFloat) -> Ref {
    Colors.named("kCGColorSpaceGenericCMYK", [Double(c), Double(m), Double(y), Double(k), Double(a)])
}

@DarwinC("_CGColorCreateWithContentHeadroom")
public func CGColorCreateWithContentHeadroom(_ headroom: Float, _ space: Ref?, _ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat) -> Ref? {
    guard let space else { return nil }
    return Colors.make(space, [Double(r), Double(g), Double(b), Double(a)], headroom: headroom)
}

@c(_CGColorGetContentHeadroom)
public func CGColorGetContentHeadroom(_ color: Ref?) -> Float { Colors.state(color)?.value.contentHeadroom ?? 0 }

/// Constant colors stay retained and are shared between callers.
private let constantColorLock = Lock()
nonisolated(unsafe) private var constantColors: [String: Ref] = [:]

@c(_CGColorGetConstantColor)
public func CGColorGetConstantColor(_ name: UnsafeMutableRawPointer?) -> Ref? {
    guard let name else { return nil }
    let key = String(objCArgument: name)
    return constantColorLock.withLock {
        if let color = constantColors[key] { return color }
        let color: Ref
        switch key {
        case "kCGColorWhite": color = CGColorCreateGenericGrayGamma2_2(1, 1)
        case "kCGColorBlack": color = CGColorCreateGenericGrayGamma2_2(0, 1)
        case "kCGColorClear": color = CGColorCreateGenericGrayGamma2_2(0, 0)
        default: return nil
        }
        constantColors[key] = color
        return color
    }
}

@c(_CGColorCreateWithPattern)
public func CGColorCreateWithPattern(_ space: Ref?, _ pattern: Ref?, _ components: UnsafePointer<CGFloat>?) -> Ref? {
    guard let space, let state = ColorSpaces.state(space), state.model == 6,
          let pattern, let patternState = CGPatternObject.states[pattern], patternState.colored == (state.base == nil), let components else { return nil }
    return Colors.make(space, UnsafeBufferPointer(start: components, count: state.components + 1).map { Double($0) }, pattern: pattern)
}

@c(_CGColorGetPattern)
public func CGColorGetPattern(_ color: Ref?) -> Ref? { Colors.state(color)?.pattern }

@c(_CGColorCreateCopy)
public func CGColorCreateCopy(_ color: Ref?) -> Ref? { ObjCRuntime.retain(color) }

@DarwinC("_CGColorCreateCopyWithAlpha")
public func CGColorCreateCopyWithAlpha(_ color: Ref?, _ alpha: CGFloat) -> Ref? {
    guard let state = Colors.state(color) else { return nil }
    return Colors.make(state.space, state.value.withAlpha(Double(alpha)), pattern: state.pattern)
}

/// Converts between color component models using the shared representation.
@c(_CGColorCreateCopyByMatchingToColorSpace)
public func CGColorCreateCopyByMatchingToColorSpace(_ space: Ref?, _ intent: Int32, _ color: Ref?, _ options: Ref?) -> Ref? {
    guard let space, let target = ColorSpaces.state(space), let state = Colors.state(color),
          let source = ColorSpaces.state(state.space), state.pattern == nil else { return nil }
    if CGColorSpaceEqualToColorSpace(space, state.space) { return CGColorCreateCopy(color) }
    guard let converted = state.value.converted(to: target.descriptor, indexedTable: source.table,
                                                base: ColorSpaces.state(source.base)?.descriptor) else { return nil }
    return Colors.make(space, converted)
}

@c(_CGColorGetNumberOfComponents) public func CGColorGetNumberOfComponents(_ color: Ref?) -> Int { Colors.state(color)?.components.count ?? 0 }
@DarwinC("_CGColorGetAlpha") public func CGColorGetAlpha(_ color: Ref?) -> CGFloat { CGFloat(Colors.state(color)?.components.last ?? 0) }
/// Colors created by the current color API carry no HDR headroom metadata.
@DarwinC("_CGColorGetContentHeadroom")
public func CGColorGetContentHeadroom(_ color: Ref?) -> Float { 0 }

@c(_CGColorGetColorSpace) public func CGColorGetColorSpace(_ color: Ref?) -> Ref? { Colors.state(color)?.space }

/// The components live as long as the color, as CGFloats.
@c(_CGColorGetComponents)
public func CGColorGetComponents(_ color: Ref?) -> UnsafePointer<CGFloat>? {
    guard let state = Colors.state(color) else { return nil }
    return ComponentBuffers.buffer(for: color!, state.components)
}

enum ComponentBuffers {
    static let lock = Lock()
    nonisolated(unsafe) static var buffers: [Ref: UnsafeMutablePointer<CGFloat>] = [:]

    static func buffer(for color: Ref, _ components: [Double]) -> UnsafePointer<CGFloat> {
        lock.withLock {
            if let buffer = buffers[color] { return UnsafePointer(buffer) }
            let buffer = UnsafeMutablePointer<CGFloat>.allocate(capacity: components.count)
            buffer.initialize(from: components.map { CGFloat($0) }, count: components.count)
            buffers[color] = buffer
            return UnsafePointer(buffer)
        }
    }

    /// Frees a color's buffer as the color goes, so a new color at its
    /// address has its own components.
    static func remove(for color: Ref) {
        let buffer = lock.withLock { buffers.removeValue(forKey: color) }
        buffer?.deallocate()
    }
}

@c(_CGColorEqualToColor) public func CGColorEqualToColor(_ a: Ref?, _ b: Ref?) -> Bool {
    a == b || (a != nil && b != nil && NSObject(a!).unsafeCast(to: CGColorObject.self).isEqual(NSObject(b!)))
}

@c(_CGColorRetain) public func CGColorRetain(_ color: Ref?) -> Ref? { ObjCRuntime.retain(color) }
@c(_CGColorRelease) public func CGColorRelease(_ color: Ref?) { ObjCRuntime.release(color) }

// MARK: - Data providers

final class DataProviderState: @unchecked Sendable {
    let storage: DataProviderStorage
    let info: UnsafeMutableRawPointer?

    init(storage: DataProviderStorage, info: UnsafeMutableRawPointer? = nil) {
        self.storage = storage
        self.info = info
    }

    convenience init(bytes: [UInt8], release: (() -> Void)? = nil) {
        self.init(storage: DataProviderStorage(read: { Data(bytes) }, release: release ?? {}))
    }

    var bytes: [UInt8]? { storage.data().map(Array.init) }
}

@ObjCClass("CGDataProvider")
public final class CGDataProviderObject: NSObject {
    static let states = StateTable<DataProviderState>()

    @ObjCMethod("dealloc")
    func dealloc() {
        CGDataProviderObject.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: CGDataProviderObject.objCClass.pointer)
    }

    @ObjCMethod("_cfTypeID") func cfTypeID() -> UInt { TypeIDs.dataProvider }
}

enum DataProviders {
    static func make(_ bytes: [UInt8], release: (() -> Void)? = nil) -> Ref {
        makeObject(CGDataProviderObject.objCClass, CGDataProviderObject.states, DataProviderState(bytes: bytes, release: release))
    }

    static func make(storage: DataProviderStorage, info: UnsafeMutableRawPointer?) -> Ref {
        makeObject(CGDataProviderObject.objCClass, CGDataProviderObject.states, DataProviderState(storage: storage, info: info))
    }

    static func bytes(_ provider: Ref?) -> [UInt8]? { CGDataProviderObject.states[provider]?.bytes }
}

@c(_CGDataProviderGetTypeID) public func CGDataProviderGetTypeID() -> UInt { TypeIDs.dataProvider }

/// The caller owns the bytes until the provider invokes its release callback.
@c(_CGDataProviderCreateWithData)
public func CGDataProviderCreateWithData(_ info: UnsafeMutableRawPointer?, _ data: UnsafeRawPointer?, _ size: Int,
                                         _ release: (@convention(c) (UnsafeMutableRawPointer?, UnsafeRawPointer?, Int) -> Void)?) -> Ref? {
    guard let data, size >= 0 else { return nil }
    return DataProviders.make(storage: DataProviderStorage(read: { Data(bytes: data, count: size) }, release: {
        release?(info, data, size)
    }), info: info)
}

@c(_CGDataProviderCreateWithCFData)
public func CGDataProviderCreateWithCFData(_ data: Ref?) -> Ref? {
    guard let data else { return nil }
    return DataProviders.make(NSData(objCArgument: data).array)
}

@c(_CGDataProviderCreateWithFilename)
public func CGDataProviderCreateWithFilename(_ filename: UnsafePointer<CChar>?) -> Ref? {
    guard let filename, let data = NSData.make(contentsOfFile: String(cString: filename)) else { return nil }
    return DataProviders.make(data.array)
}

@c(_CGDataProviderCreateWithURL)
public func CGDataProviderCreateWithURL(_ url: Ref?) -> Ref? {
    guard let url, let path = NSURL(objCArgument: url).path(), let data = NSData.make(contentsOfFile: path) else { return nil }
    return DataProviders.make(data.array)
}

/// Direct providers can lend a contiguous buffer or answer positional
/// reads, returning a borrowed pointer after each read and disposing of the
/// caller's info at deallocation.
@c(_CGDataProviderCreateDirect)
public func CGDataProviderCreateDirect(_ info: UnsafeMutableRawPointer?, _ size: Int64, _ callbacks: UnsafeRawPointer?) -> Ref? {
    guard let callbacks, callbacks.load(as: UInt32.self) == 0, let length = Int(exactly: size), length >= 0 else { return nil }
    typealias Borrow = @convention(c) (UnsafeMutableRawPointer?) -> UnsafeRawPointer?
    typealias Return = @convention(c) (UnsafeMutableRawPointer?, UnsafeRawPointer) -> Void
    typealias Read = @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, Int64, Int) -> Int
    typealias Release = @convention(c) (UnsafeMutableRawPointer?) -> Void
    let word = MemoryLayout<UnsafeRawPointer>.size
    let borrow = callbacks.load(fromByteOffset: word, as: Borrow?.self)
    let giveBack = callbacks.load(fromByteOffset: 2 * word, as: Return?.self)
    let read = callbacks.load(fromByteOffset: 3 * word, as: Read?.self)
    let release = callbacks.load(fromByteOffset: 4 * word, as: Release?.self)
    guard borrow != nil || read != nil else { return nil }
    let storage = DataProviderStorage(read: {
        if let pointer = borrow?(info) {
            let bytes = Data(bytes: pointer, count: length)
            giveBack?(info, pointer)
            return bytes
        }
        guard let read else { return nil }
        var bytes = Data(count: length)
        let complete = bytes.withUnsafeMutableBytes { buffer in
            var position = 0
            while position < length {
                guard let base = buffer.baseAddress else { return false }
                let amount = read(info, base.advanced(by: position), Int64(position), length - position)
                guard amount > 0, amount <= length - position else { return false }
                position += amount
            }
            return true
        }
        return complete ? bytes : nil
    }, release: { release?(info) })
    return DataProviders.make(storage: storage, info: info)
}

/// A provider that reads its bytes in order: CGDataProviderSequentialCallbacks,
/// a version then four function pointers (the version takes a word's room).
/// Its reads use the callback cursor and its release callback runs at deallocation.
@c(_CGDataProviderCreateSequential)
public func CGDataProviderCreateSequential(_ info: UnsafeMutableRawPointer?, _ callbacks: UnsafeRawPointer?) -> Ref? {
    guard let callbacks, callbacks.load(as: UInt32.self) == 0 else { return nil }
    typealias GetBytes = @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, Int) -> Int
    typealias Rewind = @convention(c) (UnsafeMutableRawPointer?) -> Void
    typealias ReleaseInfo = @convention(c) (UnsafeMutableRawPointer?) -> Void
    let word = MemoryLayout<UnsafeRawPointer>.size
    func function(_ index: Int) -> UnsafeRawPointer? {
        callbacks.load(fromByteOffset: word * (index + 1), as: UnsafeRawPointer?.self)
    }
    guard let getBytesPointer = function(0) else { return nil }
    let getBytes = unsafeBitCast(getBytesPointer, to: GetBytes.self)
    let rewind = function(2).map { unsafeBitCast($0, to: Rewind.self) }
    let releaseInfo = function(3).map { unsafeBitCast($0, to: ReleaseInfo.self) }
    var previous: Data?
    let storage = DataProviderStorage(read: {
        if let previous {
            guard let rewind else { return previous }
            rewind(info)
        }
        var bytes = Data()
        var chunk = [UInt8](repeating: 0, count: 65536)
        while true {
            let count = chunk.withUnsafeMutableBytes { getBytes(info, $0.baseAddress, $0.count) }
            guard count >= 0, count <= chunk.count else { return nil }
            if count == 0 { break }
            bytes.append(contentsOf: chunk.prefix(count))
        }
        previous = bytes
        return bytes
    }, release: { releaseInfo?(info) })
    return DataProviders.make(storage: storage, info: info)
}

@c(_CGDataProviderCopyData)
public func CGDataProviderCopyData(_ provider: Ref?) -> Ref? {
    DataProviders.bytes(provider).map { NSData.of($0).objCOwnedReturnValue() } ?? nil
}

@c(_CGDataProviderGetInfo)
public func CGDataProviderGetInfo(_ provider: Ref?) -> UnsafeMutableRawPointer? { CGDataProviderObject.states[provider]?.info }

@c(_CGDataProviderRetain) public func CGDataProviderRetain(_ provider: Ref?) -> Ref? { ObjCRuntime.retain(provider) }
@c(_CGDataProviderRelease) public func CGDataProviderRelease(_ provider: Ref?) { ObjCRuntime.release(provider) }

// MARK: - Images

final class ImageState: @unchecked Sendable {
    let width: Int
    let height: Int
    let format: PixelFormat
    let bytesPerRow: Int
    let space: Ref?
    let provider: Ref
    let shouldInterpolate: Bool
    let renderingIntent: Int32
    let isMask: Bool
    let decode: [CGFloat]?
    private let decodeStorage: UnsafeMutablePointer<CGFloat>?
    let metadata: ImageMetadata
    let mask: Ref?
    let maskingColors: [Double]?
    /// The UTType of the file it was read from.
    var typeIdentifier: String?
    private var cached: Bitmap?
    /// What a canvas made to draw the image, kept for the next draw.
    var renderCache: AnyObject?

    init(width: Int, height: Int, format: PixelFormat, bytesPerRow: Int, space: Ref?, provider: Ref,
         shouldInterpolate: Bool = true, renderingIntent: Int32 = 0, isMask: Bool = false,
         decode: [CGFloat]? = nil, metadata: ImageMetadata? = nil, mask: Ref? = nil, maskingColors: [Double]? = nil) {
        self.width = width
        self.height = height
        self.format = format
        self.bytesPerRow = bytesPerRow
        self.space = space.flatMap { ObjCRuntime.retain($0) }
        self.provider = ObjCRuntime.retain(provider)!
        self.shouldInterpolate = shouldInterpolate
        self.renderingIntent = renderingIntent
        self.isMask = isMask
        self.metadata = metadata ?? ImageMetadata(space: ColorSpaces.state(space)?.descriptor, isMask: isMask)!
        self.mask = ObjCRuntime.retain(mask)
        self.maskingColors = maskingColors
        self.decode = decode
        if let decode {
            let storage = UnsafeMutablePointer<CGFloat>.allocate(capacity: decode.count)
            storage.initialize(from: decode, count: decode.count)
            decodeStorage = storage
        } else {
            decodeStorage = nil
        }
    }

    deinit {
        if let decodeStorage {
            decodeStorage.deinitialize(count: decode?.count ?? 0)
            decodeStorage.deallocate()
        }
        ObjCRuntime.release(space)
        ObjCRuntime.release(provider)
        ObjCRuntime.release(mask)
    }

    var layout: ImagePixelLayout? {
        ImagePixelLayout(width: width, height: height, bitsPerComponent: format.bitsPerComponent,
                         bitsPerPixel: format.bitsPerPixel, bytesPerRow: bytesPerRow,
                         colorComponents: format.colorComponents, bitmapInfo: format.bitmapInfo, isMask: isMask)
    }

    var decodePointer: UnsafePointer<CGFloat>? { decodeStorage.map { UnsafePointer($0) } }

    /// A surface can use the provider's native ARGB directly when no pixel interpretation is required.
    var canUseNativeARGB: Bool {
        format.isNativeARGB && decode == nil && !isMask && mask == nil && maskingColors == nil
    }

    func copy(layout: ImagePixelLayout? = nil, colorSpace: Ref? = nil, provider: Ref? = nil,
              metadata: ImageMetadata? = nil, mask: Ref? = nil, maskingColors: [Double]? = nil) -> ImageState {
        let format = layout.map { PixelFormat(bitsPerComponent: $0.bitsPerComponent, bitsPerPixel: $0.bitsPerPixel,
                                              colorComponents: $0.colorComponents, bitmapInfo: $0.bitmapInfo) } ?? self.format
        let state = ImageState(width: layout?.width ?? width, height: layout?.height ?? height,
                               format: format, bytesPerRow: layout?.bytesPerRow ?? bytesPerRow,
                               space: colorSpace ?? space, provider: provider ?? self.provider,
                               shouldInterpolate: shouldInterpolate, renderingIntent: renderingIntent,
                               isMask: isMask, decode: decode, metadata: metadata ?? self.metadata,
                               mask: mask ?? self.mask, maskingColors: maskingColors ?? self.maskingColors)
        state.typeIdentifier = typeIdentifier
        return state
    }

    /// The pixels as premultiplied RGBA, with any coverage applied.
    func renderedImage() -> Silica.Image? {
        guard let layout, let bytes = DataProviders.bytes(provider) else { return nil }
        let space = ColorSpaces.state(space)
        guard let pixels = layout.renderedImage(Data(bytes), space: space?.descriptor, decode: decode?.map { Double($0) },
                                                indexedTable: space?.table ?? [], base: ColorSpaces.state(space?.base)?.descriptor,
                                                maskingColors: maskingColors) else { return nil }
        guard let mask = Images.state(mask) else { return pixels }
        guard let coverage = mask.renderedImage() else { return nil }
        return applyImageMask(pixels, coverage: coverage, inverseMask: mask.isMask)
    }

    /// The pixels as premultiplied RGBA, cached for repeated draws.
    var bitmap: Bitmap {
        if let cached { return cached }
        let bitmap: Bitmap
        if let image = renderedImage() {
            bitmap = Bitmap(width: width, height: height, pixels: Array(image.data))
        } else {
            bitmap = Bitmap(width: width, height: height)
        }
        cached = bitmap
        return bitmap
    }
}

@ObjCClass("CGImage")
public final class CGImageObject: NSObject {
    static let states = StateTable<ImageState>()

    @ObjCMethod("dealloc")
    func dealloc() {
        CGImageObject.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: CGImageObject.objCClass.pointer)
    }

    @ObjCMethod("_cfTypeID") func cfTypeID() -> UInt { TypeIDs.image }

    @ObjCMethod("description")
    func description() -> String {
        guard let state = Images.state(objcObject) else { return "<CGImage \(objcObject)>" }
        return "<CGImage \(objcObject)> (IP) <<CGColorSpace>> width = \(state.width), height = \(state.height), "
            + "bpc = \(state.format.bitsPerComponent), bpp = \(state.format.bitsPerPixel), row bytes = \(state.bytesPerRow)"
    }
}

enum Images {
    static func state(_ image: Ref?) -> ImageState? { CGImageObject.states[image] }

    /// A new image (+1) of premultiplied RGBA pixels, or RGBX when opaque
    /// and `opaqueSkipsAlpha`.
    static func make(_ bitmap: Bitmap, format: PixelFormat = .rgbaPremultiplied, typeIdentifier: String? = nil) -> Ref {
        let space = CGColorSpaceCreateDeviceRGB()
        defer { ObjCRuntime.release(space) }
        var bytes = bitmap.pixels
        if format.alphaInfo == 5 {
            for index in stride(from: 3, to: bytes.count, by: 4) { bytes[index] = 255 }
        }
        let provider = DataProviders.make(bytes)
        defer { ObjCRuntime.release(provider) }
        let state = ImageState(width: bitmap.width, height: bitmap.height, format: format, bytesPerRow: bitmap.width * 4,
                               space: space, provider: provider)
        state.typeIdentifier = typeIdentifier
        return makeObject(CGImageObject.objCClass, CGImageObject.states, state)
    }
}

@c(_CGImageGetTypeID) public func CGImageGetTypeID() -> UInt { TypeIDs.image }

func createProviderImage(width: Int, height: Int, bits: Int, pixelBits: Int, row: Int, space: Ref?,
                         info: UInt32, provider: Ref?, decode: UnsafePointer<CGFloat>?, interpolate: Bool,
                         intent: Int32, isMask: Bool = false, headroom: Float? = nil) -> Ref? {
    guard let provider, isMask || space != nil,
          let layout = ImagePixelLayout(width: width, height: height, bitsPerComponent: bits, bitsPerPixel: pixelBits,
                                        bytesPerRow: row, colorComponents: isMask ? 1 : ColorSpaces.state(space)?.components ?? 0,
                                        bitmapInfo: info, isMask: isMask),
          width <= Int.max / 4 / height,
          let metadata = ImageMetadata(space: ColorSpaces.state(space)?.descriptor, isMask: isMask, headroom: headroom) else { return nil }
    let format = PixelFormat(bitsPerComponent: bits, bitsPerPixel: pixelBits, colorComponents: layout.colorComponents, bitmapInfo: info)
    let ranges = decode.map { Array(UnsafeBufferPointer(start: $0, count: layout.colorComponents * 2)) }
    let state = ImageState(width: width, height: height, format: format, bytesPerRow: row, space: space,
                           provider: provider, shouldInterpolate: interpolate, renderingIntent: intent, isMask: isMask,
                           decode: ranges, metadata: metadata)
    return makeObject(CGImageObject.objCClass, CGImageObject.states, state)
}

@c(perry_native_CGImageCreate)
public func CGImageCreate(_ width: Int, _ height: Int, _ bitsPerComponent: Int, _ bitsPerPixel: Int, _ bytesPerRow: Int, _ space: Ref?,
                          _ bitmapInfo: UInt32, _ provider: Ref?, _ decode: UnsafePointer<CGFloat>?, _ shouldInterpolate: Bool,
                          _ intent: Int32) -> Ref? {
    createProviderImage(width: width, height: height, bits: bitsPerComponent, pixelBits: bitsPerPixel, row: bytesPerRow,
                        space: space, info: bitmapInfo, provider: provider, decode: decode, interpolate: shouldInterpolate, intent: intent)
}

// After the eight integer registers, arm64 Darwin packs the decode pointer,
// interpolation byte, and four-byte rendering intent into two stack slots.
// Linux assigns each scalar its own slot. Unpack the final Darwin slot before
// entering the native implementation.
#if arch(arm64)
@c(_CGImageCreate)
public func darwinImageCreate(_ width: Int, _ height: Int, _ bits: Int, _ pixelBits: Int, _ row: Int, _ space: Ref?,
                              _ info: UInt32, _ provider: Ref?, _ decode: UnsafePointer<CGFloat>?, _ options: UInt64) -> Ref? {
    CGImageCreate(width, height, bits, pixelBits, row, space, info, provider, decode,
                  options & 0xff != 0, Int32(bitPattern: UInt32(truncatingIfNeeded: options >> 32)))
}
#else
@c(_CGImageCreate)
public func darwinImageCreate(_ width: Int, _ height: Int, _ bits: Int, _ pixelBits: Int, _ row: Int, _ space: Ref?,
                              _ info: UInt32, _ provider: Ref?, _ decode: UnsafePointer<CGFloat>?, _ interpolate: Bool,
                              _ intent: Int32) -> Ref? {
    CGImageCreate(width, height, bits, pixelBits, row, space, info, provider, decode, interpolate, intent)
}
#endif

@c(_CGImageMaskCreate)
public func CGImageMaskCreate(_ width: Int, _ height: Int, _ bitsPerComponent: Int, _ bitsPerPixel: Int, _ bytesPerRow: Int,
                              _ provider: Ref?, _ decode: UnsafePointer<CGFloat>?, _ shouldInterpolate: Bool) -> Ref? {
    createProviderImage(width: width, height: height, bits: bitsPerComponent, pixelBits: bitsPerPixel, row: bytesPerRow,
                        space: nil, info: 0, provider: provider, decode: decode, interpolate: shouldInterpolate, intent: 0, isMask: true)
}

@c(_CGImageCreateCopy)
public func CGImageCreateCopy(_ image: Ref?) -> Ref? {
    Images.state(image).map { makeObject(CGImageObject.objCClass, CGImageObject.states, $0.copy()) }
}

@c(_CGImageCreateCopyWithColorSpace)
public func CGImageCreateCopyWithColorSpace(_ image: Ref?, _ space: Ref?) -> Ref? {
    guard let state = Images.state(image), !state.isMask, let space,
          let descriptor = ColorSpaces.state(space)?.descriptor,
          ColorSpaces.state(state.space)?.model == descriptor.model, state.format.colorComponents == descriptor.components else { return nil }
    return makeObject(CGImageObject.objCClass, CGImageObject.states, state.copy(colorSpace: space))
}

/// The rectangle is in pixels from the top-left, clipped to the image.
@DarwinC("_CGImageCreateWithImageInRect")
public func CGImageCreateWithImageInRect(_ image: Ref?, _ rect: CGRect) -> Ref? {
    guard let state = Images.state(image), let layout = state.layout,
          let crop = layout.cropped(x: Double(rect.origin.x), y: Double(rect.origin.y), width: Double(rect.size.width),
                                    height: Double(rect.size.height)) else { return nil }
    let provider = DataProviders.make(storage: DataProviderStorage(read: {
        DataProviders.bytes(state.provider).flatMap { layout.cropData(Data($0), layout: crop.layout, x: crop.x, y: crop.y) }
    }), info: nil)
    defer { ObjCRuntime.release(provider) }
    return makeObject(CGImageObject.objCClass, CGImageObject.states, state.copy(layout: crop.layout, provider: provider))
}

@c(_CGImageCreateWithMask)
public func CGImageCreateWithMask(_ image: Ref?, _ mask: Ref?) -> Ref? {
    guard let state = Images.state(image), !state.isMask, let mask,
          let maskState = Images.state(mask),
          maskState.isMask || (ColorSpaces.state(maskState.space)?.model == 0 && !maskState.format.hasAlpha) else { return nil }
    return makeObject(CGImageObject.objCClass, CGImageObject.states, state.copy(mask: mask))
}

@c(_CGImageGetWidth) public func CGImageGetWidth(_ image: Ref?) -> Int { Images.state(image)?.width ?? 0 }
@c(_CGImageGetHeight) public func CGImageGetHeight(_ image: Ref?) -> Int { Images.state(image)?.height ?? 0 }
/// bool CGImageGetHeadroom(CGImageRef, float *headroom): the image's content
/// headroom, the brightest it is relative to SDR white. Images here are
/// decoded and drawn as SDR, whose headroom is 1, as Darwin answers for them.
@c(_CGImageGetHeadroom)
public func CGImageGetHeadroom(_ image: Ref?, _ headroom: UnsafeMutablePointer<Float>?) -> Bool {
    guard image != nil else { return false }
    headroom?.pointee = Images.state(image)?.metadata.headroom ?? 0
    return true
}

@c(_CGImageGetBitsPerComponent) public func CGImageGetBitsPerComponent(_ image: Ref?) -> Int { Images.state(image)?.format.bitsPerComponent ?? 0 }
@c(_CGImageGetBitsPerPixel) public func CGImageGetBitsPerPixel(_ image: Ref?) -> Int { Images.state(image)?.format.bitsPerPixel ?? 0 }
@c(_CGImageGetBytesPerRow) public func CGImageGetBytesPerRow(_ image: Ref?) -> Int { Images.state(image)?.bytesPerRow ?? 0 }
@c(_CGImageGetColorSpace) public func CGImageGetColorSpace(_ image: Ref?) -> Ref? { Images.state(image)?.space }
@c(_CGImageGetAlphaInfo) public func CGImageGetAlphaInfo(_ image: Ref?) -> UInt32 { Images.state(image)?.format.alphaInfo ?? 0 }
@c(_CGImageGetBitmapInfo) public func CGImageGetBitmapInfo(_ image: Ref?) -> UInt32 { Images.state(image)?.format.bitmapInfo ?? 0 }
@c(_CGImageGetByteOrderInfo) public func CGImageGetByteOrderInfo(_ image: Ref?) -> UInt32 { Images.state(image)?.format.byteOrder ?? 0 }
@c(_CGImageGetPixelFormatInfo) public func CGImageGetPixelFormatInfo(_ image: Ref?) -> UInt32 { Images.state(image)?.layout?.pixelFormat ?? 0 }
@c(_CGImageGetDataProvider) public func CGImageGetDataProvider(_ image: Ref?) -> Ref? { Images.state(image)?.provider }
@c(_CGImageGetShouldInterpolate) public func CGImageGetShouldInterpolate(_ image: Ref?) -> Bool { Images.state(image)?.shouldInterpolate ?? false }
@c(_CGImageGetRenderingIntent) public func CGImageGetRenderingIntent(_ image: Ref?) -> Int32 { Images.state(image)?.renderingIntent ?? 0 }
@c(_CGImageGetDecode) public func CGImageGetDecode(_ image: Ref?) -> UnsafePointer<CGFloat>? { Images.state(image)?.decodePointer }
@c(_CGImageIsMask) public func CGImageIsMask(_ image: Ref?) -> Bool { Images.state(image)?.isMask ?? false }

@c(_CGImageGetUTType)
public func CGImageGetUTType(_ image: Ref?) -> Ref? {
    Images.state(image)?.typeIdentifier.map { ConstantStrings.make($0) }
}

@c(_CGImageRetain) public func CGImageRetain(_ image: Ref?) -> Ref? { ObjCRuntime.retain(image) }
@c(_CGImageRelease) public func CGImageRelease(_ image: Ref?) { ObjCRuntime.release(image) }

// CoreGraphics' byte blits operate on scanlines. ProKit decompresses
// theme images as runs of literal bytes and repeated 32-bit pixels.
@c(_CGBlt_fillBytes)
public func CGBlt_fillBytes(_ width: Int32, _ height: Int32, _ pixel: UInt32, _ destination: UnsafeMutableRawPointer?,
                            _ stride: Int32, _ flags: UInt32) {
    guard let destination, width > 0, height > 0 else { return }
    withUnsafeBytes(of: pixel) { pattern in
        for row in 0..<Int(height) {
            let start = destination.advanced(by: row * Int(stride))
            var offset = 0
            while offset + 4 <= Int(width) {
                start.storeBytes(of: pixel, toByteOffset: offset, as: UInt32.self)
                offset += 4
            }
            for index in offset..<Int(width) {
                start.storeBytes(of: pattern[index % 4], toByteOffset: index, as: UInt8.self)
            }
        }
    }
}

@c(_CGBlt_copyBytes)
public func CGBlt_copyBytes(_ width: Int32, _ height: Int32, _ source: UnsafeRawPointer?, _ destination: UnsafeMutableRawPointer?,
                            _ sourceStride: Int32, _ destinationStride: Int32, _ flags: UInt32) {
    guard let source, let destination, width > 0, height > 0 else { return }
    let backwards = sourceStride == destinationStride && (Int(bitPattern: destination) > Int(bitPattern: source)) == (sourceStride > 0)
    for index in 0..<Int(height) {
        let row = backwards ? Int(height) - 1 - index : index
        memmove(destination.advanced(by: row * Int(destinationStride)), source.advanced(by: row * Int(sourceStride)), Int(width))
    }
}

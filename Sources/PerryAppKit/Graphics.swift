import AppKitPrivate
import CPerryGeometry
import Glibc
import PerryAssetCatalog
import PerryCoreTextShared
import PerryObjCInterop

// NSColor, NSFont, NSImage, NSGraphicsContext and NSBezierPath. Colors keep
// their components and set themselves in the current context; fonts their
// name, size and traits, which text is measured and drawn in through
// CoreGraphics; images the bitmap ImageIO decodes from their file or data.
// The current context is the one a view draws its layer into.

/// A recursive lock for the shared system colors, which are made while it is
/// held by code that asks for other system colors.
private final class SystemColorsLock: @unchecked Sendable {
    private var mutex = pthread_mutex_t()

    init() {
        var attributes = pthread_mutexattr_t()
        pthread_mutexattr_init(&attributes)
        pthread_mutexattr_settype(&attributes, Int32(PTHREAD_MUTEX_RECURSIVE))
        pthread_mutex_init(&mutex, &attributes)
        pthread_mutexattr_destroy(&attributes)
    }

    func lock() { pthread_mutex_lock(&mutex) }
    func unlock() { pthread_mutex_unlock(&mutex) }
}

// ProKit installs its color conversions on the concrete class used
// for colors initialized with an explicit color space.
@ObjCClass("NSColorSpaceColor")
final class NSColorSpaceColor: NSColor {}

@ObjCClass("NSColor")
open class NSColor: NSObject {
    nonisolated(unsafe) private static var ignoresImportedAlpha = false

    @ObjCClassMethod("ignoresAlpha")
    static func ignoresAlpha() -> Bool { ignoresImportedAlpha }

    @ObjCClassMethod("setIgnoresAlpha:")
    static func setIgnoresAlpha(_ value: Bool) { ignoresImportedAlpha = value }

    var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 1
    /// A system color's name: "System", "controlTextColor".
    var catalogName: String?
    var colorName: String?
    /// A pattern color's image, which it is drawn as its average stands in for.
    var patternImage: NSObject?
    private var cgColor: CGRef?
    private var headroom: CGFloat = 1
    private var extendedRGB = false
    private var effectSource: NSColor?
    private var effect: Int?

    @ObjCMethod("init")
    public required override init() { super.init() }

    init(red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat) {
        super.init()
        (self.red, self.green, self.blue, self.alpha) = (red, green, blue, alpha)
    }

    convenience init(white: CGFloat, alpha: CGFloat) { self.init(red: white, green: white, blue: white, alpha: alpha) }

    /// A system color, under its catalog name.
    convenience init(named name: String, white: CGFloat, alpha: CGFloat = 1) {
        self.init(named: name, red: white, green: white, blue: white, alpha: alpha)
    }

    convenience init(named name: String, red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat = 1) {
        self.init(red: red, green: green, blue: blue, alpha: alpha)
        (catalogName, colorName) = ("System", name)
        // Its components are for this appearance, as a system color's are
        // on macOS: kept, it takes another's when drawn.
        markResolved()
    }

    /// NSColor's keyed archive: NSColorSpace 1 and 2 are RGB ("NSRGB": "r g
    /// b a"), 3 and 4 gray ("NSWhite": "w a"), 5 a CMYK or custom space's
    /// components, 6 a catalog color by name, with its value under
    /// "NSColor"; 10 and 11 a component list ("NSComponents"). A colour of a
    /// space of its own (NSCustomColorSpace, sRGB as Xcode picks colours)
    /// has its components too, which are read before its converted RGB.
    @ObjCMethod("initWithCoder:")
    public required init(coder: NSObject?) {
        super.init()
        guard let coder else { return }
        let decoded = Coder(coder: coder)
        guard decoded.isKeyed else {
            decodeTypedStream(decoded)
            return
        }
        func numbers(_ key: String) -> [CGFloat] {
            guard let bytes = decoded.bytes(key) else { return [] }
            return String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self).split(separator: " ").compactMap { Double($0) }.map { CGFloat($0) }
        }
        let components = numbers("NSComponents")
        switch components.count >= 2 ? 10 : decoded.integer("NSColorSpace") {
        case 1, 2:
            let v = numbers("NSRGB")
            if v.count >= 3 { (red, green, blue, alpha) = (v[0], v[1], v[2], v.count > 3 ? v[3] : 1) }
        case 3, 4:
            let v = numbers("NSWhite")
            if let white = v.first { (red, green, blue, alpha) = (white, white, white, v.count > 1 ? v[1] : 1) }
        case 6:
            catalogName = decoded.string("NSCatalogName")
            colorName = decoded.string("NSColorName")
            if let name = colorName, let system = NSColor.system(name) {
                (red, green, blue, alpha) = (system.red, system.green, system.blue, system.alpha)
                markResolved()
            } else if let fallback = decoded.object("NSColor")?.as(NSColor.self) {
                (red, green, blue, alpha) = (fallback.red, fallback.green, fallback.blue, fallback.alpha)
            }
        default:
            let v = components
            if v.count >= 4 { (red, green, blue, alpha) = (v[0], v[1], v[2], v[3]) } else if v.count >= 2 {
                (red, green, blue, alpha) = (v[0], v[0], v[0], v[1])
            } else if let fallback = numbers("NSRGB").first {
                (red, green, blue) = (fallback, fallback, fallback)
            }
        }
    }

    /// What decodeTypedStream reads: a catalog color by its names and
    /// value, else calibrated white or calibrated RGB.
    private func encodeTypedStream(_ encoder: Encoder) {
        if let catalogName, let colorName {
            encoder.value("c", Int8(6))
            encoder.nextObject(NSObject(objCReturnValue: catalogName.objCReturnValue()))
            encoder.nextObject(NSObject(objCReturnValue: colorName.objCReturnValue()))
            encoder.nextObject(NSColor(red: red, green: green, blue: blue, alpha: alpha))
        } else if red == green && green == blue {
            encoder.value("c", Int8(3))
            for component in [red, alpha] { encoder.value("f", Float(component)) }
        } else {
            encoder.value("c", Int8(1))
            for component in [red, green, blue, alpha] { encoder.value("f", Float(component)) }
        }
    }

    /// NSColor as NSArchiver writes it: its color space as a char (1 and 2
    /// RGB, 3 and 4 gray, 5 CMYK, 6 a catalog color), then its components
    /// as floats ("ffff", "ff", "fffff"), or the catalog's name, the
    /// color's and its value as objects.
    private func decodeTypedStream(_ decoded: Coder) {
        func float() -> CGFloat { CGFloat(decoded.value("f", Float(0))) }
        switch decoded.value("c", Int8(0)) {
        case 1, 2:
            (red, green, blue, alpha) = (float(), float(), float(), float())
        case 3, 4:
            let white = float()
            (red, green, blue, alpha) = (white, white, white, float())
        case 5:
            let (c, m, y, k) = (float(), float(), float(), float())
            (red, green, blue, alpha) = ((1 - c) * (1 - k), (1 - m) * (1 - k), (1 - y) * (1 - k), float())
        case 6:
            catalogName = decoded.nextObject()?.stringValue
            colorName = decoded.nextObject()?.stringValue
            let fallback = decoded.nextObject()?.as(NSColor.self)
            if let name = colorName, let system = NSColor.system(name) {
                (red, green, blue, alpha) = (system.red, system.green, system.blue, system.alpha)
                markResolved()
            } else if let fallback {
                (red, green, blue, alpha) = (fallback.red, fallback.green, fallback.blue, fallback.alpha)
            }
        default:
            break
        }
    }

    /// A system color by catalog and name, with its value as an RGB color
    /// under "NSColor"; another as calibrated RGB ("NSRGB"), or calibrated
    /// white ("NSWhite") when it is gray: each component list as text.
    @ObjCMethod("encodeWithCoder:")
    func encode(with coder: NSObject?) {
        guard let coder else { return }
        let encoder = Encoder(coder: coder)
        guard encoder.isKeyed else {
            encodeTypedStream(encoder)
            return
        }
        func text(_ values: [CGFloat]) -> [UInt8] {
            Array(values.map { value in
                let number = Double(value)
                return number == number.rounded() ? String(Int(number)) : String(number)
            }.joined(separator: " ").utf8) + [0]
        }
        if let catalogName, let colorName {
            encoder.integer(6, "NSColorSpace")
            encoder.string(catalogName, "NSCatalogName")
            encoder.string(colorName, "NSColorName")
            encoder.object(NSColor(red: red, green: green, blue: blue, alpha: alpha), "NSColor")
        } else if red == green && green == blue {
            encoder.integer(3, "NSColorSpace")
            encoder.bytes(text(alpha == 1 ? [red] : [red, alpha]), "NSWhite")
        } else {
            encoder.integer(1, "NSColorSpace")
            encoder.bytes(text(alpha == 1 ? [red, green, blue] : [red, green, blue, alpha]), "NSRGB")
        }
    }

    deinit { if let cgColor { CG.release(cgColor) } }

    /// For a system color, the appearance its components are for: it takes
    /// the current one's when drawn, as AppKit's dynamic colors do.
    var resolvedAppearance: String?
    /// The desktop's appearance its components are for, counted by
    /// Appearances.generation: its accent changes system colors too.
    var resolvedGeneration = 0

    /// Whether the components are for another appearance than the one
    /// drawing happens in, or for the desktop's before it changed.
    var isStale: Bool { resolvedAppearance != NSAppearance.currentDrawingAppearance().name || resolvedGeneration != Appearances.generation }

    func markResolved() {
        resolvedAppearance = NSAppearance.currentDrawingAppearance().name
        resolvedGeneration = Appearances.generation
    }

    /// Resolve appearance changes against the same catalog, including framework bundles.
    var colorAsset: (name: String, catalog: CompiledAssetCatalog)?

    /// A dynamic color's block (+colorWithName:dynamicProvider:), which
    /// gives its color for an appearance.
    var provider: ObjCBlock?

    /// Takes the provider's color for the current appearance.
    func resolveProvider() {
        guard let provider else { return }
        typealias Provider = @convention(c) (UnsafeMutableRawPointer, UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer?
        markResolved()
        guard let made = provider.function(as: Provider.self)(provider.object, NSAppearance.currentAppearance().objcObject),
              let color = NSObject(objcObject: made, ownership: .retain).as(NSColor.self) else { return }
        if color !== self { color.refreshAppearance() }
        (red, green, blue, alpha) = (color.red, color.green, color.blue, color.alpha)
        patternImage = color.patternImage
        headroom = color.headroom
        extendedRGB = color.extendedRGB
    }

    /// Refreshes dynamic components when the drawing appearance changes.
    private func refreshAppearance() {
        if let effectSource, let effect, isStale {
            effectSource.refreshAppearance()
            let components = ColorEffects.systemEffect(effect, color: [effectSource.red, effectSource.green, effectSource.blue, effectSource.alpha].map { Double($0) },
                                                        appearanceName: NSAppearance.currentDrawingAppearance().name)
            (red, green, blue, alpha) = (CGFloat(components[0]), CGFloat(components[1]), CGFloat(components[2]), CGFloat(components[3]))
            markResolved()
            if let cgColor { CG.release(cgColor) }
            cgColor = nil
        } else if provider != nil, isStale {
            resolveProvider()
            if let cgColor { CG.release(cgColor) }
            cgColor = nil
        } else if resolvedAppearance != nil, isStale, let name = colorName, let system = NSColor.makeSystem(name) {
            (red, green, blue, alpha) = (system.red, system.green, system.blue, system.alpha)
            markResolved()
            if let cgColor { CG.release(cgColor) }
            cgColor = nil
        } else if let colorAsset, isStale, let asset = AppKitAssets.color(named: colorAsset.name, in: colorAsset.catalog) {
            (red, green, blue, alpha) = (asset.red, asset.green, asset.blue, asset.alpha)
            markResolved()
            if let cgColor { CG.release(cgColor) }
            cgColor = nil
        }
    }

    /// The color as a CGColor, made once per effective appearance.
    var cgColorRef: CGRef? {
        refreshAppearance()
        if let cgColor { return cgColor }
        guard CG.ready else { return nil }
        if extendedRGB, let space = NSColorSpace.extendedSRGBColorSpace().cgColorSpace(),
           let symbol = Symbols.symbol("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", "perry_native_CGColorCreateWithContentHeadroom") {
            typealias Create = @convention(c) (Float, CGRef?, CGFloat, CGFloat, CGFloat, CGFloat) -> CGRef?
            cgColor = unsafeBitCast(symbol, to: Create.self)(Float(headroom), space, red, green, blue, alpha)
        }
        if cgColor == nil { cgColor = CG.colorCreateSRGB(red, green, blue, alpha) }
        return cgColor
    }

    @ObjCClassMethod("colorWithRed:green:blue:alpha:")
    static func color(red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat) -> NSColor { NSColor(red: red, green: green, blue: blue, alpha: alpha) }

    @ObjCClassMethod("colorWithRed:green:blue:alpha:exposure:")
    static func color(red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat, exposure: CGFloat) -> NSColor {
        color(red: red, green: green, blue: blue, alpha: alpha, linearExposure: CGFloat(ColorEffects.linearExposure(Double(exposure))))
    }

    @ObjCClassMethod("colorWithRed:green:blue:alpha:linearExposure:")
    static func color(red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat, linearExposure: CGFloat) -> NSColor {
        let exposure = max(1, linearExposure)
        let values = [red, green, blue].map { CGFloat(ColorEffects.exposedComponent(Double($0), multiplier: Double(exposure))) }
        let color = NSColor(red: values[0], green: values[1], blue: values[2], alpha: exposure > 1 ? max(0, min(1, alpha)) : alpha)
        color.headroom = exposure
        color.extendedRGB = exposure > 1 || values.contains { $0 < 0 || $0 > 1 }
        return color
    }

    @ObjCMethod("linearExposure")
    func linearExposure() -> CGFloat { refreshAppearance(); return headroom }

    @ObjCMethod("colorByApplyingContentHeadroom:")
    func applyingContentHeadroom(_ headroom: CGFloat) -> NSColor {
        refreshAppearance()
        guard patternImage == nil else { return self }
        let color = NSColor(red: red, green: green, blue: blue, alpha: alpha)
        color.headroom = max(1, headroom)
        color.extendedRGB = true
        return color
    }

    @ObjCMethod("standardDynamicRangeColor")
    func standardDynamicRangeColor() -> NSColor {
        refreshAppearance()
        guard extendedRGB else { return self }
        let values = [red, green, blue].map {
            max(0, min(1, CGFloat(ColorEffects.exposedComponent(Double($0), multiplier: 1 / Double(headroom)))))
        }
        return NSColor(red: values[0], green: values[1], blue: values[2], alpha: max(0, min(1, alpha)))
    }

    @ObjCClassMethod("colorWithColorSpace:components:count:")
    static func color(in space: NSColorSpace?, components: UnsafePointer<CGFloat>?, count: Int) -> NSColor? {
        guard let space, let components, count == space.numberOfColorComponents() + 1 else { return nil }
        switch space.model {
        case 0: return NSColorSpaceColor(white: components[0], alpha: components[1])
        case 1: return NSColorSpaceColor(red: components[0], green: components[1], blue: components[2], alpha: components[3])
        case 2:
            return color(deviceCyan: components[0], magenta: components[1], yellow: components[2],
                         black: components[3], alpha: components[4])
        default: return nil
        }
    }
    /// A Core Image color's components; Core Image is QuartzCore's.
    @ObjCClassMethod("colorWithCIColor:")
    static func color(ciColor: NSObject?) -> NSColor {
        typealias Component = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer) -> CGFloat
        guard let color = ciColor?.objcObject else { return NSColor(red: 0, green: 0, blue: 0, alpha: 1) }
        func component(_ name: String) -> CGFloat { unsafeBitCast(ObjCRuntime.msgSend, to: Component.self)(color, ObjCRuntime.selector(name)) }
        return NSColor(red: component("red"), green: component("green"), blue: component("blue"), alpha: component("alpha"))
    }
    @ObjCClassMethod("colorWithSRGBRed:green:blue:alpha:")
    static func color(sRGBRed red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat) -> NSColor { NSColor(red: red, green: green, blue: blue, alpha: alpha) }
    @ObjCClassMethod("colorWithCalibratedRed:green:blue:alpha:")
    static func color(calibratedRed red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat) -> NSColor { NSColor(red: red, green: green, blue: blue, alpha: alpha) }
    @ObjCClassMethod("colorWithDeviceRed:green:blue:alpha:")
    static func color(deviceRed red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat) -> NSColor { NSColor(red: red, green: green, blue: blue, alpha: alpha) }
    @ObjCClassMethod("colorWithDeviceCyan:magenta:yellow:black:alpha:")
    static func color(deviceCyan cyan: CGFloat, magenta: CGFloat, yellow: CGFloat, black: CGFloat, alpha: CGFloat) -> NSColor {
        let light = 1 - black
        return NSColor(red: (1 - cyan) * light, green: (1 - magenta) * light, blue: (1 - yellow) * light, alpha: alpha)
    }
    @ObjCClassMethod("colorWithDisplayP3Red:green:blue:alpha:")
    static func color(displayP3Red red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat) -> NSColor { NSColor(red: red, green: green, blue: blue, alpha: alpha) }
    @ObjCClassMethod("colorWithWhite:alpha:")
    static func color(white: CGFloat, alpha: CGFloat) -> NSColor { NSColor(white: white, alpha: alpha) }
    @ObjCClassMethod("colorWithCalibratedWhite:alpha:")
    static func color(calibratedWhite white: CGFloat, alpha: CGFloat) -> NSColor { NSColor(white: white, alpha: alpha) }
    @ObjCClassMethod("colorWithDeviceWhite:alpha:")
    static func color(deviceWhite white: CGFloat, alpha: CGFloat) -> NSColor { NSColor(white: white, alpha: alpha) }
    @ObjCClassMethod("colorWithGenericGamma22White:alpha:")
    static func color(gamma22White white: CGFloat, alpha: CGFloat) -> NSColor { NSColor(white: white, alpha: alpha) }
    @ObjCClassMethod("colorWithHue:saturation:brightness:alpha:")
    static func color(hue: CGFloat, saturation: CGFloat, brightness: CGFloat, alpha: CGFloat) -> NSColor {
        let components = AppKitPrivate.rgb(hue: hue, saturation: saturation, brightness: brightness)
        return NSColor(red: components[0], green: components[1], blue: components[2], alpha: alpha)
    }
    @ObjCClassMethod("colorWithCalibratedHue:saturation:brightness:alpha:")
    static func color(calibratedHue hue: CGFloat, saturation: CGFloat, brightness: CGFloat, alpha: CGFloat) -> NSColor {
        color(hue: hue, saturation: saturation, brightness: brightness, alpha: alpha)
    }
    @ObjCClassMethod("colorWithDeviceHue:saturation:brightness:alpha:")
    static func color(deviceHue hue: CGFloat, saturation: CGFloat, brightness: CGFloat, alpha: CGFloat) -> NSColor {
        color(hue: hue, saturation: saturation, brightness: brightness, alpha: alpha)
    }
    @ObjCClassMethod("colorWithCGColor:")
    static func color(cgColor: UnsafeMutableRawPointer?) -> NSColor? {
        guard let cgColor, CG.ready, let components = CG.colorGetComponents(cgColor) else { return nil }
        let count = CG.colorGetNumberOfComponents(cgColor)
        if count >= 4 {
            let color = NSColor(red: components[0], green: components[1], blue: components[2], alpha: components[3])
            if let symbol = Symbols.symbol("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", "_CGColorGetContentHeadroom") {
                let value = unsafeBitCast(symbol, to: (@convention(c) (CGRef?) -> Float).self)(cgColor)
                color.headroom = max(1, CGFloat(value))
                color.extendedRGB = value > 1 || [color.red, color.green, color.blue].contains { $0 < 0 || $0 > 1 }
            }
            return color
        }
        if count == 2 { return NSColor(white: components[0], alpha: components[1]) }
        return nil
    }
    @ObjCClassMethod("colorWithPatternImage:")
    static func color(patternImage: NSObject?) -> NSColor {
        let color = NSColor(white: 0.9, alpha: 1)
        color.patternImage = patternImage
        return color
    }
    @ObjCMethod("patternImage") func colorPatternImage() -> NSObject? { patternImage }
    /// A system color by name, else the app's asset catalog's.
    @ObjCClassMethod("colorNamed:")
    static func color(named name: String?) -> NSColor? { name.flatMap { system($0) ?? AppKitAssets.color(named: $0) } }
    @ObjCClassMethod("colorNamed:bundle:")
    static func color(named name: String?, bundle: NSObject?) -> NSColor? {
        guard let bundle else { return color(named: name) }
        guard let name, let resources = Send.object(bundle.objcObject, "resourcePath").map(String.init(objCArgument:)),
              let catalog = AppKitAssets.catalog(resources: resources) else { return nil }
        return AppKitAssets.color(named: name, in: catalog)
    }
    /// A color that asks `provider` for its color in each appearance it is
    /// drawn in.
    @ObjCClassMethod("colorWithName:dynamicProvider:")
    static func color(name: String?, dynamicProvider provider: ObjCBlock?) -> NSColor {
        let color = NSColor()
        color.provider = provider
        color.catalogName = "#$customDynamic"
        color.colorName = name ?? String(UInt(bitPattern: color.objcObject), radix: 16)
        color.resolveProvider()
        return color
    }
    @ObjCClassMethod("colorWithCatalogName:colorName:")
    static func color(catalogName: String?, colorName: String?) -> NSColor? {
        guard catalogName == "System", let colorName, SystemColorPalette.contains(colorName) || colorName == "contentBackgroundColor" || colorName == "_sourceListBackgroundColor" else { return nil }
        return system(colorName)
    }

    /// The system's named colors, in the current appearance: macOS's light
    /// one, or its dark one when the desktop prefers dark; those the accent
    /// tints in the desktop's accent, when it has one.
    static func system(_ name: String) -> NSColor? {
        guard let color = makeSystem(name) else { return nil }
        // The same color each time, as macOS's constant colors are: a
        // program may keep one it was given without retaining it, as
        // Firefox does with +whiteColor in its toolbar window, and release
        // it later, which a new color each time would not survive. A shared
        // one holds references enough for such releases.
        let key = name
        sharedSystemColorsLock.lock()
        defer { sharedSystemColorsLock.unlock() }
        if let shared = sharedSystemColors[key] {
            shared.refreshAppearance()
            return shared
        }
        for _ in 0..<1024 { ObjCRuntime.retain(color.objcObject) }
        sharedSystemColors[key] = color
        return color
    }

    nonisolated(unsafe) private static var sharedSystemColors: [String: NSColor] = [:]
    private static let sharedSystemColorsLock = SystemColorsLock()

    private static func makeSystem(_ name: String) -> NSColor? {
        if let accent = Appearances.desktop.accentColor(named: name, dark: Appearances.currentIsDark) {
            return NSColor(named: name, red: CGFloat(accent.red), green: CGFloat(accent.green), blue: CGFloat(accent.blue), alpha: CGFloat(accent.alpha))
        }
        if let value = SystemColorPalette.color(named: name, appearanceName: NSAppearance.currentDrawingAppearance().name) {
            return NSColor(named: name, red: CGFloat(value.red), green: CGFloat(value.green),
                           blue: CGFloat(value.blue), alpha: CGFloat(value.alpha))
        }
        // The component-based standard colors are independent of appearance.
        let standard: [String: (CGFloat, CGFloat, CGFloat, CGFloat)] = [
            "clearColor": (0, 0, 0, 0), "blackColor": (0, 0, 0, 1), "whiteColor": (1, 1, 1, 1),
            "grayColor": (0.5, 0.5, 0.5, 1), "lightGrayColor": (2.0 / 3, 2.0 / 3, 2.0 / 3, 1), "darkGrayColor": (1.0 / 3, 1.0 / 3, 1.0 / 3, 1),
            "redColor": (1, 0, 0, 1), "greenColor": (0, 1, 0, 1), "blueColor": (0, 0, 1, 1), "yellowColor": (1, 1, 0, 1),
            "orangeColor": (1, 0.5, 0, 1), "brownColor": (0.6, 0.4, 0.2, 1), "purpleColor": (0.5, 0, 0.5, 1),
            "cyanColor": (0, 1, 1, 1), "magentaColor": (1, 0, 1, 1)
        ]
        if let value = standard[name] {
            return NSColor(red: value.0, green: value.1, blue: value.2, alpha: value.3)
        }
        // Older nibs also refer to these private catalog entries.
        switch name {
        case "contentBackgroundColor":
            return NSColor(named: name, white: Appearances.currentIsDark ? 0.118 : 1)
        case "_sourceListBackgroundColor":
            if Appearances.currentIsDark { return NSColor(named: name, white: 0.176) }
            return NSColor(named: name, red: 0.91, green: 0.91, blue: 0.92)
        default: return nil
        }
    }

    @ObjCClassMethod("clearColor") static func clearColor() -> NSColor { system("clearColor")! }
    @ObjCClassMethod("blackColor") static func blackColor() -> NSColor { system("blackColor")! }
    @ObjCClassMethod("whiteColor") static func whiteColor() -> NSColor { system("whiteColor")! }
    @ObjCClassMethod("grayColor") static func grayColor() -> NSColor { system("grayColor")! }
    @ObjCClassMethod("lightGrayColor") static func lightGrayColor() -> NSColor { system("lightGrayColor")! }
    @ObjCClassMethod("darkGrayColor") static func darkGrayColor() -> NSColor { system("darkGrayColor")! }
    @ObjCClassMethod("redColor") static func redColor() -> NSColor { system("redColor")! }
    @ObjCClassMethod("greenColor") static func greenColor() -> NSColor { system("greenColor")! }
    @ObjCClassMethod("blueColor") static func blueColor() -> NSColor { system("blueColor")! }
    @ObjCClassMethod("yellowColor") static func yellowColor() -> NSColor { system("yellowColor")! }
    @ObjCClassMethod("orangeColor") static func orangeColor() -> NSColor { system("orangeColor")! }
    @ObjCClassMethod("brownColor") static func brownColor() -> NSColor { system("brownColor")! }
    @ObjCClassMethod("purpleColor") static func purpleColor() -> NSColor { system("purpleColor")! }
    @ObjCClassMethod("cyanColor") static func cyanColor() -> NSColor { system("cyanColor")! }
    @ObjCClassMethod("magentaColor") static func magentaColor() -> NSColor { system("magentaColor")! }
    @ObjCClassMethod("windowBackgroundColor") static func windowBackgroundColor() -> NSColor { system("windowBackgroundColor")! }
    @ObjCClassMethod("contentBackgroundColor") static func contentBackgroundColor() -> NSColor { system("contentBackgroundColor")! }
    @ObjCClassMethod("underPageBackgroundColor") static func underPageBackgroundColor() -> NSColor { system("underPageBackgroundColor")! }
    @ObjCClassMethod("controlColor") static func controlColor() -> NSColor { system("controlColor")! }
    @ObjCClassMethod("knobColor") static func knobColor() -> NSColor { system("knobColor")! }
    @ObjCClassMethod("controlHighlightColor") static func controlHighlightColor() -> NSColor { system("controlHighlightColor")! }
    @ObjCClassMethod("controlLightHighlightColor") static func controlLightHighlightColor() -> NSColor { system("controlLightHighlightColor")! }
    @ObjCClassMethod("controlShadowColor") static func controlShadowColor() -> NSColor { system("controlShadowColor")! }
    @ObjCClassMethod("controlDarkShadowColor") static func controlDarkShadowColor() -> NSColor { system("controlDarkShadowColor")! }
    @ObjCClassMethod("controlBackgroundColor") static func controlBackgroundColor() -> NSColor { system("controlBackgroundColor")! }
    @ObjCClassMethod("textColor") static func textColor() -> NSColor { system("textColor")! }
    @ObjCClassMethod("controlTextColor") static func controlTextColor() -> NSColor { system("controlTextColor")! }
    @ObjCClassMethod("disabledControlTextColor") static func disabledControlTextColor() -> NSColor { system("disabledControlTextColor")! }
    @ObjCClassMethod("labelColor") static func labelColor() -> NSColor { system("labelColor")! }
    @ObjCClassMethod("secondaryLabelColor") static func secondaryLabelColor() -> NSColor { system("secondaryLabelColor")! }
    @ObjCClassMethod("tertiaryLabelColor") static func tertiaryLabelColor() -> NSColor { system("tertiaryLabelColor")! }
    @ObjCClassMethod("quaternaryLabelColor") static func quaternaryLabelColor() -> NSColor { system("quaternaryLabelColor")! }
    @ObjCClassMethod("placeholderTextColor") static func placeholderTextColor() -> NSColor { system("placeholderTextColor")! }
    @ObjCClassMethod("textBackgroundColor") static func textBackgroundColor() -> NSColor { system("textBackgroundColor")! }
    @ObjCClassMethod("selectedTextBackgroundColor") static func selectedTextBackgroundColor() -> NSColor { system("selectedTextBackgroundColor")! }
    @ObjCClassMethod("selectedTextColor") static func selectedTextColor() -> NSColor { system("selectedTextColor")! }
    @ObjCClassMethod("selectedContentBackgroundColor") static func selectedContentBackgroundColor() -> NSColor { system("selectedContentBackgroundColor")! }
    @ObjCClassMethod("unemphasizedSelectedContentBackgroundColor")
    static func unemphasizedSelectedContentBackgroundColor() -> NSColor { system("unemphasizedSelectedContentBackgroundColor")! }
    @ObjCClassMethod("selectedControlColor") static func selectedControlColor() -> NSColor { system("selectedControlColor")! }
    /// A selection's background where it doesn't have the keyboard.
    @ObjCClassMethod("secondarySelectedControlColor")
    static func secondarySelectedControlColor() -> NSColor { system("secondarySelectedControlColor")! }
    @ObjCClassMethod("selectedControlTextColor") static func selectedControlTextColor() -> NSColor { system("selectedControlTextColor")! }
    @ObjCClassMethod("alternateSelectedControlColor") static func alternateSelectedControlColor() -> NSColor { system("alternateSelectedControlColor")! }
    @ObjCClassMethod("alternateSelectedControlTextColor")
    static func alternateSelectedControlTextColor() -> NSColor { system("alternateSelectedControlTextColor")! }
    /// The text of the highlighted item in a menu, and its highlight.
    @ObjCClassMethod("selectedMenuItemTextColor") static func selectedMenuItemTextColor() -> NSColor { system("selectedMenuItemTextColor")! }
    @ObjCClassMethod("selectedMenuItemColor") static func selectedMenuItemColor() -> NSColor { system("selectedMenuItemColor")! }
    @ObjCClassMethod("headerColor") static func headerColor() -> NSColor { system("headerColor")! }
    @ObjCClassMethod("headerTextColor") static func headerTextColor() -> NSColor { system("headerTextColor")! }
    @ObjCClassMethod("gridColor") static func gridColor() -> NSColor { system("gridColor")! }
    @ObjCClassMethod("separatorColor") static func separatorColor() -> NSColor { system("separatorColor")! }
    @ObjCClassMethod("linkColor") static func linkColor() -> NSColor { system("linkColor")! }
    @ObjCClassMethod("shadowColor") static func shadowColor() -> NSColor { system("shadowColor")! }
    @ObjCClassMethod("highlightColor") static func highlightColor() -> NSColor { system("highlightColor")! }
    @ObjCClassMethod("keyboardFocusIndicatorColor") static func keyboardFocusIndicatorColor() -> NSColor { system("keyboardFocusIndicatorColor")! }
    @ObjCClassMethod("controlAccentColor") static func controlAccentColor() -> NSColor { system("controlAccentColor")! }
    @ObjCClassMethod("windowFrameColor") static func windowFrameColor() -> NSColor { system("windowFrameColor")! }
    @ObjCClassMethod("scrollBarColor") static func scrollBarColor() -> NSColor { system("scrollBarColor")! }
    @ObjCClassMethod("systemBlueColor") static func systemBlueColor() -> NSColor { system("systemBlueColor")! }
    @ObjCClassMethod("systemRedColor") static func systemRedColor() -> NSColor { system("systemRedColor")! }
    @ObjCClassMethod("systemGreenColor") static func systemGreenColor() -> NSColor { system("systemGreenColor")! }
    @ObjCClassMethod("systemOrangeColor") static func systemOrangeColor() -> NSColor { system("systemOrangeColor")! }
    @ObjCClassMethod("systemYellowColor") static func systemYellowColor() -> NSColor { system("systemYellowColor")! }
    @ObjCClassMethod("systemPinkColor") static func systemPinkColor() -> NSColor { system("systemPinkColor")! }
    @ObjCClassMethod("systemPurpleColor") static func systemPurpleColor() -> NSColor { system("systemPurpleColor")! }
    @ObjCClassMethod("systemTealColor") static func systemTealColor() -> NSColor { system("systemTealColor")! }
    @ObjCClassMethod("systemIndigoColor") static func systemIndigoColor() -> NSColor { system("systemIndigoColor")! }
    @ObjCClassMethod("systemBrownColor") static func systemBrownColor() -> NSColor { system("systemBrownColor")! }
    @ObjCClassMethod("systemGrayColor") static func systemGrayColor() -> NSColor { system("systemGrayColor")! }
    @ObjCClassMethod("systemMintColor") static func systemMintColor() -> NSColor { system("systemMintColor")! }
    @ObjCClassMethod("systemCyanColor") static func systemCyanColor() -> NSColor { system("systemCyanColor")! }
    @ObjCClassMethod("systemFillColor") static func systemFillColor() -> NSColor { system("systemFillColor")! }
    @ObjCClassMethod("secondarySystemFillColor") static func secondarySystemFillColor() -> NSColor { system("secondarySystemFillColor")! }
    @ObjCClassMethod("tertiarySystemFillColor") static func tertiarySystemFillColor() -> NSColor { system("tertiarySystemFillColor")! }
    @ObjCClassMethod("findHighlightColor") static func findHighlightColor() -> NSColor { system("findHighlightColor")! }
    @ObjCClassMethod("quaternarySystemFillColor") static func quaternarySystemFillColor() -> NSColor { system("quaternarySystemFillColor")! }
    @ObjCClassMethod("quinaryLabelColor") static func quinaryLabelColor() -> NSColor { system("quinaryLabelColor")! }
    @ObjCClassMethod("quinarySystemFillColor") static func quinarySystemFillColor() -> NSColor { system("quinarySystemFillColor")! }
    @ObjCClassMethod("selectedKnobColor") static func selectedKnobColor() -> NSColor { system("selectedKnobColor")! }
    @ObjCClassMethod("textInsertionPointColor") static func textInsertionPointColor() -> NSColor { system("textInsertionPointColor")! }
    @ObjCClassMethod("unemphasizedSelectedTextBackgroundColor") static func unemphasizedSelectedTextBackgroundColor() -> NSColor { system("unemphasizedSelectedTextBackgroundColor")! }
    @ObjCClassMethod("unemphasizedSelectedTextColor") static func unemphasizedSelectedTextColor() -> NSColor { system("unemphasizedSelectedTextColor")! }
    @ObjCClassMethod("windowFrameTextColor") static func windowFrameTextColor() -> NSColor { system("windowFrameTextColor")! }
    @ObjCClassMethod("alternatingContentBackgroundColors")
    static func alternatingContentBackgroundColors() -> NSObject { NSMutableArray.of([controlBackgroundColor(), alternatingContentBackgroundColor()]) }
    static func alternatingContentBackgroundColor() -> NSColor { system("alternatingContentBackgroundColor")! }
    @ObjCClassMethod("controlAlternatingRowBackgroundColors")
    static func controlAlternatingRowBackgroundColors() -> NSObject { alternatingContentBackgroundColors() }
    /// Blue, or graphite for a gray accent.
    @ObjCClassMethod("currentControlTint") static func currentControlTint() -> UInt { UInt(Appearances.desktop.controlTint) }

    @ObjCMethod("redComponent") func redComponent() -> CGFloat { refreshAppearance(); return red }
    @ObjCMethod("greenComponent") func greenComponent() -> CGFloat { refreshAppearance(); return green }
    @ObjCMethod("blueComponent") func blueComponent() -> CGFloat { refreshAppearance(); return blue }
    @ObjCMethod("alphaComponent") func alphaComponent() -> CGFloat { refreshAppearance(); return alpha }
    @ObjCMethod("whiteComponent") func whiteComponent() -> CGFloat { refreshAppearance(); return (red + green + blue) / 3 }
    @ObjCMethod("hueComponent") func hueComponent() -> CGFloat { refreshAppearance(); return AppKitPrivate.hsb(red: red, green: green, blue: blue).0 }
    @ObjCMethod("saturationComponent") func saturationComponent() -> CGFloat { refreshAppearance(); return AppKitPrivate.hsb(red: red, green: green, blue: blue).1 }
    @ObjCMethod("brightnessComponent") func brightnessComponent() -> CGFloat { refreshAppearance(); return AppKitPrivate.hsb(red: red, green: green, blue: blue).2 }
    @ObjCMethod("numberOfComponents") func numberOfComponents() -> Int { colorType() == 0 ? 4 : 0 }
    @ObjCMethod("getComponents:")
    func getComponents(_ components: UnsafeMutablePointer<CGFloat>?) {
        guard let components else { return }
        get(red: components, green: components + 1, blue: components + 2, alpha: components + 3)
    }
    @ObjCMethod("getRed:green:blue:alpha:")
    func get(red: UnsafeMutablePointer<CGFloat>?, green: UnsafeMutablePointer<CGFloat>?, blue: UnsafeMutablePointer<CGFloat>?,
             alpha: UnsafeMutablePointer<CGFloat>?) {
        refreshAppearance()
        red?.pointee = self.red
        green?.pointee = self.green
        blue?.pointee = self.blue
        alpha?.pointee = self.alpha
    }
    @ObjCMethod("getWhite:alpha:")
    func get(white: UnsafeMutablePointer<CGFloat>?, alpha: UnsafeMutablePointer<CGFloat>?) {
        white?.pointee = whiteComponent()
        alpha?.pointee = self.alpha
    }
    @ObjCMethod("getHue:saturation:brightness:alpha:")
    func get(hue: UnsafeMutablePointer<CGFloat>?, saturation: UnsafeMutablePointer<CGFloat>?, brightness: UnsafeMutablePointer<CGFloat>?,
             alpha: UnsafeMutablePointer<CGFloat>?) {
        let value = AppKitPrivate.hsb(red: red, green: green, blue: blue)
        hue?.pointee = value.0
        saturation?.pointee = value.1
        brightness?.pointee = value.2
        alpha?.pointee = self.alpha
    }
    @ObjCMethod("colorWithAlphaComponent:")
    func withAlphaComponent(_ alpha: CGFloat) -> NSColor {
        refreshAppearance()
        let color = NSColor(red: red, green: green, blue: blue, alpha: alpha)
        color.headroom = headroom
        color.extendedRGB = extendedRGB
        return color
    }
    @ObjCMethod("blendedColorWithFraction:ofColor:")
    func blended(fraction: CGFloat, of other: NSColor?) -> NSColor? {
        guard let other else { return nil }
        refreshAppearance()
        other.refreshAppearance()
        guard patternImage == nil, other.patternImage == nil else { return nil }
        let values = ColorEffects.blend([red, green, blue, alpha], [other.red, other.green, other.blue, other.alpha], fraction: fraction)
        return NSColor(red: values[0], green: values[1], blue: values[2], alpha: values[3])
    }
    @ObjCMethod("highlightWithLevel:") func highlight(level: CGFloat) -> NSColor? { blended(fraction: level, of: NSColor.highlightColor()) }
    @ObjCMethod("shadowWithLevel:") func shadow(level: CGFloat) -> NSColor? { blended(fraction: level, of: NSColor.shadowColor()) }

    @ObjCMethod("colorWithSystemEffect:")
    func withSystemEffect(_ effect: Int) -> NSColor {
        let color = NSColor()
        color.catalogName = "#$dynamic"
        color.colorName = colorDescription() + "+systemEffect(\(effect))"
        color.effectSource = self
        color.effect = effect
        color.refreshAppearance()
        return color
    }

    /// +colorForControlTint: the system color a control tint selects with,
    /// as on macOS (NSBlueControlTint 1, NSGraphiteControlTint 6).
    @ObjCClassMethod("colorForControlTint:")
    static func color(forControlTint tint: UInt) -> NSColor { system(ColorEffects.tintName(tint))! }
    @ObjCMethod("colorUsingColorSpace:") func usingColorSpace(_ space: NSObject?) -> NSColor? { self }
    @ObjCMethod("colorUsingColorSpaceName:")
    func usingColorSpaceName(_ name: String?) -> NSColor? {
        // Qt probes for a texture by requesting the pattern color space.
        // A solid color has no tile, and a tile has no single RGB value.
        if (name == Constants.NSPatternColorSpace) != (patternImage != nil) { return nil }
        return self
    }
    @ObjCMethod("colorUsingType:")
    func usingType(_ type: Int) -> NSColor? {
        if type == colorType() { return self }
        guard type == 0, colorType() == 2 else { return nil }
        refreshAppearance()
        let color = NSColorSpaceColor(red: red, green: green, blue: blue, alpha: alpha)
        color.headroom = headroom
        color.extendedRGB = extendedRGB
        return color
    }
    @ObjCMethod("colorSpaceName") func colorSpaceName() -> String {
        if patternImage != nil { return Constants.NSPatternColorSpace }
        if catalogName != nil { return "NSNamedColorSpace" }
        return extendedRGB ? "NSCustomColorSpace" : Constants.NSCalibratedRGBColorSpace
    }
    @ObjCMethod("colorSpace") func colorSpace() -> NSObject? {
        refreshAppearance()
        return extendedRGB ? NSColorSpace.extendedSRGBColorSpace() : NSColorSpace.sRGBColorSpace()
    }
    @ObjCMethod("colorUsingColorSpaceName:device:")
    func usingColorSpaceName(_ name: String?, device: NSObject?) -> NSColor? { usingColorSpaceName(name) }
    @ObjCMethod("type") func colorType() -> Int { patternImage != nil ? 1 : catalogName == nil ? 0 : 2 }
    @ObjCMethod("catalogNameComponent") func catalogNameComponent() -> String? { catalogName }
    @ObjCMethod("colorNameComponent") func colorNameComponent() -> String? { colorName }
    @ObjCMethod("localizedColorNameComponent") func localizedColorNameComponent() -> String? { colorName }
    @ObjCMethod("localizedCatalogNameComponent") func localizedCatalogNameComponent() -> String? {
        catalogName == "System" ? "Developer" : catalogName
    }
    @ObjCMethod("CGColor") func cgColorObject() -> UnsafeMutableRawPointer? { cgColorRef }
    @ObjCMethod("copyWithZone:") func copy(zone: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer { ObjCRuntime.retain(objcObject)! }
    @ObjCMethod("isEqual:")
    func isEqual(_ other: NSObject?) -> Bool {
        guard let other = other?.as(NSColor.self) else { return false }
        if catalogName != nil || other.catalogName != nil {
            return catalogName == other.catalogName && colorName == other.colorName
        }
        return other.red == red && other.green == green && other.blue == blue && other.alpha == alpha && other.headroom == headroom
    }
    @ObjCMethod("hash")
    func colorHash() -> UInt {
        var hasher = Hasher()
        if let catalogName {
            hasher.combine(catalogName)
            hasher.combine(colorName)
        } else {
            hasher.combine(red)
            hasher.combine(green)
            hasher.combine(blue)
            hasher.combine(alpha)
            hasher.combine(headroom)
        }
        return UInt(bitPattern: hasher.finalize())
    }
    @ObjCMethod("description")
    func colorDescription() -> String {
        if let colorName { return "Catalog color: \(catalogName ?? "System") \(colorName)" }
        return "sRGB IEEE61966-2.1 colorspace \(red) \(green) \(blue) \(alpha)"
    }

    /// The fill and stroke color of the current context.
    @ObjCMethod("set") func set() { setFill(); setStroke() }
    @ObjCMethod("setFill")
    func setFill() {
        guard let context = NSGraphicsContext.currentCG else { return }
        CG.setFillColorWithColor(context, cgColorRef)
    }
    @ObjCMethod("setStroke")
    func setStroke() {
        guard let context = NSGraphicsContext.currentCG else { return }
        CG.setStrokeColorWithColor(context, cgColorRef)
    }
    @ObjCMethod("drawSwatchInRect:")
    func drawSwatch(in rect: CGRect) {
        guard let context = NSGraphicsContext.currentCG else { return }
        CG.saveGState(context)
        CG.setFillColorWithColor(context, cgColorRef)
        CG.fillRect(context, rect)
        CG.restoreGState(context)
    }
}

/// Hue, saturation and brightness, as NSColor converts them.
/// A built-in or profile-backed color space.
@ObjCClass("NSColorSpace")
open class NSColorSpace: NSObject {
    var name = StandardColorSpace.sRGB.name
    var model = StandardColorSpace.sRGB.model
    private var descriptor: StandardColorSpace? = .sRGB
    private var profileSpace: CGRef?

    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCClassMethod("supportsSecureCoding") static func supportsSecureCoding() -> Bool { true }

    @ObjCMethod("initWithICCProfileData:")
    public init?(iccProfileData data: NSObject?) {
        super.init()
        guard let data, let symbol = Symbols.symbol(Self.coreGraphics, "_CGColorSpaceCreateWithICCData"),
              let result = unsafeBitCast(symbol, to: (@convention(c) (CGRef?) -> CGRef?).self)(data.objcObject) else { return nil }
        defer { ObjCRuntime.release(result) }
        guard setProfile(result) else { return nil }
    }

    private static let coreGraphics = "/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics"

    @ObjCMethod("initWithCGColorSpace:")
    public init?(cgColorSpace: UnsafeMutableRawPointer?) {
        super.init()
        guard setProfile(cgColorSpace) else { return nil }
    }

    @ObjCMethod("initWithColorSyncProfile:")
    public init?(colorSyncProfile profile: UnsafeMutableRawPointer?) {
        super.init()
        guard setProfile(profile) else { return nil }
    }

    private func setProfile(_ profile: UnsafeMutableRawPointer?) -> Bool {
        let framework = "/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics"
        guard let profile, let symbol = Symbols.symbol(framework, "_CGColorSpaceGetModel") else { return false }
        typealias GetModel = @convention(c) (CGRef) -> Int32
        let model = unsafeBitCast(symbol, to: GetModel.self)(profile)
        guard model >= 0 else { return false }
        self.model = Int(model)
        name = "ICC color space"
        descriptor = nil
        profileSpace = profile
        ObjCRuntime.retain(profile)
        return true
    }

    deinit { ObjCRuntime.release(profileSpace) }

    @ObjCMethod("initWithCoder:")
    public required init(coder: NSObject?) {
        super.init()
        if let coder {
            let decoder = Coder(coder: coder)
            if let rawValue = decoder.string("name"), let value = StandardColorSpace(rawValue: rawValue) {
                (descriptor, name, model) = (value, value.name, value.model)
            } else if let data = decoder.object("profile"),
                      let symbol = Symbols.symbol(Self.coreGraphics, "_CGColorSpaceCreateWithICCData"),
                      let result = unsafeBitCast(symbol, to: (@convention(c) (CGRef?) -> CGRef?).self)(data.objcObject) {
                _ = setProfile(result)
                ObjCRuntime.release(result)
            } else {
                model = decoder.integer("NSModel") == 0 ? 0 : 1
                descriptor = model == 0 ? .genericGray : .sRGB
                name = descriptor?.name ?? name
            }
        }
    }

    @ObjCMethod("encodeWithCoder:")
    func encode(with coder: NSObject?) {
        guard let coder else { return }
        let encoder = Encoder(coder: coder)
        encoder.integer(model, "NSModel")
        if let descriptor {
            encoder.string(descriptor.rawValue, "name")
        } else if let profile = iccProfileData() {
            encoder.object(NSObject(profile), "profile")
        }
    }

    nonisolated(unsafe) private static var shared: [StandardColorSpace: NSColorSpace] = [:]
    static func named(_ descriptor: StandardColorSpace) -> NSColorSpace {
        if let space = shared[descriptor] { return space }
        let space = NSColorSpace()
        (space.name, space.model, space.descriptor) = (descriptor.name, descriptor.model, descriptor)
        shared[descriptor] = space
        return space
    }

    @ObjCClassMethod("sRGBColorSpace") static func sRGBColorSpace() -> NSColorSpace { named(.sRGB) }
    @ObjCClassMethod("genericRGBColorSpace") static func genericRGBColorSpace() -> NSColorSpace { named(.genericRGB) }
    @ObjCClassMethod("deviceRGBColorSpace") static func deviceRGBColorSpace() -> NSColorSpace { named(.deviceRGB) }
    @ObjCClassMethod("displayP3ColorSpace") static func displayP3ColorSpace() -> NSColorSpace { named(.displayP3) }
    @ObjCClassMethod("extendedSRGBColorSpace") static func extendedSRGBColorSpace() -> NSColorSpace { named(.extendedSRGB) }
    @ObjCClassMethod("genericGrayColorSpace") static func genericGrayColorSpace() -> NSColorSpace { named(.genericGray) }
    @ObjCClassMethod("deviceGrayColorSpace") static func deviceGrayColorSpace() -> NSColorSpace { named(.deviceGray) }
    @ObjCClassMethod("genericGamma22GrayColorSpace") static func genericGamma22GrayColorSpace() -> NSColorSpace { named(.genericGamma22Gray) }
    @ObjCClassMethod("extendedGenericGamma22GrayColorSpace") static func extendedGenericGamma22GrayColorSpace() -> NSColorSpace { named(.extendedGenericGamma22Gray) }
    @ObjCClassMethod("adobeRGB1998ColorSpace") static func adobeRGB1998ColorSpace() -> NSColorSpace { named(.adobeRGB1998) }
    @ObjCClassMethod("genericCMYKColorSpace") static func genericCMYKColorSpace() -> NSColorSpace { named(.genericCMYK) }
    @ObjCClassMethod("deviceCMYKColorSpace") static func deviceCMYKColorSpace() -> NSColorSpace { named(.deviceCMYK) }

    @ObjCClassMethod("availableColorSpacesWithModel:")
    static func availableColorSpaces(with model: Int) -> NSObject {
        NSMutableArray.of(StandardColorSpace.allCases.filter { model == -1 || $0.model == model }.map { named($0) })
    }

    @ObjCMethod("ICCProfileData")
    func iccProfileData() -> UnsafeMutableRawPointer? {
        guard let space = cgColorSpace(), let symbol = Symbols.symbol(Self.coreGraphics, "_CGColorSpaceCopyICCData") else { return nil }
        let profile = unsafeBitCast(symbol, to: (@convention(c) (CGRef?) -> CGRef?).self)(space)
        return ObjCRuntime.autorelease(profile)
    }

    @ObjCMethod("colorSyncProfile")
    func colorSyncProfile() -> UnsafeMutableRawPointer? {
        // The Core Graphics provider represents ColorSync profiles using the same color-space storage.
        guard iccProfileData() != nil else { return nil }
        return cgColorSpace()
    }

    @ObjCMethod("localizedName") func localizedName() -> String { name }
    @ObjCMethod("colorSpaceModel") func colorSpaceModel() -> Int { model }
    @ObjCMethod("numberOfColorComponents") func numberOfColorComponents() -> Int {
        switch model {
        case 0: 1
        case 2: 4
        default: 3
        }
    }
    /// CGColorSpace is borrowed, so keep the created space until deinit.
    @ObjCMethod("CGColorSpace")
    func cgColorSpace() -> UnsafeMutableRawPointer? {
        if let profileSpace { return profileSpace }
        guard let descriptor else { return nil }
        let symbolName: String?
        switch descriptor {
        case .deviceGray: symbolName = "_CGColorSpaceCreateDeviceGray"
        case .deviceRGB: symbolName = "_CGColorSpaceCreateDeviceRGB"
        case .deviceCMYK: symbolName = "_CGColorSpaceCreateDeviceCMYK"
        default: symbolName = nil
        }
        if let symbolName, let symbol = Symbols.symbol(Self.coreGraphics, symbolName) {
            profileSpace = unsafeBitCast(symbol, to: (@convention(c) () -> CGRef?).self)()
        } else if let symbol = Symbols.symbol(Self.coreGraphics, "_CGColorSpaceCreateWithName") {
            profileSpace = unsafeBitCast(symbol, to: (@convention(c) (CGRef?) -> CGRef?).self)(descriptor.rawValue.objCArgument())
        }
        return profileSpace
    }
}

@ObjCClass("NSFont")
open class NSFont: NSObject {
    /// Font smoothing is controlled by the host font renderer.
    @ObjCClassMethod("_updateAntialiasingThreshold")
    static func updateAntialiasingThreshold() {}

    var name = ".AppleSystemUIFont" { didSet { about.clear() } }
    var size: CGFloat = 13 { didSet { about.clear() } }
    var bold = false { didSet { about.clear() } }
    var italic = false { didSet { about.clear() } }
    /// What Core Text's functions give a font besides: its matrix, features
    /// and cascade list.
    var settings = FontSettings() { didSet { about.clear() } }
    /// What Core Text's functions know of it.
    let about = FontDescriptionCache()

    @ObjCMethod("init")
    public required override init() { super.init(); publishFontInfo() }

    init(name: String, size: CGFloat) {
        super.init()
        publishFontInfo()
        self.name = name
        self.size = size > 0 ? size : 13
        let lower = name.lowercased()
        bold = lower.contains("bold") || lower.contains("heavy") || lower.contains("black") || lower.contains("semibold")
        italic = lower.contains("italic") || lower.contains("oblique")
    }

    /// NSFont's archive: "NSName", "NSSize" and "NSfFlags".
    @ObjCMethod("initWithCoder:")
    public required init(coder: NSObject?) {
        super.init()
        publishFontInfo()
        guard let coder else { return }
        let decoded = Coder(coder: coder)
        let named: NSFont
        if decoded.isKeyed {
            named = NSFont(name: decoded.string("NSName") ?? ".AppleSystemUIFont", size: decoded.double("NSSize"))
        } else {
            let (fontName, fontSize) = FontTypedStream.decode(decoded)
            named = NSFont(name: fontName ?? ".AppleSystemUIFont", size: fontSize)
        }
        (name, size, bold, italic) = (named.name, named.size, named.bold, named.italic)
    }

    /// "NSName", "NSSize", and "NSfFlags" as AppKit writes them for a font;
    /// to NSArchiver, its typed stream's form.
    @ObjCMethod("encodeWithCoder:")
    func encode(with coder: NSObject?) {
        guard let coder else { return }
        let encoder = Encoder(coder: coder)
        guard encoder.isKeyed else {
            FontTypedStream.encode(encoder, name: name, size: size)
            return
        }
        encoder.string(name, "NSName")
        encoder.double(Double(size), "NSSize")
        encoder.integer(16, "NSfFlags")
    }

    /// A system font of a weight: NSFontWeight's semibold (0.3) and heavier
    /// are bold.
    static func system(size: CGFloat, weight: CGFloat = 0) -> NSFont {
        NSFont(name: weight >= 0.3 ? ".AppleSystemUIFontBold" : ".AppleSystemUIFont", size: size > 0 ? size : 13)
    }

    /// The size drawingName is drawn at. DejaVu Sans, standing in for Lucida
    /// Grande, runs wider (about 3.5%, and 10% bold) with a taller x-height:
    /// drawn smaller, text fits the labels a Mac nib sized for it.
    var drawingSize: CGFloat {
        guard name.hasPrefix("LucidaGrande") || name.hasPrefix(".LucidaGrande"), DrawnFonts.systemFamily == "DejaVu Sans" else { return size }
        return size * (bold ? 0.86 : 0.94)
    }

    /// The font CoreGraphics draws for it: the system family (Inter or
    /// DejaVu Sans) or DejaVu Sans Mono for the system's fonts, which Linux
    /// doesn't have, and the font's own name otherwise.
    var drawingName: String { settings.drawingName ?? nameDrawn }

    /// Whether it is a Mac font drawn in a face of another name (Helvetica,
    /// Menlo…), whose names are its own, not the face's.
    var isStandIn: Bool { !name.hasPrefix(".") && settings.drawingName == nil && nameDrawn != name }

    private var nameDrawn: String {
        let monospaced = name.contains("Monospaced") || name.hasPrefix("Menlo") || name.hasPrefix("Monaco") || name.hasPrefix("Courier")
            || name.hasPrefix("SFMono")
        guard name.hasPrefix(".") || name.hasPrefix("SF") || name.hasPrefix("Helvetica") || name.hasPrefix("LucidaGrande") || monospaced else { return name }
        let family = monospaced ? "DejaVu Sans Mono" : DrawnFonts.systemFamily
        let style = (bold ? "Bold" : "") + (italic ? (family == "Inter" ? "Italic" : "Oblique") : "")
        return style.isEmpty ? family : family + "-" + style
    }

    func with(bold: Bool? = nil, italic: Bool? = nil, size: CGFloat? = nil) -> NSFont {
        let font = NSFont(name: name, size: size ?? self.size)
        font.bold = bold ?? self.bold
        font.italic = italic ?? self.italic
        font.settings = settings
        return font
    }

    @ObjCMethod("widthOfString:")
    func width(of text: String?) -> CGFloat { Text.width(text ?? "", font: self) }

    @ObjCClassMethod("systemFontOfSize:") static func systemFont(ofSize size: CGFloat) -> NSFont { system(size: size) }
    @ObjCClassMethod("systemFontOfSize:weight:")
    static func systemFont(ofSize size: CGFloat, weight: CGFloat) -> NSFont { system(size: size, weight: weight) }
    @ObjCClassMethod("boldSystemFontOfSize:") static func boldSystemFont(ofSize size: CGFloat) -> NSFont { system(size: size, weight: 0.4) }
    @ObjCClassMethod("monospacedSystemFontOfSize:weight:")
    static func monospacedSystemFont(ofSize size: CGFloat, weight: CGFloat) -> NSFont {
        let font = NSFont(name: ".AppleSystemUIFontMonospaced", size: size)
        font.bold = weight >= 0.3
        return font
    }
    @ObjCClassMethod("monospacedDigitSystemFontOfSize:weight:")
    static func monospacedDigitSystemFont(ofSize size: CGFloat, weight: CGFloat) -> NSFont { system(size: size, weight: weight) }
    @ObjCClassMethod("labelFontOfSize:") static func labelFont(ofSize size: CGFloat) -> NSFont { system(size: size > 0 ? size : 10) }
    @ObjCClassMethod("messageFontOfSize:") static func messageFont(ofSize size: CGFloat) -> NSFont { system(size: size) }
    @ObjCClassMethod("menuFontOfSize:") static func menuFont(ofSize size: CGFloat) -> NSFont { system(size: size > 0 ? size : 14) }
    @ObjCClassMethod("menuBarFontOfSize:") static func menuBarFont(ofSize size: CGFloat) -> NSFont { system(size: size > 0 ? size : 14) }
    @ObjCClassMethod("titleBarFontOfSize:") static func titleBarFont(ofSize size: CGFloat) -> NSFont { system(size: size, weight: 0.4) }
    @ObjCClassMethod("paletteFontOfSize:") static func paletteFont(ofSize size: CGFloat) -> NSFont { system(size: size > 0 ? size : 11) }
    @ObjCClassMethod("toolTipsFontOfSize:") static func toolTipsFont(ofSize size: CGFloat) -> NSFont { system(size: size > 0 ? size : 11) }
    @ObjCClassMethod("controlContentFontOfSize:") static func controlContentFont(ofSize size: CGFloat) -> NSFont { system(size: size) }
    nonisolated(unsafe) private static var userFontOverride: NSFont?
    nonisolated(unsafe) private static var fixedPitchOverride: NSFont?

    @ObjCClassMethod("setUserFont:")
    static func setUserFont(_ font: NSFont?) { userFontOverride = font }
    @ObjCClassMethod("setUserFixedPitchFont:")
    static func setUserFixedPitchFont(_ font: NSFont?) { fixedPitchOverride = font }

    @ObjCClassMethod("userFontOfSize:")
    static func userFont(ofSize size: CGFloat) -> NSFont {
        guard let font = userFontOverride else { return NSFont(name: "Helvetica", size: size > 0 ? size : 12) }
        return size > 0 ? font.with(size: size) : font
    }
    @ObjCClassMethod("userFixedPitchFontOfSize:")
    static func userFixedPitchFont(ofSize size: CGFloat) -> NSFont {
        guard let font = fixedPitchOverride else { return NSFont(name: "Menlo-Regular", size: size > 0 ? size : 11) }
        return size > 0 ? font.with(size: size) : font
    }
    @ObjCClassMethod("fontWithName:size:") static func font(name: String?, size: CGFloat) -> NSFont? { NSFont(name: name ?? "Helvetica", size: size) }
    @ObjCClassMethod("fontWithDescriptor:size:")
    static func font(descriptor: NSObject?, size: CGFloat) -> NSFont? { descriptor?.as(NSFontDescriptor.self)?.font(size: size) ?? system(size: size) }
    @ObjCClassMethod("preferredFontForTextStyle:options:")
    static func preferredFont(forTextStyle style: String?, options: NSObject?) -> NSFont {
        guard let style, let prefix = ["UICTFontTextStyle", "NSCTFontUIFontTextStyle"].first(where: { style.hasPrefix($0) }) else {
            return system(size: 13)
        }
        let name = style.dropFirst(prefix.count)
        let sizes: [Substring: CGFloat] = ["Title0": 26, "LargeTitle": 26, "Title1": 22, "Title2": 17, "Title3": 15,
                                          "Headline": 13, "Subhead": 11, "Body": 13, "Callout": 12, "Footnote": 10,
                                          "Caption1": 10, "Caption2": 10]
        return system(size: sizes[name] ?? 13, weight: name == "Headline" ? 0.4 : 0)
    }
    @ObjCClassMethod("preferredFontForTextStyle:addingSymbolicTraits:")
    static func preferredFont(forTextStyle style: String?, addingSymbolicTraits traits: UInt32) -> NSFont {
        let font = preferredFont(forTextStyle: style, options: nil)
        return font.with(bold: font.bold || traits & PerryCoreTextShared.FontTraits.bold != 0,
                         italic: font.italic || traits & PerryCoreTextShared.FontTraits.italic != 0)
    }
    @ObjCClassMethod("systemFontSize") static func systemFontSize() -> CGFloat { 13 }
    @ObjCClassMethod("smallSystemFontSize") static func smallSystemFontSize() -> CGFloat { 11 }
    @ObjCClassMethod("labelFontSize") static func labelFontSize() -> CGFloat { 10 }
    @ObjCClassMethod("systemFontSizeForControlSize:") static func systemFontSize(forControlSize size: UInt) -> CGFloat { [13, 11, 9, 13][Int(min(size, 3))] }

    @ObjCMethod("coveredCharacterSet")
    func coveredCharacterSet() -> NSObject? {
        CTFontCopyCharacterSet(objcObject).map { NSObject(objcObject: $0, ownership: .adopt) }
    }

    @ObjCMethod("set")
    func setInCurrentContext() { set(in: NSGraphicsContext.current) }

    @ObjCMethod("setInContext:")
    func set(in graphics: NSGraphicsContext?) {
        guard CG.ready, let graphics, let context = graphics.cgContext else { return }
        let position = CG.getTextPosition(context)
        CG.setTextMatrix(context, CGAffineTransform(a: 1, b: 0, c: 0, d: graphics.flipped ? -1 : 1,
                                                    tx: position.x, ty: position.y))
        // Glyph indices from ATSUI are specific to the face ATS matched.
        var reference = atsFontID()
        if reference != 0, let setFont = LegacyFontDrawing.setFont, let setSize = LegacyFontDrawing.setSize,
           let font = withUnsafePointer(to: &reference, { LegacyFontDrawing.create?($0) }) {
            defer { CG.release(font) }
            setFont(context, font)
            setSize(context, size)
            return
        }
        drawingName.withCString { CG.selectFont(context, $0, drawingSize, 1) }
    }

    @ObjCMethod("_cfTypeID") func cfTypeID() -> UInt { CTFontGetTypeID() }
    @ObjCMethod("fontName") func fontName() -> String { name }
    /// The font for the screen and for printing: one font here, as there
    /// are no bitmap screen fonts. (Xcode's gutter draws its line numbers
    /// in its font's screen font.)
    @ObjCMethod("screenFont") func screenFont() -> NSFont { self }
    @ObjCMethod("printerFont") func printerFont() -> NSFont { self }
    @ObjCMethod("screenFontWithRenderingMode:") func screenFont(renderingMode: UInt) -> NSFont { self }
    @ObjCMethod("familyName") func familyName() -> String { name.hasPrefix(".") ? "System Font" : name.split(separator: "-").first.map(String.init) ?? name }
    @ObjCMethod("displayName") func displayName() -> String { name.hasPrefix(".") ? "System Font Regular" : name }
    @ObjCMethod("pointSize") func pointSize() -> CGFloat { size }
    @ObjCMethod("ascender") func ascender() -> CGFloat { engineMetrics.map { CGFloat($0.ascent) } ?? (size * 0.95).rounded(.up) }
    @ObjCMethod("descender") func descender() -> CGFloat { engineMetrics.map { CGFloat(-$0.descent) } ?? -(size * 0.24).rounded(.up) }
    @ObjCMethod("leading") func leading() -> CGFloat { engineMetrics.map { CGFloat($0.leading) } ?? 0 }
    /// Its face's, where strings are laid out by them.
    private var engineMetrics: EngineMetrics? { EngineStrings.isOn ? StringLayout.faceMetrics(of: self) : nil }
    @ObjCMethod("_leading") func legacyLeading() -> CGFloat { leading() }
    @ObjCMethod("_atsFontID")
    func atsFontID() -> UInt32 {
        typealias FindFont = @convention(c) (UnsafeMutableRawPointer?, UInt32) -> UInt32
        let library = "/System/Library/Frameworks/ApplicationServices.framework/Versions/A/ApplicationServices"
        guard let symbol = Symbols.symbol(library, "_ATSFontFindFromName") else { return 0 }
        return unsafeBitCast(symbol, to: FindFont.self)(name.objCArgument(), 0)
    }
    /// Before 10.4: a line's height in the font, as NSLayoutManager's
    /// -defaultLineHeightForFont: gives it.
    @ObjCMethod("defaultLineHeightForFont") func defaultLineHeightForFont() -> CGFloat { Text.lineHeight(self) }
    @ObjCMethod("capHeight") func capHeight() -> CGFloat { size * 0.7 }
    @ObjCMethod("xHeight") func xHeight() -> CGFloat { size * 0.52 }
    @ObjCMethod("underlinePosition") func underlinePosition() -> CGFloat { -size * 0.1 }
    @ObjCMethod("underlineThickness") func underlineThickness() -> CGFloat { max(1, size / 14) }
    @ObjCMethod("italicAngle") func italicAngle() -> CGFloat { italic ? -12 : 0 }
    @ObjCMethod("isFixedPitch") func isFixedPitch() -> Bool { drawingName.contains("Mono") }
    @ObjCMethod("_isFakeFixedPitch") func isFakeFixedPitch() -> Bool { false }
    @ObjCMethod("boundingRectForFont")
    func boundingRectForFont() -> CGRect { CGRect(x: 0, y: descender(), width: size, height: ascender() - descender()) }
    @ObjCMethod("maximumAdvancement") func maximumAdvancement() -> CGSize { CGSize(width: size, height: 0) }
    // A glyph here is its character's code: Xcode 2's editor asks the
    // width of an "n".
    @ObjCMethod("renderingMode") func renderingMode() -> UInt { 0 }
    @ObjCMethod("boundingRectForGlyph:")
    func boundingRect(forGlyph glyph: UInt32) -> CGRect {
        guard var index = UInt16(exactly: glyph) else { return .zero }
        return CTFontGetBoundingRectsForGlyphs(objcObject, 0, &index, nil, 1)
    }
    @ObjCMethod("glyphIsEncoded:")
    func glyphIsEncoded(_ glyph: UInt32) -> Bool { glyph >= 0x20 && Unicode.Scalar(glyph) != nil }
    /// A CGGlyph is a font-specific glyph index, not a Unicode scalar.
    @ObjCMethod("advancementForCGGlyph:")
    func advancement(forCGGlyph glyph: UInt16) -> CGSize {
        var index = glyph
        var advance = CGSize.zero
        _ = CTFontGetAdvancesForGlyphs(objcObject, 0, &index, &advance, 1)
        return advance
    }

    @ObjCMethod("advancementForGlyph:")
    func advancement(forGlyph glyph: UInt32) -> CGSize {
        guard let scalar = Unicode.Scalar(glyph) else { return .zero }
        return CGSize(width: Text.width(String(Character(scalar)), font: self), height: 0)
    }
    @ObjCMethod("fontWithSize:") func withSize(_ size: CGFloat) -> NSFont { with(size: size) }
    @ObjCMethod("fontDescriptor") func fontDescriptor() -> NSObject? { NSFontDescriptor.describing(self) }
    @ObjCMethod("copyWithZone:") func copy(zone: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer { ObjCRuntime.retain(objcObject)! }
    @ObjCMethod("isEqual:")
    func isEqual(_ other: NSObject?) -> Bool {
        guard let other = other?.as(NSFont.self) else { return false }
        return other.name == name && other.size == size && other.bold == bold && other.italic == italic && other.settings.isSame(as: settings)
    }
    @ObjCMethod("hash") func fontHash() -> UInt { UInt(bitPattern: name.hashValue) ^ UInt(size * 100) }
    @ObjCMethod("description") func fontDescription() -> String { "\"\(name) \(size).00pt.\"" }

    // ProKit passes a base font's opaque instance info to a subclass.
    // The base font itself supplies the metrics for the duration of init.
    override public class var objCInstanceVariables: [ObjCInstanceVariable] {
        [ObjCInstanceVariable("_private", types: "^v")]
    }
    private static let infoOffset = ObjCRuntime.ivarOffset(NSFont.objCClass, "_private")
    private func publishFontInfo() {
        if let offset = Self.infoOffset {
            objcObject.storeBytes(of: objcObject, toByteOffset: offset, as: UnsafeMutableRawPointer.self)
        }
    }

    @ObjCMethod("initWithInstanceInfo:renderingMode:")
    public required init(instanceInfo: UnsafeMutableRawPointer?, renderingMode: UInt) {
        super.init()
        publishFontInfo()
        if let instanceInfo, let base = NSObject(instanceInfo).as(NSFont.self) {
            (name, size, bold, italic, settings) = (base.name, base.size, base.bold, base.italic, base.settings)
        }
    }
}

/// NSFontManager: converts fonts between traits. NSFontTraitMask: italic 1,
/// bold 2, unbold 4, unitalic 0x1000000.
private enum LegacyFontDrawing {
    private static let library = "/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics"

    nonisolated(unsafe) static let create = Symbols.symbol(library, "_CGFontCreateWithPlatformFont")
        .map { unsafeBitCast($0, to: (@convention(c) (UnsafePointer<UInt32>?) -> CGRef?).self) }
    nonisolated(unsafe) static let setFont = Symbols.symbol(library, "_CGContextSetFont")
        .map { unsafeBitCast($0, to: (@convention(c) (CGRef?, CGRef?) -> Void).self) }
    nonisolated(unsafe) static let setSize = Symbols.symbol(library, "perry_native_CGContextSetFontSize")
        .map { unsafeBitCast($0, to: (@convention(c) (CGRef?, CGFloat) -> Void).self) }
}

@ObjCClass("NSFontManager")
open class NSFontManager: NSObject {
    nonisolated(unsafe) private static var shared: NSFontManager?
    nonisolated(unsafe) private static var factory: ObjCClass?
    /// The Font menu the app gave: kept to give back.
    var fontMenu: NSObject?
    private var selectedAttributes: NSObject?
    private var multipleAttributes = false

    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCClassMethod("setFontManagerFactory:")
    static func setFontManagerFactory(_ cls: ObjCClass?) {
        guard cls == nil || cls?.isSubclass(of: NSFontManager.objCClass) == true else { return }
        factory = cls
    }

    @ObjCClassMethod("sharedFontManager")
    static func sharedFontManager() -> NSFontManager {
        if let shared { return shared }
        let manager = factory?.object.allocated().initialized().as(NSFontManager.self) ?? NSFontManager()
        shared = manager
        return manager
    }

    @ObjCMethod("localizedNameForFamily:face:")
    func localizedName(forFamily family: String?, face: String?) -> String? {
        guard let family else { return face }
        guard let face, !face.isEmpty, face != "Regular" else { return family }
        return "\(family) \(face)"
    }

    @ObjCMethod("convertFont:toHaveTrait:")
    func convert(_ font: NSFont?, toHaveTrait trait: UInt) -> NSFont? {
        guard let font else { return nil }
        // Removing a trait wins when a mask does both.
        return font.with(bold: trait & 4 != 0 ? false : trait & 2 != 0 ? true : nil,
                         italic: trait & 0x100_0000 != 0 ? false : trait & 1 != 0 ? true : nil)
    }
    @ObjCMethod("convertFont:toNotHaveTrait:")
    func convert(_ font: NSFont?, toNotHaveTrait trait: UInt) -> NSFont? {
        guard let font else { return nil }
        return font.with(bold: trait & 2 != 0 ? false : nil, italic: trait & 1 != 0 ? false : nil)
    }
    @ObjCMethod("fontMenu:") func fontMenu(create: Bool) -> NSObject? { fontMenu }
    @ObjCMethod("setFontMenu:") func setFontMenu(_ menu: NSObject?) { fontMenu = menu }
    @ObjCMethod("convertFont:toSize:") func convert(_ font: NSFont?, toSize size: CGFloat) -> NSFont? { font?.with(size: size) }
    @ObjCMethod("convertFont:toFamily:") func convert(_ font: NSFont?, toFamily family: String?) -> NSFont? { font }
    @ObjCMethod("convertFont:toFace:")
    func convert(_ font: NSFont?, toFace face: String?) -> NSFont? {
        guard let font, let face else { return font }
        return NSFont(name: face, size: font.size)
    }
    @ObjCMethod("convertWeight:ofFont:") func convertWeight(_ heavier: Bool, of font: NSFont?) -> NSFont? { font?.with(bold: heavier) }
    @ObjCMethod("traitsOfFont:") func traits(of font: NSFont?) -> UInt { (font?.bold == true ? 2 : 0) | (font?.italic == true ? 1 : 0) }
    @ObjCMethod("weightOfFont:") func weight(of font: NSFont?) -> Int { font?.bold == true ? 9 : 5 }
    @ObjCMethod("fontWithFamily:traits:weight:size:")
    func font(family: String?, traits: UInt, weight: Int, size: CGFloat) -> NSFont? {
        let font = NSFont(name: family ?? "Helvetica", size: size)
        return font.with(bold: traits & 2 != 0 || weight >= 9, italic: traits & 1 != 0)
    }
    // No user font collections have been created in this session.
    @ObjCMethod("collectionNames") func collectionNames() -> NSObject { NSMutableArray.of([]) }

    /// The fonts and families the manager lists: the system font is among them,
    /// as a program that asks for its family, "System Font", looks it up here.
    @ObjCMethod("availableFonts") func availableFonts() -> NSObject {
        NSMutableArray.of(["Helvetica", "Menlo-Regular", ".AppleSystemUIFont", ".AppleSystemUIFontBold"].compactMap { $0.objCArgument().map(NSObject.init) })
    }
    @ObjCMethod("availableFontFamilies") func availableFontFamilies() -> NSObject { NSMutableArray.of(["Helvetica", "Menlo", "System Font"].compactMap { $0.objCArgument().map(NSObject.init) }) }
    @ObjCMethod("availableMembersOfFontFamily:")
    func availableMembers(of family: String?) -> NSObject? {
        guard let family, let fonts = availableFonts().as(NSArray.self) else { return nil }
        let members: [NSObject] = fonts.elements.compactMap { name in
            let fontName = String(objCArgument: name.objcObject)
            let font = NSFont(name: fontName, size: 12)
            guard font.familyName().lowercased() == family.lowercased() else { return nil }
            let style = fontName.split(separator: "-", maxSplits: 1).dropFirst().first.map(String.init) ?? (fontName.hasSuffix("Bold") ? "Bold" : "Regular")
            guard let styleObject = style.objCArgument() else { return nil }
            return NSMutableArray.of([name, NSObject(styleObject), NSNumber.make(integer: weight(of: font)),
                                      NSNumber.make(unsignedInt: UInt32(traits(of: font)))])
        }
        return members.isEmpty ? nil : NSMutableArray.of(members)
    }

    @ObjCMethod("selectedAttributes") func fontSelectionAttributes() -> NSObject? { selectedAttributes }
    @ObjCMethod("setSelectedAttributes:isMultiple:")
    func setSelectedAttributes(_ attributes: NSObject?, isMultiple: Bool) {
        selectedAttributes = attributes
        multipleAttributes = isMultiple
    }
    @ObjCMethod("selectedFont") func selectedFont() -> NSFont? { nil }
    @ObjCMethod("setSelectedFont:isMultiple:") func setSelectedFont(_ font: NSObject?, isMultiple: Bool) {}
    @ObjCMethod("setTarget:") func setTarget(_ target: NSObject?) {}
    @ObjCMethod("setAction:") func setAction(_ action: ObjCSelector?) {}
}

@ObjCClass("NSImage")
open class NSImage: NSObject {
    override public class var objCInstanceVariables: [ObjCInstanceVariable] {
        [ObjCInstanceVariable("_perryAccessibilityDescription", types: "@"),
         ObjCInstanceVariable("_perrySymbolImage", size: 1, alignment: 0, types: "B")]
    }
    private static let accessibilityDescriptionOffset = ObjCRuntime.ivarOffset(NSImage.objCClass, "_perryAccessibilityDescription")!
    private static let symbolImageOffset = ObjCRuntime.ivarOffset(NSImage.objCClass, "_perrySymbolImage")!

    private final var symbolImage: Bool {
        get { objcObject.load(fromByteOffset: Self.symbolImageOffset, as: Bool.self) }
        set { objcObject.storeBytes(of: newValue, toByteOffset: Self.symbolImageOffset, as: Bool.self) }
    }

    @ObjCMethod("_isSymbolImage")
    final func isSymbolImage() -> Bool { symbolImage }

    var size = CGSize.zero
    var name: String?
    var path: String?
    var data: NSObject?
    private var caps = NSEdgeInsets()
    private var resizingMode = 0 // NSImageResizingModeStretch on macOS
    @ObjCMethod("capInsets") func imageCapInsets() -> NSEdgeInsets { caps }
    @ObjCMethod("setCapInsets:") func setCapInsets(_ value: NSEdgeInsets) { caps = value }
    @ObjCMethod("resizingMode") func imageResizingMode() -> Int { resizingMode }
    @ObjCMethod("setResizingMode:") func setResizingMode(_ value: Int) { resizingMode = value }

    var template = false
    private var dataRetained = false
    private var cachedSeparately = false
    private var cacheDepthMatchesImageDepth = false
    var representations: [NSObject] = []
    /// A bitmap of an image with no representations, for those that ask for
    /// its best one.
    var bitmapRepresentation: NSObject?
    /// The decoded bitmap: retained; nil until it is first drawn.
    var cgImage: CGRef?
    private var decoded = false
    private var cachedFromFocus = false
    var focusContext: CGRef?
    private var focusRepresentation: NSCachedImageRep?
    var focusPrevious: NSGraphicsContext?
    var flippedImage = false
    /// For an asset catalog's image, where it is from and the appearance
    /// it was taken for: it takes the current one's when drawn.
    private var asset: (name: String, catalog: CompiledAssetCatalog, dark: Bool)?
    /// The pictures of the image's file, the same one at each scale, where
    /// it is a TIFF or has a @2x file beside it; their images are retained.
    private var pictures: [(image: CGRef, size: CGSize)] = []
    /// The @1x or @2x file beside the image's own, for a named image.
    private var otherScale: String?
    private var pictureRepresentations: [NSObject] = []
    /// An image drawn by code: an app's block, or a system image's drawing.
    var drawingHandler: ObjCBlock?
    var drawing: ((CGRect) -> Void)?
    var handlerFlipped = false
    private final var accessibilityObject: UnsafeMutableRawPointer? {
        objcObject.load(fromByteOffset: Self.accessibilityDescriptionOffset, as: UnsafeMutableRawPointer?.self)
    }
    private final var accessibilityText: String? {
        get { accessibilityObject.map { String(objCArgument: $0) } }
        set {
            let old = accessibilityObject
            let replacement = ObjCRuntime.retain(newValue?.objCArgument())
            objcObject.storeBytes(of: replacement, toByteOffset: Self.accessibilityDescriptionOffset, as: UnsafeMutableRawPointer?.self)
            ObjCRuntime.release(old)
        }
    }

    nonisolated(unsafe) static var named: [String: NSImage] = [:]

    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCMethod("initWithSize:")
    public required init(size: CGSize) {
        super.init()
        self.size = size
    }

    @ObjCMethod("initWithContentsOfFile:")
    public required init(contentsOfFile path: String?) {
        super.init()
        self.path = path
        decodeSize()
    }

    /// The file with its @1x or @2x one beside it, as bundles give them.
    convenience init(contentsOfFile path: String, otherScale: Bool) {
        self.init(size: .zero)
        self.path = path
        self.otherScale = Self.otherScale(of: path)
        decodeSize()
    }

    @ObjCMethod("initByReferencingFile:")
    public required init(referencingFile path: String?) {
        super.init()
        self.path = path
        dataRetained = path != nil
        decodeSize()
    }

    @ObjCMethod("initWithContentsOfURL:")
    public required init(contentsOf url: NSObject?) {
        super.init()
        path = url.flatMap { Send.object($0.objcObject, "path") }.map { String(objCArgument: $0) }
        decodeSize()
    }

    @ObjCMethod("initWithData:")
    public required init(data: NSObject?) {
        super.init()
        self.data = data
        decodeSize()
    }

    @ObjCMethod("initWithCGImage:size:")
    public required init(cgImage: UnsafeMutableRawPointer?, size: CGSize) {
        super.init()
        self.cgImage = ObjCRuntime.retain(cgImage)
        decoded = true
        if size == .zero, let cgImage, CG.ready {
            self.size = CGSize(width: CGFloat(CG.imageGetWidth(cgImage)), height: CGFloat(CG.imageGetHeight(cgImage)))
        } else {
            self.size = size
        }
    }

    @ObjCMethod("initWithCoder:")
    public required init(coder: NSObject?) {
        super.init()
        guard let coder else { return }
        let decoder = Coder(coder: coder)
        if decoder.isKeyed {
            data = decoder.object("NSImageData")?.as(NSData.self)
            representations = decoder.array("NSReps")
            if data == nil, representations.isEmpty,
               let name = decoder.string("NSResourceName") ?? decoder.string("NSName") {
                load(named: name)
            }
            if decoder.has("NSSize") { size = decoder.size("NSSize") }
        } else {
            data = decoder.nextObject()?.as(NSData.self)
        }
        if size == .zero { decodeSize() }
    }

    @ObjCMethod("encodeWithCoder:")
    func encode(with coder: NSObject?) {
        guard let coder else { return }
        let encoder = Encoder(coder: coder)
        let imageData = data ?? tiffRepresentation()
        if encoder.isKeyed {
            encoder.size(size, "NSSize")
            encoder.string(name, "NSName")
            encoder.object(imageData, "NSImageData")
        } else {
            encoder.nextObject(imageData)
        }
    }

    deinit {
        ObjCRuntime.release(accessibilityObject)
        if let cgImage { CG.release(cgImage) }
        for picture in pictures { CG.release(picture.image) }
    }

    /// The image's file in the main bundle's resources, by name.
    /// The file for a named image in a bundle's resources.
    static func file(named name: String, resources: String) -> String? {
        // A @2x PNG first on a display that needs more than one pixel a point.
        let png = AppKitAssets.displayScale >= 2 ? [name + "@2x.png", name + ".png"] : [name + ".png", name + "@2x.png"]
        // Any type NSImage reads, as AppKit looks: Keka's formats are .icns.
        for candidate in [name] + png + [name + ".jpg", name + ".tiff", name + ".tif", name + ".pdf", name + ".icns", name + ".gif"] {
            for directory in [resources, resources + "en.lproj/", resources + "Base.lproj/"] where access(directory + candidate, R_OK) == 0 {
                return directory + candidate
            }
        }
        return nil
    }

    /// An image a nib names, from the resources of the bundle the nib is in
    /// (a framework's, say), else the app's.
    static func image(named name: String, nibDirectory: String?, wrapper: String? = nil) -> NSImage? {
        // An image in the nib's own directory comes first.
        if let wrapper, let file = file(named: name, resources: wrapper + "/") {
            let image = NSImage(size: .zero)
            image.name = name
            image.path = file
            image.decodeSize()
            return image
        }
        guard var resources = nibDirectory else { return image(named: name) }
        if resources.hasSuffix(".lproj") { resources = String(resources[..<(resources.lastIndex(of: "/") ?? resources.endIndex)]) }
        let main = NSBundle.main().bundlePath() + "/Contents/Resources"
        guard resources != main, let file = file(named: name, resources: resources + "/") else { return image(named: name) }
        let image = NSImage(size: .zero)
        image.name = name
        image.path = file
        image.decodeSize()
        return image
    }

    private func load(named name: String) {
        self.name = name
        if let file = Self.file(named: name, resources: NSBundle.main().bundlePath() + "/Contents/Resources/") {
            path = file
            otherScale = Self.otherScale(of: file)
            decodeSize()
            return
        }
        // The app's asset catalog's.
        if load(asset: name, from: AppKitAssets.main) { return }
        size = CGSize(width: 16, height: 16)
    }

    /// The named image of an asset catalog, if Perry decodes it, Scripts/
    /// extract-assets.sh did, or it has a PDF; false, leaving the image as
    /// it was, otherwise.
    func load(asset name: String, from catalog: CompiledAssetCatalog?) -> Bool {
        guard let catalog, loadRendition(of: name, from: catalog) else { return false }
        asset = (name, catalog, Appearances.currentIsDark)
        return true
    }

    /// Takes the catalog's image for the appearance drawing happens in, if
    /// it has changed, at the size the image has.
    private func followAppearance() {
        guard let asset, asset.dark != Appearances.currentIsDark else { return }
        self.asset = nil
        let (size, template) = (size, template), previous = (cgImage, path, data, decoded)
        (cgImage, path, data, decoded) = (nil, nil, nil, false)
        if load(asset: asset.name, from: asset.catalog) {
            if let image = previous.0 { CG.release(image) }
            bitmapRepresentation = nil
        } else {
            (cgImage, path, data, decoded) = previous
        }
        (self.size, self.template) = (size, template)
    }

    private func loadRendition(of name: String, from catalog: CompiledAssetCatalog) -> Bool {
        if let (image, imageSize) = AppKitAssets.image(named: name, in: catalog) {
            cgImage = image
            decoded = true
            size = imageSize
            path = ""
            template = AppKitAssets.isTemplate(named: name, in: catalog)
            return true
        }
        if let (file, scale) = AppKitAssets.extractedImage(named: name, in: catalog), let pixels = Self.pngSize(file) {
            path = file
            size = CGSize(width: pixels.width / CGFloat(scale), height: pixels.height / CGFloat(scale))
            template = AppKitAssets.isTemplate(named: name, in: catalog)
            return true
        }
        // A PDF rendition, drawn as a loose PDF file is: at twice its
        // size, which ImageIO's 144 dpi gives in points.
        if let pdf = AppKitAssets.pdf(named: name, in: catalog) {
            data = pdf.withUnsafeBytes { NSData.make(bytes: $0.baseAddress, length: UInt($0.count)) }
            // Found, as +imageNamed: tells by a path; the data is drawn.
            path = ""
            decoded = false
            size = .zero
            decodeSize()
            if size != .zero {
                template = AppKitAssets.isTemplate(named: name, in: catalog)
                return true
            }
            data = nil
            path = nil
            decoded = false
        }
        // An SVG rendition, which assets whose bitmaps Perry can't decode
        // (CoreUI's deepmap2) may have.
        if let (image, imageSize) = AppKitAssets.svg(named: name, in: catalog) {
            cgImage = image
            decoded = true
            size = imageSize
            path = ""
            template = AppKitAssets.isTemplate(named: name, in: catalog)
            return true
        }
        // NSImage(named:) also finds custom symbols in the bundle's catalog.
        if let (image, imageSize) = AppKitAssets.symbol(named: name, in: catalog) {
            cgImage = image
            decoded = true
            size = imageSize
            path = ""
            template = true
            symbolImage = true
            return true
        }
        return false
    }

    /// A PNG's size in pixels, from its header, without decoding it.
    static func pngSize(_ path: String) -> CGSize? {
        guard let file = fopen(path, "rb") else { return nil }
        defer { fclose(file) }
        var header = [UInt8](repeating: 0, count: 24)
        guard fread(&header, 1, 24, file) == 24, header[0] == 0x89, header[1] == 0x50 else { return nil }
        func be32(_ at: Int) -> Int { header[at...at + 3].reduce(0) { $0 << 8 | Int($1) } }
        return CGSize(width: CGFloat(be32(16)), height: CGFloat(be32(20)))
    }

    /// Decodes the bitmap now, for its size.
    func decodeSize() {
        guard let image = bitmap() else { return }
        if size == .zero {
            size = pictures.first?.size ?? CGSize(width: CGFloat(CG.imageGetWidth(image)), height: CGFloat(CG.imageGetHeight(image)))
        }
    }

    private static func isDoubled(_ path: String) -> Bool {
        (path.lastIndex(of: ".").map { path[..<$0] } ?? path[...]).hasSuffix("@2x")
    }

    /// The @2x file of an image's, or the plain one of a @2x file's.
    static func otherScale(of path: String) -> String? {
        guard let dot = path.lastIndex(of: "."), !path[dot...].contains("/") else { return nil }
        let name = path[..<dot], other = (isDoubled(path) ? String(name.dropLast(3)) : name + "@2x") + path[dot...]
        return access(other, R_OK) == 0 ? other : nil
    }

    /// A file's pictures and their sizes in points: every one of a TIFF's,
    /// which keeps an image's scales together, and the first of another
    /// file's, whose others are frames, pages or an icon's sizes.
    private static func pictures(in source: NSObject, doubled: Bool) -> [(image: CGRef, size: CGSize)] {
        guard let imageSource = CG.imageSourceCreateWithData(source.objcObject, nil) else { return [] }
        defer { CG.release(imageSource) }
        let start = Send.responds(source.objcObject, "bytes") ? Send.object(source.objcObject, "bytes") : nil
        let length = Int(bitPattern: Send.object(source.objcObject, "length"))
        let isTIFF = length > 4 && start.map { ["II", "MM"].contains(String(decoding: UnsafeRawBufferPointer(start: $0, count: 2), as: UTF8.self)) } ?? false
        return (0..<(isTIFF ? max(CG.imageSourceGetCount(imageSource), 1) : 1)).compactMap { index in
            guard let image = CG.imageSourceCreateImageAtIndex(imageSource, index, nil) else { return nil }
            // A file's resolution sizes it in points: a 144-dpi TIFF is
            // twice as many pixels as points. So is a @2x file that gives none.
            var scale: CGFloat = doubled ? 2 : 1
            if let properties = CG.imageSourceCopyPropertiesAtIndex(imageSource, index, nil) {
                defer { CG.release(properties) }
                let dpi = Send.object(properties, "objectForKey:", "DPIWidth".objCArgument()).map { Send.double($0, "doubleValue") } ?? 0
                if dpi > 72 { scale = CGFloat(dpi / 72) }
            }
            return (image, CGSize(width: CGFloat(CG.imageGetWidth(image)) / scale, height: CGFloat(CG.imageGetHeight(image)) / scale))
        }
    }

    /// The picture for the display: of those the image's size, the first
    /// with the pixels for its scale, else the one with the most.
    private func pictureForDisplay() -> CGRef? {
        guard let first = pictures.first else { return nil }
        let suited = pictures.filter { abs($0.size.width - first.size.width) <= 1 && abs($0.size.height - first.size.height) <= 1 }
            .sorted { CG.imageGetWidth($0.image) < CG.imageGetWidth($1.image) }
        let wanted = first.size.width * CGFloat(AppKitAssets.displayScale) - 1
        return (suited.first { CGFloat(CG.imageGetWidth($0.image)) >= wanted } ?? suited.last)?.image
    }

    /// The bitmap ImageIO decodes from the file or data, or that a drawing
    /// handler draws, at twice the image's size.
    func bitmap() -> CGRef? {
        followAppearance()
        if decoded { return cgImage }
        if drawingHandler != nil || drawing != nil { return drawnBitmap() }
        // Decoded once CoreGraphics is there to decode it.
        guard CG.ready else { return nil }
        decoded = true
        // An image made of representations draws the first that gives a
        // CGImage: a bitmap's, or Core Image's.
        if data == nil, path == nil,
           let made = representations.lazy.compactMap({ Send.responds($0.objcObject, "CGImage") ? Send.object($0.objcObject, "CGImage") : nil }).first {
            cgImage = ObjCRuntime.retain(made)
            return cgImage
        }
        var source = data
        if source == nil, let path, let read = Send.object(Classes.named("NSData")?.pointer, "dataWithContentsOfFile:", path.objCArgument()) {
            source = NSObject(read)
        }
        guard let source else { return nil }
        pictures = Self.pictures(in: source, doubled: data == nil && path.map(Self.isDoubled) ?? false)
        if let otherScale, pictures.count == 1,
           let read = Send.object(Classes.named("NSData")?.pointer, "dataWithContentsOfFile:", otherScale.objCArgument()) {
            pictures += Self.pictures(in: NSObject(read), doubled: Self.isDoubled(otherScale))
            pictures.sort { CG.imageGetWidth($0.image) < CG.imageGetWidth($1.image) }
        }
        cgImage = ObjCRuntime.retain(pictureForDisplay())
        return cgImage
    }

    private func drawnBitmap() -> CGRef? {
        decoded = true
        guard CG.ready, size.width > 0, size.height > 0, let context = CG.makeContext(size: size, scale: 2) else { return nil }
        defer { CG.release(context) }
        let bounds = CGRect(origin: .zero, size: size)
        NSGraphicsContext.with(context, flipped: handlerFlipped) {
            if handlerFlipped {
                CG.translateCTM(context, 0, size.height)
                CG.scaleCTM(context, 1, -1)
            }
            if let drawing {
                drawing(bounds)
            } else if let drawingHandler {
                typealias Invoke = @convention(c) (UnsafeMutableRawPointer, CGRect) -> Bool
                _ = drawingHandler.function(as: Invoke.self)(drawingHandler.object, bounds)
            }
        }
        cgImage = CG.bitmapContextCreateImage(context)
        return cgImage
    }

    /// An image its block draws, each time at its size, y upwards unless
    /// flipped.
    @ObjCClassMethod("imageWithSize:flipped:drawingHandler:")
    static func image(size: CGSize, flipped: Bool, drawingHandler: ObjCBlock?) -> NSImage {
        let image = NSImage(size: size)
        image.drawingHandler = drawingHandler
        image.handlerFlipped = flipped
        return image
    }

    /// Named images: the app's resources by name, else a system image (the
    /// templates and symbols Perry draws, or a blank one of the size apps
    /// expect).
    @ObjCClassMethod("imageNamed:")
    static func image(named name: String?) -> NSImage? {
        guard let name else { return nil }
        if let image = named[name] { return image }
        if name == "NSApplicationIcon", let icon = App.shared?.applicationIconImage?.as(NSImage.self) ?? bundleIcon() { return icon }
        let image = NSImage(size: .zero)
        image.load(named: name)
        if image.path == nil {
            if let drawing = SystemImages.drawing(for: name) {
                image.size = CGSize(width: 16, height: 16)
                image.drawing = drawing
                image.template = true
            } else if name.hasPrefix("NS") {
                // AppKit's own images Perry doesn't draw: blank, but there.
                image.size = CGSize(width: 32, height: 32)
            } else {
                // Not the app's or AppKit's: nil, as AppKit answers, so
                // that callers look in their own bundles (Xcode's
                // frameworks do).
                return nil
            }
        }
        named[name] = image
        return image
    }

    /// The app's icon file (CFBundleIconFile), 128 points as AppKit gives
    /// NSImageNameApplicationIcon; nil when it has none Perry reads. Kept
    /// apart from the named images, as the app may set another icon.
    static func bundleIcon() -> NSImage? {
        if let icon = ownIcon { return icon }
        let bundle = NSBundle.main()
        guard var file = Send.object(bundle.objcObject, "objectForInfoDictionaryKey:", "CFBundleIconFile".objCArgument())
            .map(String.init(objCArgument:)), !file.isEmpty else { return nil }
        if !file.lowercased().hasSuffix(".icns") { file += ".icns" }
        let image = NSImage(contentsOfFile: bundle.bundlePath() + "/Contents/Resources/" + file)
        image.decodeSize()
        guard image.bitmap() != nil else { return nil }
        image.name = "NSApplicationIcon"
        image.size = CGSize(width: 128, height: 128)
        ownIcon = image
        return image
    }
    nonisolated(unsafe) private static var ownIcon: NSImage?

    /// The image itself: symbols are drawn as macOS rendered them at the
    /// system font's size, whatever the configuration.
    @ObjCMethod("imageWithSymbolConfiguration:")
    func image(withSymbolConfiguration configuration: NSObject?) -> NSImage? { self }

    /// Asset catalogs supply static renditions for symbols whose layers Perry
    /// cannot yet vary with the requested value.
    @ObjCClassMethod("imageWithSymbolName:variableValue:")
    static func image(symbolName name: String?, variableValue _: Double) -> NSImage? {
        guard let name else { return nil }
        if let image = catalogSymbol(named: name, in: AppKitAssets.main) { return image }
        let image = NSImage(size: .zero)
        image.load(named: name)
        if image.path != nil {
            image.symbolImage = true
            return image
        }
        let symbol = self.image(systemSymbolName: name, accessibilityDescription: nil)
        return symbol?.path != nil || symbol?.drawing != nil || symbol?.cgImage != nil ? symbol : nil
    }

    @ObjCClassMethod("imageWithPrivateSystemSymbolName:accessibilityDescription:")
    static func image(privateSystemSymbolName name: String?, accessibilityDescription: String?) -> NSImage? {
        guard let name else { return nil }
        let image = catalogSymbol(named: name, in: AppKitAssets.privateGlyphs) ?? image(symbolName: name, variableValue: 0)
        image?.accessibilityText = accessibilityDescription
        return image
    }

    @ObjCClassMethod("_imageWithSystemSymbolName:")
    static func legacyPrivateSystemSymbol(named name: String?) -> NSImage? {
        image(privateSystemSymbolName: name, accessibilityDescription: nil)
    }

    private static func catalogSymbol(named name: String, in catalog: CompiledAssetCatalog?) -> NSImage? {
        guard let (bitmap, size) = AppKitAssets.symbol(named: name, in: catalog) else { return nil }
        let image = NSImage(size: size)
        image.name = name
        image.cgImage = bitmap
        image.decoded = true
        image.template = true
        image.symbolImage = true
        return image
    }

    @ObjCClassMethod("imageWithSystemSymbolName:variableValue:accessibilityDescription:")
    static func image(systemSymbolName name: String?, variableValue: Double, accessibilityDescription: String?) -> NSImage? {
        guard let name else { return nil }
        if name.hasPrefix("speaker.wave."), let drawing = SystemImages.drawing(for: name, variableValue: variableValue) {
            let image = NSImage(size: CGSize(width: 16, height: 16))
            image.name = name
            image.template = true
            image.symbolImage = true
            image.drawing = drawing
            image.accessibilityText = accessibilityDescription
            return image
        }
        let image = image(systemSymbolName: name, accessibilityDescription: accessibilityDescription)
        return image?.drawing != nil || image?.path != nil || image?.cgImage != nil ? image : nil
    }

    @ObjCClassMethod("imageWithSystemSymbolName:")
    static func image(systemSymbolName name: String?) -> NSImage? {
        image(systemSymbolName: name, variableValue: .nan, accessibilityDescription: nil)
    }

    @ObjCClassMethod("imageWithSystemSymbolName:accessibilityDescription:")
    static func image(systemSymbolName name: String?, accessibilityDescription: String?) -> NSImage? {
        let image = NSImage(size: CGSize(width: 16, height: 16))
        image.name = name
        image.template = true
        image.symbolImage = true
        image.accessibilityText = accessibilityDescription
        // As macOS rendered it into the app's copy (Scripts/extract-symbols,
        // 34 points at 3 pixels a point), at the system font's 13 points.
        if let name, case let file = NSBundle.main().bundlePath() + "/SFSymbols/" + name + ".png", access(file, R_OK) == 0 {
            image.path = file
            let pixels = pngSize(file) ?? CGSize(width: 48, height: 48)
            let factor: CGFloat = 13.0 / 34.0 / 3.0
            image.size = CGSize(width: (pixels.width * factor).rounded(), height: (pixels.height * factor).rounded())
            return image
        }
        image.drawing = name.flatMap { SystemImages.drawing(for: $0) }
        if image.drawing == nil, let name {
            // Older apps request music.mic. Newer CoreGlyphs catalogs store
            // the same symbol under the expanded name.
            let glyphs = AppKitAssets.systemGlyphs
            let symbol = catalogSymbol(named: name, in: glyphs)
                ?? (name == "music.mic" ? catalogSymbol(named: "music.microphone", in: glyphs) : nil)
            if let symbol {
                symbol.name = name
                symbol.accessibilityText = accessibilityDescription
                return symbol
            }
            if getenv("PERRY_APPKIT_SYMBOL_TRACE") != nil {
                appKitWarning("SF Symbol \(name) isn't rendered: list it in the app's SFSymbols.txt for Scripts/extract-symbols")
            }
        }
        return image
    }

    @ObjCMethod("size") func imageSize() -> CGSize { size }
    @ObjCMethod("setSize:") func setSize(_ size: CGSize) { self.size = size }
    @ObjCMethod("name") func imageName() -> String? { name }
    @ObjCMethod("setName:")
    func setName(_ name: String?) -> Bool {
        if let name, let existing = Self.named[name], existing !== self { return false }
        if let previous = self.name, Self.named[previous] === self { Self.named.removeValue(forKey: previous) }
        self.name = name
        if let name { Self.named[name] = self }
        return true
    }
    @ObjCMethod("isTemplate") func isTemplate() -> Bool { template }
    @ObjCMethod("setTemplate:") func setTemplate(_ value: Bool) { template = value }
    /// How the image caches its representations: nothing is cached apart
    /// from them here.
    @ObjCMethod("cacheMode") func cacheMode() -> UInt { 0 }
    @ObjCMethod("setCacheMode:") func setCacheMode(_ mode: UInt) {}
    @ObjCMethod("isValid") func isValid() -> Bool { true }
    @ObjCMethod("representations")
    func imageRepresentations() -> NSObject {
        if !representations.isEmpty { return NSMutableArray.of(representations) }
        // A file's picture at each scale, for an app that picks one itself.
        _ = bitmap()
        if pictures.count > 1 {
            if pictureRepresentations.isEmpty {
                pictureRepresentations = pictures.map { picture in
                    let made = NSBitmapImageRep(cgImage: picture.image)
                    made.size = picture.size
                    return made
                }
            }
            return NSMutableArray.of(pictureRepresentations)
        }
        if focusContext != nil {
            if focusRepresentation == nil {
                let rect = CGRect(origin: .zero, size: size)
                let window = NSWindow(contentRect: rect, styleMask: 0, backing: 2, defer: true)
                Windows.all.removeAll { $0 === window }
                focusRepresentation = NSCachedImageRep(window: window, rect: rect)
            }
            return NSMutableArray.of(focusRepresentation.map { [$0] } ?? [])
        }
        return NSMutableArray.of(bestRepresentation(forDevice: nil).map { [$0] } ?? [])
    }
    @ObjCMethod("addRepresentation:")
    func addRepresentation(_ representation: NSObject?) {
        guard let representation else { return }
        representations.append(representation)
        // An image of no file or drawing shows its representation.
        if cgImage == nil, data == nil, path == nil, drawing == nil, drawingHandler == nil { decoded = false }
    }
    /// The representation to draw with: the image's first, else a bitmap of
    /// what it decodes to.
    @ObjCMethod("bestRepresentationForDevice:")
    func bestRepresentation(forDevice description: NSObject?) -> NSObject? {
        if let first = representations.first { return first }
        if let bitmapRepresentation { return bitmapRepresentation }
        guard let image = bitmap() else { return nil }
        let made = NSBitmapImageRep(cgImage: image)
        // As many points as the picture has, where that isn't its pixels.
        if let picture = pictures.first(where: { $0.image == image }) { made.size = picture.size }
        bitmapRepresentation = made
        return bitmapRepresentation
    }
    @ObjCMethod("bestRepresentationForRect:context:hints:")
    func bestRepresentation(for rect: CGRect, context: NSObject?, hints: NSObject?) -> NSObject? {
        bestRepresentation(forDevice: nil)
    }
    @ObjCMethod("removeRepresentation:") func removeRepresentation(_ representation: NSObject?) { representations.removeAll { $0 === representation } }
    @ObjCMethod("CGImageForProposedRect:context:hints:")
    func cgImage(forProposedRect rect: UnsafeMutablePointer<CGRect>?, context: NSObject?, hints: NSObject?) -> UnsafeMutableRawPointer? { bitmap() }
    // Perry keeps the original image data available for reconstruction.
    @ObjCMethod("setDataRetained:") func setDataRetained(_ value: Bool) { dataRetained = value }
    @ObjCMethod("isDataRetained") func isDataRetained() -> Bool { dataRetained }
    @ObjCMethod("setCachedSeparately:") func setCachedSeparately(_ value: Bool) { cachedSeparately = value }
    @ObjCMethod("isCachedSeparately") func isCachedSeparately() -> Bool { cachedSeparately }
    @ObjCMethod("setCacheDepthMatchesImageDepth:")
    func setCacheDepthMatchesImageDepth(_ value: Bool) { cacheDepthMatchesImageDepth = value }
    @ObjCMethod("cacheDepthMatchesImageDepth")
    func getCacheDepthMatchesImageDepth() -> Bool { cacheDepthMatchesImageDepth }


    @ObjCClassMethod("imageUnfilteredFileTypes")
    static func imageUnfilteredFileTypes() -> NSObject { imageFileTypes() }

    @ObjCClassMethod("imageFileTypes")
    static func imageFileTypes() -> NSObject {
        NSMutableArray.of(["png", "jpg", "jpeg", "gif", "tif", "tiff", "pdf"].compactMap { $0.objCArgument().map(NSObject.init) })
    }
    private static let pasteboardTypes = [
        "public.tiff", "NeXT TIFF v4.0 pasteboard type", "com.adobe.pdf", "Apple PDF pasteboard type",
        "public.png", "public.jpeg", "com.compuserve.gif"
    ]

    @ObjCClassMethod("imagePasteboardTypes")
    static func imagePasteboardTypes() -> NSObject {
        NSMutableArray.of(pasteboardTypes.compactMap { $0.objCArgument().map(NSObject.init) })
    }

    @ObjCClassMethod("canInitWithPasteboard:")
    static func canInit(with pasteboard: NSObject?) -> Bool {
        // Check advertised types without requesting the data from its owner.
        pasteboard?.as(NSPasteboard.self)?.availableType(from: imagePasteboardTypes()) != nil
    }

    @ObjCMethod("initWithPasteboard:")
    public required init?(pasteboard: NSObject?) {
        super.init()
        guard let board = pasteboard?.as(NSPasteboard.self),
              let type = board.availableType(from: Self.imagePasteboardTypes()),
              let contents = board.data(forType: type) else { return nil }
        data = contents
        decodeSize()
        if size == .zero { return nil }
    }

    @ObjCMethod("TIFFRepresentation")
    func tiffRepresentation() -> NSObject? {
        guard let image = bitmap() else { return nil }
        if bitmapRepresentation == nil { bitmapRepresentation = NSBitmapImageRep(cgImage: image) }
        return bitmapRepresentation?.as(NSBitmapImageRep.self)?.tiffRepresentation()
    }
    // The bitmap provider currently supplies the same lossless representation
    // for both TIFF entry points.
    @ObjCMethod("TIFFRepresentationUsingCompression:factor:")
    func tiffRepresentation(using compression: UInt, factor: Float) -> NSObject? { tiffRepresentation() }

    /// Drawing into the image: a bitmap context at twice its size, with
    /// what the image showed already, current until -unlockFocus, which
    /// makes what was drawn the image's bitmap.
    @ObjCMethod("lockFocus") func lockFocus() { lockFocus(flipped: flippedImage) }
    @ObjCMethod("lockFocusFlipped:") func lockFocus(flipped: Bool) {
        guard focusContext == nil, size.width > 0, size.height > 0, let context = CG.makeContext(size: size, scale: 2) else { return }
        if let existing = bitmap() { CG.drawImage(context, CGRect(origin: .zero, size: size), existing) }
        if flipped {
            CG.translateCTM(context, 0, size.height)
            CG.scaleCTM(context, 1, -1)
        }
        focusContext = context
        focusPrevious = NSGraphicsContext.current
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: flipped)
    }
    @ObjCMethod("unlockFocus") func unlockFocus() {
        guard let context = focusContext else { return }
        NSGraphicsContext.current = focusPrevious
        focusPrevious = nil
        focusContext = nil
        focusRepresentation = nil
        bitmapRepresentation = nil
        if let cgImage { CG.release(cgImage) }
        cgImage = CG.bitmapContextCreateImage(context)
        // What was drawn stays, whatever the appearance.
        asset = nil
        decoded = true
        cachedFromFocus = cgImage != nil
        drawing = nil
        drawingHandler = nil
        CG.release(context)
    }
    @ObjCMethod("isFlipped") func isFlipped() -> Bool { flippedImage }
    @ObjCMethod("setFlipped:") func setFlipped(_ value: Bool) { flippedImage = value }
    @ObjCMethod("copyWithZone:") func copy(zone: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer { ObjCRuntime.retain(objcObject)! }

    @ObjCMethod("_imageByApplyingTintColor:")
    final func imageByApplyingTintColor(_ color: NSColor?) -> NSImage {
        let source = bitmap()
        var tinted: CGRef?
        if let color, let source, let clipToMask = CG.clipToMask {
            let pixelSize = CGSize(width: CGFloat(CG.imageGetWidth(source)), height: CGFloat(CG.imageGetHeight(source)))
            if let context = CG.makeContext(size: pixelSize, scale: 1) {
                let bounds = CGRect(origin: .zero, size: pixelSize)
                clipToMask(context, bounds, source)
                CG.setFill(context, color)
                CG.fillRect(context, bounds)
                tinted = CG.bitmapContextCreateImage(context)
                CG.release(context)
            }
        }
        defer { if let tinted { CG.release(tinted) } }
        let image = NSImage(cgImage: tinted ?? source, size: size)
        image.template = color == nil
        image.symbolImage = symbolImage
        image.flippedImage = flippedImage
        image.cachedFromFocus = cachedFromFocus
        image.accessibilityText = accessibilityText
        return image
    }

    /// Draws the bitmap in `rect` of the current context. Respecting the
    /// context's flippedness (as AppKit's own drawing, -drawInRect: and
    /// -respectFlipped: do), it's upright in a flipped view. Not respecting
    /// it (-drawInRect:fromRect:operation:fraction:, -drawAtPoint:…), it's
    /// upside down there unless the image itself is flipped, which is how
    /// apps before Mac OS X 10.6 drew upright, and they flip it themselves.
    /// A template bitmap (one Perry doesn't draw itself) takes the tint
    /// color, the label color by default, through its alpha.
    func draw(in rect: CGRect, fraction: CGFloat = 1, tint: NSColor? = nil, respectFlipped: Bool = true) {
        guard let context = NSGraphicsContext.currentCG, let image = bitmap() else { return }
        CG.saveGState(context)
        if fraction < 1 { CG.setAlpha(context, fraction) }
        var target = rect
        let contextFlipped = NSGraphicsContext.current?.flipped == true
        // A focus lock already applied the image's coordinate system to its
        // cached pixels. Use the flip flag only for images drawn from a rep.
        let upright = (contextFlipped && !respectFlipped) == (flippedImage && !cachedFromFocus)
        // CoreGraphics draws an image upright in an unflipped context and
        // upside down in a flipped one.
        if contextFlipped == upright {
            CG.translateCTM(context, rect.minX, rect.maxY)
            CG.scaleCTM(context, 1, -1)
            target = CGRect(origin: .zero, size: rect.size)
        }
        defer { CG.restoreGState(context) }
        drawResizable(image, in: target, context: context, tint: tint)
    }

    // The context is now upright. Image crops count pixels from the top,
    // while the destination rectangles count points from the bottom.
    private func drawResizable(_ image: CGRef, in target: CGRect, context: CGRef, tint: NSColor?) {
        guard caps.left > 0 || caps.right > 0 || caps.top > 0 || caps.bottom > 0,
              target.size != size, size.width > 0, size.height > 0,
              caps.left >= 0, caps.right >= 0, caps.top >= 0, caps.bottom >= 0,
              caps.left + caps.right < size.width, caps.bottom + caps.top < size.height,
              caps.left + caps.right <= target.width, caps.bottom + caps.top <= target.height else {
            drawBitmap(image, in: target, context: context, tint: tint)
            return
        }
        let sx = CGFloat(CG.imageGetWidth(image)) / size.width
        let sy = CGFloat(CG.imageGetHeight(image)) / size.height
        let x = [0, caps.left, size.width - caps.right, size.width]
        let y = [0, caps.top, size.height - caps.bottom, size.height]
        let dx = [target.minX, target.minX + caps.left, target.maxX - caps.right, target.maxX]
        let dy = [target.maxY, target.maxY - caps.top, target.minY + caps.bottom, target.minY]
        for row in 0..<3 {
            for col in 0..<3 {
                let width = x[col + 1] - x[col], height = y[row + 1] - y[row]
                let dest = CGRect(x: dx[col], y: dy[row + 1], width: dx[col + 1] - dx[col], height: dy[row] - dy[row + 1])
                guard width > 0, height > 0, dest.width > 0, dest.height > 0 else { continue }
                let pixels = CGRect(x: x[col] * sx, y: y[row] * sy, width: width * sx, height: height * sy)
                guard let part = CG.imageCrop(image, pixels) else { continue }
                defer { CG.release(part) }
                guard resizingMode == 1, row == 1 || col == 1, width * sx >= 1, height * sy >= 1 else {
                    drawBitmap(part, in: dest, context: context, tint: tint)
                    continue
                }
                CG.saveGState(context)
                CG.clipToRect(context, dest)
                for py in stride(from: dest.minY, to: dest.maxY, by: height) {
                    for px in stride(from: dest.minX, to: dest.maxX, by: width) {
                        let tile = CGRect(x: px, y: py, width: width, height: height)
                        drawBitmap(part, in: tile, context: context, tint: tint)
                    }
                }
                CG.restoreGState(context)
            }
        }
    }

    private func drawBitmap(_ image: CGRef, in target: CGRect, context: CGRef, tint: NSColor?) {
        if template, drawing == nil, drawingHandler == nil, let clipToMask = CG.clipToMask {
            clipToMask(context, target, image)
            CG.setFill(context, (tint ?? NSColor.labelColor()))
            CG.fillRect(context, target)
        } else {
            CG.drawImage(context, target, image)
        }
    }

    @ObjCMethod("drawInRect:") func draw(inRect rect: CGRect) { draw(in: rect) }
    @ObjCMethod("drawInRect:fromRect:operation:fraction:")
    func draw(in rect: CGRect, from source: CGRect, operation: UInt, fraction: CGFloat) {
        draw(in: rect, fraction: fraction, respectFlipped: false)
    }
    @ObjCMethod("drawInRect:fromRect:operation:fraction:respectFlipped:hints:")
    func draw(in rect: CGRect, from source: CGRect, operation: UInt, fraction: CGFloat, respectFlipped: Bool, hints: NSObject?) {
        draw(in: rect, fraction: fraction, respectFlipped: respectFlipped)
    }
    @ObjCMethod("drawAtPoint:fromRect:operation:fraction:")
    func draw(at point: CGPoint, from source: CGRect, operation: UInt, fraction: CGFloat) {
        draw(in: CGRect(origin: point, size: size), fraction: fraction, respectFlipped: false)
    }
    // Compositing, before -drawAtPoint:…: the point is the image's lower
    // left corner, and the image is upright, in a flipped view too (where
    // it then reaches up from the point).
    func composite(to point: CGPoint, size: CGSize, fraction: CGFloat) {
        let flipped = NSGraphicsContext.current?.flipped == true
        draw(in: CGRect(x: point.x, y: flipped ? point.y - size.height : point.y, width: size.width, height: size.height), fraction: fraction)
    }

    @ObjCMethod("compositeToPoint:operation:")
    func composite(to point: CGPoint, operation: UInt) { composite(to: point, size: size, fraction: 1) }
    @ObjCMethod("compositeToPoint:operation:fraction:")
    func composite(to point: CGPoint, operation: UInt, fraction: CGFloat) { composite(to: point, size: size, fraction: fraction) }
    @ObjCMethod("compositeToPoint:fromRect:operation:")
    func composite(to point: CGPoint, from source: CGRect, operation: UInt) { composite(to: point, size: size, fraction: 1) }
    @ObjCMethod("compositeToPoint:fromRect:operation:fraction:")
    func composite(to point: CGPoint, from source: CGRect, operation: UInt, fraction: CGFloat) { composite(to: point, size: size, fraction: fraction) }
    @ObjCMethod("dissolveToPoint:fraction:")
    func dissolve(to point: CGPoint, fraction: CGFloat) { composite(to: point, size: size, fraction: fraction) }
    @ObjCMethod("dissolveToPoint:fromRect:fraction:")
    func dissolve(to point: CGPoint, from source: CGRect, fraction: CGFloat) { composite(to: point, size: size, fraction: fraction) }

    /// Scaling when resized, which drawing in a rect always does here.
    @ObjCMethod("scalesWhenResized") func scalesWhenResized() -> Bool { true }
    @ObjCMethod("setScalesWhenResized:") func setScalesWhenResized(_ value: Bool) {}

    @ObjCMethod("accessibilityDescription") final func imageAccessibilityDescription() -> String? { accessibilityText }
    @ObjCMethod("setAccessibilityDescription:") func setAccessibilityDescription(_ text: String?) { accessibilityText = text }
}

private final class GraphicsContextStack {
    var current: NSGraphicsContext?
    var saved: [NSGraphicsContext?] = []
    var windowContexts: [UnsafeMutableRawPointer: NSGraphicsContext] = [:]

    private static let key: pthread_key_t = {
        var key: pthread_key_t = 0
        precondition(pthread_key_create(&key) { pointer in
            if let pointer { Unmanaged<GraphicsContextStack>.fromOpaque(pointer).release() }
        } == 0)
        return key
    }()

    static var thread: GraphicsContextStack {
        if let pointer = pthread_getspecific(key) {
            return Unmanaged<GraphicsContextStack>.fromOpaque(pointer).takeUnretainedValue()
        }
        let stack = GraphicsContextStack()
        precondition(pthread_setspecific(key, Unmanaged.passRetained(stack).toOpaque()) == 0)
        return stack
    }
}

/// NSGraphicsContext: a CGContext views draw in, and whether its y axis
/// points down. Each drawing thread has its own context and save stack.
@ObjCClass("NSGraphicsContext")
open class NSGraphicsContext: NSObject {
    static var current: NSGraphicsContext? {
        get { GraphicsContextStack.thread.current }
        set { GraphicsContextStack.thread.current = newValue }
    }
    var cgContext: CGRef?
    var flipped = false
    private var imagePatternPhase = CGPoint.zero
    var ciContext: NSObject?
    private var destination: NSWindow?
    private var focusStack: NSObject?

    @ObjCMethod("init")
    public required override init() { super.init() }

    init(cgContext: CGRef?, flipped: Bool) {
        super.init()
        self.cgContext = ObjCRuntime.retain(cgContext)
        self.flipped = flipped
    }

    deinit { if let cgContext { CG.release(cgContext) } }

    static var currentCG: CGRef? { current?.cgContext }

    static func windowContext(for window: NSWindow) -> NSGraphicsContext? {
        GraphicsContextStack.thread.windowContexts[window.objcObject]
    }

    static func setWindowContext(_ context: NSGraphicsContext?, for window: NSWindow) {
        GraphicsContextStack.thread.windowContexts[window.objcObject] = context
    }

    /// Runs `body` with a context current, then the previous one again.
    static func with(_ context: CGRef, flipped: Bool, window: NSWindow? = nil, _ body: () -> Void) {
        let previous = current
        let previousWindowContext = window.flatMap { windowContext(for: $0) }
        let drawingContext = NSGraphicsContext(cgContext: context, flipped: flipped)
        current = drawingContext
        if let window { setWindowContext(drawingContext, for: window) }
        defer {
            current = previous
            if let window { setWindowContext(previousWindowContext, for: window) }
        }
        CG.saveGState(context)
        body()
        CG.restoreGState(context)
    }

    @ObjCClassMethod("currentContext") static func currentContext() -> NSGraphicsContext? { current }
    @ObjCClassMethod("setCurrentContext:") static func setCurrentContext(_ context: NSGraphicsContext?) { current = context }
    @ObjCClassMethod("currentContextDrawingToScreen")
    static func currentContextDrawingToScreen() -> Bool { current?.isDrawingToScreen() == true }
    @ObjCClassMethod("graphicsContextWithWindow:")
    static func graphicsContext(with window: NSObject?) -> NSGraphicsContext? {
        guard let window = window?.as(NSWindow.self) else { return nil }
        if let context = windowContext(for: window) { return context }
        let context = NSGraphicsContext()
        context.destination = window
        return context
    }

    @ObjCMethod("attributes")
    func attributes() -> NSObject {
        let attributes = NSMutableDictionary.empty()
        if let destination { attributes.set(destination, forKey: "NSGraphicsContextDestinationAttributeName") }
        return attributes
    }
    @ObjCClassMethod("graphicsContextWithCGContext:flipped:")
    static func graphicsContext(cgContext: UnsafeMutableRawPointer?, flipped: Bool) -> NSGraphicsContext? {
        NSGraphicsContext(cgContext: cgContext, flipped: flipped)
    }
    /// The same, by its name before 10.10, where the port is a CGContextRef.
    @ObjCClassMethod("graphicsContextWithGraphicsPort:flipped:")
    static func graphicsContext(graphicsPort: UnsafeMutableRawPointer?, flipped: Bool) -> NSGraphicsContext? {
        NSGraphicsContext(cgContext: graphicsPort, flipped: flipped)
    }
    // The CGContext borrows the representation's pixel storage.
    private var bitmapDestination: NSBitmapImageRep?

    @ObjCClassMethod("graphicsContextWithBitmapImageRep:")
    static func graphicsContext(bitmapImageRep: NSObject?) -> NSGraphicsContext? {
        guard let rep = bitmapImageRep?.as(NSBitmapImageRep.self), let context = rep.makeContext() else { return nil }
        defer { CG.release(context) }
        let result = NSGraphicsContext(cgContext: context, flipped: false)
        result.bitmapDestination = rep
        return result
    }

    @ObjCClassMethod("saveGraphicsState")
    static func classSaveGraphicsState() {
        GraphicsContextStack.thread.saved.append(current)
        current?.saveGraphicsState()
    }
    @ObjCClassMethod("restoreGraphicsState")
    static func classRestoreGraphicsState() {
        guard let previous = GraphicsContextStack.thread.saved.popLast() else { return }
        current = previous
        current?.restoreGraphicsState()
    }
    @ObjCMethod("saveGraphicsState") func saveGraphicsState() { if let cgContext { CG.saveGState(cgContext) } }
    @ObjCMethod("restoreGraphicsState") func restoreGraphicsState() { if let cgContext { CG.restoreGState(cgContext) } }
    @ObjCMethod("flushGraphics") func flushGraphics() {}
    @ObjCMethod("CGContext") func cgContextObject() -> UnsafeMutableRawPointer? { cgContext }
    @ObjCMethod("graphicsPort") func graphicsPort() -> UnsafeMutableRawPointer? { cgContext }
    /// A Core Image context drawing into this one, made when first asked
    /// for; nil when the app doesn't load Core Image.
    @ObjCMethod("CIContext")
    func ciContextObject() -> NSObject? {
        if let ciContext { return ciContext }
        guard let cls = Classes.named("CIContext") else { return nil }
        typealias Make = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?)
            -> UnsafeMutableRawPointer?
        let made = unsafeBitCast(ObjCRuntime.msgSend, to: Make.self)(cls.pointer, ObjCRuntime.selector("contextWithCGContext:options:"),
                                                                     cgContext, nil)
        ciContext = made.map { NSObject($0) }
        return ciContext
    }
    @ObjCMethod("isFlipped") func isFlipped() -> Bool { flipped }
    // AppKit paints view backings and images into bitmap contexts. The
    // window compositor presents the finished layers separately.
    @ObjCMethod("isDrawingToScreen") func isDrawingToScreen() -> Bool { destination != nil }
    @ObjCMethod("focusStack") func contextFocusStack() -> NSObject? { focusStack }
    @ObjCMethod("setFocusStack:") func setContextFocusStack(_ stack: NSObject?) { focusStack = stack }
    @ObjCMethod("imageInterpolation") func imageInterpolation() -> UInt { 3 }
    @ObjCMethod("setImageInterpolation:") func setImageInterpolation(_ value: UInt) {}
    @ObjCMethod("shouldAntialias") func shouldAntialias() -> Bool { true }
    @ObjCMethod("setShouldAntialias:") func setShouldAntialias(_ value: Bool) { if let cgContext { CG.setShouldAntialias(cgContext, value) } }
    @ObjCMethod("setCompositingOperation:") func setCompositingOperation(_ operation: UInt) {}
    @ObjCMethod("compositingOperation") func compositingOperation() -> UInt { 2 }
    @ObjCMethod("patternPhase") func patternPhase() -> CGPoint { imagePatternPhase }
    @ObjCMethod("setPatternPhase:") func setPatternPhase(_ phase: CGPoint) { imagePatternPhase = phase }
}

/// NSBezierPath: a CGPath, and its line style.
@ObjCClass("NSBezierPath")
open class NSBezierPath: NSObject {
    var path: CGRef?
    var lineWidth: CGFloat = 1
    var miterLimit: CGFloat = 10
    var flatness: CGFloat = 0.6
    /// NSWindingRule: nonzero 0, even-odd 1.
    var windingRule = 0
    var lineCap: Int32 = 0
    var lineJoin: Int32 = 0
    var dash: [CGFloat] = []
    var dashPhase: CGFloat = 0
    nonisolated(unsafe) private static var defaultWindingRule = 0
    nonisolated(unsafe) private static var defaultMiterLimit: CGFloat = 10
    nonisolated(unsafe) static var defaultLineWidth: CGFloat = 1
    nonisolated(unsafe) private static var defaultLineCap: Int32 = 0

    @ObjCMethod("init")
    public required override init() {
        super.init()
        windingRule = NSBezierPath.defaultWindingRule
        miterLimit = NSBezierPath.defaultMiterLimit
        lineWidth = NSBezierPath.defaultLineWidth
        lineCap = NSBezierPath.defaultLineCap
        if CG.ready { path = CG.pathCreateMutable() }
    }

    deinit { if let path { CG.release(path) } }

    static func with(_ build: (CGRef) -> Void) -> NSBezierPath {
        let made = NSBezierPath()
        if let path = made.path { build(path) }
        return made
    }

    @ObjCClassMethod("bezierPath") static func bezierPath() -> NSBezierPath { NSBezierPath() }
    @ObjCClassMethod("bezierPathWithRect:")
    static func bezierPath(rect: CGRect) -> NSBezierPath { with { CG.pathAddRect($0, nil, rect) } }
    @ObjCClassMethod("bezierPathWithOvalInRect:")
    static func bezierPath(ovalIn rect: CGRect) -> NSBezierPath { with { CG.pathAddEllipseInRect($0, nil, rect) } }
    @ObjCClassMethod("bezierPathWithRoundedRect:xRadius:yRadius:")
    static func bezierPath(roundedRect rect: CGRect, xRadius: CGFloat, yRadius: CGFloat) -> NSBezierPath {
        with { path in
            let x = max(0, min(xRadius, rect.width / 2)), y = max(0, min(yRadius, rect.height / 2))
            if x > 0 && y > 0 { CG.pathAddRoundedRect(path, nil, rect, x, y) } else { CG.pathAddRect(path, nil, rect) }
        }
    }
    @ObjCClassMethod("fillRect:") static func fill(rect: CGRect) { NSRectFill(rect) }
    @ObjCClassMethod("strokeRect:") static func stroke(rect: CGRect) { NSFrameRectWithWidth(rect, defaultLineWidth) }
    @ObjCClassMethod("strokeLineFromPoint:toPoint:")
    static func strokeLine(from a: CGPoint, to b: CGPoint) {
        let line = NSBezierPath()
        line.move(to: a)
        line.line(to: b)
        line.stroke()
    }
    @ObjCClassMethod("clipRect:")
    static func clip(rect: CGRect) {
        if let context = NSGraphicsContext.currentCG { CG.clipToRect(context, rect) }
    }
    @ObjCClassMethod("defaultWindingRule") static func classDefaultWindingRule() -> Int { defaultWindingRule }
    @ObjCClassMethod("setDefaultWindingRule:") static func setDefaultWindingRule(_ rule: Int) { defaultWindingRule = rule }
    @ObjCClassMethod("defaultMiterLimit") static func classDefaultMiterLimit() -> CGFloat { defaultMiterLimit }
    @ObjCClassMethod("setDefaultMiterLimit:") static func setDefaultMiterLimit(_ limit: CGFloat) { defaultMiterLimit = limit }
    @ObjCClassMethod("setDefaultLineWidth:") static func setDefaultLineWidth(_ width: CGFloat) { defaultLineWidth = width }
    @ObjCClassMethod("defaultLineWidth") static func classDefaultLineWidth() -> CGFloat { defaultLineWidth }
    @ObjCClassMethod("setDefaultLineCapStyle:") static func setDefaultLineCapStyle(_ style: Int) { defaultLineCap = Int32(style) }
    @ObjCClassMethod("defaultLineCapStyle") static func defaultLineCapStyle() -> Int { Int(defaultLineCap) }

    // Leopard accepts this legacy drawing hint without caching the path.
    @ObjCMethod("setCachesBezierPath:") func setCachesBezierPath(_ flag: Bool) {}
    @ObjCMethod("cachesBezierPath") func cachesBezierPath() -> Bool { false }

    @ObjCMethod("moveToPoint:") func move(to point: CGPoint) { if let path { CG.pathMoveToPoint(path, nil, point.x, point.y) } }
    @ObjCMethod("lineToPoint:") func line(to point: CGPoint) { if let path { CG.pathAddLineToPoint(path, nil, point.x, point.y) } }
    @ObjCMethod("curveToPoint:controlPoint1:controlPoint2:")
    func curve(to point: CGPoint, controlPoint1 a: CGPoint, controlPoint2 b: CGPoint) {
        if let path { CG.pathAddCurveToPoint(path, nil, a.x, a.y, b.x, b.y, point.x, point.y) }
    }
    @ObjCMethod("relativeMoveToPoint:") func relativeMove(to point: CGPoint) { let c = currentPoint(); move(to: CGPoint(x: c.x + point.x, y: c.y + point.y)) }
    @ObjCMethod("relativeLineToPoint:") func relativeLine(to point: CGPoint) { let c = currentPoint(); line(to: CGPoint(x: c.x + point.x, y: c.y + point.y)) }
    @ObjCMethod("closePath") func closePath() { if let path { CG.pathCloseSubpath(path) } }
    @ObjCMethod("removeAllPoints")
    func removeAllPoints() {
        if let path { CG.release(path) }
        path = CG.pathCreateMutable()
    }
    /// The points joined by lines, from where the path is if it has started.
    @ObjCMethod("appendBezierPathWithPoints:count:")
    func append(points: UnsafePointer<CGPoint>?, count: Int) {
        guard let points, count > 0 else { return }
        let starts = elementCount() == 0
        for index in 0..<count { starts && index == 0 ? move(to: points[index]) : line(to: points[index]) }
    }
    @ObjCMethod("appendBezierPath:") func append(_ other: NSBezierPath?) { if let path, let other = other?.path { CG.pathAddPath(path, nil, other) } }
    @ObjCMethod("appendBezierPathWithRect:") func appendRect(_ rect: CGRect) { if let path { CG.pathAddRect(path, nil, rect) } }
    @ObjCMethod("appendBezierPathWithOvalInRect:") func appendOval(in rect: CGRect) { if let path { CG.pathAddEllipseInRect(path, nil, rect) } }
    @ObjCMethod("appendBezierPathWithRoundedRect:xRadius:yRadius:")
    func appendRoundedRect(_ rect: CGRect, xRadius: CGFloat, yRadius: CGFloat) {
        if let path { CG.pathAddRoundedRect(path, nil, rect, max(0, min(xRadius, rect.width / 2)), max(0, min(yRadius, rect.height / 2))) }
    }
    @ObjCMethod("appendBezierPathWithArcWithCenter:radius:startAngle:endAngle:clockwise:")
    func appendArc(center: CGPoint, radius: CGFloat, startAngle: CGFloat, endAngle: CGFloat, clockwise: Bool) {
        if let path { CG.pathAddArc(path, nil, center.x, center.y, radius, startAngle * .pi / 180, endAngle * .pi / 180, clockwise) }
    }
    /// An arc of `radius` tangent to the lines from the current point to
    /// `point1` and from `point1` to `point2`, as CGPathAddArcToPoint draws.
    @ObjCMethod("appendBezierPathWithArcFromPoint:toPoint:radius:")
    func appendArc(from point1: CGPoint, to point2: CGPoint, radius: CGFloat) {
        if let path { CG.pathAddArcToPoint(path, nil, point1.x, point1.y, point2.x, point2.y, radius) }
    }
    @ObjCMethod("appendBezierPathWithArcWithCenter:radius:startAngle:endAngle:")
    func appendArc(center: CGPoint, radius: CGFloat, startAngle: CGFloat, endAngle: CGFloat) {
        appendArc(center: center, radius: radius, startAngle: startAngle, endAngle: endAngle, clockwise: false)
    }
    /// The path's points moved through an NSAffineTransform.
    @ObjCMethod("transformUsingAffineTransform:")
    func transform(using transform: NSObject?) {
        guard let transform = transform?.as(NSAffineTransform.self), let path, let moved = CG.pathCreateMutable() else { return }
        var matrix = transform.matrix
        CG.pathAddPath(moved, &matrix, path)
        CG.release(path)
        self.path = moved
    }
    @ObjCMethod("elementAtIndex:associatedPoints:")
    func element(at index: Int, associatedPoints points: UnsafeMutablePointer<CGPoint>?) -> Int {
        guard let path, let type = CG.pathCubicElement?(path, index, points) else { return -1 }
        return Int(type >= 3 ? type - 1 : type)
    }

    @ObjCMethod("setAssociatedPoints:atIndex:")
    func setAssociatedPoints(_ points: UnsafePointer<CGPoint>?, at index: Int) {
        if let path, let points { CG.pathSetCubicElement?(path, index, points) }
    }

    @ObjCMethod("elementAtIndex:")
    func element(at index: Int) -> Int { element(at: index, associatedPoints: nil) }

    @ObjCMethod("elementCount")
    func elementCount() -> Int { path.flatMap { CG.pathElementCount?($0) } ?? 0 }
    @ObjCMethod("isEmpty") func isEmpty() -> Bool { path.map { CG.pathIsEmpty($0) } ?? true }
    @ObjCMethod("currentPoint") func currentPoint() -> CGPoint { path.map { CG.pathGetCurrentPoint($0) } ?? .zero }
    @ObjCMethod("bounds") func bounds() -> CGRect { path.map { CG.pathGetBoundingBox($0) } ?? .zero }
    @ObjCMethod("controlPointBounds") func controlPointBounds() -> CGRect { bounds() }
    @ObjCMethod("containsPoint:") func contains(_ point: CGPoint) -> Bool { path.map { CG.pathContainsPoint($0, nil, point, windingRule == 1) } ?? false }
    @ObjCMethod("lineWidth") func pathLineWidth() -> CGFloat { lineWidth }
    @ObjCMethod("setLineWidth:") func setLineWidth(_ width: CGFloat) { lineWidth = width }
    @ObjCMethod("windingRule") func pathWindingRule() -> Int { windingRule }
    @ObjCMethod("setWindingRule:") func setWindingRule(_ rule: Int) { windingRule = rule }
    @ObjCMethod("lineCapStyle") func lineCapStyle() -> Int { Int(lineCap) }
    @ObjCMethod("setLineCapStyle:") func setLineCapStyle(_ style: Int) { lineCap = Int32(style) }
    @ObjCMethod("lineJoinStyle") func lineJoinStyle() -> Int { Int(lineJoin) }
    @ObjCMethod("setLineJoinStyle:") func setLineJoinStyle(_ style: Int) { lineJoin = Int32(style) }
    @ObjCMethod("miterLimit") func pathMiterLimit() -> CGFloat { miterLimit }
    @ObjCMethod("setMiterLimit:") func setMiterLimit(_ limit: CGFloat) { miterLimit = limit }
    @ObjCMethod("flatness") func pathFlatness() -> CGFloat { flatness }
    @ObjCMethod("setFlatness:") func setFlatness(_ value: CGFloat) { flatness = value }

    @ObjCMethod("bezierPathByReversingPath")
    final func reversedPath() -> NSBezierPath {
        // Reverse each contour independently, keeping its close at the end.
        enum Segment {
            case line(CGPoint)
            case curve(CGPoint, CGPoint, CGPoint)
        }
        let result = NSBezierPath()
        copyDrawingAttributes(to: result)
        var segments: [Segment] = []
        var start = CGPoint.zero
        var current = CGPoint.zero
        var active = false
        func finish() {
            guard active else { return }
            result.move(to: current)
            for segment in segments.reversed() {
                switch segment {
                case let .line(point): result.line(to: point)
                case let .curve(point, a, b): result.curve(to: point, controlPoint1: a, controlPoint2: b)
                }
            }
            segments.removeAll(keepingCapacity: true)
            active = false
        }

        var points = [CGPoint](repeating: .zero, count: 3)
        for index in 0..<elementCount() {
            switch element(at: index, associatedPoints: &points) {
            case 0:
                finish()
                start = points[0]
                current = start
                active = true
            case 1:
                segments.append(.line(current))
                current = points[0]
                active = true
            case 2:
                // The old start becomes the destination and the handles swap.
                segments.append(.curve(current, points[1], points[0]))
                current = points[2]
                active = true
            case 3 where active:
                finish()
                result.closePath()
                current = start
            default: break
            }
        }
        finish()
        return result
    }

    @ObjCMethod("bezierPathByFlatteningPath")
    func flattened() -> NSBezierPath {
        let result = NSBezierPath()
        copyDrawingAttributes(to: result)
        let framework = "/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics"
        typealias Flatten = @convention(c) (CGRef, CGFloat) -> CGRef?
        guard let path, let symbol = Symbols.symbol(framework, "_CGPathCreateCopyByFlattening"),
              let flattened = unsafeBitCast(symbol, to: Flatten.self)(path, flatness) else {
            result.append(self)
            return result
        }
        if let empty = result.path { CG.release(empty) }
        result.path = flattened
        return result
    }
    @ObjCMethod("setLineDash:count:phase:")
    func setLineDash(_ pattern: UnsafePointer<CGFloat>?, count: Int, phase: CGFloat) {
        dash = pattern.map { Array(UnsafeBufferPointer(start: $0, count: count)) } ?? []
        dashPhase = phase
    }
    @ObjCMethod("copyWithZone:")
    func copy(zone: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer {
        let copy = NSBezierPath()
        copy.append(self)
        copyDrawingAttributes(to: copy)
        return ObjCRuntime.retain(copy.objcObject)!
    }

    private func copyDrawingAttributes(to copy: NSBezierPath) {
        copy.miterLimit = miterLimit
        (copy.lineWidth, copy.flatness, copy.windingRule) = (lineWidth, flatness, windingRule)
        (copy.lineCap, copy.lineJoin, copy.dash, copy.dashPhase) = (lineCap, lineJoin, dash, dashPhase)
    }

    @ObjCMethod("fill")
    func fill() {
        guard let context = NSGraphicsContext.currentCG, let path else { return }
        CG.addPath(context, path)
        windingRule == 1 ? CG.eoFillPath(context) : CG.fillPath(context)
    }

    @ObjCMethod("stroke")
    func stroke() {
        guard let context = NSGraphicsContext.currentCG, let path else { return }
        CG.saveGState(context)
        CG.setMiterLimit(context, miterLimit)
        CG.setLineWidth(context, lineWidth)
        CG.setLineCap(context, lineCap)
        CG.setLineJoin(context, lineJoin)
        if !dash.isEmpty { dash.withUnsafeBufferPointer { CG.setLineDash(context, dashPhase, $0.baseAddress, $0.count) } }
        CG.addPath(context, path)
        CG.strokePath(context)
        CG.restoreGState(context)
    }

    @ObjCMethod("addClip")
    func addClip() {
        guard let context = NSGraphicsContext.currentCG, let path else { return }
        CG.addPath(context, path)
        windingRule == 1 ? CG.eoClip(context) : CG.clip(context)
    }

    @ObjCMethod("setClip") func setClip() { addClip() }
}

// MARK: - Drawing functions

/// Fills `rect` with the current fill color.
@DarwinC("_NSRectFill")
public func NSRectFill(_ rect: CGRect) {
    guard let context = NSGraphicsContext.currentCG else { return }
    CG.fillRect(context, rect)
}

@DarwinC("_NSRectFillUsingOperation")
public func NSRectFillUsingOperation(_ rect: CGRect, _ operation: UInt) {
    Compositing.drawing(operation) { CG.fillRect($0, rect) }
}

@c(__NSDefaultControlTint)
public func NSDefaultControlTint() -> UInt { NSColor.currentControlTint() }

@c(_NSRectFillList)
public func NSRectFillList(_ rects: UnsafePointer<CGRect>?, _ count: Int) {
    guard let rects else { return }
    for index in 0..<count { NSRectFill(rects[index]) }
}

@DarwinC("_NSRectClip")
public func NSRectClip(_ rect: CGRect) {
    guard let context = NSGraphicsContext.currentCG else { return }
    CG.clipToRect(context, rect)
}

/// Draws the inside edge of `rect`, `width` wide, in the fill color.
@DarwinC("_NSFrameRectWithWidth")
public func NSFrameRectWithWidth(_ rect: CGRect, _ width: CGFloat) {
    guard let context = NSGraphicsContext.currentCG else { return }
    CG.fillRect(context, CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: width))
    CG.fillRect(context, CGRect(x: rect.minX, y: rect.maxY - width, width: rect.width, height: width))
    CG.fillRect(context, CGRect(x: rect.minX, y: rect.minY, width: width, height: rect.height))
    CG.fillRect(context, CGRect(x: rect.maxX - width, y: rect.minY, width: width, height: rect.height))
}

@DarwinC("_NSFrameRect")
public func NSFrameRect(_ rect: CGRect) { NSFrameRectWithWidth(rect, 1) }

@DarwinC("_NSFrameRectWithWidthUsingOperation")
public func NSFrameRectWithWidthUsingOperation(_ rect: CGRect, _ width: CGFloat, _ operation: UInt) { NSFrameRectWithWidth(rect, width) }

@DarwinC("_NSEraseRect")
public func NSEraseRect(_ rect: CGRect) {
    guard let context = NSGraphicsContext.currentCG else { return }
    CG.saveGState(context)
    CG.setFill(context, NSColor.whiteColor())
    CG.fillRect(context, rect)
    CG.restoreGState(context)
}

@DarwinC("_NSDrawWindowBackground")
public func NSDrawWindowBackground(_ rect: CGRect) {
    guard let context = NSGraphicsContext.currentCG else { return }
    CG.saveGState(context)
    CG.setFill(context, NSColor.windowBackgroundColor())
    CG.fillRect(context, rect)
    CG.restoreGState(context)
}

/// Fills `rect` in the gray of NSDrawGrayBezel's face.
@DarwinC("_NSDrawGroove")
public func NSDrawGroove(_ rect: CGRect, _ clip: CGRect) {
    NSColor.gridColor().setFill()
    NSFrameRect(rect)
}

@DarwinC("_NSDrawLightBezel")
public func NSDrawLightBezel(_ rect: CGRect, _ clip: CGRect) { NSDrawGroove(rect, clip) }

@DarwinC("_NSDrawGrayBezel")
public func NSDrawGrayBezel(_ rect: CGRect, _ clip: CGRect) { NSDrawGroove(rect, clip) }

/// System template images and symbols Perry draws itself, in the label
/// color of the appearance they are first drawn in.
enum SystemImages {
    static func drawing(for name: String, variableValue: Double? = nil) -> ((CGRect) -> Void)? {
        func stroke(_ path: NSBezierPath, width: CGFloat = 1.3, opacity: CGFloat = 1) {
            let color = NSColor.labelColor()
            (opacity == 1 ? color : color.withAlphaComponent(opacity)).setStroke()
            path.setLineWidth(width)
            path.setLineCapStyle(1)
            path.stroke()
        }
        func line(_ points: [CGPoint]) -> NSBezierPath {
            let path = NSBezierPath()
            path.move(to: points[0])
            for point in points.dropFirst() { path.line(to: point) }
            return path
        }
        switch name {
        case "NSIconViewTemplate":
            return { rect in
                NSColor.labelColor().setFill()
                for y in [rect.minY + 2, rect.midY + 1] {
                    for x in [rect.minX + 2, rect.midX + 1] {
                        let tile = CGRect(x: x, y: y, width: rect.width / 2 - 3, height: rect.height / 2 - 3)
                        NSBezierPath.bezierPath(roundedRect: tile, xRadius: 1, yRadius: 1).fill()
                    }
                }
            }
        case "NSListViewTemplate":
            return { rect in
                NSColor.labelColor().setFill()
                for y in [rect.minY + 3, rect.midY, rect.maxY - 3] {
                    NSBezierPath.bezierPath(rect: CGRect(x: rect.minX + 1, y: y - 1, width: 2, height: 2)).fill()
                    stroke(line([CGPoint(x: rect.minX + 6, y: y), CGPoint(x: rect.maxX - 1, y: y)]), width: 1.5)
                }
            }
        case "NSActionTemplate", "ellipsis.circle":
            // Three dots in a circle.
            return { rect in
                let circle = rect.insetBy(dx: 1.5, dy: 1.5)
                stroke(NSBezierPath.bezierPath(ovalIn: circle))
                NSColor.labelColor().setFill()
                for offset in [-3.5, 0, 3.5] as [CGFloat] {
                    NSBezierPath.bezierPath(ovalIn: CGRect(x: rect.midX + offset - 1.1, y: rect.midY - 1.1, width: 2.2, height: 2.2)).fill()
                }
            }
        case "sidebar.left", "sidebar.leading":
            // A window outline with its left third set off.
            return { rect in
                let frame = rect.insetBy(dx: 1.5, dy: 3)
                stroke(NSBezierPath.bezierPath(roundedRect: frame, xRadius: 2.5, yRadius: 2.5))
                let x = (frame.minX + frame.width * 0.36).rounded() + 0.5
                stroke(line([CGPoint(x: x, y: frame.minY), CGPoint(x: x, y: frame.maxY)]))
            }
        case "NSAddTemplate", "plus":
            return { rect in stroke(line([CGPoint(x: rect.midX, y: rect.minY + 3), CGPoint(x: rect.midX, y: rect.maxY - 3)]));
                stroke(line([CGPoint(x: rect.minX + 3, y: rect.midY), CGPoint(x: rect.maxX - 3, y: rect.midY)])) }
        case "NSRemoveTemplate", "minus":
            return { rect in stroke(line([CGPoint(x: rect.minX + 3, y: rect.midY), CGPoint(x: rect.maxX - 3, y: rect.midY)])) }
        case "NSGoLeftTemplate", "chevron.left":
            return { rect in stroke(line([CGPoint(x: rect.midX + 2.5, y: rect.minY + 3), CGPoint(x: rect.midX - 2.5, y: rect.midY),
                                         CGPoint(x: rect.midX + 2.5, y: rect.maxY - 3)]), width: 1.6) }
        case "NSGoRightTemplate", "chevron.right":
            return { rect in stroke(line([CGPoint(x: rect.midX - 2.5, y: rect.minY + 3), CGPoint(x: rect.midX + 2.5, y: rect.midY),
                                         CGPoint(x: rect.midX - 2.5, y: rect.maxY - 3)]), width: 1.6) }
        case "NSStopProgressTemplate", "xmark":
            return { rect in
                let box = rect.insetBy(dx: 4, dy: 4)
                stroke(line([CGPoint(x: box.minX, y: box.minY), CGPoint(x: box.maxX, y: box.maxY)]))
                stroke(line([CGPoint(x: box.minX, y: box.maxY), CGPoint(x: box.maxX, y: box.minY)]))
            }
        case "NSQuickLookTemplate", "eye":
            // An eye: an almond of two arcs and its pupil.
            return { rect in
                let box = rect.insetBy(dx: 1.5, dy: rect.height * 0.25)
                let left = CGPoint(x: box.minX, y: box.midY), right = CGPoint(x: box.maxX, y: box.midY)
                let lid = NSBezierPath()
                lid.move(to: left)
                lid.curve(to: right, controlPoint1: CGPoint(x: box.minX + box.width * 0.25, y: box.maxY + box.height * 0.3),
                          controlPoint2: CGPoint(x: box.maxX - box.width * 0.25, y: box.maxY + box.height * 0.3))
                lid.curve(to: left, controlPoint1: CGPoint(x: box.maxX - box.width * 0.25, y: box.minY - box.height * 0.3),
                          controlPoint2: CGPoint(x: box.minX + box.width * 0.25, y: box.minY - box.height * 0.3))
                stroke(lid)
                let radius = box.height * 0.32
                NSColor.labelColor().setFill()
                NSBezierPath.bezierPath(ovalIn: CGRect(x: rect.midX - radius, y: rect.midY - radius, width: radius * 2, height: radius * 2)).fill()
            }
        case "NSTouchBarPlayTemplate", "play.fill":
            // A triangle pointing right.
            return { rect in
                let path = line([CGPoint(x: rect.minX + 4, y: rect.minY + 2.5), CGPoint(x: rect.maxX - 2.5, y: rect.midY),
                                 CGPoint(x: rect.minX + 4, y: rect.maxY - 2.5)])
                path.closePath()
                NSColor.labelColor().setFill()
                path.fill()
            }
        case "NSTouchBarPauseTemplate", "pause.fill":
            // Two upright bars.
            return { rect in
                NSColor.labelColor().setFill()
                for x in [rect.midX - 4.5, rect.midX + 1.5] {
                    NSBezierPath.bezierPath(roundedRect: CGRect(x: x, y: rect.minY + 2.5, width: 3, height: rect.height - 5), xRadius: 0.8, yRadius: 0.8).fill()
                }
            }
        case "ellipsis":
            // Three dots in a row.
            return { rect in
                NSColor.labelColor().setFill()
                for offset in [-4.5, 0, 4.5] as [CGFloat] {
                    NSBezierPath.bezierPath(ovalIn: CGRect(x: rect.midX + offset - 1.25, y: rect.midY - 1.25, width: 2.5, height: 2.5)).fill()
                }
            }
        case "plus.circle", "minus.circle":
            // A circle with a plus or minus in it.
            let plus = name == "plus.circle"
            return { rect in
                stroke(NSBezierPath.bezierPath(ovalIn: rect.insetBy(dx: 1.5, dy: 1.5)))
                stroke(line([CGPoint(x: rect.minX + 5, y: rect.midY), CGPoint(x: rect.maxX - 5, y: rect.midY)]))
                if plus { stroke(line([CGPoint(x: rect.midX, y: rect.minY + 5), CGPoint(x: rect.midX, y: rect.maxY - 5)])) }
            }
        case "star", "star.fill":
            // A five-pointed star, point up.
            let filled = name == "star.fill"
            return { rect in
                let center = CGPoint(x: rect.midX, y: rect.midY - rect.height * 0.04)
                let outer = rect.width / 2 - 1.2, inner = outer * 0.45
                let path = NSBezierPath()
                for index in 0..<10 {
                    let angle = CGFloat.pi / 2 + CGFloat(index) * .pi / 5
                    let radius = index % 2 == 0 ? outer : inner
                    let point = CGPoint(x: center.x + cos(angle) * radius, y: center.y + sin(angle) * radius)
                    if index == 0 { path.move(to: point) } else { path.line(to: point) }
                }
                path.closePath()
                path.setLineJoinStyle(1)
                if filled { NSColor.labelColor().setFill(); path.fill() }
                stroke(path, width: 1.1)
            }
        case "clock":
            // A dial with two hands.
            return { rect in
                stroke(NSBezierPath.bezierPath(ovalIn: rect.insetBy(dx: 1.5, dy: 1.5)))
                stroke(line([CGPoint(x: rect.midX, y: rect.maxY - 4), CGPoint(x: rect.midX, y: rect.midY),
                             CGPoint(x: rect.midX + 3, y: rect.midY - 2)]))
            }
        case "globe":
            // A sphere: its outline, a meridian, the equator and two
            // parallels.
            return { rect in
                let ball = rect.insetBy(dx: 1.5, dy: 1.5)
                stroke(NSBezierPath.bezierPath(ovalIn: ball), width: 1.1)
                stroke(NSBezierPath.bezierPath(ovalIn: ball.insetBy(dx: ball.width * 0.28, dy: 0)), width: 1)
                stroke(line([CGPoint(x: ball.minX, y: ball.midY), CGPoint(x: ball.maxX, y: ball.midY)]), width: 1)
                for dy in [-0.3, 0.3] as [CGFloat] {
                    let y = ball.midY + ball.height * dy
                    let half = ball.width / 2 * 0.8
                    stroke(line([CGPoint(x: ball.midX - half, y: y), CGPoint(x: ball.midX + half, y: y)]), width: 1)
                }
            }
        case "music.house":
            // A house outline with a note inside.
            return { rect in
                let left = rect.minX + 2.5, right = rect.maxX - 2.5, bottom = rect.minY + 2, eaves = rect.midY + 1.5
                stroke(line([CGPoint(x: rect.minX + 1, y: eaves + 0.5), CGPoint(x: rect.midX, y: rect.maxY - 1.5),
                             CGPoint(x: rect.maxX - 1, y: eaves + 0.5)]))
                stroke(line([CGPoint(x: left, y: eaves), CGPoint(x: left, y: bottom), CGPoint(x: right, y: bottom), CGPoint(x: right, y: eaves)]))
                NSColor.labelColor().setFill()
                NSBezierPath.bezierPath(ovalIn: CGRect(x: rect.midX - 2.6, y: bottom + 1.5, width: 2.8, height: 2.2)).fill()
                stroke(line([CGPoint(x: rect.midX + 0.1, y: bottom + 2.6), CGPoint(x: rect.midX + 0.1, y: eaves + 0.5),
                             CGPoint(x: rect.midX + 2.2, y: eaves - 0.5)]), width: 1)
            }
        case "speaker.slash", "speaker.slash.fill", "speaker.wave.1.fill", "speaker.wave.3.fill", "speaker.fill":
            // A loudspeaker: a box and its cone, then a stroke through it
            // or sound waves.
            let filled = name.hasSuffix(".fill")
            let waves = name.hasPrefix("speaker.wave.3") ? 3 : name.hasPrefix("speaker.wave.1") ? 1 : 0
            let level = variableValue.map { $0.isNaN ? 1 : min(max($0, 0), 1) } ?? 1
            return { rect in
                let x = rect.minX + 1.5, y = rect.midY
                let cone = line([CGPoint(x: x, y: y - 2), CGPoint(x: x + 3, y: y - 2), CGPoint(x: x + 7, y: y - 5.5),
                                 CGPoint(x: x + 7, y: y + 5.5), CGPoint(x: x + 3, y: y + 2), CGPoint(x: x, y: y + 2)])
                cone.closePath()
                cone.setLineJoinStyle(1)
                if filled { NSColor.labelColor().setFill(); cone.fill() }
                stroke(cone, width: 1.1)
                for index in 0..<waves {
                    let arc = NSBezierPath()
                    arc.appendArc(center: CGPoint(x: x + 7, y: y), radius: 2.5 + CGFloat(index) * 2.3, startAngle: -45, endAngle: 45)
                    let active = min(max(level * Double(waves) - Double(index), 0), 1)
                    stroke(arc, width: 1.1, opacity: 0.25 + 0.75 * CGFloat(active))
                }
                if name.hasPrefix("speaker.slash") {
                    stroke(line([CGPoint(x: rect.minX + 1.5, y: rect.maxY - 1.5), CGPoint(x: rect.maxX - 1.5, y: rect.minY + 1.5)]))
                }
            }
        case "NSStopProgressFreestandingTemplate", "xmark.circle.fill":
            return { rect in
                NSColor.labelColor().setFill()
                NSBezierPath.bezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1)).fill()
                let box = rect.insetBy(dx: 5, dy: 5)
                NSColor.textBackgroundColor().setStroke()
                for points in [[CGPoint(x: box.minX, y: box.minY), CGPoint(x: box.maxX, y: box.maxY)],
                               [CGPoint(x: box.minX, y: box.maxY), CGPoint(x: box.maxX, y: box.minY)]] {
                    let path = line(points)
                    path.setLineWidth(1.5)
                    path.stroke()
                }
            }
        default:
            return nil
        }
    }
}

/// Paint one point along each requested edge, returning the remaining interior.
@DarwinC("_NSDrawTiledRects")
public func NSDrawTiledRects(_ bounds: CGRect, _ clip: CGRect, _ edges: UnsafePointer<UInt>?,
                             _ grays: UnsafePointer<CGFloat>?, _ count: Int) -> CGRect {
    guard let edges, let grays, count > 0 else { return bounds }
    let context = NSGraphicsContext.currentCG
    if let context {
        CG.saveGState(context)
        CG.clipToRect(context, clip)
    }
    defer { if let context { CG.restoreGState(context) } }
    var interior = bounds
    for i in 0..<count {
        var strip = interior
        switch edges[i] {
        case 0, 2:
            strip.size.width = min(1, interior.size.width)
            interior.size.width -= strip.size.width
            if edges[i] == 0 { interior.origin.x += strip.size.width }
            else { strip.origin.x += interior.size.width }
        case 1, 3:
            strip.size.height = min(1, interior.size.height)
            interior.size.height -= strip.size.height
            if edges[i] == 1 { interior.origin.y += strip.size.height }
            else { strip.origin.y += interior.size.height }
        default: continue
        }
        if let context {
            CG.setFill(context, NSColor(white: grays[i], alpha: 1))
            CG.fillRect(context, strip)
        }
    }
    return interior
}

/// A stretchable image with fixed-size end caps, used in older search fields.
@DarwinC("__NSDrawThreeSectionImage")
public func drawThreeSectionImage(_ rect: CGRect, _ first: UnsafeMutableRawPointer?, _ last: UnsafeMutableRawPointer?,
                                  _ middle: UnsafeMutableRawPointer?, _ vertical: Bool, _ flipped: Bool,
                                  _ fraction: CGFloat, _ reverse: Bool) {
    let start = (reverse ? last : first).flatMap { NSObject($0).as(NSImage.self) }
    let center = middle.flatMap { NSObject($0).as(NSImage.self) }
    let end = (reverse ? first : last).flatMap { NSObject($0).as(NSImage.self) }
    let length = vertical ? rect.size.height : rect.size.width
    guard length > 0 else { return }
    func cap(_ image: NSImage?) -> CGFloat {
        guard let image else { return 0 }
        return min(length / 2, vertical ? image.size.height : image.size.width)
    }
    func draw(_ image: NSImage?, _ offset: CGFloat, _ size: CGFloat) {
        var target = rect
        if vertical {
            target.origin.y += offset
            target.size.height = size
        } else {
            target.origin.x += offset
            target.size.width = size
        }
        image?.draw(in: target, fraction: abs(fraction), respectFlipped: flipped)
    }
    let left = cap(start), right = cap(end)
    draw(start, 0, left)
    draw(center, left, length - left - right)
    draw(end, length - right, right)
}

/// NSFont as macOS 27's NSArchiver writes it: an int, the count of the
/// bytes that follow as an array of chars, which hold two little-endian
/// 32-bit numbers (6, then the name's length in bytes) and the name in
/// UTF-16 after its byte order mark, padded to a multiple of 4; then the
/// size as a float and four chars (0, 1, 0, 0 for the fonts tried).
enum FontTypedStream {
    private typealias ArrayF = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafePointer<CChar>, UInt, UnsafeRawPointer) -> Void

    static func encode(_ encoder: Encoder, name: String, size: CGFloat) {
        var text: [UInt8] = [0xFF, 0xFE]
        for unit in name.utf16 { text += [UInt8(unit & 0xFF), UInt8(unit >> 8)] }
        var bytes: [UInt8] = []
        for number in [UInt32(6), UInt32(text.count)] { withUnsafeBytes(of: number.littleEndian) { bytes += $0 } }
        bytes += text
        while bytes.count % 4 != 0 { bytes.append(0) }
        encoder.value("i", Int32(bytes.count))
        bytes.withUnsafeBytes { buffer in
            "c".withCString {
                unsafeBitCast(ObjCRuntime.msgSend, to: ArrayF.self)(encoder.coder.objcObject, ObjCRuntime.selector("encodeArrayOfObjCType:count:at:"),
                                                                    $0, UInt(bytes.count), buffer.baseAddress!)
            }
        }
        encoder.value("f", Float(size))
        for flag: Int8 in [0, 1, 0, 0] { encoder.value("c", flag) }
    }

    /// The name and size; a name not in this form is nil.
    static func decode(_ decoded: Coder) -> (String?, CGFloat) {
        let count = Int(decoded.value("i", Int32(0)))
        var bytes = [UInt8](repeating: 0, count: max(count, 0))
        if count > 0 {
            bytes.withUnsafeMutableBytes { buffer in
                "c".withCString {
                    unsafeBitCast(ObjCRuntime.msgSend, to: ArrayF.self)(decoded.coder.objcObject, ObjCRuntime.selector("decodeArrayOfObjCType:count:at:"),
                                                                        $0, UInt(count), UnsafeRawPointer(buffer.baseAddress!))
                }
            }
        }
        let size = CGFloat(decoded.value("f", Float(0)))
        for _ in 0..<4 { _ = decoded.value("c", Int8(0)) }
        return (name(bytes), size)
    }

    private static func name(_ bytes: [UInt8]) -> String? {
        guard bytes.count >= 8 else { return nil }
        let length = Int(UInt32(bytes[4]) | UInt32(bytes[5]) << 8 | UInt32(bytes[6]) << 16 | UInt32(bytes[7]) << 24)
        guard length >= 2, 8 + length <= bytes.count, bytes[8] == 0xFF, bytes[9] == 0xFE else { return nil }
        let units = stride(from: 10, to: 8 + length - 1, by: 2).map { UInt16(bytes[$0]) | UInt16(bytes[$0 + 1]) << 8 }
        return String(decoding: units, as: UTF16.self)
    }
}

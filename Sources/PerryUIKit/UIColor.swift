import CPerryGeometry
import Glibc
import PerryObjCInterop

// UIColor: a color in sRGB, or a gray, with its CGColor made on first use.
// Setting a color sets the current context's fill and stroke colors. A
// dynamic color is its provider's color for the device's traits, and for
// other traits when resolved with them.

final class ColorState: ObjectState {
    var red: CGFloat = 0
    var green: CGFloat = 0
    var blue: CGFloat = 0
    var alpha: CGFloat = 1
    /// A gray's white level; nil for a color made from components.
    var white: CGFloat?
    /// The CGColor, made on first use and released with the color.
    var cgColor: CGRef?
    /// colorWithPatternImage:'s image, which is drawn as its average color.
    var patternImage: UIImage?
    /// colorWithDynamicProvider:'s block, which gives the color for a trait
    /// collection; the color's components are its color for the device's.
    var provider: ObjCBlock?
    /// A color that differs by appearance without a block: an asset
    /// catalog's, or a system color; red, green, blue and alpha of each.
    var variants: (light: [CGFloat], dark: [CGFloat])?

    deinit { if let cgColor { CG.release(cgColor) } }

    func set(red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat) {
        (self.red, self.green, self.blue, self.alpha, white) = (red, green, blue, alpha, nil)
    }

    func set(white: CGFloat, alpha: CGFloat) {
        (red, green, blue, self.alpha, self.white) = (white, white, white, alpha, white)
    }

    func makeCGColor() -> CGRef {
        if let cgColor { return cgColor }
        let color = white.map { CG.colorCreateGenericGray($0, alpha) } ?? CG.colorCreateSRGB(red, green, blue, alpha)
        cgColor = color
        return color!
    }
}

/// A component as UIColor prints it: `%g`.
private func format(_ value: CGFloat) -> String {
    var buffer = [CChar](repeating: 0, count: 32)
    _ = withVaList([value]) { vsnprintf(&buffer, buffer.count, "%g", $0) }
    return String(cString: buffer)
}

@ObjCClass("UIColor")
open class UIColor: NSObject {
    @ObjCClassMethod("_catalystAccentColor") static func _catalystAccentColor() -> UIColor { controlAccent() }
    @ObjCClassMethod("mtui_primaryTextColor") static func mtui_primaryTextColor() -> UIColor { label() }
    @ObjCClassMethod("mtui_secondaryTextColor") static func mtui_secondaryTextColor() -> UIColor { secondaryLabel() }
    @ObjCClassMethod("mtui_tertiaryTextColor") static func mtui_tertiaryTextColor() -> UIColor { tertiaryLabel() }
    @ObjCClassMethod("mtui_disabledTextColor") static func mtui_disabledTextColor() -> UIColor { tertiaryLabel() }
    @ObjCClassMethod("mtui_primaryColor") static func mtui_primaryColor() -> UIColor { label() }
    @ObjCClassMethod("mtui_secondaryColor") static func mtui_secondaryColor() -> UIColor { secondaryLabel() }
    @ObjCClassMethod("mtui_quaternaryColor") static func mtui_quaternaryColor() -> UIColor { systemGray3() }
    @ObjCClassMethod("mtui_cellHighlightColor") static func mtui_cellHighlightColor() -> UIColor { systemGray4() }
    @ObjCClassMethod("mtui_foregroundColor") static func mtui_foregroundColor() -> UIColor { secondarySystemBackground() }
    @ObjCClassMethod("mtui_switchTintColor") static func mtui_switchTintColor() -> UIColor { systemGreen() }
    @ObjCClassMethod("mtui_stopButtonTextColor") static func timerStopText() -> UIColor { white() }
    @ObjCClassMethod("mtui_stopButtonTintColor") static func timerStopTint() -> UIColor { systemRed() }
    @ObjCClassMethod("_controlAccentColor") static func controlAccent() -> UIColor {
        if let name = NSBundle.main().infoObject(forKey: "NSAccentColorName")?.stringValue,
           let accent = color(UIColor.objCClass, named: name) {
            return accent
        }
        return systemBlue()
    }
    @ObjCClassMethod("mtui_pauseButtonTextColor") static func mtui_pauseButtonTextColor() -> UIColor { systemOrange() }
    @ObjCClassMethod("mtui_pauseButtonTintColor") static func mtui_pauseButtonTintColor() -> UIColor { systemOrange() }
    @ObjCClassMethod("mtui_startResumeButtonTextColor") static func mtui_startResumeButtonTextColor() -> UIColor { white() }
    @ObjCClassMethod("mtui_startResumeButtonTintColor") static func mtui_startResumeButtonTintColor() -> UIColor { systemGreen() }
    @ObjCClassMethod("mtui_disabledStartButtonTintColor") static func mtui_disabledStartButtonTintColor() -> UIColor { systemGray4() }
    @ObjCClassMethod("mtui_stopwatchMajorTickMarkColor") static func mtui_stopwatchMajorTickMarkColor() -> UIColor { label() }
    @ObjCClassMethod("mtui_stopwatchMinorTickMarkColor") static func mtui_stopwatchMinorTickMarkColor() -> UIColor { secondaryLabel() }
    @ObjCClassMethod("mtui_worldClockMapLandColor")
    static func worldClockLand() -> UIColor { dynamic(lightGray: 0.78, darkGray: 0.32) }
    @ObjCClassMethod("mtui_tintColor") static func timerTint() -> UIColor { systemOrange() }
    @ObjCClassMethod("mtui_backgroundColor") static func timerBackground() -> UIColor { systemBackground() }
    @ObjCClassMethod("mtui_cellSeparatorColor") static func timerSeparator() -> UIColor { separator() }

    static let states = StateTable<ColorState>()
    var state: ColorState { UIColor.states[objcObject] }

    /// A new color of class `cls`.
    static func make(_ cls: ObjCClass, _ configure: (ColorState) -> Void) -> UIColor {
        let color = cls.object.allocated().unsafeCast(to: UIColor.self)
        configure(color.state)
        return color
    }

    static func rgb(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat, _ alpha: CGFloat = 1) -> UIColor {
        make(objCClass) { $0.set(red: red, green: green, blue: blue, alpha: alpha) }
    }

    /// A color with a light and a dark appearance (red, green, blue, alpha
    /// each): its own components are those of the system's appearance.
    static func dynamic(light: [CGFloat], dark: [CGFloat]) -> UIColor {
        make(UIDynamicColor.objCClass) { state in
            let shown = SystemAppearance.style == 2 ? dark : light
            state.set(red: shown[0], green: shown[1], blue: shown[2], alpha: shown[3])
            state.variants = (light, dark)
        }
    }

    /// A gray that differs by appearance.
    static func dynamic(lightGray: CGFloat, darkGray: CGFloat) -> UIColor {
        dynamic(light: [lightGray, lightGray, lightGray, 1], dark: [darkGray, darkGray, darkGray, 1])
    }

    static func dynamic(_ light: (CGFloat, CGFloat, CGFloat, CGFloat), _ dark: (CGFloat, CGFloat, CGFloat, CGFloat)) -> UIColor {
        dynamic(light: [light.0 / 255, light.1 / 255, light.2 / 255, light.3], dark: [dark.0 / 255, dark.1 / 255, dark.2 / 255, dark.3])
    }

    static func gray(_ white: CGFloat, _ alpha: CGFloat = 1) -> UIColor {
        make(objCClass) { $0.set(white: white, alpha: alpha) }
    }

    @ObjCMethod("dealloc")
    func dealloc() {
        UIColor.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: UIColor.objCClass.pointer)
    }

    // MARK: Making colors

    /// Patterns aren't tiled here: the color is the image's average.
    @ObjCClassMethod("colorWithPatternImage:")
    static func color(_ cls: ObjCClass, patternImage image: UIImage?) -> UIColor {
        let (r, g, b, a) = image.map(UIColor.averageColor) ?? (0, 0, 0, 0)
        return make(cls) {
            $0.set(red: r, green: g, blue: b, alpha: a)
            $0.patternImage = image
        }
    }

    @ObjCMethod("initWithPatternImage:")
    func initialize(patternImage image: UIImage?) -> Self {
        let (r, g, b, a) = image.map(UIColor.averageColor) ?? (0, 0, 0, 0)
        state.set(red: r, green: g, blue: b, alpha: a)
        state.patternImage = image
        return self
    }

    /// An image's average color, from it drawn at 8 by 8 pixels.
    static func averageColor(_ image: UIImage) -> (CGFloat, CGFloat, CGFloat, CGFloat) {
        guard let cgImage = image.cgImage(), let context = CG.makeContext(size: CGSize(width: 8, height: 8), scale: 1, opaque: false) else {
            return (0, 0, 0, 0)
        }
        defer { CG.release(context) }
        CG.drawFlipped(cgImage, in: CGRect(x: 0, y: 0, width: 8, height: 8), context: context)
        guard let data = CG.bitmapContextGetData(context) else { return (0, 0, 0, 0) }
        // Premultiplied B, G, R, A per pixel.
        var sums = (0.0, 0.0, 0.0, 0.0)
        let bytes = data.assumingMemoryBound(to: UInt8.self)
        for pixel in 0..<64 {
            sums.0 += Double(bytes[pixel * 4 + 2]); sums.1 += Double(bytes[pixel * 4 + 1])
            sums.2 += Double(bytes[pixel * 4]); sums.3 += Double(bytes[pixel * 4 + 3])
        }
        guard sums.3 > 0 else { return (0, 0, 0, 0) }
        return (CGFloat(sums.0 / sums.3), CGFloat(sums.1 / sums.3), CGFloat(sums.2 / sums.3), CGFloat(sums.3 / 64 / 255))
    }

    @ObjCClassMethod("colorWithRed:green:blue:alpha:")
    static func color(_ cls: ObjCClass, red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat) -> UIColor {
        make(cls) { $0.set(red: red, green: green, blue: blue, alpha: alpha) }
    }

    @ObjCMethod("initWithRed:green:blue:alpha:")
    func initialize(red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat) -> Self {
        state.set(red: red, green: green, blue: blue, alpha: alpha)
        return self
    }

    @ObjCClassMethod("colorWithWhite:alpha:")
    static func color(_ cls: ObjCClass, white: CGFloat, alpha: CGFloat) -> UIColor {
        make(cls) { $0.set(white: white, alpha: alpha) }
    }

    @ObjCMethod("initWithWhite:alpha:")
    func initialize(white: CGFloat, alpha: CGFloat) -> Self {
        state.set(white: white, alpha: alpha)
        return self
    }

    @ObjCClassMethod("colorWithHue:saturation:brightness:alpha:")
    static func color(_ cls: ObjCClass, hue: CGFloat, saturation: CGFloat, brightness: CGFloat, alpha: CGFloat) -> UIColor {
        let (r, g, b) = UIColor.rgb(hue: hue, saturation: saturation, brightness: brightness)
        return make(cls) { $0.set(red: r, green: g, blue: b, alpha: alpha) }
    }

    @ObjCMethod("initWithHue:saturation:brightness:alpha:")
    func initialize(hue: CGFloat, saturation: CGFloat, brightness: CGFloat, alpha: CGFloat) -> Self {
        let (r, g, b) = UIColor.rgb(hue: hue, saturation: saturation, brightness: brightness)
        state.set(red: r, green: g, blue: b, alpha: alpha)
        return self
    }

    @ObjCClassMethod("colorWithCGColor:")
    static func color(_ cls: ObjCClass, cgColor: UnsafeMutableRawPointer?) -> UIColor {
        make(cls) { UIColor.set($0, from: cgColor) }
    }

    @ObjCMethod("initWithCGColor:")
    func initialize(cgColor: UnsafeMutableRawPointer?) -> Self {
        UIColor.set(state, from: cgColor)
        return self
    }

    /// The main bundle's asset catalog's color of that name: dynamic when
    /// the catalog has another for the dark appearance.
    @ObjCClassMethod("colorNamed:")
    static func color(_ cls: ObjCClass, named name: String) -> UIColor? {
        catalogColor(cls, AssetCatalog.color(named: name), dark: AssetCatalog.color(named: name, dark: true))
    }

    /// A bundle's asset catalog's color of that name, in the traits'
    /// appearance.
    @ObjCClassMethod("colorNamed:inBundle:compatibleWithTraitCollection:")
    static func color(_ cls: ObjCClass, named name: String, in bundle: NSObject?, compatibleWith traits: NSObject?) -> UIColor? {
        // With no traits, the color follows the appearance it is drawn in.
        guard let style = traits?.as(UITraitCollection.self)?.traits.style, style != 0 else {
            guard let bundle = bundle?.as(NSBundle.self), bundle.objcObject != NSBundle.main().objcObject else {
                return color(cls, named: name)
            }
            let catalog = AssetCatalog.catalog(in: bundle)
            return catalogColor(cls, catalog?.components(named: name, dark: false), dark: catalog?.components(named: name, dark: true))
        }
        let dark = style == 2
        guard let bundle = bundle?.as(NSBundle.self), bundle.objcObject != NSBundle.main().objcObject else {
            return catalogColor(cls, AssetCatalog.color(named: name, dark: dark))
        }
        return catalogColor(cls, AssetCatalog.catalog(in: bundle)?.components(named: name, dark: dark))
    }

    /// Red, green, blue and alpha of a catalog's components.
    private static func rgba(_ components: [CGFloat]) -> [CGFloat]? {
        switch components.count {
        case 1, 2: [components[0], components[0], components[0], components.count > 1 ? components[1] : 1]
        case 3, 4, 5: [components[0], components[1], components[2], components.count > 3 ? components[3] : 1]
        default: nil
        }
    }

    /// A catalog's color, dynamic when its dark appearance differs.
    private static func catalogColor(_ cls: ObjCClass, _ components: [CGFloat]?, dark: [CGFloat]?) -> UIColor? {
        guard let components, let dark, let light = rgba(components), let darker = rgba(dark), light != darker,
              cls.pointer == UIColor.objCClass.pointer else {
            return catalogColor(cls, components)
        }
        return dynamic(light: light, dark: darker)
    }

    /// A color of a catalog's components: white and alpha, or red, green,
    /// blue and alpha.
    private static func catalogColor(_ cls: ObjCClass, _ components: [CGFloat]?) -> UIColor? {
        guard let components else { return nil }
        switch components.count {
        case 1, 2: return make(cls) { $0.set(white: components[0], alpha: components.count > 1 ? components[1] : 1) }
        case 3, 4, 5:
            return make(cls) { $0.set(red: components[0], green: components[1], blue: components[2], alpha: components.count > 3 ? components[3] : 1) }
        default: return nil
        }
    }

    /// Display P3 is taken as sRGB.
    @ObjCClassMethod("colorWithDisplayP3Red:green:blue:alpha:")
    static func color(_ cls: ObjCClass, displayP3Red red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat) -> UIColor {
        make(cls) { $0.set(red: red, green: green, blue: blue, alpha: alpha) }
    }

    /// From a nib: a named system color, with both its appearances, or
    /// components.
    @ObjCMethod("initWithCoder:")
    func initialize(coder: NSObject) -> Self {
        let decoded = Coder(coder: coder)
        if let name = decoded.string("UISystemColorName"), UIColor.objCClass.object.responds(to: name) {
            typealias Send = @convention(c) (UnsafeMutableRawPointer?, UnsafeRawPointer?) -> UnsafeMutableRawPointer?
            if let named = unsafeBitCast(ObjCRuntime.msgSend, to: Send.self)(UIColor.objCClass.pointer, ObjCRuntime.selector(name)) {
                let source = UIColor.states[named]
                (state.red, state.green, state.blue, state.alpha, state.white) = (source.red, source.green, source.blue, source.alpha, source.white)
                state.variants = source.variants
                return self
            }
        }
        // An NSColor's archive, as a Mac writes one (SpriteKit's .sks files,
        // which SpriteKit reads as UIColors): NSColorSpace 1 and 2 are RGB
        // ("NSRGB": "r g b a"), 3 and 4 gray ("NSWhite": "w a"), 10 and 11 a
        // component list ("NSComponents"), as AppKit's NSColor reads them. A
        // colour of a space of its own (NSCustomColorSpace, sRGB as Xcode
        // picks colours) has its components too, and its RGB converted.
        if decoded.has("NSColorSpace") {
            func numbers(_ key: String) -> [CGFloat] {
                guard let data = decoded.object(key)?.as(NSData.self) else { return [] }
                return String(decoding: data.byteArray.prefix { $0 != 0 }, as: UTF8.self).split(separator: " ")
                    .compactMap { Double($0) }.map { CGFloat($0) }
            }
            let components = numbers("NSComponents")
            switch components.count >= 2 ? 10 : decoded.integer("NSColorSpace") {
            case 1, 2:
                let v = numbers("NSRGB")
                if v.count >= 3 { state.set(red: v[0], green: v[1], blue: v[2], alpha: v.count > 3 ? v[3] : 1) }
            case 3, 4:
                let v = numbers("NSWhite")
                if let white = v.first { state.set(white: white, alpha: v.count > 1 ? v[1] : 1) }
            default:
                let v = components
                if v.count >= 4 {
                    state.set(red: v[0], green: v[1], blue: v[2], alpha: v[3])
                } else if v.count >= 2 {
                    state.set(white: v[0], alpha: v[1])
                } else if let white = numbers("NSRGB").first {
                    state.set(white: white, alpha: 1)
                }
            }
            return self
        }
        let alpha: CGFloat = decoded.has("UIAlpha") ? decoded.double("UIAlpha") : 1
        if decoded.integer("UIColorComponentCount") == 2 || (decoded.has("UIWhite") && !decoded.has("UIRed")) {
            state.set(white: decoded.double("UIWhite"), alpha: alpha)
        } else {
            state.set(red: decoded.double("UIRed"), green: decoded.double("UIGreen"), blue: decoded.double("UIBlue"), alpha: alpha)
        }
        return self
    }

    @ObjCClassMethod("colorWithDynamicProvider:")
    static func color(_ cls: ObjCClass, dynamicProvider provider: ObjCBlock) -> NSObject? {
        let resolved = resolve(provider, UITraitCollection.current())
        return make(cls.pointer == UIColor.objCClass.pointer ? UIDynamicColor.objCClass : cls) { state in
            if let resolved {
                let other = resolved.state
                (state.red, state.green, state.blue, state.alpha) = (other.red, other.green, other.blue, other.alpha)
                state.white = other.white
                state.patternImage = other.patternImage
            }
            state.provider = provider
        }
    }

    @ObjCMethod("initWithDynamicProvider:")
    func initialize(dynamicProvider provider: ObjCBlock) -> Self {
        let resolved = UIColor.resolve(provider, UITraitCollection.current())
        if let resolved {
            let other = resolved.state
            (state.red, state.green, state.blue, state.alpha) = (other.red, other.green, other.blue, other.alpha)
            state.white = other.white
            state.patternImage = other.patternImage
        }
        state.provider = provider
        return self
    }

    /// A dynamic color's provider's color for `traits`: the block is given
    /// a trait collection, which apps read without checking for nil, in the
    /// light appearance when `traits` leaves the appearance unspecified.
    private static func resolve(_ provider: ObjCBlock, _ traits: UITraitCollection) -> UIColor? {
        typealias Provider = @convention(c) (UnsafeMutableRawPointer, UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer?
        let traits = traits.traits.style == 0 ? traits.with(style: 1) : traits
        return provider.function(as: Provider.self)(provider.object, traits.objcObject)
            .map { UIColor(objcObject: $0, ownership: .retain) }
    }

    private static func set(_ state: ColorState, from cgColor: UnsafeMutableRawPointer?) {
        guard let cgColor, let components = CG.colorGetComponents(cgColor) else { return }
        if CG.colorGetNumberOfComponents(cgColor) == 2 {
            state.set(white: components[0], alpha: components[1])
        } else {
            state.set(red: components[0], green: components[1], blue: components[2], alpha: components[3])
        }
    }

    static func rgb(hue: CGFloat, saturation: CGFloat, brightness: CGFloat) -> (CGFloat, CGFloat, CGFloat) {
        let h = (hue - hue.rounded(.down)) * 6, sector = Int(h) % 6, f = h - h.rounded(.down)
        let p = brightness * (1 - saturation), q = brightness * (1 - saturation * f), t = brightness * (1 - saturation * (1 - f))
        switch sector {
        case 0: return (brightness, t, p)
        case 1: return (q, brightness, p)
        case 2: return (p, brightness, t)
        case 3: return (p, q, brightness)
        case 4: return (t, p, brightness)
        default: return (brightness, p, q)
        }
    }

    // MARK: Named colors

    @ObjCClassMethod("blackColor") static func black() -> UIColor { gray(0) }
    @ObjCClassMethod("darkGrayColor") static func darkGray() -> UIColor { gray(1.0 / 3) }
    @ObjCClassMethod("lightGrayColor") static func lightGray() -> UIColor { gray(2.0 / 3) }
    @ObjCClassMethod("whiteColor") static func white() -> UIColor { gray(1) }
    @ObjCClassMethod("grayColor") static func grayColor() -> UIColor { gray(0.5) }
    @ObjCClassMethod("clearColor") static func clear() -> UIColor { gray(0, 0) }
    @ObjCClassMethod("redColor") static func red() -> UIColor { rgb(1, 0, 0) }
    @ObjCClassMethod("greenColor") static func green() -> UIColor { rgb(0, 1, 0) }
    @ObjCClassMethod("blueColor") static func blue() -> UIColor { rgb(0, 0, 1) }
    @ObjCClassMethod("cyanColor") static func cyan() -> UIColor { rgb(0, 1, 1) }
    @ObjCClassMethod("yellowColor") static func yellow() -> UIColor { rgb(1, 1, 0) }
    @ObjCClassMethod("magentaColor") static func magenta() -> UIColor { rgb(1, 0, 1) }
    @ObjCClassMethod("orangeColor") static func orange() -> UIColor { rgb(1, 0.5, 0) }
    @ObjCClassMethod("purpleColor") static func purple() -> UIColor { rgb(0.5, 0, 0.5) }
    @ObjCClassMethod("brownColor") static func brown() -> UIColor { rgb(0.6, 0.4, 0.2) }

    // System colors, in their light appearance.
    @ObjCClassMethod("systemRedColor") static func systemRed() -> UIColor { rgb(1, 59.0 / 255, 48.0 / 255) }
    @ObjCClassMethod("systemOrangeColor") static func systemOrange() -> UIColor { rgb(1, 149.0 / 255, 0) }
    @ObjCClassMethod("systemYellowColor") static func systemYellow() -> UIColor { rgb(1, 204.0 / 255, 0) }
    @ObjCClassMethod("systemGreenColor") static func systemGreen() -> UIColor { rgb(52.0 / 255, 199.0 / 255, 89.0 / 255) }
    @ObjCClassMethod("systemTealColor") static func systemTeal() -> UIColor { rgb(48.0 / 255, 176.0 / 255, 199.0 / 255) }
    @ObjCClassMethod("systemBlueColor") static func systemBlue() -> UIColor { rgb(0, 122.0 / 255, 1) }
    @ObjCClassMethod("systemIndigoColor") static func systemIndigo() -> UIColor { rgb(88.0 / 255, 86.0 / 255, 214.0 / 255) }
    @ObjCClassMethod("systemPurpleColor") static func systemPurple() -> UIColor { rgb(175.0 / 255, 82.0 / 255, 222.0 / 255) }
    @ObjCClassMethod("systemPinkColor") static func systemPink() -> UIColor { rgb(1, 45.0 / 255, 85.0 / 255) }
    @ObjCClassMethod("systemGrayColor") static func systemGray() -> UIColor { rgb(142.0 / 255, 142.0 / 255, 147.0 / 255) }
    @ObjCClassMethod("systemGray2Color") static func systemGray2() -> UIColor { dynamic((174, 174, 178, 1), (99, 99, 102, 1)) }
    @ObjCClassMethod("systemGray3Color") static func systemGray3() -> UIColor { dynamic((199, 199, 204, 1), (72, 72, 74, 1)) }
    @ObjCClassMethod("systemGray4Color") static func systemGray4() -> UIColor { dynamic((209, 209, 214, 1), (58, 58, 60, 1)) }
    @ObjCClassMethod("systemGray5Color") static func systemGray5() -> UIColor { dynamic((229, 229, 234, 1), (44, 44, 46, 1)) }
    @ObjCClassMethod("systemGray6Color") static func systemGray6() -> UIColor { dynamic((242, 242, 247, 1), (28, 28, 30, 1)) }
    @ObjCClassMethod("tintColor") static func tint() -> UIColor { systemBlue() }
    @ObjCClassMethod("linkColor") static func link() -> UIColor { systemBlue() }
    @ObjCClassMethod("labelColor") static func label() -> UIColor { dynamic(lightGray: 0, darkGray: 1) }
    @ObjCClassMethod("secondaryLabelColor") static func secondaryLabel() -> UIColor { dynamic((60, 60, 67, 0.6), (235, 235, 245, 0.6)) }
    @ObjCClassMethod("tertiaryLabelColor") static func tertiaryLabel() -> UIColor { dynamic((60, 60, 67, 0.3), (235, 235, 245, 0.3)) }
    @ObjCClassMethod("placeholderTextColor") static func placeholderText() -> UIColor { dynamic((60, 60, 67, 0.3), (235, 235, 245, 0.3)) }
    @ObjCClassMethod("separatorColor") static func separator() -> UIColor { dynamic((60, 60, 67, 0.29), (84, 84, 88, 0.6)) }
    @ObjCClassMethod("opaqueSeparatorColor") static func opaqueSeparator() -> UIColor { dynamic((198, 198, 200, 1), (56, 56, 58, 1)) }
    @ObjCClassMethod("systemBackgroundColor") static func systemBackground() -> UIColor { dynamic(lightGray: 1, darkGray: 0) }
    @ObjCClassMethod("secondarySystemBackgroundColor") static func secondarySystemBackground() -> UIColor { dynamic((242, 242, 247, 1), (28, 28, 30, 1)) }
    @ObjCClassMethod("tertiarySystemBackgroundColor") static func tertiarySystemBackground() -> UIColor { dynamic((255, 255, 255, 1), (44, 44, 46, 1)) }
    @ObjCClassMethod("systemGroupedBackgroundColor") static func systemGroupedBackground() -> UIColor { dynamic((242, 242, 247, 1), (0, 0, 0, 1)) }
    @ObjCClassMethod("groupTableViewBackgroundColor") static func groupTableViewBackground() -> UIColor { systemGroupedBackground() }
    @ObjCClassMethod("secondarySystemGroupedBackgroundColor") static func secondarySystemGroupedBackground() -> UIColor { dynamic((255, 255, 255, 1), (28, 28, 30, 1)) }
    // UIKit's own names for a table's and its cells' backgrounds, which
    // storyboards give a table view controller's views.
    @ObjCClassMethod("tableBackgroundColor") static func tableBackground() -> UIColor { systemBackground() }
    @ObjCClassMethod("tableCellPlainBackgroundColor") static func tableCellPlainBackground() -> UIColor { systemBackground() }
    @ObjCClassMethod("tableCellGroupedBackgroundColor") static func tableCellGroupedBackground() -> UIColor { secondarySystemGroupedBackground() }
    @ObjCClassMethod("tertiarySystemGroupedBackgroundColor") static func tertiarySystemGroupedBackground() -> UIColor { dynamic((242, 242, 247, 1), (44, 44, 46, 1)) }
    @ObjCClassMethod("systemFillColor") static func systemFill() -> UIColor { dynamic((120, 120, 128, 0.2), (120, 120, 128, 0.36)) }
    @ObjCClassMethod("secondarySystemFillColor") static func secondarySystemFill() -> UIColor { dynamic((120, 120, 128, 0.16), (120, 120, 128, 0.32)) }
    @ObjCClassMethod("tertiarySystemFillColor") static func tertiarySystemFill() -> UIColor { dynamic((118, 118, 128, 0.12), (118, 118, 128, 0.24)) }
    @ObjCClassMethod("quaternarySystemFillColor") static func quaternarySystemFill() -> UIColor { dynamic((116, 116, 128, 0.08), (118, 118, 128, 0.18)) }

    // MARK: Components

    @ObjCMethod("getRed:green:blue:alpha:")
    func getRed(_ red: UnsafeMutablePointer<CGFloat>?, green: UnsafeMutablePointer<CGFloat>?, blue: UnsafeMutablePointer<CGFloat>?,
                alpha: UnsafeMutablePointer<CGFloat>?) -> Bool {
        let state = state
        red?.pointee = state.red
        green?.pointee = state.green
        blue?.pointee = state.blue
        alpha?.pointee = state.alpha
        return true
    }

    /// Only a gray has a white level.
    @ObjCMethod("getWhite:alpha:")
    func getWhite(_ white: UnsafeMutablePointer<CGFloat>?, alpha: UnsafeMutablePointer<CGFloat>?) -> Bool {
        guard let level = state.white else { return false }
        white?.pointee = level
        alpha?.pointee = state.alpha
        return true
    }

    @ObjCMethod("getHue:saturation:brightness:alpha:")
    func getHue(_ hue: UnsafeMutablePointer<CGFloat>?, saturation: UnsafeMutablePointer<CGFloat>?,
                brightness: UnsafeMutablePointer<CGFloat>?, alpha: UnsafeMutablePointer<CGFloat>?) -> Bool {
        let (r, g, b) = (state.red, state.green, state.blue)
        let maximum = max(r, g, b), minimum = min(r, g, b), delta = maximum - minimum
        var h: CGFloat = 0
        if delta > 0 {
            if maximum == r { h = (g - b) / delta } else if maximum == g { h = 2 + (b - r) / delta } else { h = 4 + (r - g) / delta }
            h /= 6
            if h < 0 { h += 1 }
        }
        hue?.pointee = h
        saturation?.pointee = maximum > 0 ? delta / maximum : 0
        brightness?.pointee = maximum
        alpha?.pointee = state.alpha
        return true
    }

    @ObjCMethod("colorWithAlphaComponent:")
    func withAlphaComponent(_ alpha: CGFloat) -> UIColor {
        let source = state
        return UIColor.make(objCClass) { state in
            if let white = source.white { state.set(white: white, alpha: alpha) } else {
                state.set(red: source.red, green: source.green, blue: source.blue, alpha: alpha)
            }
        }
    }

    @ObjCMethod("alphaComponent") func alphaComponent() -> CGFloat { state.alpha }

    /// The color's CGColor, which the color owns.
    @ObjCMethod("CGColor") func cgColor() -> UnsafeMutableRawPointer? { state.makeCGColor() }

    /// A dynamic color's provider's color for `traits`; any other color is
    /// itself.
    @ObjCMethod("resolvedColorWithTraitCollection:")
    func resolvedColor(with traits: NSObject?) -> UIColor {
        let collection = traits?.as(UITraitCollection.self) ?? UITraitCollection.current()
        if let variants = state.variants {
            let style = collection.traits.style == 0 ? SystemAppearance.style : collection.traits.style
            let shown = style == 2 ? variants.dark : variants.light
            return UIColor.rgb(shown[0], shown[1], shown[2], shown[3])
        }
        guard let provider = state.provider else { return self }
        return UIColor.resolve(provider, collection) ?? self
    }

    // MARK: Setting

    @ObjCMethod("set")
    func set() {
        setFill()
        setStroke()
    }

    @ObjCMethod("setFill")
    func setFill() {
        guard let context = Graphics.current else { return }
        CG.setFillColorWithColor(context, state.makeCGColor())
    }

    @ObjCMethod("setStroke")
    func setStroke() {
        guard let context = Graphics.current else { return }
        CG.setStrokeColorWithColor(context, state.makeCGColor())
    }

    // MARK: Comparing

    @ObjCMethod("isEqual:")
    func isEqual(_ other: NSObject?) -> Bool {
        guard let other = other?.as(UIColor.self) else { return false }
        let a = state, b = other.state
        return (a.white == nil) == (b.white == nil) && a.red == b.red && a.green == b.green && a.blue == b.blue && a.alpha == b.alpha
    }

    @ObjCMethod("hash")
    func hash() -> UInt {
        let s = state
        return UInt(s.red * 255) << 24 | UInt(s.green * 255) << 16 | UInt(s.blue * 255) << 8 | UInt(s.alpha * 255)
    }

    /// Colors are immutable.
    @ObjCMethod("copyWithZone:")
    func copy(zone: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer { ObjCRuntime.retain(objcObject)! }

    @ObjCMethod("description")
    func description() -> String {
        let s = state
        if let white = s.white { return "UIExtendedGrayColorSpace \(format(white)) \(format(s.alpha))" }
        return "UIExtendedSRGBColorSpace \(format(s.red)) \(format(s.green)) \(format(s.blue)) \(format(s.alpha))"
    }
}

extension NSObject {
    /// A UIColor's CGColor.
    @ObjCMethod("CGColor") func sendCGColor() -> UnsafeMutableRawPointer?
}

// MARK: - UIDynamicColor

/// A color that differs by appearance: UIKit's dynamic colors are a
/// subclass with its own -resolvedColorWithTraitCollection:, which is how
/// SwiftUI tells a color that follows the color scheme from one that is
/// the same in both.
@ObjCClass("UIDynamicColor")
open class UIDynamicColor: UIColor {
    @ObjCMethod("resolvedColorWithTraitCollection:")
    override func resolvedColor(with traits: NSObject?) -> UIColor {
        super.resolvedColor(with: traits)
    }
}

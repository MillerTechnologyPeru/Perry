import CPerryGeometry
import PerryCoreTextShared
import PerryObjCInterop

// CoreText's fonts, as UIKit's: a CTFont is a UIFont and a CTFontDescriptor
// a UIFontDescriptor, as they are toll-free bridged on Darwin, and most of
// their functions are PerryCoreTextShared's, over UIKitCoreTextHost. Here are
// the descriptors and the functions iOS alone has, which are mostly of the
// system's font and text styles.

enum CoreTextTypeIDs {
    static let font: UInt = 0x50_01
    static let fontDescriptor: UInt = 0x50_02
    static let glyphInfo: UInt = 0x50_03
    static let framesetter: UInt = 0x50_04
    static let frame: UInt = 0x50_05
    static let line: UInt = 0x50_06
    static let run: UInt = 0x50_07
    static let runDelegate: UInt = 0x50_08
    static let typesetter: UInt = 0x50_09
    static let paragraphStyle: UInt = 0x50_0B
    static let textTab: UInt = 0x50_0C
}

/// CoreText's attribute and trait keys, as its constants give them.
enum CoreTextKeys {
    static let name = "NSFontNameAttribute"
    static let family = "NSFontFamilyAttribute"
    static let size = "NSFontSizeAttribute"
    static let traits = "NSCTFontTraitsAttribute"
    static let textStyle = "NSCTFontUIUsageAttribute"
    static let weight = "NSCTFontWeightTrait"
    static let symbolic = "NSCTFontSymbolicTrait"
    static let design = "NSCTFontUIFontDesignTrait"
}

/// kCTFontTraitItalic, kCTFontTraitBold and kCTFontTraitMonoSpace.
let italicTrait: UInt32 = 1 << 0
let boldTrait: UInt32 = 1 << 1
let monoSpaceTrait: UInt32 = 1 << 10

final class FontDescriptorState: ObjectState {
    var name: String?
    var family: String?
    var size: CGFloat = 0
    var textStyle: String?
    /// The traits given, by their keys.
    var traits: [String: NSObject] = [:]
    /// The other attributes given: features, a variation, a matrix…
    var others: [String: NSObject] = [:]

    var weight: CGFloat {
        get { CGFloat(traits[CoreTextKeys.weight]?.as(NSNumber.self)?.doubleValue() ?? 0) }
        set { traits[CoreTextKeys.weight] = NSNumber.make(double: Double(newValue)) }
    }
    var symbolicTraits: UInt32 {
        get { traits[CoreTextKeys.symbolic]?.as(NSNumber.self)?.unsignedIntValue() ?? 0 }
        set { traits[CoreTextKeys.symbolic] = NSNumber.make(unsignedInt: newValue) }
    }
    var design: String? {
        get { traits[CoreTextKeys.design]?.stringValue }
        set { traits[CoreTextKeys.design] = newValue.map { NSObject.nibString($0, mutable: false) } }
    }

    func copy(from other: FontDescriptorState) {
        (name, family, size, textStyle) = (other.name, other.family, other.size, other.textStyle)
        (traits, others) = (other.traits, other.others)
    }

    /// The attributes a dictionary gives, over those already set.
    func apply(_ attributes: UnsafeMutableRawPointer?) {
        guard let attributes else { return }
        let dictionary = NSDictionary(objCArgument: attributes)
        for key in dictionary.allKeys().elements.map(\.stringValue) {
            guard let value = dictionary.object(forKey: key) else { continue }
            switch key {
            case CoreTextKeys.name: name = value.stringValue
            case CoreTextKeys.family: family = value.stringValue
            case CoreTextKeys.size: size = CGFloat(value.as(NSNumber.self)?.doubleValue() ?? 0)
            case CoreTextKeys.textStyle: textStyle = value.stringValue
            case CoreTextKeys.traits:
                guard let given = value.as(NSDictionary.self) else { continue }
                for key in given.allKeys().elements.map(\.stringValue) { traits[key] = given.object(forKey: key) }
            default: others[key] = value
            }
        }
    }

    /// What the descriptor was made with.
    var attributes: NSMutableDictionary {
        let attributes = NSMutableDictionary.empty()
        if let name { attributes.set(string: name, forKey: CoreTextKeys.name) }
        if let family { attributes.set(string: family, forKey: CoreTextKeys.family) }
        if size > 0 { attributes.set(NSNumber.make(double: Double(size)), forKey: CoreTextKeys.size) }
        if let textStyle { attributes.set(string: textStyle, forKey: CoreTextKeys.textStyle) }
        if !traits.isEmpty {
            let dictionary = NSMutableDictionary.empty()
            for (key, value) in traits { dictionary.set(value, forKey: key) }
            attributes.set(dictionary, forKey: CoreTextKeys.traits)
        }
        for (key, value) in others { attributes.set(value, forKey: key) }
        return attributes
    }

    /// The traits a font of it has, when it is the system's: its weight,
    /// width and slant, and the symbolic ones.
    var systemTraits: NSMutableDictionary {
        let dictionary = NSMutableDictionary.empty()
        dictionary.set(NSNumber.make(double: 0), forKey: "NSCTFontProportionTrait")
        dictionary.set(NSNumber.make(double: symbolicTraits & italicTrait != 0 ? FontTraits.italicSlant : 0), forKey: "NSCTFontSlantTrait")
        for (key, value) in traits { dictionary.set(value, forKey: key) }
        dictionary.set(NSNumber.make(double: Double(effectiveWeight)), forKey: CoreTextKeys.weight)
        dictionary.set(NSNumber.make(unsignedInt: symbolicTraits), forKey: CoreTextKeys.symbolic)
        return dictionary
    }

    /// One that names no font is the system's too.
    var isSystemFont: Bool { (name ?? family).map { $0.hasPrefix(".") } ?? true }

    /// The weight, with the bold trait at least semibold.
    var effectiveWeight: CGFloat { symbolicTraits & boldTrait != 0 ? Swift.max(weight, 0.3) : weight }
}

@ObjCClass("UIFontDescriptor")
open class UIFontDescriptor: NSObject {
    static let states = StateTable<FontDescriptorState>()
    var state: FontDescriptorState { UIFontDescriptor.states[objcObject] }

    /// A new descriptor, +1.
    static func make(_ configure: (FontDescriptorState) -> Void) -> UnsafeMutableRawPointer {
        let descriptor = objCClass.object.allocated().unsafeCast(to: UIFontDescriptor.self)
        configure(descriptor.state)
        return ObjCRuntime.retain(descriptor.objcObject)!
    }

    static func state(_ descriptor: UnsafeMutableRawPointer?) -> FontDescriptorState? {
        descriptor.map { UIFontDescriptor.states[$0] }
    }

    @ObjCMethod("dealloc")
    func dealloc() {
        UIFontDescriptor.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: UIFontDescriptor.objCClass.pointer)
    }

    @ObjCMethod("initWithCoder:") func initialize(coder: NSObject) -> Self { self }
    @ObjCMethod("_cfTypeID") func cfTypeID() -> UInt { CoreTextTypeIDs.fontDescriptor }
    @ObjCMethod("copyWithZone:") func copy(zone: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer { ObjCRuntime.retain(objcObject)! }

    /// A descriptor with the attributes a dictionary gives.
    @ObjCMethod("initWithFontAttributes:")
    func initialize(fontAttributes attributes: UnsafeMutableRawPointer?) -> Self {
        state.apply(attributes)
        return self
    }

    /// What the descriptor specifies, by attribute.
    @ObjCMethod("fontAttributes")
    func fontAttributes() -> NSObject { state.attributes }

    /// One attribute's value: its font's when the descriptor gives none.
    @ObjCMethod("objectForKey:")
    func object(forKey key: String?) -> NSObject? {
        guard let key else { return nil }
        return CTFontDescriptorCopyAttribute(objcObject, key.objCArgument()).map { NSObject(objcObject: $0, ownership: .adopt) }
    }

    @ObjCClassMethod("fontDescriptorWithFontAttributes:")
    static func descriptor(fontAttributes attributes: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
        ObjCRuntime.autorelease(make { $0.apply(attributes) })
    }

    /// A copy with these attributes over its own.
    @ObjCMethod("fontDescriptorByAddingAttributes:")
    func adding(attributes: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
        let original = state
        return ObjCRuntime.autorelease(UIFontDescriptor.make { copy in
            copy.copy(from: original)
            copy.apply(attributes)
        })
    }

    /// A descriptor of the font with this name and size.
    @ObjCClassMethod("fontDescriptorWithName:size:")
    static func descriptor(name: String, size: CGFloat) -> UnsafeMutableRawPointer? {
        ObjCRuntime.autorelease(make { descriptor in
            descriptor.name = name
            descriptor.size = size
        })
    }

    /// A text style's descriptor, at its size for the content size category.
    static func preferred(textStyle: String, category: String?) -> UnsafeMutableRawPointer? {
        ObjCRuntime.autorelease(make { descriptor in
            descriptor.textStyle = textStyle
            descriptor.size = textStyleSize(textStyle, category: category)
            descriptor.weight = textStyle == "UICTFontTextStyleHeadline" ? 0.4 : 0
        })
    }

    @ObjCClassMethod("preferredFontDescriptorWithTextStyle:")
    static func preferredDescriptor(textStyle: String) -> UnsafeMutableRawPointer? {
        preferred(textStyle: textStyle, category: Application.shared?.preferredContentSizeCategory())
    }

    @ObjCClassMethod("preferredFontDescriptorWithTextStyle:compatibleWithTraitCollection:")
    static func preferredDescriptor(textStyle: String, compatibleWith traits: UITraitCollection?) -> UnsafeMutableRawPointer? {
        preferred(textStyle: textStyle, category: traits?.preferredContentSizeCategory() ?? Application.shared?.preferredContentSizeCategory())
    }

    @ObjCMethod("pointSize") func pointSize() -> CGFloat { state.size }
    @ObjCMethod("symbolicTraits") func symbolicTraits() -> UInt32 { CTFontDescriptorGetSymbolicTraits(objcObject) }

    /// A copy with these symbolic traits instead of its own.
    @ObjCMethod("fontDescriptorWithSymbolicTraits:")
    func withSymbolicTraits(_ traits: UInt32) -> UnsafeMutableRawPointer? {
        ObjCRuntime.autorelease(CTFontDescriptorCreateCopyWithSymbolicTraits(objcObject, traits, .max))
    }

    @ObjCMethod("postscriptName") func postscriptName() -> String { state.name ?? ".SFUI-Regular" }

    /// A copy in one of the system font's designs. Perry has one system
    /// font: the monospaced design asks for its monospaced trait, and the
    /// others give the font as it is.
    @ObjCMethod("fontDescriptorWithDesign:")
    func withDesign(_ design: String?) -> UnsafeMutableRawPointer? {
        let original = state
        return ObjCRuntime.autorelease(UIFontDescriptor.make { copy in
            copy.copy(from: original)
            // UIFontDescriptorTraitMonoSpace.
            if design == "NSCTFontUIFontDesignMonospaced" { copy.symbolicTraits |= 1 << 10 }
        })
    }
}

/// Text styles' sizes by content size category, scaled from the Large
/// category's as UIKit's are.
func textStyleSize(_ style: String, category: String?) -> CGFloat {
    let base = UIFont.textStyleSizes[style] ?? 17
    let steps: [String: CGFloat] = [
        "UICTContentSizeCategoryXS": -3, "UICTContentSizeCategoryS": -2, "UICTContentSizeCategoryM": -1,
        "UICTContentSizeCategoryL": 0, "UICTContentSizeCategoryXL": 2, "UICTContentSizeCategoryXXL": 4,
        "UICTContentSizeCategoryXXXL": 6, "UICTContentSizeCategoryAccessibilityM": 11,
        "UICTContentSizeCategoryAccessibilityL": 16, "UICTContentSizeCategoryAccessibilityXL": 23,
        "UICTContentSizeCategoryAccessibilityXXL": 30, "UICTContentSizeCategoryAccessibilityXXXL": 36,
    ]
    return Swift.max(base + (category.flatMap { steps[$0] } ?? 0), 9)
}

private func string(_ object: UnsafeMutableRawPointer?) -> String? {
    object.map { String(objCArgument: $0) }
}

private func font(_ object: UnsafeMutableRawPointer?) -> UIFont? {
    object.flatMap { NSObject(objCArgument: $0).as(UIFont.self) }
}

// MARK: Descriptors

@c(_CTFontDescriptorGetTypeID)
public func CTFontDescriptorGetTypeID() -> UInt { CoreTextTypeIDs.fontDescriptor }

@c(_CTGlyphInfoGetTypeID)
public func CTGlyphInfoGetTypeID() -> UInt { CoreTextTypeIDs.glyphInfo }

@c(_CTFontDescriptorCreateWithAttributesAndOptions)
public func CTFontDescriptorCreateWithAttributesAndOptions(_ attributes: UnsafeMutableRawPointer?, _ options: UInt) -> UnsafeMutableRawPointer? {
    UIFontDescriptor.make { $0.apply(attributes) }
}

@c(_CTFontDescriptorCreateWithTextStyleAndAttributes)
public func CTFontDescriptorCreateWithTextStyleAndAttributes(
    _ style: UnsafeMutableRawPointer?, _ category: UnsafeMutableRawPointer?, _ attributes: UnsafeMutableRawPointer?
) -> UnsafeMutableRawPointer? {
    UIFontDescriptor.make { state in
        let style = string(style) ?? "UICTFontTextStyleBody"
        state.textStyle = style
        state.size = textStyleSize(style, category: string(category))
        state.weight = style == "UICTFontTextStyleHeadline" ? 0.4 : 0
        state.apply(attributes)
    }
}

/// A user interface font: the system font, at the size given or 12.
@DarwinC("_CTFontDescriptorCreateForUIType")
public func CTFontDescriptorCreateForUIType(_ type: UInt32, _ size: CGFloat, _ language: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    UIFontDescriptor.make { ($0.name, $0.size) = (".SFUI-Regular", size > 0 ? size : 12) }
}

@c(_CTFontDescriptorGetSymbolicTraits)
public func CTFontDescriptorGetSymbolicTraits(_ descriptor: UnsafeMutableRawPointer?) -> UInt32 {
    guard let state = UIFontDescriptor.state(descriptor) else { return 0 }
    guard !state.isSystemFont, state.traits[CoreTextKeys.symbolic] == nil else { return state.symbolicTraits }
    return descriptorTraits(descriptor)?.symbolic ?? 0
}

@DarwinC("_CTFontDescriptorGetWeight")
public func CTFontDescriptorGetWeight(_ descriptor: UnsafeMutableRawPointer?) -> CGFloat {
    guard let state = UIFontDescriptor.state(descriptor) else { return 0 }
    guard !state.isSystemFont, state.traits[CoreTextKeys.weight] == nil else { return state.effectiveWeight }
    return CGFloat(descriptorTraits(descriptor)?.weight ?? 0)
}

/// Those of the font a descriptor names.
private func descriptorTraits(_ descriptor: UnsafeMutableRawPointer?) -> FontTraits? {
    let font = CTFontCreateWithFontDescriptor(descriptor, 0, nil)
    defer { ObjCRuntime.release(font) }
    return fontTraits(font)
}

@DarwinC("_CTFontDescriptorGetTextStyleSize")
public func CTFontDescriptorGetTextStyleSize(
    _ style: UnsafeMutableRawPointer?, _ category: UnsafeMutableRawPointer?, _ options: Int32,
    _ weight: UnsafeMutablePointer<CGFloat>?, _ size: UnsafeMutablePointer<CGFloat>?
) -> CGFloat {
    // The size and weight are given through the pointers too, which is
    // where SwiftUI reads them for its scaled metrics.
    let style = string(style) ?? "UICTFontTextStyleBody"
    let points = textStyleSize(style, category: string(category))
    size?.pointee = points
    weight?.pointee = style == "UICTFontTextStyleHeadline" ? 0.4 : 0
    return points
}

// MARK: Fonts

@DarwinC("_CTFontGetWeight") public func CTFontGetWeight(_ object: UnsafeMutableRawPointer?) -> CGFloat { CGFloat(fontTraits(object)?.weight ?? 0) }

@c(_CTFontIsSystemUIFont)
public func CTFontIsSystemUIFont(_ object: UnsafeMutableRawPointer?) -> Bool {
    font(object)?.state.name.hasPrefix(".") ?? false
}

/// Bold Text's weight for a weight: a step heavier, as UIKit's.
@DarwinC("_CTFontGetAccessibilityBoldWeightOfWeight")
public func CTFontGetAccessibilityBoldWeightOfWeight(_ weight: CGFloat) -> CGFloat { Swift.min(weight + 0.2, 0.62) }

@c(_CTFontGetClippingMetrics)
public func CTFontGetClippingMetrics(_ object: UnsafeMutableRawPointer?, _ ascent: UnsafeMutablePointer<CGFloat>?, _ descent: UnsafeMutablePointer<CGFloat>?) {
    ascent?.pointee = CTFontGetAscent(object)
    descent?.pointee = CTFontGetDescent(object)
}

/// No script needs room beyond the line: there are no outsets.
@c(_CTFontGetLanguageAwareOutsets)
public func CTFontGetLanguageAwareOutsets(
    _ object: UnsafeMutableRawPointer?, _ left: UnsafeMutablePointer<CGFloat>?, _ top: UnsafeMutablePointer<CGFloat>?,
    _ right: UnsafeMutablePointer<CGFloat>?, _ bottom: UnsafeMutablePointer<CGFloat>?
) -> Bool {
    for side in [left, top, right, bottom] { side?.pointee = 0 }
    return false
}

@c(_CTFontCopySystemUIFontExcessiveLineHeightCharacterSet)
public func CTFontCopySystemUIFontExcessiveLineHeightCharacterSet() -> UnsafeMutableRawPointer? { nil }

@c(_CTFontCopyTallestTextStyleLanguageForString)
public func CTFontCopyTallestTextStyleLanguageForString(_ string: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? { nil }

/// The default composition language for every language.
@c(_CTParagraphStyleGetCompositionLanguageForLanguage)
public func CTParagraphStyleGetCompositionLanguageForLanguage(_ language: UnsafeMutableRawPointer?) -> UInt8 { 0 }

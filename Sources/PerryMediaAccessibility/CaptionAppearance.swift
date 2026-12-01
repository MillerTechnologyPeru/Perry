import PerryObjCInterop

// MACaptionAppearance: the caption style of a Mac whose captions were never
// restyled, as a probe shows it. The default domain answers the system's
// values, and says to use them (behavior 0). The user domain (any domain
// but 0) answers the same values. For a value MediaAccessibility lets the
// user's choice override, it says to prefer the content's own style if the
// content has one (behavior 1).

/// MACaptionAppearanceDomain's default domain; any other is the user's.
private let defaultDomain = 0

/// Answers the behavior: whether the content's own style is preferred,
/// which the user domain asks for the values the user's choice overrides.
private func answer(_ domain: Int, _ behavior: UnsafeMutablePointer<Int>?, overridable: Bool) {
    behavior?.pointee = domain != defaultDomain && overridable ? 1 : 0
}

private func color(_ domain: Int, _ behavior: UnsafeMutablePointer<Int>?, overridable: Bool,
                   _ red: Double, _ green: Double, _ blue: Double) -> UnsafeMutableRawPointer? {
    answer(domain, behavior, overridable: overridable)
    return CoreGraphics.functions?.color(red, green, blue, 1)
}

@ObjCConstants
enum CaptionAppearanceNotifications {
    /// Never posted: the style never changes.
    static let kMACaptionAppearanceSettingsChangedNotification = "com.apple.mediaaccessibility.captionAppearanceSettingsChanged"
}

/// White text.
@c(_MACaptionAppearanceCopyForegroundColor)
public func MACaptionAppearanceCopyForegroundColor(_ domain: Int, _ behavior: UnsafeMutablePointer<Int>?) -> UnsafeMutableRawPointer? {
    color(domain, behavior, overridable: true, 1, 1, 1)
}

/// Black behind the text, at an opacity of 0.
@c(_MACaptionAppearanceCopyBackgroundColor)
public func MACaptionAppearanceCopyBackgroundColor(_ domain: Int, _ behavior: UnsafeMutablePointer<Int>?) -> UnsafeMutableRawPointer? {
    color(domain, behavior, overridable: false, 0, 0, 0)
}

/// A black window around the captions, at an opacity of 0.5.
@c(_MACaptionAppearanceCopyWindowColor)
public func MACaptionAppearanceCopyWindowColor(_ domain: Int, _ behavior: UnsafeMutablePointer<Int>?) -> UnsafeMutableRawPointer? {
    color(domain, behavior, overridable: true, 0, 0, 0)
}

@c(_MACaptionAppearanceGetForegroundOpacity)
public func MACaptionAppearanceGetForegroundOpacity(_ domain: Int, _ behavior: UnsafeMutablePointer<Int>?) -> Double {
    answer(domain, behavior, overridable: true)
    return 1
}

@c(_MACaptionAppearanceGetBackgroundOpacity)
public func MACaptionAppearanceGetBackgroundOpacity(_ domain: Int, _ behavior: UnsafeMutablePointer<Int>?) -> Double {
    answer(domain, behavior, overridable: false)
    return 0
}

@c(_MACaptionAppearanceGetWindowOpacity)
public func MACaptionAppearanceGetWindowOpacity(_ domain: Int, _ behavior: UnsafeMutablePointer<Int>?) -> Double {
    answer(domain, behavior, overridable: false)
    return 0.5
}

@c(_MACaptionAppearanceGetWindowRoundedCornerRadius)
public func MACaptionAppearanceGetWindowRoundedCornerRadius(_ domain: Int, _ behavior: UnsafeMutablePointer<Int>?) -> Double {
    answer(domain, behavior, overridable: false)
    return 8
}

/// The size relative to the content's: as the content has it.
@c(_MACaptionAppearanceGetRelativeCharacterSize)
public func MACaptionAppearanceGetRelativeCharacterSize(_ domain: Int, _ behavior: UnsafeMutablePointer<Int>?) -> Double {
    answer(domain, behavior, overridable: true)
    return 1
}

/// kMACaptionAppearanceTextEdgeStyleNone.
@c(_MACaptionAppearanceGetTextEdgeStyle)
public func MACaptionAppearanceGetTextEdgeStyle(_ domain: Int, _ behavior: UnsafeMutablePointer<Int>?) -> Int {
    answer(domain, behavior, overridable: true)
    return 1
}

/// The face of each MACaptionAppearanceFontStyle, from Default to
/// SmallCapital, and the UI usage the monospaced one also names.
private let fontStyles: [(name: String, usage: String?)] = [
    (".AppleSystemUIFontMedium", nil),
    (".AppleSystemUIFontMonospaced-Regular", "CTFontSystemUIMonospacedRegular"),
    ("IowanOldStyle-Bold", nil),
    ("Menlo-Bold", nil),
    ("TrebuchetMS-Bold", nil),
    ("AvenirNext-Medium", nil),
    (".SavoyeLetPlainCC", nil),
    ("Copperplate-Bold", nil),
]

/// A descriptor of the style's face, with no size, and a stroke width of 0.
/// A style beyond SmallCapital is the system font, which the user's choice
/// doesn't override.
@c(_MACaptionAppearanceCopyFontDescriptorForStyle)
public func MACaptionAppearanceCopyFontDescriptorForStyle(_ domain: Int, _ behavior: UnsafeMutablePointer<Int>?,
                                                         _ style: Int) -> UnsafeMutableRawPointer? {
    let known = fontStyles.indices.contains(style)
    answer(domain, behavior, overridable: known)
    guard let coreText = CoreText.functions else { return nil }
    let face = known ? fontStyles[style] : (name: ".AppleSystemUIFont", usage: nil)
    let attributes = NSMutableDictionary.empty()
    attributes.set(.string(face.name), forKey: "NSFontNameAttribute")
    if let usage = face.usage { attributes.set(.string(usage), forKey: "NSCTFontUIUsageAttribute") }
    attributes.set(NSNumber.make(integer: 0), forKey: "MACaptionFontAttributeStrokeWidth")
    return coreText.descriptorCreateWithAttributes(attributes.objcObject)
}

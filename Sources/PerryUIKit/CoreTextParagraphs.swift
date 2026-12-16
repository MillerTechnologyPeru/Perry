import CPerryGeometry
import PerryCoreTextShared
import PerryObjCInterop

// CoreText's paragraph styles, which are UIKit's NSParagraphStyles, its tab
// stops, which are NSTextTabs, and its run delegates.

extension NSParagraphStyle {
    /// The style's settings, for CoreText and the engine.
    var engineParagraph: EngineParagraph {
        get {
            let state = state
            var paragraph = EngineParagraph()
            (paragraph.alignment, paragraph.lineBreakMode, paragraph.direction) = (state.alignment, state.lineBreakMode, state.baseWritingDirection)
            paragraph.firstLineHeadIndent = Double(state.firstLineHeadIndent)
            (paragraph.headIndent, paragraph.tailIndent) = (Double(state.headIndent), Double(state.tailIndent))
            (paragraph.tabs, paragraph.tabInterval) = (state.tabStops, Double(state.defaultTabInterval))
            paragraph.lineHeightMultiple = Double(state.lineHeightMultiple)
            (paragraph.minimumLineHeight, paragraph.maximumLineHeight) = (Double(state.minimumLineHeight), Double(state.maximumLineHeight))
            paragraph.lineSpacing = Double(state.lineSpacing)
            (paragraph.minimumLineSpacing, paragraph.maximumLineSpacing) = (Double(state.minimumLineSpacing), Double(state.maximumLineSpacing))
            paragraph.paragraphSpacing = Double(state.paragraphSpacing)
            paragraph.paragraphSpacingBefore = Double(state.paragraphSpacingBefore)
            paragraph.lineBounds = state.lineBounds
            paragraph.tightens = state.allowsDefaultTighteningForTruncation
            return paragraph
        }
        set {
            let state = state
            (state.alignment, state.lineBreakMode, state.baseWritingDirection) = (newValue.alignment, newValue.lineBreakMode, newValue.direction)
            state.firstLineHeadIndent = CGFloat(newValue.firstLineHeadIndent)
            (state.headIndent, state.tailIndent) = (CGFloat(newValue.headIndent), CGFloat(newValue.tailIndent))
            (state.tabStops, state.defaultTabInterval) = (newValue.tabs, CGFloat(newValue.tabInterval))
            state.tabLocations = TabStops.locations(newValue.tabs)
            state.lineHeightMultiple = CGFloat(newValue.lineHeightMultiple)
            (state.minimumLineHeight, state.maximumLineHeight) = (CGFloat(newValue.minimumLineHeight), CGFloat(newValue.maximumLineHeight))
            state.lineSpacing = CGFloat(newValue.lineSpacing)
            (state.minimumLineSpacing, state.maximumLineSpacing) = (CGFloat(newValue.minimumLineSpacing), CGFloat(newValue.maximumLineSpacing))
            state.paragraphSpacing = CGFloat(newValue.paragraphSpacing)
            state.paragraphSpacingBefore = CGFloat(newValue.paragraphSpacingBefore)
            state.lineBounds = newValue.lineBounds
        }
    }

    static func style(_ object: UnsafeMutableRawPointer?) -> NSParagraphStyle? {
        object.flatMap { NSObject(objCArgument: $0).as(NSParagraphStyle.self) }
    }
}

// MARK: - Paragraph styles

@c(_CTParagraphStyleGetTypeID) public func CTParagraphStyleGetTypeID() -> UInt { CoreTextTypeIDs.paragraphStyle }

@c(_CTParagraphStyleCreate)
public func CTParagraphStyleCreate(_ settings: UnsafeRawPointer?, _ count: Int) -> UnsafeMutableRawPointer? {
    let style = NSMutableParagraphStyle.objCClass.object.allocated().initialized().unsafeCast(to: NSMutableParagraphStyle.self)
    style.engineParagraph = EngineParagraph(settings: settings, count: count)
    return ObjCRuntime.retain(style.objcObject)
}

@c(_CTParagraphStyleCreateCopy)
public func CTParagraphStyleCreateCopy(_ style: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    NSParagraphStyle.style(style)?.copy(zone: nil)
}

/// A paragraph style's setting, copied to `buffer`; false for one there
/// isn't.
@c(_CTParagraphStyleGetValueForSpecifier)
public func CTParagraphStyleGetValueForSpecifier(_ style: UnsafeMutableRawPointer?, _ specifier: UInt32, _ size: Int,
                                                 _ buffer: UnsafeMutableRawPointer?) -> Bool {
    NSParagraphStyle.style(style)?.engineParagraph.copyValue(specifier, size: size, to: buffer) ?? false
}

// MARK: - Tab stops

/// A tab stop: its alignment (NSTextAlignment, left 0) and location.
@ObjCClass("NSTextTab")
open class NSTextTab: NSObject {
    /// As iOS numbers alignments.
    var alignment = 0
    var location: CGFloat = 0
    var options: NSObject?

    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCMethod("initWithTextAlignment:location:options:")
    public required init(textAlignment alignment: Int, location: CGFloat, options: NSObject?) {
        super.init()
        (self.alignment, self.location, self.options) = (AppTextAlignment.convert(alignment), location, options)
    }

    static func make(_ tab: EngineParagraph.Tab) -> NSTextTab {
        let made = NSTextTab()
        (made.alignment, made.location, made.options) = (tab.alignment, CGFloat(tab.location), tab.options)
        return made
    }

    /// The characters that end a decimal tab's column: what goes between a
    /// number's whole part and its fraction where the language is spoken.
    @ObjCClassMethod("columnTerminatorsForLocale:")
    static func columnTerminators(for locale: NSObject?) -> NSObject? {
        typealias Make = @convention(c) (UnsafeMutableRawPointer?, UnsafeRawPointer, UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer?
        typealias Get = @convention(c) (UnsafeMutableRawPointer?, UnsafeRawPointer, UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer?
        guard let sets = Classes.named("NSCharacterSet") else { return nil }
        let key = "locale:decimal separator".objCOwnedReturnValue()
        defer { ObjCRuntime.release(key) }
        let separator = locale.flatMap { unsafeBitCast(ObjCRuntime.msgSend, to: Get.self)($0.objcObject, ObjCRuntime.selector("objectForKey:"), key) }
            .map { String(objCArgument: $0) } ?? "."
        let characters = separator.objCOwnedReturnValue()
        defer { ObjCRuntime.release(characters) }
        return unsafeBitCast(ObjCRuntime.msgSend, to: Make.self)(sets.pointer, ObjCRuntime.selector("characterSetWithCharactersInString:"), characters)
            .map(NSObject.init)
    }

    @ObjCMethod("alignment") func alignmentValue() -> Int { AppTextAlignment.convert(alignment) }
    @ObjCMethod("location") func locationValue() -> CGFloat { location }
    @ObjCMethod("options") func optionsValue() -> NSObject { options ?? NSDictionaryFactory.empty() }
    @ObjCMethod("_cfTypeID") func cfTypeID() -> UInt { CoreTextTypeIDs.textTab }

    @ObjCMethod("copyWithZone:")
    func copy(zone: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer { ObjCRuntime.retain(objcObject)! }

    static func tab(_ object: UnsafeMutableRawPointer?) -> NSTextTab? {
        object.flatMap { NSObject(objCArgument: $0).as(NSTextTab.self) }
    }
}

@c(_CTTextTabGetTypeID) public func CTTextTabGetTypeID() -> UInt { CoreTextTypeIDs.textTab }

/// CTTextAlignment: left 0, right 1, center 2, justified 3, natural 4.
@DarwinC("_CTTextTabCreate")
public func CTTextTabCreate(_ alignment: UInt8, _ location: Double, _ options: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    guard alignment <= 4 else { return nil }
    let tab = EngineParagraph.Tab(location: location, alignment: EngineParagraph.converted(Int(alignment)), options: options.map(NSObject.init))
    return NSTextTab.make(tab).objCOwnedReturnValue()
}

@c(_CTTextTabGetAlignment)
public func CTTextTabGetAlignment(_ tab: UnsafeMutableRawPointer?) -> UInt8 {
    UInt8(truncatingIfNeeded: EngineParagraph.converted(NSTextTab.tab(tab)?.alignment ?? 0))
}

@DarwinC("_CTTextTabGetLocation")
public func CTTextTabGetLocation(_ tab: UnsafeMutableRawPointer?) -> Double { Double(NSTextTab.tab(tab)?.location ?? 0) }

@c(_CTTextTabGetOptions)
public func CTTextTabGetOptions(_ tab: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? { NSTextTab.tab(tab)?.options?.objcObject }

// MARK: - Run delegates

@ObjCClass("__NSCFRunDelegate")
final class CTRunDelegate: NSObject {
    var callbacks: RunDelegateCallbacks?

    @ObjCMethod("init")
    public required override init() { super.init() }

    deinit { callbacks?.end() }

    @ObjCMethod("_cfTypeID") func cfTypeID() -> UInt { CoreTextTypeIDs.runDelegate }

    static func callbacks(_ object: NSObject?) -> RunDelegateCallbacks? { object?.as(CTRunDelegate.self)?.callbacks }
}

@c(_CTRunDelegateGetTypeID) public func CTRunDelegateGetTypeID() -> UInt { CoreTextTypeIDs.runDelegate }

@c(_CTRunDelegateCreate)
public func CTRunDelegateCreate(_ callbacks: UnsafeRawPointer?, _ context: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    guard let callbacks else { return nil }
    let delegate = CTRunDelegate()
    delegate.callbacks = RunDelegateCallbacks(callbacks, context: context)
    return delegate.objCOwnedReturnValue()
}

@c(_CTRunDelegateGetRefCon)
public func CTRunDelegateGetRefCon(_ delegate: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    CTRunDelegate.callbacks(delegate.map(NSObject.init))?.context
}

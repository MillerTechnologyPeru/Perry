import CPerryGeometry
import PerryCoreTextShared
import PerryObjCInterop

// Core Text's framesetters and frames, for Mac apps, with the paragraph
// styles (AppKit's NSParagraphStyles), tab stops (NSTextTabs) and run
// delegates that say how lines are set in them. Frames are always the
// shared engine's, whatever PERRY_CORETEXT_ENGINE says: there was no other
// way to lay them out before it.

// MARK: - Framesetters

@ObjCClass("PerryCTFramesetter")
final class CTFramesetter: NSObject {
    var typesetter: CTTypesetter?

    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCMethod("_cfTypeID") func cfTypeID() -> UInt { CoreTextTypeIDs.framesetter }

    /// The text of a framesetter; nil if a font of its can't be opened.
    static func text(_ object: UnsafeMutableRawPointer?) -> EngineText? {
        object.flatMap { NSObject(objCArgument: $0).as(CTFramesetter.self) }?.typesetter?.engine
    }
}

@c(_CTFramesetterGetTypeID) public func CTFramesetterGetTypeID() -> UInt { CoreTextTypeIDs.framesetter }

@c(_CTFramesetterCreateWithAttributedString)
public func CTFramesetterCreateWithAttributedString(_ string: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    guard let string else { return nil }
    let typesetter = CTTypesetter()
    typesetter.engine = EngineText(string)
    let framesetter = CTFramesetter()
    framesetter.typesetter = typesetter
    return framesetter.objCOwnedReturnValue()
}

@c(_CTFramesetterCreateWithTypesetter)
public func CTFramesetterCreateWithTypesetter(_ typesetter: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    guard let typesetter = CTTypesetter.typesetter(typesetter) else { return nil }
    // One made without the engine keeps its string for this.
    if typesetter.engine == nil, let string = typesetter.string {
        typesetter.engine = EngineText(string.objcObject, options: typesetter.options?.objcObject)
    }
    let framesetter = CTFramesetter()
    framesetter.typesetter = typesetter
    return framesetter.objCOwnedReturnValue()
}

/// The framesetter's typesetter, which lives as long as it does.
@c(_CTFramesetterGetTypesetter)
public func CTFramesetterGetTypesetter(_ framesetter: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    framesetter.flatMap { NSObject(objCArgument: $0).as(CTFramesetter.self) }?.typesetter?.objcObject
}

/// The text's lines in a path, as the attributes say; a length of 0 is to
/// the string's end.
@c(_CTFramesetterCreateFrame)
public func CTFramesetterCreateFrame(_ framesetter: UnsafeMutableRawPointer?, _ stringRange: PerryCFRange, _ path: UnsafeMutableRawPointer?,
                                     _ frameAttributes: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    guard let text = CTFramesetter.text(framesetter) else { return nil }
    let frame = CTFrame()
    frame.engine = text.frame(text.characters(stringRange.location, stringRange.length), path: path, attributes: frameAttributes)
    (frame.path, frame.attributes) = (path.map(NSObject.init), frameAttributes.map(NSObject.init))
    return frame.objCOwnedReturnValue()
}

/// The room the text takes, and what of it fits in the constraints, of
/// which those that aren't positive are none.
@c(_CTFramesetterSuggestFrameSizeWithConstraints)
public func CTFramesetterSuggestFrameSizeWithConstraints(_ framesetter: UnsafeMutableRawPointer?, _ stringRange: PerryCFRange,
                                                         _ frameAttributes: UnsafeMutableRawPointer?, _ constraints: CGSize,
                                                         _ fitRange: UnsafeMutablePointer<PerryCFRange>?) -> CGSize {
    guard let text = CTFramesetter.text(framesetter) else { return .zero }
    let (size, fits) = text.suggestedSize(text.characters(stringRange.location, stringRange.length), attributes: frameAttributes,
                                          constraints: constraints)
    fitRange?.pointee = PerryCFRange(location: fits.lowerBound, length: fits.count)
    return size
}

// MARK: - Frames

@ObjCClass("PerryCTFrame")
final class CTFrame: NSObject {
    var engine: EngineFrame?
    var path: NSObject?
    var attributes: NSObject?
    /// The lines as CTLine objects, made when first asked for.
    private var madeLines: NSMutableArray?

    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCMethod("_cfTypeID") func cfTypeID() -> UInt { CoreTextTypeIDs.frame }

    static func frame(_ object: UnsafeMutableRawPointer?) -> CTFrame? {
        object.flatMap { NSObject(objCArgument: $0).as(CTFrame.self) }
    }

    var lines: NSMutableArray {
        if let madeLines { return madeLines }
        let lines = NSMutableArray.of((engine?.lines ?? []).map { CTLine.make($0) })
        madeLines = lines
        return lines
    }
}

private extension PerryCFRange {
    init(_ range: Range<Int>?) { self.init(location: range?.lowerBound ?? 0, length: range?.count ?? 0) }
}

@c(_CTFrameGetTypeID) public func CTFrameGetTypeID() -> UInt { CoreTextTypeIDs.frame }

/// The characters the frame was made for.
@c(_CTFrameGetStringRange)
public func CTFrameGetStringRange(_ frame: UnsafeMutableRawPointer?) -> PerryCFRange { PerryCFRange(CTFrame.frame(frame)?.engine?.range) }

/// The characters that fit.
@c(_CTFrameGetVisibleStringRange)
public func CTFrameGetVisibleStringRange(_ frame: UnsafeMutableRawPointer?) -> PerryCFRange {
    PerryCFRange(CTFrame.frame(frame)?.engine?.visibleRange)
}

/// What the frame was made with, which lives as long as it does.
@c(_CTFrameGetPath)
public func CTFrameGetPath(_ frame: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? { CTFrame.frame(frame)?.path?.objcObject }

@c(_CTFrameGetFrameAttributes)
public func CTFrameGetFrameAttributes(_ frame: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    CTFrame.frame(frame)?.attributes?.objcObject
}

/// The frame's lines, which live as long as it does.
@c(_CTFrameGetLines)
public func CTFrameGetLines(_ frame: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? { CTFrame.frame(frame)?.lines.objcObject }

/// Where the lines' baselines start, from the corner of the path's box.
@c(_CTFrameGetLineOrigins)
public func CTFrameGetLineOrigins(_ frame: UnsafeMutableRawPointer?, _ range: PerryCFRange, _ origins: UnsafeMutablePointer<CGPoint>?) {
    CTFrame.frame(frame)?.engine?.copyOrigins(range.location, range.length, to: origins)
}

@c(_CTFrameDraw)
public func CTFrameDraw(_ frame: UnsafeMutableRawPointer?, _ context: UnsafeMutableRawPointer?) {
    guard let context, CG.ready else { return }
    CTFrame.frame(frame)?.engine?.draw(in: context) { CoreText.draw($0, in: context) }
}

// MARK: - Paragraph styles

extension NSParagraphStyle {
    /// The style's settings, for Core Text and the engine.
    var engineParagraph: EngineParagraph {
        get {
            var paragraph = EngineParagraph()
            (paragraph.alignment, paragraph.lineBreakMode, paragraph.direction) = (alignment, lineBreakMode, baseWritingDirection)
            paragraph.firstLineHeadIndent = Double(firstLineHeadIndent)
            (paragraph.headIndent, paragraph.tailIndent) = (Double(headIndent), Double(tailIndent))
            (paragraph.tabs, paragraph.tabInterval) = (tabStops, Double(defaultTabInterval))
            paragraph.lineHeightMultiple = Double(lineHeightMultiple)
            (paragraph.minimumLineHeight, paragraph.maximumLineHeight) = (Double(minimumLineHeight), Double(maximumLineHeight))
            paragraph.lineSpacing = Double(lineSpacing)
            (paragraph.minimumLineSpacing, paragraph.maximumLineSpacing) = (Double(minimumLineSpacing), Double(maximumLineSpacing))
            (paragraph.paragraphSpacing, paragraph.paragraphSpacingBefore) = (Double(paragraphSpacing), Double(paragraphSpacingBefore))
            paragraph.lineBounds = lineBounds
            paragraph.tightens = allowsDefaultTighteningForTruncation
            return paragraph
        }
        set {
            (alignment, lineBreakMode, baseWritingDirection) = (newValue.alignment, newValue.lineBreakMode, newValue.direction)
            firstLineHeadIndent = CGFloat(newValue.firstLineHeadIndent)
            (headIndent, tailIndent) = (CGFloat(newValue.headIndent), CGFloat(newValue.tailIndent))
            (tabStops, defaultTabInterval) = (newValue.tabs, CGFloat(newValue.tabInterval))
            lineHeightMultiple = CGFloat(newValue.lineHeightMultiple)
            (minimumLineHeight, maximumLineHeight) = (CGFloat(newValue.minimumLineHeight), CGFloat(newValue.maximumLineHeight))
            lineSpacing = CGFloat(newValue.lineSpacing)
            (minimumLineSpacing, maximumLineSpacing) = (CGFloat(newValue.minimumLineSpacing), CGFloat(newValue.maximumLineSpacing))
            (paragraphSpacing, paragraphSpacingBefore) = (CGFloat(newValue.paragraphSpacing), CGFloat(newValue.paragraphSpacingBefore))
            lineBounds = newValue.lineBounds
        }
    }

    static func style(_ object: UnsafeMutableRawPointer?) -> NSParagraphStyle? {
        object.flatMap { NSObject(objCArgument: $0).as(NSParagraphStyle.self) }
    }
}

@c(_CTParagraphStyleGetTypeID) public func CTParagraphStyleGetTypeID() -> UInt { CoreTextTypeIDs.paragraphStyle }

@c(_CTParagraphStyleCreate)
public func CTParagraphStyleCreate(_ settings: UnsafeRawPointer?, _ settingCount: Int) -> UnsafeMutableRawPointer? {
    let style = NSMutableParagraphStyle()
    style.engineParagraph = EngineParagraph(settings: settings, count: settingCount)
    return style.objCOwnedReturnValue()
}

@c(_CTParagraphStyleCreateCopy)
public func CTParagraphStyleCreateCopy(_ paragraphStyle: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    NSParagraphStyle.style(paragraphStyle)?.copy(zone: nil)
}

/// A paragraph style's setting, copied to the buffer; false for one there
/// isn't.
@c(_CTParagraphStyleGetValueForSpecifier)
public func CTParagraphStyleGetValueForSpecifier(_ paragraphStyle: UnsafeMutableRawPointer?, _ spec: UInt32, _ valueBufferSize: Int,
                                                 _ valueBuffer: UnsafeMutableRawPointer?) -> Bool {
    NSParagraphStyle.style(paragraphStyle)?.engineParagraph.copyValue(spec, size: valueBufferSize, to: valueBuffer) ?? false
}

// MARK: - Tab stops

extension NSTextTab {
    static func make(_ tab: EngineParagraph.Tab) -> NSTextTab {
        let made = NSTextTab()
        (made.alignment, made.location, made.options) = (tab.alignment, CGFloat(tab.location), tab.options)
        return made
    }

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

@ObjCClass("PerryCTRunDelegate")
final class CTRunDelegate: NSObject {
    /// Whether the app has made one yet.
    nonisolated(unsafe) static var wereMade = false

    var callbacks: RunDelegateCallbacks?

    @ObjCMethod("init")
    public required override init() { super.init() }

    deinit { callbacks?.end() }

    @ObjCMethod("_cfTypeID") func cfTypeID() -> UInt { CoreTextTypeIDs.runDelegate }

    static func callbacks(_ object: NSObject?) -> RunDelegateCallbacks? { object?.as(CTRunDelegate.self)?.callbacks }
}

@c(_CTRunDelegateGetTypeID) public func CTRunDelegateGetTypeID() -> UInt { CoreTextTypeIDs.runDelegate }

@c(_CTRunDelegateCreate)
public func CTRunDelegateCreate(_ callbacks: UnsafeRawPointer?, _ refCon: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    guard let callbacks else { return nil }
    let delegate = CTRunDelegate()
    delegate.callbacks = RunDelegateCallbacks(callbacks, context: refCon)
    CTRunDelegate.wereMade = true
    return delegate.objCOwnedReturnValue()
}

@c(_CTRunDelegateGetRefCon)
public func CTRunDelegateGetRefCon(_ runDelegate: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    CTRunDelegate.callbacks(runDelegate.map(NSObject.init))?.context
}

// MARK: - Constants

/// What attributed strings and frames are given, with Darwin's values.
@ObjCConstants
enum CoreTextFrameKeys {
    static let kCTFrameProgressionAttributeName = "CTFrameProgression"
    static let kCTFramePathFillRuleAttributeName = "CTFramePathFillRule"
    static let kCTFramePathWidthAttributeName = "CTFramePathWidth"
    static let kCTFrameClippingPathsAttributeName = "CTFrameClippingPaths"
    static let kCTFramePathClippingPathAttributeName = "CTFramePathClippingPath"
    static let kCTTabColumnTerminatorsAttributeName = "NSTabColumnTerminatorsAttributeName"
    static let kCTRunDelegateAttributeName = "CTRunDelegate"
    static let kCTStrokeWidthAttributeName = "NSStrokeWidth"
    static let kCTStrokeColorAttributeName = "CTStrokeColor"
    static let kCTUnderlineStyleAttributeName = "NSUnderline"
    static let kCTUnderlineColorAttributeName = "CTUnderlineColor"
}

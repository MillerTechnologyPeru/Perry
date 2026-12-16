import CPerryGeometry
import PerryObjCInterop
import SwiftText

// Paragraph styles and tab stops as CTParagraphStyle and CTTextTab have
// them, over each provider's NSParagraphStyle and NSTextTab, and run
// delegates' callbacks.

/// A paragraph style's settings. The providers' alignments and Core Text's
/// are numbered differently: here they are as iOS numbers them, left 0,
/// center 1, right 2, justified 3 and natural 4.
public struct EngineParagraph {
    public struct Tab {
        public var location: Double
        public var alignment: Int
        /// An NSTextTab's options.
        public var options: NSObject?

        public init(location: Double, alignment: Int, options: NSObject?) {
            (self.location, self.alignment, self.options) = (location, alignment, options)
        }
    }

    public var alignment = 4
    /// NSLineBreakMode: words 0, characters 1, clipped 2, and cut at the
    /// start 3, the end 4 or in the middle 5.
    public var lineBreakMode = 0
    /// NSWritingDirection: natural -1, left to right 0, right to left 1.
    public var direction = -1

    public var firstLineHeadIndent = 0.0
    public var headIndent = 0.0
    public var tailIndent = 0.0

    /// An array of NSTextTabs; nil for Core Text's default stops.
    public var tabs: NSObject?
    /// How far apart stops after the last are; 0 for none.
    public var tabInterval = 0.0

    public var lineHeightMultiple = 0.0
    public var minimumLineHeight = 0.0
    public var maximumLineHeight = 0.0

    /// What NSParagraphStyle calls line spacing.
    public var lineSpacing = 0.0
    public var minimumLineSpacing = 0.0
    public var maximumLineSpacing = Self.noMaximum
    public var paragraphSpacing = 0.0
    public var paragraphSpacingBefore = 0.0

    /// Whether strings may be drawn a little tighter rather than cut.
    public var tightens = true

    /// CTLineBoundsOptions. They are kept for who asks: lines' edges are
    /// where their first and last characters' are all the same.
    public var lineBounds: UInt = 0

    /// The most there may be between lines when nothing is set, as Darwin
    /// gives it.
    public static let noMaximum = 10_000_000.0

    public init() {}
}

// MARK: - Settings

extension EngineParagraph {
    /// CTParagraphStyleSpecifier.
    private enum Specifier: UInt32 {
        case alignment, firstLineHeadIndent, headIndent, tailIndent, tabStops, defaultTabInterval, lineBreakMode
        case lineHeightMultiple, maximumLineHeight, minimumLineHeight
        /// The minimum line spacing's old name.
        case lineSpacing
        case paragraphSpacing, paragraphSpacingBefore, baseWritingDirection
        case maximumLineSpacing, minimumLineSpacing, lineSpacingAdjustment
        case lineBoundsOptions

        var number: WritableKeyPath<EngineParagraph, Double>? {
            switch self {
            case .firstLineHeadIndent: \.firstLineHeadIndent
            case .headIndent: \.headIndent
            case .tailIndent: \.tailIndent
            case .defaultTabInterval: \.tabInterval
            case .lineHeightMultiple: \.lineHeightMultiple
            case .maximumLineHeight: \.maximumLineHeight
            case .minimumLineHeight: \.minimumLineHeight
            case .lineSpacing, .minimumLineSpacing: \.minimumLineSpacing
            case .paragraphSpacing: \.paragraphSpacing
            case .paragraphSpacingBefore: \.paragraphSpacingBefore
            case .maximumLineSpacing: \.maximumLineSpacing
            case .lineSpacingAdjustment: \.lineSpacing
            case .alignment, .tabStops, .lineBreakMode, .baseWritingDirection, .lineBoundsOptions: nil
            }
        }
    }

    /// CTParagraphStyleSetting.
    private struct Setting {
        var specifier: UInt32
        var size: Int
        var value: UnsafeRawPointer?
    }

    /// CTTextAlignment (left 0, right 1, center 2) as iOS numbers
    /// alignments, and back.
    public static func converted(_ alignment: Int) -> Int { alignment == 1 ? 2 : alignment == 2 ? 1 : alignment }

    /// CTParagraphStyleCreate's settings. Numbers may be of either size.
    public init(settings: UnsafeRawPointer?, count: Int) {
        self.init()
        let settings = settings?.assumingMemoryBound(to: Setting.self)
        for index in 0 ..< max(count, 0) {
            guard let setting = settings?[index], let specifier = Specifier(rawValue: setting.specifier), let value = setting.value,
                  setting.size > 0 else { continue }
            if let number = specifier.number {
                switch setting.size {
                case 8: self[keyPath: number] = value.loadUnaligned(as: Double.self)
                case 4: self[keyPath: number] = Double(value.loadUnaligned(as: Float.self))
                default: break
                }
                continue
            }
            switch specifier {
            case .alignment: alignment = Self.converted(Int(value.load(as: UInt8.self)))
            case .lineBreakMode: lineBreakMode = Int(value.load(as: UInt8.self))
            case .baseWritingDirection: direction = Int(value.load(as: Int8.self))
            case .tabStops:
                if setting.size == MemoryLayout<UnsafeMutableRawPointer?>.size {
                    tabs = value.loadUnaligned(as: UnsafeMutableRawPointer?.self).map(NSObject.init)
                }
            case .lineBoundsOptions: if setting.size == MemoryLayout<UInt>.size { lineBounds = value.loadUnaligned(as: UInt.self) }
            default: break
            }
        }
    }

    /// CTParagraphStyleGetValueForSpecifier: copies a setting to a buffer of
    /// at least its size; false for what isn't one. Tab stops aren't
    /// retained, and live as long as the style.
    public func copyValue(_ specifier: UInt32, size: Int, to buffer: UnsafeMutableRawPointer?) -> Bool {
        guard let buffer, let specifier = Specifier(rawValue: specifier) else { return false }
        func copy<T>(_ value: T) -> Bool {
            guard size >= MemoryLayout<T>.size else { return false }
            withUnsafeBytes(of: value) { buffer.copyMemory(from: $0.baseAddress!, byteCount: $0.count) }
            return true
        }
        if let number = specifier.number { return copy(CGFloat(self[keyPath: number])) }
        switch specifier {
        case .alignment: return copy(UInt8(truncatingIfNeeded: Self.converted(alignment)))
        case .lineBreakMode: return copy(UInt8(truncatingIfNeeded: lineBreakMode))
        case .baseWritingDirection: return copy(Int8(truncatingIfNeeded: direction))
        case .lineBoundsOptions: return copy(lineBounds)
        default: return copy((tabs ?? Self.defaultTabs).objcObject)
        }
    }

    /// Core Text's default stops: twelve, 28 points apart.
    nonisolated(unsafe) private static let defaultTabs: NSObject = {
        let tabs = Wrapped.MutableArray.empty()
        for index in 1 ... 12 { tabs.add(CoreTextEngine.host.tab(Tab(location: Double(index) * 28, alignment: 0, options: nil))) }
        return tabs
    }()
}

// MARK: - For the engine

extension EngineParagraph {
    static func alignment(_ alignment: Int) -> ParagraphStyle.Alignment {
        switch alignment {
        case 0: .left
        case 1: .center
        case 2: .right
        case 3: .justified
        default: .natural
        }
    }

    static func breaking(_ mode: Int) -> ParagraphStyle.Breaking {
        switch mode {
        case 1: .characters
        case 2: .clipped
        case 3: .truncated(.start)
        case 4: .truncated(.end)
        case 5: .truncated(.middle)
        default: .words
        }
    }

    var style: ParagraphStyle {
        var style = ParagraphStyle()
        style.alignment = Self.alignment(alignment)
        style.breaking = Self.breaking(lineBreakMode)
        (style.firstLineIndent, style.indent, style.tailIndent) = (firstLineHeadIndent, headIndent, tailIndent)
        (style.lineHeightMultiple, style.minimumLineHeight, style.maximumLineHeight) = (lineHeightMultiple, minimumLineHeight, maximumLineHeight)
        style.lineSpacing = lineSpacing
        // Without a minimum, less than no spacing brings lines closer.
        if minimumLineSpacing != 0 { style.minimumLineSpacing = minimumLineSpacing }
        if maximumLineSpacing < Self.noMaximum { style.maximumLineSpacing = maximumLineSpacing }
        (style.spacing, style.spacingBefore) = (paragraphSpacing, paragraphSpacingBefore)
        return style
    }

    var tabStops: TabStops {
        guard let tabs else { return TabStops(interval: tabInterval) }
        let stops = Wrapped.Array(tabs.objcObject).elements.compactMap(CoreTextEngine.host.tab)
        return TabStops(stops.map { tab in
            var terminators: Set<Unicode.Scalar> = []
            // The characters of a set can't be listed, but these are what a
            // column of numbers may line up at.
            if let options = tab.options, let set = Wrapped.Dictionary(options.objcObject).object(forKey: "NSTabColumnTerminatorsAttributeName") {
                let set = Wrapped.CharacterSet(set.objcObject)
                terminators = Set((UInt16(0x20) ... 0xFF).filter(set.contains).compactMap(Unicode.Scalar.init))
            }
            return TabStop(at: tab.location, alignment: tab.alignment == 1 ? .center : tab.alignment == 2 ? .end : .start,
                           terminators: terminators)
        }, interval: tabInterval)
    }
}

// MARK: - Run delegates

/// CTRunDelegateCallbacks: a version, then the functions that are given the
/// delegate's context: one for when it is gone, and the ascent, descent and
/// width of the characters it stands for.
public struct RunDelegateCallbacks {
    private typealias Measure = @convention(c) (UnsafeMutableRawPointer?) -> CGFloat
    private typealias Deallocate = @convention(c) (UnsafeMutableRawPointer?) -> Void

    public let context: UnsafeMutableRawPointer?
    private let deallocate: Deallocate?
    private let ascent: Measure?
    private let descent: Measure?
    private let width: Measure?

    public init(_ callbacks: UnsafeRawPointer, context: UnsafeMutableRawPointer?) {
        let word = MemoryLayout<Int>.size
        self.context = context
        deallocate = callbacks.load(fromByteOffset: word, as: Deallocate?.self)
        ascent = callbacks.load(fromByteOffset: word * 2, as: Measure?.self)
        descent = callbacks.load(fromByteOffset: word * 3, as: Measure?.self)
        width = callbacks.load(fromByteOffset: word * 4, as: Measure?.self)
    }

    public func measure() -> (width: Double, metrics: EngineMetrics) {
        (Double(width?(context) ?? 0), EngineMetrics(ascent: Double(ascent?(context) ?? 0), descent: Double(descent?(context) ?? 0), leading: 0))
    }

    /// Called once, when the delegate is freed.
    public func end() { deallocate?(context) }
}

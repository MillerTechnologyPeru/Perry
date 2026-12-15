import CPerryCarbon
import Graphite2D
import GraphiteAppearance
import GraphiteCore
import GraphiteText
import PerryObjCInterop

// Text in the theme's fonts, for the Appearance Manager in the current port
// and HITheme in a CGContext: GraphiteAppearance breaks it into lines and
// cuts it, GraphiteText measures it as it draws it.

private let paramErr: Int32 = -50

// MARK: - Core Foundation's strings

private func foundation<Function>(_ name: String, as type: Function.Type) -> Function? {
    name.withCString { carbon_function("/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation", $0) }
        .map { unsafeBitCast($0, to: type) }
}

private enum StringCalls {
    static let utf8: UInt32 = 0x0800_0100
    static let length = foundation("_CFStringGetLength", as: (@convention(c) (UnsafeRawPointer?) -> Int).self)
    static let bytes = foundation("_CFStringGetCString", as: (@convention(c) (UnsafeRawPointer?, UnsafeMutablePointer<CChar>?, Int, UInt32) -> UInt8).self)
    static let make = foundation("_CFStringCreateWithCString", as: (@convention(c) (UnsafeRawPointer?, UnsafePointer<CChar>?, UInt32) -> UnsafeMutableRawPointer?).self)
    static let replace = foundation("_CFStringReplaceAll", as: (@convention(c) (UnsafeMutableRawPointer?, UnsafeRawPointer?) -> Void).self)
    static let release = foundation("_CFRelease", as: (@convention(c) (UnsafeRawPointer?) -> Void).self)
    static let type = foundation("_CFGetTypeID", as: (@convention(c) (UnsafeRawPointer?) -> UInt).self)
    static let attributedType = foundation("_CFAttributedStringGetTypeID", as: (@convention(c) () -> UInt).self)
    static let attributedString = foundation("_CFAttributedStringGetString", as: (@convention(c) (UnsafeRawPointer?) -> UnsafeRawPointer?).self)
}

/// A CFString's characters; nil for no string.
private func characters(of string: UnsafeRawPointer?) -> String? {
    guard let string, let length = StringCalls.length, let bytes = StringCalls.bytes else { return nil }
    var buffer = [CChar](repeating: 0, count: length(string) * 4 + 1)
    guard bytes(string, &buffer, buffer.count, StringCalls.utf8) != 0 else { return nil }
    return String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
}

/// A CFString or CFAttributedString's characters, as HITheme takes either.
private func characters(ofEither string: UnsafeRawPointer?) -> String? {
    guard let string else { return nil }
    if let type = StringCalls.type, let attributed = StringCalls.attributedType, type(string) == attributed() {
        return characters(of: StringCalls.attributedString?(string))
    }
    return characters(of: string)
}

/// A new CFString, for the caller to release.
func makeCFString(_ string: String) -> UnsafeMutableRawPointer? {
    string.withCString { StringCalls.make?(nil, $0, StringCalls.utf8) }
}

// MARK: - The font

/// A font text is set in: one of the theme's, or the one the current port or
/// a CTFont has.
private struct Typeface {
    var family: Int16
    var size: Int16
    var style: UInt8
    var lineHeight: Int
    var ascent: Int

    static let currentPort: UInt16 = 200
    static let specified: UInt16 = 201

    /// The theme's family's number here: the system font's, where it isn't
    /// installed.
    static var themeFamily: Int16 { ThemeFont.family.withCString { carbon_family_number($0) } }

    init(_ font: ThemeFont) {
        (family, size, style) = (Self.themeFamily, font.size, font.style)
        (lineHeight, ascent) = (font.lineHeight, font.ascent)
    }

    /// nil for a ThemeFontID that is none.
    init?(id: UInt16, specified font: UnsafeRawPointer? = nil) {
        switch id {
        case Self.currentPort:
            guard let port = carbon_current_port()?.pointee else { return nil }
            self.init(family: port.textFont, size: port.textSize == 0 ? 12 : port.textSize, style: UInt8(truncatingIfNeeded: port.textFace))
        case Self.specified:
            typealias Size = @convention(c) (UnsafeRawPointer?) -> CGFloat
            guard let font, let size = carbon_function("/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices", "perry_native_CTFontGetSize")
                .map({ unsafeBitCast($0, to: Size.self) }) else { self.init(id: 0); return }
            self.init(family: Self.themeFamily, size: Int16(clamping: Int(size(font).rounded())), style: 0)
        default:
            guard let font = ThemeFont(id: id) else { return nil }
            self.init(font)
        }
    }

    private init(family: Int16, size: Int16, style: UInt8) {
        (self.family, self.size, self.style, lineHeight, ascent) = (family, size, style, 0, 0)
        let port = Graphite2D.Port(portRect: .zero)
        port.text = settings
        let metrics = port.fontInfo(fonts: fontRegistry(family: family))
        (lineHeight, ascent) = (Int(metrics.ascent) + Int(metrics.descent) + Int(metrics.leading), Int(metrics.ascent))
    }

    var settings: TextSettings { TextSettings(font: family, face: style, size: size, mode: TransferMode(rawValue: 1)) }

    /// How wide characters are, in whole pixels.
    func measure() -> (String) -> Double {
        let port = Graphite2D.Port(portRect: .zero), fonts = fontRegistry(family: family)
        port.text = settings
        return { Double(port.textWidth($0.unicodeScalars, fonts: fonts)) }
    }
}

// MARK: - Lines

/// Text broken into lines, how wide the widest is, and whether any was cut.
private struct SetText {
    var lines: [String] = []
    var width = 0.0
    var isTruncated = false

    /// - Parameters:
    ///   - width: where lines break; nil for only where the text does.
    ///   - position: where text past `maximumLines` is cut; nil not to.
    init(_ text: String, width limit: Double?, maximumLines: Int = 0, truncating position: ThemeText.TruncationPosition? = nil, in face: Typeface) {
        let measure = face.measure()
        lines = ThemeText.lines(text, width: limit, measure: measure)
        if let position, let limit, !text.isEmpty {
            // One line takes no notice of the text's own.
            let flat = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).joined(separator: " ")
            let count = max(1, maximumLines)
            if count == 1 {
                lines = [flat]
            } else if lines.count > count {
                lines = Array(lines[..<(count - 1)]) + [lines[(count - 1)...].joined(separator: " ")]
            }
            if let last = lines.last, let cut = ThemeText.truncate(last, width: limit, at: position, measure: measure) {
                lines[lines.count - 1] = cut
                isTruncated = true
            }
        }
        width = lines.map(measure).max() ?? 0
    }
}

private enum Justification { case leading, center, trailing }

/// Draws lines in a rectangle's width from `top` down: in a context in its
/// fill color, else in the current port in its, inside the rectangle only.
private func draw(_ text: SetText, in rect: GraphiteCore.Rect, top: Int, _ justification: Justification, _ face: Typeface,
                  context: ThemeContext? = nil, clips: Bool = true) -> Int32 {
    let measure = face.measure()
    let places = text.lines.enumerated().map { index, line -> (line: String, h: Int, v: Int) in
        let room = Int(rect.right) - Int(rect.left) - Int(measure(line))
        let inset = switch justification { case .leading: 0; case .center: room / 2; case .trailing: room }
        return (line, Int(rect.left) + inset, top + face.ascent + index * face.lineHeight)
    }
    if let context {
        guard let save = CoreGraphicsCalls.save, let restore = CoreGraphicsCalls.restore else { return -4 }
        save(context.context)
        if clips { context.boxes(Graphite2D.Region(rect: rect)).withUnsafeBufferPointer { CoreGraphicsCalls.clip?(context.context, $0.baseAddress, $0.count) } }
        var result: Int32 = 0
        for place in places where !place.line.isEmpty && result == 0 {
            result = draw(place.line, at: HIPoint(x: CGFloat(place.h), y: CGFloat(place.v)), face, context)
        }
        restore(context.context)
        return result
    }
    guard let current = carbon_current_port() else { return 0 }
    withDrawingPort { port in
        port.text = face.settings
        if clips { port.clipRegion = port.clipRegion.intersection(Graphite2D.Region(rect: rect)) }
        for place in places {
            port.pen.location = GraphiteCore.Point(v: Int16(clamping: place.v), h: Int16(clamping: place.h))
            port.drawText(place.line.unicodeScalars, fonts: fontRegistry(family: face.family))
        }
    }
    if current.pointee.window != nil { carbon_port_flush(current) }
    return 0
}

/// Draws a line in a context through ATSUI, its baseline at a point, in the
/// context's fill color.
private func draw(_ line: String, at point: HIPoint, _ face: Typeface, _ context: ThemeContext) -> Int32 {
    var font: UInt32 = 0
    if ATSUFONDtoFontID(face.family, face.style, &font) != 0, ATSUFONDtoFontID(face.family, 0, &font) != 0 { font = atsuDefaultFont() }
    var size = Int32(face.size) << 16
    var style: UnsafeMutableRawPointer?
    var result = ATSUCreateStyle(&style)
    guard result == 0 else { return result }
    defer { _ = ATSUDisposeStyle(style) }
    result = withUnsafePointer(to: &font) { font in
        withUnsafePointer(to: &size) { size in
            ATSUSetAttributes(style, 2, [ATSUStyle.Tag.font, ATSUStyle.Tag.size], [4, 4], [UnsafeRawPointer(font), UnsafeRawPointer(size)])
        }
    }
    guard result == 0 else { return result }
    let units = Array(line.utf16), count = UInt(units.count)
    return units.withUnsafeBufferPointer { characters in
        var layout: UnsafeMutableRawPointer?
        var result = ATSUCreateTextLayoutWithTextPtr(characters.baseAddress, 0, count, count, 1, [count], [style], &layout)
        guard result == 0 else { return result }
        defer { _ = ATSUDisposeTextLayout(layout) }
        var target: UnsafeMutableRawPointer? = context.context
        result = withUnsafePointer(to: &target) {
            ATSUSetLayoutControls(layout, 1, [ATSULayoutControl.cgContext], [UInt(MemoryLayout<UnsafeRawPointer>.size)], [UnsafeRawPointer($0)])
        }
        guard result == 0, let layout else { return result }
        layout.assumingMemoryBound(to: atsu_layout.self).pointee.context_color = true
        // Letters stand up from the baseline: where the context goes down
        // they are turned over.
        guard let save = CoreGraphicsCalls.save, let restore = CoreGraphicsCalls.restore, let translate = CoreGraphicsCalls.translate,
              let scale = CoreGraphicsCalls.scale else { return -4 }
        save(context.context)
        translate(context.context, point.x, context.vertical(point.y))
        if !context.isInverted { scale(context.context, 1, -1) }
        result = carbon_atsu_draw_text(layout, 0, UInt32(count), 0, 0)
        restore(context.context)
        return result
    }
}

// MARK: - The Appearance Manager's

/// OSStatus GetThemeFont(ThemeFontID, ScriptCode, Str255, SInt16 *, Style *).
@c(_GetThemeFont)
public func GetThemeFont(_ id: UInt16, _ script: Int16, _ name: UnsafeMutablePointer<UInt8>?, _ size: UnsafeMutablePointer<Int16>?,
                         _ style: UnsafeMutablePointer<UInt8>?) -> Int32 {
    guard let font = ThemeFont(id: id) else { return paramErr }
    if let name { store(PascalString(bytes: ThemeFont.family.utf8), at: name) }
    size?.pointee = font.size
    style?.pointee = font.style
    return 0
}

/// OSStatus UseThemeFont(ThemeFontID, ScriptCode): the current port's font.
@c(_UseThemeFont)
public func UseThemeFont(_ id: UInt16, _ script: Int16) -> Int32 {
    if id == Typeface.currentPort || id == Typeface.specified { return 0 }
    guard let font = ThemeFont(id: id) else { return paramErr }
    guard let port = carbon_current_port() else { return 0 }
    port.pointee.textFont = Typeface.themeFamily
    port.pointee.textSize = font.size
    port.pointee.textFace = Int16(font.style)
    return 0
}

/// OSStatus DrawThemeTextBox(CFStringRef, ThemeFontID, ThemeDrawState,
/// Boolean wrapToWidth, const Rect *, SInt16 just, CGContextRef): in the
/// current port, or in a context going down from the top.
@c(_DrawThemeTextBox)
public func DrawThemeTextBox(_ string: UnsafeRawPointer?, _ id: UInt16, _ state: UInt32, _ wraps: UInt8, _ bounds: UnsafePointer<Rect>?,
                             _ just: Int16, _ context: UnsafeMutableRawPointer?) -> Int32 {
    guard let text = characters(of: string), let bounds, let face = Typeface(id: id) else { return paramErr }
    let rect = GraphiteCore.Rect(bounds.pointee)
    let justification: Justification = switch just { case 1: .center; case -1: .trailing; default: .leading }
    let lines = SetText(text, width: wraps != 0 ? Double(rect.right) - Double(rect.left) : nil, in: face)
    return draw(lines, in: rect, top: Int(rect.top), justification, face, context: ThemeContext(context, 0, rect))
}

/// OSStatus TruncateThemeText(CFMutableStringRef, ThemeFontID,
/// ThemeDrawState, SInt16 width, TruncCode, Boolean *).
@c(_TruncateThemeText)
public func TruncateThemeText(_ string: UnsafeMutableRawPointer?, _ id: UInt16, _ state: UInt32, _ width: Int16, _ position: Int16,
                              _ truncated: UnsafeMutablePointer<UInt8>?) -> Int32 {
    guard let text = characters(of: string), let face = Typeface(id: id) else { return paramErr }
    let cut = ThemeText.truncate(text, width: Double(width), at: position == 0x4000 ? .middle : .end, measure: face.measure())
    if let cut {
        guard let made = makeCFString(cut) else { return MacError.memoryFull.status }
        StringCalls.replace?(string, made)
        StringCalls.release?(made)
    }
    truncated?.pointee = cut == nil ? 0 : 1
    return 0
}

/// OSStatus GetThemeTextDimensions(CFStringRef, ThemeFontID, ThemeDrawState,
/// Boolean wrapToWidth, Point *, SInt16 *): wrapped, the width stays the one
/// given.
@c(_GetThemeTextDimensions)
public func GetThemeTextDimensions(_ string: UnsafeRawPointer?, _ id: UInt16, _ state: UInt32, _ wraps: UInt8, _ bounds: UnsafeMutablePointer<Point>?,
                                   _ baseline: UnsafeMutablePointer<Int16>?) -> Int32 {
    guard let text = characters(of: string), let bounds, let face = Typeface(id: id) else { return paramErr }
    let lines = SetText(text, width: wraps != 0 ? Double(bounds.pointee.h) : nil, in: face)
    let height = lines.lines.count * face.lineHeight
    bounds.pointee.v = Int16(clamping: height)
    if wraps == 0 { bounds.pointee.h = Int16(clamping: Int(lines.width.rounded(.up))) }
    baseline?.pointee = height == 0 ? 0 : Int16(clamping: face.ascent - height)
    return 0
}

/// OSStatus GetThemeTextShadowOutset(ThemeFontID, ThemeDrawState, Rect *):
/// Aqua's text has no shadow.
@c(_GetThemeTextShadowOutset)
public func GetThemeTextShadowOutset(_ id: UInt16, _ state: UInt32, _ outset: UnsafeMutablePointer<Rect>?) -> Int32 {
    guard let outset else { return paramErr }
    outset.pointee = Rect(top: 0, left: 0, bottom: 0, right: 0)
    return 0
}

// MARK: - HITheme's

/// The text in an HIThemeTextInfo's way, which is told whether it was cut.
private func set(_ text: String, width: Double?, _ info: UnsafeMutablePointer<HIThemeTextInfo>, _ face: Typeface) -> SetText {
    let position: ThemeText.TruncationPosition? = switch info.pointee.truncationPosition { case 0: nil; case 1: .middle; default: .end }
    let lines = SetText(text, width: width, maximumLines: Int(info.pointee.truncationMaxLines), truncating: position, in: face)
    if position != nil { info.pointee.truncationHappened = lines.isTruncated ? 1 : 0 }
    return lines
}

private func face(of info: UnsafeMutablePointer<HIThemeTextInfo>) -> Typeface? {
    // The font is past version 0's fields, so it is read only where it is.
    let font = info.pointee.version >= 1 ? info.pointee.font : nil
    return Typeface(id: info.pointee.fontID, specified: font)
}

/// OSStatus HIThemeGetTextDimensions(CFTypeRef, CGFloat width,
/// HIThemeTextInfo *, CGFloat *, CGFloat *, CGFloat *): a width of 0 doesn't
/// wrap.
@DarwinC("_HIThemeGetTextDimensions")
public func HIThemeGetTextDimensions(_ string: UnsafeRawPointer?, _ width: CGFloat, _ info: UnsafeMutablePointer<HIThemeTextInfo>?,
                                     _ outWidth: UnsafeMutablePointer<CGFloat>?, _ outHeight: UnsafeMutablePointer<CGFloat>?,
                                     _ outBaseline: UnsafeMutablePointer<CGFloat>?) -> Int32 {
    guard let text = characters(ofEither: string), let info, let face = face(of: info) else { return paramErr }
    let lines = set(text, width: width > 0 ? Double(width) : nil, info, face)
    outWidth?.pointee = CGFloat(lines.width.rounded(.up))
    outHeight?.pointee = CGFloat(lines.lines.count * face.lineHeight)
    outBaseline?.pointee = lines.lines.isEmpty ? 0 : CGFloat(face.ascent)
    return 0
}

/// OSStatus HIThemeDrawTextBox(CFTypeRef, const HIRect *, HIThemeTextInfo *,
/// CGContextRef, HIThemeOrientation): in the context's fill color.
@c(_HIThemeDrawTextBox)
public func HIThemeDrawTextBox(_ string: UnsafeRawPointer?, _ bounds: UnsafePointer<HIRect>?, _ info: UnsafeMutablePointer<HIThemeTextInfo>?,
                               _ context: UnsafeMutableRawPointer?, _ orientation: UInt32) -> Int32 {
    guard let text = characters(ofEither: string), let bounds, let info, let face = face(of: info) else { return paramErr }
    let rect = GraphiteCore.Rect(bounds.pointee)
    guard let surface = ThemeContext(context, orientation, rect) else { return paramErr }
    let lines = set(text, width: Double(rect.right) - Double(rect.left), info, face)
    let justification: Justification = switch info.pointee.horizontalFlushness { case 1: .center; case 2: .trailing; default: .leading }
    let room = Int(rect.bottom) - Int(rect.top) - lines.lines.count * face.lineHeight
    let inset = switch info.pointee.verticalFlushness { case 1: room / 2; case 2: room; default: 0 }
    let dontClip: UInt32 = 1 << 18
    return draw(lines, in: rect, top: Int(rect.top) + inset, justification, face, context: surface, clips: info.pointee.options & dontClip == 0)
}

/// CTFontUIFontType HIThemeGetUIFontType(ThemeFontID).
@c(_HIThemeGetUIFontType)
public func HIThemeGetUIFontType(_ id: UInt16) -> UInt32 { ThemeFont(id: id)?.uiFontType ?? ThemeFont.noUIFontType }

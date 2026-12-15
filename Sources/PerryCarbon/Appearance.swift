import CPerryCarbon
import Graphite2D
import GraphiteAppearance
import GraphiteCore
import Synchronization

// The Appearance Manager's settings, colors and drawing state, over
// GraphiteAppearance, which has Aqua's as Mac OS X 10.5.8 gives them
// (Graphite's ReferenceTests/Carbon). Its pieces are in
// AppearanceDrawing.swift, its text in AppearanceText.swift and HITheme's
// calls in HITheme.swift.

private let paramErr: Int32 = -50

private func put<Value>(_ value: Value, _ pointer: UnsafeMutablePointer<Value>?) -> Int32 {
    guard let pointer else { return paramErr }
    pointer.pointee = value
    return 0
}

// MARK: - Procedures

// A universal procedure pointer is the procedure itself.

typealias ThemeTabTitleDrawProc = @convention(c) (UnsafePointer<Rect>?, UInt16, UInt16, Int16, UInt8, UInt) -> Void
typealias ThemeEraseProc = @convention(c) (UnsafePointer<Rect>?, UInt, Int16, UInt8) -> Void
typealias ThemeButtonDrawProc = @convention(c) (UnsafePointer<Rect>?, UInt16, UnsafePointer<ThemeButtonDrawInfo>?, UInt, Int16, UInt8) -> Void
/// A window's title's, a menu title's and a menu item's, which are alike.
typealias ThemeTitleDrawProc = @convention(c) (UnsafePointer<Rect>?, Int16, UInt8, UInt) -> Void
private typealias ThemeIteratorProc = @convention(c) (UnsafePointer<UInt8>?, Int16, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> UInt8

@c(_NewThemeTabTitleDrawUPP) public func NewThemeTabTitleDrawUPP(_ procedure: UnsafeRawPointer?) -> UnsafeRawPointer? { procedure }
@c(_NewThemeEraseUPP) public func NewThemeEraseUPP(_ procedure: UnsafeRawPointer?) -> UnsafeRawPointer? { procedure }
@c(_NewThemeButtonDrawUPP) public func NewThemeButtonDrawUPP(_ procedure: UnsafeRawPointer?) -> UnsafeRawPointer? { procedure }
@c(_NewWindowTitleDrawingUPP) public func NewWindowTitleDrawingUPP(_ procedure: UnsafeRawPointer?) -> UnsafeRawPointer? { procedure }
@c(_NewThemeIteratorUPP) public func NewThemeIteratorUPP(_ procedure: UnsafeRawPointer?) -> UnsafeRawPointer? { procedure }
@c(_NewMenuTitleDrawingUPP) public func NewMenuTitleDrawingUPP(_ procedure: UnsafeRawPointer?) -> UnsafeRawPointer? { procedure }
@c(_NewMenuItemDrawingUPP) public func NewMenuItemDrawingUPP(_ procedure: UnsafeRawPointer?) -> UnsafeRawPointer? { procedure }
@c(_DisposeThemeTabTitleDrawUPP) public func DisposeThemeTabTitleDrawUPP(_ upp: UnsafeRawPointer?) {}
@c(_DisposeThemeEraseUPP) public func DisposeThemeEraseUPP(_ upp: UnsafeRawPointer?) {}
@c(_DisposeThemeButtonDrawUPP) public func DisposeThemeButtonDrawUPP(_ upp: UnsafeRawPointer?) {}
@c(_DisposeWindowTitleDrawingUPP) public func DisposeWindowTitleDrawingUPP(_ upp: UnsafeRawPointer?) {}
@c(_DisposeThemeIteratorUPP) public func DisposeThemeIteratorUPP(_ upp: UnsafeRawPointer?) {}
@c(_DisposeMenuTitleDrawingUPP) public func DisposeMenuTitleDrawingUPP(_ upp: UnsafeRawPointer?) {}
@c(_DisposeMenuItemDrawingUPP) public func DisposeMenuItemDrawingUPP(_ upp: UnsafeRawPointer?) {}

@c(_InvokeThemeTabTitleDrawUPP)
public func InvokeThemeTabTitleDrawUPP(_ bounds: UnsafePointer<Rect>?, _ style: UInt16, _ direction: UInt16, _ depth: Int16, _ isColor: UInt8,
                                       _ data: UInt, _ upp: UnsafeRawPointer?) {
    if let upp { unsafeBitCast(upp, to: ThemeTabTitleDrawProc.self)(bounds, style, direction, depth, isColor, data) }
}

@c(_InvokeThemeEraseUPP)
public func InvokeThemeEraseUPP(_ bounds: UnsafePointer<Rect>?, _ data: UInt, _ depth: Int16, _ isColor: UInt8, _ upp: UnsafeRawPointer?) {
    if let upp { unsafeBitCast(upp, to: ThemeEraseProc.self)(bounds, data, depth, isColor) }
}

@c(_InvokeThemeButtonDrawUPP)
public func InvokeThemeButtonDrawUPP(_ bounds: UnsafePointer<Rect>?, _ kind: UInt16, _ info: UnsafePointer<ThemeButtonDrawInfo>?, _ data: UInt,
                                     _ depth: Int16, _ isColor: UInt8, _ upp: UnsafeRawPointer?) {
    if let upp { unsafeBitCast(upp, to: ThemeButtonDrawProc.self)(bounds, kind, info, data, depth, isColor) }
}

@c(_InvokeWindowTitleDrawingUPP)
public func InvokeWindowTitleDrawingUPP(_ bounds: UnsafePointer<Rect>?, _ depth: Int16, _ isColor: UInt8, _ data: UInt, _ upp: UnsafeRawPointer?) {
    if let upp { unsafeBitCast(upp, to: ThemeTitleDrawProc.self)(bounds, depth, isColor, data) }
}

@c(_InvokeMenuTitleDrawingUPP)
public func InvokeMenuTitleDrawingUPP(_ bounds: UnsafePointer<Rect>?, _ depth: Int16, _ isColor: UInt8, _ data: UInt, _ upp: UnsafeRawPointer?) {
    if let upp { unsafeBitCast(upp, to: ThemeTitleDrawProc.self)(bounds, depth, isColor, data) }
}

@c(_InvokeMenuItemDrawingUPP)
public func InvokeMenuItemDrawingUPP(_ bounds: UnsafePointer<Rect>?, _ depth: Int16, _ isColor: UInt8, _ data: UInt, _ upp: UnsafeRawPointer?) {
    if let upp { unsafeBitCast(upp, to: ThemeTitleDrawProc.self)(bounds, depth, isColor, data) }
}

@c(_InvokeThemeIteratorUPP)
public func InvokeThemeIteratorUPP(_ file: UnsafePointer<UInt8>?, _ id: Int16, _ settings: UnsafeMutableRawPointer?,
                                   _ data: UnsafeMutableRawPointer?, _ upp: UnsafeRawPointer?) -> UInt8 {
    upp.map { unsafeBitCast($0, to: ThemeIteratorProc.self)(file, id, settings, data) } ?? 0
}

// MARK: - Clients and themes

// Every process is a client, whether or not it says so.

@c(_RegisterAppearanceClient) public func RegisterAppearanceClient() -> Int32 { 0 }
@c(_UnregisterAppearanceClient) public func UnregisterAppearanceClient() -> Int32 { 0 }
@c(_IsAppearanceClient) public func IsAppearanceClient(_ process: UnsafeRawPointer?) -> UInt8 { process == nil ? 0 : 1 }

/// No kind of file is the Appearance Manager's on Mac OS X.
@c(_IsValidAppearanceFileType) public func IsValidAppearanceFileType(_ type: UInt32) -> UInt8 { 0 }

private func tag(_ name: StaticString) -> UInt32 {
    name.withUTF8Buffer { $0.reduce(0) { $0 << 8 | UInt32($1) } }
}

/// OSStatus GetTheme(Collection): the settings of the theme there is, the
/// tags and sizes 10.5.8 gives.
@c(_GetTheme)
public func GetTheme(_ collection: UnsafeMutableRawPointer?) -> Int32 {
    guard collection != nil else { return paramErr }
    func add(_ name: StaticString, _ bytes: some Collection<UInt8>) -> Int32 {
        Int32(Array(bytes).withUnsafeBytes { carbon_collection_add(collection, tag(name), 0, Int32($0.count), $0.baseAddress) })
    }
    func bytes<Value>(_ value: Value) -> [UInt8] { withUnsafeBytes(of: value) { Array($0) } }
    func color(_ brush: Int) -> [UInt8] { bytes(CPerryCarbon.RGBColor((try? Theme.brushColor(brush)) ?? .black)) }
    let results = [
        add("coll", [1]), add("hcol", color(-3)), add("name", PascalString(bytes: "Aqua".utf8).lengthPrefixed), add("sbar", bytes(Theme.scrollBarArrowStyle)),
        add("sbth", bytes(Theme.scrollBarThumbStyle)), add("tint", color(-5)), add("varn", PascalString(bytes: "Blue".utf8).lengthPrefixed),
    ]
    return results.first { $0 != 0 } ?? 0
}

/// OSStatus SetTheme(Collection): there is one theme, and it stays.
@c(_SetTheme) public func SetTheme(_ collection: UnsafeMutableRawPointer?) -> Int32 { collection == nil ? paramErr : 0 }

/// OSStatus IterateThemes(ThemeIteratorUPP, void *): no theme files.
@c(_IterateThemes) public func IterateThemes(_ upp: UnsafeRawPointer?, _ data: UnsafeMutableRawPointer?) -> Int32 { upp == nil ? paramErr : 0 }

/// OSStatus CopyThemeIdentifier(CFStringRef *).
@c(_CopyThemeIdentifier)
public func CopyThemeIdentifier(_ identifier: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    put(makeCFString(Theme.identifier), identifier)
}

// MARK: - Settings

@c(_GetThemeMetric)
public func GetThemeMetric(_ metric: UInt32, _ value: UnsafeMutablePointer<Int32>?) -> Int32 {
    guard let value else { return paramErr }
    do throws(MacError) {
        value.pointee = try Theme.metric(Int(metric))
        return 0
    } catch {
        value.pointee = 0
        return error.status
    }
}

@c(_GetThemeScrollBarThumbStyle) public func GetThemeScrollBarThumbStyle(_ style: UnsafeMutablePointer<UInt16>?) -> Int32 { put(Theme.scrollBarThumbStyle, style) }
@c(_GetThemeScrollBarArrowStyle) public func GetThemeScrollBarArrowStyle(_ style: UnsafeMutablePointer<UInt16>?) -> Int32 { put(Theme.scrollBarArrowStyle, style) }
@c(_GetThemeCheckBoxStyle) public func GetThemeCheckBoxStyle(_ style: UnsafeMutablePointer<UInt16>?) -> Int32 { put(Theme.checkBoxStyle, style) }
@c(_GetThemeMenuBarHeight) public func GetThemeMenuBarHeight(_ height: UnsafeMutablePointer<Int16>?) -> Int32 { put(Theme.menuBarHeight, height) }
@c(_GetThemeMenuSeparatorHeight) public func GetThemeMenuSeparatorHeight(_ height: UnsafeMutablePointer<Int16>?) -> Int32 { put(Theme.menuSeparatorHeight, height) }
@c(_GetThemeMenuTitleExtra) public func GetThemeMenuTitleExtra(_ width: UnsafeMutablePointer<Int16>?, _ isSquished: UInt8) -> Int32 {
    put(Theme.menuTitleExtra(isSquished: isSquished != 0), width)
}

@c(_GetThemeMenuItemExtra)
public func GetThemeMenuItemExtra(_ type: UInt16, _ height: UnsafeMutablePointer<Int16>?, _ width: UnsafeMutablePointer<Int16>?) -> Int32 {
    guard let height, let width else { return paramErr }
    return status { () throws(MacError) in (height.pointee, width.pointee) = try Theme.menuItemExtra(type) }
}

@c(_IsThemeInColor) public func IsThemeInColor(_ depth: Int16, _ isColor: UInt8) -> UInt8 { 1 }

/// OSStatus GetThemeAccentColors(CTabHandle *): Aqua has none.
@c(_GetThemeAccentColors)
public func GetThemeAccentColors(_ colors: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    colors == nil ? paramErr : MacError.themeHasNoAccents.status
}

// MARK: - Colors

@c(_GetThemeBrushAsColor)
public func GetThemeBrushAsColor(_ brush: Int16, _ depth: Int16, _ isColor: UInt8, _ color: UnsafeMutablePointer<CPerryCarbon.RGBColor>?) -> Int32 {
    guard let color else { return paramErr }
    return status { () throws(MacError) in color.pointee = CPerryCarbon.RGBColor(try Theme.brushColor(Int(brush))) }
}

@c(_GetThemeTextColor)
public func GetThemeTextColor(_ text: Int16, _ depth: Int16, _ isColor: UInt8, _ color: UnsafeMutablePointer<CPerryCarbon.RGBColor>?) -> Int32 {
    guard let color else { return paramErr }
    return status { () throws(MacError) in color.pointee = CPerryCarbon.RGBColor(try Theme.textColor(Int(text))) }
}

/// Whether a brush is the window background's, which on the Mac is a
/// pattern, so that the port's color stays as it was.
private func isWindowBrush(_ brush: Int16) -> Bool { brush == -6 || (1 ... 8).contains(brush) || (48 ... 52).contains(brush) }

/// The window's gray, as a pixel pattern, to be disposed of.
private func windowPattern(_ brush: Int16) -> PixPatHandle? {
    guard let color = try? Theme.brushCGColor(Int(brush)), let pattern = NewPixPat() else { return nil }
    func component(_ value: Double) -> UInt16 { UInt16((value * 65535).rounded()) }
    var rgb = CPerryCarbon.RGBColor(red: component(color.red), green: component(color.green), blue: component(color.blue))
    MakeRGBPat(pattern, &rgb)
    return pattern
}

/// OSStatus SetThemePen(ThemeBrush, SInt16 depth, Boolean).
@c(_SetThemePen)
public func SetThemePen(_ brush: Int16, _ depth: Int16, _ isColor: UInt8) -> Int32 {
    status { () throws(MacError) in
        let color = try Theme.brushColor(Int(brush))
        guard let port = carbon_current_port() else { return }
        if isWindowBrush(brush) {
            let pattern = windowPattern(brush)
            PenPixPat(pattern)
            DisposePixPat(pattern)
        } else {
            clearPixPat(\.penPixPat)
            _ = withUnsafeMutableBytes(of: &port.pointee.penPattern) { $0.initializeMemory(as: UInt8.self, repeating: 0xFF) }
            port.pointee.foreground = CPerryCarbon.RGBColor(color)
        }
    }
}

/// OSStatus SetThemeBackground(ThemeBrush, SInt16 depth, Boolean).
@c(_SetThemeBackground)
public func SetThemeBackground(_ brush: Int16, _ depth: Int16, _ isColor: UInt8) -> Int32 {
    status { () throws(MacError) in
        let color = try Theme.brushColor(Int(brush))
        guard let port = carbon_current_port() else { return }
        if isWindowBrush(brush) {
            let pattern = windowPattern(brush)
            BackPixPat(pattern)
            DisposePixPat(pattern)
        } else {
            setBackground(CPerryCarbon.RGBColor(color), of: port)
        }
    }
}

/// A plain background color, with no pattern over it.
private func setBackground(_ color: CPerryCarbon.RGBColor, of port: CGrafPtr) {
    clearPixPat(\.backPixPat)
    _ = withUnsafeMutableBytes(of: &port.pointee.backPattern) { $0.initializeMemory(as: UInt8.self, repeating: 0) }
    port.pointee.background = color
}

/// OSStatus SetThemeTextColor(ThemeTextColor, SInt16 depth, Boolean).
@c(_SetThemeTextColor)
public func SetThemeTextColor(_ text: Int16, _ depth: Int16, _ isColor: UInt8) -> Int32 {
    status { () throws(MacError) in
        let color = try Theme.textColor(Int(text))
        carbon_current_port()?.pointee.foreground = CPerryCarbon.RGBColor(color)
    }
}

/// The brush a ThemeBackgroundKind's piece is faced with; nil for no kind.
func themeBackgroundBrush(_ kind: UInt32, isActive: Bool) -> Int16? {
    switch kind {
    case 1: isActive ? 1 : 2        // a tab's pane
    case 2, 3, 4: isActive ? 29 : 30 // a placard, a window's header, a list's
    case 5: 36                      // a secondary group
    default: nil
    }
}

/// OSStatus ApplyThemeBackground(ThemeBackgroundKind, const Rect *,
/// ThemeDrawState, SInt16 depth, Boolean): what erasing on a piece leaves.
@c(_ApplyThemeBackground)
public func ApplyThemeBackground(_ kind: UInt32, _ bounds: UnsafePointer<Rect>?, _ state: UInt32, _ depth: Int16, _ isColor: UInt8) -> Int32 {
    guard bounds != nil, let brush = themeBackgroundBrush(kind, isActive: state == 1) else { return paramErr }
    return SetThemeBackground(brush, depth, isColor)
}

// MARK: - The drawing state

/// What a ThemeDrawingState keeps of a port: its colors, pen, patterns and
/// text.
private final class DrawingState {
    var port: carbon_port
    private let patterns: [PixPatHandle?]

    private static var fields: [WritableKeyPath<carbon_port, PixPatHandle?>] { [\.penPixPat, \.backPixPat] }

    private static func copy(_ pattern: PixPatHandle?) -> PixPatHandle? {
        guard let pattern else { return nil }
        let copy = NewPixPat()
        CopyPixPat(pattern, copy)
        return copy
    }

    init(_ port: CGrafPtr) {
        self.port = port.pointee
        patterns = Self.fields.map { Self.copy(port.pointee[keyPath: $0]) }
    }

    deinit { patterns.forEach { DisposePixPat($0) } }

    func restore(_ current: CGrafPtr) {
        current.pointee.foreground = port.foreground
        current.pointee.background = port.background
        current.pointee.pen = port.pen
        current.pointee.penSize = port.penSize
        current.pointee.penMode = port.penMode
        current.pointee.penPattern = port.penPattern
        current.pointee.backPattern = port.backPattern
        current.pointee.textFont = port.textFont
        current.pointee.textSize = port.textSize
        current.pointee.textFace = port.textFace
        current.pointee.textMode = port.textMode
        for (field, pattern) in zip(Self.fields, patterns) {
            clearPixPat(field)
            current.pointee[keyPath: field] = Self.copy(pattern)
        }
    }
}

/// OSStatus GetThemeDrawingState(ThemeDrawingState *).
@c(_GetThemeDrawingState)
public func GetThemeDrawingState(_ state: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard let port = carbon_current_port() else { return paramErr }
    return state == nil ? paramErr : put(Unmanaged.passRetained(DrawingState(port)).toOpaque(), state)
}

/// OSStatus SetThemeDrawingState(ThemeDrawingState, Boolean disposeNow).
@c(_SetThemeDrawingState)
public func SetThemeDrawingState(_ state: UnsafeMutableRawPointer?, _ disposeNow: UInt8) -> Int32 {
    guard let state, let port = carbon_current_port() else { return paramErr }
    let kept = Unmanaged<DrawingState>.fromOpaque(state)
    kept.takeUnretainedValue().restore(port)
    if disposeNow != 0 { kept.release() }
    return 0
}

@c(_DisposeThemeDrawingState)
public func DisposeThemeDrawingState(_ state: UnsafeMutableRawPointer?) -> Int32 {
    guard let state else { return paramErr }
    Unmanaged<DrawingState>.fromOpaque(state).release()
    return 0
}

/// OSStatus NormalizeThemeDrawingState(void): black on white, with a pen of
/// one pixel; the text stays as it was.
@c(_NormalizeThemeDrawingState)
public func NormalizeThemeDrawingState() -> Int32 {
    guard let port = carbon_current_port() else { return 0 }
    port.pointee.foreground = CPerryCarbon.RGBColor(red: 0, green: 0, blue: 0)
    setBackground(CPerryCarbon.RGBColor(red: 0xFFFF, green: 0xFFFF, blue: 0xFFFF), of: port)
    clearPixPat(\.penPixPat)
    _ = withUnsafeMutableBytes(of: &port.pointee.penPattern) { $0.initializeMemory(as: UInt8.self, repeating: 0xFF) }
    port.pointee.penSize = Point(v: 1, h: 1)
    port.pointee.penMode = 8
    return 0
}

// MARK: - Cursors and sounds

/// NSCursor's for each ThemeCursor; the arrow for the watch and the others
/// the desktop's program shows by itself.
private let cursors = [
    "arrowCursor", "dragCopyCursor", "dragLinkCursor", "contextualMenuCursor", "IBeamCursor", "crosshairCursor", "crosshairCursor",
    "arrowCursor", "closedHandCursor", "openHandCursor", "pointingHandCursor", "arrowCursor", "arrowCursor", "arrowCursor", "arrowCursor",
    "resizeLeftCursor", "resizeRightCursor", "resizeLeftRightCursor", "operationNotAllowedCursor", "resizeUpCursor", "resizeDownCursor",
    "resizeUpDownCursor", "disappearingItemCursor",
]

@c(_SetThemeCursor)
public func SetThemeCursor(_ cursor: UInt32) -> Int32 {
    guard let index = Int(exactly: cursor), Theme.hasCursor(index), index < cursors.count else { return MacError.themeBadCursorIndex.status }
    cursors[index].withCString { carbon_cursor_named($0) }
    return 0
}

/// OSStatus SetAnimatedThemeCursor(ThemeCursor, UInt32 step).
@c(_SetAnimatedThemeCursor)
public func SetAnimatedThemeCursor(_ cursor: UInt32, _ step: UInt32) -> Int32 {
    guard let index = Int(exactly: cursor), Theme.isAnimatedCursor(index) else { return MacError.themeBadCursorIndex.status }
    return SetThemeCursor(cursor)
}

// Aqua has no sounds of its own.

@c(_PlayThemeSound) public func PlayThemeSound(_ kind: UInt32) -> Int32 { 0 }
@c(_BeginThemeDragSound) public func BeginThemeDragSound(_ kind: UInt32) -> Int32 { 0 }
@c(_EndThemeDragSound) public func EndThemeDragSound() -> Int32 { 0 }

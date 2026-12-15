import CPerryCarbon
import Graphite2D
import GraphiteAppearance
import GraphiteCore

// The Appearance Manager's pieces, over GraphiteAppearance: where a button, a
// tab, a menu, a track or a window has its parts, and drawing them in the
// current port, calling the program's own procedures to erase behind them and
// to draw their labels.

private let paramErr: Int32 = -50

private func put<Value>(_ value: Value, _ pointer: UnsafeMutablePointer<Value>?) -> Int32 {
    guard let pointer else { return paramErr }
    pointer.pointee = value
    return 0
}

private func put(_ rect: GraphiteCore.Rect, _ pointer: UnsafeMutablePointer<Rect>?) -> Int32 { put(Rect(rect), pointer) }

/// Calls a program's erase procedure for what a piece is about to cover.
private func erase(_ rect: GraphiteCore.Rect, _ procedure: UnsafeRawPointer?, _ data: UInt) {
    guard let procedure else { return }
    withUnsafePointer(to: Rect(rect)) { InvokeThemeEraseUPP($0, data, themeDepth(), 1, procedure) }
}

/// Runs a program's procedure that draws a label, in the label's color.
private func label(_ color: Int16, _ body: () -> Void) {
    let saved = carbon_current_port()?.pointee.foreground
    _ = SetThemeTextColor(color, themeDepth(), 1)
    body()
    if let saved { carbon_current_port()?.pointee.foreground = saved }
}

private func label(_ rect: GraphiteCore.Rect, _ color: Int16, _ procedure: UnsafeRawPointer?, _ data: UInt) {
    guard let procedure else { return }
    label(color) { withUnsafePointer(to: Rect(rect)) { unsafeBitCast(procedure, to: ThemeTitleDrawProc.self)($0, themeDepth(), 1, data) } }
}

private let black: Int16 = -1, white: Int16 = -2, gray: Int16 = 2

private func draw(_ piece: ThemePiece, _ rect: UnsafePointer<Rect>?, _ state: UInt32 = 1) -> Int32 {
    guard let rect else { return paramErr }
    return drawTheme(ThemeDrawing.piece(piece, in: GraphiteCore.Rect(rect.pointee), state: themeState(state)))
}

// MARK: - Plain pieces

@c(_DrawThemeWindowHeader) public func DrawThemeWindowHeader(_ rect: UnsafePointer<Rect>?, _ state: UInt32) -> Int32 { draw(.windowHeader, rect, state) }
@c(_DrawThemeWindowListViewHeader) public func DrawThemeWindowListViewHeader(_ rect: UnsafePointer<Rect>?, _ state: UInt32) -> Int32 { draw(.windowListViewHeader, rect, state) }
@c(_DrawThemePlacard) public func DrawThemePlacard(_ rect: UnsafePointer<Rect>?, _ state: UInt32) -> Int32 { draw(.placard, rect, state) }
@c(_DrawThemeEditTextFrame) public func DrawThemeEditTextFrame(_ rect: UnsafePointer<Rect>?, _ state: UInt32) -> Int32 { draw(.editTextFrame, rect, state) }
@c(_DrawThemeListBoxFrame) public func DrawThemeListBoxFrame(_ rect: UnsafePointer<Rect>?, _ state: UInt32) -> Int32 { draw(.listBoxFrame, rect, state) }
@c(_DrawThemePrimaryGroup) public func DrawThemePrimaryGroup(_ rect: UnsafePointer<Rect>?, _ state: UInt32) -> Int32 { draw(.primaryGroup, rect, state) }
@c(_DrawThemeSecondaryGroup) public func DrawThemeSecondaryGroup(_ rect: UnsafePointer<Rect>?, _ state: UInt32) -> Int32 { draw(.secondaryGroup, rect, state) }
@c(_DrawThemeSeparator) public func DrawThemeSeparator(_ rect: UnsafePointer<Rect>?, _ state: UInt32) -> Int32 { draw(.separator, rect, state) }
@c(_DrawThemeModelessDialogFrame) public func DrawThemeModelessDialogFrame(_ rect: UnsafePointer<Rect>?, _ state: UInt32) -> Int32 { draw(.modelessDialogFrame, rect, state) }
@c(_DrawThemeTabPane) public func DrawThemeTabPane(_ rect: UnsafePointer<Rect>?, _ state: UInt32) -> Int32 { draw(.tabPane, rect, state) }
@c(_DrawThemeTickMark) public func DrawThemeTickMark(_ rect: UnsafePointer<Rect>?, _ state: UInt32) -> Int32 { draw(.tickMark, rect, state) }

@c(_DrawThemeGenericWell)
public func DrawThemeGenericWell(_ rect: UnsafePointer<Rect>?, _ state: UInt32, _ fills: UInt8) -> Int32 { draw(.genericWell(filled: fills != 0), rect, state) }

/// Without the focus there is nothing to draw: the program erases the ring.
@c(_DrawThemeFocusRect)
public func DrawThemeFocusRect(_ rect: UnsafePointer<Rect>?, _ hasFocus: UInt8) -> Int32 {
    hasFocus != 0 || rect == nil ? draw(.focusRect, rect) : 0
}

@c(_DrawThemeFocusRegion)
public func DrawThemeFocusRegion(_ region: RgnHandle?, _ hasFocus: UInt8) -> Int32 {
    guard let region else { return paramErr }
    return hasFocus != 0 ? drawTheme(ThemeDrawing.focusRegion(Regions.load(region))) : 0
}

/// OSStatus DrawThemeChasingArrows(const Rect *, UInt32 index,
/// ThemeDrawState, ThemeEraseUPP, URefCon).
@c(_DrawThemeChasingArrows)
public func DrawThemeChasingArrows(_ rect: UnsafePointer<Rect>?, _ index: UInt32, _ state: UInt32, _ eraser: UnsafeRawPointer?, _ data: UInt) -> Int32 {
    guard let rect else { return paramErr }
    let bounds = GraphiteCore.Rect(rect.pointee)
    erase(bounds, eraser, data)
    return drawTheme(ThemeDrawing.chasingArrows(in: bounds, index: index, state: themeState(state)))
}

/// OSStatus DrawThemePopupArrow(const Rect *, ThemeArrowOrientation,
/// ThemePopupArrowSize, ThemeDrawState, ThemeEraseUPP, URefCon).
@c(_DrawThemePopupArrow)
public func DrawThemePopupArrow(_ rect: UnsafePointer<Rect>?, _ orientation: UInt16, _ size: UInt16, _ state: UInt32, _ eraser: UnsafeRawPointer?,
                                _ data: UInt) -> Int32 {
    guard let rect else { return paramErr }
    let bounds = GraphiteCore.Rect(rect.pointee)
    erase(bounds, eraser, data)
    return drawTheme(ThemeDrawing.popupArrow(in: bounds, orientation: orientation, size: size, state: themeState(state)))
}

// MARK: - Buttons

private func button(_ bounds: UnsafePointer<Rect>?, _ kind: UInt16, _ info: UnsafePointer<ThemeButtonDrawInfo>?) -> ThemeButton? {
    guard let bounds, let kind = ThemeButtonKind(rawValue: kind) else { return nil }
    return ThemeButton(kind: kind, bounds: GraphiteCore.Rect(bounds.pointee), adornment: ThemeButtonAdornment(rawValue: info?.pointee.adornment ?? 0))
}

/// OSStatus DrawThemeButton(const Rect *, ThemeButtonKind, const
/// ThemeButtonDrawInfo * new, * previous, ThemeEraseUPP, ThemeButtonDrawUPP,
/// URefCon).
@c(_DrawThemeButton)
public func DrawThemeButton(_ bounds: UnsafePointer<Rect>?, _ kind: UInt16, _ info: UnsafePointer<ThemeButtonDrawInfo>?,
                            _ previous: UnsafePointer<ThemeButtonDrawInfo>?, _ eraser: UnsafeRawPointer?, _ labeler: UnsafeRawPointer?,
                            _ data: UInt) -> Int32 {
    guard let info, let button = button(bounds, kind, info) else { return paramErr }
    erase(button.backgroundBounds, eraser, data)
    let state = themeState(info.pointee.state)
    let result = drawTheme(ThemeDrawing.button(button, state: state, isOn: info.pointee.value != 0))
    if let labeler {
        let isActive = state != .inactive && state != .unavailable && state != .unavailableInactive
        label(isActive ? black : gray) {
            withUnsafePointer(to: Rect(button.contentBounds)) { InvokeThemeButtonDrawUPP($0, kind, info, data, themeDepth(), 1, labeler) }
        }
    }
    return result
}

@c(_GetThemeButtonRegion)
public func GetThemeButtonRegion(_ bounds: UnsafePointer<Rect>?, _ kind: UInt16, _ info: UnsafePointer<ThemeButtonDrawInfo>?, _ region: RgnHandle?) -> Int32 {
    guard let button = button(bounds, kind, info), let region else { return paramErr }
    return status { () throws(MacError) in Regions.store(try button.region(), in: region) }
}

@c(_GetThemeButtonContentBounds)
public func GetThemeButtonContentBounds(_ bounds: UnsafePointer<Rect>?, _ kind: UInt16, _ info: UnsafePointer<ThemeButtonDrawInfo>?,
                                        _ content: UnsafeMutablePointer<Rect>?) -> Int32 {
    guard let button = button(bounds, kind, info) else { return paramErr }
    return put(button.contentBounds, content)
}

@c(_GetThemeButtonBackgroundBounds)
public func GetThemeButtonBackgroundBounds(_ bounds: UnsafePointer<Rect>?, _ kind: UInt16, _ info: UnsafePointer<ThemeButtonDrawInfo>?,
                                           _ background: UnsafeMutablePointer<Rect>?) -> Int32 {
    guard let button = button(bounds, kind, info) else { return paramErr }
    return put(button.backgroundBounds, background)
}

// MARK: - Tabs

/// A ThemeTabStyle: whether it is the front tab, and in what state.
func tabStyle(_ style: UInt16) -> (isFront: Bool, state: GraphiteAppearance.ThemeDrawState) {
    switch style {
    case 0: (false, .active)       // not in front
    case 1: (false, .pressed)
    case 2: (false, .inactive)
    case 3: (true, .active)        // in front
    case 4: (true, .inactive)
    case 5: (false, .unavailable)
    default: (true, .unavailable)
    }
}

/// OSStatus DrawThemeTab(const Rect *, ThemeTabStyle, ThemeTabDirection,
/// ThemeTabTitleDrawUPP, URefCon).
@c(_DrawThemeTab)
public func DrawThemeTab(_ rect: UnsafePointer<Rect>?, _ style: UInt16, _ direction: UInt16, _ labeler: UnsafeRawPointer?, _ data: UInt) -> Int32 {
    guard let rect, let side = ThemeTabDirection(rawValue: direction) else { return paramErr }
    let (isFront, state) = tabStyle(style)
    let result = drawTheme(ThemeDrawing.tab(bounds: GraphiteCore.Rect(rect.pointee), direction: side, isFront: isFront, state: state))
    if labeler != nil {
        label(state == .active || state == .pressed ? black : gray) { InvokeThemeTabTitleDrawUPP(rect, style, direction, themeDepth(), 1, data, labeler) }
    }
    return result
}

@c(_GetThemeTabRegion)
public func GetThemeTabRegion(_ rect: UnsafePointer<Rect>?, _ style: UInt16, _ direction: UInt16, _ region: RgnHandle?) -> Int32 {
    guard let rect, let side = ThemeTabDirection(rawValue: direction), let region else { return paramErr }
    Regions.store(ThemeTab.region(bounds: GraphiteCore.Rect(rect.pointee), direction: side), in: region)
    return 0
}

// MARK: - Menus

/// Whether a ThemeMenuState is selected, which has its label in white.
func menuColors(_ state: UInt16) -> (isSelected: Bool, label: Int16) {
    state & 0xFF == 1 ? (true, white) : (false, state & 0xFF == 3 ? gray : black)
}

@c(_DrawThemeMenuBarBackground)
public func DrawThemeMenuBarBackground(_ bounds: UnsafePointer<Rect>?, _ state: UInt16, _ attributes: UInt32) -> Int32 { draw(.menuBarBackground, bounds) }

/// OSStatus DrawThemeMenuTitle(const Rect * bar, const Rect * title,
/// ThemeMenuState, UInt32, MenuTitleDrawingUPP, URefCon).
@c(_DrawThemeMenuTitle)
public func DrawThemeMenuTitle(_ bar: UnsafePointer<Rect>?, _ title: UnsafePointer<Rect>?, _ state: UInt16, _ attributes: UInt32,
                               _ labeler: UnsafeRawPointer?, _ data: UInt) -> Int32 {
    guard bar != nil, let title else { return paramErr }
    return menuItem(GraphiteCore.Rect(title.pointee), state, labeler, data)
}

/// OSStatus DrawThemeMenuItem(const Rect * menu, const Rect * item, SInt16
/// top, SInt16 bottom, ThemeMenuState, ThemeMenuItemType, MenuItemDrawingUPP,
/// URefCon).
@c(_DrawThemeMenuItem)
public func DrawThemeMenuItem(_ menu: UnsafePointer<Rect>?, _ item: UnsafePointer<Rect>?, _ top: Int16, _ bottom: Int16, _ state: UInt16,
                              _ type: UInt16, _ labeler: UnsafeRawPointer?, _ data: UInt) -> Int32 {
    guard menu != nil, let item else { return paramErr }
    return menuItem(GraphiteCore.Rect(item.pointee), state, labeler, data)
}

private func menuItem(_ rect: GraphiteCore.Rect, _ state: UInt16, _ labeler: UnsafeRawPointer?, _ data: UInt) -> Int32 {
    let colors = menuColors(state)
    let result = drawTheme(ThemeDrawing.menuItem(rect, isSelected: colors.isSelected))
    label(rect, colors.label, labeler, data)
    return result
}

@c(_DrawThemeMenuBackground)
public func DrawThemeMenuBackground(_ rect: UnsafePointer<Rect>?, _ type: UInt16) -> Int32 {
    guard let rect else { return paramErr }
    return themeStatus { () throws(MacError) in
        drawTheme([ThemeFill(try ThemeMenu.backgroundRegion(bounds: GraphiteCore.Rect(rect.pointee), type: type), .white)])
    }
}

@c(_DrawThemeMenuSeparator) public func DrawThemeMenuSeparator(_ rect: UnsafePointer<Rect>?) -> Int32 { draw(.menuSeparator, rect) }

@c(_GetThemeMenuBackgroundRegion)
public func GetThemeMenuBackgroundRegion(_ rect: UnsafePointer<Rect>?, _ type: UInt16, _ region: RgnHandle?) -> Int32 {
    guard let rect, let region else { return paramErr }
    return status { () throws(MacError) in
        Regions.store(try ThemeMenu.backgroundRegion(bounds: GraphiteCore.Rect(rect.pointee), type: type), in: region)
    }
}

// MARK: - Tracks

/// A track from its structure's fields; nil for a kind there isn't. Which of
/// the union's fields it has goes by its kind.
func themeTrack(kind: UInt16, bounds: GraphiteCore.Rect, minimum: Int32, maximum: Int32, value: Int32, attributes: UInt16, info: ThemeTrackInfo) -> ThemeTrack? {
    guard let kind = ThemeTrackKind(rawValue: kind) else { return nil }
    let isSlider = kind == .slider || kind == .sliderSmall || kind == .sliderMini
    return ThemeTrack(kind: kind, bounds: bounds, minimum: minimum, maximum: maximum, value: value,
                      attributes: ThemeTrackAttributes(rawValue: attributes),
                      viewSize: kind == .scrollBar || kind == .scrollBarSmall ? info.scrollbar.viewsize : 0,
                      thumbDirection: (isSlider ? ThemeThumbDirection(rawValue: info.slider.thumbDir) : nil) ?? .plain)
}

private func track(_ info: UnsafePointer<ThemeTrackDrawInfo>?) -> ThemeTrack? {
    guard let info = info?.pointee else { return nil }
    return themeTrack(kind: info.kind, bounds: GraphiteCore.Rect(info.bounds), minimum: info.min, maximum: info.max, value: info.value,
                      attributes: info.attributes, info: info.trackInfo)
}

/// A ThemeTrackEnableState: active, disabled or with nothing to scroll.
func trackState(_ state: UInt8) -> GraphiteAppearance.ThemeDrawState { state == 0 ? .active : .inactive }

/// OSStatus DrawThemeTrack(const ThemeTrackDrawInfo *, RgnHandle ghost,
/// ThemeEraseUPP, URefCon): the ghost is the thumb where it was.
@c(_DrawThemeTrack)
public func DrawThemeTrack(_ info: UnsafePointer<ThemeTrackDrawInfo>?, _ ghost: RgnHandle?, _ eraser: UnsafeRawPointer?, _ data: UInt) -> Int32 {
    guard let info, let track = track(info) else { return paramErr }
    erase(track.trackBounds, eraser, data)
    var fills = ThemeDrawing.track(track, state: trackState(info.pointee.enableState))
    if let ghost { fills.append(ThemeFill(Regions.load(ghost), (try? Theme.brushColor(28)) ?? .black)) }
    return drawTheme(fills)
}

@c(_DrawThemeTrackTickMarks)
public func DrawThemeTrackTickMarks(_ info: UnsafePointer<ThemeTrackDrawInfo>?, _ count: UInt, _ eraser: UnsafeRawPointer?, _ data: UInt) -> Int32 {
    guard let info, let track = track(info) else { return paramErr }
    return drawTheme(ThemeDrawing.tickMarks(track, count: Int(clamping: count), state: trackState(info.pointee.enableState)))
}

@c(_HitTestThemeTrack)
public func HitTestThemeTrack(_ info: UnsafePointer<ThemeTrackDrawInfo>?, _ at: UInt32, _ part: UnsafeMutablePointer<Int16>?) -> UInt8 {
    let hit = track(info)?.part(at: point(word: at))
    part?.pointee = hit?.rawValue ?? 0
    return hit == nil ? 0 : 1
}

@c(_GetThemeTrackBounds)
public func GetThemeTrackBounds(_ info: UnsafePointer<ThemeTrackDrawInfo>?, _ bounds: UnsafeMutablePointer<Rect>?) -> Int32 {
    guard let track = track(info) else { return paramErr }
    return put(track.trackBounds, bounds)
}

@c(_GetThemeTrackDragRect)
public func GetThemeTrackDragRect(_ info: UnsafePointer<ThemeTrackDrawInfo>?, _ rect: UnsafeMutablePointer<Rect>?) -> Int32 {
    guard let track = track(info) else { return paramErr }
    return put(track.dragRect, rect)
}

@c(_GetThemeTrackThumbRgn)
public func GetThemeTrackThumbRgn(_ info: UnsafePointer<ThemeTrackDrawInfo>?, _ region: RgnHandle?) -> Int32 {
    guard let track = track(info), let region else { return paramErr }
    Regions.store(track.thumbRegion, in: region)
    return 0
}

@c(_GetThemeTrackThumbPositionFromOffset)
public func GetThemeTrackThumbPositionFromOffset(_ info: UnsafePointer<ThemeTrackDrawInfo>?, _ offset: UInt32, _ position: UnsafeMutablePointer<Int32>?) -> Int32 {
    guard let track = track(info) else { return paramErr }
    return put(track.thumbPosition(offsetBy: point(word: offset)), position)
}

@c(_GetThemeTrackThumbPositionFromRegion)
public func GetThemeTrackThumbPositionFromRegion(_ info: UnsafePointer<ThemeTrackDrawInfo>?, _ region: RgnHandle?, _ position: UnsafeMutablePointer<Int32>?) -> Int32 {
    guard let track = track(info), let region else { return paramErr }
    return put(track.thumbPosition(of: Regions.load(region)), position)
}

@c(_GetThemeTrackLiveValue)
public func GetThemeTrackLiveValue(_ info: UnsafePointer<ThemeTrackDrawInfo>?, _ position: Int32, _ value: UnsafeMutablePointer<Int32>?) -> Int32 {
    guard let track = track(info) else { return paramErr }
    return put(track.liveValue(at: position), value)
}

// MARK: - Scroll bars' arrows

/// A bar's arrows, each a box with an arrow in it.
func scrollBarArrows(_ bounds: GraphiteCore.Rect, isHorizontal: Bool, state: GraphiteAppearance.ThemeDrawState) -> [ThemeFill] {
    let width = isHorizontal ? Int(bounds.bottom) - Int(bounds.top) : Int(bounds.right) - Int(bounds.left)
    let track = ThemeTrack(kind: width < 15 ? .scrollBarSmall : .scrollBar, bounds: bounds, attributes: isHorizontal ? [.horizontal] : [])
    return [(ThemeTrackPart.upArrow, isHorizontal ? UInt16(0) : 3), (.downArrow, isHorizontal ? 2 : 1)].flatMap { part, orientation -> [ThemeFill] in
        let box = track.bounds(of: part)
        guard !box.isEmpty else { return [] }
        let middle = GraphiteCore.Rect(top: box.top &+ (box.bottom &- box.top &- 5) / 2, left: box.left &+ (box.right &- box.left &- 5) / 2,
                                       bottom: box.bottom, right: box.right)
        return ThemeDrawing.piece(.placard, in: box, state: state) + ThemeDrawing.popupArrow(in: middle, orientation: orientation, size: 1, state: state)
    }
}

/// OSStatus DrawThemeScrollBarArrows(const Rect *, ThemeTrackEnableState,
/// ThemeTrackPressState, Boolean isHoriz, Rect *).
@c(_DrawThemeScrollBarArrows)
public func DrawThemeScrollBarArrows(_ bounds: UnsafePointer<Rect>?, _ enabled: UInt8, _ pressed: UInt8, _ isHorizontal: UInt8,
                                     _ track: UnsafeMutablePointer<Rect>?) -> Int32 {
    guard let bounds else { return paramErr }
    let rect = GraphiteCore.Rect(bounds.pointee)
    track?.pointee = Rect(ThemeScrollBarArrows.trackRect(bounds: rect))
    return drawTheme(scrollBarArrows(rect, isHorizontal: isHorizontal != 0, state: trackState(enabled)))
}

@c(_GetThemeScrollBarTrackRect)
public func GetThemeScrollBarTrackRect(_ bounds: UnsafePointer<Rect>?, _ enabled: UInt8, _ pressed: UInt8, _ isHorizontal: UInt8,
                                       _ track: UnsafeMutablePointer<Rect>?) -> Int32 {
    guard let bounds else { return paramErr }
    return put(ThemeScrollBarArrows.trackRect(bounds: GraphiteCore.Rect(bounds.pointee)), track)
}

@c(_HitTestThemeScrollBarArrows)
public func HitTestThemeScrollBarArrows(_ bounds: UnsafePointer<Rect>?, _ enabled: UInt8, _ pressed: UInt8, _ isHorizontal: UInt8, _ at: UInt32,
                                        _ track: UnsafeMutablePointer<Rect>?, _ part: UnsafeMutablePointer<Int16>?) -> UInt8 {
    guard let bounds else { return 0 }
    let rect = GraphiteCore.Rect(bounds.pointee)
    track?.pointee = Rect(ThemeScrollBarArrows.trackRect(bounds: rect))
    let hit = ThemeScrollBarArrows.part(at: point(word: at), bounds: rect, isHorizontal: isHorizontal != 0, hasNothingToScroll: enabled == 2)
    part?.pointee = hit?.rawValue ?? 0
    return hit == nil ? 0 : 1
}

// MARK: - Windows

/// A window from a call's parameters; nil for a ThemeWindowType there isn't.
func themeWindow(_ type: UInt16, _ content: GraphiteCore.Rect, _ attributes: UInt32, titleWidth: Int16) -> ThemeWindow? {
    ThemeWindowType(rawValue: type).map {
        ThemeWindow(type: $0, content: content, attributes: ThemeWindowAttributes(rawValue: attributes), titleWidth: titleWidth)
    }
}

private func window(_ type: UInt16, _ content: UnsafePointer<Rect>?, _ metrics: UnsafePointer<ThemeWindowMetrics>?, _ attributes: UInt32) -> ThemeWindow? {
    content.flatMap { themeWindow(type, GraphiteCore.Rect($0.pointee), attributes, titleWidth: metrics?.pointee.titleWidth ?? 0) }
}

/// A title bar's ThemeTitleBarWidget: 0 close, 1 zoom, 2 collapse, 3 close
/// for a changed document.
func titleBarWidget(_ widget: UInt16, of window: ThemeWindow, state: GraphiteAppearance.ThemeDrawState) throws(MacError) -> [ThemeFill] {
    let code: ThemeWindowRegion = switch widget {
    case 0, 3: .closeBox
    case 1: .zoomBox
    case 2: .collapseBox
    default: throw .parameter
    }
    let region = try window.region(code)
    return try ThemeDrawing.window(window, state: state).map { ThemeFill($0.region.intersection(region), $0.color) }
}

/// OSStatus GetThemeWindowRegion(ThemeWindowType, const Rect *,
/// ThemeDrawState, const ThemeWindowMetrics *, ThemeWindowAttributes,
/// AppearanceRegionCode, RgnHandle).
@c(_GetThemeWindowRegion)
public func GetThemeWindowRegion(_ type: UInt16, _ content: UnsafePointer<Rect>?, _ state: UInt32, _ metrics: UnsafePointer<ThemeWindowMetrics>?,
                                 _ attributes: UInt32, _ code: UInt16, _ region: RgnHandle?) -> Int32 {
    guard let window = window(type, content, metrics, attributes), let code = ThemeWindowRegion(rawValue: code), let region else { return paramErr }
    return status { () throws(MacError) in Regions.store(try window.region(code), in: region) }
}

/// OSStatus DrawThemeWindowFrame(ThemeWindowType, const Rect *,
/// ThemeDrawState, const ThemeWindowMetrics *, ThemeWindowAttributes,
/// WindowTitleDrawingUPP, URefCon).
@c(_DrawThemeWindowFrame)
public func DrawThemeWindowFrame(_ type: UInt16, _ content: UnsafePointer<Rect>?, _ state: UInt32, _ metrics: UnsafePointer<ThemeWindowMetrics>?,
                                 _ attributes: UInt32, _ titler: UnsafeRawPointer?, _ data: UInt) -> Int32 {
    guard let window = window(type, content, metrics, attributes) else { return paramErr }
    return themeStatus { () throws(MacError) in
        let result = drawTheme(try ThemeDrawing.window(window, state: themeState(state)))
        if titler != nil, let title = try? window.region(.titleText), !title.isEmpty { label(title.bounds, state == 0 ? gray : black, titler, data) }
        return result
    }
}

@c(_DrawThemeTitleBarWidget)
public func DrawThemeTitleBarWidget(_ type: UInt16, _ content: UnsafePointer<Rect>?, _ state: UInt32, _ metrics: UnsafePointer<ThemeWindowMetrics>?,
                                    _ attributes: UInt32, _ widget: UInt16) -> Int32 {
    guard let window = window(type, content, metrics, attributes) else { return paramErr }
    return themeStatus { () throws(MacError) in drawTheme(try titleBarWidget(widget, of: window, state: themeState(state))) }
}

/// Boolean GetThemeWindowRegionHit(ThemeWindowType, const Rect *,
/// ThemeDrawState, const ThemeWindowMetrics *, ThemeWindowAttributes, Point,
/// AppearanceRegionCode *).
@c(_GetThemeWindowRegionHit)
public func GetThemeWindowRegionHit(_ type: UInt16, _ content: UnsafePointer<Rect>?, _ state: UInt32, _ metrics: UnsafePointer<ThemeWindowMetrics>?,
                                    _ attributes: UInt32, _ at: UInt32, _ code: UnsafeMutablePointer<UInt16>?) -> UInt8 {
    let hit = window(type, content, metrics, attributes)?.part(at: point(word: at))
    code?.pointee = hit?.rawValue ?? 0
    return hit == nil ? 0 : 1
}

/// OSStatus DrawThemeScrollBarDelimiters(ThemeWindowType, const Rect *,
/// ThemeDrawState, ThemeWindowAttributes): Aqua's scroll bars draw their own
/// edges.
@c(_DrawThemeScrollBarDelimiters)
public func DrawThemeScrollBarDelimiters(_ type: UInt16, _ content: UnsafePointer<Rect>?, _ state: UInt32, _ attributes: UInt32) -> Int32 {
    content == nil ? paramErr : 0
}

/// OSStatus DrawThemeStandaloneGrowBox(Point, ThemeGrowDirection, Boolean
/// isSmall, ThemeDrawState).
@c(_DrawThemeStandaloneGrowBox)
public func DrawThemeStandaloneGrowBox(_ origin: UInt32, _ direction: UInt16, _ isSmall: UInt8, _ state: UInt32) -> Int32 {
    drawTheme(ThemeDrawing.growBox(origin: point(word: origin), direction: direction, isSmall: isSmall != 0, state: themeState(state)))
}

/// The same square where a window can't grow.
@c(_DrawThemeStandaloneNoGrowBox)
public func DrawThemeStandaloneNoGrowBox(_ origin: UInt32, _ direction: UInt16, _ isSmall: UInt8, _ state: UInt32) -> Int32 {
    drawTheme(noGrowBox(origin: point(word: origin), direction: direction, isSmall: isSmall != 0))
}

func noGrowBox(origin: GraphiteCore.Point, direction: UInt16, isSmall: Bool) -> [ThemeFill] {
    [ThemeFill(ThemeGrowBox.bounds(origin: origin, direction: direction, isSmall: isSmall), (try? Theme.brushColor(29)) ?? .white)]
}

@c(_GetThemeStandaloneGrowBoxBounds)
public func GetThemeStandaloneGrowBoxBounds(_ origin: UInt32, _ direction: UInt16, _ isSmall: UInt8, _ bounds: UnsafeMutablePointer<Rect>?) -> Int32 {
    put(ThemeGrowBox.bounds(origin: point(word: origin), direction: direction, isSmall: isSmall != 0), bounds)
}

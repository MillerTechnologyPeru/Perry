import CPerryCarbon
import Graphite2D
import GraphiteAppearance
import GraphiteCore
import PerryObjCInterop

// HITheme: the Appearance Manager's pieces in a CGContext, with HIRects and
// HIShapes for their parts, over GraphiteAppearance. HITheme's text is in
// AppearanceText.swift. Pieces are in whole pixels, as 10.5.8's are.

private let paramErr: Int32 = -50

private func put<Value>(_ value: Value, _ pointer: UnsafeMutablePointer<Value>?) -> Int32 {
    guard let pointer else { return paramErr }
    pointer.pointee = value
    return 0
}

private func put(_ rect: GraphiteCore.Rect, _ pointer: UnsafeMutablePointer<HIRect>?) -> Int32 { put(HIRect(rect), pointer) }

/// A new HIShape, the caller's to release.
private func put(_ region: Graphite2D.Region, _ shape: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard let shape else { return paramErr }
    shape.pointee = makeShape(region)
    return shape.pointee == nil ? MacError.memoryFull.status : 0
}

private func draw(_ fills: [ThemeFill], _ area: GraphiteCore.Rect, _ context: UnsafeMutableRawPointer?, _ orientation: UInt32) -> Int32 {
    ThemeContext(context, orientation, area)?.draw(fills) ?? paramErr
}

private func draw(_ piece: ThemePiece, _ rect: UnsafePointer<HIRect>?, _ state: UInt32?, _ context: UnsafeMutableRawPointer?, _ orientation: UInt32) -> Int32 {
    guard let rect, let state else { return paramErr }
    let area = GraphiteCore.Rect(rect.pointee)
    return draw(ThemeDrawing.piece(piece, in: area, state: themeState(state)), area, context, orientation)
}

// MARK: - Plain pieces

@c(_HIThemeDrawPlacard)
public func HIThemeDrawPlacard(_ rect: UnsafePointer<HIRect>?, _ info: UnsafePointer<HIThemeStateDrawInfo>?, _ context: UnsafeMutableRawPointer?, _ orientation: UInt32) -> Int32 {
    draw(.placard, rect, info?.pointee.state, context, orientation)
}

@c(_HIThemeDrawSeparator)
public func HIThemeDrawSeparator(_ rect: UnsafePointer<HIRect>?, _ info: UnsafePointer<HIThemeStateDrawInfo>?, _ context: UnsafeMutableRawPointer?, _ orientation: UInt32) -> Int32 {
    draw(.separator, rect, info?.pointee.state, context, orientation)
}

@c(_HIThemeDrawTickMark)
public func HIThemeDrawTickMark(_ rect: UnsafePointer<HIRect>?, _ info: UnsafePointer<HIThemeStateDrawInfo>?, _ context: UnsafeMutableRawPointer?, _ orientation: UInt32) -> Int32 {
    draw(.tickMark, rect, info?.pointee.state, context, orientation)
}

@c(_HIThemeDrawGrabber)
public func HIThemeDrawGrabber(_ rect: UnsafePointer<HIRect>?, _ info: UnsafePointer<HIThemeStateDrawInfo>?, _ context: UnsafeMutableRawPointer?, _ orientation: UInt32) -> Int32 {
    draw(.placard, rect, info?.pointee.state, context, orientation)
}

/// A window's header or a list's (HIThemeHeaderDrawInfo).
@c(_HIThemeDrawHeader)
public func HIThemeDrawHeader(_ rect: UnsafePointer<HIRect>?, _ info: UnsafePointer<HIThemeKindDrawInfo>?, _ context: UnsafeMutableRawPointer?, _ orientation: UInt32) -> Int32 {
    draw(info?.pointee.kind == 1 ? .windowListViewHeader : .windowHeader, rect, info?.pointee.state, context, orientation)
}

/// A primary or secondary group's box, opaque or not (HIThemeGroupBoxDrawInfo).
@c(_HIThemeDrawGroupBox)
public func HIThemeDrawGroupBox(_ rect: UnsafePointer<HIRect>?, _ info: UnsafePointer<HIThemeKindDrawInfo>?, _ context: UnsafeMutableRawPointer?, _ orientation: UInt32) -> Int32 {
    let piece: ThemePiece
    switch info?.pointee.kind {
    case 0, 3: piece = .primaryGroup
    case 1, 4: piece = .secondaryGroup
    default: return paramErr
    }
    return draw(piece, rect, info?.pointee.state, context, orientation)
}

/// A line along the splitter's middle (HIThemeSplitterDrawInfo).
@c(_HIThemeDrawPaneSplitter)
public func HIThemeDrawPaneSplitter(_ rect: UnsafePointer<HIRect>?, _ info: UnsafePointer<HIThemeKindDrawInfo>?, _ context: UnsafeMutableRawPointer?, _ orientation: UInt32) -> Int32 {
    draw(.separator, rect, info?.pointee.state, context, orientation)
}

/// A text field's frame, square or round, or a list box's, and its focus.
@c(_HIThemeDrawFrame)
public func HIThemeDrawFrame(_ rect: UnsafePointer<HIRect>?, _ info: UnsafePointer<HIThemeFrameDrawInfo>?, _ context: UnsafeMutableRawPointer?, _ orientation: UInt32) -> Int32 {
    guard let info else { return paramErr }
    let result = draw(info.pointee.kind == 1 ? .listBoxFrame : .editTextFrame, rect, info.pointee.state, context, orientation)
    return result == 0 && info.pointee.isFocused != 0 ? draw(.focusRect, rect, 1, context, orientation) : result
}

/// Filled in if the button is on (HIThemeButtonDrawInfo).
@c(_HIThemeDrawGenericWell)
public func HIThemeDrawGenericWell(_ rect: UnsafePointer<HIRect>?, _ info: UnsafePointer<HIThemeButtonDrawInfo>?, _ context: UnsafeMutableRawPointer?, _ orientation: UInt32) -> Int32 {
    draw(.genericWell(filled: info?.pointee.value == 1), rect, info?.pointee.state, context, orientation)
}

@c(_HIThemeDrawFocusRect)
public func HIThemeDrawFocusRect(_ rect: UnsafePointer<HIRect>?, _ hasFocus: UInt8, _ context: UnsafeMutableRawPointer?, _ orientation: UInt32) -> Int32 {
    guard rect != nil, context != nil else { return paramErr }
    return hasFocus != 0 ? draw(.focusRect, rect, 1, context, orientation) : 0
}

/// OSStatus HIThemeBeginFocus(CGContextRef, HIThemeFocusRing, void *) and
/// HIThemeEndFocus: what is drawn between them is drawn as it is, with no
/// ring around it.
@c(_HIThemeBeginFocus)
public func HIThemeBeginFocus(_ context: UnsafeMutableRawPointer?, _ ring: UInt32, _ reserved: UnsafeMutableRawPointer?) -> Int32 {
    guard let context else { return paramErr }
    CoreGraphicsCalls.save?(context)
    return 0
}

@c(_HIThemeEndFocus)
public func HIThemeEndFocus(_ context: UnsafeMutableRawPointer?) -> Int32 {
    guard let context else { return paramErr }
    CoreGraphicsCalls.restore?(context)
    return 0
}

/// HIThemeChasingArrowsDrawInfo's last field is the step.
@c(_HIThemeDrawChasingArrows)
public func HIThemeDrawChasingArrows(_ rect: UnsafePointer<HIRect>?, _ info: UnsafePointer<HIThemeKindDrawInfo>?, _ context: UnsafeMutableRawPointer?, _ orientation: UInt32) -> Int32 {
    guard let rect, let info else { return paramErr }
    let area = GraphiteCore.Rect(rect.pointee)
    return draw(ThemeDrawing.chasingArrows(in: area, index: info.pointee.kind, state: themeState(info.pointee.state)), area, context, orientation)
}

@c(_HIThemeDrawPopupArrow)
public func HIThemeDrawPopupArrow(_ rect: UnsafePointer<HIRect>?, _ info: UnsafePointer<HIThemePopupArrowDrawInfo>?, _ context: UnsafeMutableRawPointer?, _ orientation: UInt32) -> Int32 {
    guard let rect, let info else { return paramErr }
    let area = GraphiteCore.Rect(rect.pointee)
    return draw(ThemeDrawing.popupArrow(in: area, orientation: info.pointee.orientation, size: info.pointee.size, state: themeState(info.pointee.state)),
                area, context, orientation)
}

// MARK: - Colors and backgrounds

private func setColor(_ function: CoreGraphicsCalls.Color?, _ color: Theme.Color, _ context: UnsafeMutableRawPointer?) -> Int32 {
    guard let context else { return paramErr }
    guard let function else { return -4 }
    function(context, CGFloat(color.red), CGFloat(color.green), CGFloat(color.blue), CGFloat(color.alpha))
    return 0
}

/// OSStatus HIThemeSetFill(ThemeBrush, void *, CGContextRef, HIThemeOrientation).
@c(_HIThemeSetFill)
public func HIThemeSetFill(_ brush: Int16, _ info: UnsafeMutableRawPointer?, _ context: UnsafeMutableRawPointer?, _ orientation: UInt32) -> Int32 {
    themeStatus { () throws(MacError) in setColor(CoreGraphicsCalls.setFill, try Theme.brushCGColor(Int(brush)), context) }
}

@c(_HIThemeSetStroke)
public func HIThemeSetStroke(_ brush: Int16, _ info: UnsafeMutableRawPointer?, _ context: UnsafeMutableRawPointer?, _ orientation: UInt32) -> Int32 {
    themeStatus { () throws(MacError) in setColor(CoreGraphicsCalls.setStroke, try Theme.brushCGColor(Int(brush)), context) }
}

@c(_HIThemeSetTextFill)
public func HIThemeSetTextFill(_ text: Int16, _ info: UnsafeMutableRawPointer?, _ context: UnsafeMutableRawPointer?, _ orientation: UInt32) -> Int32 {
    themeStatus { () throws(MacError) in setColor(CoreGraphicsCalls.setFill, Theme.Color(try Theme.textColor(Int(text))), context) }
}

/// OSStatus HIThemeBrushCreateCGColor(ThemeBrush, CGColorRef *).
@c(_HIThemeBrushCreateCGColor)
public func HIThemeBrushCreateCGColor(_ brush: Int16, _ color: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard let color else { return paramErr }
    return themeStatus { () throws(MacError) in
        let value = try Theme.brushCGColor(Int(brush))
        color.pointee = CoreGraphicsCalls.makeColor?(CGFloat(value.red), CGFloat(value.green), CGFloat(value.blue), CGFloat(value.alpha))
        return color.pointee == nil ? MacError.memoryFull.status : 0
    }
}

/// OSStatus HIThemeGetTextColorForThemeBrush(ThemeBrush, Boolean isActive,
/// ThemeTextColor *): a brush with no color of its own stores 0 and fails.
@c(_HIThemeGetTextColorForThemeBrush)
public func HIThemeGetTextColorForThemeBrush(_ brush: Int16, _ isActive: UInt8, _ text: UnsafeMutablePointer<Int16>?) -> Int32 {
    guard let text else { return paramErr }
    let answer = Theme.textColor(forBrush: Int(brush), isActive: isActive != 0)
    if let color = answer.color { text.pointee = Int16(color) }
    return answer.error?.status ?? 0
}

/// The context's fill color, as a background of a kind has it
/// (HIThemeBackgroundDrawInfo).
@c(_HIThemeApplyBackground)
public func HIThemeApplyBackground(_ rect: UnsafePointer<HIRect>?, _ info: UnsafePointer<HIThemeKindDrawInfo>?, _ context: UnsafeMutableRawPointer?, _ orientation: UInt32) -> Int32 {
    guard rect != nil, let info, let brush = themeBackgroundBrush(info.pointee.kind, isActive: info.pointee.state == 1) else { return paramErr }
    return HIThemeSetFill(brush, nil, context, orientation)
}

@c(_HIThemeDrawBackground)
public func HIThemeDrawBackground(_ rect: UnsafePointer<HIRect>?, _ info: UnsafePointer<HIThemeKindDrawInfo>?, _ context: UnsafeMutableRawPointer?, _ orientation: UInt32) -> Int32 {
    guard let rect, let info else { return paramErr }
    CoreGraphicsCalls.save?(context)
    defer { CoreGraphicsCalls.restore?(context) }
    let result = HIThemeApplyBackground(rect, info, context, orientation)
    if result == 0 { CoreGraphicsCalls.fill?(context, rect, 1) }
    return result
}

// MARK: - Buttons

private func button(_ bounds: UnsafePointer<HIRect>?, _ info: UnsafePointer<HIThemeButtonDrawInfo>?) -> ThemeButton? {
    guard let bounds, let info, let kind = ThemeButtonKind(rawValue: info.pointee.kind) else { return nil }
    return ThemeButton(kind: kind, bounds: GraphiteCore.Rect(bounds.pointee), adornment: ThemeButtonAdornment(rawValue: info.pointee.adornment))
}

/// OSStatus HIThemeDrawButton(const HIRect *, const HIThemeButtonDrawInfo *,
/// CGContextRef, HIThemeOrientation, HIRect *): where the label goes.
@c(_HIThemeDrawButton)
public func HIThemeDrawButton(_ bounds: UnsafePointer<HIRect>?, _ info: UnsafePointer<HIThemeButtonDrawInfo>?, _ context: UnsafeMutableRawPointer?,
                              _ orientation: UInt32, _ label: UnsafeMutablePointer<HIRect>?) -> Int32 {
    guard let info, let button = button(bounds, info) else { return paramErr }
    label?.pointee = HIRect(button.contentBounds)
    return draw(ThemeDrawing.button(button, state: themeState(info.pointee.state), isOn: info.pointee.value != 0), button.bounds, context, orientation)
}

@c(_HIThemeGetButtonShape)
public func HIThemeGetButtonShape(_ bounds: UnsafePointer<HIRect>?, _ info: UnsafePointer<HIThemeButtonDrawInfo>?,
                                  _ shape: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard let button = button(bounds, info) else { return paramErr }
    return themeStatus { () throws(MacError) in put(try button.region(), shape) }
}

@c(_HIThemeGetButtonContentBounds)
public func HIThemeGetButtonContentBounds(_ bounds: UnsafePointer<HIRect>?, _ info: UnsafePointer<HIThemeButtonDrawInfo>?, _ content: UnsafeMutablePointer<HIRect>?) -> Int32 {
    guard let button = button(bounds, info) else { return paramErr }
    return put(button.contentBounds, content)
}

@c(_HIThemeGetButtonBackgroundBounds)
public func HIThemeGetButtonBackgroundBounds(_ bounds: UnsafePointer<HIRect>?, _ info: UnsafePointer<HIThemeButtonDrawInfo>?, _ background: UnsafeMutablePointer<HIRect>?) -> Int32 {
    guard let button = button(bounds, info) else { return paramErr }
    return put(button.backgroundBounds, background)
}

/// A segment of a segmented control: a box, highlighted if it is on.
@c(_HIThemeDrawSegment)
public func HIThemeDrawSegment(_ bounds: UnsafePointer<HIRect>?, _ info: UnsafePointer<HIThemeSegmentDrawInfo>?, _ context: UnsafeMutableRawPointer?, _ orientation: UInt32) -> Int32 {
    guard let bounds, let info else { return paramErr }
    let button = ThemeButton(kind: .bevel, bounds: GraphiteCore.Rect(bounds.pointee))
    return draw(ThemeDrawing.button(button, state: themeState(info.pointee.state), isOn: info.pointee.value != 0), button.bounds, context, orientation)
}

// MARK: - Tabs

private func position(_ info: UnsafePointer<HIThemeTabDrawInfo>) -> ThemeTabPosition {
    (info.pointee.version >= 1 ? ThemeTabPosition(rawValue: info.pointee.position) : nil) ?? .middle
}

@c(_HIThemeDrawTabPane)
public func HIThemeDrawTabPane(_ rect: UnsafePointer<HIRect>?, _ info: UnsafePointer<HIThemeTabPaneDrawInfo>?, _ context: UnsafeMutableRawPointer?, _ orientation: UInt32) -> Int32 {
    draw(.tabPane, rect, info?.pointee.state, context, orientation)
}

@c(_HIThemeDrawTab)
public func HIThemeDrawTab(_ rect: UnsafePointer<HIRect>?, _ info: UnsafePointer<HIThemeTabDrawInfo>?, _ context: UnsafeMutableRawPointer?,
                           _ orientation: UInt32, _ label: UnsafeMutablePointer<HIRect>?) -> Int32 {
    guard let rect, let info, let direction = ThemeTabDirection(rawValue: info.pointee.direction) else { return paramErr }
    let area = GraphiteCore.Rect(rect.pointee), (isFront, state) = tabStyle(info.pointee.style)
    label?.pointee = rect.pointee
    return draw(ThemeDrawing.tab(bounds: area, direction: direction, isFront: isFront, state: state), area, context, orientation)
}

private func pane(_ rect: UnsafePointer<HIRect>?, _ direction: UInt16, _ shape: UnsafeMutablePointer<UnsafeMutableRawPointer?>?,
                  _ part: (GraphiteCore.Rect, ThemeTabDirection) -> GraphiteCore.Rect) -> Int32 {
    guard let rect, let direction = ThemeTabDirection(rawValue: direction) else { return paramErr }
    return put(Graphite2D.Region(rect: part(GraphiteCore.Rect(rect.pointee), direction)), shape)
}

/// OSStatus HIThemeGetTabPaneDrawShape(const HIRect *, ThemeTabDirection,
/// HIThemeTabSize, HIShapeRef *).
@c(_HIThemeGetTabPaneDrawShape)
public func HIThemeGetTabPaneDrawShape(_ rect: UnsafePointer<HIRect>?, _ direction: UInt16, _ size: UInt32, _ shape: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    pane(rect, direction, shape) { rect, _ in ThemeTab.paneDraw(bounds: rect) }
}

@c(_HIThemeGetTabPaneContentShape)
public func HIThemeGetTabPaneContentShape(_ rect: UnsafePointer<HIRect>?, _ direction: UInt16, _ size: UInt32, _ shape: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    pane(rect, direction, shape) { ThemeTab.paneContent(bounds: $0, direction: $1) }
}

@c(_HIThemeGetTabDrawShape)
public func HIThemeGetTabDrawShape(_ rect: UnsafePointer<HIRect>?, _ info: UnsafePointer<HIThemeTabDrawInfo>?, _ shape: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard let info else { return paramErr }
    return pane(rect, info.pointee.direction, shape) { ThemeTab.drawShape(bounds: $0, direction: $1, position: position(info)) }
}

@c(_HIThemeGetTabShape)
public func HIThemeGetTabShape(_ rect: UnsafePointer<HIRect>?, _ info: UnsafePointer<HIThemeTabDrawInfo>?, _ shape: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard let info else { return paramErr }
    return pane(rect, info.pointee.direction, shape) { ThemeTab.shape(bounds: $0, direction: $1, position: position(info)) }
}

// MARK: - Menus

@c(_HIThemeDrawMenuBarBackground)
public func HIThemeDrawMenuBarBackground(_ rect: UnsafePointer<HIRect>?, _ info: UnsafePointer<HIThemeMenuBarDrawInfo>?, _ context: UnsafeMutableRawPointer?, _ orientation: UInt32) -> Int32 {
    draw(.menuBarBackground, rect, info == nil ? nil : 1, context, orientation)
}

private func menuItem(_ rect: UnsafePointer<HIRect>, _ state: UInt16, _ context: UnsafeMutableRawPointer?, _ orientation: UInt32, _ label: UnsafeMutablePointer<HIRect>?) -> Int32 {
    label?.pointee = rect.pointee
    let area = GraphiteCore.Rect(rect.pointee)
    return draw(ThemeDrawing.menuItem(area, isSelected: menuColors(state).isSelected), area, context, orientation)
}

/// OSStatus HIThemeDrawMenuTitle(const HIRect * bar, const HIRect * title,
/// const HIThemeMenuTitleDrawInfo *, CGContextRef, HIThemeOrientation, HIRect *).
@c(_HIThemeDrawMenuTitle)
public func HIThemeDrawMenuTitle(_ bar: UnsafePointer<HIRect>?, _ title: UnsafePointer<HIRect>?, _ info: UnsafePointer<HIThemeMenuTitleDrawInfo>?,
                                 _ context: UnsafeMutableRawPointer?, _ orientation: UInt32, _ label: UnsafeMutablePointer<HIRect>?) -> Int32 {
    guard bar != nil, let title, let info else { return paramErr }
    return menuItem(title, info.pointee.state, context, orientation, label)
}

@c(_HIThemeDrawMenuItem)
public func HIThemeDrawMenuItem(_ menu: UnsafePointer<HIRect>?, _ item: UnsafePointer<HIRect>?, _ info: UnsafePointer<HIThemeMenuItemDrawInfo>?,
                                _ context: UnsafeMutableRawPointer?, _ orientation: UInt32, _ content: UnsafeMutablePointer<HIRect>?) -> Int32 {
    guard menu != nil, let item, let info else { return paramErr }
    return menuItem(item, info.pointee.state, context, orientation, content)
}

@c(_HIThemeDrawMenuSeparator)
public func HIThemeDrawMenuSeparator(_ menu: UnsafePointer<HIRect>?, _ item: UnsafePointer<HIRect>?, _ info: UnsafePointer<HIThemeMenuItemDrawInfo>?,
                                     _ context: UnsafeMutableRawPointer?, _ orientation: UInt32) -> Int32 {
    draw(.menuSeparator, item, info == nil ? nil : 1, context, orientation)
}

@c(_HIThemeDrawMenuBackground)
public func HIThemeDrawMenuBackground(_ menu: UnsafePointer<HIRect>?, _ info: UnsafePointer<HIThemeMenuDrawInfo>?, _ context: UnsafeMutableRawPointer?, _ orientation: UInt32) -> Int32 {
    guard let menu, let info else { return paramErr }
    let area = GraphiteCore.Rect(menu.pointee)
    return themeStatus { () throws(MacError) in
        draw([ThemeFill(try ThemeMenu.backgroundRegion(bounds: area, type: info.pointee.menuType), .white)], area, context, orientation)
    }
}

@c(_HIThemeGetMenuBackgroundShape)
public func HIThemeGetMenuBackgroundShape(_ menu: UnsafePointer<HIRect>?, _ info: UnsafePointer<HIThemeMenuDrawInfo>?, _ shape: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard let menu, let info else { return paramErr }
    return themeStatus { () throws(MacError) in
        do throws(MacError) {
            return put(try ThemeMenu.backgroundRegion(bounds: GraphiteCore.Rect(menu.pointee), type: info.pointee.menuType), shape)
        } catch {
            // A type of menu there isn't has an empty shape, and an error.
            _ = put(Graphite2D.Region(), shape)
            throw error
        }
    }
}

// MARK: - Tracks

private func track(_ info: UnsafePointer<HIThemeTrackDrawInfo>?) -> ThemeTrack? {
    guard let info = info?.pointee else { return nil }
    return themeTrack(kind: info.kind, bounds: GraphiteCore.Rect(info.bounds), minimum: info.min, maximum: info.max, value: info.value,
                      attributes: info.attributes, info: info.trackInfo)
}

/// OSStatus HIThemeDrawTrack(const HIThemeTrackDrawInfo *, const HIRect *
/// ghost, CGContextRef, HIThemeOrientation).
@c(_HIThemeDrawTrack)
public func HIThemeDrawTrack(_ info: UnsafePointer<HIThemeTrackDrawInfo>?, _ ghost: UnsafePointer<HIRect>?, _ context: UnsafeMutableRawPointer?, _ orientation: UInt32) -> Int32 {
    guard let info, let track = track(info) else { return paramErr }
    var fills = ThemeDrawing.track(track, state: trackState(info.pointee.enableState))
    if let ghost { fills.append(ThemeFill(GraphiteCore.Rect(ghost.pointee), (try? Theme.brushColor(28)) ?? .black)) }
    return draw(fills, track.bounds, context, orientation)
}

@c(_HIThemeDrawTrackTickMarks)
public func HIThemeDrawTrackTickMarks(_ info: UnsafePointer<HIThemeTrackDrawInfo>?, _ count: UInt, _ context: UnsafeMutableRawPointer?, _ orientation: UInt32) -> Int32 {
    guard let info, let track = track(info) else { return paramErr }
    return draw(ThemeDrawing.tickMarks(track, count: Int(clamping: count), state: trackState(info.pointee.enableState)), track.bounds, context, orientation)
}

@c(_HIThemeGetTrackThumbShape)
public func HIThemeGetTrackThumbShape(_ info: UnsafePointer<HIThemeTrackDrawInfo>?, _ shape: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard let track = track(info) else {
        // A kind of track there isn't has an empty shape, and an error.
        _ = put(Graphite2D.Region(), shape)
        return paramErr
    }
    return put(track.thumbRegion, shape)
}

@c(_HIThemeHitTestTrack)
public func HIThemeHitTestTrack(_ info: UnsafePointer<HIThemeTrackDrawInfo>?, _ point: UnsafePointer<HIPoint>?, _ part: UnsafeMutablePointer<Int16>?) -> UInt8 {
    guard let point else { return 0 }
    let hit = track(info)?.part(at: GraphiteCore.Point(point.pointee))
    part?.pointee = hit?.rawValue ?? 0
    return hit == nil ? 0 : 1
}

@c(_HIThemeGetTrackBounds)
public func HIThemeGetTrackBounds(_ info: UnsafePointer<HIThemeTrackDrawInfo>?, _ bounds: UnsafeMutablePointer<HIRect>?) -> Int32 {
    guard let track = track(info) else { return paramErr }
    return put(track.trackBounds, bounds)
}

@c(_HIThemeGetTrackPartBounds)
public func HIThemeGetTrackPartBounds(_ info: UnsafePointer<HIThemeTrackDrawInfo>?, _ part: Int16, _ bounds: UnsafeMutablePointer<HIRect>?) -> Int32 {
    guard let track = track(info), let parts = track.parts, let part = ThemeTrackPart(rawValue: part), parts.contains(part) else { return paramErr }
    return put(track.bounds(of: part), bounds)
}

/// OSStatus HIThemeGetTrackParts(const HIThemeTrackDrawInfo *, UInt32 *,
/// UInt32 maximum, ControlPartCode *): only a scroll bar has any.
@c(_HIThemeGetTrackParts)
public func HIThemeGetTrackParts(_ info: UnsafePointer<HIThemeTrackDrawInfo>?, _ count: UnsafeMutablePointer<UInt32>?, _ maximum: UInt32,
                                 _ buffer: UnsafeMutablePointer<Int16>?) -> Int32 {
    guard let parts = track(info)?.parts else { return paramErr }
    count?.pointee = UInt32(parts.count)
    if let buffer { for (index, part) in parts.prefix(Int(maximum)).enumerated() { buffer[index] = part.rawValue } }
    return 0
}

/// For a kind of track there isn't, 10.5.8 gives the bounds and fails.
@c(_HIThemeGetTrackDragRect)
public func HIThemeGetTrackDragRect(_ info: UnsafePointer<HIThemeTrackDrawInfo>?, _ rect: UnsafeMutablePointer<HIRect>?) -> Int32 {
    guard let info, let rect else { return paramErr }
    guard let track = track(info) else {
        rect.pointee = info.pointee.bounds
        return paramErr
    }
    return put(track.dragRect, rect)
}

@c(_HIThemeGetTrackThumbPositionFromOffset)
public func HIThemeGetTrackThumbPositionFromOffset(_ info: UnsafePointer<HIThemeTrackDrawInfo>?, _ offset: UnsafePointer<HIPoint>?, _ position: UnsafeMutablePointer<CGFloat>?) -> Int32 {
    guard let offset, let position else { return paramErr }
    guard let track = track(info) else {
        position.pointee = 0
        return paramErr
    }
    position.pointee = CGFloat(track.thumbPosition(offsetBy: GraphiteCore.Point(offset.pointee)))
    return 0
}

@c(_HIThemeGetTrackThumbPositionFromBounds)
public func HIThemeGetTrackThumbPositionFromBounds(_ info: UnsafePointer<HIThemeTrackDrawInfo>?, _ bounds: UnsafePointer<HIRect>?, _ position: UnsafeMutablePointer<CGFloat>?) -> Int32 {
    guard let track = track(info), let bounds else { return paramErr }
    return put(CGFloat(track.thumbPosition(of: Graphite2D.Region(rect: GraphiteCore.Rect(bounds.pointee)))), position)
}

/// OSStatus HIThemeGetTrackLiveValue(const HIThemeTrackDrawInfo *, CGFloat,
/// SInt32 *): for a kind there isn't, the track's value, and an error.
@DarwinC("_HIThemeGetTrackLiveValue")
public func HIThemeGetTrackLiveValue(_ info: UnsafePointer<HIThemeTrackDrawInfo>?, _ position: CGFloat, _ value: UnsafeMutablePointer<Int32>?) -> Int32 {
    guard let info, let value else { return paramErr }
    guard let track = track(info) else {
        value.pointee = info.pointee.value
        return paramErr
    }
    value.pointee = track.liveValue(at: Int32(clamping: Int(position.rounded())))
    return 0
}

@c(_HIThemeGetScrollBarTrackRect)
public func HIThemeGetScrollBarTrackRect(_ bounds: UnsafePointer<HIRect>?, _ info: UnsafePointer<HIScrollBarTrackInfo>?, _ isHorizontal: UInt8, _ track: UnsafeMutablePointer<HIRect>?) -> Int32 {
    guard let bounds, info != nil else { return paramErr }
    return put(ThemeScrollBarArrows.trackRect(bounds: GraphiteCore.Rect(bounds.pointee)), track)
}

/// Boolean HIThemeHitTestScrollBarArrows(const HIRect *, const
/// HIScrollBarTrackInfo *, Boolean, const HIPoint *, HIRect *, ControlPartCode *).
@c(_HIThemeHitTestScrollBarArrows)
public func HIThemeHitTestScrollBarArrows(_ bounds: UnsafePointer<HIRect>?, _ info: UnsafePointer<HIScrollBarTrackInfo>?, _ isHorizontal: UInt8,
                                          _ point: UnsafePointer<HIPoint>?, _ track: UnsafeMutablePointer<HIRect>?, _ part: UnsafeMutablePointer<Int16>?) -> UInt8 {
    guard let bounds, let info, let point else { return 0 }
    let rect = GraphiteCore.Rect(bounds.pointee)
    track?.pointee = HIRect(ThemeScrollBarArrows.trackRect(bounds: rect))
    let hit = ThemeScrollBarArrows.part(at: GraphiteCore.Point(point.pointee), bounds: rect, isHorizontal: isHorizontal != 0, hasNothingToScroll: info.pointee.enableState == 2)
    part?.pointee = hit?.rawValue ?? 0
    return hit == nil ? 0 : 1
}

/// Aqua's scroll bars draw their own edges.
@c(_HIThemeDrawScrollBarDelimiters)
public func HIThemeDrawScrollBarDelimiters(_ rect: UnsafePointer<HIRect>?, _ info: UnsafeRawPointer?, _ context: UnsafeMutableRawPointer?, _ orientation: UInt32) -> Int32 {
    rect == nil || info == nil || context == nil ? paramErr : 0
}

// MARK: - Windows

private func window(_ rect: UnsafePointer<HIRect>?, _ info: UnsafePointer<HIThemeWindowDrawInfo>?) -> ThemeWindow? {
    guard let rect, let info else { return nil }
    return themeWindow(info.pointee.windowType, GraphiteCore.Rect(rect.pointee), info.pointee.attributes, titleWidth: Int16(clamping: Int(info.pointee.titleWidth)))
}

/// OSStatus HIThemeDrawWindowFrame(const HIRect *, const
/// HIThemeWindowDrawInfo *, CGContextRef, HIThemeOrientation, HIRect *).
@c(_HIThemeDrawWindowFrame)
public func HIThemeDrawWindowFrame(_ rect: UnsafePointer<HIRect>?, _ info: UnsafePointer<HIThemeWindowDrawInfo>?, _ context: UnsafeMutableRawPointer?,
                                   _ orientation: UInt32, _ title: UnsafeMutablePointer<HIRect>?) -> Int32 {
    guard let info, let window = window(rect, info) else { return paramErr }
    return themeStatus { () throws(MacError) in
        if let title { title.pointee = HIRect(try window.region(.titleText).bounds) }
        return draw(try ThemeDrawing.window(window, state: themeState(info.pointee.state)), window.content, context, orientation)
    }
}

@c(_HIThemeDrawTitleBarWidget)
public func HIThemeDrawTitleBarWidget(_ rect: UnsafePointer<HIRect>?, _ info: UnsafePointer<HIThemeWindowWidgetDrawInfo>?, _ context: UnsafeMutableRawPointer?, _ orientation: UInt32) -> Int32 {
    guard let rect, let info, let window = themeWindow(info.pointee.windowType, GraphiteCore.Rect(rect.pointee), info.pointee.attributes,
                                                       titleWidth: Int16(clamping: Int(info.pointee.titleWidth))) else { return paramErr }
    return themeStatus { () throws(MacError) in
        draw(try titleBarWidget(info.pointee.widgetType, of: window, state: themeState(info.pointee.widgetState)), window.content, context, orientation)
    }
}

/// OSStatus HIThemeGetWindowShape(const HIRect *, const
/// HIThemeWindowDrawInfo *, WindowRegionCode, HIShapeRef *).
@c(_HIThemeGetWindowShape)
public func HIThemeGetWindowShape(_ rect: UnsafePointer<HIRect>?, _ info: UnsafePointer<HIThemeWindowDrawInfo>?, _ code: UInt16, _ shape: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard let window = window(rect, info), let code = ThemeWindowRegion(rawValue: code) else { return paramErr }
    return themeStatus { () throws(MacError) in put(try window.region(code), shape) }
}

@c(_HIThemeGetWindowRegionHit)
public func HIThemeGetWindowRegionHit(_ rect: UnsafePointer<HIRect>?, _ info: UnsafePointer<HIThemeWindowDrawInfo>?, _ point: UnsafePointer<HIPoint>?, _ code: UnsafeMutablePointer<UInt16>?) -> UInt8 {
    guard let point else { return 0 }
    let hit = window(rect, info)?.part(at: GraphiteCore.Point(point.pointee))
    code?.pointee = hit?.rawValue ?? 0
    return hit == nil ? 0 : 1
}

private func growBox(_ origin: UnsafePointer<HIPoint>, _ info: UnsafePointer<HIThemeGrowBoxDrawInfo>) -> GraphiteCore.Rect {
    ThemeGrowBox.bounds(origin: GraphiteCore.Point(origin.pointee), direction: info.pointee.direction, isSmall: info.pointee.size == 1)
}

@c(_HIThemeDrawGrowBox)
public func HIThemeDrawGrowBox(_ origin: UnsafePointer<HIPoint>?, _ info: UnsafePointer<HIThemeGrowBoxDrawInfo>?, _ context: UnsafeMutableRawPointer?, _ orientation: UInt32) -> Int32 {
    guard let origin, let info else { return paramErr }
    let corner = GraphiteCore.Point(origin.pointee), isSmall = info.pointee.size == 1
    let fills = info.pointee.kind == 1 ? noGrowBox(origin: corner, direction: info.pointee.direction, isSmall: isSmall)
        : ThemeDrawing.growBox(origin: corner, direction: info.pointee.direction, isSmall: isSmall, state: themeState(info.pointee.state))
    return draw(fills, growBox(origin, info), context, orientation)
}

@c(_HIThemeGetGrowBoxBounds)
public func HIThemeGetGrowBoxBounds(_ origin: UnsafePointer<HIPoint>?, _ info: UnsafePointer<HIThemeGrowBoxDrawInfo>?, _ bounds: UnsafeMutablePointer<HIRect>?) -> Int32 {
    guard let origin, let info else { return paramErr }
    return put(growBox(origin, info), bounds)
}

import CPerryCarbon
import Graphite2D
import GraphiteCore
import GraphiteViews
import PerryObjCInterop

// HIView.h and HIGeometry.h: the calls, over the views in Views.swift. What
// each answers for no view and for bad arguments is Mac OS X 10.5.8's.

typealias HIViewOut = UnsafeMutablePointer<ControlRef?>

private let paramErr: Int32 = -50
private let noView: Int32 = -30599
private let dataNotSupported: Int32 = -30581
private let notHandled: Int32 = -9874

private func find(_ view: ControlRef?) -> ControlView? { ControlView.of(carbon_control_from(view)) }
private func control(_ view: View?) -> ControlRef? { ControlView.of(view)?.control }

/// Does something with a view, for a call that can fail only for want of one.
private func with(_ view: ControlRef?, _ body: (ControlView) -> Void) -> Int32 {
    guard let view = find(view) else { return noView }
    body(view)
    return 0
}

private func trying(_ view: ControlRef?, _ body: (ControlView) throws(ViewError) -> Void) -> Int32 {
    guard let view = find(view) else { return noView }
    return viewStatus { () throws(ViewError) in try body(view) }
}

// MARK: - The tree

@c(_HIViewGetRoot)
public func HIViewGetRoot(_ window: WindowRef?) -> ControlRef? { WindowViews.made(for: carbon_window_from(window))?.window.pointee.rootView }

@c(_HIViewAddSubview)
public func HIViewAddSubview(_ parent: ControlRef?, _ child: ControlRef?) -> Int32 {
    guard let parent = find(parent), let child = find(child) else { return noView }
    return carbon_view_add(parent.control, child.control)
}

@c(_HIViewRemoveFromSuperview)
public func HIViewRemoveFromSuperview(_ view: ControlRef?) -> Int32 {
    with(view) { view in
        guard !view.control.pointee.isRoot else { return }
        removeView(view)
    }
}

@c(_HIViewGetSuperview)
public func HIViewGetSuperview(_ view: ControlRef?) -> ControlRef? { control(find(view)?.view.superview) }

@c(_HIViewGetFirstSubview)
public func HIViewGetFirstSubview(_ view: ControlRef?) -> ControlRef? { control(find(view)?.view.subviews.first) }

@c(_HIViewGetLastSubview)
public func HIViewGetLastSubview(_ view: ControlRef?) -> ControlRef? { control(find(view)?.view.subviews.last) }

@c(_HIViewGetNextView)
public func HIViewGetNextView(_ view: ControlRef?) -> ControlRef? { control(find(view)?.view.next) }

@c(_HIViewGetPreviousView)
public func HIViewGetPreviousView(_ view: ControlRef?) -> ControlRef? { control(find(view)?.view.previous) }

@c(_HIViewCountSubviews)
public func HIViewCountSubviews(_ view: ControlRef?) -> Int { find(view)?.view.subviews.count ?? 0 }

@c(_HIViewGetIndexedSubview)
public func HIViewGetIndexedSubview(_ view: ControlRef?, _ index: Int, _ out: UnsafeMutablePointer<ControlRef?>?) -> Int32 {
    trying(view) { view throws(ViewError) in
        guard let out else { throw .parameter }
        out.pointee = control(try view.view.subview(at: index))
    }
}

@c(_HIViewSetZOrder)
public func HIViewSetZOrder(_ view: ControlRef?, _ operation: UInt32, _ other: ControlRef?) -> Int32 {
    trying(view) { view throws(ViewError) in
        guard let order = View.Order(rawValue: operation), other == nil || find(other) != nil else { throw .parameter }
        try view.view.setOrder(order, find(other)?.view)
        for each in view.view.descendants { ControlView.of(each)?.mustDraw() }
        WindowViews.of(view.owner)?.stack()
    }
}

@c(_HIViewGetWindow)
public func HIViewGetWindow(_ view: ControlRef?) -> WindowRef? { find(view)?.owner }

@c(_HIViewIsValid)
public func HIViewIsValid(_ view: ControlRef?) -> UInt8 { find(view) != nil ? 1 : 0 }

@c(_HIViewIsCompositingEnabled)
public func HIViewIsCompositingEnabled(_ view: ControlRef?) -> UInt8 { find(view)?.view.tree?.isCompositing == true ? 1 : 0 }

@c(_HIViewGetID)
public func HIViewGetID(_ view: ControlRef?, _ out: UnsafeMutablePointer<ControlID>?) -> Int32 {
    trying(view) { view throws(ViewError) in
        guard let out else { throw .parameter }
        out.pointee = ControlID(signature: view.control.pointee.signature, id: view.control.pointee.identifier)
    }
}

@c(_HIViewSetCommandID)
public func HIViewSetCommandID(_ view: ControlRef?, _ command: UInt32) -> Int32 { with(view) { carbon_SetControlCommandID($0.control, command) } }

@c(_HIViewGetCommandID)
public func HIViewGetCommandID(_ view: ControlRef?, _ out: UnsafeMutablePointer<UInt32>?) -> Int32 {
    trying(view) { view throws(ViewError) in
        guard let out else { throw .parameter }
        out.pointee = view.control.pointee.command
    }
}

@c(_HIViewGetKind)
public func HIViewGetKind(_ view: ControlRef?, _ out: UnsafeMutablePointer<ControlKind>?) -> Int32 {
    trying(view) { view throws(ViewError) in
        guard let out else { throw .parameter }
        _ = carbon_GetControlKind(view.control, out)
    }
}

@c(_HIViewGetEventTarget)
public func HIViewGetEventTarget(_ view: ControlRef?) -> OpaquePointer? { find(view)?.control.pointee.target }

// MARK: - State

private func answer(_ view: ControlRef?, _ latent: UnsafeMutablePointer<UInt8>?, _ state: KeyPath<View, Bool>, _ latentState: KeyPath<View, Bool>) -> UInt8 {
    let view = find(view)?.view
    latent?.pointee = view?[keyPath: latentState] == true ? 1 : 0
    return view?[keyPath: state] == true ? 1 : 0
}

@c(_HIViewSetVisible)
public func HIViewSetVisible(_ view: ControlRef?, _ visible: UInt8) -> Int32 { with(view) { carbon_view_set_visible($0.control, visible != 0) } }

@c(_HIViewIsVisible)
public func HIViewIsVisible(_ view: ControlRef?) -> UInt8 { answer(view, nil, \.isVisible, \.isVisibleItself) }

@c(_HIViewIsLatentlyVisible)
public func HIViewIsLatentlyVisible(_ view: ControlRef?) -> UInt8 { answer(view, nil, \.isVisibleItself, \.isVisibleItself) }

@c(_HIViewSetEnabled)
public func HIViewSetEnabled(_ view: ControlRef?, _ enabled: UInt8) -> Int32 { with(view) { carbon_view_set_enabled($0.control, enabled != 0) } }

@c(_HIViewIsEnabled)
public func HIViewIsEnabled(_ view: ControlRef?, _ latent: UnsafeMutablePointer<UInt8>?) -> UInt8 { answer(view, latent, \.isEnabled, \.isLatentlyEnabled) }

@c(_HIViewSetActivated)
public func HIViewSetActivated(_ view: ControlRef?, _ active: UInt8) -> Int32 { with(view) { carbon_view_set_active($0.control, active != 0) } }

@c(_HIViewIsActive)
public func HIViewIsActive(_ view: ControlRef?, _ latent: UnsafeMutablePointer<UInt8>?) -> UInt8 { answer(view, latent, \.isActive, \.isLatentlyActive) }

@c(_HIViewSetHilite)
public func HIViewSetHilite(_ view: ControlRef?, _ part: Int16) -> Int32 { with(view) { carbon_view_set_hilite($0.control, part) } }

@c(_HIViewGetValue)
public func HIViewGetValue(_ view: ControlRef?) -> Int32 { carbon_GetControl32BitValue(view) }
@c(_HIViewSetValue)
public func HIViewSetValue(_ view: ControlRef?, _ value: Int32) -> Int32 { with(view) { carbon_SetControl32BitValue($0.control, value) } }

@c(_HIViewGetMinimum)
public func HIViewGetMinimum(_ view: ControlRef?) -> Int32 { find(view)?.view.minimum ?? 0 }
@c(_HIViewSetMinimum)
public func HIViewSetMinimum(_ view: ControlRef?, _ minimum: Int32) -> Int32 { with(view) { $0.view.setMinimum(minimum) } }

@c(_HIViewGetMaximum)
public func HIViewGetMaximum(_ view: ControlRef?) -> Int32 { find(view)?.view.maximum ?? 0 }
@c(_HIViewSetMaximum)
public func HIViewSetMaximum(_ view: ControlRef?, _ maximum: Int32) -> Int32 { with(view) { $0.view.setMaximum(maximum) } }

@c(_HIViewGetViewSize)
public func HIViewGetViewSize(_ view: ControlRef?) -> Int32 { find(view)?.view.viewSize ?? 0 }
@c(_HIViewSetViewSize)
public func HIViewSetViewSize(_ view: ControlRef?, _ size: Int32) -> Int32 { with(view) { $0.view.setViewSize(size) } }

@c(_HIViewGetFeatures)
public func HIViewGetFeatures(_ view: ControlRef?, _ out: UnsafeMutablePointer<UInt64>?) -> Int32 {
    trying(view) { view throws(ViewError) in
        guard let out else { throw .parameter }
        out.pointee = UInt64(view.view.features.rawValue)
    }
}

@c(_HIViewGetAttributes)
public func HIViewGetAttributes(_ view: ControlRef?, _ out: UnsafeMutablePointer<UInt32>?) -> Int32 {
    trying(view) { view throws(ViewError) in
        guard let out else { throw .parameter }
        out.pointee = view.view.attributes.rawValue
    }
}

@c(_HIViewChangeAttributes)
public func HIViewChangeAttributes(_ view: ControlRef?, _ set: UInt32, _ clear: UInt32) -> Int32 {
    trying(view) { view throws(ViewError) in
        try view.view.changeAttributes(set: ViewAttributes(rawValue: set), clear: ViewAttributes(rawValue: clear))
    }
}

// MARK: - Text and images

@c(_HIViewSetText)
public func HIViewSetText(_ view: ControlRef?, _ text: UnsafeMutableRawPointer?) -> Int32 {
    trying(view) { view throws(ViewError) in
        guard let new = characters(of: text) else { throw .parameter }
        _ = carbon_control_set_text(view.control, text)
        view.view.setText(new)
    }
}

@c(_HIViewCopyText)
public func HIViewCopyText(_ view: ControlRef?) -> UnsafeMutableRawPointer? {
    guard let view = find(view) else { return nil }
    return carbon_control_copy_text(view.control) ?? makeCFString(view.view.text)
}

private func setTextLayout(_ view: ControlRef?, _ alignment: Int32, _ truncation: Int32) -> Int32 {
    guard let view = find(view) else { return noView }
    guard ControlClass.of(view.control).hasTextLayout else { return dataNotSupported }
    _ = carbon_control_set_flush(view.control, alignment, truncation)
    return 0
}

@c(_HIViewSetTextHorizontalFlush)
public func HIViewSetTextHorizontalFlush(_ view: ControlRef?, _ part: Int16, _ flush: UInt32) -> Int32 { setTextLayout(view, Int32(truncatingIfNeeded: flush), -1) }

/// AppKit's controls center their text from top to bottom themselves.
@c(_HIViewSetTextVerticalFlush)
public func HIViewSetTextVerticalFlush(_ view: ControlRef?, _ part: Int16, _ flush: UInt32) -> Int32 { setTextLayout(view, -1, -1) }

@c(_HIViewSetTextTruncation)
public func HIViewSetTextTruncation(_ view: ControlRef?, _ part: Int16, _ truncation: UInt32) -> Int32 { setTextLayout(view, -1, Int32(truncatingIfNeeded: truncation)) }

@c(_HIViewSetTextFont)
public func HIViewSetTextFont(_ view: ControlRef?, _ part: Int16, _ font: UnsafeMutableRawPointer?) -> Int32 {
    guard let view = find(view) else { return noView }
    return carbon_control_set_font(view.control, font) ? 0 : dataNotSupported
}

/// Mac OS X 10.5.8 answers paramErr for each of its own controls and for a
/// program's.
@c(_HIViewGetThemeTextInfo)
public func HIViewGetThemeTextInfo(_ view: ControlRef?, _ part: Int16, _ version: UInt32, _ info: UnsafeMutablePointer<HIThemeTextInfo>?) -> Int32 {
    find(view) == nil ? noView : paramErr
}

/// OSStatus HIViewSetUpTextColor(HIViewRef, CGContextRef).
@c(_HIViewSetUpTextColor)
public func HIViewSetUpTextColor(_ view: ControlRef?, _ context: UnsafeMutableRawPointer?) -> Int32 {
    trying(view) { view throws(ViewError) in
        guard let context else { throw .parameter }
        let shade: CGFloat = view.view.isActive && view.view.isEnabled ? 0 : 0.5
        CoreGraphicsCalls.setFill?(context, shade, shade, shade, 1)
    }
}

/// HIViewContentInfo, packed to 2 bytes: a type, and a pointer or number.
private enum ImageContent {
    static let image: Int16 = 134, cocoaImage: Int16 = 139, icon: Int16 = 132
    static let size = 2 + max(8, MemoryLayout<UnsafeRawPointer>.size)

    static func type(_ info: UnsafeRawPointer) -> Int16 { info.loadUnaligned(as: Int16.self) }
    static func content(_ info: UnsafeRawPointer) -> UnsafeMutableRawPointer? {
        info.loadUnaligned(fromByteOffset: 2, as: UnsafeMutableRawPointer?.self)
    }
    static func isObject(_ type: Int16) -> Bool { type == image || type == cocoaImage }
}

func releaseImage(_ image: (type: Int16, content: UnsafeMutableRawPointer)?) {
    guard let image else { return }
    if ImageContent.isObject(image.type) { releaseObject(image.content) }
    if image.type == ImageContent.icon { _ = ReleaseIconRef(image.content) }
}

private func retainImage(_ type: Int16, _ content: UnsafeMutableRawPointer?) {
    if ImageContent.isObject(type) { retainObject(content) }
    if type == ImageContent.icon, let content { _ = AcquireIconRef(content) }
}

@c(_HIViewSetImageContent)
public func HIViewSetImageContent(_ view: ControlRef?, _ part: Int16, _ info: UnsafeRawPointer?) -> Int32 {
    guard let view = find(view) else { return noView }
    guard let info else { return paramErr }
    guard view.control.pointee.kind == code("butn") || view.control.pointee.kind == code("imag") else { return dataNotSupported }
    let type = ImageContent.type(info), content = ImageContent.content(info)
    if type != 0 { retainImage(type, content) }
    releaseImage(view.image)
    view.image = type == 0 ? nil : content.map { (type, $0) }
    _ = carbon_control_set_image(view.control, ImageContent.isObject(type) ? content : nil, type == ImageContent.cocoaImage)
    return 0
}

@c(_HIViewCopyImageContentWithSize)
public func HIViewCopyImageContentWithSize(_ view: ControlRef?, _ part: Int16, _ size: UInt, _ out: UnsafeMutableRawPointer?) -> Int32 {
    guard let view = find(view) else { return noView }
    guard let out, size >= 2 + MemoryLayout<UnsafeRawPointer>.size, size <= ImageContent.size else { return paramErr }
    guard view.control.pointee.kind == code("butn") || view.control.pointee.kind == code("imag") else { return dataNotSupported }
    out.initializeMemory(as: UInt8.self, repeating: 0, count: Int(size))
    out.storeBytes(of: view.image?.type ?? 0, as: Int16.self)
    if let image = view.image {
        retainImage(image.type, image.content)
        out.storeBytes(of: image.content, toByteOffset: 2, as: UnsafeMutableRawPointer.self)
    }
    return 0
}

@c(_HIViewRetainImageContent)
public func HIViewRetainImageContent(_ info: UnsafeRawPointer?) {
    if let info { retainImage(ImageContent.type(info), ImageContent.content(info)) }
}

@c(_HIViewReleaseImageContent)
public func HIViewReleaseImageContent(_ info: UnsafeMutableRawPointer?) {
    guard let info, let content = ImageContent.content(info) else { return }
    releaseImage((ImageContent.type(info), content))
}

@c(_HIViewDrawCGImage)
public func HIViewDrawCGImage(_ context: UnsafeMutableRawPointer?, _ bounds: UnsafePointer<HIRect>?, _ image: UnsafeMutableRawPointer?) -> Int32 {
    guard context != nil, bounds != nil, image != nil else { return paramErr }
    carbon_image_draw(context, bounds, image)
    return 0
}

@c(_HIViewDrawNSImage)
public func HIViewDrawNSImage(_ context: UnsafeMutableRawPointer?, _ bounds: UnsafePointer<HIRect>?, _ image: UnsafeMutableRawPointer?) -> Int32 {
    guard context != nil, bounds != nil, let image, let drawn = carbon_image_from_nsimage(image) else { return paramErr }
    carbon_image_draw(context, bounds, drawn)
    return 0
}

/// OSStatus HICreateTransformedCGImage(CGImageRef, OptionBits, CGImageRef *):
/// an image as a disabled control has it, or a selected one.
@c(_HICreateTransformedCGImage)
public func HICreateTransformedCGImage(_ image: UnsafeMutableRawPointer?, _ transform: UInt32, _ out: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard let image, let out else { return paramErr }
    if transform == 0 {
        retainObject(image)
        out.pointee = image
    } else {
        out.pointee = carbon_image_transformed(image, transform & 1 != 0, transform & 0x4000 != 0)
    }
    return out.pointee == nil ? -108 : 0
}

/// OSStatus HIViewCreateOffscreenImage(HIViewRef, OptionBits, HIRect *,
/// CGImageRef *): the view and those in it, where the program's ones draw.
@c(_HIViewCreateOffscreenImage)
public func HIViewCreateOffscreenImage(_ view: ControlRef?, _ options: UInt32, _ frame: UnsafeMutablePointer<HIRect>?,
                                       _ out: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard let top = find(view) else { return noView }
    guard let out else { return paramErr }
    let size = top.view.frame.size
    frame?.pointee = HIRect(ViewRect(origin: .zero, size: size))
    out.pointee = nil
    let width = Int32(size.width.rounded(.up)), height = Int32(size.height.rounded(.up))
    guard width > 0, height > 0, let context = carbon_image_context(width, height) else { return paramErr }
    let corner = top.control.pointee.bounds
    func draw(_ view: View) {
        guard let each = ControlView.of(view), view.isVisibleItself || view === top.view else { return }
        var place = each.control.pointee.bounds
        place = Rect(top: place.top - corner.top, left: place.left - corner.left, bottom: place.bottom - corner.top, right: place.right - corner.left)
        if each.isCustom, let owner = each.owner {
            carbon_draw_control_event(owner, each.control.pointee.target, each.control, place, each.control.pointee.origin, nil, context)
        } else {
            carbon_control_draw_image(each.control, context, &place)
        }
        for subview in view.subviews.reversed() { draw(subview) }
    }
    draw(top.view)
    out.pointee = carbon_image_finish(context)
    return out.pointee == nil ? -108 : 0
}

// MARK: - Place

@c(_HIViewGetBounds)
public func HIViewGetBounds(_ view: ControlRef?, _ out: UnsafeMutablePointer<HIRect>?) -> Int32 {
    trying(view) { view throws(ViewError) in
        guard let out else { throw .parameter }
        out.pointee = HIRect(view.view.bounds)
    }
}

@c(_HIViewGetFrame)
public func HIViewGetFrame(_ view: ControlRef?, _ out: UnsafeMutablePointer<HIRect>?) -> Int32 {
    trying(view) { view throws(ViewError) in
        guard let out else { throw .parameter }
        out.pointee = HIRect(view.view.frame)
    }
}

@c(_HIViewSetFrame)
public func HIViewSetFrame(_ view: ControlRef?, _ frame: UnsafePointer<HIRect>?) -> Int32 {
    trying(view) { view throws(ViewError) in
        guard let frame else { throw .parameter }
        view.view.setFrame(ViewRect(frame.pointee))
    }
}

@DarwinC("_HIViewMoveBy")
public func HIViewMoveBy(_ view: ControlRef?, _ dx: CGFloat, _ dy: CGFloat) -> Int32 {
    with(view) { $0.view.move(by: ViewPoint(x: Double(dx), y: Double(dy))) }
}

@DarwinC("_HIViewPlaceInSuperviewAt")
public func HIViewPlaceInSuperviewAt(_ view: ControlRef?, _ x: CGFloat, _ y: CGFloat) -> Int32 {
    with(view) { $0.view.place(at: ViewPoint(x: Double(x), y: Double(y))) }
}

/// What is in the view moves, though no view is told it has.
@DarwinC("_HIViewSetBoundsOrigin")
public func HIViewSetBoundsOrigin(_ view: ControlRef?, _ x: CGFloat, _ y: CGFloat) -> Int32 {
    with(view) { view in
        view.view.setBoundsOrigin(ViewPoint(x: Double(x), y: Double(y)))
        view.placeAll()
    }
}

@c(_HIViewGetOptimalBounds)
public func HIViewGetOptimalBounds(_ view: ControlRef?, _ out: UnsafeMutablePointer<HIRect>?, _ baseline: UnsafeMutablePointer<CGFloat>?) -> Int32 {
    with(view) { view in
        var bounds = HIRect(view.view.defaultOptimalBounds), offset: CGFloat = 0
        let name = code("cobn"), baselineName = code("cobo"), type = MemoryLayout<CGFloat>.size == 8 ? code("doub") : code("sing")
        var width: Int32 = 0, height: Int32 = 0, under: Int32 = 0
        if view.isCustom, !carbon_target_is_idle(view.control.pointee.target) {
            let event = ViewEvent(1003, to: view.control)
            event.put(name, code("hirc"), bounds)
            event.put(baselineName, type, offset)
            if event.send(to: view.control) == 0 {
                bounds = event.take(name, code("hirc"), bounds) ?? bounds
                offset = event.take(baselineName, type, offset) ?? offset
            }
        } else if carbon_control_best_size(view.control, &width, &height, &under) {
            bounds.size = HISize(width: CGFloat(width), height: CGFloat(height))
            offset = CGFloat(under)
        }
        out?.pointee = bounds
        baseline?.pointee = offset
    }
}

@c(_HIViewGetSizeConstraints)
public func HIViewGetSizeConstraints(_ view: ControlRef?, _ minimum: UnsafeMutablePointer<HISize>?, _ maximum: UnsafeMutablePointer<HISize>?) -> Int32 {
    guard let view = find(view) else { return noView }
    let event = ViewEvent(105, to: view.control), size = HISize(width: 0, height: 0)
    let result = event.send(to: view.control)
    guard result == 0 else { return result }
    if let value = event.take(code("mnsz"), code("hisz"), size) { minimum?.pointee = value }
    if let value = event.take(code("mxsz"), code("hisz"), size) { maximum?.pointee = value }
    return 0
}

private func offset(_ source: ControlRef?, _ destination: ControlRef?) throws(ViewError) -> ViewPoint {
    try View.offset(from: find(source)?.view, to: find(destination)?.view)
}

@c(_HIViewConvertPoint)
public func HIViewConvertPoint(_ point: UnsafeMutablePointer<HIPoint>?, _ source: ControlRef?, _ destination: ControlRef?) -> Int32 {
    viewStatus { () throws(ViewError) in
        guard let point else { throw .parameter }
        point.pointee = HIPoint(ViewPoint(point.pointee) + (try offset(source, destination)))
    }
}

@c(_HIViewConvertRect)
public func HIViewConvertRect(_ rect: UnsafeMutablePointer<HIRect>?, _ source: ControlRef?, _ destination: ControlRef?) -> Int32 {
    viewStatus { () throws(ViewError) in
        guard let rect else { throw .parameter }
        rect.pointee.origin = HIPoint(ViewPoint(rect.pointee.origin) + (try offset(source, destination)))
    }
}

@c(_HIViewConvertRegion)
public func HIViewConvertRegion(_ region: RgnHandle?, _ source: ControlRef?, _ destination: ControlRef?) -> Int32 {
    viewStatus { () throws(ViewError) in
        guard let region else { throw .parameter }
        let delta = try offset(source, destination)
        Regions.change(region) { $0.offsetBy(dh: Int16(clamping: Int(delta.x.rounded(.down))), dv: Int16(clamping: Int(delta.y.rounded(.down)))) }
    }
}

// MARK: - HIGeometry

/// CGFloat HIGetScaleFactor(void).
@DarwinC("_HIGetScaleFactor")
public func HIGetScaleFactor() -> CGFloat { 1 }

/// kHICoordSpace72DPIGlobal, ScreenPixel, Window and View, with the window or
/// the view.
private func space(_ number: UInt32, _ object: UnsafeMutableRawPointer?) -> ViewSpace? {
    switch number {
    case 1, 2: return .screen
    case 3:
        let window = carbon_window_from(object?.assumingMemoryBound(to: carbon_window.self))
        return WindowViews.made(for: window).map { .window($0.tree) }
    case 4: return ControlView.of(carbon_control_from(object)).map { .view($0.view) }
    default: return nil
    }
}

@c(_HIPointConvert)
public func HIPointConvert(_ point: UnsafeMutablePointer<HIPoint>?, _ from: UInt32, _ source: UnsafeMutableRawPointer?, _ to: UInt32,
                           _ destination: UnsafeMutableRawPointer?) {
    guard let point, let from = space(from, source), let to = space(to, destination) else { return }
    point.pointee = HIPoint(ViewPoint(point.pointee) + ViewSpace.offset(from: from, to: to))
}

@c(_HIRectConvert)
public func HIRectConvert(_ rect: UnsafeMutablePointer<HIRect>?, _ from: UInt32, _ source: UnsafeMutableRawPointer?, _ to: UInt32,
                          _ destination: UnsafeMutableRawPointer?) {
    guard let rect else { return }
    var origin = rect.pointee.origin
    HIPointConvert(&origin, from, source, to, destination)
    rect.pointee.origin = origin
}

/// A size is the same in each space at a scale factor of 1.
@c(_HISizeConvert)
public func HISizeConvert(_ size: UnsafeMutablePointer<HISize>?, _ from: UInt32, _ source: UnsafeMutableRawPointer?, _ to: UInt32,
                          _ destination: UnsafeMutableRawPointer?) {}

// MARK: - Shapes and parts

/// Nothing is kept of a view's shape, so there is nothing to ask it for again.
@c(_HIViewReshapeStructure)
public func HIViewReshapeStructure(_ view: ControlRef?) -> Int32 { with(view) { $0.mustDraw() } }

@c(_HIViewRegionChanged)
public func HIViewRegionChanged(_ view: ControlRef?, _ part: Int16) -> Int32 { with(view) { $0.mustDraw() } }

@c(_HIViewCopyShape)
public func HIViewCopyShape(_ view: ControlRef?, _ part: Int16, _ out: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    trying(view) { view throws(ViewError) in
        guard let out else { throw .parameter }
        out.pointee = makeShape(try view.view.shape(of: ViewPart(rawValue: part)))
    }
}

@c(_HIViewGetPartHit)
public func HIViewGetPartHit(_ view: ControlRef?, _ point: UnsafePointer<HIPoint>?, _ out: UnsafeMutablePointer<Int16>?) -> Int32 {
    trying(view) { view throws(ViewError) in
        guard let point, let out else { throw .parameter }
        out.pointee = view.view.part(at: ViewPoint(point.pointee)).rawValue
    }
}

@c(_HIViewGetSubviewHit)
public func HIViewGetSubviewHit(_ view: ControlRef?, _ point: UnsafePointer<HIPoint>?, _ deep: UInt8, _ out: UnsafeMutablePointer<ControlRef?>?) -> Int32 {
    trying(view) { view throws(ViewError) in
        guard let point, let out else { throw .parameter }
        out.pointee = control(view.view.subview(at: ViewPoint(point.pointee), deep: deep != 0))
    }
}

// MARK: - Drawing

private func region(of shape: UnsafeRawPointer?) -> RgnHandle? {
    guard let region = Regions.make(Graphite2D.Region()) else { return nil }
    if HIShapeGetAsQDRgn(shape, region) == 0 { return region }
    carbon_region_dispose(region)
    return nil
}

@c(_HIViewGetNeedsDisplay)
public func HIViewGetNeedsDisplay(_ view: ControlRef?) -> UInt8 { find(view)?.view.needsDisplay == true ? 1 : 0 }

@c(_HIViewSetNeedsDisplayInShape)
public func HIViewSetNeedsDisplayInShape(_ view: ControlRef?, _ shape: UnsafeRawPointer?, _ needs: UInt8) -> Int32 {
    guard let view = find(view) else { return noView }
    guard let area = region(of: shape) else { return paramErr }
    defer { carbon_region_dispose(area) }
    return carbon_HIViewSetNeedsDisplayInRegion(view.control, area, needs)
}

/// The shape is in the view's coordinates. Its part of it is marked, and that
/// of each view in it.
@c(_HIViewSetSubviewsNeedDisplayInShape)
public func HIViewSetSubviewsNeedDisplayInShape(_ view: ControlRef?, _ shape: UnsafeRawPointer?, _ needs: UInt8) -> Int32 {
    guard let view = find(view) else { return noView }
    guard let area = region(of: shape) else { return paramErr }
    defer { carbon_region_dispose(area) }
    for subview in view.view.descendants {
        guard let each = ControlView.of(subview), let delta = try? View.offset(from: view.view, to: subview) else { continue }
        let part = Regions.load(area).offsetBy(dh: Int16(clamping: Int(delta.x.rounded(.down))), dv: Int16(clamping: Int(delta.y.rounded(.down))))
        let handle = Regions.make(part)
        _ = carbon_HIViewSetNeedsDisplayInRegion(each.control, handle, needs)
        carbon_region_dispose(handle)
    }
    return 0
}

/// OSStatus HIViewRender(HIViewRef): draws now what has to be in its window.
@c(_HIViewRender)
public func HIViewRender(_ view: ControlRef?) -> Int32 {
    with(view) { view in
        guard let tree = view.view.tree else { return }
        tree.render(view.view)
        carbon_present_views()
    }
}

@c(_HIViewSetDrawingEnabled)
public func HIViewSetDrawingEnabled(_ view: ControlRef?, _ enabled: UInt8) -> Int32 { with(view) { $0.view.setDrawingEnabled(enabled != 0) } }

@c(_HIViewIsDrawingEnabled)
public func HIViewIsDrawingEnabled(_ view: ControlRef?) -> UInt8 { find(view)?.view.isDrawingEnabled == true ? 1 : 0 }

/// OSStatus HIViewScrollRect(HIViewRef, const HIRect *, CGFloat, CGFloat):
/// all of what scrolls is drawn where it goes.
@DarwinC("_HIViewScrollRect")
public func HIViewScrollRect(_ view: ControlRef?, _ rect: UnsafePointer<HIRect>?, _ dx: CGFloat, _ dy: CGFloat) -> Int32 {
    with(view) { view in
        let area = Regions.make(Graphite2D.Region(rect: GraphiteCore.Rect(rect?.pointee ?? HIRect(view.view.bounds))))
        _ = carbon_HIViewSetNeedsDisplayInRegion(view.control, area, 1)
        carbon_region_dispose(area)
    }
}

// MARK: - Focus

private let shiftKey: UInt32 = 0x200

private func advance(_ view: ControlRef?, _ modifiers: UInt32, wraps: Bool) -> Int32 {
    trying(view) { view throws(ViewError) in
        guard let tree = view.view.tree else { throw .couldntSetFocus }
        _ = carbon_window_focus(view.owner)
        try tree.advanceFocus(in: view.view, backward: modifiers & shiftKey != 0, wraps: wraps)
    }
}

@c(_HIViewAdvanceFocus)
public func HIViewAdvanceFocus(_ view: ControlRef?, _ modifiers: UInt16) -> Int32 { advance(view, UInt32(modifiers), wraps: true) }

/// The options are kHIViewFocusOnAnyControl or Traditionally, not both, and
/// WithoutWrapping.
@c(_HIViewAdvanceFocusWithOptions)
public func HIViewAdvanceFocusWithOptions(_ view: ControlRef?, _ modifiers: UInt32, _ options: UInt32) -> Int32 {
    guard options < 7, options & 3 != 3 else { return find(view) == nil ? noView : paramErr }
    return advance(view, modifiers, wraps: options & 4 == 0)
}

@c(_HIViewGetFocusPart)
public func HIViewGetFocusPart(_ view: ControlRef?, _ out: UnsafeMutablePointer<Int16>?) -> Int32 {
    trying(view) { view throws(ViewError) in
        guard let out else { throw .parameter }
        _ = carbon_window_focus(view.owner)
        out.pointee = view.view.tree?.focusPart(of: view.view).rawValue ?? 0
    }
}

@c(_HIViewSubtreeContainsFocus)
public func HIViewSubtreeContainsFocus(_ view: ControlRef?) -> UInt8 {
    guard let view = find(view) else { return 0 }
    _ = carbon_window_focus(view.owner)
    return view.view.tree?.containsFocus(view.view) == true ? 1 : 0
}

@c(_HIViewSetNextFocus)
public func HIViewSetNextFocus(_ view: ControlRef?, _ next: ControlRef?) -> Int32 {
    trying(view) { view throws(ViewError) in try view.view.setNextFocus(find(next)?.view) }
}

@c(_HIViewSetFirstSubViewFocus)
public func HIViewSetFirstSubViewFocus(_ view: ControlRef?, _ first: ControlRef?) -> Int32 {
    trying(view) { view throws(ViewError) in try view.view.setFirstFocus(find(first)?.view) }
}

@c(_HIViewSetFocus)
public func HIViewSetFocus(_ view: ControlRef?, _ part: Int16, _ options: UInt32) -> Int32 {
    guard let view = find(view) else { return noView }
    return carbon_window_set_focus(view.owner, view.control, part)
}

@c(_HIViewGetFocus)
public func HIViewGetFocus(_ window: WindowRef?, _ view: UnsafeMutablePointer<ControlRef?>?, _ part: UnsafeMutablePointer<Int16>?) -> Int32 {
    guard let window = carbon_window_from(window) else { return -5600 }
    let focus = carbon_window_focus(window)
    view?.pointee = focus
    part?.pointee = WindowViews.of(window)?.tree.focus?.part.rawValue ?? 0
    return 0
}

@c(_HIViewShowsFocus)
public func HIViewShowsFocus(_ view: ControlRef?, _ part: Int16) -> UInt8 {
    guard let view = find(view) else { return 0 }
    return view.view.tree?.showsFocus(view.view, part: ViewPart(rawValue: part)) == true ? 1 : 0
}

// MARK: - Layout

/// HILayoutInfo, packed to 2 bytes: a version, then eight of a view, a kind
/// and a number: the top, left, bottom and right bindings, then the scale and
/// the position along x and y.
private enum LayoutRecord {
    static let pointer = MemoryLayout<UnsafeRawPointer>.size
    static let entry = pointer + 2 + MemoryLayout<CGFloat>.size

    static func load(_ record: UnsafeRawPointer, _ index: Int) -> (view: View?, kind: UInt16, number: Double) {
        let start = record + 4 + index * entry
        let view = start.loadUnaligned(as: ControlRef?.self)
        return (find(view)?.view, start.loadUnaligned(fromByteOffset: pointer, as: UInt16.self),
                Double(start.loadUnaligned(fromByteOffset: pointer + 2, as: CGFloat.self)))
    }

    static func store(_ record: UnsafeMutableRawPointer, _ index: Int, _ view: View?, _ kind: UInt16, _ number: Double) {
        let start = record + 4 + index * entry
        start.storeBytes(of: control(view), as: ControlRef?.self)
        start.storeBytes(of: kind, toByteOffset: pointer, as: UInt16.self)
        start.storeBytes(of: CGFloat(number), toByteOffset: pointer + 2, as: CGFloat.self)
    }
}

@c(_HIViewGetLayoutInfo)
public func HIViewGetLayoutInfo(_ view: ControlRef?, _ info: UnsafeMutableRawPointer?) -> Int32 {
    guard let layout = find(view)?.view.layout, let info else { return paramErr }
    info.storeBytes(of: 0, as: UInt32.self)
    for (index, side) in [layout.top, layout.left, layout.bottom, layout.right].enumerated() {
        LayoutRecord.store(info, index, side.view, side.kind.rawValue, side.offset)
    }
    for (index, scale) in [layout.scaleX, layout.scaleY].enumerated() { LayoutRecord.store(info, 4 + index, scale.view, scale.kind, scale.ratio) }
    for (index, place) in [layout.positionX, layout.positionY].enumerated() {
        LayoutRecord.store(info, 6 + index, place.view, place.kind.rawValue, place.offset)
    }
    return 0
}

@c(_HIViewSetLayoutInfo)
public func HIViewSetLayoutInfo(_ view: ControlRef?, _ info: UnsafeRawPointer?) -> Int32 {
    guard let view = find(view)?.view, let info else { return paramErr }
    func side(_ index: Int) -> SideBinding {
        let record = LayoutRecord.load(info, index)
        return SideBinding(SideBinding.Kind(rawValue: record.kind), to: record.view, offset: record.number)
    }
    func scale(_ index: Int) -> AxisScale {
        let record = LayoutRecord.load(info, index)
        return AxisScale(ratio: record.number, of: record.view, kind: record.kind)
    }
    func position(_ index: Int) -> AxisPosition {
        let record = LayoutRecord.load(info, index)
        return AxisPosition(AxisPosition.Kind(rawValue: record.kind), in: record.view, offset: record.number)
    }
    var layout = ViewLayout()
    layout.top = side(0)
    layout.left = side(1)
    layout.bottom = side(2)
    layout.right = side(3)
    layout.scaleX = scale(4)
    layout.scaleY = scale(5)
    layout.positionX = position(6)
    layout.positionY = position(7)
    view.setLayout(layout)
    return 0
}

@c(_HIViewSuspendLayout)
public func HIViewSuspendLayout(_ view: ControlRef?) -> Int32 { with(view) { $0.view.suspendLayout() } }

@c(_HIViewResumeLayout)
public func HIViewResumeLayout(_ view: ControlRef?) -> Int32 { with(view) { $0.view.resumeLayout() } }

@c(_HIViewIsLayoutActive)
public func HIViewIsLayoutActive(_ view: ControlRef?) -> UInt8 { answer(view, nil, \.isLayoutActive, \.isLayoutActive) }

@c(_HIViewIsLayoutLatentlyActive)
public func HIViewIsLayoutLatentlyActive(_ view: ControlRef?) -> UInt8 { answer(view, nil, \.isLayoutLatentlyActive, \.isLayoutLatentlyActive) }

/// OSStatus HIViewApplyLayout(HIViewRef): a view that is where its layout
/// last put it, as each is, isn't moved.
@c(_HIViewApplyLayout)
public func HIViewApplyLayout(_ view: ControlRef?) -> Int32 { 0 }

// MARK: - The mouse

/// HIViewTrackingAreaRef.
final class TrackingArea {
    weak var view: ControlView?
    let identifier: UInt64
    /// In the view's coordinates; all of it without one.
    var area: Graphite2D.Region?
    var isInside = false

    init(_ view: ControlView, _ identifier: UInt64, _ area: Graphite2D.Region?) {
        self.view = view
        self.identifier = identifier
        self.area = area
    }

    var reference: UnsafeMutableRawPointer { Unmanaged.passUnretained(self).toOpaque() }

    nonisolated(unsafe) static var all: [UnsafeMutableRawPointer: TrackingArea] = [:]

    func contains(_ point: ViewPoint) -> Bool {
        guard let view, view.view.isVisible, view.view.bounds.contains(point) else { return false }
        return area.map { $0.contains(GraphiteCore.Point(HIPoint(point))) } ?? true
    }
}

private func pixels(of shape: UnsafeRawPointer?) -> Graphite2D.Region? {
    guard shape != nil, let handle = region(of: shape) else { return nil }
    defer { carbon_region_dispose(handle) }
    return Regions.load(handle)
}

@c(_HIViewNewTrackingArea)
public func HIViewNewTrackingArea(_ view: ControlRef?, _ shape: UnsafeRawPointer?, _ identifier: UInt64,
                                  _ out: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    with(view) { view in
        let area = TrackingArea(view, identifier, pixels(of: shape))
        view.trackingAreas.append(area)
        TrackingArea.all[area.reference] = area
        out?.pointee = area.reference
    }
}

@c(_HIViewChangeTrackingArea)
public func HIViewChangeTrackingArea(_ reference: UnsafeMutableRawPointer?, _ shape: UnsafeRawPointer?) -> Int32 {
    guard let reference, let area = TrackingArea.all[reference] else { return paramErr }
    area.area = pixels(of: shape)
    return 0
}

@c(_HIViewGetTrackingAreaID)
public func HIViewGetTrackingAreaID(_ reference: UnsafeMutableRawPointer?, _ out: UnsafeMutablePointer<UInt64>?) -> Int32 {
    guard let reference, let area = TrackingArea.all[reference], let out else { return paramErr }
    out.pointee = area.identifier
    return 0
}

@c(_HIViewDisposeTrackingArea)
public func HIViewDisposeTrackingArea(_ reference: UnsafeMutableRawPointer?) -> Int32 {
    guard let reference, let area = TrackingArea.all.removeValue(forKey: reference) else { return paramErr }
    area.view?.trackingAreas.removeAll { $0 === area }
    return 0
}

/// Where a mouse event is in a view's coordinates.
private func place(of event: borrowing MouseEvent, in view: ControlView) -> ViewPoint? {
    guard let tree = view.view.tree, let global = event.global else { return nil }
    return global + ViewSpace.offset(from: .screen, to: tree.isCompositing ? .view(view.view) : .window(tree)) - (tree.isCompositing ? .zero : contentOffset(view))
}

/// Without compositing, views are in the window's content.
private func contentOffset(_ view: ControlView) -> ViewPoint {
    guard let owner = view.owner else { return .zero }
    let place = WindowViews.place(of: owner)
    return place.content.origin - place.structure.origin
}

private struct MouseEvent {
    let pointer: UnsafeMutableRawPointer

    var global: ViewPoint? {
        var point = HIPoint(x: 0, y: 0)
        return carbon_event_take(pointer, code("mloc"), code("hipt"), MemoryLayout<HIPoint>.size, &point) != 0 ? ViewPoint(point) : nil
    }

    var modifiers: UInt32 {
        var keys: UInt32 = 0
        return carbon_event_take(pointer, code("kmod"), code("magn"), 4, &keys) != 0 ? keys : 0
    }

    /// A click and following the mouse both say what the mouse event does: the
    /// window and where in it, the keys, the buttons and how many clicks.
    func copy(to event: borrowing ViewEvent) {
        let details: [(name: StaticString, type: StaticString, size: Int)] = [
            ("wind", "wind", MemoryLayout<WindowRef?>.size), ("wmou", "hipt", MemoryLayout<HIPoint>.size), ("kmod", "magn", 4),
            ("mbtn", "mbtn", 2), ("ccnt", "magn", 4), ("chor", "magn", 4),
        ]
        for detail in details {
            var value: (UInt64, UInt64) = (0, 0)
            guard carbon_event_take(pointer, code(detail.name), code(detail.type), detail.size, &value) != 0 else { continue }
            carbon_event_put(event.pointer, code(detail.name), code(detail.type), detail.size, &value)
        }
    }
}

@c(_HIViewGetViewForMouseEvent)
public func HIViewGetViewForMouseEvent(_ view: ControlRef?, _ event: UnsafeMutableRawPointer?, _ out: UnsafeMutablePointer<ControlRef?>?) -> Int32 {
    guard let view = find(view) else { return noView }
    guard let event, let out else { return paramErr }
    guard let point = place(of: MouseEvent(pointer: event), in: view) else { return paramErr }
    out.pointee = control(view.view.viewForMouse(at: point))
    return 0
}

/// OSStatus HIViewClick(HIViewRef, EventRef): a click in the view: it is sent
/// kEventControlClick, then, unless it does that itself, the mouse is
/// followed and the part it is let go in is chosen.
@c(_HIViewClick)
public func HIViewClick(_ view: ControlRef?, _ event: UnsafeMutableRawPointer?) -> Int32 {
    guard let view = find(view) else { return noView }
    guard let pointer = event else { return paramErr }
    let mouse = MouseEvent(pointer: pointer)
    guard let point = place(of: mouse, in: view) else { return paramErr }
    let target = view.control
    _ = carbon_retain_control(target)
    defer { _ = carbon_release_control(target) }

    let click = ViewEvent(13, to: target)
    if let global = mouse.global { click.put(code("mloc"), code("hipt"), HIPoint(global)) }
    mouse.copy(to: click)
    let result = click.send(to: target)
    guard result == notHandled else { return result }
    guard view.view.isEnabled, view.view.isActive else { return 0 }
    if view.view.features.contains(.getsFocusOnClick) { _ = carbon_window_set_focus(view.owner, target, 1) }

    let track = ViewEvent(51, to: target)
    track.put(code("mloc"), code("hipt"), HIPoint(point))
    mouse.copy(to: track)
    var part: ViewPart = .none
    if track.send(to: target) == 0 {
        part = track.take(ViewEvent.part) ?? .none
    } else if let start = view.contentPoint(point) {
        part = ViewPart(rawValue: carbon_control_track(target, start))
    }
    if part != .none, part.rawValue < 254 { _ = carbon_control_hit(target, part.rawValue, mouse.modifiers) }
    return 0
}

/// OSStatus HIViewSimulateClick(HIViewRef, HIViewPartCode, UInt32,
/// HIViewPartCode *): the part is shown pressed, then is chosen.
@c(_HIViewSimulateClick)
public func HIViewSimulateClick(_ view: ControlRef?, _ part: Int16, _ modifiers: UInt32, _ out: UnsafeMutablePointer<Int16>?) -> Int32 {
    guard let view = find(view) else { return noView }
    out?.pointee = 0
    guard let tree = view.view.tree, tree.isCompositing, view.view.isEnabled, view.view.isActive else { return 0 }
    let target = view.control
    _ = carbon_retain_control(target)
    defer { _ = carbon_release_control(target) }
    carbon_view_set_hilite(target, part)
    tree.render(view.view)
    carbon_present_views()
    carbon_view_set_hilite(target, 0)
    out?.pointee = part
    _ = carbon_control_hit(target, part, modifiers)
    return 0
}

@c @implementation
public func carbon_views_mouse(_ window: WindowRef?, _ event: UnsafeMutableRawPointer?, _ kind: UInt32) {
    guard let views = WindowViews.of(window), let event else { return }
    let mouse = MouseEvent(pointer: event)
    let areas = views.tree.root.descendants.flatMap { ControlView.of($0)?.trackingAreas ?? [] }
    for area in areas {
        guard let view = area.view, let point = place(of: mouse, in: view) else { continue }
        let isInside = area.contains(point)
        guard isInside != area.isInside else { continue }
        area.isInside = isInside
        let told = ViewEvent(isInside ? 23 : 24, to: view.control)
        told.put(code("ctra"), code("ctra"), area.reference)
        told.put(code("kmod"), code("magn"), mouse.modifiers)
        if let global = mouse.global { told.put(code("mloc"), code("hipt"), HIPoint(global)) }
        told.send(to: view.control)
    }
    // kEventMouseDown, in a program's own view.
    guard kind == 1, carbon_window_from(window) != nil, let top = views.content,
          let point = place(of: mouse, in: top), top.view.bounds.contains(point),
          let hit = ControlView.of(top.view.viewForMouse(at: point)), hit.isCustom else { return }
    _ = HIViewClick(hit.control, event)
}

/// What following the mouse gives: where, and what happened to it.
private func followMouse(_ view: ControlView, _ options: UInt32, _ timeout: Double, _ modifiers: UnsafeMutablePointer<UInt32>?,
                         _ result: UnsafeMutablePointer<UInt16>) -> ViewPoint? {
    var global = Point()
    // In global coordinates.
    let port = CGrafPtr(bitPattern: -1)
    guard carbon_TrackMouseLocationWithOptions(port, options, timeout, &global, modifiers, result) == 0 else { return nil }
    let screen = ViewPoint(x: Double(global.h), y: Double(global.v))
    return screen + ViewSpace.offset(from: .screen, to: .view(view.view))
}

/// OSStatus HIViewTrackMouseLocation(HIViewRef, OptionBits, EventTimeout,
/// ItemCount, EventTypeSpec *, HIPoint *, UInt32 *, EventRef *,
/// MouseTrackingResult *): the program's own events don't end it here.
@DarwinC("_HIViewTrackMouseLocation")
public func HIViewTrackMouseLocation(_ view: ControlRef?, _ options: UInt32, _ timeout: Double, _ count: UInt, _ types: UnsafePointer<UInt32>?,
                                     _ point: UnsafeMutablePointer<HIPoint>?, _ modifiers: UnsafeMutablePointer<UInt32>?,
                                     _ event: UnsafeMutablePointer<UnsafeMutableRawPointer?>?, _ result: UnsafeMutablePointer<UInt16>?) -> Int32 {
    guard let view = find(view) else { return noView }
    guard let result else { return paramErr }
    event?.pointee = nil
    guard let place = followMouse(view, options, timeout, modifiers, result) else { return paramErr }
    point?.pointee = HIPoint(place)
    return 0
}

/// OSStatus HIViewTrackMouseShape(HIViewRef, HIShapeRef, Boolean *,
/// OptionBits, EventTimeout, ItemCount, EventTypeSpec *, UInt32 *, EventRef *,
/// MouseTrackingResult *): until the mouse goes in or out of the shape, or
/// something else happens to it.
@DarwinC("_HIViewTrackMouseShape")
public func HIViewTrackMouseShape(_ view: ControlRef?, _ shape: UnsafeRawPointer?, _ wasInside: UnsafeMutablePointer<UInt8>?, _ options: UInt32,
                                  _ timeout: Double, _ count: UInt, _ types: UnsafePointer<UInt32>?, _ modifiers: UnsafeMutablePointer<UInt32>?,
                                  _ event: UnsafeMutablePointer<UnsafeMutableRawPointer?>?, _ result: UnsafeMutablePointer<UInt16>?) -> Int32 {
    guard let view = find(view) else { return noView }
    guard let wasInside, let result else { return paramErr }
    event?.pointee = nil
    let moved: UInt16 = 9, dragged: UInt16 = 5, exited: UInt16 = 3, entered: UInt16 = 4
    let area = TrackingArea(view, 0, pixels(of: shape))
    while true {
        guard let place = followMouse(view, options, timeout, modifiers, result) else { return paramErr }
        guard result.pointee == moved || result.pointee == dragged else { return 0 }
        let isInside = area.contains(place)
        if isInside != (wasInside.pointee != 0) {
            wasInside.pointee = isInside ? 1 : 0
            result.pointee = isInside ? entered : exited
            return 0
        }
    }
}

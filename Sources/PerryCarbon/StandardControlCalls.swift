import CPerryCarbon
import GraphiteCore
import GraphiteViews
import PerryObjCInterop

// The calls that make the standard controls and change them: HIButtonViews.h,
// HIClockView.h, HIComboBox.h, HIContainerViews.h, HIDisclosureViews.h,
// HIImageViews.h, HILittleArrows.h, HIPopupButton.h, HIProgressViews.h,
// HIScrollView.h, HISearchField.h, HISegmentedView.h, HISeparator.h,
// HISlider.h, HITabbedView.h, HITextViews.h, HIWindowViews.h, HICocoaView.h.

public typealias ControlOut = UnsafeMutablePointer<ControlRef?>
public typealias Bounds = UnsafePointer<Rect>
public typealias Text = UnsafeMutableRawPointer

private let paramErr: Int32 = -50, noView: Int32 = -30599, dataNotSupported: Int32 = -30581, memFullErr: Int32 = -108
private let menuNotFound: Int32 = -5620

private func find(_ view: ControlRef?) -> ControlView? { ControlView.of(carbon_control_from(view)) }

private func find(_ view: ControlRef?, _ kind: UInt32) -> ControlView? {
    guard let view = find(view), view.kind == kind else { return nil }
    return view
}

/// Does something with a view of a kind: the error for none, and for one of
/// another kind.
private func with(_ view: ControlRef?, _ kind: UInt32, _ body: (ControlView) -> Int32) -> Int32 {
    guard let view = find(view) else { return noView }
    return view.kind == kind ? body(view) : paramErr
}

/// Makes a control in a window, or in none: from Mac OS X 10.3 a window
/// needn't be given.
private func make(_ window: WindowRef?, _ bounds: Bounds?, _ out: ControlOut?, _ kind: UInt32, _ view: UnsafeMutableRawPointer? = nil,
                  _ body: (ControlView) -> Void = { _ in }) -> Int32 {
    guard let out, let bounds, window == nil || carbon_window_from(window) != nil else { return paramErr }
    guard let content = view ?? carbon_standard_view(kind), let made = carbon_control_create(window, bounds, content, kind),
          let view = ControlView.of(made) else { return memFullErr }
    body(view)
    _ = view.showValue()
    out.pointee = made
    return 0
}

/// Makes a view, which is in no window and hidden until a program shows it.
private func make(_ bounds: UnsafePointer<HIRect>?, _ out: ControlOut?, _ kind: UInt32, _ body: (ControlView) -> Void) -> Int32 {
    guard let out else { return paramErr }
    guard let content = carbon_standard_view(kind), let made = carbon_control_create(nil, nil, content, kind),
          let view = ControlView.of(made) else { return memFullErr }
    if let bounds { view.view.setFrame(ViewRect(bounds.pointee)) }
    body(view)
    _ = view.showValue()
    out.pointee = made
    return 0
}

private extension ControlView {
    func setRange(_ minimum: Int32, _ maximum: Int32, _ value: Int32) {
        carbon_view_set_minimum(control, minimum)
        carbon_view_set_maximum(control, maximum)
        carbon_SetControl32BitValue(control, value)
    }
}

private func setData<Value>(_ control: ControlRef?, _ tag: StaticString, _ value: Value) -> Int16 {
    withUnsafeBytes(of: value) { carbon_SetControlData(control, 0, code(tag), $0.count, $0.baseAddress) }
}

private func getData<Value>(_ control: ControlRef?, _ tag: StaticString, _ out: UnsafeMutablePointer<Value>?) -> Int16 {
    guard let out else { return Int16(paramErr) }
    return carbon_GetControlData(control, 0, code(tag), MemoryLayout<Value>.size, out, nil)
}

/// ControlButtonContentInfo's size, packed to 2 bytes.
private let contentSize = 2 + MemoryLayout<UnsafeRawPointer>.size

// MARK: - Buttons

@c(_CreatePushButtonWithIconControl)
public func CreatePushButtonWithIconControl(_ window: WindowRef?, _ bounds: Bounds?, _ title: Text?, _ icon: UnsafeRawPointer?, _ alignment: UInt16,
                                            _ out: ControlOut?) -> Int32 {
    make(window, bounds, out, StandardKind.button, carbon_button_view(title, 0, window, 0)) { view in
        view.control.pointee.procID = alignment == 7 ? 375 : 374
        view.setNumber("cpia", Int32(alignment))
        if let icon { view.setImage(icon) }
    }
}

@c(_CreateRadioButtonControl)
public func CreateRadioButtonControl(_ window: WindowRef?, _ bounds: Bounds?, _ title: Text?, _ value: Int32, _ toggles: UInt8, _ out: ControlOut?) -> Int32 {
    make(window, bounds, out, StandardKind.radio, carbon_choice_view(title, true)) { view in
        view.standard.autoToggles = toggles != 0
        carbon_SetControl32BitValue(view.control, value)
    }
}

/// The radio buttons put in it are its, and its value is the number of the
/// one chosen.
@c(_CreateRadioGroupControl)
public func CreateRadioGroupControl(_ window: WindowRef?, _ bounds: Bounds?, _ out: ControlOut?) -> Int32 {
    make(window, bounds, out, StandardKind.radioGroup) { $0.setRange(0, Int32(Int16.max), 0) }
}

@c(_CreateBevelButtonControl)
public func CreateBevelButtonControl(_ window: WindowRef?, _ bounds: Bounds?, _ title: Text?, _ thickness: UInt16, _ behavior: UInt16,
                                     _ content: UnsafeRawPointer?, _ menuID: Int16, _ menuBehavior: UInt16, _ menuPlacement: UInt16,
                                     _ out: ControlOut?) -> Int32 {
    let menu = menuID == 0 ? nil : carbon_menu_numbered(menuID)
    if menuID != 0, menu == nil { return menuNotFound }
    return make(window, bounds, out, StandardKind.bevel) { view in
        view.control.pointee.procID = 32 + Int16(thickness & 3) + Int16(menuPlacement & 4)
        view.standard.setMenu(menu)
        view.setNumber("bebk", Int32(behavior | menuBehavior))
        view.setNumber("mult", menuBehavior & 0x4000 != 0 ? 1 : 0)
        view.setRange(0, 1, 0)
        _ = carbon_control_set_text(view.control, title)
        carbon_view_title_changed(view.control)
        if let content { view.setImage(content) }
        view.showTag(code("tplc"))
    }
}

@c(_GetBevelButtonMenuValue) public func GetBevelButtonMenuValue(_ button: ControlRef?, _ out: UnsafeMutablePointer<UInt16>?) -> Int16 { getData(button, "mval", out) }
@c(_SetBevelButtonMenuValue) public func SetBevelButtonMenuValue(_ button: ControlRef?, _ value: UInt16) -> Int16 { setData(button, "mval", value) }

@c(_GetBevelButtonMenuHandle)
public func GetBevelButtonMenuHandle(_ button: ControlRef?, _ out: UnsafeMutablePointer<CarbonMenu?>?) -> Int16 { getData(button, "mhnd", out) }

@c(_GetBevelButtonContentInfo)
public func GetBevelButtonContentInfo(_ button: ControlRef?, _ out: UnsafeMutableRawPointer?) -> Int16 { getContent(button, out) }

@c(_SetBevelButtonContentInfo)
public func SetBevelButtonContentInfo(_ button: ControlRef?, _ content: UnsafeRawPointer?) -> Int16 { setContent(button, content) }

private func getContent(_ control: ControlRef?, _ out: UnsafeMutableRawPointer?) -> Int16 {
    guard let out else { return Int16(paramErr) }
    return carbon_GetControlData(control, 0, code("cont"), contentSize, out, nil)
}

private func setContent(_ control: ControlRef?, _ content: UnsafeRawPointer?) -> Int16 {
    guard let content else { return Int16(paramErr) }
    return carbon_SetControlData(control, 0, code("cont"), contentSize, content)
}

@c(_SetBevelButtonTransform) public func SetBevelButtonTransform(_ button: ControlRef?, _ transform: Int16) -> Int16 { setData(button, "tran", transform) }

@c(_SetBevelButtonGraphicAlignment)
public func SetBevelButtonGraphicAlignment(_ button: ControlRef?, _ alignment: Int16, _ across: Int16, _ down: Int16) -> Int16 {
    let status = setData(button, "gali", alignment)
    return status != 0 ? status : setData(button, "goff", Point(v: down, h: across))
}

@c(_SetBevelButtonTextAlignment)
public func SetBevelButtonTextAlignment(_ button: ControlRef?, _ alignment: Int16, _ offset: Int16) -> Int16 {
    let status = setData(button, "tali", alignment)
    return status != 0 ? status : setData(button, "toff", offset)
}

@c(_SetBevelButtonTextPlacement) public func SetBevelButtonTextPlacement(_ button: ControlRef?, _ place: Int16) -> Int16 { setData(button, "tplc", place) }

@c(_CreateRoundButtonControl)
public func CreateRoundButtonControl(_ window: WindowRef?, _ bounds: Bounds?, _ size: Int16, _ content: UnsafeRawPointer?, _ out: ControlOut?) -> Int32 {
    make(window, bounds, out, StandardKind.round) { view in
        view.setNumber("size", Int32(size))
        if let content { view.setImage(content) }
    }
}

// MARK: - Disclosure

@c(_CreateDisclosureButtonControl)
public func CreateDisclosureButtonControl(_ window: WindowRef?, _ bounds: Bounds?, _ value: Int32, _ toggles: UInt8, _ out: ControlOut?) -> Int32 {
    make(window, bounds, out, StandardKind.disclosureButton) { view in
        view.standard.autoToggles = toggles != 0
        view.setRange(0, 1, value)
    }
}

@c(_CreateDisclosureTriangleControl)
public func CreateDisclosureTriangleControl(_ window: WindowRef?, _ bounds: Bounds?, _ orientation: UInt16, _ title: Text?, _ value: Int32,
                                            _ drawsTitle: UInt8, _ toggles: UInt8, _ out: ControlOut?) -> Int32 {
    make(window, bounds, out, StandardKind.triangle) { view in
        view.standard.orientation = orientation
        view.standard.autoToggles = toggles != 0
        view.standard.displaysTitle = drawsTitle != 0
        view.standard.title = characters(of: title) ?? ""
        carbon_view_title_changed(view.control)
        view.setRange(0, 1, value)
    }
}

@c(_SetDisclosureTriangleLastValue)
public func SetDisclosureTriangleLastValue(_ triangle: ControlRef?, _ value: Int16) -> Int16 { setData(triangle, "last", value) }

@c(_HIDisclosureTriangleSetDisplaysTitle)
public func HIDisclosureTriangleSetDisplaysTitle(_ triangle: ControlRef?, _ displays: UInt8) -> Int32 {
    with(triangle, StandardKind.triangle) { view in
        view.standard.displaysTitle = displays != 0
        _ = view.showValue()
        return 0
    }
}

@c(_HIDisclosureTriangleGetDisplaysTitle)
public func HIDisclosureTriangleGetDisplaysTitle(_ triangle: ControlRef?) -> UInt8 {
    find(triangle, StandardKind.triangle)?.standard.displaysTitle == true ? 1 : 0
}

// MARK: - Arrows, sliders and clocks

@c(_CreateLittleArrowsControl)
public func CreateLittleArrowsControl(_ window: WindowRef?, _ bounds: Bounds?, _ value: Int32, _ minimum: Int32, _ maximum: Int32, _ increment: Int32,
                                      _ out: ControlOut?) -> Int32 {
    make(window, bounds, out, StandardKind.littleArrows) { view in
        view.setNumber("incr", increment)
        view.setRange(minimum, maximum, value)
    }
}

@c(_CreatePopupArrowControl)
public func CreatePopupArrowControl(_ window: WindowRef?, _ bounds: Bounds?, _ orientation: UInt16, _ size: UInt16, _ out: ControlOut?) -> Int32 {
    make(window, bounds, out, StandardKind.popupArrow) { view in
        view.standard.orientation = orientation
        view.control.pointee.procID = 192 + Int16(orientation & 3) + (size == 1 ? 4 : 0)
    }
}

@c(_CreateSliderControl)
public func CreateSliderControl(_ window: WindowRef?, _ bounds: Bounds?, _ value: Int32, _ minimum: Int32, _ maximum: Int32, _ orientation: UInt16,
                                _ tickMarks: UInt16, _ isLive: UInt8, _ action: UnsafeMutableRawPointer?, _ out: ControlOut?) -> Int32 {
    make(window, bounds, out, StandardKind.slider) { view in
        carbon_tell_flag(view.control, "setContinuous:", isLive != 0)
        view.control.pointee.action = action
        _ = HISliderSetTickMarkCount(view.control, UInt(tickMarks))
        _ = HISliderSetThumbOrientation(view.control, orientation)
        view.setRange(minimum, maximum, value)
    }
}

@c(_HISliderGetThumbOrientation)
public func HISliderGetThumbOrientation(_ slider: ControlRef?) -> UInt16 { find(slider, StandardKind.slider)?.standard.orientation ?? 0 }

@c(_HISliderSetThumbOrientation)
public func HISliderSetThumbOrientation(_ slider: ControlRef?, _ orientation: UInt16) -> Int32 {
    with(slider, StandardKind.slider) { view in
        guard orientation <= 2 else { return paramErr }
        view.standard.orientation = orientation
        carbon_tell_number(view.control, "setTickMarkPosition:", orientation == 1 ? 1 : 0)
        return 0
    }
}

@c(_HISliderGetTickMarkCount)
public func HISliderGetTickMarkCount(_ slider: ControlRef?) -> UInt { find(slider, StandardKind.slider)?.standard.tickMarks ?? 0 }

@c(_HISliderSetTickMarkCount)
public func HISliderSetTickMarkCount(_ slider: ControlRef?, _ count: UInt) -> Int32 {
    with(slider, StandardKind.slider) { view in
        view.standard.tickMarks = count
        carbon_tell_number(view.control, "setNumberOfTickMarks:", Int(clamping: count))
        return 0
    }
}

@c(_CreateClockControl)
public func CreateClockControl(_ window: WindowRef?, _ bounds: Bounds?, _ type: UInt16, _ flags: UInt32, _ out: ControlOut?) -> Int32 {
    make(window, bounds, out, StandardKind.clock) { view in
        view.standard.clockType = type
        view.standard.isLive = flags & 2 != 0
        view.control.pointee.procID = 240 + Int16(type & 3)
        // NSDatePickerElementFlags: hours and minutes, seconds too, or the
        // month and year, and the day.
        let elements = [0x0C, 0x0E, 0xE0, 0xC0][Int(type & 3)]
        carbon_tell_number(view.control, "setDatePickerElements:", elements)
        if flags & 1 != 0 { carbon_tell_flag(view.control, "setEnabled:", false) }
        view.setClock(nil)
    }
}

// MARK: - Progress and separators

@c(_CreateProgressBarControl)
public func CreateProgressBarControl(_ window: WindowRef?, _ bounds: Bounds?, _ value: Int32, _ minimum: Int32, _ maximum: Int32,
                                     _ isIndeterminate: UInt8, _ out: ControlOut?) -> Int32 {
    make(window, bounds, out, StandardKind.progress) { view in
        view.setRange(minimum, maximum, value)
        view.setNumber("inde", isIndeterminate != 0 ? 1 : 0)
    }
}

@c(_CreateChasingArrowsControl)
public func CreateChasingArrowsControl(_ window: WindowRef?, _ bounds: Bounds?, _ out: ControlOut?) -> Int32 {
    make(window, bounds, out, StandardKind.chasing) { $0.animate(true) }
}

@c(_CreateSeparatorControl)
public func CreateSeparatorControl(_ window: WindowRef?, _ bounds: Bounds?, _ out: ControlOut?) -> Int32 {
    make(window, bounds, out, StandardKind.separator)
}

// MARK: - Pop-up buttons

/// Its title is drawn at its left by carbon_popup_control; out of a window
/// there is nowhere for that yet.
@c(_CreatePopupButtonControl)
public func CreatePopupButtonControl(_ window: WindowRef?, _ bounds: Bounds?, _ title: Text?, _ menuID: Int16, _ isVariable: UInt8, _ titleWidth: Int16,
                                     _ titleJustification: Int16, _ titleStyle: UInt8, _ out: ControlOut?) -> Int32 {
    // -12345 is for a menu that is given later.
    let menu = menuID == -12345 ? nil : carbon_menu_numbered(menuID)
    if menuID != -12345, menu == nil { return menuNotFound }
    if let window, let bounds, let menu, let out {
        guard carbon_window_from(window) != nil else { return paramErr }
        guard let made = carbon_popup_make(window, bounds, menu, title) else { return memFullErr }
        out.pointee = made
        return 0
    }
    return make(window, bounds, out, StandardKind.popup) { view in
        view.setRange(1, Int32(Int16.max), 1)
        if let menu { carbon_popup_set_menu(view.control, menu) }
    }
}

// MARK: - Containers

@c(_CreateCheckGroupBoxControl)
public func CreateCheckGroupBoxControl(_ window: WindowRef?, _ bounds: Bounds?, _ title: Text?, _ value: Int32, _ isPrimary: UInt8, _ toggles: UInt8,
                                       _ out: ControlOut?) -> Int32 {
    make(window, bounds, out, StandardKind.checkGroup) { view in
        view.standard.title = characters(of: title) ?? ""
        view.standard.autoToggles = toggles != 0
        view.control.pointee.procID = isPrimary != 0 ? 161 : 165
        carbon_accessory_add(view.control, title, false, 8)
        carbon_view_title_changed(view.control)
        view.setRange(0, 2, value)
    }
}

@c(_CreatePopupGroupBoxControl)
public func CreatePopupGroupBoxControl(_ window: WindowRef?, _ bounds: Bounds?, _ title: Text?, _ isPrimary: UInt8, _ menuID: Int16, _ isVariable: UInt8,
                                       _ titleWidth: Int16, _ titleJustification: Int16, _ titleStyle: UInt8, _ out: ControlOut?) -> Int32 {
    let menu = menuID == -12345 ? nil : carbon_menu_numbered(menuID)
    if menuID != -12345, menu == nil { return menuNotFound }
    return make(window, bounds, out, StandardKind.popupGroup) { view in
        let text = characters(of: title) ?? ""
        view.standard.title = text
        view.control.pointee.procID = isPrimary != 0 ? 162 : 166
        carbon_tell(view.control, "setTitle:", title)
        carbon_accessory_add(view.control, nil, true, text.isEmpty ? 8 : 16 + Int32(carbon_text_width(text)))
        carbon_view_title_changed(view.control)
        view.standard.setMenu(menu)
        view.menuChanged()
        view.setRange(1, Int32(carbon_menu_count(menu)), 1)
    }
}

@c(_CreatePlacardControl)
public func CreatePlacardControl(_ window: WindowRef?, _ bounds: Bounds?, _ out: ControlOut?) -> Int32 {
    make(window, bounds, out, StandardKind.placard) { carbon_tell_number($0.control, "setTitlePosition:", 0) }
}

@c(_CreateWindowHeaderControl)
public func CreateWindowHeaderControl(_ window: WindowRef?, _ bounds: Bounds?, _ isList: UInt8, _ out: ControlOut?) -> Int32 {
    make(window, bounds, out, StandardKind.header) { view in
        carbon_tell_number(view.control, "setTitlePosition:", 0)
        view.setNumber("islh", isList != 0 ? 1 : 0)
    }
}

// MARK: - Images

@c(_CreateIconControl)
public func CreateIconControl(_ window: WindowRef?, _ bounds: Bounds?, _ content: UnsafeRawPointer?, _ ignoresClicks: UInt8, _ out: ControlOut?) -> Int32 {
    make(window, bounds, out, StandardKind.icon) { view in
        view.control.pointee.procID = ignoresClicks != 0 ? 321 : 320
        if let content { view.setImage(content) }
    }
}

@c(_CreateImageWellControl)
public func CreateImageWellControl(_ window: WindowRef?, _ bounds: Bounds?, _ content: UnsafeRawPointer?, _ out: ControlOut?) -> Int32 {
    make(window, bounds, out, StandardKind.well) { view in
        if let content { view.setImage(content) }
    }
}

@c(_GetImageWellContentInfo) public func GetImageWellContentInfo(_ well: ControlRef?, _ out: UnsafeMutableRawPointer?) -> Int16 { getContent(well, out) }
@c(_SetImageWellContentInfo) public func SetImageWellContentInfo(_ well: ControlRef?, _ content: UnsafeRawPointer?) -> Int16 { setContent(well, content) }
@c(_SetImageWellTransform) public func SetImageWellTransform(_ well: ControlRef?, _ transform: Int16) -> Int16 { setData(well, "tran", transform) }

/// An image view, hidden until the program shows it.
@c(_HIImageViewCreate)
public func HIImageViewCreate(_ image: UnsafeMutableRawPointer?, _ out: ControlOut?) -> Int32 {
    guard let out else { return paramErr }
    guard let made = carbon_control_for_class("com.apple.HIImageView") else { return memFullErr }
    out.pointee = made
    return image == nil ? 0 : HIImageViewSetImage(made, image)
}

@c(_HIImageViewSetImage)
public func HIImageViewSetImage(_ view: ControlRef?, _ image: UnsafeMutableRawPointer?) -> Int32 {
    with(view, StandardKind.image) { view in
        view.setImage(image == nil ? 0 : ImageContent.image, image)
        return 0
    }
}

@c(_HIImageViewSetOpaque)
public func HIImageViewSetOpaque(_ view: ControlRef?, _ isOpaque: UInt8) -> Int32 {
    with(view, StandardKind.image) { view in
        view.standard.isOpaque = isOpaque != 0
        return 0
    }
}

@c(_HIImageViewIsOpaque)
public func HIImageViewIsOpaque(_ view: ControlRef?) -> UInt8 { find(view, StandardKind.image)?.standard.isOpaque == true ? 1 : 0 }

@DarwinC("_HIImageViewSetAlpha")
public func HIImageViewSetAlpha(_ view: ControlRef?, _ alpha: CGFloat) -> Int32 {
    with(view, StandardKind.image) { view in
        view.standard.alpha = alpha
        carbon_tell_float(view.control, "setAlphaValue:", Double(alpha))
        return 0
    }
}

@DarwinC("_HIImageViewGetAlpha")
public func HIImageViewGetAlpha(_ view: ControlRef?) -> CGFloat { find(view, StandardKind.image)?.standard.alpha ?? 0 }

@c(_HIImageViewSetScaleToFit)
public func HIImageViewSetScaleToFit(_ view: ControlRef?, _ scales: UInt8) -> Int32 {
    with(view, StandardKind.image) { view in
        view.standard.scalesToFit = scales != 0
        return 0
    }
}

@c(_HIImageViewGetScaleToFit)
public func HIImageViewGetScaleToFit(_ view: ControlRef?) -> UInt8 { find(view, StandardKind.image)?.standard.scalesToFit == true ? 1 : 0 }

/// Its CGImage, retained for the caller, if that is what it shows.
@c(_HIImageViewCopyImage)
public func HIImageViewCopyImage(_ view: ControlRef?) -> UnsafeMutableRawPointer? {
    guard let image = find(view, StandardKind.image)?.image, image.type == ImageContent.image else { return nil }
    retainObject(image.content)
    return image.content
}

@c(_HIImageViewSetAutoTransform)
public func HIImageViewSetAutoTransform(_ view: ControlRef?, _ options: UInt32) -> Int32 {
    with(view, StandardKind.image) { view in
        view.standard.autoTransform = options
        return 0
    }
}

@c(_HIImageViewGetAutoTransform)
public func HIImageViewGetAutoTransform(_ view: ControlRef?) -> UInt32 { find(view, StandardKind.image)?.standard.autoTransform ?? 0 }

// MARK: - Tabs

private let maximumTabs = 256

@c(_CreateTabsControl)
public func CreateTabsControl(_ window: WindowRef?, _ bounds: Bounds?, _ size: UInt16, _ direction: UInt16, _ count: UInt16,
                              _ entries: UnsafeRawPointer?, _ out: ControlOut?) -> Int32 {
    guard count == 0 || entries != nil else { return paramErr }
    return make(window, bounds, out, StandardKind.tabs) { view in
        view.control.pointee.procID = 128 + Int16(direction & 3) * 2 + (size == 0 ? 0 : 1)
        carbon_tell_number(view.control, "setTabViewType:", [0, 2, 3, 1][Int(direction & 3)])
        carbon_tell_number(view.control, "setControlSize:", size == 1 ? 1 : size == 3 ? 2 : 0)
        // ControlTabEntry: an icon, a name and whether it is enabled, packed
        // to 2 bytes.
        let pointer = MemoryLayout<UnsafeRawPointer>.size
        for index in 0..<Int(count) {
            let entry = entries! + index * (pointer * 2 + 2)
            let name = entry.loadUnaligned(fromByteOffset: pointer, as: UnsafeMutableRawPointer?.self)
            var tab = StandardControl.Tab(name: characters(of: name) ?? "")
            tab.isEnabled = entry.load(fromByteOffset: pointer * 2, as: UInt8.self) != 0
            view.standard.tabs.append(tab)
            carbon_tabs_add(view.control, name)
        }
        view.setRange(count == 0 ? 0 : 1, Int32(count), 1)
    }
}

extension ControlView {
    /// A tab for each number to the control's maximum.
    func maximumChanged() {
        guard kind == StandardKind.tabs else { return }
        let count = min(maximumTabs, max(0, Int(view.maximum)))
        while standard.tabs.count < count {
            standard.tabs.append(StandardControl.Tab(name: ""))
            carbon_tabs_add(control, nil)
        }
        while standard.tabs.count > count {
            standard.tabs.removeLast()
            carbon_tabs_remove_last(control)
        }
    }
}

@c(_GetTabContentRect) public func GetTabContentRect(_ tabs: ControlRef?, _ out: UnsafeMutablePointer<Rect>?) -> Int16 { getData(tabs, "rect", out) }

@c(_SetTabEnabled)
public func SetTabEnabled(_ tabs: ControlRef?, _ tab: Int16, _ isEnabled: UInt8) -> Int16 {
    var flag: UInt8 = isEnabled != 0 ? 1 : 0
    return carbon_SetControlData(tabs, tab, code("enab"), 1, &flag)
}

// MARK: - Segmented views

@c(_HISegmentedViewCreate)
public func HISegmentedViewCreate(_ bounds: UnsafePointer<HIRect>?, _ out: ControlOut?) -> Int32 {
    make(bounds, out, StandardKind.segmented) { view in
        carbon_tell_number(view.control, "setSegmentCount:", 0)
        // Its segments' values are set by what a click in them does, here.
        carbon_tell_number(view.control, "setTrackingMode:", 2)
        view.setRange(0, Int32.max, 0)
    }
}

/// Changes a segment: paramErr for one there isn't.
private func segment(_ view: ControlRef?, _ number: UInt32, _ body: (ControlView, inout Segments.Segment) -> Void) -> Int32 {
    with(view, StandardKind.segmented) { view in
        guard var changed = view.standard.segments[Int(number)] else { return paramErr }
        body(view, &changed)
        view.standard.segments.change(Int(number)) { $0 = changed }
        view.showSegments()
        return 0
    }
}

private func segment(_ view: ControlRef?, _ number: UInt32) -> Segments.Segment? {
    find(view, StandardKind.segmented)?.standard.segments[Int(number)]
}

private extension ControlView {
    func showWidth(ofSegment number: Int) {
        carbon_tell_segment_width(control, width(ofSegment: number) + Self.segmentMargin, number - 1)
    }
}

@c(_HISegmentedViewSetSegmentCount)
public func HISegmentedViewSetSegmentCount(_ view: ControlRef?, _ count: UInt32) -> Int32 {
    with(view, StandardKind.segmented) { view in
        let old = view.standard.segments.count, new = Int(min(count, 4096))
        view.standard.segments.count = new
        for image in view.standard.segmentImages.dropFirst(new) { releaseImage(image) }
        view.standard.segmentImages = Array(view.standard.segmentImages.prefix(new))
        while view.standard.segmentImages.count < new { view.standard.segmentImages.append(nil) }
        carbon_tell_number(view.control, "setSegmentCount:", new)
        if new > old { for number in old + 1...new { view.showWidth(ofSegment: number) } }
        carbon_SetControl32BitValue(view.control, Int32(view.standard.segments.selection))
        return 0
    }
}

@c(_HISegmentedViewGetSegmentCount)
public func HISegmentedViewGetSegmentCount(_ view: ControlRef?) -> UInt32 { UInt32(find(view, StandardKind.segmented)?.standard.segments.count ?? 0) }

@c(_HISegmentedViewSetSegmentBehavior)
public func HISegmentedViewSetSegmentBehavior(_ view: ControlRef?, _ number: UInt32, _ behavior: UInt32) -> Int32 {
    guard let behavior = Segments.Behavior(rawValue: behavior) else { return paramErr }
    return segment(view, number) { $1.behavior = behavior }
}

@c(_HISegmentedViewGetSegmentBehavior)
public func HISegmentedViewGetSegmentBehavior(_ view: ControlRef?, _ number: UInt32) -> UInt32 { segment(view, number)?.behavior.rawValue ?? 0 }

@c(_HISegmentedViewChangeSegmentAttributes)
public func HISegmentedViewChangeSegmentAttributes(_ view: ControlRef?, _ number: UInt32, _ set: UInt32, _ clear: UInt32) -> Int32 {
    segment(view, number) { $1.attributes = ($1.attributes | set) & ~clear }
}

@c(_HISegmentedViewGetSegmentAttributes)
public func HISegmentedViewGetSegmentAttributes(_ view: ControlRef?, _ number: UInt32) -> UInt32 { segment(view, number)?.attributes ?? 0 }

@c(_HISegmentedViewSetSegmentValue)
public func HISegmentedViewSetSegmentValue(_ view: ControlRef?, _ number: UInt32, _ value: Int32) -> Int32 {
    with(view, StandardKind.segmented) { view in
        guard view.standard.segments.setValue(value, of: Int(number)) else { return paramErr }
        view.showSegments()
        carbon_view_set_value(view.control, Int32(view.standard.segments.selection))
        return 0
    }
}

@c(_HISegmentedViewGetSegmentValue)
public func HISegmentedViewGetSegmentValue(_ view: ControlRef?, _ number: UInt32) -> Int32 { segment(view, number)?.value ?? 0 }

@c(_HISegmentedViewSetSegmentEnabled)
public func HISegmentedViewSetSegmentEnabled(_ view: ControlRef?, _ number: UInt32, _ isEnabled: UInt8) -> Int32 {
    segment(view, number) { $1.isEnabled = isEnabled != 0 }
}

@c(_HISegmentedViewIsSegmentEnabled)
public func HISegmentedViewIsSegmentEnabled(_ view: ControlRef?, _ number: UInt32) -> UInt8 { segment(view, number)?.isEnabled == true ? 1 : 0 }

@c(_HISegmentedViewSetSegmentCommand)
public func HISegmentedViewSetSegmentCommand(_ view: ControlRef?, _ number: UInt32, _ command: UInt32) -> Int32 {
    segment(view, number) { $1.command = command }
}

@c(_HISegmentedViewGetSegmentCommand)
public func HISegmentedViewGetSegmentCommand(_ view: ControlRef?, _ number: UInt32) -> UInt32 { segment(view, number)?.command ?? 0 }

@c(_HISegmentedViewSetSegmentLabel)
public func HISegmentedViewSetSegmentLabel(_ view: ControlRef?, _ number: UInt32, _ label: Text?) -> Int32 {
    let status = segment(view, number) { $1.label = characters(of: label) ?? "" }
    if status == 0, let view = find(view) {
        withCFString(view.standard.segments[Int(number)]?.label ?? "") { carbon_tell_segment(view.control, "setLabel:forSegment:", $0, Int(number) - 1) }
        view.showWidth(ofSegment: Int(number))
    }
    return status
}

@c(_HISegmentedViewCopySegmentLabel)
public func HISegmentedViewCopySegmentLabel(_ view: ControlRef?, _ number: UInt32, _ out: UnsafeMutablePointer<Text?>?) -> Int32 {
    guard let out else { return paramErr }
    out.pointee = nil
    return with(view, StandardKind.segmented) { view in
        guard let segment = view.standard.segments[Int(number)] else { return paramErr }
        // There is nothing to copy where none was set.
        if !segment.label.isEmpty { out.pointee = makeCFString(segment.label) }
        return 0
    }
}

@DarwinC("_HISegmentedViewSetSegmentContentWidth")
public func HISegmentedViewSetSegmentContentWidth(_ view: ControlRef?, _ number: UInt32, _ isAutomatic: UInt8, _ width: CGFloat) -> Int32 {
    let status = segment(view, number) { $1.contentWidth = isAutomatic != 0 ? nil : Double(width) }
    if status == 0 { find(view)?.showWidth(ofSegment: Int(number)) }
    return status
}

@DarwinC("_HISegmentedViewGetSegmentContentWidth")
public func HISegmentedViewGetSegmentContentWidth(_ view: ControlRef?, _ number: UInt32, _ isAutomatic: UnsafeMutablePointer<UInt8>?) -> CGFloat {
    guard let view = find(view, StandardKind.segmented), let segment = view.standard.segments[Int(number)] else { return 0 }
    isAutomatic?.pointee = segment.contentWidth == nil ? 1 : 0
    return CGFloat(view.width(ofSegment: Int(number)))
}

@c(_HISegmentedViewSetSegmentImage)
public func HISegmentedViewSetSegmentImage(_ view: ControlRef?, _ number: UInt32, _ info: UnsafeRawPointer?) -> Int32 {
    with(view, StandardKind.segmented) { view in
        guard view.standard.segments[Int(number)] != nil else { return paramErr }
        let index = Int(number) - 1, type = info.map(ImageContent.type) ?? 0, content = info.flatMap(ImageContent.content)
        guard type == 0 || ImageContent.isObject(type) || type == ImageContent.icon else { return paramErr }
        if type != 0 { retainImage(type, content) }
        releaseImage(view.standard.segmentImages[index])
        view.standard.segmentImages[index] = type == 0 ? nil : content.map { (type, $0) }
        if type == ImageContent.icon, let content {
            let drawn = carbon_image_from_icon(content, 16)
            carbon_tell_segment(view.control, "setImage:forSegment:", carbon_nsimage(drawn, false), index)
            releaseObject(drawn)
        } else {
            let image = type == 0 ? nil : carbon_nsimage(content, type == ImageContent.cocoaImage)
            carbon_tell_segment(view.control, "setImage:forSegment:", image, index)
        }
        view.showWidth(ofSegment: Int(number))
        return 0
    }
}

private func segmentImage(_ view: ControlRef?, _ number: UInt32) -> (type: Int16, content: UnsafeMutableRawPointer)? {
    guard let images = find(view, StandardKind.segmented)?.standard.segmentImages, images.indices.contains(Int(number) - 1) else { return nil }
    return images[Int(number) - 1]
}

@c(_HISegmentedViewGetSegmentImageContentType)
public func HISegmentedViewGetSegmentImageContentType(_ view: ControlRef?, _ number: UInt32) -> Int16 { segmentImage(view, number)?.type ?? 0 }

/// The caller says what type it wants, and gets it retained.
@c(_HISegmentedViewCopySegmentImage)
public func HISegmentedViewCopySegmentImage(_ view: ControlRef?, _ number: UInt32, _ info: UnsafeMutableRawPointer?) -> Int32 {
    guard let info else { return paramErr }
    return with(view, StandardKind.segmented) { view in
        guard view.standard.segments[Int(number)] != nil else { return paramErr }
        guard let image = segmentImage(view.control, number), image.type == ImageContent.type(info) else { return dataNotSupported }
        retainImage(image.type, image.content)
        info.storeBytes(of: image.content, toByteOffset: 2, as: UnsafeMutableRawPointer.self)
        return 0
    }
}

// MARK: - Combo boxes

private extension ControlView {
    /// Puts the whole list in AppKit's again, which has no order of its own.
    func showList() {
        carbon_items_remove_all(control)
        for item in standard.list.items { withCFString(item) { carbon_items_add(control, $0) } }
        carbon_tell_flag(control, "setCompletes:", standard.list.attributes.contains(.completes))
    }
}

@c(_HIComboBoxCreate)
public func HIComboBoxCreate(_ bounds: UnsafePointer<HIRect>?, _ text: Text?, _ style: UnsafeRawPointer?, _ list: UnsafeMutableRawPointer?,
                             _ attributes: UInt32, _ out: ControlOut?) -> Int32 {
    guard bounds != nil else { return paramErr }
    return make(bounds, out, StandardKind.comboBox) { view in
        let items = (0..<carbon_array_count(list)).map { characters(of: carbon_array_item(list, $0)) ?? "" }
        view.standard.list = ComboBoxList(items, attributes: ComboBoxList.Attributes(rawValue: attributes))
        view.showList()
        if text != nil { _ = carbon_control_set_text(view.control, text) }
        if style != nil { _ = carbon_SetControlFontStyle(view.control, style) }
    }
}

private func changeList(_ view: ControlRef?, _ body: (inout ComboBoxList) -> Int32) -> Int32 {
    with(view, StandardKind.comboBox) { view in
        let status = body(&view.standard.list)
        if status == 0 { view.showList() }
        return status
    }
}

@c(_HIComboBoxGetItemCount)
public func HIComboBoxGetItemCount(_ view: ControlRef?) -> UInt { UInt(find(view, StandardKind.comboBox)?.standard.list.items.count ?? 0) }

@c(_HIComboBoxInsertTextItemAtIndex)
public func HIComboBoxInsertTextItemAtIndex(_ view: ControlRef?, _ index: Int, _ text: Text?) -> Int32 {
    guard let text = characters(of: text) else { return paramErr }
    return changeList(view) { list in
        list.insert(text, at: index)
        return 0
    }
}

@c(_HIComboBoxAppendTextItem)
public func HIComboBoxAppendTextItem(_ view: ControlRef?, _ text: Text?, _ out: UnsafeMutablePointer<Int>?) -> Int32 {
    guard let text = characters(of: text) else { return paramErr }
    return changeList(view) { list in
        let index = list.append(text)
        out?.pointee = index
        return 0
    }
}

@c(_HIComboBoxCopyTextItemAtIndex)
public func HIComboBoxCopyTextItemAtIndex(_ view: ControlRef?, _ index: Int, _ out: UnsafeMutablePointer<Text?>?) -> Int32 {
    guard let out else { return paramErr }
    return with(view, StandardKind.comboBox) { view in
        let items = view.standard.list.items
        guard items.indices.contains(index) else { return paramErr }
        out.pointee = makeCFString(items[index])
        return 0
    }
}

@c(_HIComboBoxRemoveItemAtIndex)
public func HIComboBoxRemoveItemAtIndex(_ view: ControlRef?, _ index: Int) -> Int32 { changeList(view) { $0.remove(at: index) ? 0 : paramErr } }

@c(_HIComboBoxChangeAttributes)
public func HIComboBoxChangeAttributes(_ view: ControlRef?, _ set: UInt32, _ clear: UInt32) -> Int32 {
    changeList(view) { list in
        list.change(set: .init(rawValue: set), clear: .init(rawValue: clear))
        return 0
    }
}

@c(_HIComboBoxGetAttributes)
public func HIComboBoxGetAttributes(_ view: ControlRef?, _ out: UnsafeMutablePointer<UInt32>?) -> Int32 {
    guard let out else { return paramErr }
    return with(view, StandardKind.comboBox) { view in
        out.pointee = view.standard.list.attributes.rawValue
        return 0
    }
}

/// AppKit's list is a menu, which is open only while the user chooses from
/// it: no call is made then.
@c(_HIComboBoxIsListVisible) public func HIComboBoxIsListVisible(_ view: ControlRef?) -> UInt8 { 0 }

@c(_HIComboBoxSetListVisible)
public func HIComboBoxSetListVisible(_ view: ControlRef?, _ isVisible: UInt8) -> Int32 { with(view, StandardKind.comboBox) { _ in 0 } }

// MARK: - Search fields

@c(_HISearchFieldCreate)
public func HISearchFieldCreate(_ bounds: UnsafePointer<HIRect>?, _ attributes: UInt32, _ menu: CarbonMenu?, _ description: Text?, _ out: ControlOut?) -> Int32 {
    make(bounds, out, StandardKind.search) { view in
        view.standard.attributes = attributes
        view.standard.setMenu(menu)
        view.standard.descriptiveText = characters(of: description)
        carbon_tell(view.control, "setPlaceholderString:", description)
    }
}

@c(_HISearchFieldSetSearchMenu)
public func HISearchFieldSetSearchMenu(_ view: ControlRef?, _ menu: CarbonMenu?) -> Int32 {
    with(view, StandardKind.search) { view in
        view.standard.setMenu(menu)
        return 0
    }
}

@c(_HISearchFieldGetSearchMenu)
public func HISearchFieldGetSearchMenu(_ view: ControlRef?, _ out: UnsafeMutablePointer<CarbonMenu?>?) -> Int32 {
    guard let out else { return paramErr }
    return with(view, StandardKind.search) { view in
        out.pointee = view.standard.menu
        return 0
    }
}

@c(_HISearchFieldChangeAttributes)
public func HISearchFieldChangeAttributes(_ view: ControlRef?, _ set: UInt32, _ clear: UInt32) -> Int32 {
    with(view, StandardKind.search) { view in
        view.standard.attributes = (view.standard.attributes | set) & ~clear
        return 0
    }
}

@c(_HISearchFieldGetAttributes)
public func HISearchFieldGetAttributes(_ view: ControlRef?, _ out: UnsafeMutablePointer<UInt32>?) -> Int32 {
    guard let out else { return paramErr }
    return with(view, StandardKind.search) { view in
        out.pointee = view.standard.attributes
        return 0
    }
}

@c(_HISearchFieldSetDescriptiveText)
public func HISearchFieldSetDescriptiveText(_ view: ControlRef?, _ text: Text?) -> Int32 {
    with(view, StandardKind.search) { view in
        view.standard.descriptiveText = characters(of: text)
        carbon_tell(view.control, "setPlaceholderString:", text)
        return 0
    }
}

@c(_HISearchFieldCopyDescriptiveText)
public func HISearchFieldCopyDescriptiveText(_ view: ControlRef?, _ out: UnsafeMutablePointer<Text?>?) -> Int32 {
    guard let out else { return paramErr }
    return with(view, StandardKind.search) { view in
        out.pointee = view.standard.descriptiveText.flatMap(makeCFString)
        return 0
    }
}

// MARK: - Scroll views

/// What the view in a scroll view says of itself (kEventScrollableGetInfo).
private func scrollable(_ view: ControlRef?) -> (view: ControlView, extent: ScrollExtent)? {
    let type = code("scrl")
    guard let scroll = find(view, StandardKind.scroll), let content = scroll.view.subviews.lazy.compactMap({ ControlView.of($0) }).first else { return nil }
    let event = ViewEvent(type, 1)
    event.put(ViewEvent.direct, code("ctrl"), content.control)
    guard event.send(to: content.control) == 0 else { return nil }
    let none = HISize(width: 0, height: 0)
    guard let image = event.take(code("imsz"), code("hisz"), none), let seen = event.take(code("vwsz"), code("hisz"), none),
          let origin = event.take(code("orgn"), code("hipt"), HIPoint(x: 0, y: 0)) else { return nil }
    let line = event.take(code("lnsz"), code("hisz"), none) ?? none
    func size(_ size: HISize) -> ViewSize { ViewSize(width: Double(size.width), height: Double(size.height)) }
    return (content, ScrollExtent(image: size(image), view: size(seen), line: size(line), origin: ViewPoint(origin)))
}

@c(_HIScrollViewSetScrollBarAutoHide)
public func HIScrollViewSetScrollBarAutoHide(_ view: ControlRef?, _ hides: UInt8) -> Int32 {
    with(view, StandardKind.scroll) { view in
        view.standard.autoHides = hides != 0
        return 0
    }
}

@c(_HIScrollViewGetScrollBarAutoHide)
public func HIScrollViewGetScrollBarAutoHide(_ view: ControlRef?) -> UInt8 { find(view, StandardKind.scroll)?.standard.autoHides == true ? 1 : 0 }

@c(_HIScrollViewNavigate)
public func HIScrollViewNavigate(_ view: ControlRef?, _ action: UInt32) -> Int32 {
    with(view, StandardKind.scroll) { view in
        guard let (content, extent) = scrollable(view.control) else { return 0 }
        let place = extent.origin(after: ScrollExtent.Action(rawValue: action))
        guard place != extent.origin else { return 0 }
        let event = ViewEvent(code("scrl"), 10)
        event.put(ViewEvent.direct, code("ctrl"), content.control)
        event.put(code("orgn"), code("hipt"), HIPoint(place))
        event.send(to: content.control)
        return 0
    }
}

@c(_HIScrollViewCanNavigate)
public func HIScrollViewCanNavigate(_ view: ControlRef?, _ action: UInt32) -> UInt8 {
    scrollable(view)?.extent.canNavigate(ScrollExtent.Action(rawValue: action)) == true ? 1 : 0
}

// MARK: - Text

@c(_HITextViewCreate)
public func HITextViewCreate(_ bounds: UnsafePointer<HIRect>?, _ options: UInt32, _ frameOptions: UInt32, _ out: ControlOut?) -> Int32 {
    guard let out else { return paramErr }
    var place = bounds.map { Rect(ViewRect($0.pointee).pixels) } ?? Rect(), made: ControlRef?
    guard let object = carbon_text_view_make(&place, frameOptions, &made), let view = ControlView.of(made) else { return memFullErr }
    view.standard.text = object
    view.view.setVisible(false)
    out.pointee = made
    return 0
}

@c(_HITextViewGetTXNObject)
public func HITextViewGetTXNObject(_ view: ControlRef?) -> UnsafeMutableRawPointer? { find(view, code("hitx"))?.standard.text }

@c(_HITextViewSetBackgroundColor)
public func HITextViewSetBackgroundColor(_ view: ControlRef?, _ color: UnsafeMutableRawPointer?) -> Int32 {
    with(view, code("hitx")) { view in
        view.standard.setBackground(color)
        carbon_text_view_set_background(view.standard.text, color)
        return 0
    }
}

@c(_HITextViewCopyBackgroundColor)
public func HITextViewCopyBackgroundColor(_ view: ControlRef?, _ out: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard let out else { return paramErr }
    return with(view, code("hitx")) { view in
        retainObject(view.standard.background)
        out.pointee = view.standard.background
        return 0
    }
}

/// OSStatus GetTextAndEncodingFromCFString(CFStringRef, BytePtr, ByteCount,
/// ByteCount *, TextEncoding *): in Mac Roman, as much as there is room for.
@c(_GetTextAndEncodingFromCFString)
public func GetTextAndEncodingFromCFString(_ string: Text?, _ text: UnsafeMutablePointer<UInt8>?, _ room: UInt, _ length: UnsafeMutablePointer<UInt>?,
                                           _ encoding: UnsafeMutablePointer<UInt32>?) -> Int32 {
    guard let string = characters(of: string), let text else { return paramErr }
    let bytes = MacRoman.encode(string) ?? string.unicodeScalars.map { MacRoman.encode(String($0))?.first ?? UInt8(ascii: "?") }
    let count = min(Int(clamping: room), bytes.count)
    for index in 0..<count { text[index] = bytes[index] }
    length?.pointee = UInt(count)
    encoding?.pointee = 0
    return 0
}

// MARK: - The rest

/// No view is made for a menu here, so none has one.
@c(_HIMenuViewGetMenu) public func HIMenuViewGetMenu(_ view: ControlRef?) -> CarbonMenu? { nil }

@c(_HIGrowBoxViewSetTransparent)
public func HIGrowBoxViewSetTransparent(_ view: ControlRef?, _ isTransparent: UInt8) -> Int32 {
    with(view, code("grow")) { view in
        view.standard.isOpaque = isTransparent == 0
        return 0
    }
}

@c(_HIGrowBoxViewIsTransparent)
public func HIGrowBoxViewIsTransparent(_ view: ControlRef?) -> UInt8 {
    guard let view = find(view, code("grow")) else { return 0 }
    return view.standard.isOpaque ? 0 : 1
}

/// OSStatus HICocoaViewCreate(NSView *, OptionBits, HIViewRef *): the view is
/// what AppKit shows where the control is.
@c(_HICocoaViewCreate)
public func HICocoaViewCreate(_ view: UnsafeMutableRawPointer?, _ options: UInt32, _ out: ControlOut?) -> Int32 {
    guard options == 0 else { return paramErr }
    return make(nil as UnsafePointer<HIRect>?, out, code("hins")) { made in
        if view != nil { _ = HICocoaViewSetView(made.control, view) }
    }
}

@c(_HICocoaViewGetView)
public func HICocoaViewGetView(_ view: ControlRef?) -> UnsafeMutableRawPointer? {
    guard let view = find(view, code("hins")), view.standard.hasCocoaView else { return nil }
    return view.control.pointee.view
}

@c(_HICocoaViewSetView)
public func HICocoaViewSetView(_ view: ControlRef?, _ cocoa: UnsafeMutableRawPointer?) -> Int32 {
    with(view, code("hins")) { view in
        view.standard.hasCocoaView = cocoa != nil
        carbon_control_replace_view(view.control, cocoa)
        view.showState()
        return 0
    }
}

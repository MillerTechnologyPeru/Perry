import CPerryCarbon
import Glibc
import GraphiteViews
import PerryObjCInterop

// What the standard controls do beyond being views of AppKit's: the state
// each keeps, what its tags of GetControlData and SetControlData are, its
// parts, and what a click in one changes. standard.c has their AppKit views,
// and StandardControlCalls.swift the calls that make and change them.

private let notHandled: Int16 = -9874, paramErr: Int16 = -50, sizeMismatch: Int16 = -30597

/// A pointer to a menu, MenuRef.
public typealias CarbonMenu = UnsafeMutableRawPointer

/// What a standard control keeps besides its view's state.
final class StandardControl {

    struct Tab {
        var name: String
        var isEnabled = true
        var icon: Int16 = 0
    }

    /// The values of its tags, as their bytes, where they aren't the first.
    var tags: [UInt32: [UInt8]] = [:]
    var title = ""
    /// A click changes its value without the program doing it.
    var autoToggles = false
    /// A disclosure triangle's, a popup arrow's and a slider's.
    var orientation: UInt16 = 0
    var displaysTitle = true
    var tabs: [Tab] = []
    var segments = Segments()
    var segmentImages: [(type: Int16, content: UnsafeMutableRawPointer)?] = []
    var list = ComboBoxList()
    var attributes: UInt32 = 0
    var descriptiveText: String?
    var tickMarks: UInt = 0
    /// An image view's, and a grow box's.
    var isOpaque = false, alpha: CGFloat = 1, scalesToFit = true, autoTransform: UInt32 = 0
    var autoHides = false
    /// A clock's, from 2001, unless it is live.
    var time = 0.0
    var isLive = false, clockType: UInt16 = 0
    var hasCocoaView = false
    /// An HITextView's TXNObject, which goes with it.
    var text: UnsafeMutableRawPointer?
    private(set) var background: UnsafeMutableRawPointer?

    func setBackground(_ color: UnsafeMutableRawPointer?) {
        retainObject(color)
        releaseObject(background)
        background = color
    }

    private(set) var menu: CarbonMenu?

    /// A menu is kept until another takes its place. One the control is given
    /// as its own isn't retained again.
    func setMenu(_ new: CarbonMenu?, owned: Bool = false) {
        if let new, !owned { carbon_menu_retain(new) }
        if let menu { carbon_menu_release(menu) }
        menu = new
    }

    deinit {
        for image in segmentImages { releaseImage(image) }
        if let menu { carbon_menu_release(menu) }
        releaseObject(background)
        carbon_text_view_free(text)
    }
}

enum StandardKind {
    static let button = code("butn"), checkBox = code("cbox"), radio = code("rdio"), radioGroup = code("rgrp"), popup = code("popb")
    static let bevel = code("bevl"), round = code("rndb"), disclosureButton = code("disb"), triangle = code("dist")
    static let popupArrow = code("parr"), littleArrows = code("larr"), slider = code("sldr"), progress = code("prgb"), chasing = code("carr")
    static let clock = code("clck"), tabs = code("tabs"), segmented = code("sgmt"), comboBox = code("cbbx"), search = code("srfd")
    static let field = code("etxt"), group = code("grpb"), checkGroup = code("cgrp"), popupGroup = code("pgrp"), placard = code("plac"), header = code("whed")
    static let separator = code("sepa"), icon = code("icon"), well = code("well"), image = code("imag"), scroll = code("scrl"), scrollBar = code("sbar")

    /// Those whose value and parts are here, not controls.c's.
    static let here: Set<UInt32> = [bevel, round, disclosureButton, triangle, popupArrow, littleArrows, chasing, clock, tabs, segmented,
                                    checkGroup, popupGroup, placard, header, separator, icon, well]
    /// Those that show an image.
    static let showImages: Set<UInt32> = [button, bevel, round, icon, well, image]
}

/// Parts, as Controls.h numbers them.
private enum Part {
    static let menu: Int16 = 2, triangle: Int16 = 4, icon: Int16 = 7, clock: Int16 = 8, button: Int16 = 10, checkBox: Int16 = 11
    static let up: Int16 = 20, down: Int16 = 21, well: Int16 = 26
}

private func find(_ control: ControlRef?) -> ControlView? { ControlView.of(control) }

func withCFString(_ text: String, _ body: (UnsafeMutableRawPointer?) -> Void) {
    let string = makeCFString(text)
    body(string)
    releaseObject(string)
}

// MARK: - Tags

/// A tag whose value the control only keeps, or shows when it changes.
private struct Tag {
    let name: UInt32
    let size: Int
    let initial: Int32

    init(_ name: StaticString, _ size: Int, _ initial: Int32 = 0) {
        self.name = code(name)
        self.size = size
        self.initial = initial
    }

    var bytes: [UInt8] {
        switch size {
        case 1: [UInt8(truncatingIfNeeded: initial)]
        case 2: withUnsafeBytes(of: Int16(truncatingIfNeeded: initial)) { [UInt8]($0) }
        default: withUnsafeBytes(of: initial) { [UInt8]($0) }
        }
    }

    static let all: [UInt32: [Tag]] = [
        StandardKind.button: [Tag("dflt", 1), Tag("cncl", 1), Tag("cpia", 2, 6), Tag("anim", 1, 1), Tag("metl", 1)],
        StandardKind.bevel: [Tag("tran", 2), Tag("tali", 2), Tag("toff", 2), Tag("gali", 2), Tag("goff", 4), Tag("tplc", 2), Tag("mval", 2),
                             Tag("pglc", 1), Tag("lmnu", 2), Tag("mdly", 4), Tag("scal", 1), Tag("bebk", 2), Tag("mult", 1)],
        StandardKind.round: [Tag("size", 2)],
        StandardKind.triangle: [Tag("last", 2)],
        StandardKind.littleArrows: [Tag("incr", 4, 1)],
        StandardKind.progress: [Tag("inde", 1), Tag("anim", 1, 1)],
        StandardKind.chasing: [Tag("anim", 1, 1)],
        StandardKind.popup: [Tag("exht", 2), Tag("chck", 1, 1)],
        StandardKind.clock: [Tag("anim", 1, 1)],
        StandardKind.header: [Tag("islh", 1)],
        StandardKind.icon: [Tag("trfm", 2), Tag("algn", 2), Tag("ires", 2)],
        StandardKind.well: [Tag("tran", 2), Tag("drag", 1)],
        StandardKind.comboBox: [Tag("cblw", 4), Tag("cblh", 4), Tag("cbni", 4, 8)],
        StandardKind.scrollBar: [Tag("arro", 1, 1)],
        StandardKind.field: [Tag("lock", 1), Tag("sglc", 1), Tag("spck", 1), Tag("scat", 1)],
    ]

    static func find(_ name: UInt32, for kind: UInt32) -> Tag? { all[kind]?.first { $0.name == name } }
}

extension ControlView {

    var kind: UInt32 { control.pointee.kind }

    /// A tag's number.
    func number(_ name: StaticString) -> Int32 {
        let name = code(name)
        guard let tag = Tag.find(name, for: kind) else { return 0 }
        return Self.number(standard.tags[name] ?? tag.bytes)
    }

    private static func number(_ bytes: [UInt8]) -> Int32 {
        bytes.withUnsafeBytes { bytes in
            switch bytes.count {
            case 1: Int32(bytes[0])
            case 2: Int32(bytes.loadUnaligned(as: Int16.self))
            case 4: bytes.loadUnaligned(as: Int32.self)
            default: 0
            }
        }
    }

    func setNumber(_ name: StaticString, _ value: Int32) {
        let name = code(name)
        guard let tag = Tag.find(name, for: kind) else { return }
        standard.tags[name] = Tag(name: name, size: tag.size, initial: value).bytes
        showTag(name)
    }
}

private extension Tag {
    init(name: UInt32, size: Int, initial: Int32) {
        self.name = name
        self.size = size
        self.initial = initial
    }
}

/// Gives a value to GetControlData, and its size: as much as there is room for.
private func give<Value>(_ value: Value, _ size: Int, _ data: UnsafeMutableRawPointer?, _ actual: UnsafeMutablePointer<Int>?) -> Int16 {
    withUnsafeBytes(of: value) { give([UInt8]($0), size, data, actual) }
}

private func give(_ bytes: [UInt8], _ size: Int, _ data: UnsafeMutableRawPointer?, _ actual: UnsafeMutablePointer<Int>?) -> Int16 {
    actual?.pointee = bytes.count
    guard let data else { return 0 }
    bytes.withUnsafeBytes { data.copyMemory(from: $0.baseAddress!, byteCount: min(size, bytes.count)) }
    return 0
}

@c @implementation
public func carbon_standard_get(_ control: ControlRef?, _ part: Int16, _ name: OSType, _ size: Int, _ data: UnsafeMutableRawPointer?,
                                _ actual: UnsafeMutablePointer<Int>?) -> OSErr {
    guard let view = find(control) else { return notHandled }
    let state = view.standard, kind = view.kind
    if let tag = Tag.find(name, for: kind) { return give(state.tags[name] ?? tag.bytes, size, data, actual) }
    switch (kind, name) {
    case (let kind, code("cont")) where StandardKind.showImages.contains(kind):
        return give(contentBytes(view.image), size, data, actual)
    case (StandardKind.bevel, code("mhnd")), (StandardKind.bevel, code("omrf")), (StandardKind.popupGroup, code("mhan")):
        return give(state.menu, size, data, actual)
    case (StandardKind.popup, code("omrf")):
        return give(carbon_popup_menu(view.control), size, data, actual)
    case (StandardKind.popup, code("mnid")):
        return give(carbon_GetControlPopupMenuID(view.control), size, data, actual)
    case (StandardKind.tabs, code("rect")):
        return give(view.tabContents, size, data, actual)
    case (StandardKind.tabs, code("enab")):
        guard state.tabs.indices.contains(Int(part) - 1) else { return paramErr }
        return give(UInt8(state.tabs[Int(part) - 1].isEnabled ? 1 : 0), size, data, actual)
    case (StandardKind.tabs, code("tabi")):
        return tabInfo(view, part, size, data, actual)
    case (StandardKind.group, code("trec")), (StandardKind.checkGroup, code("trec")), (StandardKind.popupGroup, code("trec")):
        return give(view.groupParts.title, size, data, actual)
    case (StandardKind.group, code("frec")), (StandardKind.checkGroup, code("frec")), (StandardKind.popupGroup, code("frec")):
        return give(view.groupParts.frame, size, data, actual)
    case (StandardKind.clock, code("abst")):
        return give(view.clockTime, size, data, actual)
    case (StandardKind.clock, code("date")):
        return give(LongDate(view.clockTime).fields, size, data, actual)
    default:
        return notHandled
    }
}

@c @implementation
public func carbon_standard_set(_ control: ControlRef?, _ part: Int16, _ name: OSType, _ size: Int, _ data: UnsafeRawPointer?) -> OSErr {
    guard let view = find(control), let data else { return notHandled }
    let state = view.standard, kind = view.kind
    if let tag = Tag.find(name, for: kind) {
        guard size == tag.size else { return sizeMismatch }
        state.tags[name] = [UInt8](UnsafeRawBufferPointer(start: data, count: size))
        view.showTag(name)
        return 0
    }
    /// A value of a size, or nothing if what is given is smaller.
    func take<Value>(_ type: Value.Type) -> Value? { size >= MemoryLayout<Value>.size ? data.loadUnaligned(as: type) : nil }
    switch (kind, name) {
    case (let kind, code("cont")) where StandardKind.showImages.contains(kind):
        guard size >= 2 + MemoryLayout<UnsafeRawPointer>.size else { return sizeMismatch }
        view.setImage(data)
    case (StandardKind.bevel, code("mhnd")), (StandardKind.bevel, code("omrf")), (StandardKind.popupGroup, code("mhan")):
        guard let menu = take(CarbonMenu?.self) else { return sizeMismatch }
        state.setMenu(menu, owned: name == code("omrf"))
        view.menuChanged()
    case (StandardKind.popup, code("mhan")), (StandardKind.popup, code("omrf")):
        guard let menu = take(CarbonMenu?.self) else { return sizeMismatch }
        // A menu that is given away is released with the control.
        if name == code("omrf") { state.setMenu(menu, owned: true) }
        if let menu { carbon_popup_set_menu(view.control, menu) }
    case (StandardKind.popup, code("mnid")):
        guard let number = take(Int16.self) else { return sizeMismatch }
        if let menu = carbon_menu_numbered(number) { carbon_popup_set_menu(view.control, menu) }
    case (StandardKind.tabs, code("enab")):
        guard let flag = take(UInt8.self) else { return sizeMismatch }
        guard state.tabs.indices.contains(Int(part) - 1) else { return paramErr }
        state.tabs[Int(part) - 1].isEnabled = flag != 0
    case (StandardKind.tabs, code("tabi")):
        return setTabInfo(view, part, size, data)
    case (StandardKind.clock, code("abst")):
        guard let time = take(Double.self) else { return sizeMismatch }
        view.setClock(time)
    case (StandardKind.clock, code("date")):
        guard let fields = take(LongDate.Fields.self) else { return sizeMismatch }
        view.setClock(LongDate(fields).time)
    default:
        return notHandled
    }
    return 0
}

/// A ControlButtonContentInfo, packed to 2 bytes.
func contentBytes(_ image: (type: Int16, content: UnsafeMutableRawPointer)?) -> [UInt8] {
    withUnsafeBytes(of: image?.type ?? 0) { [UInt8]($0) } + withUnsafeBytes(of: image?.content) { [UInt8]($0) }
}

/// kControlTabInfoTag: a version, an icon and a name, a CFString in the
/// second version and a Str255 in the first.
private func tabInfo(_ view: ControlView, _ part: Int16, _ size: Int, _ data: UnsafeMutableRawPointer?, _ actual: UnsafeMutablePointer<Int>?) -> Int16 {
    let tabs = view.standard.tabs
    guard tabs.indices.contains(Int(part) - 1) else { return paramErr }
    let tab = tabs[Int(part) - 1], newer = 4 + MemoryLayout<UnsafeRawPointer>.size
    let isNewer = data == nil || size == newer
    var bytes = withUnsafeBytes(of: (Int16(isNewer ? 1 : 0), tab.icon)) { [UInt8]($0) }
    if isNewer {
        bytes += withUnsafeBytes(of: data == nil ? nil : makeCFString(tab.name)) { [UInt8]($0) }
    } else {
        let name = tab.name.utf8.prefix(255)
        bytes += [UInt8(name.count)] + name + [UInt8](repeating: 0, count: 255 - name.count)
    }
    return give(bytes, size, data, actual)
}

private func setTabInfo(_ view: ControlView, _ part: Int16, _ size: Int, _ data: UnsafeRawPointer) -> Int16 {
    let index = Int(part) - 1
    guard view.standard.tabs.indices.contains(index) else { return paramErr }
    guard size >= 5 else { return sizeMismatch }
    var name = ""
    if data.loadUnaligned(as: Int16.self) == 1 {
        guard size >= 4 + MemoryLayout<UnsafeRawPointer>.size else { return sizeMismatch }
        name = characters(of: data.loadUnaligned(fromByteOffset: 4, as: UnsafeRawPointer?.self)) ?? ""
    } else {
        let length = min(Int(data.load(fromByteOffset: 4, as: UInt8.self)), size - 5)
        name = String(decoding: UnsafeRawBufferPointer(start: data + 5, count: length), as: UTF8.self)
    }
    view.standard.tabs[index].icon = data.loadUnaligned(fromByteOffset: 2, as: Int16.self)
    view.standard.tabs[index].name = name
    withCFString(name) { carbon_tabs_set_label(view.control, index, $0) }
    return 0
}

// MARK: - What AppKit shows

extension ControlView {

    /// Shows a tag that has changed.
    func showTag(_ name: UInt32) {
        switch (kind, name) {
        case (StandardKind.button, code("dflt")): withCFString(number("dflt") != 0 ? "\r" : "") { carbon_tell(control, "setKeyEquivalent:", $0) }
        case (StandardKind.button, code("cncl")): withCFString(number("cncl") != 0 ? "\u{1B}" : "") { carbon_tell(control, "setKeyEquivalent:", $0) }
        case (StandardKind.button, code("cpia")): carbon_tell_number(control, "setImagePosition:", number("cpia") == 7 ? 3 : 2)
        case (StandardKind.bevel, code("tplc")), (StandardKind.bevel, code("gali")): showPlacement()
        case (StandardKind.bevel, code("tali")):
            carbon_tell_number(control, "setAlignment:", number("tali") == 1 ? 2 : number("tali") == -1 ? 1 : 0)
        case (StandardKind.littleArrows, _): _ = showValue()
        case (StandardKind.progress, code("inde")):
            carbon_tell_flag(control, "setIndeterminate:", number("inde") != 0)
            animate(number("inde") != 0 && number("anim") != 0)
        case (StandardKind.progress, code("anim")): animate(number("inde") != 0 && number("anim") != 0)
        case (StandardKind.chasing, _): animate(number("anim") != 0)
        case (StandardKind.comboBox, code("cbni")): carbon_tell_number(control, "setNumberOfVisibleItems:", Int(number("cbni")))
        case (StandardKind.field, code("lock")): carbon_tell_flag(control, "setEditable:", number("lock") == 0)
        case (StandardKind.field, code("sglc")): carbon_tell_flag(control, "setUsesSingleLineMode:", number("sglc") != 0)
        default: break
        }
    }

    func animate(_ runs: Bool) { carbon_tell(control, runs ? "startAnimation:" : "stopAnimation:", nil) }

    /// Where a bevel button's image is, beside its text.
    private func showPlacement() {
        let position: Int
        if image == nil { position = 0 }                           // no image
        else if view.text.isEmpty { position = 1 }                 // only one
        else {
            switch number("tplc") {
            case 2: position = 3                                   // the text at its left
            case 3: position = 5                                   // below it
            case 4: position = 4                                   // above it
            default: position = 2
            }
        }
        carbon_tell_number(control, "setImagePosition:", position)
    }

    /// Takes a ControlButtonContentInfo's image in the place of its last.
    func setImage(_ info: UnsafeRawPointer) {
        setImage(ImageContent.type(info), ImageContent.content(info))
    }

    func setImage(_ type: Int16, _ content: UnsafeMutableRawPointer?) {
        if type != 0 { retainImage(type, content) }
        releaseImage(image)
        image = type == 0 ? nil : content.map { (type, $0) }
        showImage()
    }

    func showImage() {
        let isCocoa = image?.type == ImageContent.cocoaImage
        if let image, image.type == ImageContent.icon {
            let bounds = control.pointee.bounds
            let size = max(16, min(128, Int32(min(Int(bounds.right) - Int(bounds.left), Int(bounds.bottom) - Int(bounds.top)))))
            let drawn = carbon_image_from_icon(image.content, size)
            _ = carbon_control_set_image(control, drawn, false)
            releaseObject(drawn)
        } else {
            _ = carbon_control_set_image(control, image.flatMap { ImageContent.isObject($0.type) ? $0.content : nil }, isCocoa)
        }
        if kind == StandardKind.bevel || kind == StandardKind.round { showPlacement() }
    }

    /// Shows the value of one of those that are here; false for another.
    func showValue() -> Bool {
        let value = Int(view.value)
        switch kind {
        case StandardKind.bevel: carbon_tell_number(control, "setState:", value != 0 ? 1 : 0)
        case StandardKind.disclosureButton: setGlyph(value != 0 ? "\u{25B4}" : "\u{25BE}")
        case StandardKind.triangle:
            let closed = standard.orientation == 2 ? "\u{25C0}" : "\u{25B6}"
            setGlyph((value != 0 ? "\u{25BC}" : closed) + (standard.displaysTitle && !standard.title.isEmpty ? " " + standard.title : ""))
        case StandardKind.popupArrow:
            let glyphs = ["\u{25B8}", "\u{25C2}", "\u{25B4}", "\u{25BE}"]
            setGlyph(glyphs[Int(min(standard.orientation, 3))])
        case StandardKind.littleArrows:
            carbon_tell_double(control, "setMinValue:", Double(view.minimum))
            carbon_tell_double(control, "setMaxValue:", Double(view.maximum))
            carbon_tell_double(control, "setIncrement:", Double(number("incr")))
            carbon_tell_double(control, "setDoubleValue:", Double(view.value))
        case StandardKind.tabs:
            if standard.tabs.indices.contains(value - 1), carbon_tabs_selected(control) != value - 1 { carbon_tabs_select(control, value - 1) }
        case StandardKind.segmented:
            if standard.segments.selection != value { standard.segments.selection = value }
            showSegments()
        case StandardKind.radioGroup:
            guard control.pointee.radio_count == 0 else { return false }
            for (index, member) in radioButtons.enumerated() { carbon_SetControl32BitValue(member, index + 1 == value ? 1 : 0) }
        case StandardKind.checkGroup: carbon_accessory_set_value(control, value == 2 ? -1 : value)
        case StandardKind.popupGroup: carbon_accessory_set_value(control, value - 1)
        default: return StandardKind.here.contains(kind)
        }
        return true
    }

    private func setGlyph(_ text: String) { withCFString(text) { carbon_tell(control, "setTitle:", $0) } }

    func showSegments() {
        for (index, segment) in standard.segments.all.enumerated() {
            carbon_tell_segment_flag(control, "setSelected:forSegment:", segment.value != 0, index)
            carbon_tell_segment_flag(control, "setEnabled:forSegment:", segment.isEnabled, index)
        }
    }

    /// The buttons in a radio group, the first made first.
    var radioButtons: [Control] {
        view.subviews.reversed().compactMap { Self.of($0)?.control }.filter { $0.pointee.kind == StandardKind.radio }
    }

    /// A menu shown by a group box's title is another.
    func menuChanged() {
        guard kind == StandardKind.popupGroup else { return }
        carbon_accessory_set_menu(control, standard.menu)
        carbon_view_set_maximum(control, Int32(carbon_menu_count(standard.menu)))
        _ = showValue()
    }

    // MARK: Places

    /// Where the contents of the chosen tab go, where the control is.
    var tabContents: Rect {
        var content = Rect()
        carbon_tabs_content(control, &content)
        var bounds = Rect()
        carbon_view_get_bounds(control, &bounds)
        return Rect(top: content.top + bounds.top, left: content.left + bounds.left, bottom: content.bottom + bounds.top, right: content.right + bounds.left)
    }

    /// A group box's title and frame, from its top left.
    var groupParts: (title: Rect, frame: Rect) {
        let bounds = control.pointee.bounds, width = bounds.right - bounds.left, height = bounds.bottom - bounds.top
        return (Rect(top: 0, left: 8, bottom: 16, right: max(8, width - 8)), Rect(top: 18, left: 0, bottom: height, right: width))
    }

    // MARK: Clocks

    private static var now: Double {
        var time = timeval()
        gettimeofday(&time, nil)
        return Double(time.tv_sec) + Double(time.tv_usec) / 1e6 - LongDate.reference
    }

    var clockTime: Double { standard.isLive ? Self.now : standard.time }

    func setClock(_ time: Double?) {
        standard.time = time ?? Self.now
        carbon_clock_show(control, standard.time)
    }
}

/// A LongDateRec, in the time zone the system is in.
private struct LongDate {
    /// 14 numbers: the era, year, month, day, hour, minute, second, day of the
    /// week and year, week of the year, morning or afternoon, and three unused.
    typealias Fields = (Int16, Int16, Int16, Int16, Int16, Int16, Int16, Int16, Int16, Int16, Int16, Int16, Int16, Int16)

    /// 2001 from 1970.
    static let reference = 978_307_200.0

    let time: Double

    init(_ time: Double) { self.time = time }

    init(_ fields: Fields) {
        var parts = tm()
        parts.tm_year = Int32(fields.1) - 1900
        parts.tm_mon = Int32(fields.2) - 1
        parts.tm_mday = Int32(fields.3)
        parts.tm_hour = Int32(fields.4)
        parts.tm_min = Int32(fields.5)
        parts.tm_sec = Int32(fields.6)
        parts.tm_isdst = -1
        time = Double(mktime(&parts)) - Self.reference
    }

    var fields: Fields {
        var seconds = time_t(clamping: Int64((time + Self.reference).rounded(.down))), parts = tm()
        localtime_r(&seconds, &parts)
        let week = (parts.tm_yday + 7 - parts.tm_wday) / 7 + 1
        return (0, Int16(clamping: parts.tm_year + 1900), Int16(parts.tm_mon + 1), Int16(parts.tm_mday), Int16(parts.tm_hour), Int16(parts.tm_min),
                Int16(parts.tm_sec), Int16(parts.tm_wday + 1), Int16(parts.tm_yday + 1), Int16(week), parts.tm_hour < 12 ? 0 : 1, 0, 0, 0)
    }
}

// MARK: - What controls.c asks

@c @implementation
public func carbon_is_standard(_ control: ControlRef?) -> Bool {
    guard let control else { return false }
    return StandardKind.here.contains(control.pointee.kind) || control.pointee.kind == StandardKind.radioGroup && control.pointee.radio_count == 0
}

@c @implementation
public func carbon_standard_kind(_ identifier: UnsafePointer<CChar>?) -> OSType {
    guard let identifier else { return 0 }
    let name = String(cString: identifier)
    return ControlClass.all.first { $0.name == name }?.kind ?? 0
}

@c @implementation
public func carbon_standard_show(_ control: ControlRef?) -> Bool { find(control)?.showValue() ?? false }

@c @implementation
public func carbon_standard_set_title(_ control: ControlRef?, _ title: UnsafeMutableRawPointer?) {
    guard let view = find(control) else { return }
    view.standard.title = characters(of: title) ?? ""
    carbon_accessory_set_title(view.control, title)
    if view.kind == StandardKind.popupGroup { carbon_tell(view.control, "setTitle:", title) }
    _ = view.showValue()
}

@c @implementation
public func carbon_standard_set_toggles(_ control: ControlRef?, _ toggles: Bool) { find(control)?.standard.autoToggles = toggles }

@c @implementation
public func carbon_standard_copy_title(_ control: ControlRef?) -> UnsafeMutableRawPointer? { makeCFString(find(control)?.standard.title ?? "") }

@c @implementation
public func carbon_standard_part(_ control: ControlRef?, _ point: Point) -> Int16 {
    guard let control, let view = find(control) else { return 0 }
    let bounds = control.pointee.bounds, x = Double(point.h - bounds.left), y = Double(point.v - bounds.top)
    switch view.kind {
    case StandardKind.triangle: return Part.triangle
    case StandardKind.littleArrows: return y < Double(bounds.bottom - bounds.top) / 2 ? Part.up : Part.down
    case StandardKind.clock: return Part.clock
    case StandardKind.icon: return Part.icon
    case StandardKind.well: return Part.well
    case StandardKind.tabs: return Int16(clamping: carbon_tabs_at(control, x, y) + 1)
    case StandardKind.segmented: return view.segment(at: x)
    case StandardKind.checkGroup: return y < 18 ? Part.checkBox : 0
    case StandardKind.popupGroup: return y < 20 ? Part.menu : 0
    case StandardKind.radioGroup, StandardKind.placard, StandardKind.header, StandardKind.separator, StandardKind.chasing: return 0
    default: return Part.button
    }
}

extension ControlView {

    /// How wide a segment is with what is in it: a program's width, or room for
    /// its label and image.
    func width(ofSegment number: Int) -> Double {
        guard let segment = standard.segments[number] else { return 0 }
        if let width = segment.contentWidth { return width }
        let image = standard.segmentImages.indices.contains(number - 1) && standard.segmentImages[number - 1] != nil ? 16.0 : 0
        return image + (segment.label.isEmpty ? 0 : carbon_text_width(segment.label)) + (image > 0 && !segment.label.isEmpty ? 4 : 0)
    }

    static let segmentMargin = 18.0

    fileprivate func segment(at x: Double) -> Int16 {
        var left = 0.0
        for number in 0..<standard.segments.count {
            left += width(ofSegment: number + 1) + Self.segmentMargin
            if x < left { return Int16(clamping: number + 1) }
        }
        return Int16(clamping: standard.segments.count)
    }

    /// Changes what a click in a part does. False if that part can't be chosen.
    fileprivate func click(_ part: Int16) -> Bool {
        let value = view.value
        switch kind {
        case StandardKind.bevel:
            if standard.menu != nil { return chooseFromMenu() }
            let behavior = UInt32(truncatingIfNeeded: number("bebk"))
            if behavior & 0x100 != 0 { carbon_SetControl32BitValue(control, value == 0 ? 1 : 0) }
            else if behavior & 0x200 != 0 { carbon_SetControl32BitValue(control, 1) }
        case StandardKind.disclosureButton, StandardKind.triangle, StandardKind.checkGroup:
            if standard.autoToggles { carbon_SetControl32BitValue(control, value == 0 ? 1 : 0) } else { _ = showValue() }
        case StandardKind.littleArrows:
            let step = Int64(number("incr")), new = Int64(value) + (part == Part.down ? -step : step)
            carbon_SetControl32BitValue(control, Int32(clamping: new))
        case StandardKind.tabs:
            guard standard.tabs.indices.contains(Int(part) - 1), standard.tabs[Int(part) - 1].isEnabled else {
                _ = showValue()
                return false
            }
            carbon_SetControl32BitValue(control, Int32(part))
        case StandardKind.segmented:
            guard standard.segments.click(Int(part)) else {
                showSegments()
                return false
            }
            carbon_SetControl32BitValue(control, Int32(standard.segments.selection))
            showSegments()
        default: break
        }
        return true
    }

    /// A bevel button's menu.
    private func chooseFromMenu() -> Bool {
        let item = carbon_control_choose(control, standard.menu, UInt16(clamping: number("mval")))
        guard item > 0 else { return false }
        setNumber("lmnu", number("mval"))
        setNumber("mval", Int32(item))
        return true
    }
}

/// A button in a radio group chooses itself there.
private func chooseInGroup(_ view: ControlView) {
    guard view.kind == StandardKind.radio, let group = ControlView.of(view.view.superview), group.kind == StandardKind.radioGroup,
          let index = group.radioButtons.firstIndex(of: view.control) else { return }
    carbon_SetControl32BitValue(group.control, Int32(index + 1))
    _ = carbon_control_hit(group.control, Int16(clamping: index + 1), 0)
}

@c @implementation
public func carbon_standard_tracked(_ control: ControlRef?, _ part: Int16) {
    guard let view = find(control) else { return }
    if view.standard.autoToggles, view.kind == StandardKind.checkBox { carbon_SetControl32BitValue(view.control, view.view.value == 0 ? 1 : 0) }
    if view.standard.autoToggles, view.kind == StandardKind.radio { carbon_SetControl32BitValue(view.control, 1) }
    chooseInGroup(view)
    _ = view.click(part)
}

@c @implementation
public func carbon_standard_chosen(_ control: ControlRef?, _ part: UnsafeMutablePointer<Int16>?, _ command: UnsafeMutablePointer<UInt32>?) -> Bool {
    guard let view = find(control), let part, let command else { return true }
    let control = view.control
    switch view.kind {
    case StandardKind.radio:
        chooseInGroup(view)
        return ControlView.of(control) != nil
    case StandardKind.slider:
        carbon_view_set_value(control, Int32(clamping: Int(carbon_ask_double(control, "doubleValue").rounded())))
        part.pointee = 129
        // Its live tracking procedure, unless that is the control's own (-1).
        if let action = control.pointee.action, Int(bitPattern: action) != -1 { carbon_InvokeControlActionUPP(control, 129, action) }
        return ControlView.of(carbon_control_from(control)) != nil
    case StandardKind.comboBox:
        let index = carbon_ask_number(control, "indexOfSelectedItem")
        guard standardListHas(view, index) else { return true }
        let event = ViewEvent(code("hicb"), 1)
        event.put(ViewEvent.direct, code("ctrl"), control)
        event.put(code("cbli"), code("cfix"), index)
        event.send(to: control)
        part.pointee = 5
        return true
    case StandardKind.littleArrows:
        part.pointee = carbon_ask_double(control, "doubleValue") < Double(view.view.value) ? Part.down : Part.up
    case StandardKind.tabs: part.pointee = Int16(clamping: carbon_tabs_selected(control) + 1)
    case StandardKind.segmented: part.pointee = Int16(clamping: carbon_ask_number(control, "selectedSegment") + 1)
    case StandardKind.checkGroup: part.pointee = Part.checkBox
    case StandardKind.popupGroup:
        carbon_SetControl32BitValue(control, Int32(clamping: carbon_accessory_value(control) + 1))
        part.pointee = Part.menu
        return true
    case StandardKind.triangle: part.pointee = Part.triangle
    case StandardKind.clock:
        view.standard.time = carbon_clock_read(control)
        part.pointee = Part.clock
        return true
    case StandardKind.bevel: part.pointee = view.standard.menu == nil ? Part.button : Part.menu
    default: return true
    }
    guard view.click(part.pointee) else { return false }
    if view.kind == StandardKind.segmented, let own = view.standard.segments[Int(part.pointee)]?.command, own != 0 { command.pointee = own }
    return true
}

private func standardListHas(_ view: ControlView, _ index: Int) -> Bool { view.standard.list.items.indices.contains(index) }

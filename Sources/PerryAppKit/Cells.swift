import CPerryGeometry
import Glibc
import PerryObjCInterop

// Cells: what a control shows, and the values it keeps. A control asks its
// cell to draw in its bounds, and forwards its values to it, as AppKit's
// controls do; table columns draw their rows with their data cells. Text
// cells draw their string or attributed string, in light text on a dark
// (emphasized) background as a selected table row is; button cells draw a
// push button, check box, radio button or image; header cells a column's
// title. A nib's cells decode "NSContents", "NSSupport" (the font) and the
// flags Interface Builder packs into "NSCellFlags" and "NSCellFlags2".

/// NSTextAlignment, as arm64 Macs number it: left 0, center 1, right 2,
/// justified 3, natural 4. Archives use the Intel numbering, where right
/// is 1 and center 2, and so does an x86_64 or i386 program. The change is
/// its own inverse.
enum Alignment {
    static func fromArchive(_ value: Int) -> Int { value == 1 ? 2 : value == 2 ? 1 : value }

    /// An alignment the program passes or is given, as Perry numbers it and
    /// back.
    static func app(_ value: Int) -> Int {
        #if arch(x86_64) || arch(i386)
        return fromArchive(value)
        #else
        return value
        #endif
    }
}

@ObjCClass("NSCell")
open class NSCell: NSObject {
    // ProKit's NSCell category stores theme bits in byte seven of _cFlags.
    // These are guest ivars, separate from the Swift drawing state.
    override public class var objCInstanceVariables: [ObjCInstanceVariable] {
        [ObjCInstanceVariable("_contents", types: "@"),
         ObjCInstanceVariable("_cFlags", size: 8, alignment: 2, types: "{_CFlags=II}"),
         ObjCInstanceVariable("_support", types: "@")]
    }

    /// AppKit's private commit of a field editor's text to the cell, which
    /// Interface Builder swizzles: fields here commit their text themselves.
    @ObjCMethod("_validateEditing:") func validateEditing(_ editor: NSObject?) {}

    var objectValue: NSObject?
    var font: NSFont?
    var alignment = 4
    var writingDirection = -1
    var enabled = true
    var editable = false
    var selectable = false
    var scrollable = false
    var bordered = false
    var bezeled = false
    var state = 0
    var actionEventMask: UInt = 1 << 2
    var highlighted = false
    /// NSControlTint, kept: controls are drawn in the system's tint.
    var tint: UInt = 0
    @ObjCMethod("controlTint") func controlTint() -> UInt { tint }
    @ObjCMethod("setControlTint:") func setControlTint(_ value: UInt) { tint = value }

    @ObjCMethod("sendActionOn:")
    func sendAction(on mask: UInt) -> Int {
        let old = actionEventMask
        actionEventMask = mask
        return Int(bitPattern: old)
    }
    var image: NSImage?
    var tag = 0
    var controlSize: UInt = 0
    /// NSLineBreakMode, word wrapping by default.
    var lineBreakMode = 0
    var wraps = false
    var truncatesLastVisibleLine = false
    var usesSingleLineMode = false
    /// NSBackgroundStyle: normal 0, emphasized 1, raised 2, lowered 3.
    var backgroundStyle = 0
    var representedObject: NSObject?
    var formatter: NSObject?
    var continuous = false
    var allowsMixedState = false
    var refusesFirstResponder = false
    var sendsActionOnEndEditing = false
    var focusRingType: UInt = 0
    var showsFirstResponder = false
    var allowsEditingTextAttributes = false
    var title = ""
    /// Not retained.
    var controlViewObject: UnsafeMutableRawPointer?
    /// NSCellType: null 0, text 1, image 2.
    var type = 1

    @ObjCMethod("init")
    public required override init() {
        super.init()
        font = NSFont.system(size: 13)
    }

    @ObjCMethod("initTextCell:")
    public required init(textCell text: String?) {
        super.init()
        font = NSFont.system(size: 13)
        objectValue = text?.objCArgument().map(NSObject.init)
    }

    @ObjCMethod("initImageCell:")
    public required init(imageCell image: NSImage?) {
        super.init()
        self.image = image
        type = 2
    }

    @ObjCMethod("initWithCoder:")
    public required init(coder: NSObject?) {
        super.init()
        guard let coder else { return }
        let decoded = Coder(coder: coder)
        let flags = UInt32(truncatingIfNeeded: decoded.integer("NSCellFlags"))
        if decoded.has("NSCellFlags") {
            state = flags & 0x8000_0000 != 0 ? 1 : 0
            highlighted = flags & 0x4000_0000 != 0
            enabled = flags & 0x2000_0000 == 0
            editable = flags & 0x1000_0000 != 0
            type = Int(flags >> 26 & 3)
            bordered = flags & 0x80_0000 != 0
            bezeled = flags & 0x40_0000 != 0
            selectable = flags & 0x20_0000 != 0
            scrollable = flags & 0x10_0000 != 0
            continuous = flags & 0x8_0000 != 0
            showsFirstResponder = flags & 0x4 != 0
            focusRingType = UInt(flags & 3)
        }
        if decoded.has("NSCellFlags2") {
            let flags2 = UInt32(truncatingIfNeeded: decoded.integer("NSCellFlags2"))
            sendsActionOnEndEditing = flags2 & 0x40_0000 != 0
            allowsMixedState = flags2 & 0x100_0000 != 0
            refusesFirstResponder = flags2 & 0x200_0000 != 0
            alignment = Alignment.fromArchive(Int(flags2 >> 26 & 7))
            allowsEditingTextAttributes = flags2 & 0x4000_0000 != 0
            lineBreakMode = Int(flags2 >> 9 & 7)
            usesSingleLineMode = flags2 & 0x40 != 0
            truncatesLastVisibleLine = flags2 & 0x100 != 0
        }
        if decoded.has("NSCellFlags") {
            // A cell that doesn't wrap and names no line break mode clips.
            if flags & 0x40 != 0, lineBreakMode == 0 { lineBreakMode = 2 }
            wraps = lineBreakMode <= 1 && !usesSingleLineMode
        }
        if decoded.has("NSControlSize2") { controlSize = UInt(decoded.integer("NSControlSize2")) }
        let contents = decoded.object("NSContents")
        if let image = contents?.as(NSImage.self) {
            self.image = image
        } else {
            objectValue = contents
        }
        font = decoded.object("NSSupport")?.as(NSFont.self) ?? NSFont.system(size: 13)
        formatter = decoded.object("NSFormatter")
        tag = decoded.integer("NSTag")
        controlViewObject = decoded.object("NSControlView")?.objcObject
    }

    /// The keys initWithCoder: reads, its flags packed as it unpacks them.
    @ObjCMethod("encodeWithCoder:")
    func encode(with coder: NSObject?) {
        guard let coder else { return }
        let encoder = Encoder(coder: coder)
        func bit(_ value: Bool, _ mask: UInt32) -> UInt32 { value ? mask : 0 }
        var flags = bit(state != 0, 0x8000_0000) | bit(highlighted, 0x4000_0000) | bit(!enabled, 0x2000_0000) | bit(editable, 0x1000_0000)
        flags |= UInt32(type & 3) << 26 | bit(bordered, 0x80_0000) | bit(bezeled, 0x40_0000) | bit(selectable, 0x20_0000)
        flags |= bit(scrollable, 0x10_0000) | bit(continuous, 0x8_0000) | bit(lineBreakMode > 1, 0x40)
        flags |= bit(showsFirstResponder, 0x4) | UInt32(focusRingType & 3)
        var flags2 = bit(sendsActionOnEndEditing, 0x40_0000) | bit(allowsMixedState, 0x100_0000) | bit(refusesFirstResponder, 0x200_0000)
        flags2 |= UInt32(Alignment.fromArchive(alignment) & 7) << 26 | bit(allowsEditingTextAttributes, 0x4000_0000)
        flags2 |= UInt32(lineBreakMode & 7) << 9 | bit(usesSingleLineMode, 0x40) | bit(truncatesLastVisibleLine, 0x100)
        encoder.integer(Int(Int32(bitPattern: flags)), "NSCellFlags")
        encoder.integer(Int(Int32(bitPattern: flags2)), "NSCellFlags2")
        if controlSize != 0 { encoder.integer(Int(controlSize), "NSControlSize2") }
        encoder.object(image ?? objectValue, "NSContents")
        encoder.object(font, "NSSupport")
        encoder.object(formatter, "NSFormatter")
        if tag != 0 { encoder.integer(tag, "NSTag") }
        encoder.object(controlViewObject.map { NSObject($0) }, "NSControlView")
    }

    var controlView: NSView? { controlViewObject.map(NSView.wrap) }

    // MARK: Values

    var cellString: String {
        guard let objectValue else { return "" }
        if objectValue.responds(to: "UTF8String") { return objectValue.stringValue }
        if objectValue.responds(to: "string"), let string = Send.object(objectValue.objcObject, "string") { return String(objCArgument: string) }
        if let formatter, let text = Send.object(formatter.objcObject, "stringForObjectValue:", objectValue.objcObject) {
            return String(objCArgument: text)
        }
        return objectValue.describedByObject() ?? ""
    }

    /// The attributed string the cell holds, if it holds one.
    var attributedValue: NSObject? {
        guard let objectValue, !objectValue.responds(to: "UTF8String"), objectValue.responds(to: "attributesAtIndex:effectiveRange:") else { return nil }
        return objectValue
    }

    func changed() {
        guard let controlView = controlView, !controlView.drawingCells else { return }
        controlView.setNeedsDisplay(true)
        controlView.superview?.setNeedsLayout(true)
    }

    @ObjCMethod("objectValue") func cellObjectValue() -> NSObject? { objectValue }
    @ObjCMethod("setObjectValue:")
    func setObjectValue(_ value: NSObject?) {
        objectValue = value.map { NSObject(Send.object($0.objcObject, "copy") ?? $0.objcObject) }
        changed()
    }
    @ObjCMethod("stringValue") func cellStringValue() -> String { cellString }

    @ObjCMethod("compare:")
    func compare(_ other: NSObject?) -> Int {
        guard let other, other.as(NSCell.self) != nil else {
            Send.void(ObjCRuntime.classObject("NSException"), "raise:format:",
                      "NSBadComparisonException".objCArgument(), "NSCell can only compare with another NSCell".objCArgument())
            return -1
        }
        let value = Send.object(objcObject, "stringValue")
        let otherValue = Send.object(other.objcObject, "stringValue")
        return Int(bitPattern: Send.uint(value, "caseInsensitiveCompare:", otherValue))
    }

    @ObjCMethod("setStringValue:")
    func setStringValue(_ value: String?) {
        objectValue = (value ?? "").objCArgument().map(NSObject.init)
        changed()
    }
    @ObjCMethod("attributedStringValue")
    func attributedStringValue() -> NSObject? {
        if let attributedValue { return attributedValue }
        let attributes = makeTextAttributes(font: font, color: nil)
        guard let cls = Classes.named("NSAttributedString"), let allocated = Send.object(cls.pointer, "alloc") else { return nil }
        typealias F = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer?
        let made = unsafeBitCast(ObjCRuntime.msgSend, to: F.self)(allocated, ObjCRuntime.selector("initWithString:attributes:"),
                                                                  cellString.objCArgument(), attributes.objcObject)
        return made.map { NSObject(objcObject: $0, ownership: .adopt) }
    }
    @ObjCMethod("_textAttributes")
    func cellTextAttributes() -> NSObject {
        makeTextAttributes(font: effectiveFont, color: displayColor(nil))
    }

    private func makeTextAttributes(font: NSFont?, color: NSColor?) -> NSMutableDictionary {
        let attributes = NSMutableDictionary.empty()
        if let font { attributes.set(font, forKey: "NSFont") }
        if let color { attributes.set(color, forKey: "NSColor") }
        let paragraph = NSParagraphStyle()
        paragraph.alignment = alignment
        paragraph.baseWritingDirection = writingDirection
        paragraph.lineBreakMode = lineBreakMode
        attributes.set(paragraph, forKey: "NSParagraphStyle")
        return attributes
    }

    @ObjCMethod("setAttributedStringValue:") func setAttributedStringValue(_ value: NSObject?) { setObjectValue(value) }
    @ObjCMethod("doubleValue") func doubleValue() -> Double { objectValue.map { Send.double($0.objcObject, "doubleValue") } ?? 0 }
    @ObjCMethod("setDoubleValue:") func setDoubleValue(_ value: Double) { setObjectValue(NSNumber.make(double: value)) }
    @ObjCMethod("floatValue") func floatValue() -> Float { Float(doubleValue()) }
    @ObjCMethod("setFloatValue:") func setFloatValue(_ value: Float) { setDoubleValue(Double(value)) }
    @ObjCMethod("intValue") func intValue() -> Int32 { Int32(truncatingIfNeeded: integerValue()) }
    @ObjCMethod("setIntValue:") func setIntValue(_ value: Int32) { setObjectValue(NSNumber.make(integer: Int(value))) }
    @ObjCMethod("integerValue") func integerValue() -> Int { objectValue.map { Send.integer($0.objcObject, "integerValue") } ?? 0 }
    @ObjCMethod("setIntegerValue:") func setIntegerValue(_ value: Int) { setObjectValue(NSNumber.make(integer: value)) }
    @ObjCMethod("boolValue") func boolValue() -> Bool { integerValue() != 0 }
    @ObjCMethod("takeObjectValueFrom:") func takeObjectValue(from sender: NSObject?) { setObjectValue(sender.flatMap { Send.object($0.objcObject, "objectValue") }.map(NSObject.init)) }
    @ObjCMethod("takeStringValueFrom:") func takeStringValue(from sender: NSObject?) { setObjectValue(sender.flatMap { Send.object($0.objcObject, "stringValue") }.map(NSObject.init)) }
    @ObjCMethod("hasValidObjectValue") func hasValidObjectValue() -> Bool { true }

    // MARK: Attributes

    @ObjCMethod("font") func cellFont() -> NSFont? { font }
    @ObjCMethod("setFont:") func setFont(_ font: NSFont?) { self.font = font; changed() }
    @ObjCMethod("alignment") func cellAlignment() -> Int { Alignment.app(alignment) }
    @ObjCMethod("setAlignment:") func setAlignment(_ value: Int) { alignment = Alignment.app(value); changed() }
    @ObjCMethod("isEnabled") func isEnabled() -> Bool { enabled }
    @ObjCMethod("setEnabled:") func setEnabled(_ value: Bool) { enabled = value; changed() }
    @ObjCMethod("isEditable") func isEditable() -> Bool { editable }
    @ObjCMethod("setEditable:") func setEditable(_ value: Bool) { editable = value }
    @ObjCMethod("isSelectable") func isSelectable() -> Bool { selectable || editable }
    @ObjCMethod("setSelectable:") func setSelectable(_ value: Bool) { selectable = value }
    @ObjCMethod("isScrollable") func isScrollable() -> Bool { scrollable }
    @ObjCMethod("setScrollable:") func setScrollable(_ value: Bool) { scrollable = value }
    @ObjCMethod("isBordered") func isBordered() -> Bool { bordered }
    @ObjCMethod("setBordered:") func setBordered(_ value: Bool) { bordered = value; changed() }
    @ObjCMethod("isBezeled") func isBezeled() -> Bool { bezeled }
    @ObjCMethod("setBezeled:") func setBezeled(_ value: Bool) { bezeled = value; changed() }
    @ObjCMethod("state") func cellState() -> Int { state }
    @ObjCMethod("setState:") func setState(_ value: Int) { state = value; changed() }
    @ObjCMethod("nextState") func nextState() -> Int { state == 0 ? 1 : 0 }
    @ObjCMethod("setNextState") func setNextState() { setState(nextState()) }
    @ObjCMethod("isHighlighted") func isHighlighted() -> Bool { highlighted }
    @ObjCMethod("setHighlighted:") func setHighlighted(_ value: Bool) { highlighted = value; changed() }
    @ObjCMethod("highlight:withFrame:inView:") func highlight(_ value: Bool, withFrame frame: CGRect, in view: NSView?) { setHighlighted(value) }
    @ObjCMethod("image") func cellImage() -> NSImage? { image }
    @ObjCMethod("setImage:") func setImage(_ image: NSImage?) { self.image = image; changed() }
    @ObjCMethod("tag") func cellTag() -> Int { tag }
    @ObjCMethod("setTag:") func setTag(_ value: Int) { tag = value }
    @ObjCMethod("title") func cellTitle() -> String { cellString }
    @ObjCMethod("setTitle:") func setTitle(_ value: String?) { setStringValue(value) }
    @ObjCMethod("controlSize") func cellControlSize() -> UInt { controlSize }
    @ObjCMethod("setControlSize:") func setControlSize(_ value: UInt) { controlSize = value }
    @ObjCMethod("lineBreakMode") func cellLineBreakMode() -> Int { lineBreakMode }
    @ObjCMethod("setLineBreakMode:") func setLineBreakMode(_ value: Int) { lineBreakMode = value; wraps = value <= 1; changed() }
    @ObjCMethod("wraps") func cellWraps() -> Bool { wraps }
    @ObjCMethod("setWraps:") func setWraps(_ value: Bool) { wraps = value; changed() }
    @ObjCMethod("truncatesLastVisibleLine") func cellTruncatesLastVisibleLine() -> Bool { truncatesLastVisibleLine }
    @ObjCMethod("setTruncatesLastVisibleLine:") func setTruncatesLastVisibleLine(_ value: Bool) { truncatesLastVisibleLine = value }
    @ObjCMethod("usesSingleLineMode") func cellUsesSingleLineMode() -> Bool { usesSingleLineMode }
    @ObjCMethod("setUsesSingleLineMode:") func setUsesSingleLineMode(_ value: Bool) { usesSingleLineMode = value }
    @ObjCMethod("backgroundStyle") func cellBackgroundStyle() -> Int { backgroundStyle }
    @ObjCMethod("setBackgroundStyle:") func setBackgroundStyle(_ value: Int) { backgroundStyle = value; changed() }
    @ObjCMethod("interiorBackgroundStyle") func interiorBackgroundStyle() -> Int { backgroundStyle }
    @ObjCMethod("representedObject") func cellRepresentedObject() -> NSObject? { representedObject }
    @ObjCMethod("setRepresentedObject:") func setRepresentedObject(_ value: NSObject?) { representedObject = value }
    @ObjCMethod("formatter") func cellFormatter() -> NSObject? { formatter }
    @ObjCMethod("setFormatter:") func setFormatter(_ value: NSObject?) { formatter = value; changed() }
    @ObjCMethod("isContinuous") func isContinuous() -> Bool { continuous }
    @ObjCMethod("setContinuous:") func setContinuous(_ value: Bool) { continuous = value }
    @ObjCMethod("allowsMixedState") func cellAllowsMixedState() -> Bool { allowsMixedState }
    @ObjCMethod("setAllowsMixedState:") func setAllowsMixedState(_ value: Bool) { allowsMixedState = value }
    @ObjCMethod("refusesFirstResponder") func cellRefusesFirstResponder() -> Bool { refusesFirstResponder }
    @ObjCMethod("setRefusesFirstResponder:") func setRefusesFirstResponder(_ value: Bool) { refusesFirstResponder = value }
    @ObjCMethod("acceptsFirstResponder") func acceptsFirstResponder() -> Bool { enabled && !refusesFirstResponder }
    @ObjCMethod("sendsActionOnEndEditing") func cellSendsActionOnEndEditing() -> Bool { sendsActionOnEndEditing }
    @ObjCMethod("setSendsActionOnEndEditing:") func setSendsActionOnEndEditing(_ value: Bool) { sendsActionOnEndEditing = value }
    @ObjCClassMethod("defaultFocusRingType") static func defaultFocusRingType() -> UInt { 0 }
    @ObjCMethod("focusRingType") func cellFocusRingType() -> UInt { focusRingType }
    @ObjCMethod("setFocusRingType:") func setFocusRingType(_ value: UInt) { focusRingType = value }
    @ObjCMethod("showsFirstResponder") func cellShowsFirstResponder() -> Bool { showsFirstResponder }
    @ObjCMethod("setShowsFirstResponder:") func setShowsFirstResponder(_ value: Bool) { showsFirstResponder = value }
    @ObjCMethod("allowsEditingTextAttributes") func cellAllowsEditingTextAttributes() -> Bool { allowsEditingTextAttributes }
    @ObjCMethod("setAllowsEditingTextAttributes:") func setAllowsEditingTextAttributes(_ value: Bool) { allowsEditingTextAttributes = value }
    @ObjCMethod("setImportsGraphics:") func setImportsGraphics(_ value: Bool) {}
    private var allowsUndo = false
    @ObjCMethod("allowsUndo") func cellAllowsUndo() -> Bool { allowsUndo }
    @ObjCMethod("setAllowsUndo:") func setAllowsUndo(_ value: Bool) { allowsUndo = value }
    @ObjCMethod("setScrollable:withDefault:") func setScrollable(_ value: Bool, withDefault: Bool) { scrollable = value }
    @ObjCMethod("type") func cellType() -> Int { type }
    @ObjCMethod("setType:") func setType(_ value: Int) { type = value }
    @ObjCMethod("controlView") func cellControlView() -> NSView? { controlView }
    @ObjCMethod("setControlView:") func setControlView(_ view: NSView?) { controlViewObject = view?.objcObject }
    @ObjCMethod("_setControlView:") func setPrivateControlView(_ view: NSView?) { setControlView(view) }
    @ObjCMethod("menu") func cellMenu() -> NSObject? { nil }
    @ObjCMethod("setMenu:") func setMenu(_ menu: NSObject?) {}
    @ObjCMethod("keyEquivalent") func keyEquivalent() -> String { "" }

    /// NSCellAttribute: disabled 0, state 1, editable 3, highlighted 5,
    /// is bordered 10, ...; others answer 0.
    @ObjCMethod("cellAttribute:")
    func cellAttribute(_ attribute: UInt) -> Int {
        switch attribute {
        case 0: return enabled ? 0 : 1
        case 1: return state
        case 3: return editable ? 1 : 0
        case 5: return highlighted ? 1 : 0
        case 10: return bordered ? 1 : 0
        default: return 0
        }
    }

    @ObjCMethod("setCellAttribute:to:")
    func setCellAttribute(_ attribute: UInt, to value: Int) {
        switch attribute {
        case 0: enabled = value == 0
        case 1: state = value
        case 3: editable = value != 0
        case 5: highlighted = value != 0
        case 10: bordered = value != 0
        default: return
        }
        changed()
    }
    @ObjCMethod("mouseDownFlags") func mouseDownFlags() -> Int { 0 }
    @ObjCMethod("isOpaque") func isOpaque() -> Bool { false }
    @ObjCMethod("userInterfaceLayoutDirection") func userInterfaceLayoutDirection() -> Int { 0 }
    @ObjCMethod("setUserInterfaceLayoutDirection:") func setUserInterfaceLayoutDirection(_ value: Int) {}
    @ObjCMethod("baseWritingDirection") func baseWritingDirection() -> Int { writingDirection }
    @ObjCMethod("setBaseWritingDirection:") func setBaseWritingDirection(_ value: Int) {
        writingDirection = value
        changed()
    }
    @ObjCMethod("copyWithZone:")
    func copy(zone: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer {
        // Another cell of the class, with the same values: a table's data
        // cell is copied for each row it edits.
        let copy = NSCell.objCInstance(Send.object(Send.object(ObjCRuntime.objectClass(objcObject), "alloc"), "init")!, ownership: .adopt)
        copyValues(to: copy)
        return ObjCRuntime.retain(copy.objcObject)!
    }

    func copyValues(to copy: NSCell) {
        copy.writingDirection = writingDirection
        (copy.objectValue, copy.font, copy.alignment, copy.enabled, copy.editable, copy.selectable) =
            (objectValue, font, alignment, enabled, editable, selectable)
        (copy.bordered, copy.bezeled, copy.state, copy.image, copy.tag, copy.lineBreakMode, copy.wraps) =
            (bordered, bezeled, state, image, tag, lineBreakMode, wraps)
        (copy.truncatesLastVisibleLine, copy.backgroundStyle, copy.formatter, copy.type, copy.title) =
            (truncatesLastVisibleLine, backgroundStyle, formatter, type, title)
    }

    // MARK: Geometry and drawing

    var effectiveFont: NSFont { font ?? NSFont.system(size: 13) }

    /// The text the cell shows, as runs in its font and color.
    func textRuns(color: NSColor?) -> [TextRun] {
        let font = effectiveFont
        if let attributed = attributedValue { return Text.runs(attributed, font: font, color: color).runs }
        return [TextRun(text: cellString, font: font, color: color)]
    }

    var textStyle: TextStyle {
        var style = TextStyle()
        style.alignment = alignment
        style.lineBreakMode = wraps ? 0 : (lineBreakMode <= 1 ? 4 : lineBreakMode)
        if let attributed = attributedValue {
            var paragraph = Text.runs(attributed, font: effectiveFont, color: nil).paragraph
            if paragraph != nil { Text.style(paragraph, into: &style) }
            paragraph = nil
        }
        return style
    }

    @ObjCMethod("cellSize") func cellSize() -> CGSize { cellSize(forBounds: CGRect(x: 0, y: 0, width: 10_000, height: 10_000)) }

    @ObjCMethod("cellSizeForBounds:")
    func cellSize(forBounds rect: CGRect) -> CGSize {
        if type == 2, let image { return image.size }
        // As tall as the lines its text field may show: a wrapping label
        // limited to two lines measures two lines of a long title.
        var style = textStyle
        if usesSingleLineMode { style.maximumLines = 1 }
        if let field = controlView?.as(NSTextField.self), field.maximumNumberOfLines > 0 { style.maximumLines = field.maximumNumberOfLines }
        let text = Text.size(textRuns(color: nil), width: wraps ? rect.width - 4 : .infinity, style: style)
        let inset: CGFloat = bezeled ? 6 : bordered ? 4 : 4
        return CGSize(width: text.width + inset, height: max(text.height, Text.lineHeight(effectiveFont)) + (bezeled ? 6 : 0))
    }

    @ObjCMethod("titleRectForBounds:")
    func titleRect(forBounds rect: CGRect) -> CGRect {
        let dx: CGFloat = bezeled ? 3 : 2, dy: CGFloat = bezeled ? 3 : bordered ? 1 : 0
        return CGRect(x: rect.minX + dx, y: rect.minY + dy, width: max(0, rect.width - 2 * dx), height: max(0, rect.height - 2 * dy))
    }

    @ObjCMethod("drawingRectForBounds:") func drawingRect(forBounds rect: CGRect) -> CGRect { titleRect(forBounds: rect) }
    @ObjCMethod("imageRectForBounds:")
    func imageRect(forBounds rect: CGRect) -> CGRect {
        guard rect.width > 0, rect.height > 0,
              let image = Send.object(objcObject, "image") else { return .zero }
        let size = NSImage.objCInstance(image, ownership: .borrow).size
        var fitted = ImageDrawing.fittedRect(for: size, in: rect)
        if type != 2 { fitted.origin.x = rect.minX }
        return fitted
    }

    /// Text color on the cell's background: light text on an emphasized
    /// one, as in a selected table row, for the system's text colors.
    /// A sidebar's group row heading: AppKit draws those in the secondary
    /// label color whatever color the cell has.
    var sourceListHeading = false

    func displayColor(_ color: NSColor?) -> NSColor {
        if sourceListHeading { return NSColor.secondaryLabelColor() }
        let base = color ?? NSColor.controlTextColor()
        if !enabled { return NSColor.disabledControlTextColor() }
        if backgroundStyle == 1, base.catalogName != nil || base.alpha < 1 || (base.red + base.green + base.blue) < 0.5 {
            return NSColor.whiteColor()
        }
        return base
    }

    @ObjCMethod("drawWithFrame:inView:")
    func draw(withFrame frame: CGRect, in view: NSView?) {
        if bezeled || bordered, let context = NSGraphicsContext.currentCG {
            CG.saveGState(context)
            if bezeled {
                CG.setFill(context, NSColor.textBackgroundColor())
                CG.fillRect(context, frame)
            }
            CG.setFill(context, NSColor(white: 0.72, alpha: 1))
            NSFrameRect(frame)
            CG.restoreGState(context)
        }
        typealias F = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, CGRect, UnsafeMutableRawPointer?) -> Void
        unsafeBitCast(ObjCRuntime.msgSend, to: F.self)(objcObject, ObjCRuntime.selector("drawInteriorWithFrame:inView:"), frame, view?.objcObject)
    }

    @ObjCMethod("drawInteriorWithFrame:inView:")
    func drawInterior(withFrame frame: CGRect, in view: NSView?) {
        if type == 2 || (image != nil && cellString.isEmpty) {
            image.map { ImageDrawing.draw($0, fitting: frame) }
            return
        }
        let rect = titleRect(forBounds: frame)
        var style = textStyle
        if truncatesLastVisibleLine || !wraps { style.maximumLines = max(1, Int((rect.height / Text.lineHeight(effectiveFont)).rounded(.down))) }
        if !wraps { style.maximumLines = 1 }
        Text.draw(textRuns(color: displayColor(nil)), in: rect, style: style)
    }

    @ObjCMethod("_drawKeyboardFocusRingWithFrame:inView:")
    func drawKeyboardFocusRing(withFrame frame: CGRect, in view: NSView?) {
        guard focusRingType != 1, let context = NSGraphicsContext.currentCG,
              showsFirstResponder || (view != nil && view?.window?.firstResponderObject == view?.objcObject) else { return }
        CG.saveGState(context)
        CG.stroke(CG.roundedRect(frame.insetBy(dx: 1, dy: 1), radius: 3),
                  NSColor.keyboardFocusIndicatorColor(), width: 2, in: context)
        CG.restoreGState(context)
    }

    @ObjCMethod("drawFocusRingMaskWithFrame:inView:") func drawFocusRingMask(withFrame frame: CGRect, in view: NSView?) {}
    @ObjCMethod("focusRingMaskBoundsForFrame:inView:") func focusRingMaskBounds(forFrame frame: CGRect, in view: NSView?) -> CGRect { frame }
    @ObjCMethod("calcDrawInfo:") func calcDrawInfo(_ rect: CGRect) {}

    @ObjCMethod("trackMouse:inRect:ofView:untilMouseUp:")
    func trackMouse(_ event: NSObject?, in rect: CGRect, of view: NSView?, untilMouseUp: Bool) -> Bool { true }
    @ObjCMethod("hitTestForEvent:inRect:ofView:") func hitTest(for event: NSObject?, in rect: CGRect, of view: NSView?) -> UInt { 1 }
    @ObjCMethod("expansionFrameWithFrame:inView:") func expansionFrame(withFrame frame: CGRect, in view: NSView?) -> CGRect { .zero }
    @ObjCMethod("editWithFrame:inView:editor:delegate:event:")
    func edit(withFrame frame: CGRect, in view: NSView?, editor: NSObject?, delegate: NSObject?, event: NSObject?) {}
    @ObjCMethod("selectWithFrame:inView:editor:delegate:start:length:")
    func select(withFrame frame: CGRect, in view: NSView?, editor: NSObject?, delegate: NSObject?, start: Int, length: Int) {}
    @ObjCMethod("endEditing:") func endEditing(_ editor: NSObject?) {}
}

/// Images drawn inside a rectangle: scaled down proportionally to fit,
/// centered.
enum ImageDrawing {
    static func draw(_ image: NSImage, fitting frame: CGRect, scaleUp: Bool = false, tint: NSColor? = nil, fraction: CGFloat = 1) {
        let rect = fittedRect(for: image.size, in: frame, scaleUp: scaleUp)
        if rect.width > 0, rect.height > 0 { image.draw(in: rect, fraction: fraction, tint: tint) }
    }

    static func fittedRect(for size: CGSize, in frame: CGRect, scaleUp: Bool = false) -> CGRect {
        guard size.width > 0, size.height > 0 else { return .zero }
        var scale = min(frame.width / size.width, frame.height / size.height)
        if !scaleUp { scale = min(scale, 1) }
        let drawn = CGSize(width: size.width * scale, height: size.height * scale)
        return CGRect(x: frame.midX - drawn.width / 2, y: frame.midY - drawn.height / 2, width: drawn.width, height: drawn.height)
    }
}

extension CGRect {
    var midX: CGFloat { origin.x + size.width / 2 }
    var midY: CGFloat { origin.y + size.height / 2 }
    func insetBy(dx: CGFloat, dy: CGFloat) -> CGRect {
        CGRect(x: minX + dx, y: minY + dy, width: max(0, width - 2 * dx), height: max(0, height - 2 * dy))
    }
}

@ObjCClass("NSActionCell")
open class NSActionCell: NSCell {
    override public class var objCInstanceVariables: [ObjCInstanceVariable] {
        [ObjCInstanceVariable("_target", types: "@"),
         ObjCInstanceVariable("_controlView", types: "@")]
    }

    // Older NSActionCell subclasses access _controlView directly. Use the
    // same unretained slot for those writes and the NSCell accessors.
    private static let controlViewOffset = ObjCRuntime.ivarOffset(NSActionCell.objCClass, "_controlView")!
    override var controlViewObject: UnsafeMutableRawPointer? {
        get { objcObject.load(fromByteOffset: Self.controlViewOffset, as: UnsafeMutableRawPointer?.self) }
        set { objcObject.storeBytes(of: newValue, toByteOffset: Self.controlViewOffset, as: UnsafeMutableRawPointer?.self) }
    }

    /// Not retained.
    var target: UnsafeMutableRawPointer?
    var action: ObjCSelector?

    @ObjCMethod("target") func cellTarget() -> NSObject? { target.map(NSObject.init) }
    @ObjCMethod("setTarget:") func setTarget(_ value: NSObject?) { target = value?.objcObject }
    @ObjCMethod("action") func cellAction() -> ObjCSelector? { action }
    @ObjCMethod("setAction:") func setAction(_ value: ObjCSelector?) { action = value }
}

@ObjCClass("NSTextFieldCell")
open class NSTextFieldCell: NSActionCell {
    var textColor: NSColor?
    var backgroundColor: NSColor?
    var drawsBackground = false
    var placeholder: NSObject?
    /// NSTextFieldBezelStyle: square 0, rounded 1.
    var bezelStyle: UInt = 0

    @ObjCMethod("init")
    public required init() {
        super.init()
        editable = true
        selectable = true
    }

    @ObjCMethod("initTextCell:")
    public required init(textCell text: String?) { super.init(textCell: text) }

    @ObjCMethod("initImageCell:")
    public required init(imageCell image: NSImage?) { super.init(imageCell: image) }

    @ObjCMethod("initWithCoder:")
    public required init(coder: NSObject?) {
        super.init(coder: coder)
        guard let coder else { return }
        let decoded = Coder(coder: coder)
        textColor = decoded.object("NSTextColor")?.as(NSColor.self)
        backgroundColor = decoded.object("NSBackgroundColor")?.as(NSColor.self)
        drawsBackground = decoded.bool("NSDrawsBackground")
        placeholder = decoded.object("NSPlaceholderString")
        bezelStyle = UInt(decoded.integer("NSTextBezelStyle"))
        type = 1
    }

    @ObjCMethod("encodeWithCoder:")
    override func encode(with coder: NSObject?) {
        super.encode(with: coder)
        guard let coder else { return }
        let encoder = Encoder(coder: coder)
        encoder.object(textColor, "NSTextColor")
        encoder.object(backgroundColor, "NSBackgroundColor")
        if drawsBackground { encoder.bool(true, "NSDrawsBackground") }
        encoder.object(placeholder, "NSPlaceholderString")
        if bezelStyle != 0 { encoder.integer(Int(bezelStyle), "NSTextBezelStyle") }
    }

    @ObjCMethod("textColor") func cellTextColor() -> NSColor? { textColor ?? NSColor.controlTextColor() }
    @ObjCMethod("setTextColor:") func setTextColor(_ color: NSColor?) { textColor = color; changed() }
    @ObjCMethod("backgroundColor") func cellBackgroundColor() -> NSColor? { backgroundColor }
    @ObjCMethod("setBackgroundColor:") func setBackgroundColor(_ color: NSColor?) { backgroundColor = color; changed() }
    @ObjCMethod("drawsBackground") func cellDrawsBackground() -> Bool { drawsBackground }
    @ObjCMethod("setDrawsBackground:") func setDrawsBackground(_ value: Bool) { drawsBackground = value; changed() }
    @ObjCMethod("placeholderString")
    func placeholderString() -> String? { placeholder.map { $0.responds(to: "UTF8String") ? $0.stringValue : (Send.object($0.objcObject, "string").map { String(objCArgument: $0) } ?? "") } }
    @ObjCMethod("setPlaceholderString:") func setPlaceholderString(_ value: String?) { placeholder = value?.objCArgument().map(NSObject.init); changed() }
    @ObjCMethod("placeholderAttributedString") func placeholderAttributedString() -> NSObject? { placeholder }
    @ObjCMethod("setPlaceholderAttributedString:") func setPlaceholderAttributedString(_ value: NSObject?) { placeholder = value; changed() }
    @ObjCMethod("bezelStyle") func cellBezelStyle() -> UInt { bezelStyle }
    @ObjCMethod("setBezelStyle:") func setBezelStyle(_ value: UInt) { bezelStyle = value; changed() }
    @ObjCMethod("setUpFieldEditorAttributes:") func setUpFieldEditorAttributes(_ editor: NSObject?) -> NSObject? { editor }
    @ObjCMethod("allowedInputSourceLocales") func allowedInputSourceLocales() -> NSObject? { nil }

    override func copyValues(to copy: NSCell) {
        super.copyValues(to: copy)
        guard let copy = copy.as(NSTextFieldCell.self) else { return }
        (copy.textColor, copy.backgroundColor, copy.drawsBackground, copy.placeholder, copy.bezelStyle) =
            (textColor, backgroundColor, drawsBackground, placeholder, bezelStyle)
    }

    @ObjCMethod("drawWithFrame:inView:")
    override func draw(withFrame frame: CGRect, in view: NSView?) {
        guard let context = NSGraphicsContext.currentCG else { return }
        CG.saveGState(context)
        if bezeled {
            CG.setFill(context, (drawsBackground ? backgroundColor : nil) ?? NSColor.textBackgroundColor())
            if bezelStyle == 1 {
                CG.fill(CG.roundedRect(frame.insetBy(dx: 0.5, dy: 0.5), radius: frame.height / 2), backgroundColor ?? NSColor.textBackgroundColor(), in: context)
                CG.stroke(CG.roundedRect(frame.insetBy(dx: 0.5, dy: 0.5), radius: frame.height / 2), NSColor(white: 0.75, alpha: 1), in: context)
            } else {
                CG.fillRect(context, frame)
                CG.setFill(context, NSColor(white: 0.75, alpha: 1))
                NSFrameRect(frame)
            }
        } else if drawsBackground, let backgroundColor {
            CG.setFill(context, backgroundColor)
            CG.fillRect(context, frame)
        }
        if bordered && !bezeled {
            CG.setFill(context, NSColor(white: 0.6, alpha: 1))
            NSFrameRect(frame)
        }
        CG.restoreGState(context)
        typealias F = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, CGRect, UnsafeMutableRawPointer?) -> Void
        unsafeBitCast(ObjCRuntime.msgSend, to: F.self)(objcObject, ObjCRuntime.selector("drawInteriorWithFrame:inView:"), frame, view?.objcObject)
    }

    @ObjCMethod("drawInteriorWithFrame:inView:")
    override func drawInterior(withFrame frame: CGRect, in view: NSView?) {
        drawText(in: titleRect(forBounds: frame), view: view)
    }

    // Measure the displayed runs, including secure fields' bullets.
    private func advanceTo(_ offset: Int, in line: Text.Line) -> CGFloat {
        var remaining = offset
        var advance: CGFloat = 0
        for piece in line.pieces {
            if remaining < piece.run.text.count {
                return advance + Text.width(String(piece.run.text.prefix(remaining)), font: piece.run.font)
            }
            advance += piece.width
            remaining -= piece.run.text.count
        }
        return advance
    }

    /// A double-click targets the character under the pointer, even on its
    /// right half. A single click targets the nearest caret boundary.
    func insertionOffset(at x: CGFloat, in bounds: CGRect, character: Bool = false) -> Int? {
        let rect = titleRect(forBounds: bounds)
        var style = textStyle
        if !wraps || usesSingleLineMode { style.maximumLines = 1 }
        let lines = Text.layout(textRuns(color: nil), width: rect.width > 0 ? rect.width : .infinity, style: style)
        guard let line = lines.first else { return 0 }
        guard lines.count == 1 else { return nil }
        let origin = style.alignment == 2 ? rect.maxX - line.width : style.alignment == 1 ? rect.midX - line.width / 2 : rect.minX
        let distance = x - origin
        var low = 0, high = line.text.count
        while low < high {
            let mid = (low + high) / 2
            let end = advanceTo(mid + 1, in: line)
            let boundary = character ? end : (advanceTo(mid, in: line) + end) / 2
            if distance < boundary { high = mid } else { low = mid + 1 }
        }
        return low
    }

    func drawText(in rect: CGRect, view: NSView?) {
        var style = textStyle
        let lineHeight = Text.lineHeight(effectiveFont)
        if !wraps || usesSingleLineMode { style.maximumLines = 1 } else if truncatesLastVisibleLine {
            style.maximumLines = max(1, Int((rect.height / lineHeight).rounded(.down)))
        } else {
            // Lines past the field's limit, or below its frame, which
            // AppKit clips away, are left out.
            let fitting = max(1, Int(((rect.height + 1) / lineHeight).rounded(.down)))
            style.maximumLines = style.maximumLines > 0 ? min(style.maximumLines, fitting) : fitting
        }
        if let field = view?.as(NSTextField.self), field.maximumNumberOfLines > 0, wraps, !usesSingleLineMode {
            style.maximumLines = style.maximumLines > 0 ? min(style.maximumLines, field.maximumNumberOfLines) : field.maximumNumberOfLines
        }
        var runs = textRuns(color: displayColor(textColor))
        let editing = view?.as(NSTextField.self)?.editing == true
        if runs.allSatisfy({ $0.text.isEmpty }), let placeholder, !editing {
            if placeholder.responds(to: "UTF8String") {
                runs = [TextRun(text: placeholder.stringValue, font: effectiveFont, color: NSColor.placeholderTextColor())]
            } else {
                runs = Text.runs(placeholder, font: effectiveFont, color: NSColor.placeholderTextColor()).runs
            }
        }
        // One line centered in a bezeled field's height.
        var textRect = rect
        if bezeled, style.maximumLines == 1 {
            let top = ((rect.height - lineHeight) / 2).rounded(.down)
            textRect = CGRect(x: rect.minX, y: rect.minY + max(0, top), width: rect.width, height: lineHeight)
            if view?.flipped == false { textRect.origin.y = rect.maxY - max(0, top) - lineHeight }
        }
        if !editable, !bezeled, !bordered, style.maximumLines == 1 {
            Text.drawFittingTitle(runs, in: textRect, style: style)
            return
        }
        let lines = Text.layout(runs, width: textRect.width > 0 ? textRect.width : .infinity, style: style)
        func lineOrigin(_ row: Int) -> CGPoint {
            let width = lines.isEmpty ? 0 : lines[row].width
            let x = style.alignment == 2 ? textRect.maxX - width : style.alignment == 1 ? textRect.midX - width / 2 : textRect.minX
            let top = CGFloat(row) * lineHeight
            let y = NSGraphicsContext.current?.flipped == true ? textRect.minY + top : textRect.maxY - top - lineHeight
            return CGPoint(x: x, y: y)
        }
        let selection = editing ? view?.as(NSTextField.self)?.fieldSelection : nil
        if let selection, !selection.isEmpty, let context = NSGraphicsContext.currentCG {
            CG.saveGState(context)
            CG.clipToRect(context, textRect)
            CG.setFill(context, NSColor.selectedTextBackgroundColor())
            var start = 0
            for (row, line) in lines.enumerated() {
                let end = start + line.text.count
                let range = selection.clamped(to: start..<end)
                defer { start = end }
                guard !range.isEmpty else { continue }
                let origin = lineOrigin(row)
                let left = advanceTo(range.lowerBound - start, in: line)
                let right = advanceTo(range.upperBound - start, in: line)
                CG.fillRect(context, CGRect(x: origin.x + left, y: origin.y, width: right - left, height: lineHeight))
            }
            CG.restoreGState(context)
        }
        Text.draw(lines, in: textRect, style: style)
        if let selection, selection.isEmpty, let context = NSGraphicsContext.currentCG {
            var row = max(0, lines.count - 1)
            var advance = lines.last?.width ?? 0
            var remaining = selection.lowerBound
            for (index, line) in lines.enumerated() {
                if remaining > line.text.count {
                    remaining -= line.text.count
                    continue
                }
                row = index
                advance = advanceTo(remaining, in: line)
                break
            }
            let origin = lineOrigin(row)
            let x = origin.x + advance
            let y = origin.y
            CG.saveGState(context)
            CG.setFill(context, NSColor.textColor())
            CG.fillRect(context, CGRect(x: min(x, textRect.maxX - 1), y: y, width: 1, height: lineHeight))
            CG.restoreGState(context)
        }
    }
}

/// AppKit's private text field cell with an image before its text, as a
/// list of files shows each with its icon (Xcode's file names are one).
@ObjCClass("NSImageTextFieldCell")
open class NSImageTextFieldCell: NSTextFieldCell {
    /// The image's square: the cell's height, at most 16 points.
    func imageRect(for frame: CGRect) -> CGRect {
        let side = min(16, frame.height)
        return CGRect(x: frame.minX + 2, y: (frame.midY - side / 2).rounded(), width: side, height: side)
    }

    @ObjCMethod("titleRectForBounds:")
    override func titleRect(forBounds rect: CGRect) -> CGRect {
        let base = super.titleRect(forBounds: rect)
        guard image != nil else { return base }
        let shift = imageRect(for: rect).maxX + 3 - rect.minX
        return CGRect(x: base.minX + shift, y: base.minY, width: max(0, base.width - shift), height: base.height)
    }

    @ObjCMethod("imageRectForBounds:")
    override func imageRect(forBounds rect: CGRect) -> CGRect { image == nil ? .zero : imageRect(for: rect) }

    @ObjCMethod("drawInteriorWithFrame:inView:")
    override func drawInterior(withFrame frame: CGRect, in view: NSView?) {
        image?.draw(in: imageRect(for: frame), fraction: enabled ? 1 : 0.5)
        super.drawInterior(withFrame: frame, in: view)
    }
}

@ObjCClass("NSSecureTextFieldCell")
open class NSSecureTextFieldCell: NSTextFieldCell {
    override func textRuns(color: NSColor?) -> [TextRun] {
        [TextRun(text: String(repeating: "•", count: cellString.count), font: effectiveFont, color: color)]
    }
}

@ObjCClass("NSSearchFieldCell")
open class NSSearchFieldCell: NSTextFieldCell {
    // The 64-bit ProKit search cell loads _searchMenu at offset 0x80.
    // Account for the inherited text-cell fields absent from our layout.
    override public class var objCInstanceVariables: [ObjCInstanceVariable] {
        var fields = [ObjCInstanceVariable("_textCellStorage", size: 40, alignment: 3, types: "[40C]"),
                      ObjCInstanceVariable("_sfFlags", size: 4, alignment: 2, types: "I")]
        fields += ["_searchButtonCell", "_cancelButtonCell", "_searchMenuTemplate", "_recentsAutosaveName",
                   "_recentSearches", "_searchMenu", "_partialStringTimer"].map { ObjCInstanceVariable($0, types: "@") }
        return fields
    }

    @ObjCMethod("_placeholderString") final func searchPlaceholder() -> String? { placeholderString() }
    @ObjCMethod("_placeholderAttributedString") final func searchAttributedPlaceholder() -> NSObject? { placeholderAttributedString() }

    private var menuTemplate: NSObject?
    private var searchMenu: NSObject?
    var searchOptions: NSMenu? { searchMenu?.as(NSMenu.self) }

    var sendsWholeSearchString = false

    @ObjCMethod("encodeWithCoder:")
    override func encode(with coder: NSObject?) {
        super.encode(with: coder)
        if let coder, sendsWholeSearchString { Encoder(coder: coder).bool(true, "NSSendsWholeSearchString") }
    }

    @ObjCMethod("initWithCoder:")
    public required init(coder: NSObject?) {
        super.init(coder: coder)
        if let coder { sendsWholeSearchString = Coder(coder: coder).bool("NSSendsWholeSearchString") }
        bezeled = true
        bezelStyle = 1
    }

    @ObjCMethod("init")
    public required init() {
        super.init()
        bezeled = true
        bezelStyle = 1
    }

    @ObjCMethod("initTextCell:")
    public required init(textCell text: String?) { super.init(textCell: text) }

    @ObjCMethod("initImageCell:")
    public required init(imageCell image: NSImage?) { super.init(imageCell: image) }

    private var searchInset: CGFloat { searchOptions == nil ? 22 : 29 }

    /// Room for the magnifying glass and optional menu indicator.
    @ObjCMethod("titleRectForBounds:")
    override func titleRect(forBounds rect: CGRect) -> CGRect {
        CGRect(x: rect.minX + searchInset, y: rect.minY + 3, width: max(0, rect.width - searchInset - 22), height: max(0, rect.height - 6))
    }

    @ObjCMethod("searchTextRectForBounds:") func searchTextRect(forBounds rect: CGRect) -> CGRect { titleRect(forBounds: rect) }
    @ObjCMethod("searchButtonRectForBounds:") func searchButtonRect(forBounds rect: CGRect) -> CGRect { CGRect(x: rect.minX + 4, y: rect.minY, width: searchInset - 6, height: rect.height) }
    @ObjCMethod("cancelButtonRectForBounds:") func cancelButtonRect(forBounds rect: CGRect) -> CGRect { CGRect(x: rect.maxX - 20, y: rect.minY, width: 16, height: rect.height) }
    @ObjCMethod("sendsWholeSearchString") func cellSendsWholeSearchString() -> Bool { sendsWholeSearchString }
    @ObjCMethod("setSendsWholeSearchString:") func setSendsWholeSearchString(_ value: Bool) { sendsWholeSearchString = value }
    @ObjCMethod("setSendsSearchStringImmediately:") func setSendsSearchStringImmediately(_ value: Bool) {}
    @ObjCMethod("setMaximumRecents:") func setMaximumRecents(_ value: Int) {}
    @ObjCMethod("setRecentsAutosaveName:") func setRecentsAutosaveName(_ value: NSObject?) {}
    @ObjCMethod("setSearchMenuTemplate:")
    func setSearchMenuTemplate(_ value: NSObject?) {
        menuTemplate = value
        if let offset = ObjCRuntime.ivarOffset(NSSearchFieldCell.objCClass, "_searchMenuTemplate") {
            objcObject.storeBytes(of: value?.objcObject, toByteOffset: offset, as: UnsafeMutableRawPointer?.self)
        }
        Send.void(objcObject, "_updateSearchMenu")
    }

    @ObjCMethod("searchMenuTemplate") func searchMenuTemplate() -> NSObject? { menuTemplate }
    @ObjCMethod("_searchMenuTemplate") final func privateSearchMenuTemplate() -> NSObject? { menuTemplate }
    // A nib may connect the template outlet before it connects the menu
    // items to their targets. Copy again once all connections are in place.
    @ObjCMethod("awakeFromNib")
    func awakeSearchCell() {
        if menuTemplate != nil { Send.void(objcObject, "_updateSearchMenu") }
    }

    @ObjCMethod("_updateSearchMenu")
    final func updateSearchMenu() {
        if let template = menuTemplate?.as(NSMenu.self),
           Send.responds(objcObject, "searchMenuFactoryClass"),
           let factory = Send.object(objcObject, "searchMenuFactoryClass") {
            searchMenu = template.copyMenu(using: factory)
        } else {
            searchMenu = menuTemplate.flatMap { Send.object($0.objcObject, "copy") }
                .map { NSObject(objcObject: $0, ownership: .adopt) }
        }
        if let offset = ObjCRuntime.ivarOffset(NSSearchFieldCell.objCClass, "_searchMenu") {
            objcObject.storeBytes(of: searchMenu?.objcObject, toByteOffset: offset, as: UnsafeMutableRawPointer?.self)
        }
        changed()
    }
    @ObjCMethod("cancelButtonCell") func cancelButtonCell() -> NSObject? { nil }
    @ObjCMethod("searchButtonCell") func searchButtonCell() -> NSObject? { nil }

    @ObjCMethod("drawWithFrame:inView:")
    override func draw(withFrame frame: CGRect, in view: NSView?) {
        super.draw(withFrame: frame, in: view)
        guard let context = NSGraphicsContext.currentCG else { return }
        // The magnifying glass: a circle and its handle.
        let flipped = NSGraphicsContext.current?.flipped ?? false
        let cy = frame.midY + (flipped ? -1 : 1)
        let circle = CGRect(x: frame.minX + 7, y: cy - 4.5, width: 8, height: 8)
        CG.stroke(CG.ready ? { let p = CG.pathCreateMutable(); CG.pathAddEllipseInRect(p, nil, circle); return p }() : nil,
                  NSColor.secondaryLabelColor(), width: 1.3, in: context)
        let handleY = flipped ? circle.maxY : circle.minY
        CG.stroke(CG.polygon([CGPoint(x: circle.maxX - 1.2, y: handleY + (flipped ? -1.2 : 1.2)), CGPoint(x: circle.maxX + 2.5, y: handleY + (flipped ? 2.5 : -2.5))]),
                  NSColor.secondaryLabelColor(), width: 1.5, in: context)

        if searchOptions != nil, frame.width >= 51 {
            let x = frame.minX + 22, dy: CGFloat = flipped ? 2 : -2
            CG.fill(CG.polygon([CGPoint(x: x - 3, y: cy - dy / 2), CGPoint(x: x + 3, y: cy - dy / 2),
                                CGPoint(x: x, y: cy + dy)]), NSColor.secondaryLabelColor(), in: context)
        }

        guard !cellString.isEmpty, frame.width >= 44, frame.height >= 14 else { return }
        let button = cancelButtonRect(forBounds: frame)
        let x = button.midX, y = button.midY
        let disc = CGRect(x: x - 6, y: y - 6, width: 12, height: 12)
        CG.fill(CG.roundedRect(disc, radius: 6), NSColor.secondaryLabelColor(), in: context)
        for offset: CGFloat in [-2.5, 2.5] {
            let cross = [CGPoint(x: x - 2.5, y: y - offset), CGPoint(x: x + 2.5, y: y + offset)]
            CG.stroke(CG.polygon(cross), NSColor.textBackgroundColor(), width: 1.3, in: context)
        }
    }
}

@ObjCClass("NSComboBoxCell")
open class NSComboBoxCell: NSTextFieldCell {
    var items: [NSObject] = []

    @ObjCMethod("initWithCoder:")
    public required init(coder: NSObject?) {
        super.init(coder: coder)
        if let coder { items = Coder(coder: coder).array("NSPopUpListData") }
        bezeled = true
    }

    @ObjCMethod("init")
    public required init() { super.init() }
    @ObjCMethod("initTextCell:")
    public required init(textCell text: String?) { super.init(textCell: text) }
    @ObjCMethod("initImageCell:")
    public required init(imageCell image: NSImage?) { super.init(imageCell: image) }

    // NSComboBoxCell's own, for a cell a table column draws with (Property
    // List Editor's), which has no combo box to set them through. Its data
    // source is asked with the cell's selectors.
    /// Not retained.
    var dataSourceObject: UnsafeMutableRawPointer?
    var usesDataSource = false
    var completes = false
    var visibleItems = 5
    var buttonBordered = true
    var hasVerticalScroller = true
    var itemHeight: CGFloat = 16

    @ObjCMethod("numberOfItems")
    func numberOfItems() -> Int {
        if usesDataSource, let dataSourceObject { return Send.integer(dataSourceObject, "numberOfItemsInComboBoxCell:", objcObject) }
        return items.count
    }
    @ObjCMethod("itemObjectValueAtIndex:")
    func itemObjectValue(at index: Int) -> NSObject? {
        if usesDataSource, let dataSourceObject {
            return Send.object(dataSourceObject, "comboBoxCell:objectValueForItemAtIndex:", objcObject, nil, index, skipSecond: true).map(NSObject.init)
        }
        return items.indices.contains(index) ? items[index] : nil
    }
    @ObjCMethod("objectValues") func objectValues() -> NSObject { NSMutableArray.of(items) }
    @ObjCMethod("addItemWithObjectValue:") func addItem(withObjectValue value: NSObject?) { if let value { items.append(value) } }
    @ObjCMethod("addItemsWithObjectValues:")
    func addItems(withObjectValues values: NSObject?) { items += values?.as(NSArray.self)?.elements ?? [] }
    @ObjCMethod("insertItemWithObjectValue:atIndex:")
    func insertItem(withObjectValue value: NSObject?, at index: Int) {
        if let value { items.insert(value, at: min(max(index, 0), items.count)) }
    }
    @ObjCMethod("removeItemWithObjectValue:")
    func removeItem(withObjectValue value: NSObject?) { items.removeAll { $0.objcObject == value?.objcObject || $0.stringValue == value?.stringValue } }
    @ObjCMethod("removeItemAtIndex:") func removeItem(at index: Int) { if items.indices.contains(index) { items.remove(at: index) } }
    @ObjCMethod("removeAllItems") func removeAllItems() { items = [] }
    @ObjCMethod("indexOfItemWithObjectValue:")
    func indexOfItem(withObjectValue value: NSObject?) -> Int { items.firstIndex { $0.stringValue == value?.stringValue } ?? -1 }
    @ObjCMethod("indexOfSelectedItem")
    func indexOfSelectedItem() -> Int {
        let current = cellObjectValue()?.stringValue
        return (0..<numberOfItems()).first { itemObjectValue(at: $0)?.stringValue == current } ?? -1
    }
    @ObjCMethod("selectItemAtIndex:") func selectItem(at index: Int) { if let value = itemObjectValue(at: index) { setObjectValue(value) } }
    @ObjCMethod("selectItemWithObjectValue:") func selectItem(withObjectValue value: NSObject?) { setObjectValue(value) }
    @ObjCMethod("deselectItemAtIndex:") func deselectItem(at index: Int) {}
    @ObjCMethod("objectValueOfSelectedItem") func objectValueOfSelectedItem() -> NSObject? { itemObjectValue(at: indexOfSelectedItem()) }
    @ObjCMethod("usesDataSource") func cellUsesDataSource() -> Bool { usesDataSource }
    @ObjCMethod("setUsesDataSource:") func setUsesDataSource(_ value: Bool) { usesDataSource = value }
    @ObjCMethod("dataSource") func cellDataSource() -> NSObject? { dataSourceObject.map(NSObject.init) }
    @ObjCMethod("setDataSource:") func setDataSource(_ value: NSObject?) { dataSourceObject = value?.objcObject }
    @ObjCMethod("completes") func cellCompletes() -> Bool { completes }
    @ObjCMethod("setCompletes:") func setCompletes(_ value: Bool) { completes = value }
    @ObjCMethod("numberOfVisibleItems") func numberOfVisibleItems() -> Int { visibleItems }
    @ObjCMethod("setNumberOfVisibleItems:") func setNumberOfVisibleItems(_ value: Int) { visibleItems = value }
    @ObjCMethod("hasVerticalScroller") func cellHasVerticalScroller() -> Bool { hasVerticalScroller }
    @ObjCMethod("setHasVerticalScroller:") func setHasVerticalScroller(_ value: Bool) { hasVerticalScroller = value }
    @ObjCMethod("itemHeight") func cellItemHeight() -> CGFloat { itemHeight }
    @ObjCMethod("setItemHeight:") func setItemHeight(_ value: CGFloat) { itemHeight = value }
    @ObjCMethod("intercellSpacing") func intercellSpacing() -> CGSize { CGSize(width: 3, height: 2) }
    @ObjCMethod("setIntercellSpacing:") func setIntercellSpacing(_ value: CGSize) {}
    @ObjCMethod("isButtonBordered") func isButtonBordered() -> Bool { buttonBordered }
    @ObjCMethod("setButtonBordered:") func setButtonBordered(_ value: Bool) { buttonBordered = value }
    @ObjCMethod("reloadData") func reloadData() {}
    @ObjCMethod("noteNumberOfItemsChanged") func noteNumberOfItemsChanged() {}
    @ObjCMethod("scrollItemAtIndexToTop:") func scrollItemAtIndexToTop(_ index: Int) {}
    @ObjCMethod("scrollItemAtIndexToVisible:") func scrollItemAtIndexToVisible(_ index: Int) {}
    @ObjCMethod("completedString:")
    func completedString(_ string: String?) -> String? {
        guard let string, !string.isEmpty else { return nil }
        return (0..<numberOfItems()).lazy.compactMap { self.itemObjectValue(at: $0)?.stringValue }.first { $0.hasPrefix(string) }
    }

    @ObjCMethod("titleRectForBounds:")
    override func titleRect(forBounds rect: CGRect) -> CGRect {
        CGRect(x: rect.minX + 3, y: rect.minY + 3, width: max(0, rect.width - 26), height: max(0, rect.height - 6))
    }

    @ObjCMethod("drawWithFrame:inView:")
    override func draw(withFrame frame: CGRect, in view: NSView?) {
        super.draw(withFrame: frame, in: view)
        guard let context = NSGraphicsContext.currentCG else { return }
        let button = CGRect(x: frame.maxX - 20, y: frame.minY + 2, width: 18, height: frame.height - 4)
        CG.fill(CG.roundedRect(button, radius: 4), NSColor.controlAccentColor(), in: context)
        Arrows.draw(in: button, color: NSColor.whiteColor(), context: context, double: false)
    }
}

/// The chevrons of pop-up buttons and combo boxes.
enum Arrows {
    static func draw(in rect: CGRect, color: NSColor, context: CGRef, double: Bool) {
        let flipped = NSGraphicsContext.current?.flipped ?? false
        let cx = rect.midX, cy = rect.midY
        func chevron(_ dy: CGFloat, up: Bool) {
            let tip = cy + (flipped ? -dy : dy)
            let sign: CGFloat = (up != flipped) ? -1 : 1
            CG.stroke(polyline([CGPoint(x: cx - 3, y: tip + sign * 2.5), CGPoint(x: cx, y: tip), CGPoint(x: cx + 3, y: tip + sign * 2.5)]),
                      color, width: 1.4, in: context)
        }
        if double {
            chevron(4, up: true)
            chevron(-4, up: false)
        } else {
            chevron(-1.5, up: false)
        }
    }

    static func polyline(_ points: [CGPoint]) -> CGRef? {
        guard CG.ready, let first = points.first, let path = CG.pathCreateMutable() else { return nil }
        CG.pathMoveToPoint(path, nil, first.x, first.y)
        for point in points.dropFirst() { CG.pathAddLineToPoint(path, nil, point.x, point.y) }
        return path
    }
}

/// The image a check box or radio button shows, by its system name:
/// "NSSwitch" or "NSRadioButton".
@ObjCClass("NSButtonImageSource")
open class NSButtonImageSource: NSObject {
    var name = ""

    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCMethod("_initWithName:propertyList:")
    func initialize(name: String?, propertyList: NSObject?) -> Self {
        self.name = name ?? ""
        return self
    }

    @ObjCMethod("initWithCoder:")
    public required init(coder: NSObject?) {
        super.init()
        if let coder { name = Coder(coder: coder).string("NSImageName") ?? "" }
    }

    @ObjCMethod("encodeWithCoder:")
    func encode(with coder: NSObject?) {
        if let coder { Encoder(coder: coder).string(name, "NSImageName") }
    }
}

/// NSButtonType: momentary light 0, push on/off 1, toggle 2, switch (check
/// box) 3, radio 4, momentary change 5, on/off 6, momentary push in 7.
/// NSBezelStyle: rounded 1, regular square 2, disclosure 5, shadowless
/// square 6, circular 7, textured square 8, help 9, small square 10,
/// textured rounded 11, round rect 12, recessed 13, rounded disclosure 14,
/// inline 15.
@ObjCClass("NSButtonCell")
open class NSButtonCell: NSActionCell {
    // AppKit's private methods that Xcode 4's Interface Builder swizzles,
    // so they must be here.
    /// Whether the default button's pulse is running: it never is.
    @ObjCMethod("_isAnimatingDefaultCell") func isAnimatingDefaultCell() -> Bool { false }
    @ObjCClassMethod("_defaultButtonCycleValue") static func defaultButtonCycleValue() -> Double { -1 }
    @ObjCMethod("_wantsHeartBeat") func wantsHeartBeat() -> Bool { enabled && keyEquivalentValue == "\r" }

    /// AppKit's instance variables, which Interface Builder reads and
    /// writes itself (it sets a bit of the flags when the alternate image
    /// is a key equivalent's font). They aren't what the cell draws from.
    override public class var objCInstanceVariables: [ObjCInstanceVariable] {
        let size = MemoryLayout<Int>.size
        return [ObjCInstanceVariable("_altContents", types: "@"),
         ObjCInstanceVariable("_sound", types: "@"),
         ObjCInstanceVariable("_keyEquivalent", types: "@"),
         ObjCInstanceVariable("_bcFlags2", size: 4, alignment: 2, types: "I"),
         ObjCInstanceVariable("_periodicDelay", size: 2, alignment: 1, types: "S"),
         ObjCInstanceVariable("_periodicInterval", size: 2, alignment: 1, types: "S"),
         ObjCInstanceVariable("_bcFlags", size: 4, alignment: 2, types: "I"),
         ObjCInstanceVariable("_normalImage", types: "@"),
         ObjCInstanceVariable("_alternateImageOrKeyEquivalentFont", types: "@"),
         ObjCInstanceVariable("_perryMaximumNumberOfLines", size: size,
                              alignment: size == 8 ? 3 : 2, types: size == 8 ? "q" : "i")]
    }

    private static let maximumNumberOfLinesOffset = ObjCRuntime.ivarOffset(NSButtonCell.objCClass, "_perryMaximumNumberOfLines")!

    @ObjCMethod("_maximumNumberOfLines")
    final func maximumNumberOfLines() -> Int {
        objcObject.load(fromByteOffset: Self.maximumNumberOfLinesOffset, as: Int.self)
    }

    @ObjCMethod("_setMaximumNumberOfLines:")
    final func setMaximumNumberOfLines(_ lines: Int) {
        guard lines != maximumNumberOfLines() else { return }
        objcObject.storeBytes(of: lines, toByteOffset: Self.maximumNumberOfLinesOffset, as: Int.self)
        changed()
    }

    private var gradient: UInt = 0
    @ObjCMethod("gradientType") func gradientType() -> UInt { gradient }
    @ObjCMethod("setGradientType:") func setGradientType(_ value: UInt) { gradient = value }

    @ObjCMethod("_hasTitle")
    final func hasTitle() -> Bool { imagePosition != 1 && (!title.isEmpty || !alternateTitle.isEmpty) }
    @ObjCMethod("_hasImage")
    final func hasImage() -> Bool { imagePosition != 0 && (image != nil || alternateImage != nil) }
    @ObjCMethod("_shouldDrawBezel")
    final func shouldDrawBezel() -> Bool { bordered && !transparent }

    var alternateTitle = ""
    var alternateImage: NSImage?
    var keyEquivalentValue = ""
    var keyEquivalentModifierMask: UInt = 0
    var buttonType: UInt = 7
    private var stateStyleMask: Int?
    var bezelStyle: UInt = 1
    var imagePosition: UInt = 0
    private var menuItem: NSMenuItem?
    var imageScaling: UInt = 0
    private var drawsBackground = true
    @ObjCMethod("drawsBackground") func cellDrawsBackground() -> Bool { drawsBackground }
    @ObjCMethod("setDrawsBackground:") func setDrawsBackground(_ value: Bool) { drawsBackground = value; changed() }

    var transparent = false
    /// Private: what AppKit takes a themed switch's pictures from. Perry
    /// draws its own, so it is only held.
    private var imageSource: NSObject?
    @ObjCMethod("_buttonImageSource") func buttonImageSource() -> NSObject? { imageSource }
    @ObjCMethod("_setButtonImageSource:") func setButtonImageSource(_ source: NSObject?) { imageSource = source }
    var showsBorderOnlyWhileMouseInside = false
    private var buttonBackgroundColor: NSColor?
    @ObjCMethod("backgroundColor") func cellBackgroundColor() -> NSColor? { buttonBackgroundColor }
    @ObjCMethod("setBackgroundColor:") func setBackgroundColor(_ value: NSColor?) { buttonBackgroundColor = value; changed() }

    var bezelColor: NSColor?
    var attributedTitle: NSObject?
    /// What an archive held that the cell keeps only in part (the flags
    /// carry more than it reads), to archive again as it was.
    var archivedButtonFlags: (first: Int, second: Int)?
    var archivedPeriodic: (delay: Int, interval: Int)?
    var archivedNormalImage: NSObject?
    var archivedAlternateImage: NSObject?

    @ObjCMethod("init")
    public required init() {
        super.init()
        bordered = true
        title = "Button"
    }

    @ObjCMethod("initTextCell:")
    public required init(textCell text: String?) {
        super.init(textCell: text)
        bordered = true
        title = text ?? ""
    }

    @ObjCMethod("initImageCell:")
    public required init(imageCell image: NSImage?) {
        super.init(imageCell: image)
        bordered = true
    }

    @ObjCMethod("initWithCoder:")
    public required init(coder: NSObject?) {
        super.init(coder: coder)
        guard let coder else { return }
        let decoded = Coder(coder: coder)
        title = cellString
        if attributedValue != nil { attributedTitle = objectValue }
        objectValue = nil
        alternateTitle = decoded.string("NSAlternateContents") ?? ""
        keyEquivalentValue = decoded.string("NSKeyEquivalent") ?? ""
        let flags = UInt32(truncatingIfNeeded: decoded.integer("NSButtonFlags"))
        let flags2 = UInt32(truncatingIfNeeded: decoded.integer("NSButtonFlags2"))
        // Compiled nibs pack the device-independent shortcut modifiers in the high byte.
        keyEquivalentModifierMask = decoded.has("NSKeyEquivModMask")
            ? UInt(bitPattern: decoded.integer("NSKeyEquivModMask"))
            : UInt(flags2 >> 8 & 0x00ff_0000)
        bordered = flags & 0x80_0000 != 0
        transparent = flags & 0x8000 != 0
        bezelStyle = UInt(flags2 & 0x7 | (flags2 & 0x20) >> 2)
        // The image position (NSImageOnly 1, left 2, right 3, below 4,
        // above 5, overlaps 6), from the flags' imageDoesOverlap (bit 22),
        // isHorizontal (21), isBottomOrLeft (20) and isImageAndText (19):
        // overlapping with no text is image only.
        let overlaps = flags & 0x40_0000 != 0, horizontal = flags & 0x20_0000 != 0
        let bottomOrLeft = flags & 0x10_0000 != 0, imageAndText = flags & 0x8_0000 != 0
        if overlaps {
            imagePosition = imageAndText ? 6 : 1
        } else if imageAndText {
            imagePosition = horizontal ? (bottomOrLeft ? 2 : 3) : (bottomOrLeft ? 4 : 5)
        }
        // A check box's or radio button's image source is the normal image,
        // or in archives from before Mac OS X 10.10 the alternate one.
        let normal = decoded.object("NSNormalImage")
        if let source = normal?.as(NSButtonImageSource.self) ?? decoded.object("NSAlternateImage")?.as(NSButtonImageSource.self) {
            imageSource = source
            buttonType = source.name == "NSRadioButton" ? 4 : 3
            image = nil
        } else if let picture = normal?.as(NSImage.self) {
            image = picture
        }
        alternateImage = decoded.object("NSAlternateImage")?.as(NSImage.self)
        if buttonType == 7, flags & 0x4000_0000 != 0 || flags & 0x2000_0000 != 0, decoded.has("NSAlternateContents") || alternateImage != nil {
            buttonType = 6
        }
        if let color = decoded.object("NSBezelColor")?.as(NSColor.self) { bezelColor = color }
        type = 1
        if decoded.has("NSButtonFlags") { archivedButtonFlags = (decoded.integer("NSButtonFlags"), decoded.integer("NSButtonFlags2")) }
        if decoded.has("NSPeriodicDelay") { archivedPeriodic = (decoded.integer("NSPeriodicDelay"), decoded.integer("NSPeriodicInterval")) }
        archivedNormalImage = normal
        archivedAlternateImage = decoded.object("NSAlternateImage")
    }

    /// The keys initWithCoder: reads: the title as the contents, and the
    /// flags as an archive gave them, or else packed as they're unpacked.
    @ObjCMethod("encodeWithCoder:")
    override func encode(with coder: NSObject?) {
        let (savedValue, savedImage) = (objectValue, image)
        objectValue = attributedTitle ?? title.objCArgument().map(NSObject.init)
        image = nil
        super.encode(with: coder)
        (objectValue, image) = (savedValue, savedImage)
        guard let coder else { return }
        let encoder = Encoder(coder: coder)
        if let archivedButtonFlags {
            encoder.integer(archivedButtonFlags.first, "NSButtonFlags")
            encoder.integer(archivedButtonFlags.second, "NSButtonFlags2")
        } else {
            var flags: UInt32 = (bordered ? 0x80_0000 : 0) | (transparent ? 0x8000 : 0)
            switch imagePosition {
            case 0: break
            case 1: flags |= 0x48_0000
            case 6: flags |= 0x50_0000
            case 3: flags |= 0x60_0000
            default: flags |= 0x40_0000
            }
            encoder.integer(Int(Int32(bitPattern: flags)), "NSButtonFlags")
            encoder.integer(Int(bezelStyle & 0x7 | (bezelStyle & 0x8) << 2), "NSButtonFlags2")
        }
        encoder.string(alternateTitle, "NSAlternateContents")
        encoder.string(keyEquivalentValue, "NSKeyEquivalent")
        encoder.integer(Int(bitPattern: keyEquivalentModifierMask), "NSKeyEquivModMask")
        encoder.integer(archivedPeriodic?.delay ?? 400, "NSPeriodicDelay")
        encoder.integer(archivedPeriodic?.interval ?? 75, "NSPeriodicInterval")
        encoder.object(archivedNormalImage ?? savedImage, "NSNormalImage")
        encoder.object(archivedAlternateImage ?? alternateImage, "NSAlternateImage")
        encoder.object(bezelColor, "NSBezelColor")
    }

    var isCheckLike: Bool { buttonType == 3 || buttonType == 4 }
    var showsState: Bool { showsStateBy() != 0 }

    @ObjCMethod("title") override func cellTitle() -> String { title }
    @ObjCMethod("setTitle:")
    override func setTitle(_ value: String?) {
        title = value ?? ""
        attributedTitle = nil
        changed()
    }
    @ObjCMethod("stringValue") override func cellStringValue() -> String { objectValue == nil ? String(state) : cellString }
    @ObjCMethod("objectValue") override func cellObjectValue() -> NSObject? { NSNumber.make(integer: state) }
    @ObjCMethod("setObjectValue:")
    override func setObjectValue(_ value: NSObject?) {
        state = value.map { Send.integer($0.objcObject, "integerValue") } ?? 0
        changed()
    }
    @ObjCMethod("setIntegerValue:") override func setIntegerValue(_ value: Int) { setState(value) }
    @ObjCMethod("integerValue") override func integerValue() -> Int { state }
    @ObjCMethod("attributedTitle")
    func cellAttributedTitle() -> NSObject? {
        if let attributedTitle { return attributedTitle }
        let saved = objectValue
        objectValue = title.objCArgument().map(NSObject.init)
        defer { objectValue = saved }
        return attributedStringValue()
    }
    @ObjCMethod("setAttributedTitle:")
    func setAttributedTitle(_ value: NSObject?) {
        attributedTitle = value
        title = value.flatMap { Send.object($0.objcObject, "string") }.map { String(objCArgument: $0) } ?? ""
        changed()
    }
    @ObjCMethod("alternateTitle") func cellAlternateTitle() -> String { alternateTitle }
    @ObjCMethod("setAlternateTitle:") func setAlternateTitle(_ value: String?) { alternateTitle = value ?? "" }
    @ObjCMethod("alternateImage") func cellAlternateImage() -> NSImage? { alternateImage }
    @ObjCMethod("setAlternateImage:") func setAlternateImage(_ value: NSImage?) { alternateImage = value; changed() }
    @ObjCMethod("keyEquivalent") override func keyEquivalent() -> String { keyEquivalentValue }
    @ObjCMethod("setKeyEquivalent:") func setKeyEquivalent(_ value: String?) { keyEquivalentValue = value ?? "" }
    @ObjCMethod("keyEquivalentModifierMask") func cellKeyEquivalentModifierMask() -> UInt { keyEquivalentModifierMask }
    @ObjCMethod("setKeyEquivalentModifierMask:") func setKeyEquivalentModifierMask(_ value: UInt) { keyEquivalentModifierMask = value }
    @ObjCMethod("setButtonType:")
    func setButtonType(_ value: UInt) {
        buttonType = value
        stateStyleMask = nil
        changed()
    }
    @ObjCMethod("bezelStyle") func cellBezelStyle() -> UInt { bezelStyle }
    @ObjCMethod("setBezelStyle:") func setBezelStyle(_ value: UInt) { bezelStyle = value; changed() }
    /// A button with an image is an image cell, as AppKit's setting of the
    /// image makes it (NetNewsWire 3's gray buttons draw their title or
    /// their image by the type, and an image button of its nib has both).
    /// Perry's own drawing reads the stored type, which a nib's flags say.
    @ObjCMethod("type") override func cellType() -> Int { image != nil ? 2 : type }
    @ObjCMethod("menuItem") func cellMenuItem() -> NSMenuItem? { menuItem }
    @ObjCMethod("setMenuItem:") func setMenuItem(_ item: NSMenuItem?) { menuItem = item; changed() }
    @ObjCMethod("imagePosition") func cellImagePosition() -> UInt { imagePosition }
    @ObjCMethod("setImagePosition:") func setImagePosition(_ value: UInt) { imagePosition = value; changed() }
    @ObjCMethod("imageScaling") func cellImageScaling() -> UInt { imageScaling }
    @ObjCMethod("setImageScaling:") func setImageScaling(_ value: UInt) { imageScaling = value; changed() }
    @ObjCMethod("isTransparent") func isTransparent() -> Bool { transparent }
    @ObjCMethod("setTransparent:") func setTransparent(_ value: Bool) { transparent = value; changed() }
    @ObjCMethod("showsBorderOnlyWhileMouseInside") func cellShowsBorderOnlyWhileMouseInside() -> Bool { showsBorderOnlyWhileMouseInside }
    @ObjCMethod("setShowsBorderOnlyWhileMouseInside:") func setShowsBorderOnlyWhileMouseInside(_ value: Bool) { showsBorderOnlyWhileMouseInside = value }
    @ObjCMethod("bezelColor") func cellBezelColor() -> NSColor? { bezelColor }
    @ObjCMethod("setBezelColor:") func setBezelColor(_ value: NSColor?) { bezelColor = value; changed() }
    private var highlightMask = 0
    @ObjCMethod("setHighlightsBy:") func setHighlightsBy(_ value: Int) { highlightMask = value }
    @ObjCMethod("highlightsBy") func highlightsBy() -> Int { highlightMask }
    @ObjCMethod("showsStateBy") func showsStateBy() -> Int {
        if let stateStyleMask { return stateStyleMask }
        switch buttonType {
        case 1, 6: return 8  // NSChangeBackgroundCellMask
        case 2, 3, 4: return 1  // NSContentsCellMask
        default: return 0
        }
    }
    @ObjCMethod("setShowsStateBy:") func setShowsStateBy(_ value: Int) {
        stateStyleMask = value
        changed()
    }
    /// Before 10.5: how a square button's bezel shades; it is drawn flat.
    @ObjCMethod("setPeriodicDelay:interval:") func setPeriodicDelay(_ delay: Float, interval: Float) {}
    @ObjCMethod("setImageDimsWhenDisabled:") func setImageDimsWhenDisabled(_ value: Bool) {}

    override func copyValues(to copy: NSCell) {
        super.copyValues(to: copy)
        guard let copy = copy.as(NSButtonCell.self) else { return }
        copy.buttonBackgroundColor = buttonBackgroundColor
        copy.stateStyleMask = stateStyleMask
        copy.drawsBackground = drawsBackground
        copy.setMaximumNumberOfLines(maximumNumberOfLines())
        (copy.alternateTitle, copy.alternateImage, copy.buttonType, copy.bezelStyle, copy.imagePosition, copy.transparent) =
            (alternateTitle, alternateImage, buttonType, bezelStyle, imagePosition, transparent)
    }

    @ObjCMethod("cellSize")
    override func cellSize() -> CGSize {
        let font = effectiveFont
        let text = Text.width(title, font: font)
        if isCheckLike && (imagePosition == 4 || imagePosition == 5) {
            return CGSize(width: max(18, text.rounded(.up)), height: 18 + Text.lineHeight(font))
        }
        if isCheckLike { return CGSize(width: (text + 22).rounded(.up), height: 18) }
        if let image, title.isEmpty || imagePosition == 1 {
            return CGSize(width: image.size.width + (bordered ? 16 : 0), height: max(image.size.height, bordered ? 21 : 0))
        }
        let height = bordered ? 21 : Text.lineHeight(font)
        // An image beside the title, as it's drawn: its width and a gap.
        if let image, imagePosition == 2 || imagePosition == 3 {
            return CGSize(width: (text + image.size.width + 4 + (bordered ? 28 : 4)).rounded(.up), height: max(height, image.size.height))
        }
        return CGSize(width: (text + (bordered ? 28 : 4)).rounded(.up), height: height)
    }

    /// A button's size is its title's and image's, which don't wrap to the
    /// bounds: Xcode's preferences widen their matrix's cells to the widest
    /// of these.
    @ObjCMethod("cellSizeForBounds:")
    override func cellSize(forBounds rect: CGRect) -> CGSize { cellSize() }

    @ObjCMethod("drawWithFrame:inView:")
    override func draw(withFrame frame: CGRect, in view: NSView?) {
        drawButton(frame, in: view, bezelOnly: false)
    }

    // Some controls draw the native bezel but supply their own label.
    @ObjCMethod("drawBezelWithFrame:inView:")
    func drawBezel(withFrame frame: CGRect, in view: NSView?) {
        drawButton(frame, in: view, bezelOnly: true)
    }

    private func drawButton(_ frame: CGRect, in view: NSView?, bezelOnly: Bool) {
        guard !transparent, let context = NSGraphicsContext.currentCG else { return }
        if !bordered, drawsBackground, let buttonBackgroundColor {
            CG.saveGState(context)
            CG.setFill(context, buttonBackgroundColor)
            CG.fillRect(context, frame)
            CG.restoreGState(context)
        }
        if isCheckLike {
            drawCheck(frame, context: context, bezelOnly: bezelOnly)
            return
        }
        let on = showsState && state != 0
        if drawsBackground && bordered, bezelStyle == 9 {
            drawHelp(frame, context: context, bezelOnly: bezelOnly)
        } else if drawsBackground && bordered, bezelStyle == 11 {
            // A toolbar button (NSBezelStyleToolbar, once textured rounded):
            // its image or title alone, on a light fill while pressed or on.
            if highlighted || on {
                CG.fill(CG.roundedRect(frame.insetBy(dx: 1, dy: 0), radius: 6), NSColor.labelColor().withAlphaComponent(highlighted ? 0.18 : 0.1), in: context)
            }
            // Elsewhere it has a faint outline, 20 points high on macOS 27.
            if !isInToolbar(view) {
                let height = min(frame.height, 20)
                let outline = CGRect(x: frame.minX + 0.5, y: (frame.midY - height / 2).rounded() + 0.5, width: frame.width - 1, height: height - 1)
                CG.stroke(CG.roundedRect(outline, radius: 5), NSColor(white: Appearances.currentIsDark ? 1 : 0, alpha: 0.05), width: 1, in: context)
            }
            if bezelOnly { return }
            drawContents(in: frame.insetBy(dx: 4, dy: 0), light: false)
        } else if drawsBackground && bordered {
            // A push button: rounded, white, with a gray edge, darker while
            // pressed; a default button (Return) is accent-colored.
            var bezel = CGRect(x: frame.minX + 1, y: frame.midY - min(frame.height, 22) / 2 + 0.5, width: frame.width - 2,
                               height: min(frame.height, 22) - 1)
            let isDefault = keyEquivalentValue == "\r"
            let dark = Appearances.currentIsDark
            let prominence = view?.as(NSButton.self).flatMap { NSButton.TintProminence(rawValue: $0.tintProminence()) } ?? .automatic
            // Disabled, it has the color of any other.
            let usesAccent = enabled && (prominence == .primary || (prominence == .automatic && (isDefault || on)))
            let fill: NSColor
            if highlighted {
                fill = NSColor(white: dark ? 0.52 : 0.82, alpha: 1)
            } else if let bezelColor {
                fill = bezelColor
            } else if usesAccent {
                fill = NSColor.controlAccentColor()
            } else if prominence == .secondary {
                fill = NSColor.controlAccentColor().withAlphaComponent(0.18)
            } else {
                fill = NSColor(white: dark ? 0.40 : 1, alpha: 1)
            }
            let shape = (view ?? controlView)?.as(NSButton.self).flatMap { NSButton.BorderShape(rawValue: $0.borderShape()) } ?? .automatic
            let radius: CGFloat
            switch shape {
            case .automatic:
                radius = bezelStyle == 7 ? bezel.height / 2 : bezelStyle == 6 || bezelStyle == 2 || bezelStyle == 10 ? 0 : 5
            case .capsule:
                radius = min(bezel.width, bezel.height) / 2
            case .roundedRectangle:
                radius = 5
            case .circle:
                let side = min(bezel.width, bezel.height)
                bezel = CGRect(x: bezel.midX - side / 2, y: bezel.midY - side / 2, width: side, height: side)
                radius = side / 2
            }
            CG.fill(CG.roundedRect(bezel, radius: radius), fill, in: context)
            CG.stroke(CG.roundedRect(bezel, radius: radius), NSColor(white: 0, alpha: 0.2), width: 0.5, in: context)
            if bezelOnly { return }
            drawContents(in: bezel.insetBy(dx: 6, dy: 0), light: usesAccent && !highlighted)
        } else if bezelOnly {
            return
        } else if drawsOwnInterior {
            // A subclass that draws its own title and image (Xcode's
            // preferences cells) is asked to, as AppKit asks it.
            typealias F = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, CGRect, UnsafeMutableRawPointer?) -> Void
            unsafeBitCast(ObjCRuntime.msgSend, to: F.self)(objcObject, ObjCRuntime.selector("drawInteriorWithFrame:inView:"), frame, view?.objcObject)
        } else {
            if highlighted, let context = NSGraphicsContext.currentCG {
                CG.fill(CG.roundedRect(frame, radius: 4), NSColor(white: 0, alpha: 0.1), in: context)
            }
            drawContents(in: frame, light: false)
        }
    }

    private func isInToolbar(_ view: NSView?) -> Bool {
        var view = view ?? controlView
        while let current = view {
            if current is ToolbarView { return true }
            view = current.superview
        }
        return false
    }

    /// Whether a subclass answers -drawInteriorWithFrame:inView: itself.
    private lazy var drawsOwnInterior: Bool = {
        guard let base = Classes.named("NSButtonCell") else { return false }
        return Methods.overrides(objcObject, "drawInteriorWithFrame:inView:", of: base.pointer)
    }()

    @ObjCMethod("drawInteriorWithFrame:inView:")
    override func drawInterior(withFrame frame: CGRect, in view: NSView?) {
        guard !transparent, NSGraphicsContext.currentCG != nil else { return }
        drawContents(in: frame, light: false)
    }

    @ObjCMethod("drawImage:withFrame:inView:")
    final func drawImage(_ image: NSImage?, withFrame frame: CGRect, in view: NSView?) {
        guard let image, !transparent, NSGraphicsContext.currentCG != nil else { return }
        ImageDrawing.draw(image, fitting: frame, tint: (view ?? controlView)?.as(NSControl.self)?.tintColor,
                          fraction: enabled ? 1 : 0.5)
    }

    @ObjCMethod("drawTitle:withFrame:inView:")
    func drawTitle(_ title: NSAttributedString?, withFrame frame: CGRect, in view: NSView?) -> CGRect {
        guard let title else { return .zero }
        let runs = Text.runs(title, font: effectiveFont, color: displayColor(nil)).runs
        return drawButtonTitle(runs, in: frame)
    }

    /// A help button (NSBezelStyleHelpButton): a circle with a "?",
    /// whatever its title.
    private func drawHelp(_ frame: CGRect, context: CGRef, bezelOnly: Bool) {
        let side = min(frame.width, frame.height, 21) - 1
        let circle = CGRect(x: (frame.midX - side / 2).rounded() + 0.5, y: (frame.midY - side / 2).rounded() + 0.5, width: side, height: side)
        let dark = Appearances.currentIsDark
        let fill = highlighted ? NSColor(white: dark ? 0.52 : 0.82, alpha: 1) : NSColor(white: dark ? 0.40 : 1, alpha: 1)
        CG.fill(CG.roundedRect(circle, radius: side / 2), fill, in: context)
        CG.stroke(CG.roundedRect(circle, radius: side / 2), NSColor(white: 0, alpha: 0.2), width: 0.5, in: context)
        if bezelOnly { return }
        let font = NSFont.system(size: 13)
        var style = TextStyle()
        style.alignment = 1
        style.maximumLines = 1
        let lineHeight = Text.lineHeight(font)
        Text.draw([TextRun(text: "?", font: font, color: displayColor(nil))],
                  in: CGRect(x: circle.minX, y: circle.midY - lineHeight / 2, width: circle.width, height: lineHeight), style: style)
    }

    /// The title and image, side by side as the image position puts them.
    private func drawContents(in frame: CGRect, light: Bool) {
        let shown = showsState && state != 0
        let picture = shown ? (alternateImage ?? image) : image
        let text = shown && !alternateTitle.isEmpty ? alternateTitle : title
        if imagePosition == 1 || (text.isEmpty && picture != nil) {
            if let picture {
                ImageDrawing.draw(picture, fitting: frame, tint: light ? NSColor.whiteColor() : controlView?.as(NSControl.self)?.tintColor,
                                   fraction: enabled ? 1 : 0.5)
            }
            return
        }
        let color = light ? NSColor.whiteColor() : displayColor(nil)
        var runs: [TextRun]
        if let attributedTitle, !shown { runs = Text.runs(attributedTitle, font: effectiveFont, color: color).runs } else {
            runs = [TextRun(text: text, font: effectiveFont, color: color)]
        }
        var textFrame = frame
        if let picture, imagePosition == 2 || imagePosition == 3 {
            let size = CGSize(width: min(picture.size.width, frame.height), height: min(picture.size.height, frame.height))
            let textWidth = Text.width(text, font: effectiveFont)
            let total = size.width + 4 + textWidth
            let start = frame.midX - total / 2
            let imageX = imagePosition == 2 ? start : start + textWidth + 4
            picture.draw(in: CGRect(x: imageX, y: frame.midY - size.height / 2, width: size.width, height: size.height),
                         fraction: enabled ? 1 : 0.5)
            textFrame = CGRect(x: imagePosition == 2 ? start + size.width + 4 : start, y: frame.minY, width: textWidth + 1, height: frame.height)
        }
        _ = drawButtonTitle(runs, in: textFrame)
    }

    private func drawButtonTitle(_ runs: [TextRun], in frame: CGRect) -> CGRect {
        let lineHeight = Text.lineHeight(effectiveFont)
        var style = TextStyle()
        style.alignment = alignment == 4 ? 1 : alignment
        let limit = maximumNumberOfLines()
        let multiline = limit > 1 || (limit == 0 && wraps)
        style.maximumLines = multiline ? limit : 1
        let availableLines = (frame.height / max(1, lineHeight)).rounded(.down)
        if multiline, availableLines.isFinite, availableLines < CGFloat(Int.max), availableLines > -1 {
            let fittingLines = max(1, Int(availableLines))
            style.maximumLines = limit > 0 ? min(limit, fittingLines) : fittingLines
        }
        style.lineBreakMode = multiline ? 0 : 4
        let lines = Text.layout(runs, width: frame.width > 0 ? frame.width : .infinity, style: style)
        let height = multiline ? min(frame.height, Text.size(lines, style: style).height) : lineHeight
        let top = (frame.height - height) / 2
        let titleFrame = CGRect(x: frame.minX, y: frame.minY + top.rounded(.down),
                                width: frame.width, height: height)
        Text.draw(lines, in: titleFrame, style: style)
        return titleFrame
    }

    /// A check box or radio button with a side-by-side or stacked title.
    private func drawCheck(_ frame: CGRect, context: CGRef, bezelOnly: Bool) {
        // An image-only check box (NSImageOnly), as a table's check box
        // column has, is its box alone, centered.
        let imageOnly = imagePosition == 1
        let lineHeight = Text.lineHeight(effectiveFont)
        let stacked = imagePosition == 4 || imagePosition == 5
        // NSImageBelow and NSImageAbove follow the visual vertical axis.
        let flipped = NSGraphicsContext.current?.flipped ?? false
        let direction: CGFloat = (imagePosition == 4) == flipped ? 1 : -1
        let box = CGRect(x: imageOnly || stacked ? (frame.midX - 7).rounded() : frame.minX + 2,
                         y: frame.midY - 7 + (stacked ? direction * lineHeight / 2 : 0), width: 14, height: 14)
        let on = state != 0
        let radio = buttonType == 4
        let path = radio ? { () -> CGRef? in
            guard let p = CG.pathCreateMutable() else { return nil }
            CG.pathAddEllipseInRect(p, nil, box.insetBy(dx: 0.5, dy: 0.5))
            return p
        }() : CG.roundedRect(box.insetBy(dx: 0.5, dy: 0.5), radius: 3)
        let pathCopy = path.flatMap { CG.pathCreateMutableCopy($0) }
        let disabled = NSColor(white: Appearances.currentIsDark ? 0.4 : 0.75, alpha: 1)
        CG.fill(path, on ? (enabled ? NSColor.controlAccentColor() : disabled) : NSColor.controlColor().withAlphaComponent(
            NSColor.controlColor().alpha * (enabled ? 1 : 0.5)), in: context)
        CG.stroke(pathCopy, NSColor(white: 0, alpha: on ? 0 : 0.3), width: 0.8, in: context)
        if on {
            if radio {
                guard let dot = CG.pathCreateMutable() else { return }
                CG.pathAddEllipseInRect(dot, nil, CGRect(x: box.midX - 3, y: box.midY - 3, width: 6, height: 6))
                CG.fill(dot, NSColor.whiteColor(), in: context)
            } else {
                func y(_ dy: CGFloat) -> CGFloat { box.midY + (flipped ? dy : -dy) }
                CG.stroke(Arrows.polyline([CGPoint(x: box.minX + 3.5, y: y(0)), CGPoint(x: box.minX + 6, y: y(3)), CGPoint(x: box.maxX - 3, y: y(-3.5))]),
                          NSColor.whiteColor(), width: 1.8, in: context)
            }
        }
        if imageOnly || bezelOnly { return }
        var style = TextStyle()
        style.maximumLines = 1
        style.lineBreakMode = 4
        if stacked { style.alignment = 1 }
        let runs = attributedTitle.map { Text.runs($0, font: effectiveFont, color: displayColor(nil)).runs }
            ?? [TextRun(text: title, font: effectiveFont, color: displayColor(nil))]
        let titleFrame = stacked
            ? CGRect(x: frame.minX, y: frame.midY - direction * 9 - lineHeight / 2, width: frame.width, height: lineHeight)
            : CGRect(x: box.maxX + 5, y: frame.midY - lineHeight / 2, width: max(0, frame.maxX - box.maxX - 5), height: lineHeight)
        Text.drawFittingTitle(runs, in: titleFrame, style: style)
    }
}

@ObjCClass("NSImageCell")
open class NSImageCell: NSCell {
    /// NSImageScaling: proportionally down 0, axes independently 1, none 2,
    /// proportionally up or down 3.
    var imageScaling: UInt = 0
    var imageAlignment: UInt = 0
    var imageFrameStyle: UInt = 0

    @ObjCMethod("initWithCoder:")
    public required init(coder: NSObject?) {
        super.init(coder: coder)
        guard let coder else { return }
        let decoded = Coder(coder: coder)
        imageScaling = UInt(decoded.integer("NSScale"))
        imageAlignment = UInt(decoded.integer("NSAlign"))
        imageFrameStyle = UInt(decoded.integer("NSStyle"))
        type = 2
    }

    @ObjCMethod("init")
    public required init() { super.init(); type = 2 }
    @ObjCMethod("initTextCell:")
    public required init(textCell text: String?) { super.init(textCell: text) }
    @ObjCMethod("initImageCell:")
    public required init(imageCell image: NSImage?) { super.init(imageCell: image) }

    @ObjCMethod("objectValue") override func cellObjectValue() -> NSObject? { image }
    @ObjCMethod("setObjectValue:")
    override func setObjectValue(_ value: NSObject?) {
        image = value?.as(NSImage.self)
        changed()
    }
    @ObjCMethod("imageScaling") func cellImageScaling() -> UInt { imageScaling }
    @ObjCMethod("setImageScaling:") func setImageScaling(_ value: UInt) { imageScaling = value; changed() }
    @ObjCMethod("imageAlignment") func cellImageAlignment() -> UInt { imageAlignment }
    @ObjCMethod("setImageAlignment:") func setImageAlignment(_ value: UInt) { imageAlignment = value; changed() }
    @ObjCMethod("imageFrameStyle") func cellImageFrameStyle() -> UInt { imageFrameStyle }
    @ObjCMethod("setImageFrameStyle:") func setImageFrameStyle(_ value: UInt) { imageFrameStyle = value }

    @ObjCMethod("drawInteriorWithFrame:inView:")
    override func drawInterior(withFrame frame: CGRect, in view: NSView?) {
        guard let image else { return }
        let tint = view?.as(NSControl.self)?.tintColor
        switch imageScaling {
        case 1: image.draw(in: frame, tint: tint)
        case 2:
            let size = image.size
            image.draw(in: CGRect(x: frame.midX - size.width / 2, y: frame.midY - size.height / 2, width: size.width, height: size.height), tint: tint)
        case 3: ImageDrawing.draw(image, fitting: frame, scaleUp: true, tint: tint)
        default: ImageDrawing.draw(image, fitting: frame, tint: tint)
        }
    }
}

/// A table column's title, on the header's background with a separator to
/// its right.
@ObjCClass("NSTableHeaderCell")
open class NSTableHeaderCell: NSTextFieldCell {
    var indicatorImage: NSImage?

    @ObjCMethod("_indicatorImage")
    func headerIndicatorImage() -> NSImage? { indicatorImage }

    @ObjCMethod("drawWithFrame:inView:")
    override func draw(withFrame frame: CGRect, in view: NSView?) {
        drawBackground(frame, highlighted: highlighted)
        drawInterior(withFrame: frame, in: view)
    }

    /// The header's background and its edge, darker while pressed.
    func drawBackground(_ frame: CGRect, highlighted: Bool) {
        guard let context = NSGraphicsContext.currentCG else { return }
        CG.saveGState(context)
        CG.setFill(context, NSColor.headerColor())
        CG.fillRect(context, frame)
        if highlighted {
            CG.setFill(context, NSColor(white: 0, alpha: 0.08))
            CG.fillRect(context, frame)
        }
        CG.setFill(context, NSColor.separatorColor())
        CG.fillRect(context, CGRect(x: frame.maxX - 1, y: frame.minY + 3, width: 1, height: frame.height - 6))
        CG.restoreGState(context)
    }

    /// AppKit's private drawing of a whole header, its background and its
    /// title or image, which subclasses (Xcode's) draw with.
    @ObjCMethod("_drawThemeContents:highlighted:inView:")
    func drawThemeContents(_ frame: CGRect, highlighted: Bool, in view: NSView?) {
        drawBackground(frame, highlighted: highlighted)
        typealias Interior = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, CGRect, UnsafeMutableRawPointer?) -> Void
        unsafeBitCast(ObjCRuntime.msgSend, to: Interior.self)(objcObject, ObjCRuntime.selector("drawInteriorWithFrame:inView:"), frame, view?.objcObject)
    }

    @ObjCMethod("drawInteriorWithFrame:inView:")
    override func drawInterior(withFrame frame: CGRect, in view: NSView?) {
        // A header with an image and no title, as an icon column's, shows
        // the image in the middle.
        if cellString.isEmpty, let image {
            let size = image.size
            image.draw(in: CGRect(x: (frame.midX - size.width / 2).rounded(), y: (frame.midY - size.height / 2).rounded(),
                                  width: size.width, height: size.height), fraction: 1)
            return
        }
        let indicator = sortIndicatorRect(forBounds: frame)
        if let indicatorImage, indicator.width > 0 { indicatorImage.draw(in: indicator, fraction: 1) }
        let textRight = indicator.width > 0 ? indicator.minX : frame.maxX
        let rect = CGRect(x: frame.minX + 4, y: frame.minY, width: max(0, textRight - frame.minX - 8), height: frame.height)
        var style = textStyle
        style.maximumLines = 1
        style.lineBreakMode = 4
        let lineHeight = Text.lineHeight(effectiveFont)
        let top = ((rect.height - lineHeight) / 2).rounded(.down)
        Text.draw(textRuns(color: textColor ?? NSColor.headerTextColor()), in: CGRect(x: rect.minX, y: rect.minY + top, width: rect.width, height: lineHeight),
                  style: style)
    }

    @ObjCMethod("drawSortIndicatorWithFrame:inView:ascending:priority:")
    func drawSortIndicator(withFrame frame: CGRect, in view: NSView?, ascending: Bool, priority: Int) {}
    @ObjCMethod("sortIndicatorRectForBounds:")
    func sortIndicatorRect(forBounds rect: CGRect) -> CGRect {
        guard let size = indicatorImage?.size, size.width + 8 <= rect.width, size.height <= rect.height else { return .zero }
        return CGRect(x: rect.maxX - size.width - 4, y: (rect.midY - size.height / 2).rounded(), width: size.width, height: size.height)
    }
}

/// NSPopUpButtonCell: a menu, the item it shows, and a bezel with arrows.
@ObjCClass("NSPopUpButtonCell")
open class NSPopUpButtonCell: NSButtonCell {
    var menu: NSMenu?
    var selectedIndex = -1
    /// The item the button shows: the menu's selected (or a pull-down's
    /// first) item, or with usesItemFromMenu off, the one set.
    var usesItemFromMenu = true
    var shownItem: NSMenuItem?
    private var altersStateOfSelectedItem = true
    var pullsDown = false
    var autoenablesItems = true
    var preferredEdge: UInt = 1
    var arrow: UInt = 2

    @ObjCMethod("initWithCoder:")
    public required init(coder: NSObject?) {
        super.init(coder: coder)
        guard let coder else { return }
        let decoded = Coder(coder: coder)
        menu = decoded.object("NSMenu")?.as(NSMenu.self)
        linkMenu()
        pullsDown = decoded.bool("NSPullDown")
        // No key is no arrow, as AppKit archives it.
        arrow = UInt(decoded.integer("NSArrowPosition"))
        if let item = decoded.object("NSMenuItem")?.as(NSMenuItem.self), let menu {
            selectedIndex = menu.index(of: item)
        }
        if selectedIndex < 0, let menu, !menu.items.isEmpty { selectedIndex = decoded.has("NSSelectedIndex") ? decoded.integer("NSSelectedIndex") : 0 }
        bordered = true
    }

    @ObjCMethod("init")
    public required init() {
        super.init()
        menu = NSMenu(title: "")
        linkMenu()
    }

    @ObjCMethod("initTextCell:")
    public required init(textCell text: String?) {
        super.init(textCell: text)
        menu = NSMenu(title: "")
        linkMenu()
    }

    @ObjCMethod("initImageCell:")
    public required init(imageCell image: NSImage?) { super.init(imageCell: image) }

    @ObjCMethod("initTextCell:pullsDown:")
    public required init(textCell text: String?, pullsDown: Bool) {
        super.init(textCell: text)
        menu = NSMenu(title: "")
        linkMenu()
        self.pullsDown = pullsDown
    }

    /// The menu tells its cell of the items it gains, which the cell adopts.
    private func linkMenu() {
        menu?.popUpCell.object = objcObject
        menu?.items.forEach(adopt)
    }

    var items: [NSMenuItem] { menu?.items ?? [] }
    /// A pop-up with items has one selected until a program selects none
    /// (a nib's pop-up whose menu is set after the cell is decoded would
    /// otherwise show none: Xcode's debugger preferences index an array by
    /// the font type pop-up's selection).
    private var deselected = false
    private func selectFirstIfNone() {
        if selectedIndex < 0, !deselected, !pullsDown, !items.isEmpty { selectedIndex = 0 }
    }
    var selectedItem: NSMenuItem? {
        selectFirstIfNone()
        return items.indices.contains(selectedIndex) ? items[selectedIndex] : nil
    }

    @ObjCMethod("menu") override func cellMenu() -> NSObject? { menu }
    @ObjCMethod("setMenu:") override func setMenu(_ value: NSObject?) {
        menu = value?.as(NSMenu.self)
        linkMenu()
        changed()
    }

    /// An item with no action of its own chooses for the button.
    func adopt(_ item: NSMenuItem) {
        guard item.action == nil || item.action?.name == "_popUpItemAction:" else { return }
        item.action = ObjCSelector("_popUpItemAction:")
        item.target = objcObject
    }
    @ObjCMethod("pullsDown") func cellPullsDown() -> Bool { pullsDown }
    @ObjCMethod("setPullsDown:") func setPullsDown(_ value: Bool) { pullsDown = value }
    @ObjCMethod("autoenablesItems") func cellAutoenablesItems() -> Bool { autoenablesItems }
    @ObjCMethod("setAutoenablesItems:") func setAutoenablesItems(_ value: Bool) { autoenablesItems = value }
    @ObjCMethod("preferredEdge") func cellPreferredEdge() -> UInt { preferredEdge }
    /// NSPopUpArrowPosition: none 0, at center 1, at bottom 2.
    @ObjCMethod("arrowPosition") func arrowPosition() -> UInt { arrow }
    @ObjCMethod("setArrowPosition:") func setArrowPosition(_ value: UInt) { arrow = value; changed() }
    @ObjCMethod("setPreferredEdge:") func setPreferredEdge(_ value: UInt) { preferredEdge = value }
    @ObjCMethod("selectedItem") func cellSelectedItem() -> NSMenuItem? { selectedItem }
    @ObjCMethod("indexOfSelectedItem") func indexOfSelectedItem() -> Int { selectFirstIfNone(); return selectedIndex }
    @ObjCMethod("altersStateOfSelectedItem") func altersSelectedItemState() -> Bool { altersStateOfSelectedItem }
    @ObjCMethod("setAltersStateOfSelectedItem:")
    func setAltersStateOfSelectedItem(_ altersState: Bool) { altersStateOfSelectedItem = altersState }
    @ObjCMethod("selectItemAtIndex:")
    func selectItem(at index: Int) {
        if altersStateOfSelectedItem { selectedItem?.state = 0 }
        selectedIndex = items.indices.contains(index) ? index : -1
        deselected = selectedIndex < 0
        if altersStateOfSelectedItem { selectedItem?.state = 1 }
        changed()
    }
    /// Archived pop-up items send this action to their cell.
    @ObjCMethod("_popUpItemAction:")
    func popUpItemAction(_ item: NSMenuItem?) {
        guard let item, let index = items.firstIndex(where: { $0 === item }) else { return }
        if !pullsDown, selectedIndex != index { selectItem(at: index) }
        guard let button = controlView?.as(NSPopUpButton.self) else { return }
        _ = button.sendAction(button.action, to: button.target.map(NSObject.init))
    }

    @ObjCMethod("selectItem:") func selectItem(_ item: NSMenuItem?) { selectItem(at: items.firstIndex { $0 === item } ?? -1) }
    @ObjCMethod("numberOfItems") func numberOfItems() -> Int { items.count }
    @ObjCMethod("itemArray") func itemArray() -> NSObject { NSMutableArray.of(items) }
    @ObjCMethod("itemAtIndex:") func item(at index: Int) -> NSMenuItem? { items.indices.contains(index) ? items[index] : nil }
    @ObjCMethod("titleOfSelectedItem") func titleOfSelectedItem() -> String? { selectedItem?.title }

    // The items by title, tag and object, and adding and removing them: a
    // cell a table column draws with (Property List Editor's) has no button
    // to do it through.
    @ObjCMethod("itemTitles") func itemTitles() -> NSObject { NSMutableArray.of(items.compactMap { $0.title.objCArgument().map(NSObject.init) }) }
    @ObjCMethod("itemTitleAtIndex:") func itemTitle(at index: Int) -> String { item(at: index)?.title ?? "" }
    @ObjCMethod("itemWithTitle:") func item(withTitle title: String?) -> NSMenuItem? { items.first { $0.title == title } }
    @ObjCMethod("lastItem") func lastItem() -> NSMenuItem? { items.last }
    @ObjCMethod("indexOfItem:") func index(of item: NSMenuItem?) -> Int { items.firstIndex { $0 === item } ?? -1 }
    @ObjCMethod("indexOfItemWithTitle:") func indexOfItem(withTitle title: String?) -> Int { items.firstIndex { $0.title == title } ?? -1 }
    @ObjCMethod("indexOfItemWithTag:") func indexOfItem(withTag tag: Int) -> Int { items.firstIndex { $0.tag == tag } ?? -1 }
    @ObjCMethod("indexOfItemWithRepresentedObject:")
    func indexOfItem(withRepresentedObject object: NSObject?) -> Int { items.firstIndex { $0.representedObject?.objcObject == object?.objcObject } ?? -1 }
    @ObjCMethod("selectItemWithTitle:") func selectItem(withTitle title: String?) { selectItem(at: indexOfItem(withTitle: title)) }
    @ObjCMethod("selectItemWithTag:")
    func selectItem(withTag tag: Int) -> Bool {
        let index = indexOfItem(withTag: tag)
        selectItem(at: index)
        return index >= 0
    }
    @ObjCMethod("selectedTag") func cellSelectedTag() -> Int { selectedItem?.tag ?? -1 }
    @ObjCMethod("synchronizeTitleAndSelectedItem") func synchronizeTitleAndSelectedItem() { changed() }

    private var editableMenu: NSMenu {
        if let menu { return menu }
        let made = NSMenu(title: "")
        made.popUpCell.object = objcObject
        menu = made
        return made
    }

    @ObjCMethod("addItemWithTitle:")
    func addItem(withTitle title: String?) {
        insertItem(withTitle: title, at: items.count)
    }
    @ObjCMethod("addItemsWithTitles:")
    func addItems(withTitles titles: NSObject?) { for title in titles?.as(NSArray.self)?.elements ?? [] { addItem(withTitle: title.stringValue) } }
    @ObjCMethod("insertItemWithTitle:atIndex:")
    func insertItem(withTitle title: String?, at index: Int) {
        // The item selects a value and dispatches the control's action.
        let item = NSMenuItem(title: title, action: ObjCSelector("_popUpItemAction:"), keyEquivalent: "")
        item.target = objcObject
        editableMenu.insertItem(item, at: index)
        if selectedIndex == -1 { selectedIndex = 0 } else if index <= selectedIndex { selectedIndex += 1 }
        changed()
    }
    @ObjCMethod("removeItemWithTitle:") func removeItem(withTitle title: String?) { removeItem(at: indexOfItem(withTitle: title)) }
    @ObjCMethod("removeItemAtIndex:")
    func removeItem(at index: Int) {
        guard items.indices.contains(index) else { return }
        menu?.removeItem(at: index)
        if index < selectedIndex { selectedIndex -= 1 } else if index == selectedIndex { selectedIndex = items.isEmpty ? -1 : min(selectedIndex, items.count - 1) }
        changed()
    }
    @ObjCMethod("removeAllItems")
    func removeAllItems() {
        menu?.removeAllItems()
        selectedIndex = -1
        changed()
    }
    @ObjCMethod("objectValue") override func cellObjectValue() -> NSObject? { NSNumber.make(integer: selectedIndex) }
    @ObjCMethod("setObjectValue:")
    override func setObjectValue(_ value: NSObject?) { selectItem(at: value.map { Send.integer($0.objcObject, "integerValue") } ?? -1) }
    @ObjCMethod("title") override func cellTitle() -> String { selectedItem?.title ?? "" }
    @ObjCMethod("usesItemFromMenu") func usesItemFromMenuValue() -> Bool { usesItemFromMenu }
    @ObjCMethod("setUsesItemFromMenu:") func setUsesItemFromMenu(_ value: Bool) { usesItemFromMenu = value; shownItemChanged() }
    @ObjCMethod("menuItem") override func cellMenuItem() -> NSMenuItem? { shownItem ?? displayedItem }
    @ObjCMethod("setMenuItem:") override func setMenuItem(_ item: NSMenuItem?) { shownItem = item; shownItemChanged() }

    /// The button's size follows the item it shows.
    func shownItemChanged() {
        guard let view = controlView else { return }
        view.setNeedsDisplay(true)
        Send.void(view.objcObject, "invalidateIntrinsicContentSize")
    }

    var displayedItem: NSMenuItem? {
        if !usesItemFromMenu { return shownItem }
        return pullsDown ? items.first : selectedItem
    }

    @ObjCMethod("drawBezelWithFrame:inView:")
    override func drawBezel(withFrame frame: CGRect, in view: NSView?) {
        guard !transparent else { return }
        drawPopUp(frame, bezelOnly: true)
    }

    @ObjCMethod("drawWithFrame:inView:")
    override func draw(withFrame frame: CGRect, in view: NSView?) {
        drawPopUp(frame, bezelOnly: false)
    }

    private func drawPopUp(_ frame: CGRect, bezelOnly: Bool) {
        guard let context = NSGraphicsContext.currentCG else { return }
        let bezel = CGRect(x: frame.minX + 1, y: frame.midY - min(frame.height, 22) / 2 + 0.5, width: frame.width - 2, height: min(frame.height, 22) - 1)
        if bordered {
            CG.fill(CG.roundedRect(bezel, radius: 5), NSColor.controlBackgroundColor(), in: context)
            CG.stroke(CG.roundedRect(bezel, radius: 5), NSColor(white: 0, alpha: 0.2), width: 0.5, in: context)
            if arrow != 0 {
                let button = CGRect(x: bezel.maxX - 17, y: bezel.minY + 2, width: 15, height: bezel.height - 4)
                CG.fill(CG.roundedRect(button, radius: 3.5), NSColor.controlAccentColor(), in: context)
                Arrows.draw(in: button, color: NSColor.whiteColor(), context: context, double: !pullsDown)
            }
        } else if arrow != 0 {
            Arrows.draw(in: CGRect(x: frame.maxX - 14, y: frame.minY, width: 12, height: frame.height), color: NSColor.secondaryLabelColor(),
                        context: context, double: !pullsDown)
        }
        if bezelOnly { return }
        let shown = displayedItem
        let text = shown?.title ?? (pullsDown ? title : "")
        // An item with an image and no title shows the image.
        if text.isEmpty, let image = shown?.image?.as(NSImage.self) {
            let size = image.size == .zero ? CGSize(width: 16, height: 16) : image.size
            let box = CGRect(x: frame.minX + 4, y: frame.midY - size.height / 2, width: size.width, height: size.height)
            ImageDrawing.draw(image, fitting: box, scaleUp: true)
            return
        }
        var style = TextStyle()
        style.maximumLines = 1
        style.lineBreakMode = 4
        let lineHeight = Text.lineHeight(effectiveFont)
        let rect = CGRect(x: bezel.minX + 8, y: bezel.midY - lineHeight / 2, width: max(0, bezel.width - (arrow == 0 ? 8 : 30)), height: lineHeight)
        Text.draw([TextRun(text: text, font: effectiveFont, color: displayColor(nil))], in: rect, style: style)
    }

    /// What the size leaves out when there is no arrow.
    private var arrowWidth: CGFloat { arrow == 0 ? (bordered ? 24 : 18) : 0 }

    /// Wide enough for the widest item and the item shown, with the
    /// arrows; an item shown as an image, the image and the arrows.
    @ObjCMethod("cellSize")
    override func cellSize() -> CGSize {
        let shown = displayedItem
        if let shown, shown.title.isEmpty, let image = shown.image?.as(NSImage.self) {
            let size = image.size == .zero ? CGSize(width: 16, height: 16) : image.size
            return CGSize(width: (size.width + (bordered ? 30 : 18) - arrowWidth).rounded(.up), height: max(21, size.height))
        }
        let titles = (usesItemFromMenu ? items : []) + [shown].compactMap { $0 }
        let widest = titles.map { Text.width($0.title, font: effectiveFont) }.max() ?? 0
        return CGSize(width: (max(widest, 10) + (bordered ? 40 : 22) - arrowWidth).rounded(.up), height: 21)
    }
}

/// NSSegmentedCell: its segments' labels, images, widths and which are
/// selected. NSSegmentSwitchTracking: select one 0, select any 1,
/// momentary 2.
@ObjCClass("NSSegmentedCell")
open class NSSegmentedCell: NSActionCell {
    struct Segment {
        var label = ""
        var image: NSImage?
        var width: CGFloat = 0
        var selected = false
        var enabled = true
        var tag = 0
        var toolTip: String?
        var menu: NSObject?
    }

    var segments: [Segment] = []
    var trackingMode: UInt = 0
    var segmentStyle = 0

    @ObjCMethod("initWithCoder:")
    public required init(coder: NSObject?) {
        super.init(coder: coder)
        guard let coder else { return }
        let decoded = Coder(coder: coder)
        let items = decoded.array("NSSegmentImages")
        // Subclasses that supply a mutable item array retain the actual
        // decoded items, including any class substitutions made by the nib.
        if Send.responds(objcObject, "_segmentItems"),
           let target = Send.object(objcObject, "_segmentItems"),
           Send.responds(target, "addObject:"), Send.uint(target, "count", nil) == 0 {
            for item in items { Send.void(target, "addObject:", item.objcObject) }
        }
        segments = items.map { item in
            var segment = Segment()
            if let source = item.as(NSSegmentItem.self) {
                segment = source.segment
            }
            return segment
        }
        trackingMode = UInt(decoded.integer("NSTrackingMode"))
        segmentStyle = decoded.integer("NSSegmentStyle")
        if decoded.has("NSSelectedSegment"), segments.indices.contains(decoded.integer("NSSelectedSegment")) {
            segments[decoded.integer("NSSelectedSegment")].selected = true
        }
    }

    @ObjCMethod("init")
    public required init() { super.init() }
    @ObjCMethod("initTextCell:")
    public required init(textCell text: String?) { super.init(textCell: text) }
    @ObjCMethod("initImageCell:")
    public required init(imageCell image: NSImage?) { super.init(imageCell: image) }

    func checked(_ index: Int) -> Bool { segments.indices.contains(index) }

    // Subclass setters can grow the mutable item array directly without
    // calling super. Keep existing segment values when appending those items.
    private var segmentItems: NSMutableArray? {
        guard Send.responds(objcObject, "_segmentItems"),
              let items = Send.object(objcObject, "_segmentItems") else { return nil }
        return NSObject(items).as(NSMutableArray.self)
    }

    @ObjCMethod("segmentCount")
    func segmentCount() -> Int {
        if let items = segmentItems {
            let count = Int(items.count())
            while segments.count < count {
                let item = items.object(at: UInt(segments.count))
                segments.append(item.as(NSSegmentItem.self)?.segment ?? Segment())
            }
        }
        return segments.count
    }

    @ObjCMethod("setSegmentCount:")
    func setSegmentCount(_ count: Int) {
        guard count >= 0 else { return }
        if let items = segmentItems {
            for _ in count..<max(count, Int(items.count())) { Send.void(items.objcObject, "removeLastObject") }
        }
        if count < segments.count { segments.removeLast(segments.count - count) }
        while segments.count < count { segments.append(Segment()) }
        changed()
    }
    @ObjCMethod("selectedSegment") func selectedSegment() -> Int { segments.firstIndex { $0.selected } ?? -1 }
    @ObjCMethod("setSelectedSegment:")
    func setSelectedSegment(_ index: Int) {
        for i in segments.indices { segments[i].selected = trackingMode == 1 ? segments[i].selected : false }
        if checked(index) { segments[index].selected = true }
        changed()
    }
    @ObjCMethod("selectSegmentWithTag:")
    func selectSegment(withTag tag: Int) -> Bool {
        guard let index = segments.firstIndex(where: { $0.tag == tag }) else { return false }
        setSelectedSegment(index)
        return true
    }
    @ObjCMethod("setLabel:forSegment:") func setLabel(_ label: String?, forSegment index: Int) { if checked(index) { segments[index].label = label ?? ""; changed() } }
    @ObjCMethod("labelForSegment:") func label(forSegment index: Int) -> String? { checked(index) ? segments[index].label : nil }
    @ObjCMethod("setImage:forSegment:") func setImage(_ image: NSImage?, forSegment index: Int) { if checked(index) { segments[index].image = image; changed() } }
    @ObjCMethod("imageForSegment:") func image(forSegment index: Int) -> NSImage? { checked(index) ? segments[index].image : nil }
    @ObjCMethod("setWidth:forSegment:") func setWidth(_ width: CGFloat, forSegment index: Int) { if checked(index) { segments[index].width = width; changed() } }
    @ObjCMethod("widthForSegment:") func width(forSegment index: Int) -> CGFloat { checked(index) ? segments[index].width : 0 }
    @ObjCMethod("setSelected:forSegment:")
    func setSelected(_ selected: Bool, forSegment index: Int) {
        guard checked(index) else { return }
        if selected && trackingMode != 1 { for i in segments.indices { segments[i].selected = false } }
        segments[index].selected = selected
        changed()
    }
    @ObjCMethod("isSelectedForSegment:") func isSelected(forSegment index: Int) -> Bool { checked(index) && segments[index].selected }
    @ObjCMethod("setEnabled:forSegment:") func setEnabled(_ enabled: Bool, forSegment index: Int) { if checked(index) { segments[index].enabled = enabled; changed() } }
    @ObjCMethod("isEnabledForSegment:") func isEnabled(forSegment index: Int) -> Bool { checked(index) && segments[index].enabled }
    @ObjCMethod("setTag:forSegment:") func setTag(_ tag: Int, forSegment index: Int) { if checked(index) { segments[index].tag = tag } }
    @ObjCMethod("tagForSegment:") func tag(forSegment index: Int) -> Int { checked(index) ? segments[index].tag : 0 }
    @ObjCMethod("toolTipForSegment:")
    final func toolTip(forSegment index: Int) -> String? { checked(index) ? segments[index].toolTip : nil }
    @ObjCMethod("setToolTip:forSegment:") func setToolTip(_ tip: String?, forSegment index: Int) { if checked(index) { segments[index].toolTip = tip } }
    @ObjCMethod("setMenu:forSegment:") func setMenu(_ menu: NSObject?, forSegment index: Int) { if checked(index) { segments[index].menu = menu } }
    @ObjCMethod("menuForSegment:") func menu(forSegment index: Int) -> NSObject? { checked(index) ? segments[index].menu : nil }
    @ObjCMethod("trackingMode") func cellTrackingMode() -> UInt { trackingMode }
    @ObjCMethod("setTrackingMode:") func setTrackingMode(_ value: UInt) { trackingMode = value }
    @ObjCMethod("_isTextured") func isTextured() -> Bool { segmentStyle == 2 || segmentStyle == 4 || segmentStyle == 5 }
    @ObjCMethod("segmentStyle") func cellSegmentStyle() -> Int { segmentStyle }
    @ObjCMethod("setSegmentStyle:") func setSegmentStyle(_ value: Int) { segmentStyle = value }
    @ObjCMethod("setImageScaling:forSegment:") func setImageScaling(_ scaling: UInt, forSegment index: Int) {}

    @ObjCMethod("_rectForSegment:inFrame:")
    func rect(forSegment index: Int, in frame: CGRect) -> CGRect {
        checked(index) ? frames(in: frame)[index] : .zero
    }

    /// Each segment's frame in `frame`: its own width, or a share of what
    /// is left.
    func frames(in frame: CGRect) -> [CGRect] {
        let fixed = segments.reduce(0) { $0 + $1.width }
        let open = segments.filter { $0.width <= 0 }.count
        let share = open > 0 ? max(0, frame.width - fixed) / CGFloat(open) : 0
        var x = frame.minX
        return segments.map { segment in
            let width = segment.width > 0 ? segment.width : share
            defer { x += width }
            return CGRect(x: x, y: frame.minY, width: width, height: frame.height)
        }
    }

    @ObjCMethod("drawWithFrame:inView:")
    override func draw(withFrame frame: CGRect, in view: NSView?) {
        guard let context = NSGraphicsContext.currentCG else { return }
        let bezel = CGRect(x: frame.minX + 1, y: frame.midY - min(frame.height, 22) / 2 + 0.5, width: frame.width - 2, height: min(frame.height, 22) - 1)
        let textured = Send.bool(objcObject, "_isTextured") || (segmentStyle == 0 && view?.superview is ToolbarView)
        let bezelColor = textured ? NSColor(white: 0.76, alpha: 1) : NSColor.controlBackgroundColor()
        CG.fill(CG.roundedRect(bezel, radius: 5), bezelColor, in: context)
        CG.stroke(CG.roundedRect(bezel, radius: 5), NSColor(white: 0, alpha: 0.2), width: 0.5, in: context)
        for (index, rect) in frames(in: bezel).enumerated() {
            drawSegment(index, in: rect, with: view)
        }
    }

    @ObjCMethod("drawSegment:inFrame:withView:")
    final func drawSegment(_ index: Int, in rect: CGRect, with view: NSView?) {
        guard checked(index), let context = NSGraphicsContext.currentCG else { return }
        let lineHeight = Text.lineHeight(effectiveFont)
        let segment = segments[index]
        if segment.selected { CG.fill(CG.roundedRect(rect.insetBy(dx: 1, dy: 1), radius: 4), NSColor.controlAccentColor(), in: context) }
        if index > 0 {
            CG.saveGState(context)
            CG.setFill(context, NSColor.separatorColor())
            CG.fillRect(context, CGRect(x: rect.minX, y: rect.minY + 4, width: 1, height: rect.height - 8))
            CG.restoreGState(context)
        }
        if let image = segment.image, segment.label.isEmpty {
            ImageDrawing.draw(image, fitting: rect.insetBy(dx: 4, dy: 3))
        } else {
            var style = TextStyle()
            style.alignment = 1
            style.maximumLines = 1
            style.lineBreakMode = 4
            let color = segment.selected ? NSColor.whiteColor() : segment.enabled ? NSColor.controlTextColor() : NSColor.disabledControlTextColor()
            Text.draw([TextRun(text: segment.label, font: effectiveFont, color: color)],
                      in: CGRect(x: rect.minX + 4, y: rect.midY - lineHeight / 2, width: max(0, rect.width - 8), height: lineHeight), style: style)
        }
    }
}

/// One segment as a nib archives it.
@ObjCClass("NSSegmentItem")
open class NSSegmentItem: NSObject {
    override public class var objCInstanceVariables: [ObjCInstanceVariable] {
        var fields = ["_image", "_alternateImage", "_label", "_menu", "_toolTip"].map {
            ObjCInstanceVariable($0, types: "@")
        }
        fields += ["_width", "_fullWidth", "_shrinkage"].map { ObjCInstanceVariable($0, types: "d") }
        fields += ["_imageRect", "_labelRect", "_menuIndRect"].map {
            ObjCInstanceVariable($0, size: MemoryLayout<CGRect>.size, alignment: 3, types: "{CGRect={CGPoint=dd}{CGSize=dd}}")
        }
        fields += ["_tag", "_toolTipTag", "_flags"].map { ObjCInstanceVariable($0, types: "q") }
        return fields
    }

    // A subclass can invalidate its cached metrics during decoding.
    @ObjCMethod("_setNeedsRecalc")
    final func setNeedsRecalc() {
        if let offset = ObjCRuntime.ivarOffset(NSSegmentItem.objCClass, "_fullWidth") {
            objcObject.storeBytes(of: CGFloat.zero, toByteOffset: offset, as: CGFloat.self)
        }
    }

    @ObjCMethod("_setLabel:")
    final func setItemLabel(_ label: String?) {
        segment.label = label ?? ""
        publishSegment()
        setNeedsRecalc()
    }

    private var labelObject: NSObject?
    private var tipObject: NSObject?
    private final func publishSegment() {
        labelObject = NSObject.string(segment.label)
        tipObject = segment.toolTip.map { NSObject.string($0) }
        for (key, value) in [("_label", labelObject), ("_image", segment.image as NSObject?),
                             ("_toolTip", tipObject), ("_menu", segment.menu)] {
            if let offset = ObjCRuntime.ivarOffset(NSSegmentItem.objCClass, key) {
                objcObject.storeBytes(of: value?.objcObject, toByteOffset: offset, as: UnsafeMutableRawPointer?.self)
            }
        }
        if let offset = ObjCRuntime.ivarOffset(NSSegmentItem.objCClass, "_width") {
            objcObject.storeBytes(of: segment.width, toByteOffset: offset, as: CGFloat.self)
        }
        if let offset = ObjCRuntime.ivarOffset(NSSegmentItem.objCClass, "_tag") {
            objcObject.storeBytes(of: segment.tag, toByteOffset: offset, as: Int.self)
        }
    }

    var segment = NSSegmentedCell.Segment()

    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCMethod("initWithCoder:")
    public required init(coder: NSObject?) {
        super.init()
        guard let coder else { return }
        let decoded = Coder(coder: coder)
        segment.label = decoded.string("NSSegmentItemLabel") ?? ""
        segment.image = decoded.object("NSSegmentItemImage")?.as(NSImage.self)
        segment.width = decoded.double("NSSegmentItemWidth")
        segment.selected = decoded.bool("NSSegmentItemSelected")
        segment.enabled = !decoded.bool("NSSegmentItemDisabled")
        segment.tag = decoded.integer("NSSegmentItemTag")
        segment.toolTip = decoded.string("NSSegmentItemTooltip")
        segment.menu = decoded.object("NSSegmentItemMenu")
        publishSegment()
    }
}

#if arch(i386) || arch(powerpc) || arch(x86_64)
// ProKit calls AppKit's original text drawing routine from its own
// drawInteriorWithFrame:inView:. Dispatching that selector again recurses.
@c(__NXDrawTextCell)
public func NXDrawTextCell(_ cell: UnsafeMutableRawPointer?, _ view: UnsafeMutableRawPointer?,
                           _ rect: UnsafePointer<CGRect>?, _ flags: UInt32) {
    guard let cell, let rect, let text = NSObject(cell).as(NSTextFieldCell.self) else { return }
    let control = view.flatMap { NSObject($0).as(NSView.self) }
    // The supplied rectangle is already the text inset. Small ProKit
    // fields have a nine-point inset for an eleven-point font.
    var area = rect.pointee
    if let control, text.editable, let context = NSGraphicsContext.currentCG {
        let bounds = control.bounds
        let border = bounds.insetBy(dx: 0.5, dy: 0.5)
        CG.saveGState(context)
        CG.fill(CG.roundedRect(border, radius: 2), NSColor.textBackgroundColor(), in: context)
        CG.stroke(CG.roundedRect(border, radius: 2), NSColor(white: 0.7, alpha: 1), in: context)
        CG.restoreGState(context)
        text.drawKeyboardFocusRing(withFrame: bounds, in: control)
        area.origin.y = bounds.minY
        area.size.height = bounds.height
    }
    text.drawText(in: area, view: control)
}
#endif

/// The font overview configures this private cell by name. Keep the rule
/// editor's button type separate from NSButtonCell's tracking behavior.
@ObjCClass("NSRuleEditorButtonCell")
open class NSRuleEditorButtonCell: NSButtonCell {
    private var ruleType: Int = 0

    @ObjCMethod("init") public required init() { super.init() }
    @ObjCMethod("initTextCell:") public required init(textCell text: String?) { super.init(textCell: text) }
    @ObjCMethod("initImageCell:") public required init(imageCell image: NSImage?) { super.init(imageCell: image) }
    @ObjCMethod("initWithCoder:") public required init(coder: NSObject?) { super.init(coder: coder) }

    @ObjCMethod("ruleEditorButtonType") func ruleEditorButtonType() -> Int { ruleType }
    @ObjCMethod("setRuleEditorButtonType:") func setRuleEditorButtonType(_ value: Int) { ruleType = value }
}

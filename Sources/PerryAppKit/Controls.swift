import AppKitPrivate
import CPerryGeometry
import Glibc
import PerryCoreTextShared
import PerryObjCInterop
import SDL3Swift

// NSControl and the basic controls: a control keeps its values in its cell
// (made from +cellClass, or decoded from its nib) and draws it in its
// bounds. Buttons highlight while pressed and send their action when
// released over them, toggling their state first when they show one; text
// fields take keys while they are the first responder and tell their
// delegate as their text changes. NSAlert shows its message in an SDL
// message box (and on stderr) and answers with its first button. Save and
// open panels are in FilePanels.swift.

@ObjCClass("NSControl")
open class NSControl: NSView {
    nonisolated(unsafe) private static var customCellClasses: [ObjCClass: ObjCClass] = [:]

    /// Not retained.
    var target: UnsafeMutableRawPointer?
    var action: ObjCSelector?
    // ProKit reads the cell directly from NSControl, including while
    // decoding its themed subclasses. Swift retains the cell.
    override public class var objCInstanceVariables: [ObjCInstanceVariable] {
        [ObjCInstanceVariable("_cell", types: "@"),
         ObjCInstanceVariable("_conFlags", size: 4, alignment: 2, types: "I")]
    }
    private static let cellOffset = ObjCRuntime.ivarOffset(NSControl.objCClass, "_cell")
    var cellObject: NSCell? {
        didSet {
            if let offset = Self.cellOffset {
                objcObject.storeBytes(of: cellObject?.objcObject, toByteOffset: offset, as: UnsafeMutableRawPointer?.self)
            }
        }
    }
    /// What template images take as their color, the label color without one.
    var tintColor: NSColor?
    /// A control without a cell keeps its values here.
    private var ownEnabled = true
    var ignoresMultiClick = false
    var refusesFirstResponder = false
    /// The mouse is down in the control and was last inside it.
    var tracking = false

    public required init() {
        super.init()
        makeCell()
    }

    @ObjCMethod("initWithFrame:")
    public required init(frame: CGRect) {
        super.init(frame: frame)
        makeCell()
    }

    /// A view's keys, its cell and whether it is enabled; targets and
    /// actions are the nib's connections.
    @ObjCMethod("encodeWithCoder:")
    override func encode(with coder: NSObject?) {
        super.encode(with: coder)
        guard let coder else { return }
        let encoder = Encoder(coder: coder)
        encoder.object(cellObject, "NSCell")
        encoder.bool(enabled, "NSEnabled")
        if refusesFirstResponder { encoder.bool(true, "NSControlRefusesFirstResponder") }
    }

    /// NSControl's archive: its cell ("NSCell"), whether it is enabled, and
    /// a target and action it was archived with (as a scroller's).
    @ObjCMethod("initWithCoder:")
    public required init(coder: NSObject?) {
        super.init(coder: coder)
        guard let coder else {
            makeCell()
            return
        }
        let decoded = Coder(coder: coder)
        if let cell = decoded.object("NSCell")?.as(NSCell.self) {
            adopt(unarchivedCell(cell))
        } else {
            makeCell()
        }
        if decoded.has("NSEnabled") { enabled = decoded.bool("NSEnabled") }
        if let target = decoded.object("NSControlTarget") ?? decoded.object("NSTarget") { self.target = target.objcObject }
        if let action = decoded.string("NSControlAction") ?? decoded.string("NSAction") { self.action = ObjCSelector(action) }
        refusesFirstResponder = decoded.bool("NSControlRefusesFirstResponder")
        if let cell = cellObject {
            // The control's own tag is the one Interface Builder sets; the
            // cell's stands in where the archive has none for the control.
            tag = decoded.has("NSTag") ? decoded.integer("NSTag") : cell.tag
            if decoded.has("NSControlUsesSingleLineMode"), decoded.bool("NSControlUsesSingleLineMode") { cell.usesSingleLineMode = true }
        } else {
            tag = decoded.integer("NSTag")
        }
    }

    /// The cell of the control's +cellClass.
    private func makeCell() {
        guard let cls = Send.object(ObjCRuntime.objectClass(objcObject), "cellClass"),
              let allocated = Send.object(cls, "alloc"), let made = Send.object(allocated, "init") else { return }
        adopt(NSCell.objCInstance(made, ownership: .adopt))
        cellDidAppear()
    }

    private func adopt(_ cell: NSCell) {
        cellObject = cell
        cell.controlViewObject = objcObject
    }

    /// The cell to use for the one the control was archived with.
    func unarchivedCell(_ cell: NSCell) -> NSCell { cell }

    /// A control class's own settings for a cell it made.
    func cellDidAppear() {}

    static func customCellClass(for control: ObjCClass, through base: ObjCClass) -> ObjCClass? {
        var ancestor: ObjCClass? = control
        while let cls = ancestor {
            if let cell = customCellClasses[cls] { return cell }
            if cls == base { break }
            ancestor = cls.superclass
        }
        return nil
    }

    @ObjCClassMethod("cellClass") static func cellClass(_ control: ObjCClass) -> ObjCClass? {
        customCellClass(for: control, through: NSControl.objCClass) ?? Classes.named("NSActionCell")
    }

    @ObjCClassMethod("setCellClass:") static func setCellClass(_ control: ObjCClass, _ cell: ObjCClass?) {
        customCellClasses[control] = cell
    }

    // MARK: Values, kept by the cell

    var text: String {
        get { cellObject?.cellString ?? "" }
        set { cellObject?.setStringValue(newValue) }
    }
    var doubleValue: Double {
        get { cellObject?.doubleValue() ?? 0 }
        set { cellObject?.setDoubleValue(newValue) }
    }
    var font: NSObject? {
        get { cellObject?.font }
        set { cellObject?.font = newValue?.as(NSFont.self) }
    }
    var alignment: Int {
        get { cellObject?.alignment ?? 4 }
        set { cellObject?.alignment = newValue }
    }
    var enabled: Bool {
        get { cellObject?.enabled ?? ownEnabled }
        set {
            ownEnabled = newValue
            cellObject?.enabled = newValue
        }
    }

    @ObjCMethod("cell") func cell() -> NSCell? { cellObject }
    @ObjCMethod("setCell:")
    func setCell(_ cell: NSCell?) {
        // The Objective-C setter accepts id. A bridged value can arrive in
        // an NSCell wrapper without actually being a cell.
        if let cell, !cell.is(NSCell.self) { return }
        cellObject = cell
        cell?.controlViewObject = objcObject
        setNeedsDisplay(true)
    }
    @ObjCMethod("selectedCell") func selectedCell() -> NSCell? { cellObject }
    @ObjCMethod("selectedTag") func selectedTag() -> Int { cellObject?.tag ?? tag }
    // NSControl owns these accessors even though its tag is stored by NSView.
    // A replacement of NSView's tag method must leave a control's tag intact.
    @ObjCMethod("tag") override func viewTag() -> Int { tag }
    @ObjCMethod("setTag:") override func setTag(_ tag: Int) { self.tag = tag }
    @ObjCMethod("target") func controlTarget() -> NSObject? { target.map(NSObject.init) }
    @ObjCMethod("setTarget:") func setTarget(_ target: NSObject?) { self.target = target?.objcObject }
    @ObjCMethod("action") func controlAction() -> ObjCSelector? { action }
    @ObjCMethod("setAction:") func setAction(_ action: ObjCSelector?) { self.action = action }
    @ObjCMethod("isEnabled") func isEnabled() -> Bool { enabled }
    @ObjCMethod("setEnabled:")
    func setEnabled(_ enabled: Bool) {
        self.enabled = enabled
        setNeedsDisplay(true)
    }
    @ObjCMethod("objectValue") func objectValue() -> NSObject? { cellObject.flatMap { Send.object($0.objcObject, "objectValue") }.map(NSObject.init) }
    @ObjCMethod("setObjectValue:")
    func setObjectValue(_ value: NSObject?) {
        Send.void(cellObject?.objcObject, "setObjectValue:", value?.objcObject)
        valueChanged()
    }
    @ObjCMethod("stringValue")
    func controlStringValue() -> String { cellObject.flatMap { Send.object($0.objcObject, "stringValue") }.map { String(objCArgument: $0) } ?? "" }
    /// What isn't a string (a number out of the defaults, which AppKit
    /// takes without complaint) is shown by its description.
    @ObjCMethod("setStringValue:")
    func setStringValueObject(_ value: NSObject?) {
        var string = value?.objcObject
        if let object = string, !Send.bool(object, "isKindOfClass:", Classes.named("NSString")?.pointer) {
            string = Send.object(object, "description")
        }
        setStringValue(string.map { String(objCArgument: $0) })
    }
    func setStringValue(_ value: String?) {
        Send.void(cellObject?.objcObject, "setStringValue:", (value ?? "").objCArgument())
        valueChanged()
    }
    @ObjCMethod("attributedStringValue") func attributedStringValue() -> NSObject? { cellObject?.attributedStringValue() }
    @ObjCMethod("setAttributedStringValue:")
    func setAttributedStringValue(_ value: NSObject?) {
        cellObject?.setObjectValue(value)
        valueChanged()
    }
    @ObjCMethod("doubleValue") func controlDoubleValue() -> Double { cellObject.map { Send.double($0.objcObject, "doubleValue") } ?? 0 }
    @ObjCMethod("setDoubleValue:")
    func setDoubleValue(_ value: Double) {
        setObjectValue(NSNumber.make(double: value))
    }
    @ObjCMethod("intValue") func intValue() -> Int32 { Int32(truncatingIfNeeded: integerValue()) }
    @ObjCMethod("setIntValue:") func setIntValue(_ value: Int32) { setIntegerValue(Int(value)) }
    @ObjCMethod("integerValue") func integerValue() -> Int { cellObject.map { Send.integer($0.objcObject, "integerValue") } ?? 0 }
    @ObjCMethod("setIntegerValue:") func setIntegerValue(_ value: Int) { setObjectValue(NSNumber.make(integer: value)) }
    @ObjCMethod("floatValue") func floatValue() -> Float { Float(controlDoubleValue()) }
    @ObjCMethod("setFloatValue:") func setFloatValue(_ value: Float) { setDoubleValue(Double(value)) }
    @ObjCMethod("boolValue") func boolValue() -> Bool { integerValue() != 0 }
    @ObjCMethod("takeObjectValueFrom:") func takeObjectValue(from sender: NSObject?) { setObjectValue(sender.flatMap { Send.object($0.objcObject, "objectValue") }.map(NSObject.init)) }
    @ObjCMethod("takeStringValueFrom:") func takeStringValue(from sender: NSObject?) { setObjectValue(sender.flatMap { Send.object($0.objcObject, "stringValue") }.map(NSObject.init)) }
    @ObjCMethod("takeIntValueFrom:") func takeIntValue(from sender: NSObject?) { setIntegerValue(sender.map { Send.integer($0.objcObject, "integerValue") } ?? 0) }
    @ObjCMethod("takeDoubleValueFrom:") func takeDoubleValue(from sender: NSObject?) { setDoubleValue(sender.map { Send.double($0.objcObject, "doubleValue") } ?? 0) }
    @ObjCMethod("font") func controlFont() -> NSObject? { cellObject?.font }
    @ObjCMethod("setFont:")
    func setFont(_ font: NSObject?) {
        // The same font again changes nothing: views that set their fields'
        // fonts as they lay out would otherwise lay out every frame.
        let font = font?.as(NSFont.self)
        if let old = cellObject?.font, let font, old === font || old.isEqual(font) { return }
        cellObject?.font = font
        valueChanged()
    }
    @ObjCMethod("alignment") func controlAlignment() -> Int { Alignment.app(alignment) }
    @ObjCMethod("setAlignment:") func setAlignment(_ alignment: Int) { self.alignment = Alignment.app(alignment); setNeedsDisplay(true) }
    @ObjCMethod("formatter") func controlFormatter() -> NSObject? { cellObject?.formatter }
    @ObjCMethod("setFormatter:") func setFormatter(_ formatter: NSObject?) { cellObject?.formatter = formatter; valueChanged() }
    @ObjCMethod("baseWritingDirection") func baseWritingDirection() -> Int { cellObject?.writingDirection ?? -1 }
    @ObjCMethod("setBaseWritingDirection:") func setBaseWritingDirection(_ value: Int) { cellObject?.setBaseWritingDirection(value) }
    @ObjCMethod("controlSize") func controlControlSize() -> UInt { cellObject?.controlSize ?? 0 }
    @ObjCMethod("setControlSize:") func setControlSize(_ size: UInt) { cellObject?.controlSize = size }
    @ObjCMethod("isContinuous") func isContinuous() -> Bool { cellObject?.continuous ?? false }
    @ObjCMethod("setContinuous:") func setContinuous(_ value: Bool) { cellObject?.continuous = value }
    @ObjCMethod("lineBreakMode") func controlLineBreakMode() -> Int { cellObject?.lineBreakMode ?? 0 }
    @ObjCMethod("setLineBreakMode:") func setLineBreakMode(_ mode: Int) { cellObject?.setLineBreakMode(mode); setNeedsDisplay(true) }
    @ObjCMethod("usesSingleLineMode") func usesSingleLineMode() -> Bool { cellObject?.usesSingleLineMode ?? false }
    @ObjCMethod("setUsesSingleLineMode:") func setUsesSingleLineMode(_ value: Bool) { cellObject?.usesSingleLineMode = value }
    @ObjCMethod("ignoresMultiClick") func controlIgnoresMultiClick() -> Bool { ignoresMultiClick }
    @ObjCMethod("setIgnoresMultiClick:") func setIgnoresMultiClick(_ value: Bool) { ignoresMultiClick = value }
    @ObjCMethod("refusesFirstResponder") func controlRefusesFirstResponder() -> Bool { refusesFirstResponder }
    @ObjCMethod("setRefusesFirstResponder:") func setRefusesFirstResponder(_ value: Bool) { refusesFirstResponder = value }
    @ObjCMethod("isHighlighted") func isHighlighted() -> Bool { cellObject?.highlighted ?? false }
    @ObjCMethod("setHighlighted:") func setHighlighted(_ value: Bool) { cellObject?.setHighlighted(value) }
    @ObjCMethod("allowsExpansionToolTips") func allowsExpansionToolTips() -> Bool { false }
    @ObjCMethod("setAllowsExpansionToolTips:") func setAllowsExpansionToolTips(_ value: Bool) {}
    @ObjCMethod("currentEditor") func currentEditor() -> NSObject? { nil }
    @ObjCMethod("abortEditing") func abortEditing() -> Bool { false }
    @ObjCMethod("validateEditing") func validateEditing() {}
    @ObjCMethod("updateCell:") func updateCell(_ cell: NSObject?) { setNeedsDisplay(true) }
    @ObjCMethod("updateCellInside:") func updateCellInside(_ cell: NSObject?) { setNeedsDisplay(true) }
    @ObjCMethod("drawCell:") func drawCell(_ cell: NSObject?) { setNeedsDisplay(true) }
    @ObjCMethod("drawCellInside:") func drawCellInside(_ cell: NSObject?) { setNeedsDisplay(true) }
    @ObjCMethod("calcSize") func calcSize() {}
    /// The events the control sends its action for: its cell's.
    @ObjCMethod("sendActionOn:") func sendAction(on mask: UInt) -> Int { cellObject?.sendAction(on: mask) ?? 0 }

    /// The value changed: drawn again, and laid out for its new size.
    func valueChanged() {
        setNeedsDisplay(true)
        invalidateIntrinsicContentSize()
    }

    @ObjCMethod("sizeToFit")
    func sizeToFit() {
        guard let cell = cellObject else { return }
        let size = Send.size(cell.objcObject, "cellSize")
        Send.void(objcObject, "setFrameSize:", size: CGSize(width: size.width.rounded(.up), height: size.height.rounded(.up)))
    }

    @ObjCMethod("sizeThatFits:") func size(thatFits size: CGSize) -> CGSize { cellObject.map { Send.size($0.objcObject, "cellSize") } ?? size }

    @ObjCMethod("intrinsicContentSize")
    override func intrinsicContentSize() -> CGSize {
        guard let cell = cellObject else { return CGSize(width: -1, height: -1) }
        // A control that draws itself, with the plain cell NSControl makes
        // holding nothing, has no size of its own: its constraints and its
        // superview size it.
        let cls = ObjCRuntime.objectClass(cell.objcObject)
        if cls == NSActionCell.objCClass.pointer || cls == NSCell.objCClass.pointer, cell.objectValue == nil, cell.image == nil {
            return CGSize(width: -1, height: -1)
        }
        return Send.size(cell.objcObject, "cellSize")
    }

    @ObjCMethod("isFlipped") override func isFlipped() -> Bool { true }

    @ObjCMethod("drawRect:")
    override func draw(_ rect: CGRect) {
        guard let cell = cellObject else { return }
        typealias F = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, CGRect, UnsafeMutableRawPointer?) -> Void
        unsafeBitCast(ObjCRuntime.msgSend, to: F.self)(cell.objcObject, ObjCRuntime.selector("drawWithFrame:inView:"), bounds, objcObject)
    }

    /// Sends the action to the target, or along the responder chain.
    @ObjCMethod("sendAction:to:")
    func sendAction(_ action: ObjCSelector?, to target: NSObject?) -> Bool {
        BindingTable.pushValue(of: objcObject)
        guard let action, let app = App.shared else { return false }
        return app.sendAction(action, to: target, from: self)
    }

    @ObjCMethod("performClick:")
    func performClick(_ sender: NSObject?) { _ = sendAction(action, to: target.map(NSObject.init)) }

    /// Whether the control acts on a click: buttons, sliders and the like.
    var tracksClicks: Bool { false }

    @ObjCMethod("mouseDown:")
    override func mouseDown(_ event: NSObject?) {
        guard enabled, tracksClicks else { return super.mouseDown(event) }
        tracking = true
        cellObject?.setHighlighted(true)
    }

    @ObjCMethod("mouseDragged:")
    override func mouseDragged(_ event: NSObject?) {
        guard tracking, let event = event?.as(NSEvent.self) else { return super.mouseDragged(event) }
        let inside = bounds.contains(convert(event.locationInWindow, from: nil))
        if cellObject?.highlighted != inside { cellObject?.setHighlighted(inside) }
    }

    @ObjCMethod("mouseUp:")
    override func mouseUp(_ event: NSObject?) {
        guard tracking else { return super.mouseUp(event) }
        tracking = false
        cellObject?.setHighlighted(false)
        guard let event = event?.as(NSEvent.self), bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
        clicked()
    }

    /// A click was released over the control.
    func clicked() { Send.void(objcObject, "performClick:", nil) }

    @ObjCMethod("acceptsFirstMouse:") override func acceptsFirstMouse(_ event: NSObject?) -> Bool { true }
}

@ObjCClass("NSButton")
open class NSButton: NSControl {
    enum TintProminence: Int {
        case automatic, none, primary, secondary
    }

    enum BorderShape: Int {
        case automatic, capsule, roundedRectangle, circle

        static func legacyValue(_ value: Int) -> Int {
            switch value {
            case 1: return 2
            case 2: return 1
            case 3: return 3
            default: return 0
            }
        }
    }

    override public class var objCInstanceVariables: [ObjCInstanceVariable] {
        let size = MemoryLayout<Int>.size
        return [ObjCInstanceVariable("_perryTintProminence", size: size,
                                     alignment: size == 8 ? 3 : 2, types: size == 8 ? "q" : "i"),
                ObjCInstanceVariable("_perrySymbolConfiguration", types: "@"),
                ObjCInstanceVariable("_perryBorderShape", size: size,
                                     alignment: size == 8 ? 3 : 2, types: size == 8 ? "q" : "i")]
    }

    private static let tintProminenceOffset = ObjCRuntime.ivarOffset(NSButton.objCClass, "_perryTintProminence")!
    private static let symbolConfigurationOffset = ObjCRuntime.ivarOffset(NSButton.objCClass, "_perrySymbolConfiguration")!
    private static let borderShapeOffset = ObjCRuntime.ivarOffset(NSButton.objCClass, "_perryBorderShape")!

    private final var storedSymbolConfiguration: UnsafeMutableRawPointer? {
        objcObject.load(fromByteOffset: Self.symbolConfigurationOffset, as: UnsafeMutableRawPointer?.self)
    }

    deinit {
        ObjCRuntime.release(storedSymbolConfiguration)
    }

    var buttonCell: NSButtonCell? { cellObject?.as(NSButtonCell.self) }

    private static let initialButtonFrame = CGRect(x: 0, y: 0, width: 80, height: 32)

    static func make(title: String?, image: NSObject?, target: NSObject?, action: ObjCSelector?) -> NSButton {
        configure(NSButton(frame: initialButtonFrame), title: title, image: image, target: target, action: action)
    }

    private static func make(_ cls: ObjCClass, title: String?, image: NSObject?, target: NSObject?, action: ObjCSelector?) -> NSButton? {
        guard let allocated = Send.object(cls.pointer, "alloc"),
              let initialized = Send.initWithFrame(allocated, initialButtonFrame),
              let button = NSObject(objcObject: initialized, ownership: .adopt).as(NSButton.self) else { return nil }
        return configure(button, title: title, image: image, target: target, action: action)
    }

    private static func configure(_ button: NSButton, title: String?, image: NSObject?, target: NSObject?, action: ObjCSelector?) -> NSButton {
        button.title = title ?? ""
        button.image = image
        button.target = target?.objcObject
        button.action = action
        if image != nil && (title ?? "").isEmpty { button.buttonCell?.imagePosition = 1 }
        button.sizeToFit()
        return button
    }

    @ObjCClassMethod("cellClass") static func buttonCellClass(_ control: ObjCClass) -> ObjCClass? {
        customCellClass(for: control, through: NSButton.objCClass) ?? NSButtonCell.objCClass
    }

    var title: String {
        get { buttonCell?.title ?? "" }
        set { buttonCell?.setTitle(newValue); valueChanged() }
    }
    var alternateTitle: String {
        get { buttonCell?.alternateTitle ?? "" }
        set { buttonCell?.alternateTitle = newValue }
    }
    var state: Int {
        get { cellObject?.state ?? 0 }
        set { cellObject?.setState(newValue) }
    }
    var keyEquivalent: String {
        get { buttonCell?.keyEquivalentValue ?? "" }
        set { buttonCell?.keyEquivalentValue = newValue }
    }
    var keyEquivalentModifierMask: UInt {
        get { buttonCell?.keyEquivalentModifierMask ?? 0 }
        set { buttonCell?.keyEquivalentModifierMask = newValue }
    }
    var image: NSObject? {
        get { cellObject?.image }
        set {
            // A button that showed no image shows the one it is given, as
            // AppKit's do.
            if newValue != nil, let cell = buttonCell, cell.imagePosition == 0 { cell.setImagePosition(1) }
            cellObject?.setImage(newValue?.as(NSImage.self))
            valueChanged()
        }
    }
    var buttonType: UInt {
        get { buttonCell?.buttonType ?? 7 }
        set { buttonCell?.setButtonType(newValue) }
    }
    var bezelStyle: UInt {
        get { buttonCell?.bezelStyle ?? 1 }
        set { buttonCell?.setBezelStyle(newValue) }
    }
    var bordered: Bool {
        get { cellObject?.bordered ?? true }
        set { cellObject?.setBordered(newValue) }
    }

    @ObjCClassMethod("buttonWithTitle:target:action:")
    static func button(_ cls: ObjCClass, title: String?, target: NSObject?, action: ObjCSelector?) -> NSButton? {
        make(cls, title: title, image: nil, target: target, action: action)
    }
    @ObjCClassMethod("buttonWithImage:target:action:")
    static func button(_ cls: ObjCClass, image: NSObject?, target: NSObject?, action: ObjCSelector?) -> NSButton? {
        make(cls, title: "", image: image, target: target, action: action)
    }
    @ObjCClassMethod("buttonWithTitle:image:target:action:")
    static func button(_ cls: ObjCClass, title: String?, image: NSObject?, target: NSObject?, action: ObjCSelector?) -> NSButton? {
        make(cls, title: title, image: image, target: target, action: action)
    }
    @ObjCClassMethod("checkboxWithTitle:target:action:")
    static func checkbox(_ cls: ObjCClass, title: String?, target: NSObject?, action: ObjCSelector?) -> NSButton? {
        guard let button = make(cls, title: title, image: nil, target: target, action: action) else { return nil }
        button.buttonType = 3
        button.sizeToFit()
        return button
    }
    @ObjCClassMethod("radioButtonWithTitle:target:action:")
    static func radioButton(_ cls: ObjCClass, title: String?, target: NSObject?, action: ObjCSelector?) -> NSButton? {
        guard let button = make(cls, title: title, image: nil, target: target, action: action) else { return nil }
        button.buttonType = 4
        button.sizeToFit()
        return button
    }

    @ObjCMethod("title") func buttonTitle() -> String { title }
    @ObjCMethod("setTitle:") func setTitle(_ title: String?) { self.title = title ?? "" }
    @ObjCMethod("alternateTitle") func buttonAlternateTitle() -> String { alternateTitle }
    @ObjCMethod("setAlternateTitle:") func setAlternateTitle(_ title: String?) { alternateTitle = title ?? "" }
    @ObjCMethod("attributedTitle") func attributedTitle() -> NSObject? { buttonCell?.cellAttributedTitle() }
    @ObjCMethod("setAttributedTitle:") func setAttributedTitle(_ title: NSObject?) { buttonCell?.setAttributedTitle(title); valueChanged() }
    @ObjCMethod("setAttributedAlternateTitle:") func setAttributedAlternateTitle(_ title: NSObject?) {}
    @ObjCMethod("maximumNumberOfLines")
    final func maximumNumberOfLines() -> Int { buttonCell?.maximumNumberOfLines() ?? 0 }

    @ObjCMethod("setMaximumNumberOfLines:")
    final func setMaximumNumberOfLines(_ lines: Int) {
        buttonCell?.setMaximumNumberOfLines(lines)
    }

    @ObjCMethod("state") func buttonState() -> Int { state }
    @ObjCMethod("setState:") func setState(_ state: Int) { self.state = state }
    @ObjCMethod("keyEquivalent") func buttonKeyEquivalent() -> String { keyEquivalent }
    @ObjCMethod("setKeyEquivalent:") func setKeyEquivalent(_ key: String?) { keyEquivalent = key ?? "" }
    @ObjCMethod("keyEquivalentModifierMask") func buttonKeyEquivalentModifierMask() -> UInt { keyEquivalentModifierMask }
    @ObjCMethod("setKeyEquivalentModifierMask:") func setKeyEquivalentModifierMask(_ mask: UInt) { keyEquivalentModifierMask = mask }
    @ObjCMethod("image") func buttonImage() -> NSObject? { image }
    @ObjCMethod("setImage:") func setImage(_ image: NSObject?) { self.image = image }
    @ObjCMethod("alternateImage") func alternateImage() -> NSObject? { buttonCell?.alternateImage }
    @ObjCMethod("setAlternateImage:") func setAlternateImage(_ image: NSObject?) { buttonCell?.setAlternateImage(image?.as(NSImage.self)) }
    @ObjCMethod("imagePosition") func imagePosition() -> UInt { buttonCell?.imagePosition ?? 0 }
    @ObjCMethod("setImagePosition:") func setImagePosition(_ position: UInt) { buttonCell?.setImagePosition(position) }
    @ObjCMethod("imageScaling") func imageScaling() -> UInt { buttonCell?.imageScaling ?? 0 }
    @ObjCMethod("setImageScaling:") func setImageScaling(_ scaling: UInt) { buttonCell?.setImageScaling(scaling) }
    @ObjCMethod("setImageHugsTitle:") func setImageHugsTitle(_ value: Bool) {}
    @ObjCMethod("setButtonType:") func setButtonType(_ type: UInt) { buttonType = type }
    @ObjCMethod("bezelStyle") func buttonBezelStyle() -> UInt { bezelStyle }
    @ObjCMethod("setBezelStyle:") func setBezelStyle(_ style: UInt) { bezelStyle = style }
    @ObjCMethod("isBordered") func isBordered() -> Bool { bordered }
    @ObjCMethod("setBordered:") func setBordered(_ value: Bool) { bordered = value }
    @ObjCMethod("isTransparent") func isTransparent() -> Bool { buttonCell?.transparent ?? false }
    @ObjCMethod("setTransparent:") func setTransparent(_ value: Bool) { buttonCell?.setTransparent(value) }
    @ObjCMethod("bezelColor") func bezelColor() -> NSObject? { buttonCell?.bezelColor }
    @ObjCMethod("setBezelColor:") func setBezelColor(_ color: NSObject?) { buttonCell?.setBezelColor(color?.as(NSColor.self)) }
    @ObjCMethod("contentTintColor") func contentTintColor() -> NSColor? { tintColor }
    @ObjCMethod("setContentTintColor:") func setContentTintColor(_ color: NSColor?) { tintColor = color; setNeedsDisplay(true) }
    @ObjCMethod("tintProminence")
    final func tintProminence() -> Int { objcObject.load(fromByteOffset: Self.tintProminenceOffset, as: Int.self) }

    @ObjCMethod("setTintProminence:")
    final func setTintProminence(_ prominence: Int) {
        objcObject.storeBytes(of: prominence, toByteOffset: Self.tintProminenceOffset, as: Int.self)
        setNeedsDisplay(true)
    }

    @ObjCClassMethod("defaultBorderShape")
    static func defaultBorderShape() -> Int { BorderShape.automatic.rawValue }

    @ObjCMethod("borderShape")
    final func borderShape() -> Int { objcObject.load(fromByteOffset: Self.borderShapeOffset, as: Int.self) }

    @ObjCMethod("setBorderShape:")
    final func setBorderShape(_ value: Int) {
        guard let shape = BorderShape(rawValue: value), shape.rawValue != borderShape() else { return }
        objcObject.storeBytes(of: shape.rawValue, toByteOffset: Self.borderShapeOffset, as: Int.self)
        valueChanged()
    }

    @ObjCMethod("_borderShape")
    final func legacyBorderShape() -> Int { BorderShape.legacyValue(borderShape()) }

    @ObjCMethod("_setBorderShape:")
    final func setLegacyBorderShape(_ value: Int) { setBorderShape(BorderShape.legacyValue(value)) }

    @ObjCMethod("allowsMixedState") func allowsMixedState() -> Bool { cellObject?.allowsMixedState ?? false }
    @ObjCMethod("setAllowsMixedState:") func setAllowsMixedState(_ value: Bool) { cellObject?.allowsMixedState = value }
    @ObjCMethod("showsBorderOnlyWhileMouseInside") func showsBorderOnlyWhileMouseInside() -> Bool { buttonCell?.showsBorderOnlyWhileMouseInside ?? false }
    @ObjCMethod("setShowsBorderOnlyWhileMouseInside:") func setShowsBorderOnlyWhileMouseInside(_ value: Bool) { buttonCell?.showsBorderOnlyWhileMouseInside = value }
    @ObjCMethod("setNextState") func setNextState() { cellObject?.setNextState() }
    @ObjCMethod("highlight:") func highlight(_ value: Bool) { cellObject?.setHighlighted(value) }
    @ObjCMethod("setPeriodicDelay:interval:") func setPeriodicDelay(_ delay: Float, interval: Float) {}
    @ObjCMethod("setSound:") func setSound(_ sound: NSObject?) {}
    @ObjCMethod("setSpringLoaded:") func setSpringLoaded(_ value: Bool) {}
    @ObjCMethod("setMaxAcceleratorLevel:") func setMaxAcceleratorLevel(_ value: Int) {}
    @ObjCMethod("setHasDestructiveAction:") func setHasDestructiveAction(_ value: Bool) {}
    @ObjCMethod("symbolConfiguration")
    final func symbolConfiguration() -> NSObject? { storedSymbolConfiguration.map { NSObject($0) } }

    @ObjCMethod("setSymbolConfiguration:")
    func setSymbolConfiguration(_ value: NSObject?) {
        let old = storedSymbolConfiguration
        guard old != value?.objcObject else { return }
        let copy = Send.object(value?.objcObject, "copy")
        objcObject.storeBytes(of: copy, toByteOffset: Self.symbolConfigurationOffset, as: UnsafeMutableRawPointer?.self)
        ObjCRuntime.release(old)
        valueChanged()
    }

    override var tracksClicks: Bool { true }

    /// Toggles a state the button shows, then sends the action.
    @ObjCMethod("performClick:")
    override func performClick(_ sender: NSObject?) {
        guard enabled else { return }
        if let cell = buttonCell {
            if cell.buttonType == 4 {
                cell.setState(1)
                // The radio buttons sharing its action and superview turn off.
                for sibling in superview?.subviews ?? [] where sibling !== self {
                    guard let other = sibling.as(NSButton.self), other.buttonType == 4, other.action == action else { continue }
                    other.state = 0
                }
            } else if cell.showsState {
                cell.setState(cell.state == 0 ? 1 : 0)
            }
        }
        _ = sendAction(action, to: target.map(NSObject.init))
    }

    @ObjCMethod("performKeyEquivalent:")
    override func performKeyEquivalent(_ event: NSObject?) -> Bool {
        guard let event = event?.as(NSEvent.self), enabled, !keyEquivalent.isEmpty, !hidden,
              event.charactersIgnoringModifiers == keyEquivalent,
              event.modifierFlags & 0xffff_0000 & ~ModifierFlags.capsLock == keyEquivalentModifierMask & 0xffff_0000 else { return false }
        performClick(nil)
        return true
    }
}

@ObjCClass("NSTextField")
open class NSTextField: NSControl {
    /// Not retained.
    var delegate: UnsafeMutableRawPointer?
    // An input hint, independent of the field's value and secure entry.
    private var inputContentType: String?
    @ObjCMethod("contentType") func contentType() -> String? { inputContentType }
    @ObjCMethod("setContentType:") func setContentType(_ type: String?) { inputContentType = type }

    private var writingToolsAllowed = true

    @ObjCMethod("allowsWritingTools") func allowsWritingTools() -> Bool { writingToolsAllowed }
    @ObjCMethod("setAllowsWritingTools:") func setAllowsWritingTools(_ allowed: Bool) { writingToolsAllowed = allowed }

    private let suggestionsDelegateReference = WeakObject()
    var editing = false
    var edited = false
    // Character offset while editing. Nil follows the end of the field.
    private(set) var insertionPoint: Int? {
        didSet { coalescingTyping = false }
    }
    private var coalescingTyping = false
    private var selectionAnchor: Int?
    private var initialWordSelection: Range<Int>?
    private var fieldUndoManager: NSObject?

    // Keep transient field edits out of the surrounding document's history.
    @ObjCMethod("undoManager")
    override func undoManager() -> NSObject? {
        guard editing, !isSecureField else { return super.undoManager() }
        if fieldUndoManager == nil,
           let manager = Send.object(Send.object(ObjCRuntime.classObject("NSUndoManager"), "alloc"), "init") {
            fieldUndoManager = NSObject(objcObject: manager, ownership: .adopt)
            // Each entry holds a full field value and selection.
            typealias SetLimit = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, Int) -> Void
            unsafeBitCast(ObjCRuntime.msgSend, to: SetLimit.self)(manager, ObjCRuntime.selector("setLevelsOfUndo:"), 100)
        }
        return fieldUndoManager
    }

    private func clearFieldHistory() {
        Send.void(fieldUndoManager?.objcObject, "removeAllActions")
        fieldUndoManager = nil
    }

    private func registerFieldUndo(typing: Bool) -> Bool {
        guard editing, !isSecureField, let manager = undoManager()?.objcObject,
              Send.bool(manager, "isUndoRegistrationEnabled") else { return false }
        // One snapshot restores the selection and text from before the first keystroke.
        if typing, coalescingTyping, fieldSelection.isEmpty, Send.bool(manager, "canUndo") { return true }
        guard let text = controlStringValue().objCArgument() else { return false }
        let state = NSMutableArray.of([NSObject(text), NSNumber.make(integer: insertionPoint ?? -1),
                                      NSNumber.make(integer: selectionAnchor ?? -1)])
        typealias Register = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafeMutableRawPointer,
                                              UnsafeRawPointer, UnsafeMutableRawPointer) -> Void
        unsafeBitCast(ObjCRuntime.msgSend, to: Register.self)(manager, ObjCRuntime.selector("registerUndoWithTarget:selector:object:"),
                                                              objcObject, ObjCRuntime.selector("_perryUndoFieldEdit:"), state.objcObject)
        return typing
    }

    @ObjCMethod("_perryUndoFieldEdit:")
    func undoFieldEdit(_ state: NSObject?) {
        guard editing, !isSecureField, let parts = state?.as(NSArray.self)?.elements, parts.count == 3 else { return }
        let cursor = Send.integer(parts[1].objcObject, "integerValue")
        let anchor = Send.integer(parts[2].objcObject, "integerValue")
        applyTextEdit(String(objCArgument: parts[0].objcObject), cursor: cursor < 0 ? nil : cursor,
                      anchor: anchor < 0 ? nil : anchor)
        if cellObject?.continuous == true { _ = sendAction(action, to: target.map(NSObject.init)) }
    }


    // Keep the active end separate so reversing direction can shrink a selection.
    var fieldSelection: Range<Int> {
        let count = controlStringValue().count
        let cursor = min(insertionPoint ?? count, count)
        let anchor = min(selectionAnchor ?? cursor, count)
        return min(anchor, cursor)..<max(anchor, cursor)
    }

    override func setStringValue(_ value: String?) {
        clearFieldHistory()
        insertionPoint = nil
        selectionAnchor = nil
        super.setStringValue(value)
    }

    private var textMovement: Int?
    var preferredMaxLayoutWidth: CGFloat = 0
    var maximumNumberOfLines = 0

    var fieldCell: NSTextFieldCell? { cellObject?.as(NSTextFieldCell.self) }

    @ObjCClassMethod("cellClass") static func textFieldCellClass(_ control: ObjCClass) -> ObjCClass? {
        customCellClass(for: control, through: NSTextField.objCClass) ?? NSTextFieldCell.objCClass
    }

    /// A field made in code is an editable, bezeled box.
    override func cellDidAppear() {
        guard let cell = fieldCell else { return }
        (cell.editable, cell.selectable, cell.bezeled, cell.drawsBackground) = (true, true, true, true)
        cell.backgroundColor = NSColor.textBackgroundColor()
        cell.usesSingleLineMode = false
        cell.wraps = false
        cell.lineBreakMode = 2
    }

    @ObjCMethod("initWithCoder:")
    public required init(coder: NSObject?) {
        super.init(coder: coder)
        guard let coder else { return }
        let decoded = Coder(coder: coder)
        preferredMaxLayoutWidth = decoded.double("NSPreferredMaxLayoutWidth")
        maximumNumberOfLines = decoded.integer("NSTextFieldMaximumNumberOfLines")
    }

    public required init() { super.init() }

    @ObjCMethod("initWithFrame:")
    public required init(frame: CGRect) { super.init(frame: frame) }

    private static func make(_ cls: ObjCClass, _ text: String?, editable: Bool, wrapping: Bool = false) -> NSTextField? {
        let frame = CGRect(x: 0, y: 0, width: 200, height: 22)
        guard let allocated = Send.object(cls.pointer, "alloc"),
              let initialized = Send.initWithFrame(allocated, frame),
              let field = NSObject(objcObject: initialized, ownership: .adopt).as(NSTextField.self) else { return nil }
        field.text = text ?? ""
        if !editable, let cell = field.fieldCell {
            (cell.editable, cell.selectable, cell.bezeled, cell.bordered, cell.drawsBackground) = (false, false, false, false, false)
            cell.wraps = wrapping
            // A single-line label should keep its intrinsic height when a
            // fixed window resizes around changing content below it.
            if !wrapping { field.hugging[1] = 750 }
            cell.lineBreakMode = wrapping ? 0 : 2
        }
        field.sizeToFit()
        return field
    }

    @ObjCClassMethod("labelWithString:")
    static func label(_ cls: ObjCClass, string: String?) -> NSTextField? { make(cls, string, editable: false) }
    @ObjCClassMethod("wrappingLabelWithString:")
    static func wrappingLabel(_ cls: ObjCClass, string: String?) -> NSTextField? { make(cls, string, editable: false, wrapping: true) }
    @ObjCClassMethod("labelWithAttributedString:")
    static func label(_ cls: ObjCClass, attributedString: NSObject?) -> NSTextField? {
        guard let field = make(cls, nil, editable: false) else { return nil }
        field.setAttributedStringValue(attributedString)
        field.sizeToFit()
        return field
    }
    @ObjCClassMethod("textFieldWithString:")
    static func textField(_ cls: ObjCClass, string: String?) -> NSTextField? { make(cls, string, editable: true) }

    @ObjCMethod("isEditable") func isEditable() -> Bool { fieldCell?.editable ?? false }
    @ObjCMethod("setEditable:")
    func setEditable(_ value: Bool) {
        fieldCell?.editable = value
        invalidateIntrinsicContentSize()
    }
    @ObjCMethod("isSelectable") func isSelectable() -> Bool { fieldCell?.isSelectable() ?? false }
    @ObjCMethod("setSelectable:") func setSelectable(_ value: Bool) { fieldCell?.selectable = value }
    @ObjCMethod("placeholderString") func placeholderString() -> String? { fieldCell?.placeholderString() }
    @ObjCMethod("setPlaceholderString:") func setPlaceholderString(_ text: String?) { fieldCell?.setPlaceholderString(text) }
    @ObjCMethod("placeholderAttributedString") func placeholderAttributedString() -> NSObject? { fieldCell?.placeholder }
    @ObjCMethod("setPlaceholderAttributedString:") func setPlaceholderAttributedString(_ text: NSObject?) { fieldCell?.setPlaceholderAttributedString(text) }
    @ObjCMethod("textColor") func fieldTextColor() -> NSObject? { fieldCell?.cellTextColor() }
    @ObjCMethod("setTextColor:") func setTextColor(_ color: NSObject?) { fieldCell?.setTextColor(color?.as(NSColor.self)) }
    @ObjCMethod("backgroundColor") func backgroundColor() -> NSObject? { fieldCell?.backgroundColor }
    @ObjCMethod("setBackgroundColor:") func setBackgroundColor(_ color: NSObject?) { fieldCell?.setBackgroundColor(color?.as(NSColor.self)) }
    @ObjCMethod("drawsBackground") func drawsBackground() -> Bool { fieldCell?.drawsBackground ?? false }
    @ObjCMethod("setDrawsBackground:") func setDrawsBackground(_ value: Bool) { fieldCell?.setDrawsBackground(value) }
    @ObjCMethod("isBezeled") func isBezeled() -> Bool { cellObject?.bezeled ?? false }
    @ObjCMethod("setBezeled:") func setBezeled(_ value: Bool) { cellObject?.setBezeled(value); invalidateIntrinsicContentSize() }
    @ObjCMethod("isBordered") func isBordered() -> Bool { cellObject?.bordered ?? false }
    /// A field made in code is bezeled; one told it has no border has no
    /// bezel either, as programs that make labels this way expect.
    @ObjCMethod("setBordered:")
    func setBordered(_ value: Bool) {
        cellObject?.setBordered(value)
        if !value, cellObject?.bezeled == true { cellObject?.setBezeled(false) }
        invalidateIntrinsicContentSize()
    }
    @ObjCMethod("bezelStyle") func bezelStyle() -> UInt { fieldCell?.bezelStyle ?? 0 }
    @ObjCMethod("setBezelStyle:") func setBezelStyle(_ style: UInt) { fieldCell?.setBezelStyle(style) }
    @ObjCMethod("delegate") func fieldDelegate() -> NSObject? { delegate.map(NSObject.init) }
    @ObjCMethod("setDelegate:") func setDelegate(_ delegate: NSObject?) { self.delegate = delegate?.objcObject }
    @ObjCMethod("suggestionsDelegate")
    final func suggestionsDelegate() -> NSObject? { suggestionsDelegateReference.object.map(NSObject.init) }
    @ObjCMethod("setSuggestionsDelegate:")
    final func setSuggestionsDelegate(_ delegate: NSObject?) { suggestionsDelegateReference.object = delegate?.objcObject }
    @ObjCMethod("maximumNumberOfLines") func fieldMaximumNumberOfLines() -> Int { maximumNumberOfLines }
    @ObjCMethod("setMaximumNumberOfLines:") func setMaximumNumberOfLines(_ lines: Int) { maximumNumberOfLines = lines; setNeedsDisplay(true) }
    @ObjCMethod("preferredMaxLayoutWidth") func fieldPreferredMaxLayoutWidth() -> CGFloat { preferredMaxLayoutWidth }
    @ObjCMethod("setPreferredMaxLayoutWidth:") func setPreferredMaxLayoutWidth(_ width: CGFloat) { preferredMaxLayoutWidth = width; invalidateIntrinsicContentSize() }
    @ObjCMethod("allowsEditingTextAttributes") func allowsEditingTextAttributes() -> Bool { cellObject?.allowsEditingTextAttributes ?? false }
    @ObjCMethod("setAllowsEditingTextAttributes:") func setAllowsEditingTextAttributes(_ value: Bool) { cellObject?.allowsEditingTextAttributes = value }
    @ObjCMethod("setImportsGraphics:") func setImportsGraphics(_ value: Bool) {}
    @ObjCMethod("setAllowsDefaultTighteningForTruncation:") func setAllowsDefaultTighteningForTruncation(_ value: Bool) {}
    @ObjCMethod("setLineBreakStrategy:") func setLineBreakStrategy(_ value: UInt) {}
    @ObjCMethod("setAutomaticTextCompletionEnabled:") func setAutomaticTextCompletionEnabled(_ value: Bool) {}
    @ObjCMethod("setAllowsCharacterPickerTouchBarItem:") func setAllowsCharacterPickerTouchBarItem(_ value: Bool) {}
    @ObjCMethod("setTextContentType:") func setTextContentType(_ value: NSObject?) {}
    @ObjCMethod("selectText:")
    func selectText(_ sender: NSObject?) {
        _ = window?.makeFirstResponder(self)
        selectAll(sender)
    }

    @ObjCMethod("selectAll:")
    func selectAll(_ sender: NSObject?) {
        guard editing else { return }
        insertionPoint = nil
        selectionAnchor = 0
        setNeedsDisplay(true)
    }

    @ObjCMethod("intrinsicContentSize")
    override func intrinsicContentSize() -> CGSize {
        guard let cell = fieldCell else { return super.intrinsicContentSize() }
        let lineHeight = Text.lineHeight(cell.effectiveFont)
        // A bordered input can omit the bezel. Its text should not set
        // the width of the field, especially when the editor is empty.
        if cell.editable && (cell.bezeled || cell.bordered) {
            return CGSize(width: -1, height: lineHeight + (cell.bezeled ? 6 : 2))
        }
        let width = preferredMaxLayoutWidth > 0 ? preferredMaxLayoutWidth - 4 : cell.wraps && frame.width > 0 && !translatesAutoresizingMask ? frame.width - 4 : .infinity
        var style = cell.textStyle
        if maximumNumberOfLines > 0 { style.maximumLines = maximumNumberOfLines }
        // Size an empty borderless input for its prompt, as drawn by the
        // cell. Otherwise a neighboring control can take its entire width.
        var runs = cell.textRuns(color: nil)
        if cell.editable, runs.allSatisfy({ $0.text.isEmpty }), let placeholder = cell.placeholder {
            if placeholder.responds(to: "UTF8String") {
                runs = [TextRun(text: placeholder.stringValue, font: cell.effectiveFont, color: nil)]
            } else {
                runs = Text.runs(placeholder, font: cell.effectiveFont, color: nil).runs
            }
        }
        let size = Text.size(runs, width: cell.wraps ? width : .infinity, style: style)
        return CGSize(width: (size.width + 4).rounded(.up), height: max(size.height, lineHeight) + (cell.bezeled ? 6 : cell.bordered ? 2 : 0))
    }

    /// The first line's baseline: the text's inset from the top, as the
    /// cell draws it, and the font's ascent.
    @ObjCMethod("firstBaselineOffsetFromTop")
    override func firstBaselineOffsetFromTop() -> CGFloat {
        guard let cell = fieldCell else { return 0 }
        let inset: CGFloat = cell.bezeled ? 3 : cell.bordered ? 1 : 0
        return inset + Text.ascent(cell.effectiveFont)
    }

    /// The last line's baseline: one line's in a field that doesn't wrap,
    /// else the font's descent and the text's inset above the bottom.
    @ObjCMethod("baselineOffsetFromBottom")
    override func baselineOffsetFromBottom() -> CGFloat {
        guard let cell = fieldCell else { return 0 }
        if !cell.wraps || cell.usesSingleLineMode { return max(0, frame.height - firstBaselineOffsetFromTop()) }
        let inset: CGFloat = cell.bezeled ? 3 : cell.bordered ? 1 : 0
        return inset + Text.lineHeight(cell.effectiveFont) - Text.ascent(cell.effectiveFont)
    }

    @ObjCMethod("acceptsFirstResponder") override func acceptsFirstResponder() -> Bool { (fieldCell?.isSelectable() ?? false) && enabled && !refusesFirstResponder }

    @ObjCMethod("becomeFirstResponder")
    override func becomeFirstResponder() -> Bool {
        guard fieldCell?.editable == true else { return true }
        editing = true
        edited = false
        // Keyboard focus selects the field contents for replacement.
        selectionAnchor = App.shared?.currentEvent?.type == .keyDown ? 0 : nil
        _ = scrollRectToVisible(bounds)
        setNeedsDisplay(true)
        return true
    }

    @ObjCMethod("resignFirstResponder")
    override func resignFirstResponder() -> Bool {
        guard editing else { return true }
        editing = false
        clearFieldHistory()
        insertionPoint = nil
        selectionAnchor = nil
        setNeedsDisplay(true)
        if edited {
            BindingTable.pushValue(of: objcObject)
            notify("controlTextDidEndEditing:", "NSControlTextDidEndEditingNotification")
            if fieldCell?.sendsActionOnEndEditing == true { _ = sendAction(action, to: target.map(NSObject.init)) }
        }
        return true
    }

    /// The delegate hears of editing as AppKit's text fields tell it.
    private func notify(_ selector: String, _ name: String) {
        let info = NSMutableDictionary.empty()
        if let editor = window?.fieldEditor(true, for: self) {
            let value = controlStringValue()
            editor.setString(value)
            let selection = fieldSelection
            let location = UInt(value.prefix(selection.lowerBound).utf16.count)
            let end = UInt(value.prefix(selection.upperBound).utf16.count)
            editor.setSelectedRange(NSRange(location: location, length: end - location))
            info.set(editor, forKey: "NSFieldEditor")
        }
        if let textMovement { info.set(NSNumber.make(integer: textMovement), forKey: "NSTextMovement") }
        let notification = NSNotification.make(name: name, object: self, userInfo: info)
        if let delegate, Send.responds(delegate, selector) { Send.void(delegate, selector, notification.objcObject) }
        NSNotificationCenter.defaultCenter().post(notification)
    }

    /// User edits, including a search field's clear button, update bindings
    /// and notify the delegate before the control sends its action.
    func applyTextEdit(_ value: String, cursor: Int? = nil, anchor: Int? = nil, typing: Bool = false) {
        let continueTyping = registerFieldUndo(typing: typing)
        if !edited { notify("controlTextDidBeginEditing:", "NSControlTextDidBeginEditingNotification") }
        edited = true
        insertionPoint = cursor
        selectionAnchor = anchor
        coalescingTyping = continueTyping
        cellObject?.setStringValue(value)
        valueChanged()
        BindingTable.pushValue(of: objcObject, continuously: true)
        notify("controlTextDidChange:", "NSControlTextDidChangeNotification")
    }

    // Field selections use Character offsets, including for composed text.
    private func wordBoundary(in value: String, from cursor: Int, forward: Bool) -> Int {
        // Treat a password as a single unit so movement reveals no separators.
        if isSecureField { return forward ? value.count : 0 }
        let characters = Array(value)
        var index = cursor
        let step = forward ? 1 : -1
        var foundWord = false
        while forward ? index < characters.count : index > 0 {
            let hit = forward ? index : index - 1
            let character = characters[hit]
            // Match double-click selection for internal apostrophes while
            // keeping movement in whole characters, including emoji.
            let joinsWord = (character == "'" || character == "’") &&
                hit > 0 && hit + 1 < characters.count &&
                (characters[hit - 1].isLetter || characters[hit - 1].isNumber) &&
                (characters[hit + 1].isLetter || characters[hit + 1].isNumber)
            if character.isLetter || character.isNumber || joinsWord {
                foundWord = true
            } else if foundWord {
                break
            }
            index += step
        }
        return index
    }

    @ObjCMethod("mouseDown:")
    override func mouseDown(_ object: NSObject?) {
        if !positionCaret(object, dragging: false) { super.mouseDown(object) }
    }

    @ObjCMethod("mouseDragged:")
    override func mouseDragged(_ object: NSObject?) {
        if !positionCaret(object, dragging: true) { super.mouseDragged(object) }
    }

    // Expand UTF-16 word boundaries to whole Characters, including
    // surrogate pairs and combining sequences.
    private func fieldWord(in value: String, at offset: Int) -> Range<Int> {
        let hit = value.prefix(offset).utf16.count
        let range = TextWords.wordRange(Array(value.utf16), at: hit)
        var position = 0, start = 0
        for (index, character) in value.enumerated() {
            if position <= range.location { start = index }
            position += character.utf16.count
            if position >= range.location + range.length { return start..<(index + 1) }
        }
        return start..<value.count
    }

    private func positionCaret(_ object: NSObject?, dragging: Bool) -> Bool {
        guard editing, enabled, let event = object?.as(NSEvent.self) else { return false }
        if !dragging { initialWordSelection = nil }
        let multiple = !dragging && event.clickCount >= 2 && event.modifierFlags & ModifierFlags.shift == 0
        guard let offset = fieldCell?.insertionOffset(at: fromWindow(event.locationInWindow).x, in: bounds,
                                                       character: multiple || initialWordSelection != nil) else { return false }
        let value = controlStringValue()
        let count = value.count
        if (multiple || initialWordSelection != nil) && count > 0 {
            // Drag events need not repeat the original click count. Keep both
            // edges of the starting word so reversing the drag retains it.
            let whole = 0..<count
            let initial = initialWordSelection
            let line = initial == whole || event.clickCount >= 3 || isSecureField
            let hit = line ? whole : fieldWord(in: value, at: min(offset, count - 1))
            let start = initial ?? hit
            initialWordSelection = start
            if hit.lowerBound < start.lowerBound {
                selectionAnchor = start.upperBound
                insertionPoint = hit.lowerBound
            } else {
                selectionAnchor = start.lowerBound
                insertionPoint = hit.upperBound
            }
            setNeedsDisplay(true)
            return true
        }
        // Keep the initial click as the anchor even if the pointer crosses it.
        if dragging || event.modifierFlags & ModifierFlags.shift != 0 {
            if selectionAnchor == nil { selectionAnchor = insertionPoint ?? count }
        } else {
            selectionAnchor = nil
        }
        insertionPoint = min(offset, count)
        setNeedsDisplay(true)
        return true
    }

    @ObjCMethod("keyDown:")
    override func keyDown(_ eventObject: NSObject?) {
        guard editing, let event = eventObject?.as(NSEvent.self) else { return super.keyDown(eventObject) }
        var value = controlStringValue()
        var cursor = min(insertionPoint ?? value.count, value.count)
        var typed = event.characters
        let flags = event.modifierFlags
        // Route the standard Control bindings through the same selection
        // and edit paths as the navigation and deletion keys.
        if flags & ModifierFlags.control != 0 {
            switch KeyBindings.command(keyCode: event.keyCode, flags: flags) {
            case "moveToBeginningOfParagraph:", "moveToBeginningOfParagraphAndModifySelection:":
                typed = "\u{F729}"
            case "moveToEndOfParagraph:", "moveToEndOfParagraphAndModifySelection:":
                typed = "\u{F72B}"
            case "moveUp:", "moveUpAndModifySelection:": typed = "\u{F700}"
            case "moveDown:", "moveDownAndModifySelection:": typed = "\u{F701}"
            case "moveForward:", "moveForwardAndModifySelection:": typed = "\u{F703}"
            case "moveBackward:", "moveBackwardAndModifySelection:": typed = "\u{F702}"
            case "deleteForward:": typed = "\u{F728}"
            case "deleteBackward:": typed = "\u{7f}"
            case "transpose:":
                guard fieldSelection.isEmpty, cursor > 0, value.count >= 2 else { return }
                // Swap across the caret, or swap the last pair at the end of the field.
                var characters = Array(value)
                let right = min(cursor, characters.count - 1)
                characters.swapAt(right - 1, right)
                commitFieldEdit(String(characters), cursor: right + 1)
                return
            case "deleteToEndOfParagraph:":
                let range = fieldSelection.isEmpty ? cursor..<value.count : fieldSelection
                guard !range.isEmpty else { return }
                // The kill ring is shared across editors. Never publish a
                // secure field's contents, even when deleting a selection.
                if !isSecureField {
                    TextKillRing.entry = String(value.prefix(range.upperBound).dropFirst(range.lowerBound))
                    TextKillRing.mode = .replacing
                }
                replaceFieldRange(range, with: "")
                return
            case "yank:":
                guard let text = TextKillRing.entry, !text.isEmpty else { return }
                NSSetKillRingToYankedState()
                replaceFieldSelection(with: text)
                return
            default: break
            }
        }
        switch typed {
        case "\r", "\u{3}":
            let sendsOnEnd = edited && fieldCell?.sendsActionOnEndEditing == true
            textMovement = 0x10
            let resigned = window?.makeFirstResponder(nil) ?? resignFirstResponder()
            textMovement = nil
            guard resigned else { return }
            if !sendsOnEnd { _ = sendAction(action, to: target.map(NSObject.init)) }
            // An actionless field commits its edit before the dialog's
            // default button handles Return. A field action takes precedence.
            if action == nil, typed == "\r", event.modifierFlags & ModifierFlags.command == 0,
               let content = window?.contentView {
                _ = Send.bool(content.objcObject, "performKeyEquivalent:", event.objcObject)
            }
            return
        case "\t", "\u{19}":
            // Tab ends editing for the next key view, Shift-Tab the one
            // before, as the field editor makes the window do.
            let forward = typed == "\t" && event.modifierFlags & ModifierFlags.shift == 0
            window?.selectKeyView(forward: forward, from: self)
            return
        case "\u{1b}":
            // Give a dialog's Cancel button its shortcut while the field edits.
            // The window already tried Command equivalents before keyDown:.
            if event.modifierFlags & ModifierFlags.command == 0, let content = window?.contentView {
                _ = Send.bool(content.objcObject, "performKeyEquivalent:", event.objcObject)
            }
            return
        case "\u{F700}", "\u{F701}", "\u{F702}", "\u{F703}", "\u{F729}", "\u{F72B}":
            // In the single-line field editor, Up and Down reach the
            // beginning and end just like Home and End.
            let vertical = typed == "\u{F700}" || typed == "\u{F701}"
            let left = typed == "\u{F700}" || typed == "\u{F702}" || typed == "\u{F729}"
            let extending = event.modifierFlags & ModifierFlags.shift != 0
            let selection = fieldSelection
            if extending {
                if selectionAnchor == nil { selectionAnchor = cursor }
            } else {
                selectionAnchor = nil
            }
            if vertical || event.modifierFlags & ModifierFlags.command != 0 ||
               typed == "\u{F729}" || typed == "\u{F72B}" {
                cursor = left ? 0 : value.count
            } else if event.modifierFlags & ModifierFlags.option != 0 {
                cursor = wordBoundary(in: value, from: cursor, forward: !left)
            } else if !extending && !selection.isEmpty {
                cursor = left ? selection.lowerBound : selection.upperBound
            } else {
                cursor = min(value.count, max(0, cursor + (left ? -1 : 1)))
            }
            insertionPoint = cursor
            setNeedsDisplay(true)
            return
        case "\u{7f}", "\u{8}", "\u{F728}":
            guard !value.isEmpty else { return }
            // Keep the original caret and selection for the undo snapshot.
            var range = fieldSelection
            if range.isEmpty, flags & ModifierFlags.option != 0 {
                let boundary = wordBoundary(in: value, from: cursor, forward: typed == "\u{F728}")
                guard boundary != cursor else { return }
                range = min(cursor, boundary)..<max(cursor, boundary)
            } else if range.isEmpty, flags & ModifierFlags.command != 0, typed != "\u{F728}" {
                guard cursor > 0 else { return }
                range = 0..<cursor
            }
            if !range.isEmpty {
                replaceFieldRange(range, with: "")
                return
            } else {
                if typed != "\u{F728}" { cursor -= 1 }
                guard cursor >= 0, cursor < value.count else { return }
                value.remove(at: value.index(value.startIndex, offsetBy: cursor))
            }
        default:
            guard let typed = KeyBindings.text(event) else { return super.keyDown(eventObject) }
            replaceFieldSelection(with: typed, typing: true)
            return
        }
        commitFieldEdit(value, cursor: cursor)
    }

    private var isSecureField: Bool {
        // An archived field may have a secure cell even when the control
        // itself is a plain NSTextField.
        self.is(NSSecureTextField.self) || fieldCell?.is(NSSecureTextFieldCell.self) != false
    }

    private var canCopySelection: Bool {
        editing && enabled && !isSecureField && !fieldSelection.isEmpty
    }

    @ObjCMethod("validateMenuItem:")
    func validateMenuItem(_ item: NSMenuItem?) -> Bool {
        guard let action = item?.action else { return false }
        switch action.name {
        case "copy:": return canCopySelection
        case "cut:": return canCopySelection && isEditable()
        case "paste:": return editing && enabled && isEditable()
        default: return Send.responds(objcObject, action.name)
        }
    }

    private func copySelection() -> Bool {
        guard canCopySelection else { return false }
        let board = NSPasteboard.generalPasteboard()
        _ = board.clearContents()
        let range = fieldSelection
        let text = controlStringValue().prefix(range.upperBound).dropFirst(range.lowerBound)
        return board.setString(String(text), forType: Constants.NSPasteboardTypeString)
    }

    @ObjCMethod("copy:")
    func copyText(_ sender: NSObject?) { _ = copySelection() }

    @ObjCMethod("cut:")
    func cut(_ sender: NSObject?) {
        guard isEditable(), copySelection() else { return }
        replaceFieldSelection(with: "")
    }

    @ObjCMethod("paste:")
    func paste(_ sender: NSObject?) {
        guard editing, enabled, fieldCell?.editable == true,
              let text = NSPasteboard.generalPasteboard().string(forType: Constants.NSPasteboardTypeString),
              !text.isEmpty else { return }
        replaceFieldSelection(with: text)
    }

    private func replaceFieldSelection(with text: String, typing: Bool = false) {
        replaceFieldRange(fieldSelection, with: text, typing: typing)
    }

    private final func replaceFieldRange(_ range: Range<Int>, with text: String, typing: Bool = false) {
        let value = controlStringValue()
        let prefix = String(value.prefix(range.lowerBound)) + text
        let result = prefix + String(value.dropFirst(range.upperBound))
        commitFieldEdit(result, cursor: prefix.count, typing: typing)
    }

    private func commitFieldEdit(_ value: String, cursor: Int, typing: Bool = false) {
        applyTextEdit(value, cursor: cursor == value.count ? nil : cursor, typing: typing)
        if cellObject?.continuous == true { _ = sendAction(action, to: target.map(NSObject.init)) }
    }

    @ObjCMethod("performKeyEquivalent:")
    override func performKeyEquivalent(_ event: NSObject?) -> Bool { false }
}

@ObjCClass("NSSecureTextField")
open class NSSecureTextField: NSTextField {
    @ObjCClassMethod("cellClass") static func secureCellClass() -> ObjCClass? { NSSecureTextFieldCell.objCClass }

    /// A text field given this class in Interface Builder is archived with an
    /// ordinary cell, which would show the password. AppKit puts a secure one
    /// in its place, with its looks but not its value or formatter.
    override func unarchivedCell(_ cell: NSCell) -> NSCell {
        guard !cell.is(NSSecureTextFieldCell.self), let allocated = Send.object(NSSecureTextFieldCell.objCClass.pointer, "alloc"),
              let made = Send.object(allocated, "init") else { return cell }
        let secure = NSSecureTextFieldCell.objCInstance(made, ownership: .adopt)
        cell.copyValues(to: secure)
        secure.setStringValue("")
        (secure.formatter, secure.scrollable) = (nil, false)
        return secure
    }
}

@ObjCClass("NSImageView")
open class NSImageView: NSControl {
    /// Retain the requested range even on a standard-range display.
    private var dynamicRange: Int = 0

    @ObjCMethod("preferredImageDynamicRange")
    func preferredImageDynamicRange() -> Int { dynamicRange }

    @ObjCMethod("setPreferredImageDynamicRange:")
    func setPreferredImageDynamicRange(_ range: Int) {
        guard dynamicRange != range else { return }
        dynamicRange = range
        setNeedsDisplay(true)
    }

    var imageCell: NSImageCell? { cellObject?.as(NSImageCell.self) }
    var image: NSObject? {
        get { cellObject?.image }
        set {
            cellObject?.image = newValue?.as(NSImage.self)
            valueChanged()
        }
    }

    @ObjCClassMethod("cellClass") static func imageCellClass() -> ObjCClass? { NSImageCell.objCClass }

    @ObjCClassMethod("imageViewWithImage:")
    static func imageView(_ cls: ObjCClass, image: NSObject?) -> NSImageView? {
        let size = image?.as(NSImage.self)?.size ?? CGSize(width: 32, height: 32)
        let frame = CGRect(origin: .zero, size: size)
        guard let allocated = Send.object(cls.pointer, "alloc"),
              let initialized = Send.initWithFrame(allocated, frame),
              let view = NSObject(objcObject: initialized, ownership: .adopt).as(NSImageView.self) else { return nil }
        Send.void(view.objcObject, "setImage:", image?.objcObject)
        return view
    }

    @ObjCMethod("image") func viewImage() -> NSObject? { image }
    @ObjCMethod("setImage:") func setImage(_ image: NSObject?) { self.image = image }
    @ObjCMethod("imageScaling") func imageScaling() -> UInt { imageCell?.imageScaling ?? 0 }
    @ObjCMethod("setImageScaling:") func setImageScaling(_ scaling: UInt) { imageCell?.setImageScaling(scaling) }
    @ObjCMethod("imageAlignment") func imageAlignment() -> UInt { imageCell?.imageAlignment ?? 0 }
    @ObjCMethod("setImageAlignment:") func setImageAlignment(_ alignment: UInt) { imageCell?.setImageAlignment(alignment) }
    @ObjCMethod("imageFrameStyle") func imageFrameStyle() -> UInt { imageCell?.imageFrameStyle ?? 0 }
    @ObjCMethod("setImageFrameStyle:") func setImageFrameStyle(_ style: UInt) { imageCell?.setImageFrameStyle(style) }
    @ObjCMethod("setAnimates:") func setAnimates(_ value: Bool) {}
    @ObjCMethod("setEditable:") func setEditable(_ value: Bool) {}
    @ObjCMethod("isEditable") func isEditable() -> Bool { false }
    @ObjCMethod("contentTintColor") func contentTintColor() -> NSColor? { tintColor }
    @ObjCMethod("setContentTintColor:") func setContentTintColor(_ color: NSColor?) { tintColor = color; setNeedsDisplay(true) }
    @ObjCMethod("setSymbolConfiguration:") func setSymbolConfiguration(_ value: NSObject?) {}

    @ObjCMethod("intrinsicContentSize")
    override func intrinsicContentSize() -> CGSize { cellObject?.image?.size ?? CGSize(width: -1, height: -1) }
}

/// NSProgressIndicator: a bar, filled as far as its value, or a spinner.
/// NSProgressIndicatorStyle: bar 0, spinning 1.
@ObjCClass("NSProgressIndicator")
open class NSProgressIndicator: NSView {
    // AppKit's private methods that Xcode 4's Interface Builder swizzles,
    // so they must be here.
    /// Starts or stops the timer that animates it: it is drawn as it is.
    @ObjCMethod("_installHeartBeat:") func installHeartBeat(_ install: Bool) {}

    var bezeled = true
    var indeterminate = true
    var minValue: Double = 0
    var maxValue: Double = 100
    var value: Double = 0
    var style: UInt = 0
    var animating = false
    var displayedWhenStopped = true
    var controlSize: UInt = 0

    @ObjCMethod("initWithCoder:")
    public required init(coder: NSObject?) {
        super.init(coder: coder)
        guard let coder else { return }
        let decoded = Coder(coder: coder)
        let flags = decoded.integer("NSpiFlags")
        indeterminate = flags & 2 != 0
        style = flags & 0x1000 != 0 ? 1 : 0
        displayedWhenStopped = flags & 0x2000 == 0
        if decoded.has("NSMinValue") { minValue = decoded.double("NSMinValue") }
        if decoded.has("NSMaxValue") { maxValue = decoded.double("NSMaxValue") }
    }

    public required init() { super.init() }

    @ObjCMethod("initWithFrame:")
    public required init(frame: CGRect) { super.init(frame: frame) }

    @ObjCMethod("isIndeterminate") func isIndeterminate() -> Bool { indeterminate }
    @ObjCMethod("setIndeterminate:") func setIndeterminate(_ value: Bool) { indeterminate = value; setNeedsDisplay(true) }
    @ObjCMethod("minValue") func progressMinValue() -> Double { minValue }
    @ObjCMethod("setMinValue:") func setMinValue(_ value: Double) { minValue = value; setNeedsDisplay(true) }
    @ObjCMethod("maxValue") func progressMaxValue() -> Double { maxValue }
    @ObjCMethod("setMaxValue:") func setMaxValue(_ value: Double) { maxValue = value; setNeedsDisplay(true) }
    @ObjCMethod("doubleValue") func doubleValue() -> Double { value }
    @ObjCMethod("setDoubleValue:") func setDoubleValue(_ value: Double) { self.value = value; setNeedsDisplay(true) }
    @ObjCMethod("incrementBy:") func increment(by delta: Double) { setDoubleValue(value + delta) }
    @ObjCMethod("style") func progressStyle() -> UInt { style }
    @ObjCMethod("setStyle:") func setStyle(_ style: UInt) { self.style = style; setNeedsDisplay(true) }
    @ObjCMethod("controlSize") func progressControlSize() -> UInt { controlSize }
    @ObjCMethod("setControlSize:") func setControlSize(_ size: UInt) { controlSize = size }
    @ObjCMethod("setUsesThreadedAnimation:") func setUsesThreadedAnimation(_ value: Bool) {}
    @ObjCMethod("isBezeled") func isBezeled() -> Bool { bezeled }
    @ObjCMethod("setBezeled:") func setBezeled(_ value: Bool) { bezeled = value; setNeedsDisplay(true) }
    @ObjCMethod("isDisplayedWhenStopped") func isDisplayedWhenStopped() -> Bool { displayedWhenStopped }
    @ObjCMethod("setDisplayedWhenStopped:") func setDisplayedWhenStopped(_ value: Bool) { displayedWhenStopped = value; setNeedsDisplay(true) }
    @ObjCMethod("startAnimation:") func startAnimation(_ sender: NSObject?) { animating = true; setNeedsDisplay(true) }
    @ObjCMethod("stopAnimation:") func stopAnimation(_ sender: NSObject?) { animating = false; setNeedsDisplay(true) }
    @ObjCMethod("sizeToFit") func sizeToFit() {}
    @ObjCMethod("isFlipped") override func isFlipped() -> Bool { true }

    static func drawSpinner(in bounds: CGRect, phase: Int, context: CGRef) {
        // Twelve spokes around the center, fading.
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        let radius = min(bounds.width, bounds.height) / 2
        for spoke in 0..<12 {
            let angle = CGFloat(spoke - phase) * .pi / 6
            let (c, s) = (cos(angle), sin(angle))
            let line = Arrows.polyline([CGPoint(x: center.x + c * radius * 0.45, y: center.y + s * radius * 0.45),
                                        CGPoint(x: center.x + c * radius * 0.9, y: center.y + s * radius * 0.9)])
            CG.stroke(line, NSColor(white: 0, alpha: 0.15 + 0.6 * CGFloat(spoke) / 11), width: max(1.5, radius / 6), in: context)
        }
    }

    @ObjCMethod("drawRect:")
    override func draw(_ rect: CGRect) {
        guard let context = NSGraphicsContext.currentCG, animating || displayedWhenStopped else { return }
        if style == 1 {
            Self.drawSpinner(in: bounds, phase: 0, context: context)
            return
        }
        let track = CGRect(x: bounds.minX, y: bounds.midY - 3, width: bounds.width, height: 6)
        if bezeled { CG.fill(CG.roundedRect(track, radius: 3), NSColor(white: 0, alpha: 0.1), in: context) }
        let fraction = indeterminate ? (animating ? 0.35 : 0) : max(0, min(1, (value - minValue) / max(maxValue - minValue, .ulpOfOne)))
        guard fraction > 0 else { return }
        CG.fill(CG.roundedRect(CGRect(x: track.minX, y: track.minY, width: track.width * CGFloat(fraction), height: track.height), radius: 3),
                NSColor.controlAccentColor(), in: context)
    }
}

@ObjCClass("NSAlert")
open class NSAlert: NSObject {
    var messageText = ""
    var informativeText = ""
    var style: UInt = 0
    var buttons: [NSButton] = []
    var showsSuppressionButton = false
    var suppressionButton: NSButton?
    var accessoryView: NSObject?
    var icon: NSObject?
    var showsHelp = false
    var delegate: UnsafeMutableRawPointer?
    /// Made by +alertWithMessageText:…, whose buttons answer
    /// NSAlertDefaultReturn (1), NSAlertAlternateReturn (0) and
    /// NSAlertOtherReturn (-1).
    var legacyReturns = false

    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCClassMethod("alertWithError:")
    static func alert(error: NSObject?) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = Send.object(error?.objcObject, "localizedDescription").map { String(objCArgument: $0) } ?? "An error occurred."
        alert.informativeText = Send.object(error?.objcObject, "localizedRecoverySuggestion").map { String(objCArgument: $0) } ?? ""
        return alert
    }

    @ObjCMethod("messageText") func alertMessageText() -> String { messageText }
    @ObjCMethod("setMessageText:") func setMessageText(_ text: String?) { messageText = text ?? "" }
    @ObjCMethod("informativeText") func alertInformativeText() -> String { informativeText }
    @ObjCMethod("setInformativeText:") func setInformativeText(_ text: String?) { informativeText = text ?? "" }
    /// NSAlertStyle: warning 0, informational 1, critical 2.
    @ObjCMethod("alertStyle") func alertStyle() -> UInt { style }
    @ObjCMethod("setAlertStyle:") func setAlertStyle(_ style: UInt) { self.style = style }
    @ObjCMethod("buttons") func alertButtons() -> NSObject { NSMutableArray.of(buttons) }

    /// Buttons answer NSAlertFirstButtonReturn (1000) and on, in order.
    @ObjCMethod("addButtonWithTitle:")
    func addButton(title: String?) -> NSButton {
        let button = NSButton.make(title: title, image: nil, target: nil, action: nil)
        button.tag = 1000 + buttons.count
        buttons.append(button)
        return button
    }

    @ObjCMethod("showsSuppressionButton") func alertShowsSuppressionButton() -> Bool { showsSuppressionButton }
    @ObjCMethod("setShowsSuppressionButton:") func setShowsSuppressionButton(_ value: Bool) { showsSuppressionButton = value }
    @ObjCMethod("suppressionButton")
    func alertSuppressionButton() -> NSButton? {
        if suppressionButton == nil {
            suppressionButton = NSButton.make(title: "Do not show this message again", image: nil, target: nil, action: nil)
            suppressionButton?.buttonType = 3
        }
        return suppressionButton
    }
    @ObjCMethod("accessoryView") func alertAccessoryView() -> NSObject? { accessoryView }
    @ObjCMethod("setAccessoryView:") func setAccessoryView(_ view: NSObject?) { accessoryView = view }
    @ObjCMethod("icon") func alertIcon() -> NSObject? { icon }
    @ObjCMethod("setIcon:") func setIcon(_ icon: NSObject?) { self.icon = icon }
    @ObjCMethod("showsHelp") func alertShowsHelp() -> Bool { showsHelp }
    @ObjCMethod("setShowsHelp:") func setShowsHelp(_ value: Bool) { showsHelp = value }
    @ObjCMethod("delegate") func alertDelegate() -> NSObject? { delegate.map(NSObject.init) }
    @ObjCMethod("setDelegate:") func setDelegate(_ delegate: NSObject?) { self.delegate = delegate?.objcObject }
    @ObjCMethod("layout") func layout() {}
    // Clients configure the initial responder before presenting the alert.
    // Keep the same panel for the lifetime of the alert, without showing it
    // alongside the SDL message box.
    private var panel: NSPanel?
    @ObjCMethod("window")
    func window() -> NSWindow {
        if let panel { return panel }
        let host = NSPanel(contentRect: .zero, styleMask: StyleMask.titled, backing: 2, defer: true)
        panel = host
        return host
    }

    /// Shows the message with the alert's buttons, the first one the default
    /// (Return) and a Cancel one Escape's, and answers with the one chosen:
    /// NSAlertFirstButtonReturn (1000) and on. With no display, or one
    /// button and PERRY_APPKIT_QUIET_ALERTS, it is only logged and the first
    /// button answers.
    @ObjCMethod("runModal")
    func runModal() -> Int {
        let chosen = modalChoice()
        guard legacyReturns else { return chosen }
        return [1, 0, -1][max(0, min(2, chosen - 1000))]
    }

    private func modalChoice() -> Int {
        // SDL binds Return to its first button. Keep the original button
        // objects so a custom tag still reaches the completion handler.
        var choices = buttons
        if let responder = panel?.initialFirstResponder,
           let index = choices.firstIndex(where: { $0.objcObject == responder.objcObject }) {
            choices.insert(choices.remove(at: index), at: 0)
        }
        let titles = choices.map(\.title)
        appKitWarning("alert: \(messageText)\(informativeText.isEmpty ? "" : " — \(informativeText)")"
                      + (titles.isEmpty ? "" : " [\(titles.joined(separator: ", "))]"))
        // PERRY_APPKIT_QUIET_ALERTS: an alert with no choice to make (one
        // button or none) is only logged, so a game showing one runs on.
        let quiet = getenv("PERRY_APPKIT_QUIET_ALERTS") != nil && titles.count <= 1
        guard !quiet, SDLSession.start() else { return choices.first?.tag ?? 1000 }
        let flags: MessageBoxFlags = style == 2 ? .error : style == 1 ? .information : .warning
        // Window decorations may be absent or truncate the title. Keep
        // the complete alert, including the error itself, in the body.
        let title = DesktopMenus.appName
        let message = Self.wrapped([messageText, informativeText].filter { !$0.isEmpty }.joined(separator: "\n\n"))
        // On X11, SDL can count a borderless parent's root offset twice,
        // placing the entire modal dialog outside the display. Let SDL
        // center it on the display for these windows.
        let key = Windows.key
        let borderless = (key?.styleMask ?? 0) & StyleMask.titled == 0
        let parent = SDL.currentVideoDriver == "x11" && borderless ? nil : key?.sdlWindow
        guard !titles.isEmpty else {
            try? SDL.showSimpleMessageBox(flags: flags, title: title, message: message, window: parent)
            return 1000
        }
        let cancel = choices.firstIndex { $0.keyEquivalent == "\u{1b}" } ?? titles.firstIndex(of: "Cancel")
        let chosen: Int??
        do {
            chosen = try SDL.showMessageBox(flags: flags, title: title, message: message, buttons: titles,
                                            escapeIndex: cancel, window: parent)
        } catch {
            appKitWarning("alert: not shown: \(error)")
            chosen = nil
        }
        // Closing the box answers as Escape would: with Cancel, if there is
        // one, else the first button.
        let index = chosen.flatMap { $0 } ?? (cancel ?? 0)
        return choices[index].tag
    }

    /// Text broken into lines of at most about 80 characters at spaces, as
    /// SDL's boxes don't wrap it.
    static func wrapped(_ text: String, width: Int = 80) -> String {
        LineEndings.lines(of: text).map { paragraph -> String in
            var lines: [String] = []
            var line = ""
            for word in paragraph.split(separator: " ", omittingEmptySubsequences: false) {
                if !line.isEmpty, line.count + 1 + word.count > width {
                    lines.append(line)
                    line = String(word)
                } else {
                    line += line.isEmpty ? String(word) : " " + word
                }
            }
            lines.append(line)
            return lines.joined(separator: "\n")
        }.joined(separator: "\n")
    }

    @ObjCMethod("beginSheetModalForWindow:completionHandler:")
    func beginSheetModal(for window: NSObject?, completionHandler: ObjCBlock?) {
        let response = runModal()
        if let completionHandler { Dispatch.onMain { Blocks.call(completionHandler, response) } }
    }

    @ObjCMethod("beginSheetModalForWindow:modalDelegate:didEndSelector:contextInfo:")
    func beginSheetModal(for window: NSObject?, modalDelegate: NSObject?, didEndSelector: ObjCSelector?, contextInfo: UnsafeMutableRawPointer?) {
        _ = runModal()
    }
}

// MARK: - The original alert

extension NSAlert {
    /// +alertWithMessageText:defaultButton:alternateButton:otherButton:
    /// informativeTextWithFormat:, which ends in a format's arguments: a
    /// method of no fixed arity, added by hand. Its buttons are the default
    /// ("OK" when it has no title), the alternate and the other, as given.
    /// The format's first %@ is its first argument on i386 and x86_64,
    /// where that argument is where a fixed one after the format would be;
    /// elsewhere the format is the text as it is.
    static func registerLegacyConstructor() {
        typealias Object = UnsafeMutableRawPointer?
        typealias Make = @convention(c) (Object, UnsafeRawPointer?, Object, Object, Object, Object, Object, Object) -> Object
        let make: Make = { cls, _, message, defaultTitle, alternateTitle, otherTitle, format, first in
            guard let made = Send.object(cls, "new"), let alert = NSObject(made).as(NSAlert.self) else { return nil }
            func text(_ string: Object) -> String? { string.map { String(objCArgument: $0) } }
            alert.messageText = text(message) ?? ""
            var informative = text(format) ?? ""
            #if arch(x86_64) || arch(i386)
            if let range = informative.firstRange(of: "%@") {
                let argument = first.flatMap { Send.object($0, "description") }.map { String(objCArgument: $0) } ?? "(null)"
                informative.replaceSubrange(range, with: argument)
            }
            #endif
            alert.informativeText = informative
            _ = alert.addButton(title: text(defaultTitle) ?? "OK")
            if let title = text(alternateTitle) { _ = alert.addButton(title: title) }
            if let title = text(otherTitle) { _ = alert.addButton(title: title) }
            alert.legacyReturns = true
            return Send.object(made, "autorelease")
        }
        NSAlert.objCClass.addMethod("alertWithMessageText:defaultButton:alternateButton:otherButton:informativeTextWithFormat:",
                                    types: "@@:@@@@@", implementation: unsafeBitCast(make, to: UnsafeRawPointer.self),
                                    isClassMethod: true)
    }
}

/// A two-position control. Keep the value in NSControl's cell so that
/// value bindings see the same change as the action's target.
@ObjCClass("NSSwitch")
open class NSSwitch: NSControl {
    public required init() { super.init() }
    @ObjCMethod("initWithFrame:")
    public required init(frame: CGRect) { super.init(frame: frame) }
    @ObjCMethod("initWithCoder:")
    public required init(coder: NSObject?) { super.init(coder: coder) }

    @ObjCMethod("state") func switchState() -> Int { integerValue() == 0 ? 0 : 1 }
    @ObjCMethod("setState:") func setState(_ value: Int) { setIntegerValue(value == 0 ? 0 : 1) }

    override var tracksClicks: Bool { true }
    @ObjCMethod("performClick:")
    override func performClick(_ sender: NSObject?) {
        guard enabled else { return }
        setState(1 - switchState())
        super.performClick(sender)
    }

    @ObjCMethod("setControlSize:")
    override func setControlSize(_ size: UInt) {
        super.setControlSize(size)
        invalidateIntrinsicContentSize()
        setNeedsDisplay(true)
    }

    @ObjCMethod("intrinsicContentSize")
    override func intrinsicContentSize() -> CGSize {
        switch controlControlSize() {
        case 1: return CGSize(width: 32, height: 18)
        case 2: return CGSize(width: 26, height: 15)
        case 3: return CGSize(width: 44, height: 26)
        default: return CGSize(width: 38, height: 22)
        }
    }

    @ObjCMethod("sizeToFit")
    override func sizeToFit() {
        Send.void(objcObject, "setFrameSize:", size: intrinsicContentSize())
    }

    @ObjCMethod("drawRect:")
    override func draw(_ rect: CGRect) {
        guard let context = NSGraphicsContext.currentCG else { return }
        let size = intrinsicContentSize()
        let width = min(bounds.width, size.width)
        let height = min(width, bounds.height, size.height)
        guard height > 4 else { return }
        let track = CGRect(x: bounds.midX - width / 2, y: bounds.midY - height / 2, width: width, height: height)
        let on = switchState() != 0
        let color = on ? NSColor.controlAccentColor() : NSColor(white: 0.58, alpha: 1)
        CG.fill(CG.roundedRect(track, radius: height / 2), enabled ? color : color.withAlphaComponent(0.4), in: context)
        let knob = CGRect(x: on ? track.maxX - height + 2 : track.minX + 2, y: track.minY + 2, width: height - 4, height: height - 4)
        CG.fill(CG.roundedRect(knob, radius: knob.height / 2), NSColor(white: 1, alpha: enabled ? 1 : 0.7), in: context)
    }
}

/// Configuration shared by rule editors and predicate editors. The row
/// controls themselves are not yet drawn.
@ObjCClass("NSRuleEditor")
open class NSRuleEditor: NSControl {
    private let delegateReference = WeakObject()
    private var allowsEmpty = false
    private var editable = true
    private var nesting: UInt = 0
    private var height: CGFloat = 25

    public required init() { super.init() }
    @ObjCMethod("initWithFrame:")
    public required init(frame: CGRect) { super.init(frame: frame) }
    @ObjCMethod("initWithCoder:")
    public required init(coder: NSObject?) { super.init(coder: coder) }

    @ObjCMethod("delegate") func delegate() -> NSObject? { delegateReference.object.map(NSObject.init) }
    @ObjCMethod("setDelegate:") func setDelegate(_ value: NSObject?) { delegateReference.object = value?.objcObject }

    /// NSPredicateEditor accepts a complete filter through NSControl's
    /// object value. Empty editors and plain rule arrays have no filter.
    @ObjCMethod("predicate")
    func predicate() -> NSObject? {
        guard let value = objectValue(),
              ObjCRuntime.isKind(value.objcObject, of: ObjCRuntime.classObject("NSPredicate")) else { return nil }
        return value
    }

    // Row numbers follow display order, with a compound predicate before
    // its children. Read from the control each time so replacement and
    // clearing cannot leave stale row indexes.
    private struct RuleRow {
        let value: NSObject
        let predicate: NSObject?
        let parent: Int
        let compound: Bool
    }

    private func ruleRows() -> [RuleRow] {
        var rows: [RuleRow] = []
        var ancestors = Set<UnsafeMutableRawPointer>()
        func append(_ value: NSObject, parent: Int) {
            guard ancestors.insert(value.objcObject).inserted else { return }
            defer { ancestors.remove(value.objcObject) }
            let index = rows.count
            let compound = ObjCRuntime.isKind(value.objcObject, of: ObjCRuntime.classObject("NSCompoundPredicate"))
            let isPredicate = ObjCRuntime.isKind(value.objcObject, of: ObjCRuntime.classObject("NSPredicate"))
            let children: NSObject?
            if compound {
                children = Send.object(value.objcObject, "subpredicates").map(NSObject.init)
            } else {
                children = value.as(NSDictionary.self)?.object(forKey: "subrows")
            }
            rows.append(RuleRow(value: value, predicate: isPredicate ? value : nil, parent: parent, compound: compound || children != nil))
            for child in children?.as(NSArray.self)?.elements ?? [] { append(child, parent: index) }
        }
        if let filter = predicate() {
            append(filter, parent: -1)
        } else if let values = objectValue()?.as(NSArray.self) {
            for value in values.elements { append(value, parent: -1) }
        }
        return rows
    }

    @ObjCMethod("numberOfRows") func numberOfRows() -> Int { ruleRows().count }
    @ObjCMethod("predicateForRow:")
    func predicateForRow(_ index: Int) -> NSObject? {
        let rows = ruleRows()
        return rows.indices.contains(index) ? rows[index].predicate : nil
    }
    @ObjCMethod("parentRowForRow:")
    func parentRowForRow(_ index: Int) -> Int {
        let rows = ruleRows()
        return rows.indices.contains(index) ? rows[index].parent : -1
    }
    @ObjCMethod("rowTypeForRow:")
    func rowTypeForRow(_ index: Int) -> UInt {
        let rows = ruleRows()
        return rows.indices.contains(index) && rows[index].compound ? 1 : 0
    }
    @ObjCMethod("subrowIndexesForRow:")
    func subrowIndexesForRow(_ index: Int) -> NSObject {
        let rows = ruleRows()
        return IndexSets.make(rows.indices.filter { rows[$0].parent == index })
    }

    @ObjCMethod("removeRowAtIndex:")
    func removeRow(at index: Int) {
        removeRows(at: IndexSets.make([index]), includeSubrows: true)
    }

    @ObjCMethod("removeRowsAtIndexes:includeSubrows:")
    func removeRows(at indexes: NSObject?, includeSubrows: Bool) {
        let removed = Set(IndexSets.indexes(indexes))
        guard !removed.isEmpty else { return }
        let rows = ruleRows()
        guard removed.contains(where: rows.indices.contains) else { return }

        // Resolve all indexes against the original display order, then
        // rebuild the groups whose children changed.
        let children = Dictionary(grouping: rows.indices, by: { rows[$0].parent })
        func keep(_ index: Int) -> [NSObject] {
            if removed.contains(index) && includeSubrows { return [] }
            let row = rows[index]
            let original = children[index] ?? []
            let kept = original.flatMap(keep)
            if removed.contains(index) { return kept }
            if kept.elementsEqual(original, by: { $0.objcObject == rows[$1].value.objcObject }) { return [row.value] }
            if let filter = row.predicate {
                let type = Send.integer(filter.objcObject, "compoundPredicateType")
                if type == 0 && kept.isEmpty { return [] }
                return [makeCompound(type: type, children: kept)]
            }
            guard let raw = Send.object(row.value.objcObject, "mutableCopy") else { return [row.value] }
            let copy = NSObject(objcObject: raw, ownership: .adopt)
            copy.as(NSMutableDictionary.self)?.set(NSMutableArray.of(kept), forKey: "subrows")
            return [copy]
        }

        let roots = (children[-1] ?? []).flatMap(keep)
        guard allowsEmpty || !roots.isEmpty else { return }
        if predicate() != nil {
            setObjectValue(roots.count > 1 ? makeCompound(type: 1, children: roots) : roots.first)
        } else {
            setObjectValue(NSMutableArray.of(roots))
        }
    }

    private func makeCompound(type: Int, children: [NSObject]) -> NSObject {
        let cls = ObjCRuntime.classObject("NSCompoundPredicate")
        let selector = type == 0 ? "notPredicateWithSubpredicate:" :
            type == 2 ? "orPredicateWithSubpredicates:" : "andPredicateWithSubpredicates:"
        let argument = type == 0 ? children[0] : NSMutableArray.of(children)
        return NSObject(Send.object(cls, selector, argument.objcObject)!)
    }

    @ObjCMethod("canRemoveAllRows") func canRemoveAllRows() -> Bool { allowsEmpty }
    @ObjCMethod("setCanRemoveAllRows:") func setCanRemoveAllRows(_ value: Bool) { allowsEmpty = value }
    @ObjCMethod("isEditable") func isEditable() -> Bool { editable }
    @ObjCMethod("setEditable:") func setEditable(_ value: Bool) { editable = value }
    @ObjCMethod("nestingMode") func nestingMode() -> UInt { nesting }
    @ObjCMethod("setNestingMode:") func setNestingMode(_ value: UInt) { nesting = value }
    @ObjCMethod("rowHeight") func rowHeight() -> CGFloat { height }
    @ObjCMethod("setRowHeight:") func setRowHeight(_ value: CGFloat) { height = value }
}

/// Keep the array snapshot even if the caller later reuses its mutable array.
private func copyPredicateArray(_ array: NSObject?) -> NSObject? {
    Send.object(array?.objcObject, "copy").map { NSObject(objcObject: $0, ownership: .adopt) }
}

@ObjCClass("NSPredicateEditor")
open class NSPredicateEditor: NSRuleEditor {
    private var templates: NSObject?

    public required init() { super.init() }
    @ObjCMethod("initWithFrame:")
    public required init(frame: CGRect) { super.init(frame: frame) }
    @ObjCMethod("initWithCoder:")
    public required init(coder: NSObject?) { super.init(coder: coder) }

    @ObjCMethod("_forceUseDelegate") func forceUseDelegate() -> Bool { false }
    @ObjCMethod("rowTemplates") func rowTemplates() -> NSObject { templates ?? NSMutableArray.empty() }
    @ObjCMethod("setRowTemplates:")
    func setRowTemplates(_ value: NSObject?) { templates = copyPredicateArray(value) }
}

/// The immutable configuration of a compound or comparison row. Building
/// the controls for a predicate is separate from storing its template.
@ObjCClass("NSPredicateEditorRowTemplate")
open class NSPredicateEditorRowTemplate: NSObject {
    private var compounds: NSObject?
    private var left: NSObject?
    private var right: NSObject?
    private var attributeType: UInt = 0
    private var comparisonModifier: UInt = 0
    private var comparisonOperators: NSObject?
    private var comparisonOptions: UInt = 0

    public required override init() { super.init() }

    @ObjCMethod("initWithCompoundTypes:")
    public required init(compoundTypes: NSObject?) {
        super.init()
        compounds = copyPredicateArray(compoundTypes)
    }

    @ObjCMethod("initWithLeftExpressions:rightExpressions:modifier:operators:options:")
    public required init(leftExpressions: NSObject?, rightExpressions: NSObject?, modifier: UInt, operators: NSObject?, options: UInt) {
        super.init()
        right = copyPredicateArray(rightExpressions)
        configure(leftExpressions, modifier, operators, options)
    }

    @ObjCMethod("initWithLeftExpressions:rightExpressionAttributeType:modifier:operators:options:")
    public required init(leftExpressions: NSObject?, rightExpressionAttributeType: UInt, modifier: UInt, operators: NSObject?, options: UInt) {
        super.init()
        attributeType = rightExpressionAttributeType
        configure(leftExpressions, modifier, operators, options)
    }

    private func configure(_ expressions: NSObject?, _ modifier: UInt, _ operators: NSObject?, _ options: UInt) {
        left = copyPredicateArray(expressions)
        comparisonModifier = modifier
        comparisonOperators = copyPredicateArray(operators)
        comparisonOptions = options
    }

    @ObjCMethod("compoundTypes") func compoundTypes() -> NSObject? { compounds }
    @ObjCMethod("leftExpressions") func leftExpressions() -> NSObject? { left }
    @ObjCMethod("rightExpressions") func rightExpressions() -> NSObject? { right }
    @ObjCMethod("rightExpressionAttributeType") func rightExpressionAttributeType() -> UInt { attributeType }
    @ObjCMethod("modifier") func modifier() -> UInt { comparisonModifier }
    @ObjCMethod("operators") func operators() -> NSObject? { comparisonOperators }
    @ObjCMethod("options") func options() -> UInt { comparisonOptions }
    // A client can customize a template's controls before installing it.
    // Keep their identities stable, but give each template copy its own views.
    private var controls: NSObject?

    private func choices(_ values: NSObject?, labels: [Int: String] = [:]) -> NSPopUpButton {
        let menu = NSPopUpButton(frame: CGRect(x: 0, y: 0, width: 120, height: 25), pullsDown: false)
        for value in values?.as(NSArray.self)?.elements ?? [] {
            let title = value.describedByObject() ?? ""
            menu.addItem(withTitle: Int(title).flatMap { labels[$0] } ?? title)
            menu.lastItem()?.setRepresentedObject(value)
        }
        return menu
    }

    @ObjCMethod("templateViews")
    func templateViews() -> NSObject {
        if let controls { return controls }
        var views: [NSObject] = []
        if let compounds {
            views.append(choices(compounds, labels: [0: "None", 1: "All", 2: "Any"]))
        } else if let left {
            views.append(choices(left))
            views.append(choices(comparisonOperators, labels: [
                0: "<", 1: "≤", 2: ">", 3: "≥", 4: "is", 5: "is not", 6: "matches",
                7: "like", 8: "begins with", 9: "ends with", 10: "in", 99: "contains", 100: "between"
            ]))
            if let right {
                views.append(choices(right))
            } else {
                views.append(NSTextField(frame: CGRect(x: 0, y: 0, width: 120, height: 22)))
            }
        }
        let result = NSMutableArray.of(views)
        let snapshot = copyPredicateArray(result) ?? result
        controls = snapshot
        return snapshot
    }

    @ObjCMethod("copyWithZone:")
    func copy(zone: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer {
        let copy = NSPredicateEditorRowTemplate()
        copy.compounds = compounds
        copy.left = left
        copy.right = right
        copy.attributeType = attributeType
        copy.comparisonModifier = comparisonModifier
        copy.comparisonOperators = comparisonOperators
        copy.comparisonOptions = comparisonOptions
        return ObjCRuntime.retain(copy.objcObject)!
    }
}

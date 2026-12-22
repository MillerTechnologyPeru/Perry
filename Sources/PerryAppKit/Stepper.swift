import AppKitPrivate
import CPerryGeometry
import PerryObjCInterop

/// NSStepper: a value between a minimum and a maximum, which a click on
/// its upper half raises by its increment and on its lower half lowers,
/// wrapping around at the ends when it wraps. It keeps the value itself;
/// a stepper from a nib starts at its cell's value.
@ObjCClass("NSStepper")
open class NSStepper: NSControl {
    var value: Double = 0
    /// The range, the step and whether it wraps (AppKitPrivate's model).
    var scale = StepperScale()
    var minValue: Double { get { scale.minValue } set { scale.minValue = newValue } }
    var maxValue: Double { get { scale.maxValue } set { scale.maxValue = newValue } }
    var increment: Double { get { scale.increment } set { scale.increment = newValue } }
    var valueWraps: Bool { get { scale.wraps } set { scale.wraps = newValue } }
    var autorepeat = true

    public required init() { super.init() }

    @ObjCMethod("initWithFrame:")
    public required init(frame: CGRect) { super.init(frame: frame) }

    @ObjCMethod("initWithCoder:")
    public required init(coder: NSObject?) {
        super.init(coder: coder)
        if let cell = cellObject { value = Send.double(cell.objcObject, "doubleValue") }
    }

    /// The stepper keeps its value without a cell.
    @ObjCClassMethod("cellClass") static func stepperCellClass(_ control: ObjCClass) -> ObjCClass? { nil }

    @ObjCMethod("isFlipped") override func isFlipped() -> Bool { true }
    @ObjCMethod("acceptsFirstMouse:") override func acceptsFirstMouse(_ event: NSObject?) -> Bool { true }

    @ObjCMethod("intrinsicContentSize")
    override func intrinsicContentSize() -> CGSize { CGSize(width: 15, height: 22) }

    // MARK: Values

    private func set(_ new: Double) {
        value = scale.clamped(new)
        setNeedsDisplay(true)
    }

    @ObjCMethod("minValue") func stepperMinValue() -> Double { minValue }
    @ObjCMethod("setMinValue:") func setMinValue(_ new: Double) { minValue = new; set(value) }
    @ObjCMethod("maxValue") func stepperMaxValue() -> Double { maxValue }
    @ObjCMethod("setMaxValue:") func setMaxValue(_ new: Double) { maxValue = new; set(value) }
    @ObjCMethod("increment") func stepperIncrement() -> Double { increment }
    @ObjCMethod("setIncrement:") func setIncrement(_ new: Double) { increment = new }
    @ObjCMethod("valueWraps") func stepperValueWraps() -> Bool { valueWraps }
    @ObjCMethod("setValueWraps:") func setValueWraps(_ new: Bool) { valueWraps = new }
    @ObjCMethod("autorepeat") func stepperAutorepeat() -> Bool { autorepeat }
    @ObjCMethod("setAutorepeat:") func setAutorepeat(_ new: Bool) { autorepeat = new }

    @ObjCMethod("objectValue") override func objectValue() -> NSObject? { NSNumber.make(double: value) }
    @ObjCMethod("setObjectValue:")
    override func setObjectValue(_ new: NSObject?) { set(new.map { Send.double($0.objcObject, "doubleValue") } ?? 0) }
    @ObjCMethod("doubleValue") override func controlDoubleValue() -> Double { value }
    @ObjCMethod("setDoubleValue:") override func setDoubleValue(_ new: Double) { set(new) }
    @ObjCMethod("integerValue") override func integerValue() -> Int { Int(value) }
    @ObjCMethod("setIntegerValue:") override func setIntegerValue(_ new: Int) { set(Double(new)) }
    @ObjCMethod("stringValue") override func controlStringValue() -> String { value == value.rounded() ? String(Int(value)) : String(value) }
    @ObjCMethod("setStringValue:")
    override func setStringValueObject(_ new: NSObject?) { set(new.map { Send.double($0.objcObject, "doubleValue") } ?? 0) }

    /// One step up or down, wrapping past an end when the stepper wraps.
    func step(_ direction: Double) {
        let new = scale.stepped(value, direction: Int(direction))
        guard new != value else { return }
        set(new)
        _ = sendAction(action, to: target.map(NSObject.init))
    }

    // MARK: Events

    @ObjCMethod("mouseDown:")
    override func mouseDown(_ event: NSObject?) {
        guard enabled, let event = event?.as(NSEvent.self) else { return super.mouseDown(event) }
        let point = convert(event.locationInWindow, from: nil)
        step(point.y < bounds.midY ? 1 : -1)
    }

    @ObjCMethod("keyDown:")
    override func keyDown(_ event: NSObject?) {
        guard let event = event?.as(NSEvent.self), let key = event.characters.unicodeScalars.first else { return super.keyDown(event) }
        switch key.value {
        case 0xF700: step(1)
        case 0xF701: step(-1)
        default: super.keyDown(event)
        }
    }

    // MARK: Drawing

    @ObjCMethod("drawRect:")
    override func draw(_ rect: CGRect) {
        guard let context = NSGraphicsContext.currentCG else { return }
        let width = min(bounds.width, 15), height = min(bounds.height, 22)
        let box = CGRect(x: bounds.midX - width / 2, y: bounds.midY - height / 2, width: width, height: height).insetBy(dx: 0.5, dy: 0.5)
        CG.fill(CG.roundedRect(box, radius: 4), NSColor(white: 1, alpha: 1), in: context)
        CG.stroke(CG.roundedRect(box, radius: 4), NSColor(white: 0, alpha: 0.25), in: context)
        Arrows.draw(in: box, color: NSColor(white: 0, alpha: enabled ? 0.75 : 0.3), context: context, double: true)
    }
}

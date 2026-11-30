import CPerryGeometry
import PerryObjCInterop

// UIStepper, drawn as iOS draws it: a 94 × 32 rounded rectangle split into
// a minus and a plus segment. A touch that lifts inside a segment steps the
// value by stepValue, within the minimum and maximum (or round them, when it
// wraps), and sends value changed. Autorepeat while held is not timed here:
// each touch steps once. Images set for states are kept and returned, and
// the default glyphs are drawn.

final class StepperState: ObjectState {
    var value: Double = 0
    var minimum: Double = 0
    var maximum: Double = 100
    var step: Double = 1
    var wraps = false
    var autorepeat = true
    var continuous = true
    /// Images by kind ("background", "increment", "decrement", "divider")
    /// and control state.
    var images: [String: NSObject] = [:]
}

@ObjCClass("UIStepper")
open class UIStepper: UIControl {
    static let stepperStates = StateTable<StepperState>()
    var stepper: StepperState { UIStepper.stepperStates[objcObject] }

    static let size = CGSize(width: 94, height: 32)

    @ObjCMethod("dealloc")
    override func dealloc() {
        UIStepper.stepperStates.remove(objcObject)
        super.dealloc()
    }

    /// The stepper's own size, whatever the frame's.
    @ObjCMethod("initWithFrame:")
    override func initialize(frame: CGRect) -> Self {
        _ = super.initialize(frame: CGRect(origin: frame.origin, size: UIStepper.size))
        state.contentHuggingPriority = (750, 750)
        return self
    }

    @ObjCMethod("initWithCoder:")
    override func initialize(coder: NSObject) -> Self {
        _ = super.initialize(coder: coder)
        let decoded = Coder(coder: coder)
        let stepper = stepper
        func double(_ key: String, _ fallback: Double) -> Double { decoded.has(key) ? decoded.double(key) : fallback }
        func bool(_ key: String, _ fallback: Bool) -> Bool { decoded.has(key) ? decoded.bool(key) : fallback }
        stepper.minimum = double("UIMinimumValue", 0)
        stepper.maximum = double("UIMaximumValue", 100)
        stepper.step = double("UIStepValue", 1)
        stepper.value = double("UIValue", stepper.minimum)
        stepper.wraps = bool("UIWraps", false)
        stepper.autorepeat = bool("UIAutorepeat", true)
        stepper.continuous = bool("UIContinuous", true)
        return self
    }

    @ObjCMethod("value") func value() -> Double { stepper.value }
    @ObjCMethod("setValue:")
    func setValue(_ value: Double) {
        stepper.value = min(max(value, stepper.minimum), stepper.maximum)
        setNeedsDisplay()
    }

    @ObjCMethod("minimumValue") func minimumValue() -> Double { stepper.minimum }
    @ObjCMethod("setMinimumValue:")
    func setMinimumValue(_ value: Double) {
        stepper.minimum = value
        if stepper.maximum < value { stepper.maximum = value }
        setValue(stepper.value)
    }

    @ObjCMethod("maximumValue") func maximumValue() -> Double { stepper.maximum }
    @ObjCMethod("setMaximumValue:")
    func setMaximumValue(_ value: Double) {
        stepper.maximum = value
        if stepper.minimum > value { stepper.minimum = value }
        setValue(stepper.value)
    }

    @ObjCMethod("stepValue") func stepValue() -> Double { stepper.step }
    /// Steps must be positive, as Darwin requires.
    @ObjCMethod("setStepValue:") func setStepValue(_ value: Double) { if value > 0 { stepper.step = value } }
    @ObjCMethod("wraps") func wraps() -> Bool { stepper.wraps }
    @ObjCMethod("setWraps:") func setWraps(_ wraps: Bool) { stepper.wraps = wraps }
    @ObjCMethod("autorepeat") func autorepeat() -> Bool { stepper.autorepeat }
    @ObjCMethod("setAutorepeat:") func setAutorepeat(_ autorepeat: Bool) { stepper.autorepeat = autorepeat }
    @ObjCMethod("isContinuous") func isContinuous() -> Bool { stepper.continuous }
    @ObjCMethod("setContinuous:") func setContinuous(_ continuous: Bool) { stepper.continuous = continuous }

    // MARK: Images

    private func image(_ kind: String, _ controlState: UInt) -> NSObject? { stepper.images["\(kind) \(controlState)"] }
    private func setImage(_ image: NSObject?, _ kind: String, _ controlState: UInt) {
        stepper.images["\(kind) \(controlState)"] = image
        setNeedsDisplay()
    }

    @ObjCMethod("setBackgroundImage:forState:")
    func setBackgroundImage(_ image: NSObject?, for controlState: UInt) { setImage(image, "background", controlState) }
    @ObjCMethod("backgroundImageForState:")
    func backgroundImage(for controlState: UInt) -> NSObject? { image("background", controlState) }
    @ObjCMethod("setIncrementImage:forState:")
    func setIncrementImage(_ image: NSObject?, for controlState: UInt) { setImage(image, "increment", controlState) }
    @ObjCMethod("incrementImageForState:")
    func incrementImage(for controlState: UInt) -> NSObject? { image("increment", controlState) }
    @ObjCMethod("setDecrementImage:forState:")
    func setDecrementImage(_ image: NSObject?, for controlState: UInt) { setImage(image, "decrement", controlState) }
    @ObjCMethod("decrementImageForState:")
    func decrementImage(for controlState: UInt) -> NSObject? { image("decrement", controlState) }

    @ObjCMethod("setDividerImage:forLeftSegmentState:rightSegmentState:")
    func setDividerImage(_ image: NSObject?, left: UInt, right: UInt) { setImage(image, "divider", left << 16 | right) }
    @ObjCMethod("dividerImageForLeftSegmentState:rightSegmentState:")
    func dividerImage(left: UInt, right: UInt) -> NSObject? { image("divider", left << 16 | right) }

    @ObjCMethod("intrinsicContentSize") func intrinsicContentSize() -> CGSize { UIStepper.size }
    @ObjCMethod("sizeThatFits:") override func sizeThatFits(_ size: CGSize) -> CGSize { UIStepper.size }

    // MARK: Stepping

    /// Steps once by `direction` (-1 or 1): clamped, or round to the other
    /// end when it wraps. Whether the value changed.
    func step(_ direction: Double) -> Bool {
        let stepper = stepper
        var next = stepper.value + direction * stepper.step
        if next > stepper.maximum { next = stepper.wraps ? stepper.minimum : stepper.maximum }
        if next < stepper.minimum { next = stepper.wraps ? stepper.maximum : stepper.minimum }
        guard next != stepper.value else { return false }
        stepper.value = next
        setNeedsDisplay()
        return true
    }

    /// Whether a segment can step: the minus one above the minimum, the plus
    /// one below the maximum, or either when the stepper wraps.
    func canStep(_ direction: Double) -> Bool {
        let stepper = stepper
        return stepper.wraps || (direction < 0 ? stepper.value > stepper.minimum : stepper.value < stepper.maximum)
    }

    // MARK: Touches

    @ObjCMethod("touchesBegan:withEvent:")
    override func touchesBegan(_ touches: NSObject, with event: NSObject?) {
        guard control.enabled else { return }
        control.tracking = true
    }

    @ObjCMethod("touchesMoved:withEvent:")
    override func touchesMoved(_ touches: NSObject, with event: NSObject?) {}

    /// Steps by the segment a touch lifts inside.
    @ObjCMethod("touchesEnded:withEvent:")
    override func touchesEnded(_ touches: NSObject, with event: NSObject?) {
        guard control.tracking else { return }
        control.tracking = false
        guard let touch = touches.as(NSSet.self)?.anyObject()?.as(UITouch.self) else { return }
        let location = touch.location(in: self), bounds = state.bounds
        guard bounds.insetBy(-16).contains(location) else { return }
        if step(location.x < bounds.midX ? -1 : 1) { sendActions(for: 1 << 12) }
    }

    @ObjCMethod("touchesCancelled:withEvent:")
    override func touchesCancelled(_ touches: NSObject, with event: NSObject?) { control.tracking = false }

    // MARK: Drawing

    @ObjCMethod("drawRect:")
    override func draw(_ rect: CGRect) {
        guard let context = Graphics.current else { return }
        let bounds = state.bounds
        let frame = CGRect(x: bounds.minX, y: bounds.midY - UIStepper.size.height / 2,
                           width: UIStepper.size.width, height: UIStepper.size.height)
        fill(roundedRectPath(frame, radius: 8, corners: 0xf), with: UIColor.rgb(118.0 / 255, 118.0 / 255, 128.0 / 255, 0.12), in: context)
        // The divider, then a minus and a plus, each dimmed when it can't step.
        let divider = CGRect(x: frame.midX - 0.5, y: frame.minY + 8, width: 1, height: frame.height - 16)
        fill(roundedRectPath(divider, radius: 0, corners: 0), with: UIColor.gray(0, 0.2), in: context)
        let enabled = control.enabled
        for (direction, center) in [(-1.0, CGPoint(x: frame.minX + frame.width / 4, y: frame.midY)),
                                    (1.0, CGPoint(x: frame.maxX - frame.width / 4, y: frame.midY))] {
            let color = enabled && canStep(direction) ? UIColor.gray(0, 1) : UIColor.gray(0, 0.25)
            let horizontal = CGRect(x: center.x - 7, y: center.y - 1, width: 14, height: 2)
            fill(roundedRectPath(horizontal, radius: 1, corners: 0xf), with: color, in: context)
            if direction > 0 {
                let vertical = CGRect(x: center.x - 1, y: center.y - 7, width: 2, height: 14)
                fill(roundedRectPath(vertical, radius: 1, corners: 0xf), with: color, in: context)
            }
        }
    }

    private func fill(_ path: Owned?, with color: UIColor, in context: CGRef) {
        guard let path else { return }
        withExtendedLifetime(color) {
            CG.setFillColorWithColor(context, color.state.makeCGColor())
            CG.addPath(context, path.object)
            CG.fillPath(context)
        }
    }
}

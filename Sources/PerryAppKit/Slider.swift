import AppKitPrivate
import CPerryGeometry
import Glibc
import PerryObjCInterop

/// NSSliderCell: a value between a minimum and a maximum, drawn as a knob
/// on a track, across or (when taller than wide, or set so) up and down,
/// with tick marks when it has them.
@ObjCClass("NSSliderCell")
open class NSSliderCell: NSActionCell {
    var minValue: Double = 0
    var maxValue: Double = 1
    var altIncrementValue: Double = 0
    var numberOfTickMarks = 0
    /// NSTickMarkPosition: below (or right) 0, above (or left) 1.
    var tickMarkPosition: UInt = 0
    var allowsTickMarkValuesOnly = false
    /// Unset (-1) follows the frame: vertical when taller than wide.
    var verticalSetting = -1

    @ObjCMethod("init")
    public required init() {
        super.init()
        objectValue = NSNumber.make(double: 0)
        continuous = true
    }

    @ObjCMethod("initTextCell:")
    public required init(textCell text: String?) {
        super.init(textCell: text)
        objectValue = NSNumber.make(double: 0)
        continuous = true
    }

    @ObjCMethod("initImageCell:")
    public required init(imageCell image: NSImage?) { super.init(imageCell: image) }

    /// A nib's slider: its range, value, tick marks and orientation.
    @ObjCMethod("initWithCoder:")
    public required init(coder: NSObject?) {
        super.init(coder: coder)
        guard let coder else { return }
        let decoded = Coder(coder: coder)
        if decoded.has("NSMinValue") { minValue = decoded.double("NSMinValue") }
        if decoded.has("NSMaxValue") { maxValue = decoded.double("NSMaxValue") }
        altIncrementValue = decoded.double("NSAltIncValue")
        numberOfTickMarks = decoded.integer("NSNumberOfTickMarks")
        tickMarkPosition = UInt(decoded.integer("NSTickMarkPosition"))
        allowsTickMarkValuesOnly = decoded.bool("NSAllowsTickMarkValuesOnly")
        if decoded.has("NSVertical") { verticalSetting = decoded.bool("NSVertical") ? 1 : 0 }
        // The nib's contents are the title of an old slider, not its value.
        objectValue = NSNumber.make(double: clamped(decoded.has("NSValue") ? decoded.double("NSValue") : minValue))
        type = 0
    }

    @ObjCMethod("encodeWithCoder:")
    override func encode(with coder: NSObject?) {
        super.encode(with: coder)
        guard let coder else { return }
        let encoder = Encoder(coder: coder)
        encoder.double(minValue, "NSMinValue")
        encoder.double(maxValue, "NSMaxValue")
        encoder.double(value, "NSValue")
        encoder.double(altIncrementValue, "NSAltIncValue")
        encoder.integer(numberOfTickMarks, "NSNumberOfTickMarks")
        encoder.integer(Int(tickMarkPosition), "NSTickMarkPosition")
        encoder.bool(allowsTickMarkValuesOnly, "NSAllowsTickMarkValuesOnly")
        if verticalSetting >= 0 { encoder.bool(verticalSetting == 1, "NSVertical") }
    }

    var value: Double { doubleValue() }

    /// The range and tick marks as AppKitPrivate's model of a slider's values.
    var scale: SliderScale {
        SliderScale(minValue: minValue, maxValue: maxValue, tickCount: numberOfTickMarks, snapsToTicks: allowsTickMarkValuesOnly)
    }

    func clamped(_ value: Double) -> Double { scale.clamped(value) }

    /// The value as a number in the range, whatever it was set as.
    @ObjCMethod("setObjectValue:")
    override func setObjectValue(_ value: NSObject?) {
        let number = value.map { Send.double($0.objcObject, "doubleValue") } ?? minValue
        objectValue = NSNumber.make(double: clamped(number))
        changed()
    }

    @ObjCMethod("setStringValue:")
    override func setStringValue(_ value: String?) {
        setObjectValue(NSNumber.make(double: Double((value ?? "").trimmingCharacters(in: .whitespaces)) ?? minValue))
    }

    @ObjCMethod("minValue") func cellMinValue() -> Double { minValue }
    @ObjCMethod("setMinValue:") func setMinValue(_ value: Double) { minValue = value; setObjectValue(NSNumber.make(double: self.value)) }
    @ObjCMethod("maxValue") func cellMaxValue() -> Double { maxValue }
    @ObjCMethod("setMaxValue:") func setMaxValue(_ value: Double) { maxValue = value; setObjectValue(NSNumber.make(double: self.value)) }
    @ObjCMethod("altIncrementValue") func cellAltIncrementValue() -> Double { altIncrementValue }
    @ObjCMethod("setAltIncrementValue:") func setAltIncrementValue(_ value: Double) { altIncrementValue = value }
    @ObjCMethod("numberOfTickMarks") func cellNumberOfTickMarks() -> Int { numberOfTickMarks }
    @ObjCMethod("setNumberOfTickMarks:") func setNumberOfTickMarks(_ count: Int) { numberOfTickMarks = max(0, count); changed() }
    @ObjCMethod("tickMarkPosition") func cellTickMarkPosition() -> UInt { tickMarkPosition }
    @ObjCMethod("setTickMarkPosition:") func setTickMarkPosition(_ position: UInt) { tickMarkPosition = position; changed() }
    @ObjCMethod("allowsTickMarkValuesOnly") func cellAllowsTickMarkValuesOnly() -> Bool { allowsTickMarkValuesOnly }
    @ObjCMethod("setAllowsTickMarkValuesOnly:") func setAllowsTickMarkValuesOnly(_ value: Bool) { allowsTickMarkValuesOnly = value }
    /// -1 unknown (it follows the frame), 0 across, 1 up and down.
    @ObjCMethod("isVertical") func isVertical() -> Int { verticalSetting }
    @ObjCMethod("setVertical:") func setVertical(_ value: Bool) { verticalSetting = value ? 1 : 0; changed() }
    /// NSSliderType: linear 0, circular 1; only linear is drawn.
    @ObjCMethod("sliderType") func sliderType() -> UInt { 0 }
    @ObjCMethod("setSliderType:") func setSliderType(_ type: UInt) {}
    @ObjCMethod("knobThickness") func knobThickness() -> Double { Double(knobDiameter) }
    @ObjCMethod("setKnobThickness:") func setKnobThickness(_ value: Double) {}
    @ObjCMethod("trackRect") func trackRect() -> CGRect { lastFrame }

    @ObjCMethod("tickMarkValueAtIndex:")
    func tickMarkValue(at index: Int) -> Double { scale.tickValue(at: index) }

    @ObjCMethod("closestTickMarkValueToValue:")
    func closestTickMarkValue(to value: Double) -> Double { scale.closestTickValue(to: value) }

    @ObjCMethod("indexOfTickMarkAtPoint:")
    func indexOfTickMark(at point: CGPoint) -> Int {
        guard numberOfTickMarks > 0 else { return Int.max }
        let tick = closestTickMarkValue(to: value(at: point, in: lastFrame))
        return (0..<numberOfTickMarks).first { tickMarkValue(at: $0) == tick } ?? Int.max
    }

    @ObjCMethod("rectOfTickMarkAtIndex:")
    func rectOfTickMark(at index: Int) -> CGRect {
        let center = knobCenter(for: tickMarkValue(at: index), in: lastFrame)
        return vertical(lastFrame) ? CGRect(x: lastFrame.minX, y: center.y, width: lastFrame.width, height: 1)
            : CGRect(x: center.x, y: lastFrame.minY, width: 1, height: lastFrame.height)
    }

    // The same track drawn below, reflected about the frame's midline
    // when the caller wants unflipped coordinates.
    @ObjCMethod("barRectFlipped:")
    func barRect(flipped: Bool) -> CGRect {
        let frame = lastFrame
        let (start, length) = span(in: frame)
        let cross = crossCenter(in: frame)
        let thickness: CGFloat = 4
        if vertical(frame) {
            return CGRect(x: cross - thickness / 2, y: min(start, start + length), width: thickness, height: abs(length))
        }
        let y = flipped ? cross : 2 * frame.midY - cross
        return CGRect(x: start, y: y - thickness / 2, width: length, height: thickness)
    }

    @ObjCMethod("knobRectFlipped:")
    func knobRect(flipped: Bool) -> CGRect {
        let center = knobCenter(for: value, in: lastFrame)
        return CGRect(x: center.x - knobDiameter / 2, y: center.y - knobDiameter / 2, width: knobDiameter, height: knobDiameter)
    }

    @ObjCMethod("cellSize")
    override func cellSize() -> CGSize {
        let thickness = knobDiameter + (numberOfTickMarks > 0 ? 6 : 0) + 2
        return verticalSetting == 1 ? CGSize(width: thickness, height: 100) : CGSize(width: 100, height: thickness)
    }

    // MARK: Geometry

    /// The frame last drawn in, for the methods that answer for it.
    var lastFrame = CGRect.zero

    var knobDiameter: CGFloat { controlSize == 2 ? 9 : controlSize == 1 ? 12 : 15 }

    func vertical(_ frame: CGRect) -> Bool { verticalSetting == -1 ? frame.height > frame.width : verticalSetting == 1 }

    /// The line the knob's center moves along, from the minimum's end.
    private func span(in frame: CGRect) -> (start: CGFloat, length: CGFloat) {
        let inset = knobDiameter / 2 + 1
        if vertical(frame) { return (frame.maxY - inset, -max(frame.height - 2 * inset, 0)) }
        return (frame.minX + inset, max(frame.width - 2 * inset, 0))
    }

    /// Where the knob's center is across the track, clear of the tick marks.
    private func crossCenter(in frame: CGRect) -> CGFloat {
        let ticks: CGFloat = numberOfTickMarks > 0 ? 3 : 0
        // Tick marks below or right push the track up or left; above or
        // left, the other way. The view is flipped.
        let shift = tickMarkPosition == 0 ? -ticks : ticks
        return vertical(frame) ? frame.midX + shift : frame.midY + shift
    }

    func knobCenter(for value: Double, in frame: CGRect) -> CGPoint {
        let fraction = CGFloat(scale.fraction(of: value))
        let (start, length) = span(in: frame)
        let along = start + length * fraction
        return vertical(frame) ? CGPoint(x: crossCenter(in: frame), y: along) : CGPoint(x: along, y: crossCenter(in: frame))
    }

    /// The value whose knob is centered nearest a point.
    func value(at point: CGPoint, in frame: CGRect) -> Double {
        let (start, length) = span(in: frame)
        guard length != 0 else { return minValue }
        let fraction = max(0, min(1, ((vertical(frame) ? point.y : point.x) - start) / length))
        return scale.value(atFraction: Double(fraction))
    }

    // MARK: Drawing

    @ObjCMethod("drawWithFrame:inView:")
    override func draw(withFrame frame: CGRect, in view: NSView?) {
        drawInterior(withFrame: frame, in: view)
    }

    @ObjCMethod("drawInteriorWithFrame:inView:")
    override func drawInterior(withFrame frame: CGRect, in view: NSView?) {
        lastFrame = frame
        guard let context = NSGraphicsContext.currentCG else { return }
        let isVertical = vertical(frame), cross = crossCenter(in: frame)
        let track = barRect(flipped: true)
        let thickness = isVertical ? track.width : track.height
        CG.fill(CG.roundedRect(track, radius: thickness / 2), NSColor(white: 0, alpha: 0.15), in: context)
        let knob = knobCenter(for: value, in: frame)
        if enabled {
            let filled = isVertical
                ? CGRect(x: track.minX, y: knob.y, width: thickness, height: max(track.maxY - knob.y, 0))
                : CGRect(x: track.minX, y: track.minY, width: max(knob.x - track.minX, 0), height: thickness)
            CG.fill(CG.roundedRect(filled, radius: thickness / 2), NSColor.controlAccentColor(), in: context)
        }
        if numberOfTickMarks > 0 {
            let side: CGFloat = tickMarkPosition == 0 ? 1 : -1
            let from = knobDiameter / 2 + 1, to = from + 4
            for index in 0..<numberOfTickMarks {
                let center = knobCenter(for: tickMarkValue(at: index), in: frame)
                let points = isVertical
                    ? [CGPoint(x: cross + side * from, y: center.y), CGPoint(x: cross + side * to, y: center.y)]
                    : [CGPoint(x: center.x, y: cross + side * from), CGPoint(x: center.x, y: cross + side * to)]
                CG.stroke(Arrows.polyline(points), NSColor(white: 0, alpha: 0.4), width: 1, in: context)
            }
        }
        drawKnob()
    }

    @ObjCMethod("drawKnob")
    func drawKnob() {
        guard let context = NSGraphicsContext.currentCG else { return }
        let diameter = knobDiameter
        let knobRect = knobRect(flipped: false)
        // Filling and stroking each release the path they are given.
        CG.fill(CG.roundedRect(knobRect, radius: diameter / 2), highlighted ? NSColor(white: 0.9, alpha: 1) : NSColor(white: 1, alpha: 1), in: context)
        CG.stroke(CG.roundedRect(knobRect, radius: diameter / 2), NSColor(white: 0, alpha: enabled ? 0.35 : 0.2), width: 1, in: context)
    }
}

/// NSSlider: a control whose cell is a slider; dragging along it sets the
/// value, sending the action as it changes when continuous, and when the
/// mouse goes up.
@ObjCClass("NSSlider")
open class NSSlider: NSControl {
    var sliderCell: NSSliderCell? { cellObject?.as(NSSliderCell.self) }

    @ObjCClassMethod("cellClass") static func sliderCellClass() -> ObjCClass? { NSSliderCell.objCClass }

    @ObjCClassMethod("sliderWithTarget:action:")
    static func slider(target: NSObject?, action: ObjCSelector?) -> NSSlider {
        let slider = NSSlider(frame: CGRect(x: 0, y: 0, width: 100, height: 21))
        slider.target = target?.objcObject
        slider.action = action
        return slider
    }

    @ObjCClassMethod("sliderWithValue:minValue:maxValue:target:action:")
    static func slider(value: Double, minValue: Double, maxValue: Double, target: NSObject?, action: ObjCSelector?) -> NSSlider {
        let slider = slider(target: target, action: action)
        slider.sliderCell?.minValue = minValue
        slider.sliderCell?.maxValue = maxValue
        slider.setDoubleValue(value)
        return slider
    }

    @ObjCMethod("minValue") func sliderMinValue() -> Double { sliderCell?.minValue ?? 0 }
    @ObjCMethod("setMinValue:") func setMinValue(_ value: Double) { sliderCell?.setMinValue(value); setNeedsDisplay(true) }
    @ObjCMethod("maxValue") func sliderMaxValue() -> Double { sliderCell?.maxValue ?? 1 }
    @ObjCMethod("setMaxValue:") func setMaxValue(_ value: Double) { sliderCell?.setMaxValue(value); setNeedsDisplay(true) }
    @ObjCMethod("altIncrementValue") func sliderAltIncrementValue() -> Double { sliderCell?.altIncrementValue ?? 0 }
    @ObjCMethod("setAltIncrementValue:") func setAltIncrementValue(_ value: Double) { sliderCell?.altIncrementValue = value }
    @ObjCMethod("numberOfTickMarks") func sliderNumberOfTickMarks() -> Int { sliderCell?.numberOfTickMarks ?? 0 }
    @ObjCMethod("setNumberOfTickMarks:") func setNumberOfTickMarks(_ count: Int) { sliderCell?.setNumberOfTickMarks(count) }
    @ObjCMethod("tickMarkPosition") func sliderTickMarkPosition() -> UInt { sliderCell?.tickMarkPosition ?? 0 }
    @ObjCMethod("setTickMarkPosition:") func setTickMarkPosition(_ position: UInt) { sliderCell?.setTickMarkPosition(position) }
    @ObjCMethod("allowsTickMarkValuesOnly") func sliderAllowsTickMarkValuesOnly() -> Bool { sliderCell?.allowsTickMarkValuesOnly ?? false }
    @ObjCMethod("setAllowsTickMarkValuesOnly:") func setAllowsTickMarkValuesOnly(_ value: Bool) { sliderCell?.allowsTickMarkValuesOnly = value }
    @ObjCMethod("tickMarkValueAtIndex:") func tickMarkValue(at index: Int) -> Double { sliderCell?.tickMarkValue(at: index) ?? 0 }
    @ObjCMethod("closestTickMarkValueToValue:") func closestTickMarkValue(to value: Double) -> Double { sliderCell?.closestTickMarkValue(to: value) ?? value }
    @ObjCMethod("indexOfTickMarkAtPoint:") func indexOfTickMark(at point: CGPoint) -> Int { sliderCell?.indexOfTickMark(at: point) ?? Int.max }
    @ObjCMethod("rectOfTickMarkAtIndex:") func rectOfTickMark(at index: Int) -> CGRect { sliderCell?.rectOfTickMark(at: index) ?? .zero }
    @ObjCMethod("isVertical") func isVertical() -> Bool { sliderCell?.vertical(bounds) ?? (bounds.height > bounds.width) }
    @ObjCMethod("setVertical:") func setVertical(_ value: Bool) { sliderCell?.setVertical(value) }
    @ObjCMethod("knobThickness") func knobThickness() -> Double { sliderCell?.knobThickness() ?? 15 }
    @ObjCMethod("setKnobThickness:") func setKnobThickness(_ value: Double) {}
    @ObjCMethod("sliderType") func sliderType() -> UInt { 0 }
    @ObjCMethod("setSliderType:") func setSliderType(_ type: UInt) {}
    @ObjCMethod("trackFillColor") func trackFillColor() -> NSColor? { nil }
    @ObjCMethod("setTrackFillColor:") func setTrackFillColor(_ color: NSColor?) {}
    @ObjCMethod("title") func sliderTitle() -> String { "" }
    @ObjCMethod("setTitle:") func setTitle(_ title: String?) {}
    @ObjCMethod("acceptsFirstMouse:") override func acceptsFirstMouse(_ event: NSObject?) -> Bool { true }

    // MARK: Tracking

    /// Moves the knob under the mouse, and sends the action when the value
    /// changes and the slider is continuous.
    private func track(_ event: NSObject?) {
        guard let cell = sliderCell, let event = event?.as(NSEvent.self) else { return }
        let point = convert(event.locationInWindow, from: nil)
        let old = cell.value
        cell.setObjectValue(NSNumber.make(double: cell.value(at: point, in: bounds)))
        setNeedsDisplay(true)
        if cell.continuous, cell.value != old { _ = sendAction(action, to: target.map(NSObject.init)) }
    }

    @ObjCMethod("mouseDown:")
    override func mouseDown(_ event: NSObject?) {
        guard enabled, sliderCell != nil else { return super.mouseDown(event) }
        tracking = true
        sliderCell?.setHighlighted(true)
        track(event)
    }

    @ObjCMethod("mouseDragged:")
    override func mouseDragged(_ event: NSObject?) {
        guard tracking else { return super.mouseDragged(event) }
        track(event)
    }

    @ObjCMethod("mouseUp:")
    override func mouseUp(_ event: NSObject?) {
        guard tracking else { return super.mouseUp(event) }
        tracking = false
        sliderCell?.setHighlighted(false)
        setNeedsDisplay(true)
        if sliderCell?.continuous == false { _ = sendAction(action, to: target.map(NSObject.init)) }
    }

    /// The arrow keys move the knob one key step: by the alternate increment
    /// when there is one, else a twentieth of the range, or to the next tick
    /// mark when only tick mark values are allowed (AppKitPrivate's
    /// SliderScale.keyStep, which follows what macOS does).
    @ObjCMethod("keyDown:")
    override func keyDown(_ event: NSObject?) {
        guard let cell = sliderCell, let event = event?.as(NSEvent.self), let key = event.characters.unicodeScalars.first else {
            return super.keyDown(event)
        }
        let direction: Int
        switch key.value {
        case 0xF700, 0xF703: direction = 1    // up, right
        case 0xF701, 0xF702: direction = -1   // down, left
        default: return super.keyDown(event)
        }
        let value = cell.scale.keyStep(from: cell.value, direction: direction, altIncrement: cell.altIncrementValue, circular: false)
        cell.setObjectValue(NSNumber.make(double: value))
        setNeedsDisplay(true)
        _ = sendAction(action, to: target.map(NSObject.init))
    }
}

import AppKit
import Foundation

// Sliders, steppers, progress and level indicators. Values marked QUIRK, and
// the geometry, were read from the system's AppKit (macOS 27.0.1) through its
// public API.

final class ValueLog: NSObject {
    var count = 0
    var values: [Double] = []
    @objc func fire(_ sender: Any?) {
        count += 1
        if let control = sender as? NSControl { values.append(control.doubleValue) }
    }
}

func runValueControlTests() {
    _ = NSApplication.shared

    if #available(macOS 10.15, *) {
        let toggle = NSSwitch()
        let switchLog = ValueLog()
        toggle.target = switchLog
        toggle.action = #selector(ValueLog.fire(_:))
        check(toggle.state == .off, "a switch starts off")
        toggle.performClick(nil)
        check(toggle.state == .on && switchLog.count == 1, "clicking a switch turns it on and sends its action")
        toggle.isEnabled = false
        toggle.performClick(nil)
        check(toggle.state == .on && switchLog.count == 1, "a disabled switch ignores clicks")
        toggle.isEnabled = true
        toggle.performClick(nil)
        check(toggle.state == .off && switchLog.count == 2, "a second click turns the switch off")
    }

    // Slider: defaults, range and clamping.
    let slider = NSSlider(frame: NSRect(x: 0, y: 0, width: 100, height: 21))
    check(slider.minValue == 0 && slider.maxValue == 1 && slider.doubleValue == 0 && slider.altIncrementValue == 0, "a slider ranges from 0 to 1 at 0")
    check(slider.numberOfTickMarks == 0 && slider.isContinuous && slider.tag == 0 && !slider.isVertical, "a slider is continuous and horizontal")
    check(slider.sliderType == .linear && !slider.allowsTickMarkValuesOnly && slider.tickMarkPosition == .below, "linear, no snapping, ticks below")
    check(slider.cell is NSSliderCell && slider.cell?.type == .nullCellType && slider.acceptsFirstMouse(for: nil), "the cell, which is a null cell")
    check(NSSlider.cellClass == NSSliderCell.self, "the cell class")
    check(slider.neutralValue == 0 && slider.trackFillColor == nil, "neutral value and fill color")
    slider.minValue = 10
    slider.maxValue = 20
    check(slider.doubleValue == 10, "QUIRK: a new range brings the value into it")
    slider.doubleValue = 50
    check(slider.doubleValue == 20, "a value above the range is the maximum")
    slider.doubleValue = -3
    check(slider.doubleValue == 10, "a value below it the minimum")
    slider.stringValue = "abc"
    check(slider.doubleValue == 10 && slider.stringValue == "10", "text that is no number is 0, brought into the range")
    slider.objectValue = "7.5"
    check(slider.doubleValue == 10, "text below the range")
    slider.objectValue = "12.25"
    check(slider.doubleValue == 12.25 && slider.integerValue == 12, "text is read as a number")
    slider.maxValue = 5
    check(slider.minValue == 10 && slider.maxValue == 5 && slider.doubleValue == 5, "QUIRK: with a minimum above the maximum the value is the maximum")

    // Tick marks.
    let ticks = NSSlider(frame: NSRect(x: 0, y: 0, width: 100, height: 21))
    ticks.minValue = 10
    ticks.maxValue = 20
    ticks.numberOfTickMarks = 5
    check(ticks.tickMarkValue(at: 0) == 10 && ticks.tickMarkValue(at: 2) == 15 && ticks.tickMarkValue(at: 4) == 20, "ticks spread over the range")
    check(ticks.closestTickMarkValue(toValue: 12.2) == 12.5 && ticks.closestTickMarkValue(toValue: 99) == 20, "the closest tick")
    ticks.doubleValue = 12.2
    check(ticks.doubleValue == 12.2, "values are free without snapping")
    ticks.allowsTickMarkValuesOnly = true
    ticks.doubleValue = 12.2
    check(ticks.doubleValue == 12.5, "values snap to a tick when asked")
    ticks.altIncrementValue = 5
    check(ticks.altIncrementValue == 5, "the alternate increment")
    ticks.tickMarkPosition = .above
    check(ticks.tickMarkPosition == .above && (ticks.cell as? NSSliderCell)?.tickMarkPosition == .above, "tick mark side")

    // Factories.
    let made = NSSlider(value: 3, minValue: 1, maxValue: 9, target: nil, action: nil)
    check(made.doubleValue == 3 && made.minValue == 1 && made.maxValue == 9, "slider with a value and range")
    let log = ValueLog()
    check(NSSlider(target: log, action: #selector(ValueLog.fire(_:))).target === log, "slider with a target")

    // Geometry.
    let wide = NSSlider(frame: NSRect(x: 0, y: 0, width: 200, height: 21))
    wide.minValue = 0
    wide.maxValue = 100
    wide.numberOfTickMarks = 5
    let wideCell = wide.cell as! NSSliderCell
    check(wideCell.trackRect == NSRect(x: 0, y: 0, width: 200, height: 21), "the track area is the view's bounds")
    for (value, x) in [(0.0, 0.0), (25, 45), (100, 180)] {
        wide.doubleValue = value
        check(wideCell.knobRect(flipped: true) == NSRect(x: x, y: 2.5, width: 20, height: 16), "the knob at \(value)")
        check(wideCell.knobRect(flipped: false) == wideCell.knobRect(flipped: true), "a horizontal knob does not depend on flipping")
    }
    check(wideCell.barRect(flipped: true) == NSRect(x: 0, y: 7.5, width: 200, height: 6), "the bar")
    check(wideCell.rectOfTickMark(at: 0) == NSRect(x: -1, y: 9.5, width: 2, height: 2) && wide.rectOfTickMark(at: 1) == NSRect(x: 49, y: 9.5, width: 2, height: 2), "tick rectangles")
    check(wide.indexOfTickMark(at: wide.rectOfTickMark(at: 3).origin) == 3 && wide.indexOfTickMark(at: NSPoint(x: 30, y: 2)) == Int.max, "the tick at a point")
    let tall = NSSlider(frame: NSRect(x: 0, y: 0, width: 21, height: 200))
    tall.minValue = 0
    tall.maxValue = 100
    check(tall.isVertical && (tall.cell as! NSSliderCell).isVertical, "a tall slider is vertical")
    check((tall.cell as! NSSliderCell).knobRect(flipped: true) == NSRect(x: 2.5, y: 180, width: 16, height: 20), "the minimum is at the bottom")
    tall.doubleValue = 100
    check((tall.cell as! NSSliderCell).knobRect(flipped: true) == NSRect(x: 2.5, y: 0, width: 16, height: 20), "the maximum at the top")
    check((tall.cell as! NSSliderCell).barRect(flipped: true) == NSRect(x: 7.5, y: 0, width: 6, height: 200), "the vertical bar")
    tall.isVertical = false
    check(!tall.isVertical, "orientation can be set")
    check(slider.knobThickness == 20, "the knob is 20 long")

    // Slider mouse.
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 100), styleMask: [.titled], backing: .buffered, defer: true)
    let sliderLog = ValueLog()
    let live = NSSlider(value: 0, minValue: 0, maxValue: 100, target: sliderLog, action: #selector(ValueLog.fire(_:)))
    live.frame = NSRect(x: 10, y: 10, width: 200, height: 21)
    window.contentView?.addSubview(live)
    func mouse(_ type: NSEvent.EventType, _ x: CGFloat) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: 20), modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    }
    check(live.cell?.sendAction(on: .leftMouseDown) == 70, "QUIRK: a slider cell sends on a press, a release and while dragged")
    live.cell?.sendAction(on: [.leftMouseDown, .leftMouseUp, .leftMouseDragged])
    live.mouseDown(with: mouse(.leftMouseDown, 110))
    check(live.doubleValue == 50 && sliderLog.count == 1, "a press moves the knob there and sends the action")
    live.mouseDragged(with: mouse(.leftMouseDragged, 209))
    check(live.doubleValue == 100 && sliderLog.count == 2, "dragging follows and sends")
    live.mouseDragged(with: mouse(.leftMouseDragged, 5))
    check(live.doubleValue == 0, "dragging out past an end keeps the end and sends nothing")
    live.mouseUp(with: mouse(.leftMouseUp, 60))
    check(live.doubleValue == 0 && sliderLog.count == 3 && !live.isHighlighted, "the release sends once more")

    // Stepper.
    let stepper = NSStepper()
    check(stepper.minValue == 0 && stepper.maxValue == 59 && stepper.increment == 1 && stepper.valueWraps && stepper.autorepeat, "QUIRK: a stepper counts 0 to 59, wrapping")
    check(stepper.doubleValue == 0 && stepper.tag == 0 && stepper.isContinuous && stepper.cell is NSStepperCell && !stepper.isFlipped, "stepper defaults")
    check(stepper.cell?.sendAction(on: .leftMouseDown) == Int(NSEvent.EventTypeMask([.leftMouseDown, .periodic]).rawValue), "a stepper sends on a press")
    stepper.maxValue = 3
    stepper.doubleValue = 9
    check(stepper.doubleValue == 3, "a stepper's value stops at the maximum")
    stepper.doubleValue = -9
    check(stepper.doubleValue == 0, "and at the minimum")
    let stepperCell = NSStepperCell()
    stepperCell.maxValue = 5
    stepperCell.doubleValue = 4.5
    check(stepperCell.doubleValue == 4.5 && stepperCell.minValue == 0 && stepperCell.maxValue == 5, "a stepper cell keeps fractions")
    let stepLog = ValueLog()
    let step = NSStepper(frame: NSRect(x: 0, y: 0, width: 20, height: 30))
    step.maxValue = 5
    step.target = stepLog
    step.action = #selector(ValueLog.fire(_:))
    window.contentView?.addSubview(step)
    step.frame = NSRect(x: 220, y: 10, width: 20, height: 30)
    func press(_ y: CGFloat) {
        step.mouseDown(with: NSEvent.mouseEvent(with: .leftMouseDown, location: NSPoint(x: 230, y: 10 + y), modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
        step.mouseUp(with: NSEvent.mouseEvent(with: .leftMouseUp, location: NSPoint(x: 230, y: 10 + y), modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
    }
    press(25)
    press(25)
    check(step.doubleValue == 2 && stepLog.values == [1, 2], "the upper half steps up and sends the action once each")
    press(5)
    check(step.doubleValue == 1, "the lower half steps down")
    step.increment = 2
    press(25)
    press(25)
    press(25)
    check(step.doubleValue == 0, "stepping past the maximum wraps to the minimum")
    press(5)
    check(step.doubleValue == 5, "stepping below the minimum wraps to the maximum")
    step.valueWraps = false
    press(25)
    check(step.doubleValue == 5, "without wrapping a step stops at the maximum")
    step.doubleValue = 0
    press(5)
    check(step.doubleValue == 0, "and at the minimum")

    // Progress indicator.
    let progress = NSProgressIndicator()
    check(progress.minValue == 0 && progress.maxValue == 100 && progress.doubleValue == 0 && progress.isIndeterminate, "a progress indicator is indeterminate, 0 to 100")
    check(progress.style == .bar && progress.isDisplayedWhenStopped && progress.controlSize == .regular && progress.usesThreadedAnimation && progress.isFlipped, "progress defaults")
    progress.doubleValue = 500
    check(progress.doubleValue == 100, "the value stops at the maximum")
    progress.increment(by: -3)
    check(progress.doubleValue == 97, "incrementing adds")
    progress.minValue = 20
    check(progress.doubleValue == 97, "QUIRK: changing the range leaves the value")
    progress.maxValue = 30
    progress.doubleValue = 25
    progress.increment(by: 10)
    check(progress.doubleValue == 30, "incrementing stops at the maximum")
    progress.doubleValue = -9
    check(progress.doubleValue == 20, "and the minimum")
    progress.style = .spinning
    progress.isIndeterminate = false
    progress.isDisplayedWhenStopped = false
    progress.controlSize = .small
    check(progress.style == .spinning && !progress.isIndeterminate && !progress.isDisplayedWhenStopped && progress.controlSize == .small, "progress settings")
    progress.startAnimation(nil)
    progress.stopAnimation(nil)
    let task = Progress(totalUnitCount: 10)
    let following = NSProgressIndicator()
    following.observedProgress = task
    check(following.maxValue == 100 && !following.isIndeterminate && following.doubleValue == 0, "a followed progress sets the range")
    task.completedUnitCount = 5
    check(following.doubleValue == 50, "and the value as it moves")
    following.observedProgress = nil
    task.completedUnitCount = 8
    check(following.doubleValue == 50, "until it is let go")

    // Level indicator.
    let level = NSLevelIndicator()
    check(level.minValue == 0 && level.maxValue == 5 && level.warningValue == 0 && level.criticalValue == 0, "a level indicator ranges from 0 to 5")
    check(level.levelIndicatorStyle == .discreteCapacity && level.doubleValue == 0 && level.numberOfTickMarks == 0 && level.numberOfMajorTickMarks == 0, "QUIRK: a new level indicator is discrete capacity")
    check(!level.isEditable && !level.isContinuous && level.tag == 0 && level.cell is NSLevelIndicatorCell && level.tickMarkPosition == .below, "level defaults")
    level.maxValue = 10
    level.doubleValue = 99
    check(level.doubleValue == 99, "QUIRK: a level is not held to the range")
    level.doubleValue = -9
    check(level.doubleValue == -9, "not at the low end either")
    level.numberOfTickMarks = 3
    check(level.tickMarkValue(at: 0) == 0 && level.tickMarkValue(at: 1) == 5 && level.tickMarkValue(at: 2) == 10, "level ticks")
    level.minValue = 5
    level.maxValue = 2
    check(level.minValue == 5 && level.maxValue == 2, "the range is kept as set")
    level.warningValue = 3
    level.criticalValue = 4
    level.isEditable = true
    level.levelIndicatorStyle = .rating
    level.numberOfMajorTickMarks = 2
    level.tickMarkPosition = .above
    check(level.warningValue == 3 && level.criticalValue == 4 && level.isEditable && level.levelIndicatorStyle == .rating && level.numberOfMajorTickMarks == 2 && level.tickMarkPosition == .above, "level settings")
    let levelCell = NSLevelIndicatorCell(levelIndicatorStyle: .continuousCapacity)
    check(levelCell.levelIndicatorStyle == .continuousCapacity && levelCell.maxValue == 5 && levelCell.minValue == 0 && NSLevelIndicatorCell().levelIndicatorStyle == .discreteCapacity, "level cells")
    check(levelCell.rectOfTickMark(at: 0) == .zero, "no layout")
}

func runSegmentTests() {
    _ = NSApplication.shared
    let g = NSSegmentedControl()
    check(g.segmentCount == 0 && g.selectedSegment == -1 && g.trackingMode == .selectOne && g.segmentStyle == .automatic && !g.isContinuous && g.tag == 0 && g.cell is NSSegmentedCell, "an empty segmented control")
    g.segmentCount = 3
    check(g.selectedSegment == -1 && g.width(forSegment: 0) == 0 && !g.isSelected(forSegment: 0) && g.isEnabled(forSegment: 0) && g.label(forSegment: 0) == nil && g.tag(forSegment: 1) == 0, "new segments are empty")
    g.setLabel("A", forSegment: 0)
    g.setLabel("B", forSegment: 1)
    g.setSelected(true, forSegment: 0)
    check(g.selectedSegment == 0 && g.selectedTag() == 0, "selecting a segment")
    g.setSelected(true, forSegment: 1)
    check(!g.isSelected(forSegment: 0) && g.selectedSegment == 1, "select one deselects the others")
    g.trackingMode = .selectAny
    g.setSelected(true, forSegment: 0)
    check(g.isSelected(forSegment: 0) && g.isSelected(forSegment: 1) && g.selectedSegment == 0, "select any keeps both; the last selected is reported")
    g.selectedSegment = 2
    check(g.isSelected(forSegment: 0) && g.isSelected(forSegment: 2) && g.selectedSegment == 2, "assigning the selected segment adds it in select any")
    g.setSelected(false, forSegment: 2)
    check(!g.isSelected(forSegment: 2) && g.selectedSegment == 2, "QUIRK: the reported segment stays after it is cleared in select any")
    g.trackingMode = .momentary
    check(g.selectedSegment == -1, "momentary keeps no selection")
    g.setSelected(true, forSegment: 0)
    check(!g.isSelected(forSegment: 0) && g.selectedSegment == -1, "and ignores selecting")
    g.segmentCount = 1
    check(g.segmentCount == 1 && g.selectedSegment == -1, "removing segments")
    let any = NSSegmentedControl(labels: ["a", "b", "c"], trackingMode: .selectAny, target: nil, action: nil)
    check(any.segmentCount == 3 && any.selectedSegment == -1 && any.trackingMode == .selectAny && any.label(forSegment: 1) == "b", "a control from labels")
    any.setSelected(true, forSegment: 2)
    any.setSelected(true, forSegment: 1)
    any.setSelected(false, forSegment: 1)
    check(any.selectedSegment == 1 && any.isSelected(forSegment: 2), "QUIRK: select any reports the last selected, even cleared")
    any.setTag(7, forSegment: 2)
    check(any.tag(forSegment: 2) == 7 && any.selectSegment(withTag: 7) && any.selectedSegment == 2 && !any.selectSegment(withTag: 99), "tags")
    any.setEnabled(false, forSegment: 1)
    any.setWidth(30, forSegment: 0)
    any.setToolTip("tip", forSegment: 0)
    check(!any.isEnabled(forSegment: 1) && any.width(forSegment: 0) == 30 && any.toolTip(forSegment: 0) == "tip", "segment flags")
    any.segmentCount = 2
    any.trackingMode = .selectOne
    check(any.segmentCount == 2 && !any.isSelected(forSegment: 0) && any.selectedSegment == 2 - 1 || any.selectedSegment == -1, "shrinking and changing modes")
    let image = NSImage(size: NSSize(width: 2, height: 2))
    let pics = NSSegmentedControl(images: [image], trackingMode: .momentary, target: nil, action: nil)
    check(pics.segmentCount == 1 && pics.image(forSegment: 0) === image && pics.imageScaling(forSegment: 0) == .scaleProportionallyDown, "a control from images")
    check(pics.label(forSegment: 9) == nil && !pics.isEnabled(forSegment: 9) && pics.width(forSegment: -1) == 0, "segments out of range answer empty")
    pics.segmentStyle = .rounded
    check(pics.segmentStyle == .rounded && pics.indexOfSelectedItem == -1, "style")
}

/// Clicks and keys: segmented controls and sliders driven by events. Values marked QUIRK were read from the system's AppKit (macOS 27.0.1) by sending the same events.
func runTrackingTests() {
    _ = NSApplication.shared
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 100), styleMask: [.titled], backing: .buffered, defer: true)
    func mouse(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat = 12) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: y), modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    }
    final class SegmentLog: NSObject {
        var seen: [Int] = []
        var flags: [[Bool]] = []
        @objc func fire(_ sender: NSSegmentedControl) {
            seen.append(sender.selectedSegment)
            flags.append((0..<sender.segmentCount).map { sender.isSelected(forSegment: $0) })
        }
    }
    func control(_ mode: NSSegmentedControl.SwitchTracking, _ log: SegmentLog) -> NSSegmentedControl {
        let control = NSSegmentedControl(labels: ["One", "Two", "Three"], trackingMode: mode, target: log, action: #selector(SegmentLog.fire(_:)))
        control.frame = NSRect(x: 0, y: 0, width: 300, height: 24)
        window.contentView?.addSubview(control)
        return control
    }
    func click(_ control: NSSegmentedControl, down: CGFloat, up: CGFloat, upY: CGFloat = 12) {
        // The release is queued first, for the press's tracking to end on.
        NSApplication.shared.postEvent(mouse(.leftMouseUp, up, upY), atStart: false)
        (control as NSControl).mouseDown(with: mouse(.leftMouseDown, down))
    }

    let one = SegmentLog()
    let pick = control(.selectOne, one)
    click(pick, down: 150, up: 150)
    check(one.seen == [1] && pick.selectedSegment == 1 && pick.isSelected(forSegment: 1), "a click selects the segment under it and sends the action")
    click(pick, down: 20, up: 280)
    check(one.seen == [1, 0] && pick.selectedSegment == 0, "QUIRK: the segment pressed counts though the mouse comes up over another")
    click(pick, down: 150, up: 350)
    check(one.seen == [1, 0, 1] && pick.selectedSegment == 1, "QUIRK: and beside the control")
    click(pick, down: 20, up: 20, upY: 80)
    check(one.seen == [1, 0, 1, 0], "QUIRK: and above it")

    let any = SegmentLog()
    let toggles = control(.selectAny, any)
    toggles.setSelected(true, forSegment: 1)
    click(toggles, down: 150, up: 150)
    check(any.seen == [1] && !toggles.isSelected(forSegment: 1) && toggles.selectedSegment == 1, "QUIRK: select any toggles the segment off and still reports it")
    click(toggles, down: 250, up: 250)
    check(toggles.isSelected(forSegment: 2) && toggles.selectedSegment == 2, "and back on")

    let moment = SegmentLog()
    let button = control(.momentary, moment)
    click(button, down: 150, up: 150)
    check(moment.seen == [1] && moment.flags == [[false, true, false]], "QUIRK: a momentary segment reads as selected during the action")
    check(button.selectedSegment == -1 && !button.isSelected(forSegment: 1), "QUIRK: and is let go after it")

    let off = SegmentLog()
    let partly = control(.selectOne, off)
    partly.setEnabled(false, forSegment: 1)
    click(partly, down: 150, up: 150)
    check(off.seen.isEmpty && partly.selectedSegment == -1, "QUIRK: a click on a disabled segment does nothing")
    partly.isEnabled = false
    click(partly, down: 20, up: 20)
    check(off.seen.isEmpty && partly.selectedSegment == -1, "QUIRK: nor a click on a disabled control")
    partly.isEnabled = true
    partly.setWidth(40, forSegment: 0)
    click(partly, down: 30, up: 30)
    check(partly.selectedSegment == 0, "a segment's own width places it")
    click(partly, down: 200, up: 200)
    check(partly.selectedSegment == 2, "the open segments share what is left")

    // Slider keys.
    let log = ValueLog()
    let slider = NSSlider(frame: NSRect(x: 0, y: 0, width: 200, height: 24))
    slider.minValue = 0
    slider.maxValue = 50
    slider.doubleValue = 10
    slider.target = log
    slider.action = #selector(ValueLog.fire(_:))
    slider.moveRight(nil)
    check(slider.doubleValue == 12.5 && log.values == [12.5], "QUIRK: an arrow step is a twentieth of the range and sends the action")
    slider.moveUp(nil)
    slider.moveLeft(nil)
    slider.moveDown(nil)
    check(slider.doubleValue == 10 && log.values == [12.5, 15, 12.5, 10], "QUIRK: up and right step up, down and left step down")
    slider.pageUp(nil)
    check(slider.doubleValue == 50 && log.count == 5, "QUIRK: page up goes to the maximum")
    slider.pageDown(nil)
    check(slider.doubleValue == 0 && log.count == 6, "QUIRK: page down goes to the minimum")
    slider.doubleValue = 49
    slider.moveRight(nil)
    check(slider.doubleValue == 50, "QUIRK: a step stops at the end")
    slider.altIncrementValue = 7
    slider.doubleValue = 10
    slider.moveRight(nil)
    check(slider.doubleValue == 17, "QUIRK: an alternate increment sets the step")
    slider.altIncrementValue = 0
    slider.numberOfTickMarks = 6
    slider.allowsTickMarkValuesOnly = true
    slider.doubleValue = 10
    slider.moveRight(nil)
    check(slider.doubleValue == 20, "QUIRK: on tick values only a step goes to the next tick")
    slider.moveLeft(nil)
    check(slider.doubleValue == 10, "and back")
    slider.allowsTickMarkValuesOnly = false
    slider.numberOfTickMarks = 0
    let keyed = log.count
    slider.isEnabled = false
    slider.doubleValue = 10
    slider.moveRight(nil)
    check(slider.doubleValue == 10 && log.count == keyed, "QUIRK: a disabled slider does not step")
    slider.isEnabled = true
    let tall = NSSlider(frame: NSRect(x: 0, y: 0, width: 24, height: 200))
    tall.doubleValue = 0.5
    tall.moveRight(nil)
    check(abs(tall.doubleValue - 0.55) < 1e-9, "QUIRK: a vertical slider steps the same way")
    let dial = NSSlider(frame: NSRect(x: 0, y: 0, width: 200, height: 24))
    dial.sliderType = .circular
    dial.maxValue = 100
    dial.doubleValue = 99
    dial.moveRight(nil)
    check(dial.doubleValue == 4, "QUIRK: a circular slider wraps around")
    func key(_ scalar: Int) -> NSEvent {
        let text = String(UnicodeScalar(scalar)!)
        return NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: 0)!
    }
    slider.doubleValue = 10
    slider.keyDown(with: key(0xF703))
    check(slider.doubleValue == 12.5, "the right arrow key steps up")
    slider.keyDown(with: key(0xF701))
    check(slider.doubleValue == 10, "the down arrow key steps down")
}

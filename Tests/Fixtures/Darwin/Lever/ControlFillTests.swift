import AppKit
import Foundation

// The remaining members of cells, buttons, switches and forms. Values marked
// QUIRK were read from the system's AppKit (macOS 27.0.1) through its public
// API.

/// Counts the actions it receives.
final class ActionCounter: NSObject {
    var count = 0
    var lastSender: Any?
    @objc func hit(_ sender: Any?) { count += 1; lastSender = sender }
    @objc func other(_ sender: Any?) { count += 100 }
}

func runControlFillTests() {
    _ = NSApplication.shared

    // Cells.
    check(NSCell._bulletString(for: "abc", bulletCharacter: 0x2A) == "***", "a bullet string is as long as the string")
    let cell = NSCell(textCell: "x")
    check(cell.fieldEditor(for: NSView()) == nil, "a plain cell uses the window's field editor")
    check(cell.value(forKey: "entryType") as? Int == 0, "a new cell has no number kind")
    check(cell.value(forKey: "mnemonicLocation") as? Int == NSNotFound, "a cell has no mnemonic")
    _ = cell.perform(Selector(("setTitleWithMnemonic:")), with: "Fo&o")
    check(cell.title == "Foo", "a title given with a mnemonic loses its ampersand")
    let kinds = [(1, 1), (3, 6), (5, 1), (7, 6)]
    for (kind, readBack) in kinds {
        let numeric = NSCell(textCell: "")
        numeric.setValue(kind, forKey: "entryType")
        check(numeric.value(forKey: "entryType") as? Int == readBack && numeric.formatter is NumberFormatter, "QUIRK: number kind \(kind) reads back as \(readBack) and gives a number formatter")
    }
    let integers = NSCell(textCell: "")
    integers.setValue(1, forKey: "entryType")
    let accepts = Selector(("isEntryAcceptable:"))
    typealias Accept = @convention(c) (AnyObject, Selector, NSString) -> Bool
    let acceptable = unsafeBitCast(integers.method(for: accepts), to: Accept.self)
    check(acceptable(integers, accepts, "12") && !acceptable(integers, accepts, "ab"), "a cell with a number kind accepts only numbers")
    check(acceptable(cell, accepts, "ab"), "a cell without a formatter accepts anything")

    // Action cells keep a target and action; plain cells keep a tag of -1.
    let counter = ActionCounter()
    let actionCell = NSActionCell()
    actionCell.target = counter
    actionCell.action = #selector(ActionCounter.hit(_:))
    actionCell.tag = 4
    check(actionCell.target === counter && actionCell.action == #selector(ActionCounter.hit(_:)) && actionCell.tag == 4, "an action cell keeps its target, action and tag")

    // Button cells and buttons.
    let buttonCell = NSButtonCell(textCell: "T")
    var delay: Float = 0, interval: Float = 0
    buttonCell.getPeriodicDelay(&delay, interval: &interval)
    check(delay == 0.4 && abs(interval - 0.075) < 0.0001, "QUIRK: a button cell repeats after 0.4 seconds every 0.075")
    check(buttonCell.value(forKey: "alternateMnemonicLocation") as? Int == NSNotFound, "a button cell has no alternate mnemonic")
    _ = buttonCell.perform(Selector(("setAlternateTitleWithMnemonic:")), with: "A&lt")
    check(buttonCell.alternateTitle == "Alt", "an alternate title loses its ampersand")
    _ = buttonCell.perform(Selector(("setTitleWithMnemonic:")), with: "&Hi&&there")
    check(buttonCell.title == "Hi&&there", "QUIRK: only the first ampersand of a mnemonic title goes")

    let button = NSButton()
    button.title = "B"
    button.setPeriodicDelay(0.5, interval: 0.2)
    button.getPeriodicDelay(&delay, interval: &interval)
    check(delay == 0.5 && abs(interval - 0.2) < 0.0001, "a button sets its repeat timing through its cell")
    check(button.attributedTitle.string == "B" && button.attributedAlternateTitle.string == "", "a button's attributed titles come from its titles")
    button.attributedTitle = NSAttributedString(string: "New")
    check(button.title == "New", "setting the attributed title sets the title")
    check(!button.hasDestructiveAction && button.sound == nil && !button.isSpringLoaded && button.contentTintColor == nil && !button.imageHugsTitle && button.symbolConfiguration == nil, "a new button's settings are off")
    check(button.maxAcceleratorLevel == 1, "QUIRK: a new button has one accelerator level")
    if #available(macOS 26.0, *) { check(button.borderShape == .automatic, "a new button has the automatic border shape") }
    button.maxAcceleratorLevel = 9
    check(button.maxAcceleratorLevel == 1, "QUIRK: an accelerator level above 5 is refused")
    button.maxAcceleratorLevel = 3
    check(button.maxAcceleratorLevel == 1, "QUIRK: only an accelerator button takes another level")
    button.setButtonType(.multiLevelAccelerator)
    button.maxAcceleratorLevel = 3
    check(button.maxAcceleratorLevel == 3, "an accelerator button keeps a level from 1 to 5")
    _ = button.perform(Selector(("setTitleWithMnemonic:")), with: "Q&uit")
    check(button.title == "Quit", "a button's mnemonic title loses its ampersand")

    // Form cells and forms.
    let formCell = NSFormCell(textCell: "Name:")
    check(formCell.title == "Name:" && !formCell.isOpaque, "a titled form cell is not opaque")
    check(NSFormCell(textCell: "").isOpaque, "QUIRK: a bezeled form cell without a title is opaque")
    let unbezeled = NSFormCell(textCell: "")
    unbezeled.isBezeled = false
    check(!unbezeled.isOpaque, "QUIRK: a form cell without a bezel is not opaque")
    let form = NSForm(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
    form.addEntry("A")
    form.setFrameSize(NSSize(width: 300, height: 120))
    check(form.cellSize.width == 300, "QUIRK: a resized form's entries take its width")
    form.setFrameSize(NSSize(width: 100, height: 120))
    check(form.cellSize.width == 100, "QUIRK: a narrower form's entries shrink too")

    // Switches.
    let toggle = NSSwitch()
    check(toggle.state == .off && toggle.cell == nil, "a new switch is off and has no cell")
    check(toggle.intrinsicContentSize == NSSize(width: 54, height: 24), "QUIRK: a switch wants 54 by 24 points")
    let switchCounter = ActionCounter()
    toggle.target = switchCounter
    toggle.action = #selector(ActionCounter.hit(_:))
    toggle.performClick(nil)
    check(toggle.state == .on && switchCounter.count == 1, "clicking a switch turns it on and sends the action")
    toggle.performClick(nil)
    check(toggle.state == .off && switchCounter.count == 2, "clicking again turns it off")
    toggle.state = .mixed
    check(toggle.state == .mixed, "a switch can be mixed")
    toggle.performClick(nil)
    check(toggle.state == .off, "QUIRK: a mixed switch turns off when clicked")
    toggle.setValue(5, forKey: "state")
    check(toggle.state == .on, "QUIRK: any other number is on")
    toggle.isEnabled = false
    toggle.performClick(nil)
    check(toggle.state == .off && switchCounter.count == 4, "QUIRK: a disabled switch still turns over when told to click")

    // Slider accessories act on the slider they are attached to.
    let slider = NSSlider()
    slider.minValue = 10
    slider.maxValue = 30
    slider.doubleValue = 20
    let low = NSSliderAccessory.perform(NSSelectorFromString("accessoryWithImage:"), with: NSImage(size: NSSize(width: 8, height: 8))).takeUnretainedValue() as! NSSliderAccessory
    check(low.isEnabled && low.behavior == NSSliderAccessoryBehavior.automatic, "a new accessory is enabled and automatic")
    slider.setValue(low, forKey: "minimumValueAccessory")
    NSSliderAccessoryBehavior.valueStep.handleAction(low)
    check(slider.doubleValue == 18, "QUIRK: a step is a tenth of the range")
    NSSliderAccessoryBehavior.valueReset.handleAction(low)
    check(slider.doubleValue == 10, "a reset goes to the accessory's end")
    var handled: NSSliderAccessory?
    let handler: @convention(block) (NSSliderAccessory) -> Void = { handled = $0 }
    (NSSliderAccessoryBehavior.perform(NSSelectorFromString("behaviorWithHandler:"), with: handler).takeUnretainedValue() as! NSSliderAccessoryBehavior).handleAction(low)
    check(handled === low, "a handler behavior gets the accessory")
    let messages = ActionCounter()
    typealias MakeBehavior = @convention(c) (AnyClass, Selector, AnyObject?, Selector) -> NSSliderAccessoryBehavior
    let makeSelector = NSSelectorFromString("behaviorWithTarget:action:")
    let make = unsafeBitCast((NSSliderAccessoryBehavior.self as AnyObject).method(for: makeSelector), to: MakeBehavior.self)
    let message = make(NSSliderAccessoryBehavior.self, makeSelector, messages, #selector(ActionCounter.hit(_:)))
    message.handleAction(low)
    check(messages.count == 1 && messages.lastSender as AnyObject? === message, "QUIRK: a target-action behavior sends itself")
    check(slider.value(forKey: "title") as? String == "", "QUIRK: a slider's old title is empty")

    // Segmented controls.
    let segments = NSSegmentedControl()
    segments.segmentCount = 3
    check(segments.alignment(forSegment: 0) == .center && segments.segmentDistribution == .fill && !segments.showsMenuIndicator(forSegment: 0), "a segment is centered, segments fill, and no menu indicator shows")
    segments.setAlignment(.left, forSegment: 1)
    segments.setShowsMenuIndicator(true, forSegment: 2)
    check(segments.alignment(forSegment: 1) == .left && segments.showsMenuIndicator(forSegment: 2), "segment settings are kept")
    check(segments.alignment(forSegment: 9) == .center, "QUIRK: a missing segment answers centered")
    segments.selectedSegment = 1
    check((segments.cell as? NSSegmentedCell)?.interiorBackgroundStyle(forSegment: 1) == .normal, "QUIRK: a selected segment's content is on the normal background")
    segments.trackingMode = .momentaryAccelerator
    check(segments.doubleValueForSelectedSegment == 0, "an accelerator control not being pressed answers 0")
}

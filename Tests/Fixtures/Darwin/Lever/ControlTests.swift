import AppKit
import Foundation

// Cells, controls and buttons. Values marked QUIRK were read from the system's
// AppKit (macOS 27.0.1) through its public API.

final class ActionLog: NSObject {
    var senders: [Any?] = []
    var highlightedDuring: [Bool] = []
    var statesDuring: [Int] = []
    @objc func fire(_ sender: Any?) {
        senders.append(sender)
        if let button = sender as? NSButton {
            highlightedDuring.append(button.isHighlighted)
            statesDuring.append(button.state.rawValue)
        }
    }
}

func runControlTests() {
    _ = NSApplication.shared

    // NSCell
    let cell = NSCell()
    check(cell.type == .nullCellType && cell.stringValue == "" && cell.objectValue == nil && cell.font == nil, "a plain cell is empty")
    check(cell.isEnabled && !cell.isEditable && !cell.isSelectable && !cell.isScrollable && !cell.isBordered && !cell.isBezeled, "cell flags")
    check(cell.state == .off && cell.tag == -1 && cell.alignment == .left && cell.lineBreakMode == .byWordWrapping && cell.wraps, "cell defaults (tag -1)")
    check(NSActionCell().tag == 0 && NSButtonCell().tag == 0 && NSTextFieldCell().tag == 0, "QUIRK: action cells start with tag 0")
    let text = NSCell(textCell: "hi")
    check(text.type == .textCellType && text.font?.pointSize == 13 && text.font?.fontName == ".AppleSystemUIFont" && text.stringValue == "hi", "a text cell")
    check(NSCell(imageCell: nil).type == .nullCellType && NSCell(imageCell: nil).font == nil, "an image cell without image is null")
    let image = NSImage(size: NSSize(width: 2, height: 2))
    let imageCell = NSCell(imageCell: image)
    check(imageCell.type == .imageCellType && imageCell.objectValue == nil, "an image cell")
    imageCell.stringValue = "x"
    check(imageCell.type == .textCellType && imageCell.image == nil, "QUIRK: a string turns an image cell into a text cell")
    text.image = image
    check(text.type == .imageCellType, "an image makes an image cell")
    let t2 = NSCell(textCell: "a")
    t2.type = .nullCellType
    check(t2.type == .nullCellType && t2.stringValue == "a", "QUIRK: setting the type to null keeps the string")
    // State
    let plain = NSCell()
    for raw in [-1, -7, 5, 9] { plain.state = NSControl.StateValue(rawValue: raw); check(plain.state.rawValue == 1, "QUIRK: \(raw) is on without mixed") }
    plain.allowsMixedState = true
    plain.state = NSControl.StateValue(rawValue: -4)
    check(plain.state.rawValue == -1, "negative is mixed with mixed allowed")
    plain.state = NSControl.StateValue(rawValue: 3)
    check(plain.state.rawValue == 1, "positive is on")
    let cycle = NSCell()
    var seen: [Int] = []
    for _ in 0..<4 { seen.append(cycle.state.rawValue); cycle.setNextState() }
    check(seen == [0, 1, 0, 1], "off, on, off, on")
    cycle.allowsMixedState = true
    cycle.state = .off
    seen = []
    for _ in 0..<5 { seen.append(cycle.state.rawValue); cycle.setNextState() }
    check(seen == [0, -1, 1, 0, -1], "off, mixed, on, off, mixed")
    // Editable/selectable
    let es = NSCell()
    es.isEditable = true
    check(es.isSelectable, "an editable cell is selectable")
    es.isEditable = false
    check(!es.isSelectable, "QUIRK: ... and not once uneditable")
    es.isEditable = true
    es.isSelectable = false
    check(!es.isEditable && !es.isSelectable, "QUIRK: unselectable makes uneditable")
    es.isSelectable = true
    es.isEditable = false
    check(es.isSelectable, "QUIRK: a cell made selectable stays so when made uneditable")
    // Values
    let v = NSCell(textCell: "5")
    check(v.intValue == 5 && v.doubleValue == 5, "text to numbers")
    v.intValue = 7
    check(v.stringValue == "7", "number to text")
    v.doubleValue = 2.25
    check(v.stringValue == "2.25", "double to text")
    v.title = "T"
    check(v.stringValue == "T", "the title is the string")
    check(NSCell(textCell: "b").compare(NSCell(textCell: "A")) == .orderedDescending, "compare ignores case")
    check(!NSCell().startTracking(at: .zero, in: NSView()) && !NSCell().continueTracking(last: .zero, current: .zero, in: NSView()), "QUIRK: a plain cell does not track")
    let cont = NSCell()
    cont.isContinuous = true
    check(cont.continueTracking(last: .zero, current: .zero, in: NSView()), "a continuous cell keeps tracking")
    let old = cell.sendAction(on: .leftMouseDown)
    check(old == 4 && cell.sendAction(on: .leftMouseUp) == 2, "sendAction(on:) returns the old mask (4 is left mouse up)")

    // NSControl
    let control = NSControl()
    check(control.cell == nil && NSControl.cellClass == nil && control.tag == 0 && control.isEnabled && control.stringValue == "" && control.intValue == 0 && control.objectValue == nil, "a plain control")
    check(NSButton.cellClass == NSButtonCell.self && NSTextField.cellClass == NSTextFieldCell.self, "cell classes")
    check(!control.isFlipped && NSButton().isFlipped && NSTextField().isFlipped, "flipped")
    check(control.acceptsFirstResponder && !control.acceptsFirstMouse(for: nil), "plain control accepts focus not first mouse")
    control.isEnabled = false
    check(!control.acceptsFirstResponder, "disabled control takes no focus")
    control.isEnabled = true
    control.refusesFirstResponder = true
    check(!control.acceptsFirstResponder, "refusing control takes no focus")
    control.refusesFirstResponder = false
    for (s, i, d) in [("3.5", 3, 3.5), ("abc", 0, 0), ("12abc", 12, 12), (" 7", 7, 7), ("-2.9", -2, -2.9), ("1e2", 1, 100), ("0x10", 0, 0), ("yes", 0, 0)] as [(String, Int32, Double)] {
        control.stringValue = s
        check(control.intValue == i && control.doubleValue == d && control.stringValue == s, "text \"\(s)\" reads as \(i) and \(d)")
    }
    // QUIRK: numbers are shown with grouping and up to 16 significant digits; the cases below were read back from macOS 27.0.1.
    for (d, s) in [(3.5, "3.5"), (1.0, "1"), (0.1, "0.1"), (1000.0, "1,000"), (1234567.0, "1,234,567"), (-1234567.0, "-1,234,567"), (1234.5678, "1,234.5678"), (1e10, "10,000,000,000"), (1e-5, "1E-05"), (1e21, "1E+21"), (999.0, "999"), (0.30000000000000004, "0.3")] {
        control.doubleValue = d
        check(control.stringValue == s, "double \(d) shows as \(s), got \(control.stringValue)")
    }
    control.floatValue = 0.1
    check(control.stringValue == "0.1000000014901161", "QUIRK: a float 0.1 shows its float digits")
    control.doubleValue = .nan
    check(control.stringValue == "NaN", "nan")
    control.doubleValue = .infinity
    check(control.stringValue == "∞", "infinity")
    control.integerValue = Int.max
    check(control.stringValue == "9,223,372,036,854,775,807" && control.intValue == -1, "QUIRK: the largest integer, and its int truncation")
    control.integerValue = 5_000_000_000
    check(control.intValue == 705032704, "int value truncates")
    control.objectValue = NSNumber(value: true)
    check(control.stringValue == "1", "a bool shows as 1")
    control.objectValue = nil
    check(control.stringValue == "" && control.intValue == 0, "a nil object value is empty")
    let ms = NSMutableString(string: "abc")
    control.objectValue = ms
    ms.append("d")
    check(control.stringValue == "abc", "an object value is copied")
    // Formatter
    let fmt = NumberFormatter()
    fmt.numberStyle = .decimal
    control.formatter = fmt
    control.stringValue = "1,234"
    check((control.objectValue as? NSNumber)?.intValue == 1234 && control.intValue == 1234 && control.stringValue == "1,234", "a formatter parses text")
    control.stringValue = "zzz"
    check(control.stringValue == "zzz" && control.objectValue == nil && control.intValue == 0, "QUIRK: text the formatter refuses is kept as text, with no object")
    control.intValue = 1234567
    check(control.stringValue == "1,234,567", "a formatter shows numbers")
    control.formatter = nil
    // take values
    let source = NSControl()
    source.intValue = 9
    let target = NSControl()
    target.takeIntValueFrom(source)
    check(target.intValue == 9, "takeIntValueFrom")
    source.stringValue = "q"
    target.takeStringValueFrom(source)
    check(target.stringValue == "q", "takeStringValueFrom")
    source.doubleValue = 2.5
    target.takeDoubleValueFrom(source)
    check(target.doubleValue == 2.5, "takeDoubleValueFrom")
    // Actions
    let log = ActionLog()
    let sender = NSControl()
    sender.isEnabled = false
    check(sender.sendAction(#selector(ActionLog.fire(_:)), to: log) && log.senders.count == 1 && log.senders[0] as AnyObject === sender, "QUIRK: sendAction works on a disabled control, with the control as sender")
    check(!sender.sendAction(nil, to: log), "no action sends nothing")
    check(!sender.sendAction(#selector(ActionLog.fire(_:)), to: nil), "no target and nothing in the chain")
    let ctl = NSControl()
    ctl.target = log
    ctl.action = #selector(ActionLog.fire(_:))
    ctl.performClick(nil)
    check(log.senders.count == 1, "QUIRK: a control without a cell does not click")
    ctl.tag = 5
    check(ctl.tag == 5, "tag")

    // NSButton
    let b = NSButton()
    check(b.title == "Button" && b.alternateTitle == "" && b.state == .off && b.isBordered && b.bezelStyle == .automatic, "button defaults")
    check(b.image == nil && b.imagePosition == .noImage && b.imageScaling == .scaleNone && b.keyEquivalent == "" && b.keyEquivalentModifierMask.isEmpty, "button image and key defaults")
    check(!b.allowsMixedState && !b.isTransparent && b.cell is NSButtonCell && b.isContinuous == false, "button flags")
    check(b.tag == -1 && b.cell?.tag == 0, "QUIRK: a button's tag is -1, its cell's 0")
    b.tag = 3
    check(b.cell?.tag == 0, "the button's tag leaves the cell's alone")
    check(b.alignment == .center && b.font?.pointSize == 13 && b.acceptsFirstResponder && b.acceptsFirstMouse(for: nil), "button alignment, font, focus, first mouse")
    check(b.stringValue == "0" && b.intValue == 0, "a button's value is its state")
    check(b.cell?.lineBreakMode == .byTruncatingTail && b.cell?.wraps == false, "a button cell truncates at the tail")
    let bc = NSButtonCell()
    check(bc.wraps && bc.lineBreakMode == .byWordWrapping && bc.imageScaling == .scaleNone && bc.isBordered, "QUIRK: a bare button cell wraps")
    check(bc.highlightsBy.rawValue == 14 && bc.showsStateBy.rawValue == 0 && bc.title == "Button" && bc.stringValue == "0", "bare button cell masks")
    // Value mapping
    b.intValue = 1
    check(b.state == .on, "intValue sets the state")
    b.stringValue = "abc"
    check(b.state == .on, "QUIRK: text with no number leaves the state")
    b.stringValue = "0"
    check(b.state == .off && b.stringValue == "0", "text sets the state")
    b.objectValue = NSNumber(value: 1)
    check(b.state == .on, "an object value sets the state")
    b.objectValue = "x"
    check(b.state == .off && (b.objectValue as? NSNumber)?.intValue == 0, "QUIRK: a non-number object value reads as 0")
    b.state = NSControl.StateValue(rawValue: 4)
    check(b.state == .on, "4 is on")
    b.state = .mixed
    check(b.state == .on, "QUIRK: mixed without allowsMixedState is on")
    b.state = .off
    b.title = "Hello"
    check(b.stringValue == "0", "the title is not the value")

    // Clicking
    let clicker = ActionLog()
    let click = NSButton(title: "Go", target: clicker, action: #selector(ActionLog.fire(_:)))
    click.performClick(nil)
    check(clicker.senders.count == 1 && clicker.senders[0] as AnyObject === click, "performClick sends the action with the button as sender")
    check(clicker.highlightedDuring == [true] && !click.isHighlighted, "highlighted during the action only")
    check(clicker.statesDuring == [1] && click.state == .on, "QUIRK: the state moves on before the action")
    click.performClick(nil)
    click.performClick(nil)
    check(clicker.statesDuring == [1, 0, 1], "a push button toggles on each click")
    click.isEnabled = false
    click.performClick(nil)
    check(clicker.senders.count == 3 && click.state == .on, "disabled does nothing")
    let silent = NSButton()
    silent.performClick(nil)
    check(silent.state == .on, "QUIRK: a button with no action still changes state")
    let mixed = NSButton()
    mixed.allowsMixedState = true
    var states: [Int] = []
    for _ in 0..<5 { mixed.performClick(nil); states.append(mixed.state.rawValue) }
    check(states == [-1, 1, 0, -1, 1], "mixed cycle")
    // Factories
    check(click.imageScaling == .scaleProportionallyDown && click.title == "Go", "QUIRK: factory buttons scale proportionally down")
    let ib = NSButton(image: image, target: nil, action: nil)
    check(ib.imagePosition == .imageOnly && ib.title == "Button" || ib.imagePosition == .imageOnly, "an image button shows its image only")
    let check1 = NSButton(checkboxWithTitle: "C", target: nil, action: nil)
    check(!check1.isBordered && check1.bezelStyle == .regularSquare && check1.imagePosition == .imageLeading && check1.alignment == .natural, "checkbox look")
    check(check1.cell.map { ($0 as! NSButtonCell).showsStateBy.rawValue == 1 && ($0 as! NSButtonCell).highlightsBy.rawValue == 1 } == true, "checkbox masks")
    let radio = NSButton(radioButtonWithTitle: "R", target: nil, action: nil)
    check(!radio.isBordered && radio.imagePosition == .imageLeading, "radio look")
    // Button types: showsStateBy / highlightsBy
    let table: [(NSButton.ButtonType, Int, Int)] = [(.momentaryLight, 0, 12), (.pushOnPushOff, 12, 14), (.toggle, 1, 3), (.switch, 1, 1), (.radio, 1, 1), (.momentaryChange, 0, 1), (.onOff, 12, 12), (.momentaryPushIn, 0, 14), (.accelerator, 0, 12), (.multiLevelAccelerator, 0, 12)]
    for (type, shows, highlights) in table {
        let t = NSButton()
        t.setButtonType(type)
        let c = t.cell as! NSButtonCell
        check(c.showsStateBy.rawValue == shows && c.highlightsBy.rawValue == highlights, "QUIRK: button type \(type.rawValue) masks \(c.showsStateBy.rawValue)/\(c.highlightsBy.rawValue)")
        if type != .switch && type != .radio { check(t.isBordered && t.alignment == .center, "type \(type.rawValue) keeps the border and alignment") }
    }
    // Radio
    let parent = NSView(frame: NSRect(x: 0, y: 0, width: 100, height: 100))
    let r1 = NSButton(radioButtonWithTitle: "1", target: clicker, action: #selector(ActionLog.fire(_:)))
    let r2 = NSButton(radioButtonWithTitle: "2", target: clicker, action: #selector(ActionLog.fire(_:)))
    parent.addSubview(r1)
    parent.addSubview(r2)
    r1.performClick(nil)
    r2.performClick(nil)
    check(r1.state == .off && r2.state == .on, "a radio click turns the others off")
    r2.performClick(nil)
    check(r2.state == .on, "QUIRK: a radio button stays on when clicked again")
    // Key equivalent
    func key(_ chars: String, _ flags: NSEvent.ModifierFlags = [], ignoring: String? = nil) -> NSEvent { keyDown(chars, flags: flags, ignoring: ignoring) }
    let ke = NSButton(title: "K", target: clicker, action: #selector(ActionLog.fire(_:)))
    ke.keyEquivalent = "k"
    let before = clicker.senders.count
    check(ke.performKeyEquivalent(with: key("k")) && clicker.senders.count == before + 1, "the key equivalent clicks")
    check(!ke.performKeyEquivalent(with: key("j")), "another key does not")
    check(!ke.performKeyEquivalent(with: key("k", .command)), "an extra command does not")
    check(ke.performKeyEquivalent(with: key("K", .shift, ignoring: "k")), "QUIRK: shift is ignored when the mask has none")
    ke.keyEquivalentModifierMask = .command
    check(ke.performKeyEquivalent(with: key("k", .command)) && !ke.performKeyEquivalent(with: key("k")), "the mask must match")
    ke.keyEquivalentModifierMask = []
    ke.isEnabled = false
    check(!ke.performKeyEquivalent(with: key("k")), "disabled")
    ke.isEnabled = true
    ke.isHidden = true
    check(!ke.performKeyEquivalent(with: key("k")), "hidden")

}

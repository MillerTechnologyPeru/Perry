import AppKit
import Foundation

// What AppKit's objects answer to assistive technology before they are told
// anything, and what they do when it acts on them. The expected values were
// read back from the system's own AppKit on macOS 27.0.1 with the same
// calls.

/// The role of an object as a plain string, whether the module names roles
/// as strings or as wrapper types.
private func role(_ object: NSAccessibilityProtocol) -> String? {
    (object.accessibilityRole() as Any?).map { "\($0)" }.map(rawString)
}

private func subrole(_ object: NSAccessibilityProtocol) -> String? {
    (object.accessibilitySubrole() as Any?).map { "\($0)" }.map(rawString)
}

/// The raw string inside a printed wrapper such as `NSAccessibilityRole(_rawValue: AXButton)`.
private func rawString(_ printed: String) -> String {
    guard let open = printed.range(of: ": "), printed.hasSuffix(")") else { return printed }
    return String(printed[open.upperBound..<printed.index(before: printed.endIndex)])
}

/// The legacy action names of an object.
private func actions(_ object: NSObject) -> [String] {
    (object.perform(NSSelectorFromString("accessibilityActionNames"))?.takeUnretainedValue() as? [String]) ?? []
}

/// Finds nothing.
private final class RotorSearcher: NSObject, NSAccessibilityCustomRotorItemSearchDelegate {
    func rotor(_ rotor: NSAccessibilityCustomRotor,
               resultFor searchParameters: NSAccessibilityCustomRotor.SearchParameters) -> NSAccessibilityCustomRotor.ItemResult? { nil }
}

func runAccessibilityStateTests() {
    _ = NSApplication.shared

    let defaults: [(NSAccessibilityProtocol & NSObject, String?, String?, Bool, Bool)] = [
        (NSView(), "AXUnknown", nil, false, false),
        (NSControl(), "AXUnknown", nil, false, true),
        (NSBox(), "AXGroup", nil, true, false),
        (NSScrollView(), "AXScrollArea", nil, true, false),
        (NSTableView(), "AXTable", nil, true, true),
        (NSSwitch(), "AXButton", "AXSwitch", true, true),
        (NSButtonCell(), "AXButton", nil, true, true),
        (NSSliderCell(), "AXSlider", nil, true, true),
        (NSTextFieldCell(), "AXStaticText", nil, true, true),
        (NSSecureTextFieldCell(), "AXStaticText", "AXSecureTextField", true, true),
        (NSTableHeaderCell(), "AXButton", "AXSortButton", true, true),
        (NSMenu(), "AXMenu", nil, true, true),
        (NSAccessibilityElement(), nil, nil, true, false),
    ]
    for (object, expectedRole, expectedSubrole, element, enabled) in defaults {
        let name = String(describing: type(of: object))
        check(role(object) == expectedRole && subrole(object) == expectedSubrole, "\(name)'s role")
        check(object.isAccessibilityElement() == element && object.isAccessibilityEnabled() == enabled, "\(name)'s flags")
    }
    check(role(NSApplication.shared) == "AXApplication", "the application's role")

    let kinds: [(NSButton.ButtonType, String, String?, Bool)] = [
        (.momentaryLight, "AXButton", nil, false), (.pushOnPushOff, "AXCheckBox", "AXToggle", true),
        (.toggle, "AXCheckBox", "AXToggle", true), (.switch, "AXCheckBox", nil, true),
        (.radio, "AXRadioButton", nil, true), (.momentaryPushIn, "AXButton", nil, false),
    ]
    for (kind, expectedRole, expectedSubrole, hasValue) in kinds {
        let cell = NSButtonCell()
        cell.setButtonType(kind)
        check(role(cell) == expectedRole && subrole(cell) == expectedSubrole && (cell.accessibilityValue() != nil) == hasValue,
              "a button cell of kind \(kind.rawValue)")
    }

    let borderless = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 10, height: 10), styleMask: NSWindow.StyleMask(rawValue: 0),
                              backing: .buffered, defer: true)
    let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 10, height: 10), styleMask: [.titled, .utilityWindow],
                        backing: .buffered, defer: true)
    let window = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 200, height: 100), styleMask: [.titled, .closable],
                          backing: .buffered, defer: true)
    window.title = "T"
    check(subrole(borderless) == "AXUnknown" && subrole(panel) == "AXFloatingWindow" && subrole(window) == "AXDialog",
          "windows' subroles")
    check(role(window) == "AXWindow" && window.accessibilityRoleDescription() == "dialog", "a window's role")
    check(window.accessibilityTitle() == "T" && window.accessibilityLabel() == "T", "a window's title")
    check(window.accessibilityParent() as? NSApplication === NSApplication.shared, "a window belongs to the application")
    check(!window.isAccessibilityMain() && !window.isAccessibilityMinimized() && !window.isAccessibilityModal(),
          "a window not on screen")
    check(actions(window) == ["AXRaise"], "a window can be raised")
    check(!window.accessibilityPerformRaise(), "raising answers no")

    let button = NSButton()
    button.title = "OK"
    check(button.accessibilityTitle() == "OK" && button.accessibilityLabel() == "OK", "a button's title")
    check((button.accessibilityChildren() as? [NSObject])?.first === button.cell, "a control's cell is its child")
    check((button.cell as? NSButtonCell)?.accessibilityTitle() == "OK", "a button cell's title")
    check(button.accessibilityParent() == nil && button.cell?.accessibilityParent() == nil, "nothing is above a view in no window")
    check(actions(button.cell!) == ["AXPress"] && actions(button).isEmpty, "a button cell can be pressed")

    let container = NSView()
    container.addSubview(NSView())
    container.addSubview(button)
    check((container.accessibilityChildren() as? [NSObject])?.map { $0 === button.cell } == [true],
          "a view's children are the elements under it")

    let checkbox = NSButton()
    checkbox.setButtonType(.switch)
    check(!(checkbox.cell as! NSButtonCell).accessibilityPerformPress() && checkbox.state == NSControl.StateValue.on
          && (checkbox.cell?.accessibilityValue() as? NSNumber) == 1, "pressing a check box turns it on and answers no")

    let slider = NSSlider()
    slider.minValue = 0
    slider.maxValue = 100
    slider.doubleValue = 50
    let sliderCell = slider.cell as! NSSliderCell
    check((sliderCell.accessibilityValue() as? NSNumber) == 50 && (sliderCell.accessibilityMaxValue() as? NSNumber) == 100
          && (sliderCell.accessibilityMinValue() as? NSNumber) == 0 && sliderCell.accessibilityOrientation() == .horizontal,
          "a slider's values")
    check(actions(sliderCell) == ["AXIncrement", "AXDecrement"], "a slider steps")
    check(!sliderCell.accessibilityPerformIncrement() && slider.doubleValue == 55, "a step is a twentieth of the range")
    check(!sliderCell.accessibilityPerformDecrement() && slider.doubleValue == 50, "and goes back down")

    let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 200, height: 60))
    field.stringValue = "ab\ncd\n"
    let fieldCell = field.cell as! NSTextFieldCell
    check(role(fieldCell) == "AXTextField" && actions(fieldCell) == ["AXShowMenu", "AXConfirm"], "a text field's cell")
    check(fieldCell.accessibilityValue() as? String == "ab\ncd\n" && fieldCell.accessibilityNumberOfCharacters() == 6
          && fieldCell.accessibilityVisibleCharacterRange() == NSRange(location: 0, length: 6), "a text field's text")
    check(fieldCell.accessibilityLine(for: 4) == 1 && fieldCell.accessibilityLine(for: 6) == 0
          && fieldCell.accessibilityLine(for: -1) == 0, "the line of an index")
    check(fieldCell.accessibilityRange(forLine: 1) == NSRange(location: 3, length: 3)
          && fieldCell.accessibilityRange(forLine: 2) == NSRange(location: 0, length: 0), "the characters of a line")
    check(fieldCell.accessibilityString(for: NSRange(location: 5, length: 3)) == nil
          && fieldCell.accessibilityRange(for: 9) == NSRange(location: 0, length: 0), "text past the end")
    check(fieldCell.accessibilityAttributedString(for: NSRange(location: 0, length: 2))?.string == "ab"
          && fieldCell.accessibilityStyleRange(for: 1) == NSRange(location: 0, length: 6), "styled text")
    let staticCell = NSTextFieldCell(textCell: "ab\ncd\nef")
    check(staticCell.accessibilityString(for: NSRange(location: 1, length: 3)) == "b\nc"
          && staticCell.accessibilityRange(for: 2) == NSRange(location: 2, length: 1)
          && staticCell.accessibilityLine(for: 4) == 0 && staticCell.accessibilityRange(forLine: 1) == NSRange(location: 0, length: 0),
          "static text answers for characters but not lines")
    let labelled = NSView()
    labelled.setAccessibilityValue("hello\nworld")
    check(labelled.accessibilityString(for: NSRange(location: 0, length: 3)) == nil && labelled.accessibilityLine(for: 7) == 0,
          "a view does not answer for text")
    check(labelled.accessibilityLayoutPoint(forScreenPoint: NSPoint(x: 3, y: 4)) == .zero, "a view is no layout area")
    check(!labelled.accessibilityPerformPress() && labelled.isAccessibilitySelectorAllowed(#selector(NSView.accessibilityLabel)),
          "a view does nothing when pressed")

    let menu = NSMenu(title: "M")
    let item = menu.addItem(withTitle: "It", action: nil, keyEquivalent: "k")
    check((menu.accessibilityChildren() as? [NSMenuItem]) == [item] && item.accessibilityParent() as? NSMenu === menu,
          "a menu's items")
    check(menu.accessibilityParent() as? NSApplication === NSApplication.shared, "a menu belongs to the application")
    check(item.accessibilityTitle() == "It" && item.accessibilityLabel() == "It" && !item.isAccessibilityEnabled(),
          "an item without an action")
    check(actions(menu) == ["AXCancel"] && actions(item) == ["AXCancel", "AXPress", "AXPick"], "a menu's actions")
    check(!item.accessibilityPerformPress() && !item.accessibilityPerformPick() && !menu.accessibilityPerformCancel(),
          "acting on a menu answers no")

    let told = NSButtonCell()
    told.setAccessibilityTitle("Mine")
    told.setAccessibilityRole(NSAccessibility.Role(rawValue: "AXGroup"))
    check(told.accessibilityTitle() == "Mine" && role(told) == "AXGroup", "what an object is told wins")

    checkRaises("accessibility-bad-argument", "NSAccessibilityException", "a bad argument raises") {
        let raise = unsafeBitCast(dlsym(UnsafeMutableRawPointer(bitPattern: -2), "NSAccessibilityRaiseBadArgumentException")!,
                                  to: (@convention(c) (AnyObject?, NSString?, AnyObject?) -> Void).self)
        raise(NSView(), "AXValue", 5 as NSNumber)
    }

    let search = NSAccessibilityCustomRotor.SearchParameters()
    check(search.currentItem == nil && search.searchDirection == .previous && search.value(forKey: "filterString") == nil,
          "a new rotor search")
    let rotor = NSAccessibilityCustomRotor(rotorType: .heading, itemSearchDelegate: RotorSearcher())
    check(rotor.label == "Heading" && rotor.type == .heading, "a standard rotor's label")
    var ran = false
    let custom = NSAccessibilityCustomAction(name: "Do") { ran = true; return true }
    check(custom.name == "Do" && custom.handler?() == true && ran && custom.target == nil, "a custom action runs its block")

    check(NSColor.black.accessibilityName == "black" && NSColor.white.accessibilityName == "white"
          && NSColor(white: 0.5, alpha: 1).accessibilityName == "gray" && NSColor.clear.accessibilityName == "transparent",
          "the names of greys")
    check(NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1).accessibilityName == "dark red"
          && NSColor(hue: 240.0 / 360, saturation: 1, brightness: 1, alpha: 1).accessibilityName == "very dark blue",
          "the names of colours")
}

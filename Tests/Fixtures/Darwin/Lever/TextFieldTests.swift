import AppKit
import Foundation

// Text fields and their cell, and editing through the window's field editor.
// Values marked QUIRK were read from the system's AppKit (macOS 27.0.1)
// through its public API.

private final class FactoryTextField: NSTextField {
    var marker = 731
}

final class FieldDelegate: NSObject, NSTextFieldDelegate {
    var log: [String] = []
    var valid = true
    var validated: [String] = []
    var takesCommands = false
    func controlTextDidBeginEditing(_ obj: Notification) { log.append(obj.userInfo?["NSFieldEditor"] is NSText ? "begin" : "begin without editor") }
    func controlTextDidChange(_ obj: Notification) { log.append("change") }
    func controlTextDidEndEditing(_ obj: Notification) { log.append("end \((obj.userInfo?["NSTextMovement"] as? Int) ?? -1)") }
    func control(_ control: NSControl, isValidObject obj: Any?) -> Bool { log.append("valid"); validated.append(obj as? String ?? "?"); return valid }
    func control(_ control: NSControl, textShouldEndEditing fieldEditor: NSText) -> Bool { log.append("shouldEnd"); return true }
    func control(_ control: NSControl, textShouldBeginEditing fieldEditor: NSText) -> Bool { log.append("shouldBegin"); return true }
    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        log.append("cmd \(NSStringFromSelector(commandSelector))")
        return takesCommands
    }
}

final class EditorWindowDelegate: NSObject, NSWindowDelegate {
    let editor = NSTextView()
    var asked: [Any?] = []
    func windowWillReturnFieldEditor(_ sender: NSWindow, to client: Any?) -> Any? { asked.append(client); return client is NSSecureTextField ? nil : editor }
}

/// Sends a key to the window's first responder, as the window does with a key event.
private func press(_ window: NSWindow, _ characters: String, flags: NSEvent.ModifierFlags = []) {
    (window.firstResponder as NSResponder?)?.keyDown(with: keyDown(characters, flags: flags))
}

func runTextFieldTests() {
    _ = NSApplication.shared

    // Cell
    let cell = NSTextFieldCell()
    check(cell.type == .textCellType && cell.stringValue == "Field", "QUIRK: a text field cell holds Field")
    check(!cell.isEditable && !cell.isSelectable && !cell.isBordered && !cell.isBezeled && !cell.drawsBackground, "cell flags are off")
    check(cell.textColor == NSColor.controlTextColor && cell.backgroundColor == NSColor.textBackgroundColor, "cell colors")
    check(cell.font?.pointSize == 13 && cell.placeholderString == nil && cell.alignment == .left && cell.wraps && !cell.isScrollable && cell.bezelStyle == .squareBezel, "cell settings")
    check(cell.sendAction(on: []) == 4, "cell sends on mouse up")
    check(!cell.startTracking(at: .zero, in: NSView()) && !cell.continueTracking(last: .zero, current: .zero, in: NSView()), "cell does not track")
    cell.placeholderString = "type"
    check(cell.placeholderString == "type", "placeholder")

    // Field defaults
    let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 100, height: 20))
    check(field.isEditable && field.isSelectable && field.isBezeled && !field.isBordered && field.drawsBackground, "field defaults")
    check(field.frame == NSRect(x: 0, y: 0, width: 100, height: 20) && field.tag == 0 && !field.isContinuous && field.acceptsFirstResponder, "field frame, tag, focus")
    check(field.alignment == .left && field.lineBreakMode == .byWordWrapping && field.cell?.wraps == true && field.cell?.isScrollable == false, "field text settings")
    check(field.maximumNumberOfLines == 0 && field.preferredMaxLayoutWidth == 0 && field.delegate == nil && field.bezelStyle == .squareBezel, "field misc")
    check(field.textColor == NSColor.controlTextColor && field.backgroundColor == NSColor.textBackgroundColor && field.font?.pointSize == 13, "field colors and font")
    check(field.cell is NSTextFieldCell && field.cell?.sendsActionOnEndEditing == false, "field cell")
    check(field.stringValue == "", "QUIRK: a field made in code is empty")
    // Factories
    // Use the Objective-C result directly so Swift does not assume its
    // static type before we check that the subclass was initialized.
    for selector in ["labelWithString:", "wrappingLabelWithString:", "labelWithAttributedString:", "textFieldWithString:"] {
        let value: NSObject = selector == "labelWithAttributedString:" ? NSAttributedString(string: "hi") : NSString(string: "hi")
        let result = FactoryTextField.perform(NSSelectorFromString(selector), with: value)?.takeUnretainedValue() as? FactoryTextField
        check(result?.marker == 731 && result?.stringValue == "hi", "initialized subclass from \(selector)")
    }
    let label = NSTextField(labelWithString: "L")
    check(label.stringValue == "L" && !label.isEditable && !label.isSelectable && !label.isBezeled && !label.isBordered && !label.drawsBackground, "QUIRK: label flags")
    check(label.alignment == .natural && label.lineBreakMode == .byClipping && label.cell?.wraps == false && label.textColor == NSColor.labelColor, "QUIRK: label text settings")
    check(!label.acceptsFirstResponder, "a label does not take focus")
    let wrapping = NSTextField(wrappingLabelWithString: "W")
    check(wrapping.isSelectable && !wrapping.isEditable && wrapping.lineBreakMode == .byWordWrapping && wrapping.cell?.wraps == true && wrapping.alignment == .natural, "QUIRK: a wrapping label is selectable")
    check(!wrapping.acceptsFirstResponder, "QUIRK: a selectable label does not take focus here")
    let made = NSTextField(string: "S")
    check(made.isEditable && made.isSelectable && made.isBezeled && made.alignment == .natural && made.lineBreakMode == .byClipping && made.cell?.wraps == false && made.cell?.isScrollable == true && made.cell?.sendsActionOnEndEditing == true, "QUIRK: a string field")
    // Flags
    let flags = NSTextField()
    flags.isEditable = false
    check(!flags.isEditable, "uneditable")
    flags.isSelectable = false
    flags.isEditable = true
    check(flags.isSelectable, "editable makes it selectable")
    flags.isEnabled = false
    check(!flags.acceptsFirstResponder, "disabled takes no focus")
    flags.isEnabled = true
    flags.isBordered = false
    check(!flags.isBordered && !flags.isBezeled, "QUIRK: unsetting the border removes the bezel too")
    flags.isBezeled = true
    check(flags.isBezeled && !flags.isBordered, "a bezel removes the border")
    flags.isBordered = true
    check(flags.isBordered && !flags.isBezeled, "a border removes the bezel")
    flags.placeholderString = "p"
    flags.isEditable = false
    check(flags.placeholderString == "p", "the placeholder is kept")
    flags.intValue = 5
    check(flags.stringValue == "5", "numbers show as text")
    flags.font = NSFont.boldSystemFont(ofSize: 20)
    check((flags.cell?.font?.pointSize ?? 0) == 20, "the font is the cell's")
    flags.textColor = .red
    check(flags.textColor == .red, "text color")
    flags.selectText(nil)
    check(flags.currentEditor() == nil, "no window, no editing")

    // The field editor
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 200), styleMask: [.titled], backing: .buffered, defer: true)
    check(window.fieldEditor(false, for: nil) == nil, "QUIRK: no field editor before one is asked for")
    let edit = NSTextField(frame: NSRect(x: 10, y: 10, width: 100, height: 22))
    let other = NSTextField(frame: NSRect(x: 10, y: 50, width: 100, height: 22))
    window.contentView?.addSubview(edit)
    window.contentView?.addSubview(other)
    let delegate = FieldDelegate()
    let log = ActionLog()
    edit.delegate = delegate
    edit.target = log
    edit.action = #selector(ActionLog.fire(_:))
    edit.stringValue = "abc"
    var names: [String] = []
    let center = NotificationCenter.default
    let tokens = ["NSControlTextDidBeginEditingNotification", "NSControlTextDidChangeNotification", "NSControlTextDidEndEditingNotification"].map { name in
        center.addObserver(forName: Notification.Name(name), object: edit, queue: nil) { _ in
            names.append(name.replacingOccurrences(of: "NSControlTextDid", with: "").replacingOccurrences(of: "Notification", with: ""))
        }
    }
    check(window.makeFirstResponder(edit) && edit.currentEditor() != nil, "becoming first responder starts editing")
    guard let editor = window.firstResponder as? NSTextView else { check(false, "QUIRK: the field editor is the first responder"); return }
    check(editor.isFieldEditor && editor.delegate === edit && edit.currentEditor() === editor && window.fieldEditor(false, for: edit) === editor, "QUIRK: the field editor is a text view whose delegate is the field")
    check(editor.string == "abc" && editor.selectedRange == NSRange(location: 0, length: 3) && edit.currentEditor()?.selectedRange == NSRange(location: 0, length: 3), "the editor holds the text, all selected")
    check(!editor.isRichText && !editor.importsGraphics && editor.allowsUndo && !editor.drawsBackground && editor.isVerticallyResizable && !editor.isHorizontallyResizable, "QUIRK: the field editor's settings")
    check(editor.maxSize == NSSize(width: 40000, height: 40000) && editor.font == edit.font && editor.alignment == .left, "QUIRK: the field editor's size limit, font and alignment")
    check(editor.superview != nil && editor.frame == NSRect(x: 4, y: 3, width: 92, height: 16) && editor.minSize == NSSize(width: 92, height: 16), "QUIRK: the editor covers the text area inside the bezel")
    press(window, "x")
    check(edit.stringValue == "x" && editor.string == "x", "QUIRK: typing replaces the selection and the value follows")
    press(window, "y")
    check(edit.stringValue == "xy" && edit.currentEditor()?.selectedRange == NSRange(location: 2, length: 0), "typing appends")
    check(delegate.log == ["shouldBegin", "begin", "change", "change"] && names == ["BeginEditing", "Change", "Change"], "QUIRK: the delegate may refuse, then begin once, then a change each time")
    press(window, "\u{7f}")
    check(edit.stringValue == "x", "delete removes a character")
    delegate.log = []
    names = []
    press(window, "\r")
    check(delegate.log == ["cmd insertNewline:", "valid", "shouldEnd", "end 16"] && names == ["EndEditing"], "QUIRK: return asks validity, then ends editing with movement 16")
    check(delegate.validated == ["x"], "QUIRK: the edited string is validated")
    check(log.senders.count == 1 && log.senders[0] as AnyObject === edit, "QUIRK: return sends the action from the field")
    check(window.firstResponder === editor && edit.currentEditor()?.selectedRange == NSRange(location: 0, length: 1), "QUIRK: after return the field edits again with all selected")
    delegate.log = []
    press(window, "\r")
    check(delegate.log == ["cmd insertNewline:", "end 16"] && log.senders.count == 2, "QUIRK: return with no change only ends editing, and still sends the action")
    delegate.log = []
    names = []
    check(window.makeFirstResponder(nil) && edit.currentEditor() == nil && window.firstResponder === window, "resigning ends editing")
    check(delegate.log == ["end 0"] && names == ["EndEditing"], "QUIRK: ending without a change announces only the end")
    check(editor.superview == nil && editor.string == "" && editor.delegate == nil, "QUIRK: the editor leaves the field and is emptied")
    // A change, then the focus moves away
    delegate.log = []
    _ = window.makeFirstResponder(edit)
    press(window, "z")
    delegate.log = []
    check(window.makeFirstResponder(other) && window.firstResponder === editor && editor.delegate === other, "QUIRK: one editor serves every field")
    check(delegate.log == ["valid", "shouldEnd", "end 0"] && log.senders.count == 2, "QUIRK: after a change, validity and the end are asked; no action unless the cell asks for it")
    _ = window.makeFirstResponder(nil)
    // An invalid value keeps the focus
    _ = window.makeFirstResponder(edit)
    press(window, "q")
    delegate.valid = false
    delegate.log = []
    check(!window.makeFirstResponder(other) && edit.currentEditor() != nil && window.firstResponder === editor, "QUIRK: an invalid value keeps the focus")
    press(window, "\r")
    check(edit.currentEditor() != nil && delegate.log.last == "valid" && log.senders.count == 2, "QUIRK: return with an invalid value neither ends editing nor sends the action")
    delegate.valid = true
    // Action on end editing
    edit.cell?.sendsActionOnEndEditing = true
    check(window.makeFirstResponder(other), "valid now")
    check(log.senders.count == 3, "the action goes out at the end of editing after a change when the cell asks for it")
    _ = window.makeFirstResponder(nil)
    edit.cell?.sendsActionOnEndEditing = false
    // Tab with no key view loop
    _ = window.makeFirstResponder(edit)
    press(window, "w")
    delegate.log = []
    press(window, "\t")
    check(delegate.log == ["cmd insertTab:", "valid", "shouldEnd", "end 17"] && edit.currentEditor() != nil && log.senders.count == 3, "QUIRK: tab ends editing with movement 17, and with no next key view the field edits again")
    // The delegate may take a command
    delegate.takesCommands = true
    delegate.log = []
    press(window, "\r")
    check(delegate.log == ["cmd insertNewline:"] && edit.currentEditor() != nil, "a command the delegate takes does nothing more")
    delegate.takesCommands = false
    // Abort
    _ = window.makeFirstResponder(nil)
    check(!edit.abortEditing(), "QUIRK: aborting when not editing answers false")
    let before = edit.stringValue
    _ = window.makeFirstResponder(edit)
    press(window, "k")
    delegate.log = []
    check(edit.abortEditing() && edit.currentEditor() == nil && edit.stringValue == before && window.firstResponder === window, "QUIRK: abort puts the text back and the window takes the focus")
    check(delegate.log.isEmpty, "QUIRK: aborting tells no one")
    // endEditingFor:
    _ = window.makeFirstResponder(edit)
    press(window, "m")
    delegate.valid = false
    delegate.log = []
    window.endEditing(for: edit)
    check(delegate.log == ["end 0"] && window.firstResponder === window && edit.stringValue == "m", "QUIRK: endEditingFor: ends editing without asking and keeps the value")
    delegate.valid = true
    // validateEditing
    _ = window.makeFirstResponder(edit)
    editor.string = "typed"
    edit.validateEditing()
    check(edit.stringValue == "typed", "validateEditing takes the editor's text")
    _ = window.makeFirstResponder(nil)
    // A cell edits with the editor directly
    let direct = window.fieldEditor(true, for: nil)!
    let directCell = NSTextFieldCell(textCell: "cell")
    directCell.isEditable = true
    directCell.edit(withFrame: NSRect(x: 0, y: 0, width: 80, height: 20), in: window.contentView!, editor: direct, delegate: nil, event: nil)
    check(window.firstResponder === direct && direct.string == "cell" && direct.selectedRange == NSRange(location: 0, length: 0), "QUIRK: a cell edits with the insertion point at the start")
    directCell.endEditing(direct)
    check(direct.superview == nil && direct.string == "", "the cell ends editing: the editor leaves and is emptied")
    _ = window.makeFirstResponder(nil)
    // setUpFieldEditorAttributes:
    let setUp = NSTextView()
    let plainCell = NSTextFieldCell(textCell: "x")
    check(plainCell.setUpFieldEditorAttributes(setUp) === setUp && !setUp.isRichText && !setUp.drawsBackground && setUp.textColor == NSColor.controlTextColor, "QUIRK: setting up the editor")
    check(setUp.isEditable && setUp.isSelectable, "QUIRK: setting up leaves the editor editable")
    // The editor's frame by border
    let bordered = NSTextField(frame: NSRect(x: 10, y: 90, width: 100, height: 22))
    bordered.isBordered = true
    let tall = NSTextField(frame: NSRect(x: 10, y: 120, width: 150, height: 40))
    let bare = NSTextField(frame: NSRect(x: 10, y: 170, width: 100, height: 22))
    bare.isBezeled = false
    bare.isBordered = false
    for (field, expected) in [(bordered, NSRect(x: 2, y: 3, width: 96, height: 17)), (tall, NSRect(x: 4, y: 4, width: 142, height: 32)), (bare, NSRect(x: 0, y: 0, width: 100, height: 22))] {
        window.contentView?.addSubview(field)
        _ = window.makeFirstResponder(field)
        check(field.currentEditor()?.frame == expected, "QUIRK: the editor's frame in a field of \(field.frame.size)")
        _ = window.makeFirstResponder(nil)
    }
    // The window's delegate may give its own editor
    let windowDelegate = EditorWindowDelegate()
    window.delegate = windowDelegate
    check(window.fieldEditor(true, for: edit) === windowDelegate.editor && windowDelegate.asked.first as AnyObject? === edit, "the window's delegate gives the editor")
    window.delegate = nil
    // Not editable: no editing
    other.isEditable = false
    check(!window.makeFirstResponder(other), "an uneditable field refuses focus")
    for token in tokens { center.removeObserver(token) }
    // Non-printing keys and command keys do not change the text
    let typing = NSTextField()
    window.contentView?.addSubview(typing)
    typing.stringValue = "a"
    _ = window.makeFirstResponder(typing)
    press(window, "\u{F700}")
    press(window, "b", flags: .command)
    check(typing.stringValue == "a", "command and function keys leave the text alone")
    _ = window.makeFirstResponder(nil)

    // Secure fields
    check(NSSecureTextField.cellClass == NSSecureTextFieldCell.self, "QUIRK: a secure field's cell class")
    let secure = NSSecureTextField(frame: NSRect(x: 10, y: 10, width: 100, height: 22))
    guard let secureCell = secure.cell as? NSSecureTextFieldCell else { check(false, "a secure field makes a secure cell"); return }
    check(secureCell.echosBullets && secure.isEditable && secure.stringValue == "", "QUIRK: a secure field echoes bullets and is editable")
    let looseCell = NSSecureTextFieldCell(textCell: "pw")
    check(looseCell.echosBullets && !looseCell.isEditable, "QUIRK: a secure cell of its own")
    looseCell.echosBullets = false
    check(!looseCell.echosBullets, "echoing bullets can be turned off")
    window.contentView?.addSubview(secure)
    secure.stringValue = "pw"
    _ = window.makeFirstResponder(secure)
    let shared = window.fieldEditor(false, for: nil)
    guard let secureEditor = window.firstResponder as? NSTextView else { check(false, "the secure editor is the first responder"); return }
    check(secureEditor.isFieldEditor && secureEditor !== shared && window.fieldEditor(false, for: secure) === secureEditor, "QUIRK: a secure field has an editor of its own")
    check(secureEditor.string == "pw" && secureEditor.allowsUndo && !secureEditor.isRichText, "the secure editor holds the text")
    // The pasteboard is not written yet, so only the text is checked: the secure editor never reaches it.
    secureEditor.selectAll(nil)
    secureEditor.copy(nil)
    check(secureEditor.string == "pw", "QUIRK: the secure editor copies nothing")
    secureEditor.cut(nil)
    check(secureEditor.string == "" && secure.stringValue == "", "QUIRK: cut removes the text without copying it")
    _ = window.makeFirstResponder(nil)
    _ = window.makeFirstResponder(edit)
    check(window.firstResponder === shared, "a plain field goes back to the shared editor")
    _ = window.makeFirstResponder(nil)
}

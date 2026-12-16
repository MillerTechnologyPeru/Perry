import CPerryGeometry
import PerryObjCInterop

// UITextField: one line of text, or its placeholder, drawn inside its
// border style. A tap makes it first responder, and then what is typed in
// the live view goes into it (Keyboard), through its delegate as on iOS:
// it is asked before editing begins, before each change and on Return.

final class TextFieldState: ObjectState {
    var text: String?
    var attributedText: NSObject?
    var placeholder: String?
    var attributedPlaceholder: NSObject?
    var font: UIFont?
    var textColor: UIColor?
    /// NSTextAlignment: natural 4.
    var textAlignment = 4
    /// UITextBorderStyle: none 0, line 1, bezel 2, rounded rect 3.
    var borderStyle = 0
    /// Images drawn stretched over the bounds, in place of the border.
    var background: UIImage?
    var disabledBackground: UIImage?
    var clearButtonMode = 0
    /// The button apps reach by key to restyle; made when first asked for.
    var clearButton: UIButton?
    /// Not retained, and nil once the delegate is gone: a field outlives the
    /// delegate of a screen that was taken away, and still resigns.
    let delegate = WeakObject()
    var leftView: UIView?
    var rightView: UIView?
    var leftViewMode = 0
    var rightViewMode = 0
    var inputView: UIView?
    var inputAccessoryView: UIView?
    var secure = false
    var keyboardType = 0
    var returnKeyType = 0
    var autocapitalizationType = 2
    var autocorrectionType = 0
    var spellCheckingType = 0
    var smartQuotesType = 0
    var smartDashesType = 0
    var smartInsertDeleteType = 0
    var keyboardAppearance = 0
    var enablesReturnKeyAutomatically = false
    var textContentType: String?
    var passwordRules: NSObject?
    var inlinePredictionType = 0
    var clearsOnBeginEditing = false
    var adjustsFontSizeToFitWidth = false
    var minimumFontSize: CGFloat = 0
    var editing = false
    /// The whole text is selected: typing replaces it.
    var allSelected = false
    /// Whether UITextField's own -drawRect: ran in the layer's drawing: a
    /// subclass's that does not call it draws the field's background and
    /// border itself, and the text is still drawn.
    var drewContent = false
}

@ObjCClass("UITextField")
open class UITextField: UIControl {
    static let fieldStates = StateTable<TextFieldState>()
    var field: TextFieldState { UITextField.fieldStates[objcObject] }

    @ObjCMethod("initWithCoder:")
    override func initialize(coder: NSObject) -> Self {
        _ = super.initialize(coder: coder)
        let decoded = Coder(coder: coder)
        let field = field
        field.text = decoded.string("UIText")
        field.placeholder = decoded.string("UIPlaceholder")
        field.font = decoded.object("UIFont")?.as(UIFont.self)
        field.textColor = decoded.object("UITextColor")?.as(UIColor.self)
        field.background = decoded.object("UIBackground")?.as(UIImage.self)
        field.disabledBackground = decoded.object("UIDisabledBackground")?.as(UIImage.self)
        if decoded.has("UITextAlignment") { field.textAlignment = decoded.integer("UITextAlignment") }
        field.borderStyle = decoded.integer("UIBorderStyle")
        field.clearButtonMode = decoded.integer("UIClearButtonMode")
        field.secure = decoded.bool("UISecureTextEntry")
        field.keyboardType = decoded.integer("UIKeyboardType")
        field.returnKeyType = decoded.integer("UIReturnKeyType")
        return self
    }

    @ObjCMethod("dealloc")
    override func dealloc() {
        UITextField.fieldStates.remove(objcObject)
        super.dealloc()
    }

    var font: UIFont { field.font ?? UIFont.systemFont(size: 17) }

    @ObjCMethod("text") func text() -> String? { field.text ?? "" }
    @ObjCMethod("setText:") func setText(_ text: String?) { field.text = text; field.attributedText = nil; setNeedsDisplay() }
    @ObjCMethod("attributedText") func attributedText() -> NSObject? { field.attributedText }
    @ObjCMethod("setAttributedText:") func setAttributedText(_ text: NSObject?) {
        field.attributedText = text
        field.text = text?.sendString()
        setNeedsDisplay()
    }
    @ObjCMethod("placeholder") func placeholder() -> String? { field.placeholder }
    @ObjCMethod("setPlaceholder:") func setPlaceholder(_ placeholder: String?) { field.placeholder = placeholder; setNeedsDisplay() }
    @ObjCMethod("attributedPlaceholder") func attributedPlaceholder() -> NSObject? { field.attributedPlaceholder }
    @ObjCMethod("setAttributedPlaceholder:") func setAttributedPlaceholder(_ placeholder: NSObject?) {
        field.attributedPlaceholder = placeholder
        field.placeholder = placeholder?.sendString()
        setNeedsDisplay()
    }
    @ObjCMethod("font") func fontObject() -> UIFont { font }
    @ObjCMethod("setFont:") func setFont(_ font: UIFont?) { field.font = font; setNeedsDisplay(); superviewNeedsLayout() }
    @ObjCMethod("textColor") func textColor() -> UIColor { field.textColor ?? UIColor.label() }
    @ObjCMethod("setTextColor:") func setTextColor(_ color: UIColor?) { field.textColor = color; setNeedsDisplay() }
    @ObjCMethod("textAlignment") func textAlignment() -> Int { AppTextAlignment.convert(field.textAlignment) }
    @ObjCMethod("setTextAlignment:") func setAppTextAlignment(_ alignment: Int) { setTextAlignment(AppTextAlignment.convert(alignment)) }
    func setTextAlignment(_ alignment: Int) { field.textAlignment = alignment; setNeedsDisplay() }
    @ObjCMethod("borderStyle") func borderStyle() -> Int { field.borderStyle }
    @ObjCMethod("background") func background() -> UIImage? { field.background }
    @ObjCMethod("setBackground:") func setBackground(_ image: UIImage?) { field.background = image; setNeedsDisplay() }
    @ObjCMethod("disabledBackground") func disabledBackground() -> UIImage? { field.disabledBackground }
    @ObjCMethod("setDisabledBackground:") func setDisabledBackground(_ image: UIImage?) { field.disabledBackground = image; setNeedsDisplay() }

    @ObjCMethod("setBorderStyle:") func setBorderStyle(_ style: Int) { field.borderStyle = style; setNeedsDisplay() }
    @ObjCMethod("clearButtonMode") func clearButtonMode() -> Int { field.clearButtonMode }
    @ObjCMethod("setClearButtonMode:") func setClearButtonMode(_ mode: Int) { field.clearButtonMode = mode }
    /// UIKit's clear button, which apps take with -valueForKey: ("clearButton"
    /// or "_clearButton") to give it their own image. Perry's fields draw
    /// none, so it stays out of the field.
    @ObjCMethod("clearButton")
    func clearButton() -> UIButton {
        if let button = field.clearButton { return button }
        let button = UIButton.button(UIButton.objCClass, type: 0).unsafeCast(to: UIButton.self)
        field.clearButton = button
        return button
    }

    @ObjCMethod("_clearButton") func privateClearButton() -> UIButton { clearButton() }
    @ObjCMethod("delegate") func delegate() -> NSObject? { field.delegate.object.map { NSObject($0) } }
    @ObjCMethod("setDelegate:") func setDelegate(_ delegate: NSObject?) { field.delegate.object = delegate?.objcObject }
    @ObjCMethod("leftView") func leftView() -> UIView? { field.leftView }
    @ObjCMethod("setLeftView:") func setLeftView(_ view: UIView?) {
        field.leftView?.removeFromSuperview()
        field.leftView = view
        if let view { addSubview(view) }
        setNeedsLayout()
    }
    @ObjCMethod("rightView") func rightView() -> UIView? { field.rightView }
    @ObjCMethod("setRightView:") func setRightView(_ view: UIView?) {
        field.rightView?.removeFromSuperview()
        field.rightView = view
        if let view { addSubview(view) }
        setNeedsLayout()
    }
    @ObjCMethod("leftViewMode") func leftViewMode() -> Int { field.leftViewMode }
    @ObjCMethod("setLeftViewMode:") func setLeftViewMode(_ mode: Int) { field.leftViewMode = mode }
    @ObjCMethod("rightViewMode") func rightViewMode() -> Int { field.rightViewMode }
    @ObjCMethod("setRightViewMode:") func setRightViewMode(_ mode: Int) { field.rightViewMode = mode }
    @ObjCMethod("inputView") func inputView() -> UIView? { field.inputView }
    @ObjCMethod("setInputView:") func setInputView(_ view: UIView?) { field.inputView = view }
    @ObjCMethod("inputAccessoryView") func inputAccessoryView() -> UIView? { field.inputAccessoryView }
    @ObjCMethod("setInputAccessoryView:") func setInputAccessoryView(_ view: UIView?) { field.inputAccessoryView = view }
    @ObjCMethod("isSecureTextEntry") func isSecureTextEntry() -> Bool { field.secure }
    @ObjCMethod("setSecureTextEntry:") func setSecureTextEntry(_ secure: Bool) { field.secure = secure; setNeedsDisplay() }
    @ObjCMethod("keyboardType") func keyboardType() -> Int { field.keyboardType }
    @ObjCMethod("setKeyboardType:") func setKeyboardType(_ type: Int) { field.keyboardType = type }
    @ObjCMethod("returnKeyType") func returnKeyType() -> Int { field.returnKeyType }
    @ObjCMethod("setReturnKeyType:") func setReturnKeyType(_ type: Int) { field.returnKeyType = type }
    @ObjCMethod("autocapitalizationType") func autocapitalizationType() -> Int { field.autocapitalizationType }
    @ObjCMethod("setAutocapitalizationType:") func setAutocapitalizationType(_ type: Int) { field.autocapitalizationType = type }
    @ObjCMethod("autocorrectionType") func autocorrectionType() -> Int { field.autocorrectionType }
    @ObjCMethod("setAutocorrectionType:") func setAutocorrectionType(_ type: Int) { field.autocorrectionType = type }
    @ObjCMethod("spellCheckingType") func spellCheckingType() -> Int { field.spellCheckingType }
    @ObjCMethod("setSpellCheckingType:") func setSpellCheckingType(_ type: Int) { field.spellCheckingType = type }
    @ObjCMethod("smartQuotesType") func smartQuotesType() -> Int { field.smartQuotesType }
    @ObjCMethod("setSmartQuotesType:") func setSmartQuotesType(_ type: Int) { field.smartQuotesType = type }
    @ObjCMethod("smartDashesType") func smartDashesType() -> Int { field.smartDashesType }
    @ObjCMethod("setSmartDashesType:") func setSmartDashesType(_ type: Int) { field.smartDashesType = type }
    @ObjCMethod("smartInsertDeleteType") func smartInsertDeleteType() -> Int { field.smartInsertDeleteType }
    @ObjCMethod("setSmartInsertDeleteType:") func setSmartInsertDeleteType(_ type: Int) { field.smartInsertDeleteType = type }
    @ObjCMethod("keyboardAppearance") func keyboardAppearance() -> Int { field.keyboardAppearance }
    @ObjCMethod("setKeyboardAppearance:") func setKeyboardAppearance(_ appearance: Int) { field.keyboardAppearance = appearance }
    @ObjCMethod("enablesReturnKeyAutomatically") func enablesReturnKeyAutomatically() -> Bool { field.enablesReturnKeyAutomatically }
    @ObjCMethod("setEnablesReturnKeyAutomatically:") func setEnablesReturnKeyAutomatically(_ enables: Bool) {
        field.enablesReturnKeyAutomatically = enables
    }
    @ObjCMethod("textContentType") func textContentType() -> String? { field.textContentType }
    @ObjCMethod("setTextContentType:") func setTextContentType(_ type: String?) { field.textContentType = type }
    @ObjCMethod("passwordRules") func passwordRules() -> NSObject? { field.passwordRules }
    @ObjCMethod("setPasswordRules:") func setPasswordRules(_ rules: NSObject?) { field.passwordRules = rules }
    @ObjCMethod("inlinePredictionType") func inlinePredictionType() -> Int { field.inlinePredictionType }
    @ObjCMethod("setInlinePredictionType:") func setInlinePredictionType(_ type: Int) { field.inlinePredictionType = type }
    @ObjCMethod("clearsOnBeginEditing") func clearsOnBeginEditing() -> Bool { field.clearsOnBeginEditing }
    @ObjCMethod("setClearsOnBeginEditing:") func setClearsOnBeginEditing(_ clears: Bool) { field.clearsOnBeginEditing = clears }
    @ObjCMethod("adjustsFontSizeToFitWidth") func adjustsFontSizeToFitWidth() -> Bool { field.adjustsFontSizeToFitWidth }
    @ObjCMethod("setAdjustsFontSizeToFitWidth:") func setAdjustsFontSizeToFitWidth(_ adjusts: Bool) { field.adjustsFontSizeToFitWidth = adjusts }
    @ObjCMethod("minimumFontSize") func minimumFontSize() -> CGFloat { field.minimumFontSize }
    @ObjCMethod("setMinimumFontSize:") func setMinimumFontSize(_ size: CGFloat) { field.minimumFontSize = size }
    @ObjCMethod("isEditing") func isEditing() -> Bool { field.editing }

    // MARK: Editing

    private var fieldDelegate: NSObject? { field.delegate.object.map { NSObject($0) } }

    @ObjCMethod("canBecomeFirstResponder") override func canBecomeFirstResponder() -> Bool { control.enabled }
    @ObjCMethod("isFirstResponder") override func isFirstResponder() -> Bool { Keyboard.isFirstResponder(self) }

    @ObjCMethod("becomeFirstResponder")
    override func becomeFirstResponder() -> Bool {
        if Keyboard.isFirstResponder(self) { return true }
        guard control.enabled else { return false }
        let delegate = fieldDelegate
        if let delegate, delegate.responds(to: "textFieldShouldBeginEditing:"), !delegate.sendTextFieldShouldBeginEditing(self) {
            return false
        }
        // The field that was editing stops first.
        if let current = Keyboard.responder, !current.sendResignFirstResponder() { return false }
        if field.clearsOnBeginEditing { field.text = "" }
        field.editing = true
        Keyboard.focus(self)
        // An input view takes the keyboard's place while the field edits.
        if let input = field.inputView {
            input.as(UIDatePicker.self)?.picker.asInput = true
            InputViews.show(input, accessory: field.inputAccessoryView, withDone: false)
        }
        if let delegate, delegate.responds(to: "textFieldDidBeginEditing:") { delegate.sendTextFieldDidBeginEditing(self) }
        sendActions(for: 1 << 16)
        Application.post(MoreNotifications.UITextFieldTextDidBeginEditingNotification, object: self)
        setNeedsDisplay()
        return true
    }

    @ObjCMethod("resignFirstResponder")
    override func resignFirstResponder() -> Bool {
        guard Keyboard.isFirstResponder(self) else { return true }
        let delegate = fieldDelegate
        if let delegate, delegate.responds(to: "textFieldShouldEndEditing:"), !delegate.sendTextFieldShouldEndEditing(self) {
            return false
        }
        field.editing = false
        field.allSelected = false
        Keyboard.focus(nil)
        if field.inputView != nil { InputViews.hide() }
        if let delegate, delegate.responds(to: "textFieldDidEndEditing:") { delegate.sendTextFieldDidEndEditing(self) }
        sendActions(for: 1 << 18)
        Application.post(MoreNotifications.UITextFieldTextDidEndEditingNotification, object: self)
        setNeedsDisplay()
        return true
    }

    /// Replaces `range` (in UTF-16) of the text, if the delegate allows it.
    private func replace(location: Int, length: Int, with replacement: String) {
        let text = field.text ?? ""
        if let delegate = fieldDelegate, delegate.responds(to: "textField:shouldChangeCharactersInRange:replacementString:"),
           !delegate.sendTextField(self, shouldChangeCharactersIn: PerryRange(location: UInt(location), length: UInt(length)),
                                   replacementString: replacement) {
            return
        }
        var units = Array(text.utf16)
        units.replaceSubrange(location..<(location + length), with: Array(replacement.utf16))
        field.text = String(decoding: units, as: UTF16.self)
        field.attributedText = nil
        setNeedsDisplay()
        sendActions(for: 1 << 17)
        Application.post(MoreNotifications.UITextFieldTextDidChangeNotification, object: self)
    }

    /// Typing goes at the end, or replaces the selection; newlines do not
    /// belong in one line.
    func insert(_ text: String) {
        let line = text.filter { $0 != "\n" && $0 != "\r" }
        guard !line.isEmpty else { return }
        let count = (field.text ?? "").utf16.count
        if field.allSelected {
            field.allSelected = false
            replace(location: 0, length: count, with: line)
        } else {
            replace(location: count, length: 0, with: line)
        }
    }

    /// The selection, or else the last character (all its UTF-16 units).
    func deleteBackward() {
        let text = field.text ?? ""
        if field.allSelected {
            field.allSelected = false
            replace(location: 0, length: text.utf16.count, with: "")
            return
        }
        guard let last = text.last else { return }
        let length = String(last).utf16.count
        replace(location: text.utf16.count - length, length: length, with: "")
    }

    /// The delegate decides what Return does; editing-did-end-on-exit is sent.
    func returnKey() {
        if let delegate = fieldDelegate, delegate.responds(to: "textFieldShouldReturn:") {
            _ = delegate.sendTextFieldShouldReturn(self)
        }
        sendActions(for: 1 << 19)
    }

    // MARK: Selection and the pasteboard

    @ObjCMethod("selectAll:")
    override func selectAll(_ sender: NSObject?) {
        field.allSelected = !(field.text ?? "").isEmpty
        setNeedsDisplay()
    }

    @ObjCMethod("select:") override func select(_ sender: NSObject?) { selectAll(sender) }

    @ObjCMethod("copy:")
    override func copy(_ sender: NSObject?) {
        guard field.allSelected, !field.secure else { return }
        UIPasteboard.generalPasteboard().setString(field.text)
    }

    @ObjCMethod("cut:")
    override func cut(_ sender: NSObject?) {
        copy(sender)
        if field.allSelected { deleteBackward() }
    }

    @ObjCMethod("paste:")
    override func paste(_ sender: NSObject?) {
        if let text = UIPasteboard.generalPasteboard().string() { insert(text) }
    }

    @ObjCMethod("delete:") override func delete(_ sender: NSObject?) { if field.allSelected { deleteBackward() } }

    /// A tap begins editing.
    @ObjCMethod("touchesEnded:withEvent:")
    override func touchesEnded(_ touches: NSObject, with event: NSObject?) {
        super.touchesEnded(touches, with: event)
        _ = sendBecomeFirstResponder()
    }

    /// One line, with the border's insets.
    @ObjCMethod("intrinsicContentSize")
    func intrinsicContentSize() -> CGSize {
        let text = field.text.flatMap { $0.isEmpty ? nil : $0 } ?? field.placeholder ?? ""
        let size = Text.size(text, font: font)
        let inset: CGFloat = field.borderStyle == 0 ? 0 : 7
        return CGSize(width: size.width + inset * 2, height: max(size.height + 4, field.borderStyle == 3 ? 34 : size.height))
    }

    @ObjCMethod("sizeThatFits:")
    override func sizeThatFits(_ size: CGSize) -> CGSize { intrinsicContentSize() }

    /// The text's area: inside the border, between the side views.
    @ObjCMethod("textRectForBounds:")
    func textRect(forBounds bounds: CGRect) -> CGRect {
        let inset: CGFloat = field.borderStyle == 0 ? 0 : 7
        var rect = CGRect(x: bounds.minX + inset, y: bounds.minY, width: max(bounds.width - inset * 2, 0), height: bounds.height)
        if let left = field.leftView { rect.origin.x += left.state.bounds.width; rect.size.width -= left.state.bounds.width }
        if let right = field.rightView { rect.size.width -= right.state.bounds.width }
        return rect
    }

    @ObjCMethod("editingRectForBounds:") func editingRect(forBounds bounds: CGRect) -> CGRect { textRect(forBounds: bounds) }
    @ObjCMethod("placeholderRectForBounds:") func placeholderRect(forBounds bounds: CGRect) -> CGRect { textRect(forBounds: bounds) }

    @ObjCMethod("layoutSubviews")
    override func layoutSubviews() {
        super.layoutSubviews()
        let bounds = state.bounds
        if let left = field.leftView {
            let size = left.state.bounds.size
            left.sendSetFrame(CGRect(x: field.borderStyle == 0 ? 0 : 7, y: (bounds.height - size.height) / 2, width: size.width, height: size.height))
        }
        if let right = field.rightView {
            let size = right.state.bounds.size
            right.sendSetFrame(CGRect(x: bounds.width - size.width - (field.borderStyle == 0 ? 0 : 7), y: (bounds.height - size.height) / 2,
                                      width: size.width, height: size.height))
        }
    }

    /// The layer's content: -drawRect:, then the text if that did not draw it.
    /// Text is part of a field's drawing here, while on iOS a subclass that
    /// draws its own background (Disney's code boxes do) keeps its text.
    @ObjCMethod("drawLayer:inContext:")
    override func drawLayer(_ layer: CALayer, in context: UnsafeMutableRawPointer?) {
        guard let context else { return }
        field.drewContent = false
        super.drawLayer(layer, in: context)
        if !field.drewContent { Graphics.drawing(in: context) { drawText(in: state.bounds) } }
    }

    @ObjCMethod("drawRect:")
    override func draw(_ rect: CGRect) {
        guard let context = Graphics.current else { return }
        field.drewContent = true
        let bounds = state.bounds
        let enabled = UIControl.controlStates[objcObject].enabled
        if let image = (!enabled ? field.disabledBackground : nil) ?? field.background {
            // A background image replaces the border, as on iOS.
            image.draw(in: bounds)
        } else if field.borderStyle == 3 {
            let fill = UIColor.systemGray6()
            withExtendedLifetime(fill) {
                let path = CG.pathCreateMutable()
                defer { CG.release(path) }
                CG.pathAddRoundedRect(path, nil, bounds, 5, 5)
                CG.setFillColorWithColor(context, fill.state.makeCGColor())
                CG.addPath(context, path)
                CG.fillPath(context)
            }
        } else if field.borderStyle == 1 || field.borderStyle == 2 {
            let line = UIColor.separator()
            withExtendedLifetime(line) {
                CG.setStrokeColorWithColor(context, line.state.makeCGColor())
                CG.setLineWidth(context, Screen.pixel)
                let half = Screen.pixel / 2
                CG.strokeRect(context, CGRect(x: half, y: half, width: bounds.width - Screen.pixel, height: bounds.height - Screen.pixel))
            }
        }
        drawText(in: bounds)
    }

    /// The text, the placeholder and the caret.
    private func drawText(in bounds: CGRect) {
        guard let context = Graphics.current else { return }
        let area = textRect(forBounds: bounds)
        var shown = field.text ?? ""
        var color = textColor()
        if shown.isEmpty {
            shown = field.placeholder ?? ""
            color = UIColor.placeholderText()
        } else if field.secure {
            shown = String(repeating: "•", count: shown.count)
        }
        let editing = Keyboard.isFirstResponder(self)
        // Keep all digits visible in fixed-width numeric fields when the
        // fallback font has wider advances than the requested face.
        var font = self.font
        let numeric = field.textAlignment == 1 && shown.contains(":") && shown.allSatisfy { $0.isNumber || $0 == ":" }
        if area.width > 1 && (field.adjustsFontSizeToFitWidth || numeric) {
            let width = Text.width(shown, font: font)
            if width > area.width {
                let minimum = field.adjustsFontSizeToFitWidth ? field.minimumFontSize : font.pointSize() * 0.8
                font = font.withSize(max(1, minimum, font.pointSize() * (area.width - 1) / width))
            }
        }
        // The caret follows the text while editing.
        if editing {
            let typed = field.text ?? ""
            let caretX = typed.isEmpty ? area.minX : min(area.maxX, area.minX + Text.width(field.secure ? String(repeating: "•", count: typed.count) : typed,
                                                                                       font: font).rounded(.up) + 1)
            let tint = tintColor()
            withExtendedLifetime(tint) {
                CG.setFillColorWithColor(context, tint.state.makeCGColor())
                CG.fillRect(context, CGRect(x: caretX, y: area.midY - Text.lineHeight(font) / 2, width: 2, height: Text.lineHeight(font)))
            }
        }
        guard !shown.isEmpty else { return }
        let line = Text.truncated(shown, font: font, width: area.width)
        // The selection, behind the text.
        if editing && field.allSelected {
            let highlight = tintColor().withAlphaComponent(0.25)
            withExtendedLifetime(highlight) {
                CG.setFillColorWithColor(context, highlight.state.makeCGColor())
                CG.fillRect(context, CGRect(x: area.minX, y: area.midY - Text.lineHeight(font) / 2,
                                            width: min(area.width, Text.width(line, font: font).rounded(.up)), height: Text.lineHeight(font)))
            }
        }
        let width = Text.width(line, font: font).rounded(.up)
        let x: CGFloat
        switch field.textAlignment {
        case 1: x = area.midX - width / 2
        case 2: x = area.maxX - width
        default: x = area.minX
        }
        Text.draw(line, at: CGPoint(x: x, y: area.midY - Text.lineHeight(font) / 2), font: font, color: color)
    }
}

extension NSObject {
    @ObjCMethod("textFieldShouldBeginEditing:") func sendTextFieldShouldBeginEditing(_ field: UITextField) -> Bool
    @ObjCMethod("textFieldDidBeginEditing:") func sendTextFieldDidBeginEditing(_ field: UITextField)
    @ObjCMethod("textFieldShouldEndEditing:") func sendTextFieldShouldEndEditing(_ field: UITextField) -> Bool
    @ObjCMethod("textFieldDidEndEditing:") func sendTextFieldDidEndEditing(_ field: UITextField)
    @ObjCMethod("textField:shouldChangeCharactersInRange:replacementString:")
    func sendTextField(_ field: UITextField, shouldChangeCharactersIn range: PerryRange, replacementString string: String) -> Bool
    @ObjCMethod("textFieldShouldReturn:") func sendTextFieldShouldReturn(_ field: UITextField) -> Bool
}

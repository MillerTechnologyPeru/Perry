import Glibc
import PerryObjCInterop

// The keyboard: what is typed in the live view goes to the first
// responder that takes text: a text field, or a view adopting UIKeyInput
// (-insertText:, -deleteBackward). Return inserts a newline in such a view
// and ends editing in a field; Escape ends editing.

enum Keyboard {
    /// The first responder taking text, retained while it is.
    nonisolated(unsafe) private(set) static var responder: NSObject?

    static func isFirstResponder(_ object: NSObject) -> Bool { responder?.objcObject == object.objcObject }

    /// Makes `object` (or nobody) the one typing goes to.
    static func focus(_ object: NSObject?) {
        guard responder?.objcObject != object?.objcObject else { return }
        let previous = responder
        responder = object
        if let field = previous?.as(UITextField.self) { field.setNeedsDisplay() }
        Display.setTextInput(object != nil)
    }

    static func performKeyCommand(_ input: String, modifiers: Int) -> Bool {
        guard MainProgram.isMac else { return false }
        var visited: Set<UnsafeMutableRawPointer> = []
        var current = responder
        while let candidate = current, visited.insert(candidate.objcObject).inserted {
            if performKeyCommand(input, modifiers: modifiers, on: candidate) { return true }
            current = candidate.sendNextResponder()
        }
        if var controller = Windows.visible.last?.rootViewController() {
            while let presented = controller.presentedViewController() { controller = presented }
            if performKeyCommand(input, modifiers: modifiers, in: controller, visited: &visited) { return true }
        }
        if MainMenu.key(input, modifiers: modifiers) { return true }

        // WPE uses the Linux Select All binding. Let the page handle the
        // selection so it stays scoped to the focused editable element.
        guard input == "a", modifiers == 1 << 20 || modifiers == 1 << 18,
              let page = responder?.as(WKWebView.self)?.web.page
                ?? responder?.as(UIWebView.self)?.web.page else { return false }
        let key = Unicode.Scalar("a").value
        page.content.key(keysym: key, pressed: true, modifiers: .control)
        page.content.key(keysym: key, pressed: false, modifiers: .control)
        return true
    }

    private static func performKeyCommand(_ input: String, modifiers: Int, in controller: UIViewController,
                                          visited: inout Set<UnsafeMutableRawPointer>) -> Bool {
        guard visited.insert(controller.objcObject).inserted else { return false }
        let child = controller.as(UITabBarController.self)?.selectedController
            ?? controller.as(UINavigationController.self)?.topViewController()
            ?? controller.state.children.last { $0.state.view?.windowObject != nil && $0.state.view?.state.hidden == false }
        if let child, performKeyCommand(input, modifiers: modifiers, in: child, visited: &visited) { return true }
        return performKeyCommand(input, modifiers: modifiers, on: controller)
    }

    private static func performKeyCommand(_ input: String, modifiers: Int, on candidate: NSObject) -> Bool {
        guard let owner = candidate.as(UIResponder.self), let commands = owner.sendKeyCommands()?.as(NSArray.self) else { return false }
        for command in commands.elements.compactMap({ $0.as(UIKeyCommand.self) }) where command.matches(input, modifiers: modifiers) {
            guard command.attributes() & 5 == 0, let action = command.action(), owner.responds(to: action.name) else { continue }
            if owner.responds(to: "canPerformAction:withSender:"), !owner.menuCanPerform(action, sender: command) { continue }
            if Application.shared?.sendAction(action, to: owner, from: command, for: nil) == true { return true }
        }
        return false
    }

    static func insert(_ text: String) {
        guard let responder else { return }
        if let field = responder.as(UITextField.self) {
            field.insert(text)
        } else if responder.responds(to: "insertText:") {
            responder.sendInsertText(text)
        }
        Display.markDirty()
        Updates.schedule()
    }

    static func deleteBackward() {
        guard let responder else { return }
        if let field = responder.as(UITextField.self) {
            field.deleteBackward()
        } else if responder.responds(to: "deleteBackward") {
            responder.sendDeleteBackward()
        }
        Display.markDirty()
        Updates.schedule()
    }

    static func returnKey() {
        guard let responder else { return }
        if let field = responder.as(UITextField.self) {
            field.returnKey()
        } else {
            insert("\n")
        }
        Display.markDirty()
        Updates.schedule()
    }

    static func escape() {
        _ = responder?.sendResignFirstResponder()
        Display.markDirty()
        Updates.schedule()
    }
}

extension NSObject {
    @ObjCMethod("keyCommands") func sendKeyCommands() -> NSObject?
    @ObjCMethod("insertText:") func sendInsertText(_ text: String)
    @ObjCMethod("deleteBackward") func sendDeleteBackward()
    @ObjCMethod("becomeFirstResponder") func sendBecomeFirstResponder() -> Bool
    @ObjCMethod("resignFirstResponder") func sendResignFirstResponder() -> Bool
}

// MARK: - UIKeyCommand

@ObjCClass("UICommand")
open class UICommand: UIMenuElement {
    var commandAction: ObjCSelector?
    var commandPropertyList: NSObject?

    @ObjCMethod("init") public required override init() { super.init() }

    @ObjCClassMethod("commandWithTitle:image:action:propertyList:")
    static func make(title: String?, image: UIImage?, action: ObjCSelector?, propertyList: NSObject?) -> UICommand {
        let command = UICommand()
        command.configure(title: title, image: image, action: action, propertyList: propertyList)
        return command
    }

    func configure(title: String?, image: UIImage?, action: ObjCSelector?, propertyList: NSObject?) {
        element.title = title ?? ""
        element.image = image
        commandAction = action
        commandPropertyList = propertyList
    }

    @ObjCMethod("action") func action() -> ObjCSelector? { commandAction }
    @ObjCMethod("propertyList") func propertyList() -> NSObject? { commandPropertyList }
    @ObjCMethod("discoverabilityTitle") func discoverabilityTitle() -> String? { element.discoverabilityTitle }
    @ObjCMethod("setDiscoverabilityTitle:") func setDiscoverabilityTitle(_ title: String?) { element.discoverabilityTitle = title }
    @ObjCMethod("attributes") func attributes() -> UInt { element.attributes }
    @ObjCMethod("setAttributes:") func setAttributes(_ attributes: UInt) { element.attributes = attributes }
    @ObjCMethod("state") func state() -> Int { element.elementState }
    @ObjCMethod("setState:") func setState(_ state: Int) { element.elementState = state }
    @ObjCMethod("alternates") func alternates() -> NSObject { NSMutableArray.empty() }
}

@ObjCClass("UIKeyCommand")
open class UIKeyCommand: UICommand {
    private var keyInput: String?
    private var flags = 0
    private var priority = false
    private var automaticLocalization = true
    private var automaticMirroring = true

    @ObjCMethod("init") public required init() { super.init() }

    @ObjCClassMethod("keyCommandWithInput:modifierFlags:action:")
    static func make(input: String?, modifierFlags: Int, action: ObjCSelector?) -> UIKeyCommand {
        let command = UIKeyCommand()
        command.keyInput = input
        command.flags = modifierFlags
        command.commandAction = action
        return command
    }

    @ObjCClassMethod("keyCommandWithInput:modifierFlags:action:discoverabilityTitle:")
    static func make(input: String?, modifierFlags: Int, action: ObjCSelector?, discoverabilityTitle: String?) -> UIKeyCommand {
        let command = make(input: input, modifierFlags: modifierFlags, action: action)
        command.setDiscoverabilityTitle(discoverabilityTitle)
        return command
    }

    @ObjCClassMethod("commandWithTitle:image:action:input:modifierFlags:propertyList:")
    static func make(title: String?, image: UIImage?, action: ObjCSelector?, input: String?, modifierFlags: Int,
                     propertyList: NSObject?) -> UIKeyCommand {
        let command = make(input: input, modifierFlags: modifierFlags, action: action)
        command.configure(title: title, image: image, action: action, propertyList: propertyList)
        return command
    }

    func matches(_ input: String, modifiers: Int) -> Bool {
        guard keyInput?.lowercased() == input.lowercased() else { return false }
        let control = 1 << 18
        let command = 1 << 20
        return flags == modifiers || (modifiers & control != 0 && flags == ((modifiers & ~control) | command))
    }

    @ObjCMethod("allowsAutomaticLocalization") func allowsAutomaticLocalization() -> Bool { automaticLocalization }
    @ObjCMethod("setAllowsAutomaticLocalization:") func setAllowsAutomaticLocalization(_ allows: Bool) { automaticLocalization = allows }
    @ObjCMethod("allowsAutomaticMirroring") func allowsAutomaticMirroring() -> Bool { automaticMirroring }
    @ObjCMethod("setAllowsAutomaticMirroring:") func setAllowsAutomaticMirroring(_ allows: Bool) { automaticMirroring = allows }
    @ObjCMethod("input") func input() -> String? { keyInput }
    @ObjCMethod("modifierFlags") func modifierFlags() -> Int { flags }
    @ObjCMethod("wantsPriorityOverSystemBehavior") func wantsPriorityOverSystemBehavior() -> Bool { priority }
    @ObjCMethod("setWantsPriorityOverSystemBehavior:") func setWantsPriorityOverSystemBehavior(_ wants: Bool) { priority = wants }
}

// MARK: - UIPointerInteraction

final class PointerInteractionState {
    var delegate: UnsafeMutableRawPointer?
    var view: UnsafeMutableRawPointer?
    var enabled = true
}

/// A pointer interaction; there is no pointer, so it never asks its
/// delegate for regions or styles.
@ObjCClass("UIPointerInteraction")
open class UIPointerInteraction: NSObject {
    var pointer = PointerInteractionState()

    @ObjCMethod("initWithDelegate:")
    public required init(delegate: UnsafeMutableRawPointer?) {
        super.init()
        pointer.delegate = delegate
    }

    @ObjCMethod("delegate") func delegate() -> UnsafeMutableRawPointer? { pointer.delegate }
    @ObjCMethod("view") func view() -> UnsafeMutableRawPointer? { pointer.view }
    @ObjCMethod("willMoveToView:") func willMove(toView view: UnsafeMutableRawPointer?) {}
    @ObjCMethod("didMoveToView:") func didMove(toView view: UnsafeMutableRawPointer?) { pointer.view = view }
    @ObjCMethod("isEnabled") func isEnabled() -> Bool { pointer.enabled }
    @ObjCMethod("setEnabled:") func setEnabled(_ enabled: Bool) { pointer.enabled = enabled }
    @ObjCMethod("invalidate") func invalidate() {}
}

/// The keyboard's input mode: one, the language of the environment (LANG,
/// "en_US.UTF-8" as "en-US"), shared, as iOS gives a device's keyboards.
@ObjCClass("UITextInputMode")
open class UITextInputMode: NSObject {
    nonisolated(unsafe) static let current = NSObject(UITextInputMode.objCClass.pointer).newInstance()

    static let language: String = {
        let names: [String] = ["LC_ALL", "LC_MESSAGES", "LANG"]
        let values: [String] = names.compactMap { (name: String) -> String? in getenv(name).map { String(cString: $0) } }
        let value = values.first { !$0.isEmpty && $0 != "C" && $0 != "POSIX" } ?? "en_US"
        let name = value.split(separator: ".").first.map(String.init) ?? "en_US"
        return String(name.map { $0 == "_" ? "-" : $0 })
    }()

    @ObjCClassMethod("currentInputMode") static func currentInputMode() -> NSObject { current }
    @ObjCClassMethod("activeInputModes") static func activeInputModes() -> NSArray { NSMutableArray.of([current]) }
    @ObjCMethod("primaryLanguage") func primaryLanguage() -> String? { UITextInputMode.language }
}

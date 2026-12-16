import CPerryGeometry
import PerryObjCInterop

// Menus: actions, the menus holding them, and elements made later. A bar
// button item's menu is shown as an action sheet, one button an action, a
// check mark on those that are on, submenus' actions inline; a deferred
// element shows nothing here.

final class MenuElementState: ObjectState {
    var title = ""
    var subtitle: String?
    var image: UIImage?
    var selectedImage: UIImage?
    var identifier: String?
    var discoverabilityTitle: String?
    /// UIMenuElementAttributes: disabled 1, destructive 2, hidden 4.
    var attributes: UInt = 0
    /// UIMenuElementState: off 0, on 1, mixed 2.
    var elementState = 0
    var handler: ObjCBlock?
    /// UIMenuOptions: display inline 1, destructive 2, single selection 32.
    var options: UInt = 0
    var children: [NSObject] = []
    /// What an action is being performed for; not retained.
    var sender: UnsafeMutableRawPointer?
    var selectionObservers: [WeakObject] = []
}

@ObjCClass("UIMenuElement")
open class UIMenuElement: NSObject {
    static let states = StateTable<MenuElementState>()
    var element: MenuElementState { UIMenuElement.states[objcObject] }

    @ObjCMethod("dealloc")
    func dealloc() {
        UIMenuElement.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: UIMenuElement.objCClass.pointer)
    }

    static func make(_ cls: ObjCClass, _ body: (MenuElementState) -> Void) -> UIMenuElement {
        let made = cls.object.allocated().unsafeCast(to: UIMenuElement.self)
        body(made.element)
        return made
    }

    @ObjCMethod("title") func title() -> String { element.title }
    @ObjCMethod("setTitle:") func setTitle(_ title: String) { element.title = title }
    @ObjCMethod("subtitle") func subtitle() -> String? { element.subtitle }
    @ObjCMethod("setSubtitle:") func setSubtitle(_ subtitle: String?) { element.subtitle = subtitle }
    @ObjCMethod("image") func image() -> UIImage? { element.image }
    @ObjCMethod("setImage:") func setImage(_ image: UIImage?) { element.image = image }

    @ObjCMethod("copyWithZone:")
    func copy(zone: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer { ObjCRuntime.retain(objcObject)! }
}

@ObjCClass("UIAction")
open class UIAction: UIMenuElement {
    @ObjCClassMethod("actionWithHandler:")
    static func action(_ cls: ObjCClass, handler: ObjCBlock?) -> UIMenuElement {
        make(cls) { $0.handler = handler }
    }

    @ObjCClassMethod("actionWithTitle:image:identifier:handler:")
    static func action(_ cls: ObjCClass, title: String, image: UIImage?, identifier: String?, handler: ObjCBlock?) -> UIMenuElement {
        make(cls) { ($0.title, $0.image, $0.identifier, $0.handler) = (title, image, identifier, handler) }
    }

    /// The initializer Swift's UIAction(title:…handler:) is made by.
    @ObjCMethod("initWithPerryTitle:image:identifier:handler:")
    func initialize(title: String, image: UIImage?, identifier: String?, handler: ObjCBlock?) -> Self {
        let element = element
        (element.title, element.image, element.identifier, element.handler) = (title, image, identifier, handler)
        return self
    }

    @ObjCMethod("identifier") func identifier() -> String { element.identifier ?? "" }
    @ObjCMethod("discoverabilityTitle") func discoverabilityTitle() -> String? { element.discoverabilityTitle }
    @ObjCMethod("setDiscoverabilityTitle:") func setDiscoverabilityTitle(_ title: String?) { element.discoverabilityTitle = title }
    @ObjCMethod("selectedImage") func selectedImage() -> UIImage? { element.selectedImage }
    @ObjCMethod("setSelectedImage:") func setSelectedImage(_ image: UIImage?) { element.selectedImage = image }
    @ObjCMethod("attributes") func attributes() -> UInt { element.attributes }
    @ObjCMethod("setAttributes:") func setAttributes(_ attributes: UInt) { element.attributes = attributes }
    @ObjCMethod("state") func state() -> Int { element.elementState }
    @ObjCMethod("setState:")
    func setState(_ state: Int) {
        guard element.elementState != state else { return }
        element.elementState = state
        element.selectionObservers.removeAll { $0.object == nil }
        for observer in element.selectionObservers {
            guard let pointer = observer.object else { continue }
            NSObject(pointer).as(UIButton.self)?.setNeedsLayout()
        }
    }

    final func observeSelection(from button: UIButton, observing: Bool) {
        element.selectionObservers.removeAll { $0.object == nil || $0.object == button.objcObject }
        if observing { element.selectionObservers.append(WeakObject(button.objcObject)) }
    }
    @ObjCMethod("sender") func sender() -> NSObject? { element.sender.map { NSObject($0) } }

    /// Runs the action's handler, given the action, whose sender is the
    /// control it is performed for meanwhile.
    func perform(sender: NSObject? = nil) {
        let element = element
        guard let handler = element.handler else { return }
        element.sender = sender?.objcObject
        Blocks.call(handler, self)
        element.sender = nil
    }

    @ObjCMethod("performWithSender:target:") func perform(sender: NSObject?, target: NSObject?) { perform(sender: sender) }
}

@ObjCClass("UIMenu")
open class UIMenu: UIMenuElement {
    @ObjCClassMethod("menuWithChildren:")
    static func menu(_ cls: ObjCClass, children: NSArray) -> UIMenuElement { make(cls) { $0.children = children.elements } }

    @ObjCClassMethod("menuWithTitle:children:")
    static func menu(_ cls: ObjCClass, title: String, children: NSArray) -> UIMenuElement {
        make(cls) { ($0.title, $0.children) = (title, children.elements) }
    }

    @ObjCClassMethod("menuWithTitle:image:identifier:options:children:")
    static func menu(_ cls: ObjCClass, title: String, image: UIImage?, identifier: String?, options: UInt, children: NSArray) -> UIMenuElement {
        make(cls) { ($0.title, $0.image, $0.identifier, $0.options, $0.children) = (title, image, identifier, options, children.elements) }
    }

    /// The initializer Swift's UIMenu(title:…children:) is made by.
    @ObjCMethod("initWithPerryTitle:image:identifier:options:children:")
    func initialize(title: String, image: UIImage?, identifier: String?, options: UInt, children: NSArray) -> Self {
        let element = element
        (element.title, element.image, element.identifier, element.options, element.children) =
            (title, image, identifier, options, children.elements)
        return self
    }

    @ObjCMethod("identifier") func identifier() -> String {
        if let identifier = element.identifier { return identifier }
        let identifier = NSUUID.make().uuidString()
        element.identifier = identifier
        return identifier
    }
    @ObjCMethod("options") func options() -> UInt { element.options }
    @ObjCMethod("children") func children() -> NSObject { NSMutableArray.of(element.children) }

    @ObjCMethod("menuByReplacingChildren:")
    func replacingChildren(_ children: NSArray) -> UIMenuElement {
        let mine = element
        return UIMenuElement.make(UIMenu.objCClass) { state in
            (state.title, state.image, state.identifier, state.options) = (mine.title, mine.image, mine.identifier, mine.options)
            state.children = children.elements
        }
    }

    /// The menu's actions in order, its submenus' among them, leaving out
    /// hidden ones and deferred elements.
    var actions: [UIAction] {
        element.children.flatMap { child -> [UIAction] in
            if let menu = child.as(UIMenu.self) { return menu.actions }
            guard let action = child.as(UIAction.self), action.element.attributes & 4 == 0 else { return [] }
            return [action]
        }
    }
}

/// An element whose items a provider gives later. Its provider is never
/// asked here, so it shows nothing.
@ObjCClass("UIDeferredMenuElement")
open class UIDeferredMenuElement: UIMenuElement {
    @ObjCClassMethod("elementWithProvider:")
    static func element(_ cls: ObjCClass, provider: ObjCBlock?) -> UIMenuElement { make(cls) { $0.handler = provider } }

    @ObjCClassMethod("elementWithUncachedProvider:")
    static func uncachedElement(_ cls: ObjCClass, provider: ObjCBlock?) -> UIMenuElement { make(cls) { $0.handler = provider } }
}

// MARK: - Showing menus

/// What a menu sheet's button does: performs an action, or opens a
/// submenu's own sheet.
enum MenuEntry {
    case action(UIAction)
    case submenu(UIMenu)
}

extension UIMenu {
    /// The menu's entries in order: its actions, its inline submenus'
    /// entries among them, and its other submenus as entries of their own,
    /// leaving out hidden actions and deferred elements.
    var entries: [MenuEntry] {
        element.children.flatMap { child -> [MenuEntry] in
            if let menu = child.as(UIMenu.self) {
                return menu.element.options & 1 != 0 || menu.element.title.isEmpty ? menu.entries : [.submenu(menu)]
            }
            guard let action = child.as(UIAction.self), action.element.attributes & 4 == 0 else { return [] }
            return [.action(action)]
        }
    }
}

/// An action sheet of a menu's entries. Choosing an action dismisses the
/// sheet, and any it was opened from, and performs it; choosing a submenu
/// opens its sheet over this one, whose Cancel goes back.
@ObjCClass("_PerryMenuSheetController")
open class PerryMenuSheetController: UIAlertController {
    static func sheet(for menu: UIMenu, root: UnsafeMutableRawPointer? = nil) -> PerryMenuSheetController {
        sheet(for: menu, root: root, onSelect: nil)
    }

    static func sheet(for menu: UIMenu, root: UnsafeMutableRawPointer? = nil,
                      selected: UnsafeMutableRawPointer? = nil, onSelect: ((UIAction) -> Void)?) -> PerryMenuSheetController {
        let title = menu.element.title
        let sheet = UIAlertController.alert(objCClass, title: title.isEmpty ? nil : title, message: nil, preferredStyle: 0)
            .unsafeCast(to: PerryMenuSheetController.self)
        let entries = menu.entries
        for entry in entries {
            let button: UIAlertAction
            switch entry {
            case .action(let action):
                let check = (action.element.elementState == 1 || action.objcObject == selected) ? "\u{2713} " : ""
                let style = action.element.attributes & 2 != 0 ? 2 : 0
                button = UIAlertAction.action(UIAlertAction.objCClass, title: check + action.element.title, style: style, handler: nil)
                    .unsafeCast(to: UIAlertAction.self)
                button.state.enabled = action.element.attributes & 1 == 0
            case .submenu(let submenu):
                button = UIAlertAction.action(UIAlertAction.objCClass, title: submenu.element.title + " \u{203A}", style: 0, handler: nil)
                    .unsafeCast(to: UIAlertAction.self)
            }
            sheet.addAction(button)
        }
        sheet.addAction(UIAlertAction.action(UIAlertAction.objCClass, title: "Cancel", style: 1, handler: nil).unsafeCast(to: UIAlertAction.self))
        let state = PerryMenuSheetController.menus[sheet.objcObject]
        state.entries = entries
        state.root = root
        state.selected = selected.map(WeakObject.init)
        state.onSelect = onSelect
        return sheet
    }

    static let menus = StateTable<MenuSheetState>()

    @ObjCMethod("dealloc")
    override func dealloc() {
        PerryMenuSheetController.menus.remove(objcObject)
        super.dealloc()
    }

    @ObjCMethod("_perryChoose:")
    override func choose(_ sender: UIButton) {
        let index = sender.state.tag
        let state = PerryMenuSheetController.menus[objcObject]
        guard state.entries.indices.contains(index) else {
            // Cancel: this sheet closes, back to the one it opened from.
            dismiss(animated: true, completion: nil)
            return
        }
        switch state.entries[index] {
        case .action(let action):
            (state.root.map(UIViewController.wrap) ?? self).dismiss(animated: true, completion: nil)
            state.onSelect?(action)
            action.perform()
        case .submenu(let submenu):
            let sheet = PerryMenuSheetController.sheet(for: submenu, root: state.root ?? objcObject,
                                                       selected: state.selected?.object, onSelect: state.onSelect)
            present(sheet, animated: true, completion: nil)
        }
    }
}

final class MenuSheetState: ObjectState {
    var entries: [MenuEntry] = []
    /// The sheet the first of these was opened as; not retained, as it
    /// outlives the sheets it opens.
    var root: UnsafeMutableRawPointer?
    var onSelect: ((UIAction) -> Void)?
    var selected: WeakObject?
}

/// The menu tree a Catalyst application edits through UIMenuBuilder.
@ObjCClass("PerryMainMenuBuilder")
open class PerryMainMenuBuilder: NSObject {
    let root = PerryMainMenuBuilder.menu("", MenuIdentifiers.UIMenuRoot)

    @ObjCMethod("system")
    func system() -> UIMenuSystem { .main }

    private static func menu(_ title: String, _ identifier: String, children: [NSObject] = []) -> UIMenu {
        UIMenu.menu(UIMenu.objCClass, title: title, image: nil, identifier: identifier, options: 0,
                    children: NSMutableArray.of(children)).unsafeCast(to: UIMenu.self)
    }

    func installSystemMenus() {
        let close = UIKeyCommand.make(title: "Close Window", image: nil, action: ObjCSelector("_perryTerminate"),
                                      input: "w", modifierFlags: 1 << 20, propertyList: nil)
        root.element.children = [
            Self.menu("File", MenuIdentifiers.UIMenuFile, children: [
                Self.menu("", MenuIdentifiers.UIMenuClose, children: [close]),
            ]),
            Self.menu("Edit", MenuIdentifiers.UIMenuEdit, children: [
                Self.menu("", MenuIdentifiers.UIMenuStandardEdit),
            ]),
            Self.menu("View", MenuIdentifiers.UIMenuView),
            Self.menu("Window", MenuIdentifiers.UIMenuWindow),
            Self.menu("Help", MenuIdentifiers.UIMenuHelp),
        ]
    }

    private func locate(_ identifier: String, in parent: UIMenu) -> (UIMenu, Int)? {
        for (index, child) in parent.element.children.enumerated() {
            guard let submenu = child.as(UIMenu.self) else { continue }
            if submenu.identifier() == identifier { return (parent, index) }
            if let match = locate(identifier, in: submenu) { return match }
        }
        return nil
    }

    @ObjCMethod("menuForIdentifier:")
    func menu(for identifier: String) -> UIMenu? {
        if identifier == root.identifier() { return root }
        guard let (parent, index) = locate(identifier, in: root) else { return nil }
        return parent.element.children[index].as(UIMenu.self)
    }

    @ObjCMethod("removeMenuForIdentifier:")
    func removeMenu(_ identifier: String) {
        guard let (parent, index) = locate(identifier, in: root) else { return }
        parent.element.children.remove(at: index)
    }

    @ObjCMethod("replaceMenuForIdentifier:withMenu:")
    func replaceMenu(_ identifier: String, with replacement: UIMenu) {
        guard let (parent, index) = locate(identifier, in: root) else { return }
        parent.element.children[index] = replacement
    }

    @ObjCMethod("insertSiblingMenu:beforeMenuForIdentifier:")
    func insert(_ sibling: UIMenu, before identifier: String) {
        guard let (parent, index) = locate(identifier, in: root) else { return }
        parent.element.children.insert(sibling, at: index)
    }

    @ObjCMethod("insertSiblingMenu:afterMenuForIdentifier:")
    func insert(_ sibling: UIMenu, after identifier: String) {
        guard let (parent, index) = locate(identifier, in: root) else { return }
        parent.element.children.insert(sibling, at: index + 1)
    }

    @ObjCMethod("insertChildMenu:atStartOfMenuForIdentifier:")
    func prepend(_ child: UIMenu, to identifier: String) {
        guard let menu = menu(for: identifier) else { return }
        menu.element.children.insert(child, at: 0)
    }

    @ObjCMethod("insertChildMenu:atEndOfMenuForIdentifier:")
    func append(_ child: UIMenu, to identifier: String) {
        guard let menu = menu(for: identifier) else { return }
        menu.element.children.append(child)
    }

    @ObjCMethod("replaceChildrenOfMenuForIdentifier:fromChildrenBlock:")
    func replaceChildren(_ identifier: String, using block: ObjCBlock?) {
        guard let menu = menu(for: identifier), let block else { return }
        typealias Transform = @convention(c) (UnsafeMutableRawPointer, UnsafeMutableRawPointer) -> UnsafeMutableRawPointer?
        let original = NSMutableArray.of(menu.element.children)
        let updated = withExtendedLifetime(original) {
            block.function(as: Transform.self)(block.object, original.objcObject)
        }
        guard let updated, let children = NSObject(updated).as(NSArray.self) else { return }
        menu.element.children = children.elements
    }
}

enum MainMenu {
    nonisolated(unsafe) private static var builder: PerryMainMenuBuilder?
    nonisolated(unsafe) private static var needsBuild = true

    static func invalidate() { needsBuild = true }

    static func rebuildIfNeeded() {
        guard needsBuild, MainProgram.isMac, !MobileTimerBackground.isWorker,
              let application = Application.shared else { return }
        needsBuild = false
        let builder = PerryMainMenuBuilder()
        builder.installSystemMenus()
        self.builder = builder
        let delegate = Application.delegate
        // Some Catalyst apps name the same class as their principal class
        // and launch delegate. Only the delegate received the app's setup.
        if delegate?.objCClass.pointer != application.objCClass.pointer {
            application.sendBuildMenu(builder)
        }
        delegate?.sendBuildMenuIfImplemented(builder)
        needsBuild = false
    }

    private static func children(of menu: UIMenu) -> [UICommand] {
        menu.element.children.flatMap { child -> [UICommand] in
            if let menu = child.as(UIMenu.self) { return children(of: menu) }
            return child.as(UICommand.self).map { [$0] } ?? []
        }
    }

    /// UIKit modifier flags share the device-independent NSEvent bits.
    static func key(_ character: String, modifiers: Int) -> Bool {
        guard MainProgram.isMac, modifiers != 0, !character.isEmpty else { return false }
        rebuildIfNeeded()
        guard let builder else { return false }
        let commands = children(of: builder.root)
        for command in commands.compactMap({ $0.as(UIKeyCommand.self) }) {
            if command.matches(character, modifiers: modifiers), perform(command) { return true }
        }
        return false
    }

    private static func target(for command: UICommand) -> NSObject? {
        guard let action = command.action() else { return nil }
        var responder = Keyboard.responder
        while let candidate = responder {
            if candidate.responds(to: action.name) { return candidate }
            responder = candidate.sendNextResponder()
        }
        return [Application.delegate, Application.shared].compactMap { $0 }.first { $0.responds(to: action.name) }
    }

    private static func available(_ command: UICommand, target: NSObject) -> Bool {
        if target.responds(to: "validateCommand:") { target.sendValidateMenuCommand(command) }
        guard command.attributes() & 5 == 0, let action = command.action() else { return false }
        return !target.responds(to: "canPerformAction:withSender:") || target.menuCanPerform(action, sender: command)
    }

    private static func perform(_ command: UICommand) -> Bool {
        guard let action = command.action(), let target = target(for: command), available(command, target: target) else { return false }
        return Application.shared?.sendAction(action, to: target, from: command, for: nil) ?? false
    }

    /// F10 opens the app's menu on desktops that have no application menu bar.
    static func show() -> Bool {
        rebuildIfNeeded()
        guard let builder, let controller = Windows.visible.last?.rootViewController(),
              controller.presentedViewController() == nil else { return false }
        return show(builder.root, from: controller)
    }

    private static func visibleItems(in menu: UIMenu) -> [UIMenuElement] {
        menu.element.children.flatMap { child -> [UIMenuElement] in
            if let submenu = child.as(UIMenu.self) {
                let items = visibleItems(in: submenu)
                if submenu.options() & 1 != 0 || submenu.title().isEmpty { return items }
                return items.isEmpty ? [] : [submenu]
            }
            if let command = child.as(UICommand.self), let target = target(for: command), available(command, target: target) {
                return [command]
            }
            if let action = child.as(UIAction.self), action.attributes() & 5 == 0 { return [action] }
            return []
        }
    }

    private static func show(_ menu: UIMenu, from controller: UIViewController) -> Bool {
        let entries = visibleItems(in: menu)
        guard !entries.isEmpty else { return false }
        let title = menu.title().isEmpty ? "Application Menu" : menu.title()
        let alert = UIAlertController.alert(UIAlertController.objCClass, title: title, message: nil,
                                            preferredStyle: 1).unsafeCast(to: UIAlertController.self)
        for item in entries {
            let title = item.element.elementState == 1 ? "✓ " + item.title() : item.title()
            let action = UIAlertAction.action(UIAlertAction.objCClass, title: title, style: 0,
                                              handler: nil).unsafeCast(to: UIAlertAction.self)
            action.state.onSelection = { [weak controller] in
                Updates.afterPass { [weak controller] in
                    if let command = item.as(UICommand.self) { _ = perform(command) }
                    if let action = item.as(UIAction.self) { action.perform() }
                    if let submenu = item.as(UIMenu.self), let controller { _ = show(submenu, from: controller) }
                }
            }
            alert.addAction(action)
        }
        let cancel = UIAlertAction.action(UIAlertAction.objCClass, title: "Cancel", style: 1, handler: nil)
        alert.addAction(cancel.unsafeCast(to: UIAlertAction.self))
        controller.present(alert, animated: false, completion: nil)
        return true
    }
}

extension NSObject {
    @ObjCMethod("buildMenuWithBuilder:") func sendBuildMenu(_ builder: PerryMainMenuBuilder)
    @ObjCMethod("validateCommand:") func sendValidateMenuCommand(_ command: UICommand)
    @ObjCMethod("canPerformAction:withSender:") func menuCanPerform(_ action: ObjCSelector, sender: UICommand) -> Bool

    func sendBuildMenuIfImplemented(_ builder: PerryMainMenuBuilder) {
        if responds(to: "buildMenuWithBuilder:") { sendBuildMenu(builder) }
    }
}

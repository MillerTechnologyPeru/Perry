import CPerryGeometry
import PerryObjCInterop

// NSMenu and NSMenuItem: menus are kept as apps build them, for apps that
// read them back, but not shown: there is no menu bar here. Key
// equivalents still reach the app as key events.

@ObjCClass("NSMenu")
open class NSMenu: NSObject {
    // ProKit themes the Help menu by replacing these drawing methods.
    @ObjCClassMethod("_drawOverlayForMenuHelpResultsInRect:withClipRect:flags:")
    static func drawHelpOverlay(_ rect: CGRect, clip: CGRect, flags: UInt) {
        guard let context = NSGraphicsContext.currentCG else { return }
        CG.saveGState(context)
        CG.clipToRect(context, clip)
        NSColor.labelColor().withAlphaComponent(0.06).setFill()
        NSRectFill(rect)
        CG.restoreGState(context)
    }

    @ObjCClassMethod("_drawHelpResultsSeparatorInRect:withClipRect:flags:")
    static func drawHelpSeparator(_ rect: CGRect, clip: CGRect, flags: UInt) {
        guard let context = NSGraphicsContext.currentCG else { return }
        CG.saveGState(context)
        CG.clipToRect(context, clip)
        NSColor.labelColor().withAlphaComponent(0.12).setFill()
        NSRectFill(CGRect(x: rect.origin.x, y: rect.origin.y + rect.height / 2, width: rect.width, height: 1))
        CG.restoreGState(context)
    }

    private var layoutDirection = 0

    @ObjCMethod("userInterfaceLayoutDirection")
    func userInterfaceLayoutDirection() -> Int { layoutDirection }

    @ObjCMethod("setUserInterfaceLayoutDirection:")
    func setUserInterfaceLayoutDirection(_ direction: Int) { layoutDirection = direction }

    var title = ""
    var items: [NSMenuItem] = []
    /// Not retained.
    var supermenu: UnsafeMutableRawPointer?
    var delegate: UnsafeMutableRawPointer?
    /// The pop-up button's cell that shows the menu, the last of several.
    let popUpCell = WeakObject()
    var autoenablesItems = true
    private var menuChangedMessagesEnabled = true
    var font: NSFont?
    var minimumWidth: CGFloat = 0

    @ObjCMethod("init")
    public required override init() { super.init() }

    /// The menu's items' font: the menu font unless one was set.
    @ObjCMethod("font") func menuFont() -> NSFont { font ?? NSFont.menuFont(ofSize: 0) }
    @ObjCMethod("setFont:") func setFont(_ value: NSFont?) { font = value }
    @ObjCMethod("menuBarHeight") func menuBarHeight() -> CGFloat { MenuBarView.height }

    @ObjCMethod("initWithTitle:")
    public required init(title: String?) {
        super.init()
        self.title = title ?? ""
    }

    /// A nib's menu: "NSTitle", "NSMenuItems", and "NSName" for the menus
    /// AppKit keeps by name.
    @ObjCMethod("initWithCoder:")
    public required init(coder: NSObject?) {
        super.init()
        guard let coder else { return }
        let decoded = Coder(coder: coder)
        title = decoded.string("NSTitle") ?? ""
        autoenablesItems = !decoded.bool("NSNoAutoenable")
        for item in decoded.array("NSMenuItems") {
            guard let item = item.as(NSMenuItem.self) else { continue }
            items.append(item)
            item.menu = objcObject
        }
        identifier = decoded.string("NSMenuIdentifier")
        name = decoded.string("NSName")
        switch name {
        case "_NSMainMenu": App.shared?.setMainMenu(self)
        case "_NSServicesMenu": App.shared?.servicesMenu = self
        case "_NSHelpMenu": App.shared?.helpMenu = self
        case "_NSWindowsMenu": App.shared?.windowsMenu = self
        default: break
        }
    }

    /// The name a nib gives the menus AppKit keeps track of ("_NSMainMenu").
    var name: String?
    private final var identifier: String?
    @ObjCClassMethod("_menusWithName:")
    static func menus(withName name: String?) -> NSObject {
        var matches: [NSObject] = []
        var seen: Set<UnsafeMutableRawPointer> = []
        func visit(_ menu: NSMenu) {
            guard seen.insert(menu.objcObject).inserted else { return }
            if menu.name == name { matches.append(menu) }
            for item in menu.items {
                if let submenu = item.submenu { visit(submenu) }
            }
        }
        if let main = App.shared?.mainMenu?.as(NSMenu.self) { visit(main) }
        return NSMutableArray.of(matches)
    }

    @ObjCMethod("_menuName") func menuName() -> String? { name }
    @ObjCMethod("_setMenuName:") func setMenuName(_ value: String?) { name = value }

    @ObjCMethod("encodeWithCoder:")
    func encode(with coder: NSObject?) {
        guard let coder else { return }
        let encoder = Encoder(coder: coder)
        encoder.string(title, "NSTitle")
        encoder.object(NSMutableArray.of(items), "NSMenuItems")
        encoder.string(identifier, "NSMenuIdentifier")
        encoder.string(name, "NSName")
    }

    @ObjCMethod("identifier") final func menuIdentifier() -> String? { identifier }
    @ObjCMethod("setIdentifier:") final func setIdentifier(_ identifier: String?) { self.identifier = identifier }
    @ObjCMethod("title") func menuTitle() -> String { title }
    @ObjCMethod("setTitle:") func setTitle(_ title: String?) { self.title = title ?? "" }
    @ObjCMethod("supermenu") func menuSupermenu() -> NSMenu? { supermenu.map { NSMenu.objCInstance($0, ownership: .retain) } }
    @ObjCMethod("delegate") func menuDelegate() -> NSObject? { delegate.map(NSObject.init) }
    @ObjCMethod("setDelegate:") func setDelegate(_ delegate: NSObject?) { self.delegate = delegate?.objcObject }
    @ObjCMethod("autoenablesItems") func menuAutoenablesItems() -> Bool { autoenablesItems }
    @ObjCMethod("setAutoenablesItems:") func setAutoenablesItems(_ value: Bool) { autoenablesItems = value }
    @ObjCMethod("itemArray") func itemArray() -> NSObject { NSMutableArray.of(items) }
    @ObjCMethod("setItemArray:")
    func setItemArray(_ array: NSObject?) {
        for item in items { item.menu = nil }
        items = array?.as(NSArray.self)?.elements.compactMap { $0.as(NSMenuItem.self) } ?? []
        for item in items { item.menu = objcObject }
    }
    @ObjCMethod("numberOfItems") func numberOfItems() -> Int { items.count }
    @ObjCMethod("itemAtIndex:") func item(at index: Int) -> NSMenuItem? { items.indices.contains(index) ? items[index] : nil }
    @ObjCMethod("itemWithTitle:") func item(withTitle title: String?) -> NSMenuItem? { items.first { $0.title == title } }
    @ObjCMethod("itemWithTag:") func item(withTag tag: Int) -> NSMenuItem? { items.first { $0.tag == tag } }
    @ObjCMethod("indexOfItem:") func index(of item: NSMenuItem?) -> Int { items.firstIndex { $0 === item } ?? -1 }
    @ObjCMethod("indexOfItemWithTitle:") func indexOfItem(withTitle title: String?) -> Int { items.firstIndex { $0.title == title } ?? -1 }
    @ObjCMethod("indexOfItemWithTag:") func indexOfItem(withTag tag: Int) -> Int { items.firstIndex { $0.tag == tag } ?? -1 }
    @ObjCMethod("indexOfItemWithSubmenu:")
    final func indexOfItem(withSubmenu submenu: NSMenu?) -> Int {
        guard let submenu else { return -1 }
        return items.firstIndex { $0.submenu?.objcObject == submenu.objcObject } ?? -1
    }
    @ObjCMethod("indexOfItemWithRepresentedObject:")
    func indexOfItem(withRepresentedObject object: NSObject?) -> Int {
        items.firstIndex {
            Send.bool($0.representedObject?.objcObject, "isEqual:", object?.objcObject)
        } ?? -1
    }

    @ObjCMethod("indexOfItemWithTarget:andAction:")
    func indexOfItem(withTarget target: UnsafeMutableRawPointer?, andAction action: ObjCSelector?) -> Int {
        items.firstIndex { $0.target == target && (action == nil || $0.action == action) } ?? -1
    }

    @ObjCMethod("setMenuChangedMessagesEnabled:")
    func setMenuChangedMessagesEnabled(_ enabled: Bool) { menuChangedMessagesEnabled = enabled }

    private func postItemNotification(_ name: String, at index: Int) {
        guard menuChangedMessagesEnabled else { return }
        let info = NSMutableDictionary.empty()
        info.set(NSNumber.make(integer: index), forKey: "NSMenuItemIndex")
        post(name, object: self, userInfo: info)
    }

    @ObjCMethod("addItem:") func addItem(_ item: NSMenuItem) { insertItem(item, at: items.count) }

    /// Another menu of the class, with copies of the items: Xcode copies
    /// menus from its main menu to make its contextual ones.
    @ObjCMethod("copyWithZone:")
    func copy(zone: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer {
        copyMenu(using: ObjCRuntime.objectClass(objcObject)).objCOwnedReturnValue()!
    }

    final func copyMenu(using factory: UnsafeMutableRawPointer?) -> NSMenu {
        let copy = NSMenu.objCInstance(Send.object(Send.object(factory, "alloc"), "init")!, ownership: .adopt)
        copy.identifier = identifier
        copy.title = title
        copy.layoutDirection = layoutDirection
        copy.delegate = delegate
        copy.autoenablesItems = autoenablesItems
        copy.font = font
        copy.minimumWidth = minimumWidth
        for item in items {
            let itemCopy = NSMenuItem.objCInstance(item.copy(zone: nil), ownership: .adopt)
            copy.addItem(itemCopy)
            itemCopy.submenu?.supermenu = copy.objcObject
        }
        return copy
    }

    @ObjCMethod("insertItem:atIndex:")
    func insertItem(_ item: NSMenuItem, at index: Int) {
        let insertionIndex = max(0, min(index, items.count))
        items.insert(item, at: insertionIndex)
        item.menu = objcObject
        popUpCell.object.flatMap { NSObject($0).as(NSPopUpButtonCell.self) }?.adopt(item)
        postItemNotification("NSMenuDidAddItemNotification", at: insertionIndex)
    }

    @ObjCMethod("addItemWithTitle:action:keyEquivalent:")
    func addItem(title: String?, action: ObjCSelector?, keyEquivalent: String?) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: keyEquivalent)
        addItem(item)
        return item
    }

    @ObjCMethod("insertItemWithTitle:action:keyEquivalent:atIndex:")
    func insertItem(title: String?, action: ObjCSelector?, keyEquivalent: String?, at index: Int) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: keyEquivalent)
        insertItem(item, at: index)
        return item
    }

    @ObjCMethod("removeItem:")
    func removeItem(_ item: NSMenuItem?) {
        guard let index = items.firstIndex(where: { $0 === item }) else { return }
        items.remove(at: index)
        item?.menu = nil
        postItemNotification("NSMenuDidRemoveItemNotification", at: index)
    }
    @ObjCMethod("removeItemAtIndex:")
    func removeItem(at index: Int) { if items.indices.contains(index) { removeItem(items[index]) } }
    @ObjCMethod("removeAllItems") func removeAllItems() { items.forEach { $0.menu = nil }; items = [] }

    @ObjCMethod("setSubmenu:forItem:")
    func setSubmenu(_ menu: NSMenu?, for item: NSMenuItem?) { item?.setSubmenu(menu) }
    /// Items enable as their targets validate them, when the menu enables
    /// its items itself: an item with an action is enabled when its target
    /// (or what the action would reach without one) implements it and,
    /// asked with -validateMenuItem:, agrees.
    @ObjCMethod("update")
    func update() {
        guard autoenablesItems else { return }
        for item in items where !item.separator && !item.sectionHeader {
            // An item whose enabled state is bound takes it from there, read
            // again each time, and nothing is asked to validate it.
            if let binding = BindingTable.bindings[item.objcObject]?["enabled"] {
                binding.update()
                continue
            }
            // An item that opens a submenu is enabled whatever its action
            // (AppKit's own -submenuAction:, which nothing answers to).
            if item.submenu != nil {
                item.enabled = true
                continue
            }
            guard let action = item.action else {
                item.enabled = false
                continue
            }
            let name = action.name
            // An item's own target is asked as it is, as AppKit's
            // -targetForAction:to:from: returns it: one that forwards
            // actions (Xcode's action manager) needn't say it responds.
            let receiver = item.target ?? App.shared?.receiver(forAction: name)
            guard let receiver, item.target != nil || Send.responds(receiver, name) else {
                item.enabled = false
                continue
            }
            if Send.responds(receiver, "validateMenuItem:") {
                item.enabled = Send.bool(receiver, "validateMenuItem:", item.objcObject)
            } else if Send.responds(receiver, "validateUserInterfaceItem:") {
                item.enabled = Send.bool(receiver, "validateUserInterfaceItem:", item.objcObject)
            } else {
                item.enabled = Send.responds(receiver, name)
            }
        }
    }
    @ObjCMethod("performActionForItemAtIndex:")
    final func performActionForItem(at index: Int) {
        guard let item = item(at: index), item.enabled, item.action != nil else { return }
        let info = NSMutableDictionary.empty()
        info.set(item, forKey: "MenuItem")
        post(Constants.NSMenuWillSendActionNotification, object: self, userInfo: info)
        MenuTracking.perform(item)
        post(Constants.NSMenuDidSendActionNotification, object: self, userInfo: info)
    }

    @ObjCMethod("performKeyEquivalent:") func performKeyEquivalent(_ event: NSObject?) -> Bool { false }
    @ObjCMethod("popUpMenuPositioningItem:atLocation:inView:")
    func popUp(positioning item: NSMenuItem?, at location: CGPoint, in view: NSObject?) -> Bool {
        MenuTracking.popUp(self, positioning: item, at: location, in: view?.as(NSView.self)) != nil
    }

    /// A context menu at the event's place.
    @ObjCClassMethod("popUpContextMenu:withEvent:forView:")
    static func popUpContextMenu(_ menu: NSMenu?, with event: NSEvent?, for view: NSView?) {
        guard let menu, let event else { return }
        let point = view.map { $0.convert(event.locationInWindow, from: nil) } ?? event.locationInWindow
        MenuTracking.popUp(menu, positioning: nil, at: point, in: view)
    }
    @ObjCMethod("cancelTracking") func cancelTracking() {}
    @ObjCMethod("cancelTrackingWithoutAnimation") func cancelTrackingWithoutAnimation() { cancelTracking() }
    /// Private: the same.
    @ObjCMethod("_cancelMenuTracking") func cancelMenuTracking() { cancelTracking() }
    @ObjCMethod("setShowsStateColumn:") func setShowsStateColumn(_ value: Bool) {}
    /// No plug-ins add items to a context menu here.
    @ObjCMethod("allowsContextMenuPlugIns") func allowsContextMenuPlugIns() -> Bool { false }
    @ObjCMethod("setAllowsContextMenuPlugIns:") func setAllowsContextMenuPlugIns(_ value: Bool) {}
    @ObjCMethod("size")
    func menuSize() -> CGSize {
        let view = MenuView(frame: .zero)
        view.trackedMenu = self
        view.font = menuFont()
        view.load()
        return CGSize(width: max(view.neededWidth(), minimumWidth), height: CGFloat(view.layout.contentHeight))
    }

    @ObjCMethod("sizeToFit")
    func sizeToFit() {
        // Popup menus measure their contents each time they are shown.
        guard App.shared?.mainMenu?.objcObject == objcObject else { return }
        for window in Windows.all where window.visible {
            window.menuBarView?.setNeedsDisplay(true)
        }
    }

    @ObjCMethod("setMinimumWidth:") func setMinimumWidth(_ width: CGFloat) { minimumWidth = width }
    @ObjCMethod("minimumWidth") func menuMinimumWidth() -> CGFloat { minimumWidth }
    nonisolated(unsafe) private static var barVisible = true

    @ObjCClassMethod("setMenuBarVisible:")
    static func setMenuBarVisible(_ visible: Bool) {
        guard barVisible != visible else { return }
        barVisible = visible
        for window in Windows.all where window.visible { window.chromeChanged() }
    }

    @ObjCClassMethod("menuBarVisible")
    static func menuBarVisible() -> Bool { barVisible && MenuBar.enabled }

    /// The zone menus were allocated from: there are no zones here.
    @ObjCClassMethod("menuZone") static func menuZone() -> UnsafeMutableRawPointer? { nil }

    // Legacy menu drawing objects are independent of the menu's items.
    // Keep each installed object alive and let it learn its owning menu.
    private final var representation: NSObject?
    private final var contextRepresentation: NSObject?
    private final var tearOffRepresentation: NSObject?

    private func connect(_ object: NSObject?) {
        if Send.responds(object?.objcObject, "setMenu:") {
            Send.void(object?.objcObject, "setMenu:", objcObject)
        }
    }

    @ObjCMethod("menuRepresentation") final func menuRepresentation() -> NSObject? { representation }
    @ObjCMethod("setMenuRepresentation:") final func setMenuRepresentation(_ object: NSObject?) {
        representation = object
        connect(object)
    }

    @ObjCMethod("contextMenuRepresentation") final func contextMenuRepresentation() -> NSObject? { contextRepresentation }
    @ObjCMethod("setContextMenuRepresentation:") final func setContextMenuRepresentation(_ object: NSObject?) {
        contextRepresentation = object
        connect(object)
    }

    @ObjCMethod("tearOffMenuRepresentation") final func tearOffMenuRepresentation() -> NSObject? { tearOffRepresentation }
    @ObjCMethod("setTearOffMenuRepresentation:") final func setTearOffMenuRepresentation(_ object: NSObject?) {
        tearOffRepresentation = object
        connect(object)
    }
}

@ObjCClass("NSMenuItem")
open class NSMenuItem: NSObject {
    nonisolated(unsafe) private static var useUserKeyEquivalents = true

    @ObjCClassMethod("usesUserKeyEquivalents")
    static func usesUserKeyEquivalents() -> Bool { useUserKeyEquivalents }

    @ObjCClassMethod("setUsesUserKeyEquivalents:")
    static func setUsesUserKeyEquivalents(_ value: Bool) { useUserKeyEquivalents = value }

    var title = ""
    var identifier: String?
    var action: ObjCSelector?
    private var badge: NSObject?
    var keyEquivalent = ""
    var keyEquivalentModifierMask: UInt = ModifierFlags.command
    /// Whether the key equivalent works while the item is hidden: kept, as
    /// hidden items' equivalents are matched anyway.
    var allowsKeyEquivalentWhenHidden = false
    /// macOS 14's localization and mirroring of key equivalents for other
    /// keyboard layouts and right-to-left languages: kept, as there is only
    /// the U.S. layout here.
    var allowsAutomaticKeyEquivalentLocalization = true
    var allowsAutomaticKeyEquivalentMirroring = true
    /// macOS 27's NSMenuItemImageVisibility (0 automatic, 1 visible, 2
    /// hidden): kept; items draw the image they have.
    var preferredImageVisibility = 0
    /// Not retained.
    var target: UnsafeMutableRawPointer?
    var submenu: NSMenu?
    /// Not retained.
    var menu: UnsafeMutableRawPointer? {
        didSet { submenu?.supermenu = menu }
    }
    var tag = 0
    var state = 0
    var enabled = true
    var hidden = false
    var separator = false
    var representedObject: NSObject?
    var image: NSObject?
    var toolTip: String?
    var indentationLevel = 0
    final var sectionHeader = false

    @ObjCMethod("init")
    public required override init() { super.init() }

    /// Another item of the class, with the same values and a copy of the
    /// submenu, in no menu.
    @ObjCMethod("copyWithZone:")
    func copy(zone: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer {
        let copy = NSMenuItem.objCInstance(Send.object(Send.object(ObjCRuntime.objectClass(objcObject), "alloc"), "init")!, ownership: .adopt)
        copy.title = title
        copy.identifier = identifier
        copy.action = action
        copy.badge = badge
        copy.keyEquivalent = keyEquivalent
        copy.keyEquivalentModifierMask = keyEquivalentModifierMask
        copy.target = target
        copy.tag = tag
        copy.state = state
        copy.sectionHeader = sectionHeader
        copy.enabled = enabled
        copy.hidden = hidden
        copy.separator = separator
        copy.representedObject = representedObject
        copy.image = image
        copy.toolTip = toolTip
        copy.indentationLevel = indentationLevel
        if let submenu {
            copy.submenu = NSMenu.objCInstance(submenu.copy(zone: nil), ownership: .adopt)
            copy.submenu?.supermenu = nil
        }
        return ObjCRuntime.retain(copy.objcObject)!
    }

    @ObjCMethod("initWithTitle:action:keyEquivalent:")
    public required init(title: String?, action: ObjCSelector?, keyEquivalent: String?) {
        super.init()
        self.title = title ?? ""
        self.action = action
        self.keyEquivalent = keyEquivalent ?? ""
    }

    @ObjCMethod("initWithCoder:")
    public required init(coder: NSObject?) {
        super.init()
        guard let coder else { return }
        let decoded = Coder(coder: coder)
        separator = decoded.bool("NSIsSeparator")
        title = decoded.string("NSTitle") ?? ""
        identifier = decoded.string("NSMenuItemIdentifier")
        keyEquivalent = decoded.string("NSKeyEquiv") ?? ""
        if decoded.has("NSKeyEquivModMask") { keyEquivalentModifierMask = UInt(bitPattern: decoded.integer("NSKeyEquivModMask")) }
        enabled = !decoded.bool("NSIsDisabled") && !separator
        hidden = decoded.bool("NSIsHidden")
        tag = decoded.integer("NSTag")
        state = decoded.integer("NSState")
        action = decoded.selector("NSAction")
        target = decoded.object("NSTarget")?.objcObject
        representedObject = decoded.object("NSRepObject")
        image = decoded.object("NSImage")
        toolTip = decoded.string("NSToolTip")
        indentationLevel = decoded.integer("NSIndent")
        onImage = decoded.object("NSOnImage")
        mixedImage = decoded.object("NSMixedImage")
        if let submenu = decoded.object("NSSubmenu")?.as(NSMenu.self) { setSubmenu(submenu) }
    }

    /// The check mark and mixed state images a nib gives an item.
    var onImage: NSObject?
    var mixedImage: NSObject?

    @ObjCMethod("encodeWithCoder:")
    func encode(with coder: NSObject?) {
        guard let coder else { return }
        let encoder = Encoder(coder: coder)
        encoder.object(menu.map { NSObject($0) }, "NSMenu")
        if separator { encoder.bool(true, "NSIsSeparator") }
        if !enabled && !separator { encoder.bool(true, "NSIsDisabled") }
        if hidden { encoder.bool(true, "NSIsHidden") }
        encoder.string(title, "NSTitle")
        encoder.string(identifier, "NSMenuItemIdentifier")
        encoder.string(keyEquivalent, "NSKeyEquiv")
        encoder.integer(Int(bitPattern: keyEquivalentModifierMask), "NSKeyEquivModMask")
        encoder.integer(Int(Int32.max), "NSMnemonicLoc")
        encoder.object(onImage, "NSOnImage")
        encoder.object(mixedImage, "NSMixedImage")
        encoder.object(image, "NSImage")
        encoder.string(action?.name, "NSAction")
        encoder.object(target.map { NSObject($0) }, "NSTarget")
        if tag != 0 { encoder.integer(tag, "NSTag") }
        if state != 0 { encoder.integer(state, "NSState") }
        encoder.object(representedObject, "NSRepObject")
        encoder.string(toolTip, "NSToolTip")
        if indentationLevel != 0 { encoder.integer(indentationLevel, "NSIndent") }
        encoder.object(submenu, "NSSubmenu")
    }

    /// A new item of the class the message was sent to: a subclass's
    /// +separatorItem sends it to super and sets its own instance variables
    /// in what comes back, which must be big enough to have them.
    static func make(_ cls: ObjCClass) -> NSMenuItem? {
        cls.object.allocated().initialized().as(NSMenuItem.self)
    }

    @ObjCClassMethod("separatorItem")
    static func separatorItem(_ cls: ObjCClass) -> NSMenuItem? {
        guard let item = make(cls) else { return nil }
        item.separator = true
        item.enabled = false
        return item
    }

    /// macOS 14's section header: a title that can't be chosen.
    @ObjCClassMethod("sectionHeaderWithTitle:")
    static func sectionHeader(_ cls: ObjCClass, title: String?) -> NSMenuItem? {
        guard let item = make(cls) else { return nil }
        item.title = title ?? ""
        item.setSectionHeader(true)
        return item
    }

    @ObjCMethod("title") func itemTitle() -> String { title }
    @ObjCMethod("setTitle:") func setTitle(_ title: String?) { self.title = title ?? "" }
    @ObjCMethod("setTitleWithMnemonic:")
    final func setTitleWithMnemonic(_ source: String) {
        // A single ampersand marks a mnemonic. A doubled one is literal.
        var result = ""
        var escaped = false
        for character in source {
            if character == "&" && !escaped {
                escaped = true
            } else {
                result.append(character)
                escaped = false
            }
        }
        setTitle(result)
    }
    @ObjCMethod("identifier") func itemIdentifier() -> String? { identifier }
    @ObjCMethod("setIdentifier:") func setIdentifier(_ identifier: String?) { self.identifier = identifier }
    @ObjCMethod("attributedTitle") func attributedTitle() -> NSObject? { nil }
    @ObjCMethod("setAttributedTitle:") func setAttributedTitle(_ title: NSObject?) {}
    @ObjCMethod("action") func itemAction() -> ObjCSelector? { action }
    @ObjCMethod("setAction:") func setAction(_ action: ObjCSelector?) { self.action = action }
    @ObjCMethod("target") func itemTarget() -> NSObject? { target.map(NSObject.init) }
    @ObjCMethod("setTarget:") func setTarget(_ target: NSObject?) { self.target = target?.objcObject }
    @ObjCMethod("badge") func itemBadge() -> NSObject? { badge }
    @ObjCMethod("setBadge:") func setBadge(_ value: NSObject?) { badge = value }

    @ObjCMethod("userKeyEquivalent")
    func userKeyEquivalent() -> String {
        let defaults = Send.object(Classes.named("NSUserDefaults")?.pointer, "standardUserDefaults")
        if let shortcuts = Send.object(defaults, "dictionaryForKey:", "NSUserKeyEquivalents".objCArgument()),
           let value = Send.object(shortcuts, "objectForKey:", title.objCArgument()),
           Send.responds(value, "UTF8String") {
            return String(objCArgument: value)
        }
        return keyEquivalent
    }

    @ObjCMethod("keyEquivalent") func itemKeyEquivalent() -> String { keyEquivalent }
    @ObjCMethod("setKeyEquivalent:") func setKeyEquivalent(_ key: String?) { keyEquivalent = key ?? "" }
    @ObjCMethod("keyEquivalentModifierMask") func itemKeyEquivalentModifierMask() -> UInt { keyEquivalentModifierMask }
    @ObjCMethod("setKeyEquivalentModifierMask:") func setKeyEquivalentModifierMask(_ mask: UInt) { keyEquivalentModifierMask = mask }
    @ObjCMethod("allowsKeyEquivalentWhenHidden") func itemAllowsKeyEquivalentWhenHidden() -> Bool { allowsKeyEquivalentWhenHidden }
    @ObjCMethod("setAllowsKeyEquivalentWhenHidden:") func setAllowsKeyEquivalentWhenHidden(_ value: Bool) { allowsKeyEquivalentWhenHidden = value }
    @ObjCMethod("allowsAutomaticKeyEquivalentLocalization")
    func itemAllowsAutomaticKeyEquivalentLocalization() -> Bool { allowsAutomaticKeyEquivalentLocalization }
    @ObjCMethod("setAllowsAutomaticKeyEquivalentLocalization:")
    func setAllowsAutomaticKeyEquivalentLocalization(_ value: Bool) { allowsAutomaticKeyEquivalentLocalization = value }
    @ObjCMethod("allowsAutomaticKeyEquivalentMirroring")
    func itemAllowsAutomaticKeyEquivalentMirroring() -> Bool { allowsAutomaticKeyEquivalentMirroring }
    @ObjCMethod("setAllowsAutomaticKeyEquivalentMirroring:")
    func setAllowsAutomaticKeyEquivalentMirroring(_ value: Bool) { allowsAutomaticKeyEquivalentMirroring = value }
    @ObjCMethod("preferredImageVisibility") func itemPreferredImageVisibility() -> Int { preferredImageVisibility }
    @ObjCMethod("setPreferredImageVisibility:") func setPreferredImageVisibility(_ value: Int) { preferredImageVisibility = value }
    @ObjCMethod("submenu") func itemSubmenu() -> NSMenu? { submenu }
    @ObjCMethod("setSubmenu:")
    func setSubmenu(_ menu: NSMenu?) {
        submenu?.supermenu = nil
        submenu = menu
        menu?.supermenu = self.menu
    }
    @ObjCMethod("parentItem")
    func parentItem() -> NSMenuItem? {
        guard let menu = itemMenu(), let parent = menu.menuSupermenu() else { return nil }
        return parent.item(at: parent.indexOfItem(withSubmenu: menu))
    }
    @ObjCMethod("hasSubmenu") func hasSubmenu() -> Bool { submenu != nil }
    @ObjCMethod("menu") func itemMenu() -> NSMenu? { menu.map { NSMenu.objCInstance($0, ownership: .retain) } }
    @ObjCMethod("setMenu:") func setMenu(_ menu: NSMenu?) { self.menu = menu?.objcObject }
    @ObjCMethod("tag") func itemTag() -> Int { tag }
    @ObjCMethod("setTag:") func setTag(_ tag: Int) { self.tag = tag }
    @ObjCMethod("state") func itemState() -> Int { state }
    @ObjCMethod("setState:") func setState(_ state: Int) { self.state = state }
    @ObjCMethod("isSectionHeader") final func isSectionHeader() -> Bool { sectionHeader }
    @ObjCMethod("setSectionHeader:") final func setSectionHeader(_ value: Bool) {
        sectionHeader = value
        if value { enabled = false }
    }
    @ObjCMethod("isEnabled") func isEnabled() -> Bool { enabled }
    @ObjCMethod("setEnabled:") func setEnabled(_ enabled: Bool) { self.enabled = enabled && !sectionHeader }
    @ObjCMethod("isHidden") func isHidden() -> Bool { hidden }
    @ObjCMethod("setHidden:") func setHidden(_ hidden: Bool) { self.hidden = hidden }
    @ObjCMethod("isSeparatorItem") func isSeparatorItem() -> Bool { separator }
    @ObjCMethod("representedObject") func itemRepresentedObject() -> NSObject? { representedObject }
    @ObjCMethod("setRepresentedObject:") func setRepresentedObject(_ object: NSObject?) { representedObject = object }
    @ObjCMethod("image") func itemImage() -> NSObject? { image }
    @ObjCMethod("setImage:") func setImage(_ image: NSObject?) { self.image = image }
    @ObjCMethod("setOnStateImage:") func setOnStateImage(_ image: NSObject?) {}
    @ObjCMethod("setOffStateImage:") func setOffStateImage(_ image: NSObject?) {}
    @ObjCMethod("setMixedStateImage:") func setMixedStateImage(_ image: NSObject?) {}
    @ObjCMethod("onStateImage") func onStateImage() -> NSObject? { nil }
    @ObjCMethod("offStateImage") func offStateImage() -> NSObject? { nil }
    @ObjCMethod("mixedStateImage") func mixedStateImage() -> NSObject? { nil }
    @ObjCMethod("toolTip") func itemToolTip() -> String? { toolTip }
    @ObjCMethod("setToolTip:") func setToolTip(_ toolTip: String?) { self.toolTip = toolTip }
    @ObjCMethod("indentationLevel") func itemIndentationLevel() -> Int { indentationLevel }
    @ObjCMethod("setIndentationLevel:") func setIndentationLevel(_ level: Int) { indentationLevel = level }
    @ObjCMethod("setAlternate:") func setAlternate(_ value: Bool) {}
    @ObjCMethod("isAlternate") func isAlternate() -> Bool { false }
    @ObjCMethod("setView:") func setView(_ view: NSObject?) {}
    @ObjCMethod("view") func view() -> NSObject? { nil }
    @ObjCMethod("isHighlighted") func isHighlighted() -> Bool { false }
}

/// _NSGetCarbonMenu2(menu, create): the Carbon MenuRef behind an NSMenu,
/// private. No Carbon menu stands behind a menu here: NULL.
@c(__NSGetCarbonMenu2)
public func _NSGetCarbonMenu2(_ menu: UnsafeMutableRawPointer?, _ create: Bool) -> UnsafeMutableRawPointer? { nil }

// AppKit's English string keys double as the default localized values.
@c(__NXKitString)
public func NXKitString(_ table: UnsafeMutableRawPointer?, _ key: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    key
}

// 64-bit Carbon clients bind their menu bar calls through AppKit.
#if arch(x86_64) || arch(arm64)
@c(_HideMenuBar) public func HideMenuBar() { NSMenu.setMenuBarVisible(false) }
@c(_ShowMenuBar) public func ShowMenuBar() { NSMenu.setMenuBarVisible(true) }
#endif

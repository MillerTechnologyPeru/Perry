import CPerryGeometry
import PerryObjCInterop

// NSToolbar and its items: a window's toolbar shows across the top of the
// window, above the content view, its items' views (or their images and
// labels) in order, with flexible spaces sharing what is left. A click on
// an item without a view sends its action.

@ObjCClass("NSToolbar")
open class NSToolbar: NSObject {
    // AppKit's private methods that Xcode 4's Interface Builder swizzles,
    // so they must be here.
    /// Whether an item identifier is one a toolbar leaves out: none is.
    @ObjCClassMethod("_shouldIgnoreItemIdentifier:") static func shouldIgnoreItemIdentifier(_ identifier: NSObject?) -> Bool { false }

    var identifier = ""
    var items: [NSToolbarItem] = []
    var defaultIdentifiers: [String] = []
    var allowedIdentifiers: [String] = []
    var identifiedItems: [String: NSToolbarItem] = [:]
    /// Not retained.
    var delegateObject: UnsafeMutableRawPointer?
    var visible = true
    /// NSToolbarDisplayMode: default 0, icon and label 1, icon only 2, label only 3.
    var displayMode: UInt = 0
    var sizeMode: UInt = 0
    var allowsUserCustomization = false
    private var allowsDisplayModeCustomization = false
    var autosavesConfiguration = false
    var selectedItemIdentifier: String?
    var centeredItemIdentifier: String?
    final var centeredItemIdentifiers: Set<String> = []
    final var preferredPrincipalItemWidthRatio: CGFloat = -1
    var showsBaselineSeparator = true
    /// Private: the items before this one can't be moved. Kept only, as
    /// Perry's toolbars aren't customized by dragging.
    private var firstMoveableItemIndex = 0
    @ObjCMethod("_setFirstMoveableItemIndex:") func setFirstMoveableItemIndex(_ index: Int) { firstMoveableItemIndex = index }
    private let windowReference = WeakObject()
    var loaded = false

    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCMethod("initWithIdentifier:")
    public required init(identifier: String?) {
        super.init()
        self.identifier = identifier ?? ""
    }

    /// A nib's toolbar: its items by identifier and the default ones.
    @ObjCMethod("initWithCoder:")
    public required init(coder: NSObject?) {
        super.init()
        guard let coder else { return }
        let decoded = Coder(coder: coder)
        identifier = decoded.string("NSToolbarIdentifier") ?? ""
        displayMode = UInt(decoded.integer("NSToolbarDisplayMode"))
        sizeMode = UInt(decoded.integer("NSToolbarSizeMode"))
        allowsUserCustomization = decoded.bool("NSToolbarAllowsUserCustomization")
        autosavesConfiguration = decoded.bool("NSToolbarAutosavesConfiguration")
        visible = !decoded.has("NSToolbarPrefersToBeShown") || decoded.bool("NSToolbarPrefersToBeShown")
        centeredItemIdentifier = decoded.string("NSToolbarCenteredItemIdentifier")
        if decoded.has("NSToolbarAllowsDisplayModeCustomization") {
            allowsDisplayModeCustomization = decoded.bool("NSToolbarAllowsDisplayModeCustomization")
        }
        for (key, item) in decoded.dictionary("NSToolbarIBIdentifiedItems") {
            if let item = item.as(NSToolbarItem.self) { identifiedItems[key] = item }
        }
        let defaults = decoded.array("NSToolbarIBDefaultItems").compactMap { $0.as(NSToolbarItem.self) }
        items = defaults
        defaultIdentifiers = defaults.map(\.identifier)
        allowedIdentifiers = decoded.array("NSToolbarIBAllowedItems").compactMap { $0.as(NSToolbarItem.self)?.identifier }
        delegateObject = decoded.object("NSToolbarDelegate")?.objcObject
        loaded = true
        for item in items { item.toolbarObject = objcObject }
    }

    final var window: NSWindow? { windowReference.object.map(NSWindow.wrap) }

    final func setOwningWindow(_ window: NSWindow?) { windowReference.object = window?.objcObject }

    @ObjCMethod("_window")
    final func toolbarWindow() -> NSWindow? { window }

    /// Delegates wire controls such as a search field when its item joins
    /// the toolbar, and disconnect them when the item leaves.
    private func notify(_ item: NSToolbarItem, adding: Bool) {
        item.toolbarObject = adding ? objcObject : nil
        let name = adding ? AppKitNames.NSToolbarWillAddItemNotification : AppKitNames.NSToolbarDidRemoveItemNotification
        let selector = adding ? "toolbarWillAddItem:" : "toolbarDidRemoveItem:"
        let info = NSMutableDictionary.empty()
        info.set(item, forKey: "item")
        let notification = NSNotification.make(name: name, object: self, userInfo: info)
        if Send.responds(delegateObject, selector) { Send.void(delegateObject, selector, notification.objcObject) }
        NSNotificationCenter.defaultCenter().post(notification)
    }

    /// Items from the delegate, the first time they are needed.
    func loadItems() {
        guard !loaded else { return }
        loaded = true
        guard let delegateObject, Send.responds(delegateObject, "toolbarDefaultItemIdentifiers:") else { return }
        let identifiers = Send.object(delegateObject, "toolbarDefaultItemIdentifiers:", objcObject).map(NSObject.init)?.as(NSArray.self)?.elements ?? []
        for identifier in identifiers {
            if let item = makeItem(identifier.stringValue, object: identifier) {
                notify(item, adding: true)
                items.append(item)
            }
        }
    }

    /// The item for an identifier. The delegate is handed the identifier
    /// object it gave, if there is one, so the item it makes keeps that
    /// very object: Bean's preferences tell its items apart by comparing
    /// -itemIdentifier against its own string constants by pointer.
    private func makeItem(_ identifier: String, object: NSObject? = nil) -> NSToolbarItem? {
        if let standard = NSToolbarItem.standard(identifier) { return standard }
        guard let delegateObject else { return identifiedItems[identifier] }
        typealias F = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafeMutableRawPointer, UnsafeMutableRawPointer?, Bool) -> UnsafeMutableRawPointer?
        let made = unsafeBitCast(ObjCRuntime.msgSend, to: F.self)(delegateObject, ObjCRuntime.selector("toolbar:itemForItemIdentifier:willBeInsertedIntoToolbar:"),
                                                                 objcObject, object?.objcObject ?? identifier.objCArgument(), true)
        let item = made.map(NSObject.init)?.as(NSToolbarItem.self) ?? identifiedItems[identifier]
        if let item, let object, item.identifier == identifier, item.identifierObject == nil { item.identifierObject = object }
        return item
    }

    @ObjCMethod("identifier") func toolbarIdentifier() -> String { identifier }
    @ObjCMethod("items") func toolbarItems() -> NSObject { loadItems(); return NSMutableArray.of(items) }
    @ObjCMethod("visibleItems") func visibleItems() -> NSObject { loadItems(); return NSMutableArray.of(items.filter { $0.visible }) }
    @ObjCMethod("itemIdentifiers")
    final func itemIdentifiers() -> NSObject {
        loadItems()
        return NSMutableArray.of(items.map { $0.identifierObject ?? NSObject.string($0.identifier) })
    }
    @ObjCMethod("setItemIdentifiers:")
    final func setItemIdentifiers(_ value: NSObject?) {
        replaceItems(with: value?.as(NSArray.self)?.elements ?? [])
        window?.toolbarChanged()
    }

    private func replaceItems(with identifiers: [NSObject]) {
        loadItems()
        var arranged: [NSToolbarItem] = []
        for object in identifiers {
            let identifier = object.stringValue
            let existing = items.first { item in item.identifier == identifier && !arranged.contains { $0 === item } }
            if let item = existing ?? makeItem(identifier, object: object) {
                arranged.append(item)
            }
        }
        let removed = items.filter { item in !arranged.contains { $0 === item } }
        for item in arranged where !items.contains(where: { $0 === item }) { notify(item, adding: true) }
        items = arranged
        for item in removed { notify(item, adding: false) }
    }
    @ObjCMethod("delegate") func toolbarDelegate() -> NSObject? { delegateObject.map(NSObject.init) }
    @ObjCMethod("setDelegate:")
    func setDelegate(_ value: NSObject?) {
        delegateObject = value?.objcObject
        if items.isEmpty { loaded = false }
        window?.toolbarChanged()
    }
    @ObjCMethod("isVisible") func isVisible() -> Bool { visible }
    @ObjCMethod("setVisible:") func setVisible(_ value: Bool) { visible = value; window?.toolbarChanged() }
    @ObjCMethod("displayMode") func toolbarDisplayMode() -> UInt { displayMode }
    @ObjCMethod("setDisplayMode:") func setDisplayMode(_ value: UInt) { displayMode = value; window?.toolbarChanged() }
    @ObjCMethod("sizeMode") func toolbarSizeMode() -> UInt { sizeMode }
    @ObjCMethod("setSizeMode:") func setSizeMode(_ value: UInt) { sizeMode = value }
    @ObjCMethod("allowsUserCustomization") func toolbarAllowsUserCustomization() -> Bool { allowsUserCustomization }
    @ObjCMethod("setAllowsUserCustomization:") func setAllowsUserCustomization(_ value: Bool) { allowsUserCustomization = value }
    @ObjCMethod("allowsDisplayModeCustomization")
    final func toolbarAllowsDisplayModeCustomization() -> Bool { allowsDisplayModeCustomization }
    @ObjCMethod("setAllowsDisplayModeCustomization:")
    final func setAllowsDisplayModeCustomization(_ value: Bool) { allowsDisplayModeCustomization = value }
    @ObjCMethod("autosavesConfiguration") func toolbarAutosavesConfiguration() -> Bool { autosavesConfiguration }
    @ObjCMethod("setAutosavesConfiguration:") func setAutosavesConfiguration(_ value: Bool) { autosavesConfiguration = value }
    @ObjCMethod("selectedItemIdentifier") func toolbarSelectedItemIdentifier() -> String? { selectedItemIdentifier }
    @ObjCMethod("setSelectedItemIdentifier:") func setSelectedItemIdentifier(_ value: String?) { selectedItemIdentifier = value; window?.toolbarChanged() }
    @ObjCMethod("centeredItemIdentifier") func toolbarCenteredItemIdentifier() -> String? { centeredItemIdentifier }
    @ObjCMethod("setCenteredItemIdentifier:")
    func setCenteredItemIdentifier(_ value: String?) {
        centeredItemIdentifier = value
        window?.toolbarChanged()
    }
    @ObjCMethod("principalItemIdentifier")
    final func principalItemIdentifier() -> String? { centeredItemIdentifier }
    @ObjCMethod("setPrincipalItemIdentifier:")
    final func setPrincipalItemIdentifier(_ value: String?) { setCenteredItemIdentifier(value) }
    @ObjCMethod("preferredPrincipalItemWidthRatio")
    final func toolbarPreferredPrincipalItemWidthRatio() -> CGFloat { preferredPrincipalItemWidthRatio }
    @ObjCMethod("setPreferredPrincipalItemWidthRatio:")
    final func setPreferredPrincipalItemWidthRatio(_ value: CGFloat) {
        guard preferredPrincipalItemWidthRatio != value else { return }
        preferredPrincipalItemWidthRatio = value
        window?.toolbarChanged()
    }
    @ObjCMethod("centeredItemIdentifiers")
    final func toolbarCenteredItemIdentifiers() -> NSObject? {
        let identifiers = NSMutableArray.of(centeredItemIdentifiers.sorted().map(NSObject.string))
        return Send.object(Classes.named("NSSet")?.pointer, "setWithArray:", identifiers.objcObject).map(NSObject.init)
    }
    @ObjCMethod("setCenteredItemIdentifiers:")
    final func setCenteredItemIdentifiers(_ value: NSObject?) {
        let items = Send.object(value?.objcObject, "allObjects").map(NSObject.init)?.as(NSArray.self)
        centeredItemIdentifiers = Set(items?.elements.map(\.stringValue) ?? [])
        window?.toolbarChanged()
    }
    @ObjCMethod("showsBaselineSeparator") func toolbarShowsBaselineSeparator() -> Bool { showsBaselineSeparator }
    @ObjCMethod("setShowsBaselineSeparator:") func setShowsBaselineSeparator(_ value: Bool) { showsBaselineSeparator = value }
    @ObjCMethod("insertItemWithItemIdentifier:atIndex:")
    func insertItem(withItemIdentifier identifier: String?, at index: Int) {
        loadItems()
        guard let identifier, let item = makeItem(identifier) else { return }
        notify(item, adding: true)
        items.insert(item, at: max(0, min(index, items.count)))
        window?.toolbarChanged()
    }
    @ObjCMethod("removeItemAtIndex:")
    func removeItem(at index: Int) {
        guard items.indices.contains(index) else { return }
        let item = items.remove(at: index)
        notify(item, adding: false)
        window?.toolbarChanged()
    }
    @ObjCMethod("removeItemWithItemIdentifier:")
    final func removeItem(withItemIdentifier identifier: String?) {
        guard let identifier else { return }
        loadItems()
        let removed = items.filter { $0.identifier == identifier }
        guard !removed.isEmpty else { return }
        items.removeAll { $0.identifier == identifier }
        for item in removed { notify(item, adding: false) }
        window?.toolbarChanged()
    }
    /// Each shown item's -validate, as AppKit sends after each event: a
    /// subclass's own (Xcode's) enables it as its state allows.
    @ObjCMethod("validateVisibleItems")
    func validateVisibleItems() {
        guard visible else { return }
        for item in items where item.visible { Send.void(item.objcObject, "validate") }
    }
    @ObjCMethod("runCustomizationPalette:") func runCustomizationPalette(_ sender: NSObject?) {}
    @ObjCMethod("customizationPaletteIsRunning") func customizationPaletteIsRunning() -> Bool { false }
    /// The configuration AppKit saves in defaults: its display and size
    /// modes, whether it shows, and its items' identifiers, in order.
    @ObjCMethod("configurationDictionary")
    func configurationDictionary() -> NSObject {
        loadItems()
        let dictionary = NSMutableDictionary.empty()
        dictionary.set(NSNumber.make(integer: Int(displayMode)), forKey: "TB Display Mode")
        dictionary.set(NSNumber.make(integer: Int(sizeMode)), forKey: "TB Icon Size Mode")
        dictionary.set(NSNumber.make(integer: Int(sizeMode)), forKey: "TB Size Mode")
        dictionary.set(NSNumber.make(integer: visible ? 1 : 0), forKey: "TB Is Shown")
        dictionary.set(NSMutableArray.of(items.map { NSObject(objCReturnValue: $0.identifier.objCArgument()) }), forKey: "TB Item Identifiers")
        return dictionary
    }

    @ObjCMethod("setConfigurationFromDictionary:")
    func setConfiguration(from dictionary: NSObject?) {
        guard let dictionary else { return }
        func number(_ key: String) -> Int? {
            Send.object(dictionary.objcObject, "objectForKey:", key.objCArgument()).map { Send.integer($0, "integerValue") }
        }
        if let mode = number("TB Display Mode") { displayMode = UInt(max(0, mode)) }
        if let mode = number("TB Size Mode") ?? number("TB Icon Size Mode") { sizeMode = UInt(max(0, mode)) }
        if let shown = number("TB Is Shown") { visible = shown != 0 }
        if let identifiers = Send.object(dictionary.objcObject, "objectForKey:", "TB Item Identifiers".objCArgument()).map(NSObject.init)?.as(NSArray.self)?.elements {
            replaceItems(with: identifiers)
        }
        window?.toolbarChanged()
    }
}

@ObjCClass("NSToolbarItem")
open class NSToolbarItem: NSObject {
    var identifier = ""
    /// The object the identifier came as, given back by -itemIdentifier.
    var identifierObject: NSObject?
    var label = ""
    var paletteLabel = ""
    var toolTip: String?
    var image: NSImage?
    var view: NSView?
    var minSize = CGSize.zero
    var maxSize = CGSize.zero
    /// Not retained.
    var target: UnsafeMutableRawPointer?
    var action: ObjCSelector?
    var enabled = true
    var tag = 0
    var bordered = false
    var title = ""
    var autovalidates = true
    var visibilityPriority = 0
    var navigational = false
    var menuFormRepresentation: NSObject?
    var hidden = false
    /// Not retained.
    var toolbarObject: UnsafeMutableRawPointer?

    var visible: Bool { !hidden }

    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCMethod("initWithItemIdentifier:")
    public required init(itemIdentifier identifier: String?) {
        super.init()
        self.identifier = identifier ?? ""
    }

    @ObjCMethod("initWithCoder:")
    public required init(coder: NSObject?) {
        super.init()
        guard let coder else { return }
        let decoded = Coder(coder: coder)
        identifier = decoded.string("NSToolbarItemIdentifier") ?? ""
        label = decoded.string("NSToolbarItemLabel") ?? ""
        paletteLabel = decoded.string("NSToolbarItemPaletteLabel") ?? ""
        toolTip = decoded.string("NSToolbarItemToolTip")
        image = decoded.object("NSToolbarItemImage")?.as(NSImage.self)
        view = decoded.object("NSToolbarItemView")?.as(NSView.self)
        minSize = decoded.size("NSToolbarItemMinSize")
        maxSize = decoded.size("NSToolbarItemMaxSize")
        target = decoded.object("NSToolbarItemTarget")?.objcObject
        action = decoded.selector("NSToolbarItemAction")
        enabled = !decoded.has("NSToolbarItemEnabled") || decoded.bool("NSToolbarItemEnabled")
        tag = decoded.integer("NSToolbarItemTag")
        bordered = decoded.bool("NSToolbarItemBordered")
        title = decoded.string("NSToolbarItemTitle") ?? ""
        autovalidates = decoded.bool("NSToolbarItemAutovalidates")
        visibilityPriority = decoded.integer("NSToolbarItemVisibilityPriority")
        navigational = decoded.bool("NSToolbarItemNavigational")
        menuFormRepresentation = decoded.object("NSToolbarItemMenuFormRepresentation")
    }

    @ObjCClassMethod("itemWithItemIdentifier:barButtonItem:")
    static func item(identifier: String?, barButtonItem: NSObject?) -> NSToolbarItem {
        let item = NSToolbarItem(itemIdentifier: identifier)
        guard let button = barButtonItem else { return item }
        item.label = button.catalystBarButtonTitle() ?? ""
        item.target = button.catalystBarButtonTarget()?.objcObject
        item.action = button.catalystBarButtonAction()
        item.enabled = Send.bool(button.objcObject, "isEnabled")
        if let image = button.catalystBarButtonImage(), let pixels = image.catalystBarButtonCGImage() {
            let bridged = NSImage(cgImage: pixels, size: Send.size(image.objcObject, "size"))
            item.image = bridged
        }
        return item
    }

    /// The items AppKit provides by identifier: spaces, separators and the
    /// sidebar's button.
    static func standard(_ identifier: String) -> NSToolbarItem? {
        switch identifier {
        case "NSToolbarFlexibleSpaceItem": return NSToolbarFlexibleSpaceItem(itemIdentifier: identifier)
        case "NSToolbarSpaceItem", "NSToolbarSeparatorItem": return NSToolbarSpaceItem(itemIdentifier: identifier)
        case "NSToolbarSidebarTrackingSeparatorItemIdentifier":
            // The window's split view's first divider, found when laid out.
            return NSTrackingSeparatorToolbarItem(itemIdentifier: identifier)
        case "NSToolbarToggleSidebarItemIdentifier":
            let item = NSToolbarItem(itemIdentifier: identifier)
            item.label = "Sidebar"
            item.image = NSImage.image(systemSymbolName: "sidebar.left", accessibilityDescription: nil)
            item.action = ObjCSelector("toggleSidebar:")
            return item
        default: return nil
        }
    }

    var isFlexibleSpace: Bool { false }
    var isSpace: Bool { false }
    /// Where a tracking separator's divider is, in the toolbar view.
    func trackedDividerX(in view: ToolbarView) -> CGFloat? { nil }

    @ObjCMethod("itemIdentifier")
    func itemIdentifier() -> NSObject { identifierObject ?? NSObject(objCReturnValue: identifier.objCArgument()) }
    @ObjCMethod("toolbar") func toolbar() -> NSToolbar? { toolbarObject.map { NSToolbar.objCInstance($0, ownership: .retain) } }
    @ObjCMethod("label") func itemLabel() -> String { label }
    @ObjCMethod("setLabel:") func setLabel(_ value: String?) { label = value ?? ""; changed() }
    @ObjCMethod("paletteLabel") func itemPaletteLabel() -> String { paletteLabel }
    @ObjCMethod("setPaletteLabel:") func setPaletteLabel(_ value: String?) { paletteLabel = value ?? "" }
    @ObjCMethod("toolTip") func itemToolTip() -> String? { toolTip }
    @ObjCMethod("setToolTip:") func setToolTip(_ value: String?) { toolTip = value }
    @ObjCMethod("image") func itemImage() -> NSImage? { image }
    /// An item with a view that takes an image (a button) passes the image
    /// on to it, as AppKit does.
    @ObjCMethod("setImage:")
    func setImage(_ value: NSImage?) {
        image = value
        if let view = view?.objcObject, Send.responds(view, "setImage:") { Send.void(view, "setImage:", value?.objcObject) }
        changed()
    }
    @ObjCMethod("view") func itemView() -> NSView? { view }
    @ObjCMethod("setView:") func setView(_ value: NSView?) { view = value; changed() }
    /// The button AppKit shows for an item without a view of its own.
    var standardButton: NSButton?
    /// AppKit's private -_view: the item's view, or the button standing in
    /// for one (Xcode's build items keep it to show in text mode).
    @ObjCMethod("_view")
    func shownView() -> NSView? {
        if let view { return view }
        if standardButton == nil {
            let button = NSButton.make(title: nil, image: image, target: target.map(NSObject.init), action: action)
            button.setBordered(false)
            standardButton = button
        }
        return standardButton
    }
    /// The sizes the toolbar lays the item out by: a subclass's -minSize
    /// and -maxSize when it has its own (Xcode's search item works them
    /// out rather than setting them).
    var layoutMinSize: CGSize {
        Methods.overrides(objcObject, "minSize", of: NSToolbarItem.objCClass.pointer) ? Send.size(objcObject, "minSize") : minSize
    }
    var layoutMaxSize: CGSize {
        Methods.overrides(objcObject, "maxSize", of: NSToolbarItem.objCClass.pointer) ? Send.size(objcObject, "maxSize") : maxSize
    }

    @ObjCMethod("minSize") func itemMinSize() -> CGSize { minSize }
    @ObjCMethod("setMinSize:") func setMinSize(_ value: CGSize) { minSize = value; changed() }
    @ObjCMethod("maxSize") func itemMaxSize() -> CGSize { maxSize }
    @ObjCMethod("setMaxSize:") func setMaxSize(_ value: CGSize) { maxSize = value; changed() }
    @ObjCMethod("target") func itemTarget() -> NSObject? { target.map(NSObject.init) }
    @ObjCMethod("setTarget:") func setTarget(_ value: NSObject?) { target = value?.objcObject }
    @ObjCMethod("action") func itemAction() -> ObjCSelector? { action }
    @ObjCMethod("setAction:") func setAction(_ value: ObjCSelector?) { action = value }
    @ObjCMethod("isEnabled") func isEnabled() -> Bool { enabled }
    @ObjCMethod("setEnabled:") func setEnabled(_ value: Bool) { enabled = value; changed() }
    @ObjCMethod("tag") func itemTag() -> Int { tag }
    @ObjCMethod("setTag:") func setTag(_ value: Int) { tag = value }
    @ObjCMethod("isBordered") func isBordered() -> Bool { bordered }
    @ObjCMethod("setBordered:") func setBordered(_ value: Bool) { bordered = value; changed() }
    @ObjCMethod("title") func itemTitle() -> String { title }
    @ObjCMethod("setTitle:") func setTitle(_ value: String?) { title = value ?? ""; changed() }
    @ObjCMethod("autovalidates") func itemAutovalidates() -> Bool { autovalidates }
    @ObjCMethod("setAutovalidates:") func setAutovalidates(_ value: Bool) { autovalidates = value }
    @ObjCMethod("visibilityPriority") func itemVisibilityPriority() -> Int { visibilityPriority }
    @ObjCMethod("setVisibilityPriority:") func setVisibilityPriority(_ value: Int) { visibilityPriority = value }
    @ObjCMethod("isNavigational") func isNavigational() -> Bool { navigational }
    @ObjCMethod("setNavigational:") func setNavigational(_ value: Bool) { navigational = value }
    @ObjCMethod("menuFormRepresentation") func itemMenuFormRepresentation() -> NSObject? { menuFormRepresentation }
    @ObjCMethod("setMenuFormRepresentation:") func setMenuFormRepresentation(_ value: NSObject?) { menuFormRepresentation = value }
    @ObjCMethod("isVisible") func isVisible() -> Bool { visible }
    @ObjCMethod("isHidden") func isHidden() -> Bool { hidden }
    @ObjCMethod("setHidden:") func setHidden(_ value: Bool) { hidden = value; changed() }
    /// An autovalidating item without a view is enabled when its action
    /// has a receiver that, asked with -validateToolbarItem:, allows it.
    @ObjCMethod("validate")
    func validate() {
        guard autovalidates, view == nil, let action, let app = App.shared else { return }
        let receiver = target ?? app.receiver(forAction: action.name)
        let allowed = receiver.map { !Send.responds($0, "validateToolbarItem:") || Send.bool($0, "validateToolbarItem:", objcObject) } ?? false
        if allowed != enabled { setEnabled(allowed) }
    }
    @ObjCMethod("allowsDuplicatesInToolbar") func allowsDuplicatesInToolbar() -> Bool { false }

    func changed() { toolbar()?.window?.toolbarChanged() }
}

@ObjCClass("NSToolbarFlexibleSpaceItem")
open class NSToolbarFlexibleSpaceItem: NSToolbarItem {
    override var isFlexibleSpace: Bool { true }
}

/// A group of items shown as one, such as a segmented control's segments:
/// the group's view is the control, and its subitems are the segments' items.
@ObjCClass("NSToolbarItemGroup")
open class NSToolbarItemGroup: NSToolbarItem {
    var subitems: [NSToolbarItem] = []
    var selectedIndex = -1
    var selectionMode = 0
    var controlRepresentation = 0

    @ObjCClassMethod("groupWithItemIdentifier:titles:selectionMode:labels:target:action:")
    static func group(identifier: String?, titles: NSObject?, selectionMode: UInt, labels: NSObject?,
                      target: NSObject?, action: ObjCSelector?) -> NSToolbarItemGroup {
        let group = NSToolbarItemGroup(itemIdentifier: identifier)
        let labels = labels?.as(NSArray.self)?.elements ?? []
        let titlesArray = titles?.as(NSArray.self)?.elements ?? []
        group.subitems = titlesArray.enumerated().map { index, title in
            let item = NSToolbarItem(itemIdentifier: "\(group.identifier).\(index)")
            item.label = labels.indices.contains(index) ? labels[index].stringValue : title.stringValue
            return item
        }
        group.selectionMode = Int(bitPattern: selectionMode)
        group.target = target?.objcObject
        group.action = action
        let control = NSSegmentedControl.segmentedControl(labels: titles, trackingMode: selectionMode, target: group,
                                                          action: ObjCSelector("_perrySegmentSelected:"))
        group.view = control
        group.minSize = control.intrinsicContentSize()
        group.maxSize = group.minSize
        return group
    }

    @ObjCMethod("_perrySegmentSelected:")
    func segmentSelected(_ control: NSSegmentedControl) {
        selectedIndex = control.selectedSegment()
        if let target, let action, Send.responds(target, action.name) { Send.void(target, action.name, objcObject) }
    }

    @ObjCMethod("subitems") func groupSubitems() -> NSObject { NSMutableArray.of(subitems.map { NSObject($0.objcObject) }) }
    @ObjCMethod("setSubitems:") func setSubitems(_ items: NSObject?) {
        subitems = items?.as(NSArray.self)?.elements.compactMap { $0.as(NSToolbarItem.self) } ?? []
        changed()
    }
    @ObjCMethod("selectedIndex") func groupSelectedIndex() -> Int { selectedIndex }
    @ObjCMethod("setSelectedIndex:")
    func setSelectedIndex(_ index: Int) {
        selectedIndex = index
        if let control = view?.as(NSSegmentedControl.self) {
            control.setSelectedSegment(index)
            control.setNeedsDisplay(true)
        }
    }
    @ObjCMethod("setSelected:atIndex:")
    func setSelected(_ selected: Bool, at index: Int) { setSelectedIndex(selected ? index : -1) }
    @ObjCMethod("isSelectedAtIndex:") func isSelected(at index: Int) -> Bool { selectedIndex == index }
    @ObjCMethod("selectionMode") func groupSelectionMode() -> Int { selectionMode }
    @ObjCMethod("setSelectionMode:") func setSelectionMode(_ mode: Int) { selectionMode = mode }
    @ObjCMethod("controlRepresentation") func groupControlRepresentation() -> Int { controlRepresentation }
    @ObjCMethod("setControlRepresentation:") func setControlRepresentation(_ value: Int) { controlRepresentation = value }
}

@ObjCClass("NSToolbarSpaceItem")
open class NSToolbarSpaceItem: NSToolbarItem {
    override var isSpace: Bool { true }
}

/// Lines the items after it up with a split view's divider: the toolbar's
/// sections sit over the panes.
@ObjCClass("NSTrackingSeparatorToolbarItem")
open class NSTrackingSeparatorToolbarItem: NSToolbarItem {
    weak var splitView: NSSplitView?
    var dividerIndex = 0

    @ObjCClassMethod("trackingSeparatorToolbarItemWithIdentifier:splitView:dividerIndex:")
    class func item(identifier: String?, splitView: NSSplitView?, dividerIndex: Int) -> NSTrackingSeparatorToolbarItem {
        let item = NSTrackingSeparatorToolbarItem(itemIdentifier: identifier)
        item.splitView = splitView
        item.dividerIndex = dividerIndex
        return item
    }

    @ObjCMethod("splitView") func trackedSplitView() -> NSSplitView? { splitView }
    @ObjCMethod("setSplitView:") func setSplitView(_ value: NSSplitView?) { splitView = value; changed() }
    @ObjCMethod("dividerIndex") func trackedDividerIndex() -> Int { dividerIndex }
    @ObjCMethod("setDividerIndex:") func setDividerIndex(_ value: Int) { dividerIndex = value; changed() }

    override func trackedDividerX(in view: ToolbarView) -> CGFloat? {
        guard let splitView = splitView ?? view.window?.contentView.flatMap(Self.firstSplitView), splitView.vertical,
              splitView.window != nil else { return nil }
        let dividers = splitView.dividers
        guard dividers.indices.contains(dividerIndex) else { return nil }
        let divider = dividers[dividerIndex]
        return view.convert(splitView.convert(CGPoint(x: divider.maxX, y: divider.minY), to: nil), from: nil).x
    }

    private static func firstSplitView(_ view: NSView) -> NSSplitView? {
        if let split = view as? NSSplitView, split.vertical { return split }
        for subview in view.subviews { if let found = firstSplitView(subview) { return found } }
        return nil
    }
}

/// A search field in the toolbar.
@ObjCClass("NSSearchToolbarItem")
open class NSSearchToolbarItem: NSToolbarItem {
    var preferredWidth: CGFloat = 220
    var resignsFirstResponderWithCancel = true
    private var allowsButtonRepresentation = true

    var field: NSSearchField {
        if let field = view?.as(NSSearchField.self) { return field }
        let field = NSSearchField(frame: CGRect(x: 0, y: 0, width: preferredWidth, height: 22))
        view = field
        minSize = CGSize(width: 140, height: 22)
        maxSize = CGSize(width: preferredWidth, height: 22)
        return field
    }

    @ObjCMethod("searchField") func searchField() -> NSSearchField { field }
    @ObjCMethod("setSearchField:")
    func setSearchField(_ value: NSSearchField?) {
        view = value
        changed()
    }
    @ObjCMethod("view") override func itemView() -> NSView? { field }
    @ObjCMethod("allowsButtonRepresentation")
    final func itemAllowsButtonRepresentation() -> Bool { allowsButtonRepresentation }
    @ObjCMethod("setAllowsButtonRepresentation:")
    final func setAllowsButtonRepresentation(_ value: Bool) { allowsButtonRepresentation = value }
    @ObjCMethod("preferredWidthForSearchField") func preferredWidthForSearchField() -> CGFloat { preferredWidth }
    @ObjCMethod("setPreferredWidthForSearchField:")
    func setPreferredWidthForSearchField(_ value: CGFloat) {
        preferredWidth = value
        maxSize = CGSize(width: value, height: 22)
        changed()
    }
    @ObjCMethod("resignsFirstResponderWithCancel") func itemResignsFirstResponderWithCancel() -> Bool { resignsFirstResponderWithCancel }
    @ObjCMethod("setResignsFirstResponderWithCancel:") func setResignsFirstResponderWithCancel(_ value: Bool) { resignsFirstResponderWithCancel = value }
    @ObjCMethod("beginSearchInteraction") func beginSearchInteraction() { field.window?.makeFirstResponder(field) }
    @ObjCMethod("endSearchInteraction") func endSearchInteraction() {}
}

/// An image that shows a menu when pressed.
@ObjCClass("NSMenuToolbarItem")
open class NSMenuToolbarItem: NSToolbarItem {
    var menu: NSMenu?
    var showsIndicator = true

    @ObjCMethod("menu") func itemMenu() -> NSMenu? { menu }
    @ObjCMethod("setMenu:") func setMenu(_ value: NSMenu?) { menu = value }
    @ObjCMethod("showsIndicator") func itemShowsIndicator() -> Bool { showsIndicator }
    @ObjCMethod("setShowsIndicator:") func setShowsIndicator(_ value: Bool) { showsIndicator = value; changed() }
}

/// The strip across the top of a window that shows its toolbar's items.
@ObjCClass("NSToolbarView")
open class ToolbarView: NSView {
    /// Not retained.
    var toolbarObject: UnsafeMutableRawPointer?
    var buttons: [(item: NSToolbarItem, frame: CGRect)] = []
    /// Labels under views, in the classic style.
    var viewLabels: [(item: NSToolbarItem, frame: CGRect)] = []

    /// Toolbars as Mac OS X drew them before 10.11 and the unified style:
    /// each item's 32-point icon or view with its label under it. For apps
    /// built against an SDK of then.
    static let classic: Bool = {
        guard let info = Send.object(Classes.named("NSProcessInfo")?.pointer, "processInfo"),
              let text = Send.object(info, "operatingSystemVersionString").map({ String(objCArgument: $0) }) else { return false }
        // "Version 10.5.8 (Build 9L31a)"
        let numbers = text.split(whereSeparator: { !$0.isNumber && $0 != "." }).first?.split(separator: ".").compactMap { Int($0) } ?? []
        guard numbers.count >= 2 else { return false }
        return numbers[0] == 10 && numbers[1] < 11
    }()

    // An explicit icon-and-label mode needs both bands even on a
    // modern desktop. Keep the system default for automatic mode.
    static func showsLabels(_ toolbar: NSToolbar?) -> Bool {
        toolbar?.displayMode == 1 || (classic && toolbar?.displayMode != 2)
    }

    static func height(for toolbar: NSToolbar?) -> CGFloat { showsLabels(toolbar) ? 56 : 38 }
    static var labelFont: NSFont { NSFont.system(size: 11) }
    static var labelHeight: CGFloat { Text.lineHeight(labelFont) }

    var toolbar: NSToolbar? { toolbarObject.map { NSToolbar.objCInstance($0, ownership: .retain) } }

    @ObjCMethod("isFlipped") override func isFlipped() -> Bool { true }

    /// The items left to right: views at their size (within their min and
    /// max), images in a square, flexible spaces sharing what is left of
    /// their section. Tracking separators end a section at their split
    /// view's divider, so the next starts over the next pane.
    /// The width the items were last arranged for.
    var arrangedWidth: CGFloat = -1

    func arrange() {
        guard let toolbar else { return }
        setSemanticContext(4)
        arrangedWidth = bounds.width
        toolbar.loadItems()
        // Views stay where they are when still shown, so a search field
        // keeps its typing as dividers move.
        let shown = toolbar.items.filter(\.visible).compactMap { $0.itemView() }
        for view in subviews where !shown.contains(where: { $0 === view }) { view.removeFromSuperview() }
        buttons = []
        viewLabels = []
        let labeled = Self.showsLabels(toolbar)
        func labelWidth(_ item: NSToolbarItem) -> CGFloat {
            let text = item.label.isEmpty ? item.title : item.label
            return text.isEmpty ? 0 : Text.width(text, font: Self.labelFont) + 8
        }
        func width(_ item: NSToolbarItem) -> CGFloat {
            let base = baseWidth(item)
            return labeled && !item.isFlexibleSpace && !item.isSpace ? max(base, labelWidth(item)) : base
        }
        /// A view item whose max width is beyond its min: it takes spare room.
        func resizable(_ item: NSToolbarItem) -> Bool {
            item.itemView() != nil && item.layoutMaxSize.width > item.layoutMinSize.width && item.layoutMinSize.width > 0
        }
        func baseWidth(_ item: NSToolbarItem) -> CGFloat {
            if item.isFlexibleSpace { return 0 }
            if item.isSpace { return 8 }
            if let view = item.itemView() {
                let intrinsic = Send.size(view.objcObject, "intrinsicContentSize").width
                var width = item.layoutMinSize.width > 0 ? item.layoutMinSize.width : intrinsic > 0 ? intrinsic : view.frame.width
                if item.layoutMaxSize.width > 0 { width = min(max(width, view.frame.width), item.layoutMaxSize.width) }
                return max(width, 20)
            }
            if item.image != nil { return item is NSMenuToolbarItem ? 44 : 32 }
            return max(32, Text.width(item.label, font: NSFont.system(size: 11)) + 8)
        }
        var sections: [(items: [NSToolbarItem], end: CGFloat)] = []
        var current: [NSToolbarItem] = []
        for item in toolbar.items where item.visible {
            if item is NSTrackingSeparatorToolbarItem {
                if let x = item.trackedDividerX(in: self) {
                    sections.append((current, x))
                    current = []
                }
            } else {
                current.append(item)
            }
        }
        sections.append((current, bounds.width))
        var start: CGFloat = 8
        for (items, end) in sections {
            var widths = items.map(width)
            // Too wide for its section: items that can (a search field down
            // to its min size) shrink, the last first.
            var overflow = widths.reduce(0, +) + CGFloat(max(0, items.count - 1)) * 8 - (end - 8 - start)
            for index in items.indices.reversed() where overflow > 0 && items[index].layoutMinSize.width > 0 {
                let give = min(overflow, max(0, widths[index] - items[index].layoutMinSize.width))
                widths[index] -= give
                overflow -= give
            }
            let fixed = widths.reduce(0, +) + CGFloat(max(0, items.count - 1)) * 8
            let flexible = items.filter(\.isFlexibleSpace)
            var extra = max(0, end - 8 - start - fixed)
            let ratio = toolbar.preferredPrincipalItemWidthRatio
            if ratio > 0, let principal = toolbar.centeredItemIdentifier,
               let index = items.firstIndex(where: { $0.identifier == principal && resizable($0) }) {
                let width = min(bounds.width * min(ratio, 1), items[index].layoutMaxSize.width)
                let growth = min(extra, max(0, width - widths[index]))
                widths[index] += growth
                extra -= growth
            }
            // Space left over goes first to views that can grow (a search
            // field's max size beyond its min), as AppKit gives it, each
            // to its max; flexible spaces share what they leave.
            var growing = items.indices.filter { resizable(items[$0]) && widths[$0] < items[$0].layoutMaxSize.width }
            while extra > 0.5, !growing.isEmpty {
                let each = extra / CGFloat(growing.count)
                for index in growing {
                    let give = min(each, items[index].layoutMaxSize.width - widths[index])
                    widths[index] += give
                    extra -= give
                }
                growing = growing.filter { widths[$0] < items[$0].layoutMaxSize.width - 0.5 }
            }
            let share = flexible.isEmpty ? 0 : extra / CGFloat(flexible.count)
            let occupied = items.indices.map { items[$0].isFlexibleSpace ? share : widths[$0] }
            let centered = items.indices.filter {
                toolbar.centeredItemIdentifiers.contains(items[$0].identifier) ||
                    toolbar.centeredItemIdentifier == items[$0].identifier
            }
            var x = start
            for (index, item) in items.enumerated() {
                let w = occupied[index]
                if index == centered.first, let last = centered.last {
                    let groupWidth = occupied[index...last].reduce(0, +) + CGFloat(last - index) * 8
                    let desired = bounds.midX - groupWidth / 2
                    let remaining = occupied[index...].reduce(0, +) + CGFloat(items.count - index - 1) * 8
                    x = max(x, min(desired, end - 8 - remaining))
                }
                if let view = item.itemView() {
                    if view.superview !== self { addSubview(view) }
                    view.translatesAutoresizingMask = true
                    if labeled {
                        // The view at its own width, centered over its
                        // label, in the icons' band.
                        let band = bounds.height - Self.labelHeight - 6
                        let height = min(max(view.frame.height, 22), band)
                        let viewWidth = resizable(item) ? w : min(w, max(baseWidth(item), 20))
                        Send.void(view.objcObject, "setFrame:", rect: CGRect(x: (x + (w - viewWidth) / 2).rounded(), y: (3 + (band - height) / 2).rounded(),
                                                                             width: viewWidth, height: height))
                        viewLabels.append((item, CGRect(x: x, y: 0, width: w, height: bounds.height)))
                    } else {
                        let height = min(max(view.frame.height, 22), bounds.height - 8)
                        Send.void(view.objcObject, "setFrame:", rect: CGRect(x: x, y: ((bounds.height - height) / 2).rounded(), width: w, height: height))
                    }
                } else if !item.isFlexibleSpace && !item.isSpace {
                    buttons.append((item, labeled ? CGRect(x: x, y: 2, width: w, height: bounds.height - 4)
                                                   : CGRect(x: x, y: 5, width: w, height: bounds.height - 10)))
                }
                x += w + 8
            }
            start = max(x, end + 8)
        }
        setNeedsDisplay(true)
    }

    @ObjCMethod("setFrameSize:")
    override func setFrameSize(_ size: CGSize) {
        let old = frame.size
        super.setFrameSize(size)
        if old.width != size.width { arrange() }
    }

    @ObjCMethod("drawRect:")
    override func draw(_ rect: CGRect) {
        guard let context = NSGraphicsContext.currentCG else { return }
        // Resized without hearing of it (its window grew in one go).
        if arrangedWidth != bounds.width { arrange() }
        CG.saveGState(context)
        CG.setFill(context, NSColor.windowBackgroundColor())
        CG.fillRect(context, bounds)
        let window = self.window
        let contentSeparator = window?.contentTitlebarSeparatorStyle() ?? 0
        let separator = NSWindow.TitlebarSeparatorStyle(
            rawValue: contentSeparator == 0 ? window?.titlebarSeparatorStyle() ?? 0 : contentSeparator
        ) ?? .automatic
        if separator != .none {
            let color = NSColor.separatorColor()
            CG.setFill(context, color)
            CG.fillRect(context, CGRect(x: 0, y: bounds.height - 1, width: bounds.width, height: 1))
            if separator == .shadow {
                CG.setFill(context, color.withAlphaComponent(color.alphaComponent() * 0.5))
                CG.fillRect(context, CGRect(x: 0, y: bounds.height - 2, width: bounds.width, height: 1))
            }
        }
        CG.restoreGState(context)
        let selected = toolbar?.selectedItemIdentifier
        if Self.showsLabels(toolbar) {
            for (item, frame) in buttons {
                if item.identifier == selected || item === pressed {
                    CG.fill(CG.roundedRect(frame, radius: 6), NSColor.labelColor().withAlphaComponent(0.12), in: context)
                }
                if let image = item.image {
                    let side = min(32, frame.height - Self.labelHeight - 4)
                    image.draw(in: CGRect(x: (frame.midX - side / 2).rounded(), y: frame.minY + 2, width: side, height: side),
                               fraction: item.enabled ? (item === pressed ? 0.6 : 1) : 0.4)
                }
                drawLabel(item, in: frame)
            }
            for (item, frame) in viewLabels { drawLabel(item, in: frame) }
            return
        }
        for (item, frame) in buttons {
            if item.identifier == selected || item === pressed {
                CG.fill(CG.roundedRect(frame, radius: 6), NSColor.labelColor().withAlphaComponent(0.12), in: context)
            }
            if let image = item.image {
                // Icons alone, as unified toolbars show them; a menu's with
                // a small chevron after.
                let menu = (item as? NSMenuToolbarItem).map { $0.showsIndicator } ?? false
                let iconFrame = CGRect(x: frame.minX, y: frame.minY, width: frame.width - (menu ? 12 : 0), height: frame.height)
                let tint = item.enabled ? NSColor.secondaryLabelColor() : NSColor.tertiaryLabelColor()
                ImageDrawing.draw(image, fitting: iconFrame.insetBy(dx: 4, dy: 3), tint: tint)
                if menu {
                    let path = NSBezierPath()
                    path.move(to: CGPoint(x: frame.maxX - 13, y: frame.midY - 1.5))
                    path.line(to: CGPoint(x: frame.maxX - 10, y: frame.midY + 1.5))
                    path.line(to: CGPoint(x: frame.maxX - 7, y: frame.midY - 1.5))
                    tint.setStroke()
                    path.setLineWidth(1.2)
                    path.stroke()
                }
                continue
            }
            let font = NSFont.system(size: 10)
            let labelHeight = Text.lineHeight(font)
            if let image = item.image {
                ImageDrawing.draw(image, fitting: CGRect(x: frame.minX, y: frame.minY, width: frame.width, height: frame.height - labelHeight))
            }
            var style = TextStyle()
            style.alignment = 1
            style.maximumLines = 1
            style.lineBreakMode = 4
            let color = item.enabled ? NSColor.labelColor() : NSColor.disabledControlTextColor()
            Text.draw([TextRun(text: item.label.isEmpty ? item.title : item.label, font: font, color: color)],
                      in: CGRect(x: frame.minX, y: frame.maxY - labelHeight, width: frame.width, height: labelHeight), style: style)
        }
    }

    /// An item's label along the bottom of its frame, centered.
    func drawLabel(_ item: NSToolbarItem, in frame: CGRect) {
        var style = TextStyle()
        style.alignment = 1
        style.maximumLines = 1
        style.lineBreakMode = 4
        let color = item.enabled ? NSColor.labelColor() : NSColor.disabledControlTextColor()
        let height = Self.labelHeight
        Text.draw([TextRun(text: item.label.isEmpty ? item.title : item.label, font: Self.labelFont, color: color)],
                  in: CGRect(x: frame.minX - 4, y: bounds.height - height - 3, width: frame.width + 8, height: height), style: style)
    }

    /// The item being pressed, drawn darker.
    weak var pressed: NSToolbarItem?

    @ObjCMethod("mouseDown:")
    override func mouseDown(_ eventObject: NSObject?) {
        guard let event = eventObject?.as(NSEvent.self) else { return }
        let point = convert(event.locationInWindow, from: nil)
        guard let (item, frame) = buttons.first(where: { $0.frame.contains(point) }), item.enabled else { return }
        if let menu = (item as? NSMenuToolbarItem)?.menu {
            // Its menu, below it.
            _ = menu.popUp(positioning: nil, at: CGPoint(x: frame.minX, y: frame.maxY + 2), in: self)
            return
        }
        pressed = item
        setNeedsDisplay(true)
    }

    @ObjCMethod("mouseUp:")
    override func mouseUp(_ eventObject: NSObject?) {
        let wasPressed = pressed
        pressed = nil
        setNeedsDisplay(true)
        guard let event = eventObject?.as(NSEvent.self) else { return }
        let point = convert(event.locationInWindow, from: nil)
        guard let (item, _) = buttons.first(where: { $0.frame.contains(point) }), item === wasPressed, item.enabled,
              let action = item.action else { return }
        // A selectable item, as the delegate lists them, becomes the
        // selected one when clicked, as preference windows' panes do.
        if let toolbar = item.toolbar(), let delegate = toolbar.delegateObject,
           Send.responds(delegate, "toolbarSelectableItemIdentifiers:"),
           let selectable = Send.object(delegate, "toolbarSelectableItemIdentifiers:", toolbar.objcObject).map(NSObject.init)?.as(NSArray.self)?.elements,
           selectable.contains(where: { $0.stringValue == item.identifier }) {
            toolbar.setSelectedItemIdentifier(item.identifier)
        }
        _ = App.shared?.sendAction(action, to: item.target.map(NSObject.init), from: item)
    }
}

extension NSObject {
    @ObjCMethod("title") fileprivate func catalystBarButtonTitle() -> String?
    @ObjCMethod("target") fileprivate func catalystBarButtonTarget() -> NSObject?
    @ObjCMethod("action") fileprivate func catalystBarButtonAction() -> ObjCSelector?
    @ObjCMethod("image") fileprivate func catalystBarButtonImage() -> NSObject?
    @ObjCMethod("CGImage") fileprivate func catalystBarButtonCGImage() -> UnsafeMutableRawPointer?
}

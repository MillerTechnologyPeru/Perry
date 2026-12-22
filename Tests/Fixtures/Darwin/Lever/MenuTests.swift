import AppKit
import Foundation

// An object that validates menu items by title and counts the calls.
final class MenuTarget: NSObject, NSMenuItemValidation {
    var performed: [String] = []
    var allowed: Set<String> = []
    var asked: [String] = []
    @objc func act(_ sender: Any?) { performed.append((sender as? NSMenuItem)?.title ?? "?") }
    @objc func other(_ sender: Any?) { performed.append("other") }
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool { asked.append(menuItem.title); return allowed.contains(menuItem.title) }
}

// A target that does not validate: its items are enabled if it responds.
final class PlainTarget: NSObject {
    @objc func act(_ sender: Any?) {}
}

final class MenuDelegateLog: NSObject, NSMenuDelegate {
    var updates = 0
    var claim = false
    func menuNeedsUpdate(_ menu: NSMenu) { updates += 1 }
}

final class TrackingDelegate: NSObject, NSMenuDelegate {
    var log: [String] = []
    var cancelOnOpen = false
    func menuWillOpen(_ menu: NSMenu) {
        log.append("open " + menu.title)
        if cancelOnOpen { menu.cancelTracking() }
    }
    func menuDidClose(_ menu: NSMenu) { log.append("close " + menu.title) }
    func menuNeedsUpdate(_ menu: NSMenu) { log.append("update " + menu.title) }
    func menu(_ menu: NSMenu, willHighlight item: NSMenuItem?) { log.append("highlight " + (item?.title ?? "-") + (menu.highlightedItem === item ? "" : "?")) }
}

final class FillingDelegate: NSObject, NSMenuDelegate {
    var count = 0
    func numberOfItems(in menu: NSMenu) -> Int { count }
    func menu(_ menu: NSMenu, update item: NSMenuItem, at index: Int, shouldCancel: Bool) -> Bool { item.title = "Made \(index)"; return index < 1 }
}

func keyCode(_ code: UInt16, _ characters: String = "") -> NSEvent {
    NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!
}

func mouse(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat) -> NSEvent {
    NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: y), modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
}

func keyDown(_ characters: String, flags: NSEvent.ModifierFlags, ignoring: String? = nil) -> NSEvent {
    NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil, characters: characters, charactersIgnoringModifiers: ignoring ?? characters, isARepeat: false, keyCode: 1)!
}

func runMenuTests() {
    _ = NSApplication.shared
    let act = Selector(("act:"))

    // Items.
    // QUIRK: a plain NSMenuItem() is titled "NSMenuItem", enabled, with the command key as its modifier mask (observed 27.0.1).
    let plain = NSMenuItem()
    check(plain.title == "NSMenuItem" && plain.isEnabled && !plain.isHidden && plain.state == .off, "a plain item is enabled and titled NSMenuItem")
    check(plain.keyEquivalent == "" && plain.keyEquivalentModifierMask == .command && plain.action == nil && plain.tag == 0 && plain.indentationLevel == 0, "a plain item has no key and the command mask")
    check(!plain.allowsKeyEquivalentWhenHidden && plain.menu == nil && plain.submenu == nil && !plain.hasSubmenu, "a plain item is in no menu and has no submenu")
    check(NSControl.StateValue.on.rawValue == 1 && NSControl.StateValue.off.rawValue == 0 && NSControl.StateValue.mixed.rawValue == -1, "state values")
    let sep = NSMenuItem.separator()
    check(sep.isSeparatorItem && sep.title == "" && !sep.isEnabled && !NSMenuItem().isSeparatorItem, "a separator has no title and is not enabled")
    // QUIRK: a section header is enabled, unlike a separator (observed 27.0.1).
    let header = NSMenuItem.sectionHeader(title: "Head")
    check(header.isSectionHeader && header.isEnabled && header.title == "Head" && !plain.isSectionHeader, "a section header is enabled")
    let upper = NSMenuItem(title: "T", action: act, keyEquivalent: "A")
    check(upper.keyEquivalent == "A" && upper.keyEquivalentModifierMask == .command && upper.action == act, "an item keeps the key equivalent as given")
    check(NSMenuItem(title: "T", action: nil, keyEquivalent: "ab").keyEquivalent == "ab", "a key equivalent of several characters is kept")
    // QUIRK: a level above 15 is kept as 15 (observed 27.0.1); a negative one raises there and is 0 here.
    let indented = NSMenuItem()
    indented.indentationLevel = 16
    check(indented.indentationLevel == 15, "indentation stops at 15")
    indented.representedObject = "object"
    indented.toolTip = "tip"
    check(indented.representedObject as? String == "object" && indented.toolTip == "tip", "represented object and tool tip are kept")

    // Menus.
    let menu = NSMenu(title: "Main")
    check(menu.title == "Main" && menu.autoenablesItems && menu.showsStateColumn && menu.minimumWidth == 0 && menu.supermenu == nil && menu.delegate == nil && menu.numberOfItems == 0, "menu defaults")
    check(NSMenu().title == "", "a menu has an empty title by default")
    var notices: [(String, Int)] = []
    let observers = ["NSMenuDidAddItemNotification", "NSMenuDidRemoveItemNotification", "NSMenuDidChangeItemNotification"].map { name in
        NotificationCenter.default.addObserver(forName: Notification.Name(name), object: menu, queue: nil) { notices.append((name, $0.userInfo?["NSMenuItemIndex"] as? Int ?? -9)) }
    }
    let one = NSMenuItem(title: "One", action: nil, keyEquivalent: "")
    menu.addItem(one)
    check(one.menu === menu && menu.items == [one] && menu.numberOfItems == 1 && notices.count == 1 && notices[0] == ("NSMenuDidAddItemNotification", 0), "adding an item sets its menu and tells observers its index")
    let two = menu.addItem(withTitle: "Two", action: act, keyEquivalent: "2")
    let zero = menu.insertItem(withTitle: "Zero", action: nil, keyEquivalent: "", at: 0)
    check(menu.items == [zero, one, two] && menu.item(at: 1) === one, "items go where they are put")
    two.tag = 7
    check(menu.index(of: two) == 2 && menu.index(of: plain) == -1 && menu.indexOfItem(withTitle: "One") == 1 && menu.indexOfItem(withTitle: "none") == -1 && menu.indexOfItem(withTag: 7) == 2 && menu.indexOfItem(withTag: 8) == -1, "indexes of items, -1 when absent")
    check(menu.item(withTitle: "Two") === two && menu.item(withTitle: "x") == nil && menu.item(withTag: 7) === two && menu.item(withTag: 9) == nil, "items by title and tag")
    let owner = MenuTarget()
    two.target = owner
    check(menu.indexOfItem(withTarget: owner, andAction: act) == 2 && menu.indexOfItem(withTarget: owner, andAction: Selector(("other:"))) == -1, "an item by target and action")
    notices = []
    one.title = "Uno"
    one.title = "Uno"
    one.state = .on
    one.isEnabled = false
    check(notices.map { $0.0 } == Array(repeating: "NSMenuDidChangeItemNotification", count: 3) && notices.allSatisfy { $0.1 == 1 }, "a change that changes something tells observers, once")
    one.title = "One"
    one.state = .off
    one.isEnabled = true
    notices = []
    menu.removeItem(one)
    check(one.menu == nil && menu.items == [zero, two] && notices.count == 1 && notices[0] == ("NSMenuDidRemoveItemNotification", 1), "removing an item clears its menu and tells observers")
    menu.removeItem(at: 0)
    check(menu.items == [two] && zero.menu == nil, "removing by index")
    menu.removeAllItems()
    check(menu.numberOfItems == 0 && two.menu == nil, "removing all items clears their menus")
    menu.items = [zero, one]
    check(menu.items == [zero, one] && one.menu === menu, "the items can be set")
    menu.removeAllItems()
    for token in observers { NotificationCenter.default.removeObserver(token) }

    // Submenus.
    let bar = NSMenu(title: "bar")
    let file = NSMenuItem(title: "File", action: nil, keyEquivalent: "")
    let fileMenu = NSMenu(title: "File")
    bar.addItem(file)
    file.submenu = fileMenu
    check(file.hasSubmenu && fileMenu.supermenu === bar && file.submenu === fileMenu, "a submenu knows the menu above it")
    let inner = fileMenu.addItem(withTitle: "Inner", action: nil, keyEquivalent: "")
    check(inner.parent === file && file.parent == nil, "an item knows the item that opens its menu")
    file.isHidden = true
    check(inner.isHiddenOrHasHiddenAncestor && !inner.isHidden, "an item under a hidden item is hidden too")
    file.isHidden = false
    bar.setSubmenu(nil, for: file)
    check(!file.hasSubmenu && fileMenu.supermenu == nil, "taking the submenu away clears the link")
    bar.setSubmenu(fileMenu, for: file)

    // Copying.
    let source = NSMenuItem(title: "Src", action: act, keyEquivalent: "s")
    source.target = owner
    source.tag = 4
    bar.addItem(source)
    let itemCopy = source.copy() as! NSMenuItem
    check(itemCopy !== source && itemCopy.title == "Src" && itemCopy.keyEquivalent == "s" && itemCopy.target === owner && itemCopy.action == act && itemCopy.tag == 4 && itemCopy.menu == nil, "an item copy keeps its settings and is in no menu")
    bar.autoenablesItems = false
    let menuCopy = bar.copy() as! NSMenu
    check(menuCopy !== bar && menuCopy.title == "bar" && !menuCopy.autoenablesItems && menuCopy.numberOfItems == 2 && menuCopy.items[0] !== file && menuCopy.items[0].title == "File" && menuCopy.items[0].submenu?.numberOfItems == 1, "a menu copy has copies of the items, submenus included")
    bar.autoenablesItems = true

    // Validation (update).
    let target = MenuTarget()
    let plainTarget = PlainTarget()
    let validated = NSMenu(title: "v")
    let yes = validated.addItem(withTitle: "Yes", action: act, keyEquivalent: ""); yes.target = target
    let no = validated.addItem(withTitle: "No", action: act, keyEquivalent: ""); no.target = target
    let mute = validated.addItem(withTitle: "Mute", action: Selector(("missing:")), keyEquivalent: ""); mute.target = target
    let free = validated.addItem(withTitle: "Free", action: act, keyEquivalent: ""); free.target = plainTarget
    let nothing = validated.addItem(withTitle: "Nothing", action: nil, keyEquivalent: "")
    let opens = validated.addItem(withTitle: "Opens", action: nil, keyEquivalent: ""); opens.submenu = NSMenu(title: "sub")
    let deep = opens.submenu!.addItem(withTitle: "Deep", action: act, keyEquivalent: ""); deep.target = target
    target.allowed = ["Yes", "Deep"]
    validated.update()
    check(yes.isEnabled && !no.isEnabled, "an item is enabled as its target says")
    check(!mute.isEnabled && free.isEnabled && !nothing.isEnabled && opens.isEnabled, "no response is disabled, no validation enabled, no action disabled, a submenu enabled")
    check(deep.isEnabled && target.asked == ["Yes", "No", "Deep"], "the items, submenus included, are asked in order")
    validated.autoenablesItems = false
    yes.isEnabled = false
    target.asked = []
    validated.update()
    check(!yes.isEnabled && target.asked == ["Deep"], "a menu that does not autoenable leaves its items alone")
    let delegateLog = MenuDelegateLog()
    validated.delegate = delegateLog
    validated.update()
    check(delegateLog.updates == 0, "update does not call the delegate")

    // Key equivalents.
    let keys = NSMenu(title: "keys")
    let hit = MenuTarget()
    hit.allowed = ["s", "S", "Return", "Opt", "Ctl", "Dup1", "Dup2", "Hidden", "Off", "Back", "Deep"]
    func add(_ title: String, _ key: String, _ mask: NSEvent.ModifierFlags = .command, in menu: NSMenu = keys) -> NSMenuItem {
        let item = menu.addItem(withTitle: title, action: act, keyEquivalent: key)
        item.target = hit
        item.keyEquivalentModifierMask = mask
        return item
    }
    _ = add("s", "s")
    _ = add("S", "S")
    _ = add("Return", "\r")
    _ = add("Opt", "o", [.command, .option])
    _ = add("Ctl", "c", [.command, .control])
    _ = add("Back", "\u{8}")
    _ = add("Off", "f")
    hit.allowed.remove("Off")
    _ = add("Dup1", "d")
    _ = add("Dup2", "d")
    let hidden = add("Hidden", "h"); hidden.isHidden = true
    let sub = NSMenu(title: "sub")
    _ = add("Deep", "e", in: sub)
    let host = keys.addItem(withTitle: "Host", action: nil, keyEquivalent: ""); host.submenu = sub
    func press(_ characters: String, _ flags: NSEvent.ModifierFlags, ignoring: String? = nil) -> Bool {
        hit.performed = []
        return keys.performKeyEquivalent(with: keyDown(characters, flags: flags, ignoring: ignoring))
    }
    check(press("s", .command) && hit.performed == ["s"], "a key equivalent with its modifier is performed")
    check(press("S", [.command, .shift], ignoring: "s") && hit.performed == ["s"], "shift does not count: command-shift-s matches the item s")
    check(press("S", [.command, .shift], ignoring: "S") && hit.performed == ["S"], "an upper-case item matches an upper-case key")
    check(!press("s", []) && hit.performed.isEmpty, "the command key is needed")
    check(!press("s", [.command, .option]) && !press("s", [.command, .control]), "other modifiers must not be there")
    check(press("o", [.command, .option]) && hit.performed == ["Opt"], "an item with option needs option")
    check(!press("o", .command), "and not without it")
    check(press("c", [.command, .control]) && hit.performed == ["Ctl"], "an item with control needs control")
    check(press("s", [.command, .capsLock, .numericPad, .function]) && hit.performed == ["s"], "caps lock, numeric pad and function do not count")
    check(press("\r", .command) && hit.performed == ["Return"], "return is a key equivalent")
    check(press("\u{8}", .command) && hit.performed == ["Back"] && !press("\u{7f}", .command), "a delete key is matched exactly")
    check(press("d", .command) && hit.performed == ["Dup1"], "the first of two items with a key wins")
    check(press("h", .command) && hit.performed == ["Hidden"], "a hidden item still matches")
    check(press("e", .command) && hit.performed == ["Deep"], "an item in a submenu matches")
    check(press("f", .command) && hit.performed.isEmpty, "a disabled item that matches ends the search without performing")
    check(!press("z", .command), "no item, no match")
    check(!keys.performKeyEquivalent(with: NSEvent.keyEvent(with: .keyUp, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: 0, context: nil, characters: "s", charactersIgnoringModifiers: "s", isARepeat: false, keyCode: 1)!), "a key up is not a key equivalent")
    check(!keys.performKeyEquivalent(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 1)!), "an empty key matches nothing")

    // Notifications around a performed action.
    var around: [String] = []
    let willToken = NotificationCenter.default.addObserver(forName: Notification.Name("NSMenuWillSendActionNotification"), object: keys, queue: nil) { around.append("will:" + (($0.userInfo?["MenuItem"] as? NSMenuItem)?.title ?? "?")) }
    let didToken = NotificationCenter.default.addObserver(forName: Notification.Name("NSMenuDidSendActionNotification"), object: keys, queue: nil) { around.append("did:" + (($0.userInfo?["MenuItem"] as? NSMenuItem)?.title ?? "?")) }
    _ = press("s", .command)
    check(around == ["will:s", "did:s"], "observers hear before and after an action")
    around = []
    hit.performed = []
    keys.performActionForItem(at: 0)
    check(hit.performed == ["s"], "performing by index sends the action")
    keys.performActionForItem(at: 6)
    check(around == ["will:s", "did:s"], "a disabled item is not performed by index")
    NotificationCenter.default.removeObserver(willToken)
    NotificationCenter.default.removeObserver(didToken)

    // The delegate's say.
    let ruled = NSMenu(title: "ruled")
    let ruledDelegate = MenuDelegateLog()
    ruled.delegate = ruledDelegate
    _ = ruled.performKeyEquivalent(with: keyDown("x", flags: .command))
    check(ruledDelegate.updates == 1, "a delegate without a say about key equivalents is asked to update first")

    check(NSProtocolFromString("NSMenuItemValidation") != nil && NSProtocolFromString("NSMenuDelegate") != nil && NSProtocolFromString("NSValidatedUserInterfaceItem") != nil && NSProtocolFromString("NSUserInterfaceValidations") != nil, "the protocols exist")

    runMenuTrackingTests()
}

func runMenuTrackingTests() {
    let app = NSApplication.shared
    let act = Selector(("act:"))

    // Sizes, as NSMenu.size reports them on macOS 27.0.1.
    let sized = NSMenu(title: "sized")
    check(sized.size == NSSize(width: 16, height: 10), "an empty menu is 16 by 10")
    let hello = sized.addItem(withTitle: "Hello", action: nil, keyEquivalent: "")
    check(sized.size == NSSize(width: 63, height: 34), "a menu of one item is 63 by 34")
    sized.addItem(.separator())
    check(sized.size.height == 45, "a separator adds 11")
    hello.isHidden = true
    check(sized.size.height == 21, "a hidden item takes no room")
    sized.minimumWidth = 200
    check(sized.size.width == 200, "the minimum width holds")
    check(sized.font.pointSize == 13 && sized.font == NSFont.menuFont(ofSize: 0), "the font is the menu font")
    sized.font = NSFont.systemFont(ofSize: 20)
    check(sized.font.pointSize == 20, "a font can be set")
    sized.font = nil
    check(sized.font.pointSize == 13, "nil sets the font back")

    // The menu bar.
    check(NSMenu.menuBarVisible() && sized.menuBarHeight == 0, "the menu bar shows, and a menu that is not the main menu has no bar height")
    let previousMain = app.mainMenu
    let main = NSMenu(title: "Main")
    app.mainMenu = main
    check(main.menuBarHeight == 30, "the main menu's bar is 30 high")
    NSMenu.setMenuBarVisible(false)
    check(!NSMenu.menuBarVisible() && main.menuBarHeight == 0, "a hidden menu bar has no height")
    NSMenu.setMenuBarVisible(true)

    let appItem = main.addItem(withTitle: "", action: nil, keyEquivalent: "")
    let appMenu = NSMenu(title: "")
    appItem.submenu = appMenu
    let quitTarget = MenuTarget()
    quitTarget.allowed = ["Quit"]
    let quit = appMenu.addItem(withTitle: "Quit", action: act, keyEquivalent: "q")
    quit.target = quitTarget
    let fileItem = main.addItem(withTitle: "", action: nil, keyEquivalent: "")
    fileItem.submenu = NSMenu(title: "File")
    let closeItem = fileItem.submenu!.addItem(withTitle: "Close", action: act, keyEquivalent: "w")
    closeItem.target = quitTarget
    app.mainMenu = previousMain

    // Tracking with keys: down, down, return chooses the second item that can be chosen.
    let tracked = NSMenu(title: "tracked")
    let target = MenuTarget()
    target.allowed = ["One", "Two", "Sub item"]
    for title in ["One", "Off", "Two"] {
        let item = tracked.addItem(withTitle: title, action: act, keyEquivalent: "")
        item.target = target
    }
    let delegate = TrackingDelegate()
    tracked.delegate = delegate
    app.discardEvents(matching: .any, before: nil)
    for event in [keyCode(0x7D), keyCode(0x7D), keyCode(0x24, "\r")] { app.postEvent(event, atStart: false) }
    check(tracked.popUp(positioning: nil, at: NSPoint(x: 100, y: 500), in: nil) && target.performed == ["Two"], "the arrow keys skip a disabled item and return chooses")
    check(delegate.log == ["update tracked", "open tracked", "highlight One", "highlight Two", "highlight -", "close tracked"], "the delegate hears of opening, highlights and closing")
    check(tracked.highlightedItem == nil && tracked.items.allSatisfy { !$0.isHighlighted }, "nothing is highlighted once the menu closes")

    // Escape, and a click away, cancel.
    target.performed = []
    app.postEvent(keyCode(0x35, "\u{1b}"), atStart: false)
    check(!tracked.popUp(positioning: nil, at: NSPoint(x: 100, y: 500), in: nil) && target.performed.isEmpty, "escape cancels")
    app.postEvent(mouse(.leftMouseDown, 900, 50), atStart: false)
    check(!tracked.popUp(positioning: nil, at: NSPoint(x: 100, y: 500), in: nil), "a click outside the menu cancels")


    // Positioning an item puts it under the location, highlighted.
    target.performed = []
    app.postEvent(keyCode(0x24, "\r"), atStart: false)
    check(tracked.popUp(positioning: tracked.items[2], at: NSPoint(x: 100, y: 500), in: nil) && target.performed == ["Two"], "the positioned item starts highlighted")

    // Type-select, a submenu opened with the right arrow.
    let host = tracked.addItem(withTitle: "Sub", action: nil, keyEquivalent: "")
    host.submenu = NSMenu(title: "inner")
    let inner = host.submenu!.addItem(withTitle: "Sub item", action: act, keyEquivalent: "")
    inner.target = target
    target.performed = []
    delegate.log = []
    host.submenu!.delegate = delegate
    for event in [keyCode(0, "s"), keyCode(0x7C), keyCode(0x24, "\r")] { app.postEvent(event, atStart: false) }
    check(tracked.popUp(positioning: nil, at: NSPoint(x: 100, y: 500), in: nil) && target.performed == ["Sub item"], "typing selects an item and the right arrow enters its submenu")
    check(delegate.log.contains("open inner") && delegate.log.contains("close inner"), "a submenu's delegate hears it open and close")

    // Cancelling from the delegate ends tracking without a choice.
    delegate.cancelOnOpen = true
    target.performed = []
    check(!tracked.popUp(positioning: nil, at: NSPoint(x: 100, y: 500), in: nil) && target.performed.isEmpty, "cancelTracking ends tracking")
    delegate.cancelOnOpen = false
    tracked.delegate = nil

    // A delegate that gives the number of items fills them before the menu opens.
    let filled = NSMenu(title: "filled")
    let filler = FillingDelegate()
    filler.count = 3
    filled.delegate = filler
    app.postEvent(keyCode(0x35, "\u{1b}"), atStart: false)
    _ = filled.popUp(positioning: nil, at: .zero, in: nil)
    check(filled.items.map(\.title) == ["Made 0", "Made 1", ""], "numberOfItemsInMenu: and menu:updateItem: fill the menu, until the delegate answers no")
    check(!NSMenu(title: "empty").popUp(positioning: nil, at: .zero, in: nil), "an empty menu does not open")

    // The new item properties.
    let item = NSMenuItem(title: "Props", action: nil, keyEquivalent: "")
    check(item.attributedTitle == nil && item.subtitle == nil && item.image == nil && !item.isAlternate && item.view == nil && !item.isHighlighted && item.identifier == nil, "item defaults")
    check(item.allowsAutomaticKeyEquivalentLocalization && item.allowsAutomaticKeyEquivalentMirroring && item.userKeyEquivalent == "" && NSMenuItem.usesUserKeyEquivalents, "key equivalent defaults")
    item.attributedTitle = NSAttributedString(string: "Rich")
    item.isAlternate = true
    item.identifier = NSUserInterfaceItemIdentifier("props")
    check(item.attributedTitle?.string == "Rich" && item.isAlternate && item.identifier?.rawValue == "props", "item properties are kept")

    // Coding.
    let archived = NSMenu(title: "Archived")
    let first = archived.addItem(withTitle: "First", action: act, keyEquivalent: "f")
    first.tag = 3
    first.state = .on
    first.keyEquivalentModifierMask = [.command, .option]
    archived.addItem(.separator())
    let nested = archived.addItem(withTitle: "Nested", action: nil, keyEquivalent: "")
    nested.submenu = NSMenu(title: "Inner")
    _ = nested.submenu!.addItem(withTitle: "Deep", action: nil, keyEquivalent: "")
    let data = try? NSKeyedArchiver.archivedData(withRootObject: archived, requiringSecureCoding: false)
    let unarchiver = data.flatMap { try? NSKeyedUnarchiver(forReadingFrom: $0) }
    unarchiver?.requiresSecureCoding = false
    let restored = unarchiver?.decodeObject(forKey: NSKeyedArchiveRootObjectKey) as? NSMenu
    check(restored?.title == "Archived" && restored?.numberOfItems == 3, "a menu comes back from an archive with its items")
    let back = restored?.items.first
    check(back?.title == "First" && back?.action == act && back?.keyEquivalent == "f" && back?.tag == 3 && back?.state == .on && back?.keyEquivalentModifierMask == [.command, .option] && back?.menu === restored, "an item comes back with its settings")
    check(restored?.items[1].isSeparatorItem == true && restored?.items[2].submenu?.items.first?.title == "Deep" && restored?.items[2].submenu?.supermenu === restored, "separators and submenus come back")
}

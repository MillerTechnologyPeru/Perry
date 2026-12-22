import AppKit
import Foundation

// Tables, outlines, their controllers, menus and their cells and badges,
// collection view items, dictionary controllers and color pickers: the
// members beyond the common path. Values marked QUIRK were read from the
// system's AppKit (macOS 27.0.1) through its public API, with the same calls.

/// A table data source and delegate that gives every cell 0 and writes down what it is told.
final class ListTableSource: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    var log: [String] = []
    var refusesEditing = false
    func numberOfRows(in tableView: NSTableView) -> Int { 5 }
    func tableView(_ tableView: NSTableView, objectValueFor tableColumn: NSTableColumn?, row: Int) -> Any? { 0 }
    func tableView(_ tableView: NSTableView, setObjectValue object: Any?, for tableColumn: NSTableColumn?, row: Int) {
        log.append("set \(object ?? "nil") \(tableColumn?.identifier.rawValue ?? "") \(row)")
    }
    func control(_ control: NSControl, textShouldBeginEditing fieldEditor: NSText) -> Bool {
        log.append("shouldBegin")
        return !refusesEditing
    }
    func control(_ control: NSControl, textShouldEndEditing fieldEditor: NSText) -> Bool {
        log.append("shouldEnd")
        return true
    }
    func controlTextDidBeginEditing(_ notification: Notification) {
        log.append("didBegin \(notification.userInfo?["NSFieldEditor"] != nil)")
    }
    func controlTextDidChange(_ notification: Notification) { log.append("didChange") }
    @objc func act(_ sender: Any?) { log.append("action") }
}

/// A data source and delegate of two rows of labels.
final class ListViewSource: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    func numberOfRows(in tableView: NSTableView) -> Int { 2 }
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? { NSTextField(frame: .zero) }
}

/// A menu delegate that reads the properties to update while it is asked to update.
final class ListMenuDelegate: NSObject, NSMenuDelegate {
    var properties: NSMenu.Properties?
    func menuNeedsUpdate(_ menu: NSMenu) { properties = menu.propertiesToUpdate }
}

/// A picker whose view is 120 by 80.
final class ListColorPicker: NSColorPicker {
    @objc func provideNewView(_ initialRequest: Bool) -> NSView { NSView(frame: NSRect(x: 0, y: 0, width: 120, height: 80)) }
}

func runListControlTests() {
    // Columns and row views.
    let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("a"))
    check((column.value(forKey: "resizable") as? Bool == true) && column.resizingMask == [.autoresizingMask, .userResizingMask], "a new column can be resized")
    column.setValue(false, forKey: "resizable")
    check(column.value(forKey: "resizable") as? Bool == false && column.resizingMask.isEmpty, "QUIRK: not resizable clears the mask")
    column.setValue(true, forKey: "resizable")
    check(column.resizingMask == [.autoresizingMask, .userResizingMask], "resizable sets both kinds")
    column.resizingMask = .autoresizingMask
    check((column.value(forKey: "resizable") as? Bool == true), "any kind counts as resizable")
    check(NSTableRowView().draggingDestinationFeedbackStyle == .regular, "QUIRK: a row view's drop feedback starts regular")

    // Tables.
    let table = NSTableView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
    let first = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("a")), second = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("b"))
    let checkCell = NSButtonCell()
    checkCell.setButtonType(.switch)
    second.dataCell = checkCell
    table.addTableColumn(first)
    table.addTableColumn(second)
    let source = ListTableSource()
    table.dataSource = source
    table.delegate = source
    table.target = source
    table.action = #selector(ListTableSource.act(_:))
    table.reloadData()
    check(!table.rowActionsVisible && !table.usesStaticContents && table.focusedColumn() == -1, "QUIRK: a new table's row actions, contents and focus")
    let onCell = NSPoint(x: table.rect(ofRow: 2).minX + 5, y: table.rect(ofRow: 2).midY)
    check(table.canDragRows(with: IndexSet(integer: 0), at: onCell) && table.canDragRows(with: IndexSet(), at: onCell), "QUIRK: rows can be dragged from any row")
    check(!table.canDragRows(with: IndexSet(integer: 0), at: NSPoint(x: 5, y: table.rect(ofRow: 4).maxY + 5)), "not from past the rows")
    check(table.canDragRows(with: IndexSet(integer: 0), at: NSPoint(x: table.rect(ofColumn: 1).maxX + 5, y: onCell.y)), "QUIRK: but from a row past the columns")
    checkRaises("table-row-actions", "NSInternalInconsistencyException", "QUIRK: a table of cells has no row actions") { table.rowActionsVisible = false }
    let viewTable = NSTableView()
    viewTable.addTableColumn(NSTableColumn(identifier: NSUserInterfaceItemIdentifier("v")))
    let viewSource = ListViewSource()
    viewTable.delegate = viewSource
    viewTable.dataSource = viewSource
    viewTable.reloadData()
    viewTable.rowActionsVisible = false
    checkRaises("table-row-actions-shown", "NSTableViewException", "QUIRK: row actions cannot be shown by setting") { viewTable.rowActionsVisible = true }
    check(!viewTable.rowActionsVisible, "the row actions stay hidden")
    table.usesStaticContents = true
    table.setFocusedColumn(7)
    check(table.usesStaticContents && table.focusedColumn() == 7, "QUIRK: any focused column is kept")
    check((table.perform(NSSelectorFromString("selectedColumnEnumerator"))?.takeUnretainedValue() as? NSEnumerator)?.allObjects as? [NSNumber] == table.selectedColumnIndexes.map { NSNumber(value: $0) }, "the enumerator gives the selected columns")
    table.setValue(true, forKey: "autoresizesAllColumnsToFit")
    check((table.value(forKey: "autoresizesAllColumnsToFit") as? Bool == true) && table.columnAutoresizingStyle == .uniformColumnAutoresizingStyle, "QUIRK: fitting all columns is the uniform style")
    table.setValue(false, forKey: "autoresizesAllColumnsToFit")
    check(table.value(forKey: "autoresizesAllColumnsToFit") as? Bool == false && table.columnAutoresizingStyle == .lastColumnOnlyAutoresizingStyle, "QUIRK: not fitting them is the last-column style")
    for (style, fits) in [(NSTableView.ColumnAutoresizingStyle.reverseSequentialColumnAutoresizingStyle, true), (.firstColumnOnlyAutoresizingStyle, false), (.noColumnAutoresizing, false)] {
        table.columnAutoresizingStyle = style
        check((table.value(forKey: "autoresizesAllColumnsToFit") as? Bool == true) == fits, "QUIRK: whether style \(style.rawValue) fits all columns")
    }
    if let textCell = table.preparedCell(atColumn: 0, row: 0) {
        check(table.shouldFocusCell(textCell, atColumn: 0, row: 0), "a text cell of an editable column takes the focus")
        first.isEditable = false
        check(!table.shouldFocusCell(textCell, atColumn: 0, row: 0), "QUIRK: not in a column that is not editable")
        first.isEditable = true
    } else {
        check(false, "a prepared cell")
    }
    check(!table.shouldFocusCell(checkCell, atColumn: 1, row: 0), "QUIRK: a button cell never takes the focus")
    let editor = NSText()
    source.refusesEditing = true
    check(!table.textShouldBeginEditing(editor) && table.textShouldEndEditing(editor), "QUIRK: the delegate is asked before editing begins but not before it ends")
    table.textDidBeginEditing(Notification(name: Notification.Name("NSTextDidBeginEditingNotification"), object: editor))
    table.textDidChange(Notification(name: Notification.Name("NSTextDidChangeNotification"), object: editor))
    table.performClickOnCell(atColumn: 1, row: 2)
    table.performClickOnCell(atColumn: 0, row: 3)
    check(source.log == ["shouldBegin", "didBegin true", "didChange", "set 1 b 2"], "QUIRK: a click on a check box cell gives the data source the new state, and no action is sent: \(source.log)")
    let event = NSEvent.mouseEvent(with: .leftMouseDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    var offset = NSPoint.zero
    let oneCell = table.dragImageForRows(with: IndexSet(integer: 1), tableColumns: [first], event: event, offset: &offset)
    check(oneCell.size == table.frameOfCell(atColumn: 0, row: 1).size, "a drag image of one cell is its size")
    let twoRows = table.dragImageForRows(with: IndexSet([1, 2]), tableColumns: table.tableColumns, event: event, offset: &offset)
    check(twoRows.size == table.frameOfCell(atColumn: 0, row: 1).union(table.frameOfCell(atColumn: 1, row: 2)).size, "a drag image holds every cell")

    // Outlines.
    let outline = NSOutlineView()
    // The outline's own declarations of these name the same properties as the table's, so they are reached by key.
    check(outline.value(forKey: "userInterfaceLayoutDirection") as? Int == 0 && outline.value(forKey: "delegate") == nil && outline.value(forKey: "dataSource") == nil, "a new outline")
    outline.setValue(1, forKey: "userInterfaceLayoutDirection")
    check(outline.value(forKey: "userInterfaceLayoutDirection") as? Int == 1, "an outline's direction")

    // Controllers.
    let objects = NSObjectController(content: nil)
    check(objects.fetchPredicate == nil && !objects.usesLazyFetching, "QUIRK: no fetch predicate, no lazy fetching")
    objects.fetchPredicate = NSPredicate(value: true)
    objects.usesLazyFetching = true
    check(objects.fetchPredicate == NSPredicate(value: true) && objects.usesLazyFetching, "fetch settings are kept")
    checkRaises("controller-default-fetch", "NSInternalInconsistencyException", "QUIRK: no fetch request without a context") {
        _ = NSObjectController(content: nil).defaultFetchRequest()
    }
    checkRaises("controller-fetch", "NSInternalInconsistencyException", "QUIRK: no fetch without a context") {
        _ = try? NSObjectController(content: nil).fetch(with: nil, merge: false)
    }
    let tree = NSTreeController()
    check(tree.content == nil && tree.selectedObjects.isEmpty, "a new tree controller")
    tree.content = NSMutableArray(array: [NSMutableDictionary(dictionary: ["name": "a"])])
    tree.childrenKeyPath = "kids"
    _ = tree.setSelectionIndexPath(IndexPath(index: 0))
    check((tree.selectedObjects.first as? NSDictionary)?["name"] as? String == "a", "the selected object")
    tree.add(nil)
    check((tree.content as? NSArray)?.count == 1, "QUIRK: adding waits for the run loop")
    RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.1))
    check((tree.content as? NSArray)?.count == 2 && tree.selectionIndexPath == IndexPath(index: 1), "the new object is added and selected")
    tree.remove(nil)
    check((tree.content as? NSArray)?.count == 1, "QUIRK: removing happens at once")

    // Menus.
    let menu = NSMenu(title: "T")
    check(menu.presentationStyle == .regular && menu.selectionMode == .automatic && menu.selectedItems.isEmpty, "QUIRK: a new menu's selection settings")
    if #available(macOS 15.2, *) {
        check(menu.automaticallyInsertsWritingToolsItems, "QUIRK: writing tools are put in menus")
        menu.automaticallyInsertsWritingToolsItems = false
        check(!menu.automaticallyInsertsWritingToolsItems, "writing tools can be left out")
    }
    let (a, b, c) = (menu.addItem(withTitle: "A", action: nil, keyEquivalent: ""), menu.addItem(withTitle: "B", action: nil, keyEquivalent: ""), menu.addItem(withTitle: "C", action: nil, keyEquivalent: ""))
    let states = { [a, b, c].map(\.state.rawValue) }
    menu.selectedItems = [a]
    check(states() == [1, 0, 0] && menu.selectedItems == [a], "selecting an item turns it on")
    menu.selectedItems = [a]
    check(states() == [0, 0, 0] && menu.selectedItems.isEmpty, "QUIRK: selecting an item that is on turns it off")
    menu.selectedItems = [a, b]
    check(states() == [1, 1, 0], "selecting several")
    c.state = .mixed
    menu.selectedItems = [c]
    check(states() == [0, 0, 1], "QUIRK: items not given go off, a mixed one goes on")
    let separator = NSMenuItem.separator()
    menu.addItem(separator)
    separator.state = .on
    let hidden = menu.addItem(withTitle: "H", action: nil, keyEquivalent: "")
    hidden.state = .on
    hidden.isHidden = true
    check(menu.selectedItems == [c, separator, hidden], "QUIRK: separators and hidden items that are on count as selected")
    checkRaises("menu-properties", "NSGenericException", "QUIRK: the properties to update only inside menuNeedsUpdate:") {
        _ = NSMenu(title: "").propertiesToUpdate
    }
    var handled = 0
    let palette = NSMenu.__paletteMenu(with: [.red, .blue], titles: ["Red", "Blue"], selectionHandler: { _ in handled += 1 })
    let paletteTitles = palette.items.map { $0.title }
    check(paletteTitles == ["Red", "Blue"] && palette.presentationStyle == .palette && palette.selectionMode == .selectAny, "QUIRK: a palette menu")
    check(palette.items.allSatisfy { $0.action == nil && $0.image == nil }, "QUIRK: a palette menu's items have no action or image")
    palette.selectedItems = [palette.items[0]]
    check(handled == 0, "QUIRK: setting the selection does not run the handler")
    palette.performActionForItem(at: 1)
    let paletteStates: [NSControl.StateValue] = palette.items.map { $0.state }
    check(handled == 1 && paletteStates == [.on, .on], "choosing a palette item switches it and runs the handler")
    let template = NSImage(size: NSSize(width: 8, height: 8))
    let tinted = NSMenu.__paletteMenu(with: [.red, .green], titles: ["R"], templateImage: template, selectionHandler: nil)
    let tintedTitles = tinted.items.map { $0.title }
    check(tintedTitles == ["R", ""] && tinted.items.allSatisfy { $0.image === template }, "QUIRK: an item for each color, untitled past the titles, showing the template")
    if #available(macOS 15.2, *) {
        let tools = NSMenuItem.writingToolsItems
        check(tools.count == 1 && tools[0].title == "Writing Tools" && tools[0].action == #selector(NSMenu.submenuAction(_:)) && tools[0].submenu?.items.count == 15
              && NSMenuItem.writingToolsItems.first !== tools.first, "QUIRK: one writing tools item with fifteen entries, new each time")
        let toolTags = tools.first?.submenu?.items.filter { !$0.isSeparatorItem }.map(\.tag) ?? []
        check(toolTags == [0, 1, 2, 11, 12, 13, 21, 22, 23, 24, 201], "QUIRK: the tools' tags")
    }
    let item = NSMenuItem(title: "Save", action: nil, keyEquivalent: "")
    check(item.badge == nil, "no badge at first")
    item.setTitleWithMnemonic("Sa&ve")
    check(item.title == "Save", "the ampersand is taken out")
    item.setTitleWithMnemonic("A&&B")
    check(item.title == "A&B", "a double ampersand stays as one")
    check(menu.responds(to: Selector(("menuRepresentation"))) && menu.responds(to: Selector(("isAttached"))) && NSMenuItem.instancesRespond(to: Selector(("mnemonicLocation"))), "the old calls are still answered")

    // Badges.
    check(NSMenuItemBadge.updates(count: 1).stringValue == "1 update" && NSMenuItemBadge.updates(count: 2).stringValue == "2 updates"
          && NSMenuItemBadge.newItems(count: 2).stringValue == "2 new" && NSMenuItemBadge.alerts(count: 1).stringValue == "1 alert", "QUIRK: a badge's wording")
    check(NSMenuItemBadge.updates(count: 3).type == .updates && NSMenuItemBadge.newItems(count: 3).type == .newItems && NSMenuItemBadge.alerts(count: 3).itemCount == 3, "a badge's type and count")
    check(NSMenuItemBadge.alerts(count: 0).stringValue == nil && NSMenuItemBadge(count: -1).stringValue == nil, "QUIRK: no text below 1")
    check(NSMenuItemBadge(count: 7).stringValue == "7" && NSMenuItemBadge(count: 7).type == .none, "a plain count")
    check(NSMenuItemBadge(string: "New!").stringValue == "New!" && NSMenuItemBadge(string: "").stringValue == nil && NSMenuItemBadge(string: "x").itemCount == 0, "QUIRK: a string badge")
    let badge = NSMenuItemBadge.updates(count: 2)
    let badgeCopy = badge.copy() as? NSMenuItemBadge
    check(badgeCopy !== badge && badgeCopy?.stringValue == "2 updates" && badgeCopy?.isEqual(badge) == false, "QUIRK: a copy is a new, unequal badge")
    item.badge = badge
    check(item.badge === badge, "QUIRK: an item keeps the badge itself")

    // Row actions.
    let delete = NSTableViewRowAction(style: .destructive, title: "Delete") { _, _ in }
    check(delete.style == .destructive && delete.title == "Delete" && delete.backgroundColor == .systemRed && delete.image == nil, "a destructive action is red")
    check(NSTableViewRowAction(style: .regular, title: "Edit") { _, _ in }.backgroundColor == .systemBlue, "a regular action is blue")
    delete.backgroundColor = .green
    delete.backgroundColor = nil
    check(delete.backgroundColor == .systemRed, "QUIRK: nil goes back to the style's color")
    let deleteCopy = delete.copy() as? NSTableViewRowAction
    check(deleteCopy !== delete && deleteCopy?.title == "Delete" && deleteCopy?.style == .destructive, "a copy of an action")

    // Collection view items.
    let collectionItem = NSCollectionViewItem()
    collectionItem.view = NSView(frame: NSRect(x: 0, y: 0, width: 100, height: 60))
    check(collectionItem.identifier == nil && !collectionItem.isSelected && collectionItem.highlightState == .none && collectionItem.collectionView == nil
          && collectionItem.imageView == nil && collectionItem.textField == nil, "a new collection view item")
    check(collectionItem.draggingImageComponents.count == 1, "QUIRK: an item with no outlets is dragged as one part")
    let imageView = NSImageView(frame: NSRect(x: 10, y: 20, width: 32, height: 32))
    imageView.image = NSImage(size: NSSize(width: 32, height: 32))
    let label = NSTextField(frame: .zero)
    label.stringValue = "Hi"
    label.frame = NSRect(x: 5, y: 2, width: 80, height: 16)
    collectionItem.view.addSubview(imageView)
    collectionItem.view.addSubview(label)
    collectionItem.imageView = imageView
    collectionItem.textField = label
    let parts = collectionItem.draggingImageComponents
    check(parts.map(\.key.rawValue) == ["icon", "label"] && parts.map(\.frame) == [imageView.frame, label.frame] && parts.allSatisfy { $0.contents is NSImage }, "the image view and text field parts")
    collectionItem.imageView = nil
    check(collectionItem.draggingImageComponents.count == 1, "only the text field part")
    collectionItem.identifier = NSUserInterfaceItemIdentifier("id1")
    collectionItem.representedObject = "r"
    collectionItem.isSelected = true
    collectionItem.highlightState = .forSelection
    let itemCopy = collectionItem.copy() as? NSCollectionViewItem
    check(itemCopy?.identifier?.rawValue == "id1" && itemCopy?.representedObject as? String == "r" && itemCopy?.isSelected == true && itemCopy?.highlightState == NSCollectionViewItem.HighlightState.none,
          "QUIRK: a copy keeps the identifier, object and selection but not the highlight")
    check(itemCopy?.view.frame == collectionItem.view.frame && itemCopy?.view.subviews.count == 2 && itemCopy?.view !== collectionItem.view
          && itemCopy?.textField != nil && itemCopy?.textField !== label, "a copy has its own view, with the outlets in it")

    // Dictionary controllers.
    let dictionary = (NSDictionaryController.self as NSObject.Type).init() as! NSDictionaryController
    check(dictionary.initialKey == "key" && dictionary.initialValue as? String == "value" && dictionary.includedKeys.isEmpty && dictionary.excludedKeys.isEmpty
          && dictionary.localizedKeyDictionary.isEmpty && dictionary.localizedKeyTable == nil, "QUIRK: a new dictionary controller")
    let fresh = (dictionary as NSObjectController).newObject() as! NSDictionaryControllerKeyValuePair
    check(fresh.key == nil && fresh.value == nil && fresh.localizedKey == nil && !fresh.isExplicitlyIncluded, "QUIRK: a new pair is empty")
    dictionary.content = NSMutableDictionary(dictionary: ["b": 2, "a": 1, "c": 3])
    let pairs = { (dictionary.arrangedObjects as? [NSDictionaryControllerKeyValuePair] ?? []).sorted { ($0.key ?? "") < ($1.key ?? "") } }
    check(pairs().map { "\($0.key ?? "")=\($0.value ?? "nil") \($0.localizedKey ?? "") \($0.isExplicitlyIncluded)" } == ["a=1 a false", "b=2 b false", "c=3 c false"], "a pair for each entry")
    dictionary.includedKeys = ["z"]
    dictionary.excludedKeys = ["b"]
    dictionary.localizedKeyDictionary = ["a": "Alpha"]
    dictionary.rearrangeObjects()
    check(pairs().map { "\($0.key ?? "")=\($0.value ?? "nil") \($0.localizedKey ?? "") \($0.isExplicitlyIncluded)" } == ["a=1 Alpha false", "c=3 c false", "z=nil z true"], "included, excluded and named keys")
    dictionary.initialKey = "k"
    dictionary.initialValue = "v"
    dictionary.add(nil)
    RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.1))
    check((dictionary.content as? NSDictionary)?["k"] as? String == "v", "adding puts the initial key and value in")
    pairs().first { $0.key == "a" }?.value = 99
    check((dictionary.content as? NSDictionary)?["a"] as? Int == 99, "a pair's value goes into the dictionary")
    pairs().first { $0.key == "a" }?.key = "renamed"
    check((dictionary.content as? NSDictionary)?["a"] == nil && (dictionary.content as? NSDictionary)?["renamed"] as? Int == 99, "a pair's key moves the entry")

    // Color pickers.
    let panel = NSColorPanel.shared
    let picker = ListColorPicker(pickerMask: 0, colorPanel: panel)
    check(picker?.colorPanel === panel && picker?.buttonToolTip == NSStringFromClass(ListColorPicker.self) && picker?.minContentSize == NSSize(width: 120, height: 80),
          "QUIRK: a picker's panel, tool tip and least size")
    let buttonCell = NSButtonCell()
    let buttonImage = NSImage(size: NSSize(width: 5, height: 5))
    picker?.insertNewButtonImage(buttonImage, in: buttonCell)
    check(buttonCell.image === buttonImage, "the button image goes on the cell")
    picker?.alphaControlAddedOrRemoved(nil)

    // Drag masks, validation and archiving.
    runListConformanceTests()
}

/// The operations a drag source allows outside and within the application.
private func dragMasks(_ source: any NSDraggingSource) -> (UInt, UInt) {
    let session = unsafeBitCast(NSObject(), to: NSDraggingSession.self)
    return (source.draggingSession(session, sourceOperationMaskFor: .outsideApplication).rawValue,
            source.draggingSession(session, sourceOperationMaskFor: .withinApplication).rawValue)
}

private func runListConformanceTests() {
    let table = NSTableView(frame: NSRect(x: 0, y: 0, width: 100, height: 100))
    let collection = NSCollectionView(frame: NSRect(x: 0, y: 0, width: 100, height: 100))
    check(dragMasks(table) == (0, UInt.max) && dragMasks(collection) == (0, UInt.max), "QUIRK: a drag goes anywhere within the application and nowhere outside")
    table.setDraggingSourceOperationMask(.move, forLocal: false)
    table.setDraggingSourceOperationMask(.link, forLocal: true)
    collection.setDraggingSourceOperationMask(.move, forLocal: false)
    collection.setDraggingSourceOperationMask(.link, forLocal: true)
    check(dragMasks(table) == (16, 2) && dragMasks(collection) == (16, 2), "the masks set")

    let selectAll = NSMenuItem(title: "", action: #selector(NSResponder.selectAll(_:)), keyEquivalent: "")
    let deselectAll = NSMenuItem(title: "", action: #selector(NSTableView.deselectAll(_:)), keyEquivalent: "")
    let other = NSMenuItem(title: "", action: NSSelectorFromString("copy:"), keyEquivalent: "")
    check(!table.validateUserInterfaceItem(selectAll) && !table.validateUserInterfaceItem(deselectAll) && table.validateUserInterfaceItem(other), "QUIRK: an empty table validates")
    let source = ListTableSource()
    table.addTableColumn(NSTableColumn(identifier: NSUserInterfaceItemIdentifier("a")))
    table.dataSource = source
    table.reloadData()
    check(!table.validateUserInterfaceItem(selectAll), "QUIRK: selecting all needs multiple selection")
    table.allowsMultipleSelection = true
    check(table.validateUserInterfaceItem(selectAll) && !table.validateUserInterfaceItem(deselectAll), "QUIRK: deselecting all needs a selected row")
    table.selectRowIndexes(IndexSet(integer: 1), byExtendingSelection: false)
    check(table.validateUserInterfaceItem(deselectAll), "a selected row can be deselected")
    table.allowsEmptySelection = false
    check(!table.validateUserInterfaceItem(deselectAll), "QUIRK: not when the selection may not be empty")
    table.dataSource = nil

    let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("ident"))
    column.title = "T"
    column.width = 55
    column.minWidth = 5
    column.maxWidth = 500
    column.isHidden = true
    column.isEditable = false
    column.headerToolTip = "tip"
    column.resizingMask = .userResizingMask
    column.sortDescriptorPrototype = NSSortDescriptor(key: "k", ascending: true)
    let data = try! NSKeyedArchiver.archivedData(withRootObject: column, requiringSecureCoding: false)
    let plist = try! PropertyListSerialization.propertyList(from: data, format: nil) as! [String: Any]
    let keys = ((plist["$objects"] as! [Any])[1] as! [String: Any]).keys.sorted()
    check(keys == ["$class", "NSDataCell", "NSHeaderCell", "NSHeaderToolTip", "NSHidden", "NSIdentifier", "NSIsResizeable", "NSMaxWidth", "NSMinWidth", "NSResizingMask", "NSSortDescriptorPrototype", "NSWidth"],
          "QUIRK: the keys a column is archived under")
    let unarchiver = try! NSKeyedUnarchiver(forReadingFrom: data)
    unarchiver.requiresSecureCoding = false
    let back = unarchiver.decodeObject(forKey: NSKeyedArchiveRootObjectKey) as? NSTableColumn
    check(back?.identifier.rawValue == "ident" && back?.title == "T" && back?.width == 55 && back?.minWidth == 5 && back?.maxWidth == 500 && back?.isHidden == true
          && back?.isEditable == false && back?.headerToolTip == "tip" && back?.resizingMask == .userResizingMask && back?.sortDescriptorPrototype?.key == "k", "a column comes back from its archive")
}

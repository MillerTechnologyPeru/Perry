import PerryObjCInterop

// The bindings a control applies in its own way, rather than through a
// setter of the binding's name: conditions joined from several bindings
// (enabled, enabled2, …), text made of a pattern of several values, a
// pop-up button's items and choice, a combo box's list, a tab view's tab, a
// table's selection and a table column's values.

extension _PerryBinding {
    /// The binding's name without the number a nib gives the second and
    /// later of a kind: enabled2 is another condition of enabled.
    var kind: String {
        var name = Substring(name)
        while let last = name.last, last.isNumber { name.removeLast() }
        return String(name)
    }

    /// Applies the binding's value where the receiver has a way of its own;
    /// false leaves it to the binding's setter.
    func applySpecially(_ value: NSObject?, to target: NSObject) -> Bool {
        switch kind {
        case "enabled", "hidden", "editable":
            guard !siblings.isEmpty else { return false }
            return applyConditions(to: target)
        case "displayPatternValue", "displayPatternTitle":
            return applyPattern(to: target)
        case "animate":
            guard target.responds(to: "startAnimation:"), target.responds(to: "stopAnimation:") else { return false }
            Send.void(target.objcObject, Self.truth(value) ? "startAnimation:" : "stopAnimation:", nil)
            return true
        case "content", "contentObjects", "contentValues":
            if let popUp = target.as(NSPopUpButton.self) {
                fill(popUp)
                return true
            }
            if let combo = target.as(NSComboBox.self), kind != "contentObjects" {
                // The list alone changes, not the text.
                Send.void(combo.objcObject, "removeAllItems")
                if let value { Send.void(combo.objcObject, "addItemsWithObjectValues:", value.objcObject) }
                return true
            }
            return false
        case "selectedIndex", "selectedTag", "selectedObject", "selectedValue":
            if let popUp = target.as(NSPopUpButton.self) {
                choose(value, in: popUp)
                return true
            }
            if kind == "selectedTag", let matrix = target.as(NSMatrix.self) {
                if let value { _ = matrix.selectCell(withTag: Send.integer(value.objcObject, "integerValue")) }
                return true
            }
            return false
        case "selectedIdentifier", "selectedLabel":
            guard let tabs = target.as(NSTabView.self) else { return false }
            // With no such tab the one shown stays.
            if let value {
                if kind == "selectedLabel" {
                    if let item = tabs.tabViewItem(withLabel: value.stringValue) { Send.void(tabs.objcObject, "selectTabViewItem:", item.objcObject) }
                } else if tabs.index(ofIdentifier: value) != Int.max {
                    Send.void(tabs.objcObject, "selectTabViewItemWithIdentifier:", value.objcObject)
                }
            }
            return true
        case "selectionIndexes":
            guard let table = target.as(NSTableView.self) else { return false }
            let rows = IndexSets.indexes(value).filter { $0 < table.numberOfRows() }
            table.setSelection(rows, notify: false)
            return true
        default:
            return false
        }
    }

    /// The receiver's other bindings of the same kind.
    private var siblings: [_PerryBinding] {
        guard let receiver else { return [] }
        return (BindingTable.bindings[receiver] ?? [:]).values.filter { $0 !== self && $0.kind == kind }
    }

    private static func truth(_ value: NSObject?) -> Bool {
        guard let value, value.responds(to: "boolValue") else { return false }
        return Send.bool(value.objcObject, "boolValue")
    }

    /// Enabled and editable when all the conditions hold, hidden when any does.
    private func applyConditions(to target: NSObject) -> Bool {
        let setter = "set" + kind.prefix(1).uppercased() + kind.dropFirst() + ":"
        guard target.responds(to: setter) else { return true }
        let conditions = ([self] + siblings).map { Self.truth($0.currentValue()) }
        Send.void(target.objcObject, setter, bool: kind == "hidden" ? conditions.contains(true) : !conditions.contains(false))
        return true
    }

    /// "%{value1}@ of %{value2}@" with each bound value in its place; one
    /// that isn't bound yet stays as it is written.
    private func applyPattern(to target: NSObject) -> Bool {
        let all = [self] + siblings
        let patterns = all.sorted { $0.name < $1.name }.compactMap { $0.option("NSDisplayPattern")?.stringValue }
        guard var text = patterns.first else { return true }
        let key = kind == "displayPatternTitle" ? "title" : "value"
        for binding in all {
            let number = String(binding.name.dropFirst(kind.count))
            let shown = binding.currentValue().flatMap { Send.object($0.objcObject, "description") }.map { String(objCArgument: $0) } ?? ""
            text = text.replacing("%{\(key)\(number)}@", with: shown)
        }
        Send.void(target.objcObject, target.responds(to: "setStringValue:") && key == "value" ? "setStringValue:" : "setTitle:", text.objCArgument())
        return true
    }

    // MARK: Pop-up buttons

    /// An item as the cell makes its own, which selects it and sends the
    /// button's action.
    private static func item(_ title: String, tag: Int, of cell: NSPopUpButtonCell) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: ObjCSelector("_popUpItemAction:"), keyEquivalent: "")
        item.target = cell.objcObject
        item.tag = tag
        return item
    }

    /// The button's items: a title for each of the contentValues (or of the
    /// content), standing for the contentObjects' object, its tag its index.
    private func fill(_ popUp: NSPopUpButton) {
        guard let receiver, let cell = popUp.popUpCell else { return }
        let bindings = BindingTable.bindings[receiver] ?? [:]
        let content = bindings["content"]
        // The objects and titles have to be the content's own.
        func belonging(_ name: String) -> _PerryBinding? {
            guard let binding = bindings[name] else { return nil }
            guard let content else { return binding }
            return binding.keyPath == content.keyPath || binding.keyPath.hasPrefix(content.keyPath + ".") ? binding : nil
        }
        let titles = belonging("contentValues") ?? content ?? belonging("contentObjects")
        let objects = belonging("contentObjects") ?? content
        let shown = titles?.currentValue()?.as(NSArray.self)?.elements
        let represented = objects?.currentValue()?.as(NSArray.self)?.elements ?? []
        let selected = cell.indexOfSelectedItem()
        let menu = cell.menu ?? NSMenu(title: "")
        menu.removeAllItems()
        func add(_ title: String, tag: Int, object: NSObject?) {
            let item = Self.item(title, tag: tag, of: cell)
            item.representedObject = object
            menu.addItem(item)
        }
        if let shown {
            for (index, value) in shown.enumerated() {
                let title = Send.object(value.objcObject, "description").map { String(objCArgument: $0) } ?? ""
                // With titles alone, an item stands for its index.
                let object = objects == nil ? NSNumber.make(integer: index) : represented.indices.contains(index) ? represented[index] : nil
                add(title, tag: index, object: object)
            }
        } else {
            let none = NSObject(objCReturnValue: "No Value".objCReturnValue())
            add(objects == nil ? "" : "No Value", tag: -1, object: objects == nil ? none : nil)
        }
        if cell.menu !== menu { cell.setMenu(menu) }
        cell.selectedIndex = -1
        if let choice = ["selectedIndex", "selectedTag", "selectedObject", "selectedValue"].lazy.compactMap({ bindings[$0] }).first {
            choice.placeholder = nil
            choice.update()
        } else {
            popUp.selectItem(at: cell.items.indices.contains(selected) ? selected : 0)
        }
        popUp.valueChanged()
    }

    /// Chooses the item the value is for. A value no item has gets an item of
    /// its own at the end, gone once another is chosen.
    private func choose(_ value: NSObject?, in popUp: NSPopUpButton) {
        if let placeholder {
            popUp.popUpCell?.menu?.removeItem(placeholder)
            self.placeholder = nil
        }
        let items = popUp.items
        func isEqual(_ one: NSObject?, _ other: NSObject?) -> Bool {
            guard let one, let other else { return one == nil && other == nil }
            return one.objcObject == other.objcObject || Send.bool(one.objcObject, "isEqual:", other.objcObject)
        }
        var index: Int?
        var title = "", tag = -1
        switch kind {
        case "selectedIndex":
            guard let value else { return }
            let wanted = Send.integer(value.objcObject, "integerValue")
            let bound = receiver.flatMap { BindingTable.bindings[$0] } ?? [:]
            if items.indices.contains(wanted) {
                index = wanted
            } else if wanted < 0 || bound["content"] != nil || bound["contentValues"] != nil {
                return popUp.selectItem(at: -1)
            }
        case "selectedTag":
            guard let value else { return }
            let wanted = Send.integer(value.objcObject, "integerValue")
            index = items.firstIndex { $0.tag == wanted }
        case "selectedObject":
            index = value.flatMap { value in items.firstIndex { isEqual($0.representedObject, value) } }
            title = value.flatMap { Send.object($0.objcObject, "description") }.map { String(objCArgument: $0) } ?? "No Value"
            tag = 0
        default:
            title = value?.stringValue ?? ""
            index = value == nil ? nil : items.firstIndex { $0.title == title }
        }
        if index == nil, let cell = popUp.popUpCell {
            let item = Self.item(title, tag: tag, of: cell)
            cell.menu?.addItem(item)
            placeholder = item
            index = popUp.items.count - 1
        }
        popUp.selectItem(at: index ?? -1)
    }

    // MARK: Table columns

    /// A column bound to a key of a controller's arranged objects asks each
    /// row for it as the row is shown. The table's rows and selection are
    /// then the controller's, unless they are bound already.
    func attach(to column: NSTableColumn) -> Bool {
        let keys = keyPath.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard let observed, let position = keys.firstIndex(of: "arrangedObjects") else { return false }
        rowKeyPath = keys[(position + 1)...].joined(separator: ".")
        guard name == "value" else {
            // Its cells' color, font or state, which each row has its own of.
            if !Self.cellKinds.contains(kind) { appKitWarning("binding \(name) of a table column isn't applied") }
            return true
        }
        column.valueBinding = self
        guard let table = column.tableView else { return true }
        let controller = keys[..<position]
        let bound = BindingTable.bindings[table.objcObject] ?? [:]
        if bound["content"] == nil {
            BindingTable.bind(table.objcObject, "content", to: observed, keyPath: (controller + ["arrangedObjects"]).joined(separator: "."), options: nil)
        }
        if bound["selectionIndexes"] == nil, table.as(NSOutlineView.self) == nil {
            BindingTable.bind(table.objcObject, "selectionIndexes", to: observed,
                              keyPath: (controller + ["selectionIndexes"]).joined(separator: "."), options: nil)
        }
        return true
    }

    /// The bindings of a column that its cell takes for each row.
    private static let cellKinds: Set = ["textColor", "font", "enabled", "editable"]

    /// Sets what a column's bindings other than its value give a row in the
    /// cell about to show it.
    static func apply(to cell: NSCell, column: NSTableColumn, row: NSObject) {
        let bound = (BindingTable.bindings[column.objcObject] ?? [:]).values.filter { cellKinds.contains($0.kind) && !$0.observing }
        for (kind, bindings) in Dictionary(grouping: bound, by: \.kind) {
            let setter = "set" + kind.prefix(1).uppercased() + kind.dropFirst() + ":"
            guard cell.responds(to: setter) else { continue }
            let values = bindings.map { $0.value(ofRow: row) }
            if kind == "enabled" || kind == "editable" {
                Send.void(cell.objcObject, setter, bool: values.allSatisfy(truth))
            } else {
                Send.void(cell.objcObject, setter, values.first??.objcObject)
            }
        }
    }

    /// The bound key of a row's object, transformed as the options say.
    func value(ofRow row: NSObject) -> NSObject? {
        let object = row.as(NSTreeNode.self)?.representedObject() ?? row
        return converted(rowKeyPath.isEmpty ? object : read(rowKeyPath, of: object))
    }
}

extension BindingTable {
    /// What the user chose, to the objects the control's choice is bound to.
    static func pushChoice(of popUp: NSPopUpButton) {
        guard let bound = bindings[popUp.objcObject] else { return }
        let item = popUp.selectedItem()
        bound["selectedIndex"]?.push(NSNumber.make(integer: popUp.indexOfSelectedItem()))
        bound["selectedTag"]?.push(item.map { NSNumber.make(integer: $0.tag) })
        bound["selectedObject"]?.push(item?.representedObject)
        bound["selectedValue"]?.push(item.map { NSObject(objCReturnValue: $0.title.objCReturnValue()) })
    }

    static func pushChoice(of tabs: NSTabView) {
        guard let bound = bindings[tabs.objcObject], let item = tabs.selected else { return }
        bound["selectedIndex"]?.push(NSNumber.make(integer: tabs.index(of: item)))
        bound["selectedIdentifier"]?.push(item.identifier)
        bound["selectedLabel"]?.push(NSObject(objCReturnValue: item.label.objCReturnValue()))
    }

    static func pushSelectedTag(of matrix: NSMatrix) {
        bindings[matrix.objcObject]?["selectedTag"]?.push(NSNumber.make(integer: matrix.selectedTag()))
    }

    static func pushSelection(of table: NSTableView) {
        bindings[table.objcObject]?["selectionIndexes"]?.push(table.selectedRowIndexes())
    }
}

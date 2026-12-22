import AppKit
import Foundation

// Tables and their columns. Values marked QUIRK were read from the system's
// AppKit (macOS 27.0.1) through its public API.

final class RowSource: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    var rows = 5
    var heard = 0
    func numberOfRows(in tableView: NSTableView) -> Int { rows }
    func tableViewSelectionDidChange(_ notification: Notification) { heard += 1 }
}

func runTableTests() {
    _ = NSApplication.shared
    let table = NSTableView(frame: NSRect(x: 0, y: 0, width: 300, height: 200))
    check(table.rowHeight == 24 && table.intercellSpacing == NSSize(width: 17, height: 0), "QUIRK: a new table has 24 point rows and 17 across of spacing")
    check(table.numberOfRows == 0 && table.numberOfColumns == 0 && table.selectedRow == -1 && table.selectedColumn == -1 && table.clickedRow == -1, "an empty table")
    check(!table.allowsMultipleSelection && table.allowsEmptySelection && !table.allowsColumnSelection && table.allowsColumnReordering && table.allowsColumnResizing && table.allowsTypeSelect, "selection and column settings")
    check(table.style == .automatic && table.gridStyleMask.isEmpty && !table.usesAlternatingRowBackgroundColors && table.columnAutoresizingStyle == .lastColumnOnlyAutoresizingStyle && table.selectionHighlightStyle == .regular && table.rowSizeStyle == .custom && table.doubleAction == nil, "look settings")

    // Columns.
    let a = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("a"))
    check(a.identifier.rawValue == "a" && a.width == 100 && a.minWidth == 10 && a.maxWidth > 1e30 && a.title == "Field" && a.isEditable && !a.isHidden && a.resizingMask == [.autoresizingMask, .userResizingMask] && a.tableView == nil, "QUIRK: a new column's defaults")
    let b = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("b"))
    b.width = 50
    table.addTableColumn(a)
    table.addTableColumn(b)
    check(table.numberOfColumns == 2 && table.tableColumns == [a, b] && a.tableView === table, "adding columns")
    check(table.column(withIdentifier: NSUserInterfaceItemIdentifier("b")) == 1 && table.tableColumn(withIdentifier: NSUserInterfaceItemIdentifier("a")) === a && table.column(withIdentifier: NSUserInterfaceItemIdentifier("z")) == -1, "finding columns")
    a.minWidth = 120
    check(a.width == 120, "a minimum raises the width")
    a.maxWidth = 110
    a.minWidth = 10
    check(a.width == 110, "a maximum lowers the width")
    a.width = 5
    check(a.width == 10, "the width stays inside the limits")
    a.maxWidth = 1000
    a.width = 100
    table.moveColumn(0, toColumn: 1)
    check(table.tableColumns == [b, a], "moving a column")
    table.moveColumn(1, toColumn: 0)

    // Rows and geometry.
    let source = RowSource()
    check(table.numberOfRows == 0, "no rows without a data source")
    table.dataSource = source
    table.delegate = source
    check(table.numberOfRows == 5, "rows from the data source")
    check(table.rect(ofRow: 2).minY == 48 && table.rect(ofRow: 2).height == 24 && table.rect(ofRow: 5) == .zero && table.rect(ofRow: -1) == .zero, "row rectangles")
    check(table.rect(ofColumn: 0).minX == 0 && table.rect(ofColumn: 0).width == 117 && table.rect(ofColumn: 1).minX == 117 && table.rect(ofColumn: 1).width == 67, "QUIRK: a column's rectangle takes in the spacing after it")
    check(table.row(at: NSPoint(x: 5, y: 30)) == 1 && table.row(at: NSPoint(x: 5, y: 500)) == -1 && table.column(at: NSPoint(x: 105, y: 5)) == 0 && table.column(at: NSPoint(x: 120, y: 5)) == 1, "hit testing")
    check(table.rows(in: NSRect(x: 0, y: 0, width: 10, height: 60)) == NSRange(location: 0, length: 3), "rows in a rectangle")
    check(table.frameOfCell(atColumn: 1, row: 1) == NSRect(x: 125, y: 24, width: 50, height: 24), "QUIRK: a cell starts half the spacing into its column")
    table.rowHeight = 30
    table.intercellSpacing = NSSize(width: 0, height: 2)
    check(table.rect(ofRow: 1).minY == 32 && table.rect(ofRow: 1).height == 32 && table.rect(ofColumn: 1).minX == 100, "row height and spacing")
    table.rowHeight = 24
    table.intercellSpacing = NSSize(width: 17, height: 0)

    // Selection.
    table.selectRowIndexes(IndexSet([1, 2]), byExtendingSelection: false)
    check(table.selectedRowIndexes == IndexSet([1, 2]) && table.selectedRow == 2 && source.heard == 1, "QUIRK: a table that allows one row still takes a set of rows given in code")
    table.allowsMultipleSelection = true
    table.selectRowIndexes(IndexSet([4]), byExtendingSelection: true)
    check(table.selectedRowIndexes == IndexSet([1, 2, 4]) && table.selectedRow == 4 && table.numberOfSelectedRows == 3 && table.isRowSelected(2), "extending")
    table.deselectRow(4)
    check(table.selectedRowIndexes == IndexSet([1, 2]) && table.selectedRow == 2, "deselecting a row")
    table.deselectAll(nil)
    check(table.selectedRowIndexes.isEmpty && table.selectedRow == -1, "deselecting all")
    table.selectRowIndexes(IndexSet([9]), byExtendingSelection: false)
    check(table.selectedRowIndexes.isEmpty, "rows outside the table are ignored")
    table.selectAll(nil)
    check(table.selectedRowIndexes == IndexSet(0..<5), "selecting all")
    table.allowsEmptySelection = false
    table.selectRowIndexes(IndexSet([1]), byExtendingSelection: false)
    table.deselectAll(nil)
    check(table.selectedRowIndexes == IndexSet([1]), "QUIRK: deselect all leaves a selection a table that needs one")
    table.deselectRow(1)
    check(table.selectedRowIndexes.isEmpty, "QUIRK: deselecting the row itself still empties it")
    table.allowsEmptySelection = true
    table.selectAll(nil)
    source.rows = 2
    table.reloadData()
    check(table.numberOfRows == 2 && table.selectedRowIndexes == IndexSet([0, 1]), "reloading drops rows that are gone")

    // Clicks.
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 300), styleMask: [.titled], backing: .buffered, defer: true)
    source.rows = 5
    table.frame = NSRect(x: 0, y: 0, width: 300, height: 200)
    window.contentView?.addSubview(table)
    table.deselectAll(nil)
    let log = ActionLog()
    table.target = log
    table.action = #selector(ActionLog.fire(_:))
    func click(_ y: CGFloat, _ flags: NSEvent.ModifierFlags = [], count: Int = 1) {
        // The release is queued first, for the press's tracking to end on.
        NSApplication.shared.postEvent(NSEvent.mouseEvent(with: .leftMouseUp, location: NSPoint(x: 10, y: 200 - y), modifierFlags: flags, timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: count, pressure: 0)!, atStart: false)
        (table as NSControl).mouseDown(with: NSEvent.mouseEvent(with: .leftMouseDown, location: NSPoint(x: 10, y: 200 - y), modifierFlags: flags, timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: count, pressure: 1)!)
    }
    table.allowsMultipleSelection = false
    click(30)
    check(table.selectedRowIndexes == IndexSet([1]) && table.clickedRow == 1 && log.senders.count == 1, "a click selects the row and sends the action")
    click(80, .command)
    check(table.selectedRowIndexes == IndexSet([3]), "command replaces the row when one may be selected")
    table.allowsMultipleSelection = true
    click(30)
    click(80, .command)
    check(table.selectedRowIndexes == IndexSet([1, 3]), "command adds a row")
    click(80, .command)
    check(table.selectedRowIndexes == IndexSet([1]), "and toggles it off")
    click(30)
    click(100, .shift)
    check(table.selectedRowIndexes == IndexSet(1...4), "shift extends from the anchor")
    click(500)
    check(table.selectedRowIndexes.isEmpty && table.clickedRow == -1, "a click outside the rows clears")
}

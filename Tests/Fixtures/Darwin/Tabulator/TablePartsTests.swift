import AppKit
import Foundation

// The parts of a table: header, corner, row and cell views, the header
// cell, sorting and view-based rows. Values marked QUIRK were read from the
// system's AppKit (macOS 27.0.1) through its public API.

/// A view-based table's data source and delegate: two columns, row 1 taller, with a log of what it is asked.
final class ViewRowSource: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    var log: [String] = []
    var sortChanges: [[NSSortDescriptor]] = []
    func numberOfRows(in tableView: NSTableView) -> Int { 4 }
    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat { row == 1 ? 40 : 20 }
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        log.append("view \(tableColumn?.identifier.rawValue ?? "-") \(row)")
        return NSTableCellView(frame: .zero)
    }
    func tableView(_ tableView: NSTableView, didAdd rowView: NSTableRowView, forRow row: Int) { log.append("add \(row)") }
    func tableView(_ tableView: NSTableView, sortDescriptorsDidChange oldDescriptors: [NSSortDescriptor]) { sortChanges.append(oldDescriptors) }
}

func runTablePartsTests() {
    _ = NSApplication.shared

    // A new table's parts and settings.
    let table = NSTableView(frame: NSRect(x: 0, y: 0, width: 300, height: 200))
    check(table.headerView?.frame == NSRect(x: 0, y: 0, width: 0, height: 28) && table.headerView?.tableView === table, "QUIRK: a new table has a header 28 high")
    check(table.cornerView.map { NSStringFromClass(type(of: $0)) } == "_NSCornerView" && table.cornerView?.frame.size == NSSize(width: 17, height: 28), "QUIRK: and a corner view 17 by 28")
    check(table.backgroundColor == .controlBackgroundColor && table.gridColor == .separatorColor, "QUIRK: background and grid colors")
    check(table.effectiveRowSizeStyle == .custom && table.sortDescriptors.isEmpty && table.editedRow == -1 && table.editedColumn == -1, "row size, sort and editing")
    check(table.floatsGroupRows && !table.usesAutomaticRowHeights && table.autosaveName == nil && !table.autosaveTableColumns && table.highlightedTableColumn == nil, "QUIRK: group rows float")
    check(table.registeredNibsByIdentifier == nil && table.makeView(withIdentifier: NSUserInterfaceItemIdentifier("none"), owner: nil) == nil, "QUIRK: no nibs gives nil")
    check(table.hiddenRowIndexes.isEmpty && table.rowView(atRow: 0, makeIfNecessary: false) == nil, "no hidden rows or row views")

    // A column's cells.
    let a = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("a"))
    let b = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("b"))
    b.width = 50
    check(a.headerCell.stringValue == "Field" && a.headerCell.font == NSFont.systemFont(ofSize: 11), "QUIRK: a column's header cell")
    check((a.dataCell as? NSTextFieldCell)?.stringValue == "Field" && (a.dataCell(forRow: 3) as AnyObject) === (a.dataCell as AnyObject), "QUIRK: and its data cell")
    a.title = "Name"
    check(a.headerCell.stringValue == "Name", "the title is the header cell's")
    a.title = "Field"

    // Geometry of a plain table with a taller row.
    let source = ViewRowSource()
    table.style = .plain
    table.addTableColumn(a)
    table.addTableColumn(b)
    table.dataSource = source
    table.delegate = source
    source.log = []
    table.reloadData()
    let made = source.log
    check(table.frame.size == NSSize(width: 184, height: 100), "QUIRK: a table outside a scroll view takes its rows' and columns' size")
    check(table.headerView?.frame == NSRect(x: 0, y: 0, width: 184, height: 28), "the header follows the width")
    check(table.rect(ofRow: 0) == NSRect(x: 0, y: 0, width: 184, height: 20) && table.rect(ofRow: 1) == NSRect(x: 0, y: 20, width: 184, height: 40), "rows of their own heights")
    check(table.rect(ofColumn: 1) == NSRect(x: 117, y: 0, width: 67, height: 100), "a column's rectangle")
    check(table.frameOfCell(atColumn: 0, row: 0) == NSRect(x: 8, y: 0, width: 100, height: 20) && table.frameOfCell(atColumn: 1, row: 1) == NSRect(x: 125, y: 20, width: 50, height: 40), "cell frames")
    check(table.frameOfCell(atColumn: -1, row: 0) == NSRect(x: 8, y: 0, width: 167, height: 20), "QUIRK: column -1 spans the row")
    check(table.row(at: NSPoint(x: 5, y: 25)) == 1 && table.row(at: NSPoint(x: 5, y: 61)) == 2, "hit testing rows of their own heights")
    check(table.columnIndexes(in: NSRect(x: 0, y: 0, width: 110, height: 10)) == IndexSet([0]), "columns in a rectangle")

    // The header.
    let header = table.headerView!
    check(header.headerRect(ofColumn: 0) == NSRect(x: 0, y: 0, width: 117, height: 28) && header.headerRect(ofColumn: 1) == NSRect(x: 117, y: 0, width: 67, height: 28), "header rectangles")
    check(header.headerRect(ofColumn: 9) == NSRect(x: 0, y: 0, width: 0, height: 28), "QUIRK: a missing column keeps the header's height")
    check(header.column(at: NSPoint(x: 120, y: 3)) == 1 && header.draggedColumn == -1 && header.resizedColumn == -1 && header.draggedDistance == 0 && header.isFlipped, "header queries")
    let lone = NSTableHeaderView(frame: .zero)
    check(lone.tableView == nil && lone.headerRect(ofColumn: 0) == .zero && lone.column(at: .zero) == -1, "a header without a table")

    // View-based rows.
    let row1 = table.rowView(atRow: 1, makeIfNecessary: true)
    check(row1?.frame == NSRect(x: 0, y: 20, width: 184, height: 40) && row1?.numberOfColumns == 2 && row1?.superview === table, "a row view")
    check(made.firstIndex(of: "view a 1").map { made[$0...].prefix(3) == ["view a 1", "view b 1", "add 1"] } == true, "the delegate makes a row's cells, then hears of the row")
    let cell = table.view(atColumn: 1, row: 1, makeIfNecessary: false)
    check(cell?.frame == NSRect(x: 125, y: 0, width: 50, height: 40) && cell?.superview === row1, "a cell view sits in its cell's frame")
    check(cell.map { table.row(for: $0) } == 1 && cell.map { table.column(for: $0) } == 1, "the row and column of a view")
    check(table.row(for: NSView(frame: .zero)) == -1 && table.column(for: NSView(frame: .zero)) == -1, "a view outside the table")
    var rows: [Int] = []
    table.enumerateAvailableRowViews { _, row in rows.append(row) }
    check(rows.contains(1) && rows == rows.sorted(), "row views by row")
    table.selectRowIndexes(IndexSet([1]), byExtendingSelection: false)
    check(row1?.isSelected == true && table.rowView(atRow: 0, makeIfNecessary: true)?.isNextRowSelected == true, "row views follow the selection")

    // Sorting.
    let byName = NSSortDescriptor(key: "name", ascending: true)
    table.sortDescriptors = [byName]
    check(source.sortChanges == [[]] && table.sortDescriptors == [byName], "the data source hears of a new sort")
    table.sortDescriptors = [NSSortDescriptor(key: "name", ascending: true)]
    check(source.sortChanges.count == 1, "QUIRK: the same sort again is not told")
    check(table.indicatorImage(in: a) == nil, "no indicator at first")
    let image = NSImage(size: NSSize(width: 7, height: 7))
    table.setIndicatorImage(image, in: a)
    check(table.indicatorImage(in: a) === image, "the indicator image is kept")
    table.highlightedTableColumn = b
    check(table.highlightedTableColumn === b, "the highlighted column")

    // A row view's own settings.
    let rowView = NSTableRowView(frame: .zero)
    check(rowView.selectionHighlightStyle == .regular && !rowView.isEmphasized && !rowView.isGroupRowStyle && !rowView.isSelected && !rowView.isFloating && !rowView.isTargetForDropOperation, "QUIRK: a new row view's settings")
    check(rowView.interiorBackgroundStyle == .normal && rowView.backgroundColor == nil && rowView.numberOfColumns == 0 && rowView.isFlipped && rowView.indentationForDropOperation == 0, "QUIRK: and its look")
    rowView.isSelected = true
    check(rowView.interiorBackgroundStyle == .normal, "QUIRK: a selection that is not emphasized draws normally")
    rowView.isEmphasized = true
    check(rowView.interiorBackgroundStyle == .emphasized, "an emphasized selection")
    rowView.selectionHighlightStyle = .none
    check(rowView.interiorBackgroundStyle == .normal, "no highlight, no emphasis")

    // A cell view.
    let cellView = NSTableCellView(frame: .zero)
    check(cellView.objectValue == nil && cellView.textField == nil && cellView.imageView == nil && cellView.backgroundStyle == .normal && cellView.rowSizeStyle == .custom && !cellView.isFlipped, "QUIRK: a new cell view")
    let field = NSTextField(frame: .zero)
    cellView.addSubview(field)
    cellView.textField = field
    cellView.backgroundStyle = .emphasized
    check(cellView.textField === field && field.cell?.backgroundStyle == .emphasized, "the controls inside take the background style")

    // A header cell.
    let headerCell = NSTableHeaderCell(textCell: "T")
    check(headerCell.stringValue == "T" && !headerCell.isEditable && !headerCell.isBordered && !headerCell.isBezeled && !headerCell.drawsBackground && headerCell.font == NSFont.systemFont(ofSize: 11), "QUIRK: a header cell's settings")
    check(headerCell.sortIndicatorRect(forBounds: NSRect(x: 0, y: 0, width: 100, height: 20)) == NSRect(x: 83, y: 6, width: 9, height: 9), "QUIRK: the sort indicator sits at the right")
}

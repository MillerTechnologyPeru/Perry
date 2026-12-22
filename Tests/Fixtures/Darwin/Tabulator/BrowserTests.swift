import AppKit
import Foundation

// Browsers: columns of items from a delegate, or of cells in matrices for an
// older delegate. Values marked QUIRK were read from the system's AppKit
// (macOS 27.0.1) through its public API, with the same calls, outside any
// window.

/// A node of a small tree.
final class BrowserNode: NSObject {
    let name: String
    let children: [BrowserNode]?
    init(_ name: String, _ children: [BrowserNode]? = nil) {
        self.name = name
        self.children = children
    }
}

/// A delegate that gives the tree's nodes as items.
final class BrowserItems: NSObject, NSBrowserDelegate {
    let root = BrowserNode("root", [BrowserNode("a", [BrowserNode("a1"), BrowserNode("a2", [BrowserNode("x")])]), BrowserNode("b"), BrowserNode("c", [])])
    func rootItem(for browser: NSBrowser) -> Any? { root }
    func browser(_ browser: NSBrowser, numberOfChildrenOfItem item: Any?) -> Int { (item as? BrowserNode)?.children?.count ?? 0 }
    func browser(_ browser: NSBrowser, child index: Int, ofItem item: Any?) -> Any { (item as! BrowserNode).children![index] }
    func browser(_ browser: NSBrowser, isLeafItem item: Any?) -> Bool { (item as? BrowserNode)?.children == nil }
    func browser(_ browser: NSBrowser, objectValueForItem item: Any?) -> Any? { (item as? BrowserNode)?.name }
}

/// A delegate that fills cells: three rows in the first column, two in the next, leaves from the second column on.
final class BrowserCells: NSObject, NSBrowserDelegate {
    func browser(_ sender: NSBrowser, numberOfRowsInColumn column: Int) -> Int { 3 - column }
    func browser(_ sender: NSBrowser, willDisplayCell cell: Any, atRow row: Int, column: Int) {
        guard let cell = cell as? NSBrowserCell else { return }
        cell.stringValue = "r\(row)c\(column)"
        cell.isLeaf = column >= 1
    }
}

/// A target that counts the messages a browser sends it.
final class BrowserTarget: NSObject {
    var hits = 0
    @objc func act(_ sender: Any?) { hits += 1 }
    @objc func again(_ sender: Any?) { hits += 100 }
}

func runBrowserTests() {
    let items = BrowserItems()
    let browser = NSBrowser(frame: NSRect(x: 0, y: 0, width: 400, height: 200))
    check(!browser.isLoaded && browser.lastColumn == -1 && !browser.reusesColumns && !browser.autohidesScroller && !browser.allowsBranchSelection && browser.takesTitleFromPreviousColumn
          && !browser.sendsActionOnArrowKeys && browser.allowsTypeSelect, "QUIRK: a new browser's settings")
    check(browser.clickedColumn == -1 && browser.clickedRow == -1 && browser.titleHeight == 20 && browser.columnResizingType == .autoColumnResizing
          && !browser.prefersAllColumnUserResizing && browser.defaultColumnWidth() == -1 && browser.columnsAutosaveName.isEmpty, "QUIRK: and its geometry")
    check(browser.backgroundColor == .controlBackgroundColor && browser.matrixClass() == NSMatrix.self && browser.selectionIndexPaths == [IndexPath()]
          && browser.selectionIndexPath == IndexPath() && browser.path() == "", "QUIRK: before loading, an empty selection path")
    check(browser.columnWidth(forColumnContentWidth: 100) == 101 && browser.columnContentWidth(forColumnWidth: 100) == 99, "QUIRK: a column is a point wider than its content")
    checkRaises("browser-row-height", "NSInternalInconsistencyException", "QUIRK: a browser without items has no row height") {
        _ = NSBrowser(frame: .zero).rowHeight
    }
    browser.loadColumnZero()
    check(browser.isLoaded && browser.lastColumn == 0 && browser.path() == "", "QUIRK: loading without a delegate")

    browser.delegate = items
    check(!browser.isLoaded && browser.lastColumn == -1, "QUIRK: a different delegate unloads the columns")
    check(browser.rowHeight == 24 && browser.numberOfVisibleColumns == 3 && browser.width(ofColumn: 0) == -1, "QUIRK: rows of items are 24 points high")
    browser.loadColumnZero()
    check(browser.isLoaded && browser.lastColumn == 0 && browser.firstVisibleColumn == 0 && browser.lastVisibleColumn == 0
          && browser.width(ofColumn: 0) == 132 && browser.width(ofColumn: 1) == -1 && browser.selectionIndexPath == nil && browser.selectionIndexPaths.isEmpty, "QUIRK: the first column takes a third of the width")
    browser.delegate = items
    check(browser.isLoaded && browser.lastColumn == 0, "QUIRK: the same delegate keeps the columns")
    check(browser.frame(ofColumn: 0) == NSRect(x: 0, y: 0, width: 132, height: 178) && browser.frame(ofColumn: 2) == NSRect(x: 268, y: 0, width: 132, height: 178)
          && browser.frame(ofInsideOfColumn: 0) == browser.frame(ofColumn: 0) && browser.titleFrame(ofColumn: 0) == NSRect(x: 0, y: 180, width: 132, height: 20), "QUIRK: columns below their titles")
    check(browser.frame(ofRow: 0, inColumn: 0) == NSRect(x: 0, y: 149, width: 131, height: 24) && browser.frame(ofRow: 2, inColumn: 0) == NSRect(x: 0, y: 101, width: 131, height: 24)
          && browser.frame(ofRow: 7, inColumn: 0) == NSRect(x: 0, y: 178, width: 0, height: 0), "QUIRK: rows down from the top")
    checkRaises("browser-unloaded-row", "NSRangeException", "QUIRK: a row of a column not loaded") {
        _ = browser.frame(ofRow: 0, inColumn: 1)
    }
    check((browser.item(atRow: 0, inColumn: 0) as? BrowserNode)?.name == "a" && (browser.parentForItems(inColumn: 0) as AnyObject) === items.root
          && browser.indexPath(forColumn: 0).isEmpty && browser.isLeafItem(items.root.children![1]) && browser.title(ofColumn: 0) == "" && browser.title(ofColumn: 1) == nil, "items of the first column")

    browser.selectRow(0, inColumn: 0)
    check(browser.selectedColumn == 0 && browser.lastColumn == 1 && browser.path() == "/a" && browser.selectionIndexPath == IndexPath(indexes: [0])
          && (browser.selectedCell(inColumn: 0) as? NSCell)?.stringValue == "a" && browser.selectedCells?.count == 1 && browser.indexPath(forColumn: 1) == IndexPath(indexes: [0]), "selecting a row opens its children")
    check((browser.item(atRow: 1, inColumn: 1) as? BrowserNode)?.name == "a2" && (browser.parentForItems(inColumn: 1) as? BrowserNode)?.name == "a"
          && (browser.loadedCell(atRow: 1, column: 1) as? NSCell)?.stringValue == "a2" && browser.title(ofColumn: 1) == "a", "QUIRK: the next column takes its title from the selection")
    browser.selectionIndexPath = IndexPath(indexes: [0, 1, 0])
    check(browser.selectedColumn == 2 && browser.lastColumn == 2 && browser.path() == "/a/a2/x" && browser.selectionIndexPath == IndexPath(indexes: [0, 1, 0]), "selecting along a path")
    check((browser.item(at: IndexPath(indexes: [0, 1])) as? BrowserNode)?.name == "a2" && browser.path(toColumn: 2) == "/a/a2" && browser.path(toColumn: 0) == "", "paths to columns")
    check(browser.setPath("/b") && browser.selectedColumn == 0 && browser.path() == "/b", "setting a path")
    check(!browser.setPath("/zz") && browser.path() == "", "QUIRK: a path that is not there selects nothing")
    browser.setDefaultColumnWidth(120)
    browser.setWidth(150, ofColumn: 0)
    check(browser.defaultColumnWidth() == 120 && browser.width(ofColumn: 0) == 150 && browser.width(ofColumn: 1) == 120, "widths of columns")
    var row = 0, column = 0
    check(!browser.getRow(&row, column: &column, for: NSPoint(x: 10, y: 40)) && row == -1 && column == 0, "QUIRK: below the rows of a column")
    check(browser.getRow(&row, column: &column, for: NSPoint(x: 10, y: 160)) && row == 0 && column == 0, "the first row")
    browser.rowHeight = 20
    check(browser.rowHeight == 20 && browser.frame(ofRow: 1, inColumn: 0).minY == 133, "a new row height")
    browser.selectRowIndexes(IndexSet([0, 2]), inColumn: 0)
    check(browser.selectedRowIndexes(inColumn: 0) == IndexSet([0, 2]) && browser.selectedColumn == 0, "QUIRK: rows selected together even without multiple selection")
    browser.allowsMultipleSelection = true
    browser.selectRowIndexes(IndexSet([0, 2]), inColumn: 0)
    check(browser.selectionIndexPaths == [IndexPath(indexes: [0]), IndexPath(indexes: [2])], "the paths of several rows")
    let before = browser.lastColumn
    browser.addColumn()
    check(browser.lastColumn == before + 1, "adding a column")
    check(browser.matrix(inColumn: 0) == nil && browser.canDragRows(with: IndexSet([0]), inColumn: 0, with: NSEvent()), "QUIRK: no matrices, and rows can be dragged")
    check(NSBrowserCell().highlightColor(in: browser) == .secondarySelectedControlColor && NSBrowserCell().image == nil, "QUIRK: a browser cell's highlight")

    // Messages to the target.
    let target = BrowserTarget()
    browser.target = target
    browser.action = #selector(BrowserTarget.act(_:))
    browser.doubleAction = #selector(BrowserTarget.again(_:))
    check(browser.sendAction() && target.hits == 1, "sending the action")
    browser.doClick(nil)
    browser.doDoubleClick(nil)
    check(target.hits == 102, "a click and a double click")

    // A delegate that fills cells.
    let cells = BrowserCells()
    let matrices = NSBrowser(frame: NSRect(x: 0, y: 0, width: 400, height: 200))
    matrices.delegate = cells
    matrices.loadColumnZero()
    let matrix = matrices.matrix(inColumn: 0)
    check(matrix?.numberOfRows == 3 && matrix?.numberOfColumns == 1 && matrix.map { matrices.column(of: $0) } == 0 && matrices.matrix(inColumn: 1) == nil, "a column's matrix")
    check((matrices.loadedCell(atRow: 2, column: 0) as? NSCell)?.stringValue == "r2c0" && matrices.loadedCell(atRow: 5, column: 0) == nil, "the delegate fills a cell when it is loaded")
    matrices.selectRow(1, inColumn: 0)
    check(matrices.path() == "/r1c0" && matrices.lastColumn == 1 && matrices.selectedCells?.first?.stringValue == "r1c0"
          && matrices.matrix(inColumn: 1)?.numberOfRows == 2 && matrices.selectionIndexPaths == [IndexPath(indexes: [1])], "selecting a cell opens the next column")
    check(matrices.frame(ofRow: 0, inColumn: 0) == NSRect(x: 0, y: 162, width: 132, height: 16), "QUIRK: matrix rows start at the top")
    checkRaises("browser-matrix-item", "NSInternalInconsistencyException", "QUIRK: a browser of cells has no items") {
        _ = matrices.item(atRow: 0, inColumn: 0)
    }
    checkRaises("browser-matrix-index-path", "NSInternalInconsistencyException", "QUIRK: nor index paths of columns") {
        _ = matrices.indexPath(forColumn: 1)
    }
}

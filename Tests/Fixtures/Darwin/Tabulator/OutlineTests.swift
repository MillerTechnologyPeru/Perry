import AppKit
import Foundation

// Outlines. Values marked QUIRK were read from the system's AppKit
// (macOS 27.0.1) through its public API.

/// An item of a test tree.
final class TreeNode: NSObject {
    let name: String
    let children: [TreeNode]
    init(_ name: String, _ children: [TreeNode] = []) {
        self.name = name
        self.children = children
    }
}

/// An outline's data source and delegate over a tree, with a log of what it hears.
final class TreeSource: NSObject, NSOutlineViewDataSource, NSOutlineViewDelegate {
    let top: [TreeNode]
    var heard: [String] = []
    var selectionChanges = 0
    init(_ top: [TreeNode]) { self.top = top }
    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int { (item as? TreeNode)?.children.count ?? top.count }
    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any { (item as? TreeNode)?.children[index] ?? top[index] }
    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool { !((item as! TreeNode).children.isEmpty) }
    func outlineView(_ outlineView: NSOutlineView, objectValueFor tableColumn: NSTableColumn?, byItem item: Any?) -> Any? { (item as? TreeNode)?.name }
    func outlineViewItemDidExpand(_ notification: Notification) { heard.append("expand \((notification.userInfo?["NSObject"] as? TreeNode)?.name ?? "?")") }
    func outlineViewItemDidCollapse(_ notification: Notification) { heard.append("collapse \((notification.userInfo?["NSObject"] as? TreeNode)?.name ?? "?")") }
    func outlineViewSelectionDidChange(_ notification: Notification) { selectionChanges += 1 }
}

func runOutlineTests() {
    _ = NSApplication.shared
    let deep = TreeNode("a1x")
    let a1 = TreeNode("a1", [deep])
    let a2 = TreeNode("a2")
    let a = TreeNode("a", [a1, a2])
    let b = TreeNode("b")
    let c1 = TreeNode("c1")
    let c = TreeNode("c", [c1])
    let source = TreeSource([a, b, c])

    let outline = NSOutlineView(frame: NSRect(x: 0, y: 0, width: 300, height: 200))
    check(outline.indentationPerLevel == 13 && outline.indentationMarkerFollowsCell && outline.autoresizesOutlineColumn && outline.stronglyReferencesItems && !outline.autosaveExpandedItems, "QUIRK: a new outline's settings")
    check(outline.rowHeight == 24 && outline.intercellSpacing == NSSize(width: 17, height: 0), "an outline's rows")
    check(outline.outlineTableColumn == nil, "no outline column without columns")
    let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("name"))
    outline.addTableColumn(column)
    check(outline.outlineTableColumn === column, "QUIRK: the first column is the outline column")

    outline.dataSource = source
    outline.delegate = source
    check(outline.numberOfRows == 3, "QUIRK: the top items are rows before a reload")
    check(outline.item(atRow: 1) as? TreeNode === b && outline.row(forItem: c) == 2 && outline.item(atRow: 7) == nil, "items and rows")
    check(outline.level(forItem: a) == 0 && outline.level(forRow: 2) == 0 && outline.parent(forItem: b) == nil && outline.childIndex(forItem: b) == 1, "levels, parents and child indexes")
    check(outline.row(forItem: a1) == -1 && outline.level(forItem: a1) == -1, "QUIRK: a hidden item has no row or level")
    check(outline.isExpandable(nil) && outline.isItemExpanded(nil) && outline.isExpandable(a) && !outline.isExpandable(b), "QUIRK: nil is the expanded top of the tree")
    check(outline.numberOfChildren(ofItem: nil) == 3 && outline.child(1, ofItem: nil) as? TreeNode === b && outline.numberOfChildren(ofItem: a) == 2, "the data source's tree")
    check(outline.frameOfOutlineCell(atRow: 1) == .zero && outline.frameOfOutlineCell(atRow: 0).width == 13, "QUIRK: only items that expand have a triangle, 13 wide")

    // Expanding.
    outline.expandItem(nil)
    check(outline.numberOfRows == 3, "QUIRK: expanding nil alone does nothing")
    outline.expandItem(a)
    check(outline.numberOfRows == 5 && outline.isItemExpanded(a) && outline.row(forItem: a2) == 2 && source.heard == ["expand a"], "expanding shows the children, and the delegate hears")
    check(outline.level(forItem: a1) == 1 && outline.parent(forItem: a1) as? TreeNode === a && outline.childIndex(forItem: a2) == 1, "a child's level and parent")
    let base = outline.frameOfCell(atColumn: 0, row: 0)
    let child = outline.frameOfCell(atColumn: 0, row: 1)
    check(base.minX == 8 + 13 && child.minX - base.minX == 13 && child.maxX == base.maxX, "QUIRK: cells move in by a level and the triangle")
    outline.expandItem(a1, expandChildren: true)
    check(outline.row(forItem: deep) == 2 && outline.level(forItem: deep) == 2, "a grandchild")

    // Collapsing keeps what is under an item.
    outline.selectRowIndexes(IndexSet([outline.row(forItem: deep)]), byExtendingSelection: false)
    let changes = source.selectionChanges
    outline.collapseItem(a)
    check(outline.numberOfRows == 3 && outline.selectedRowIndexes.isEmpty && source.selectionChanges > changes, "QUIRK: collapsing hides a selected child and empties the selection")
    outline.expandItem(a)
    check(outline.isItemExpanded(a1) && outline.numberOfRows == 6, "QUIRK: expanding again keeps a child's expansion")
    outline.collapseItem(a, collapseChildren: true)
    outline.expandItem(a)
    check(!outline.isItemExpanded(a1) && outline.numberOfRows == 5, "collapsing with the children closes them too")
    outline.selectRowIndexes(IndexSet([outline.row(forItem: c)]), byExtendingSelection: false)
    outline.collapseItem(a)
    check(outline.selectedRowIndexes == IndexSet([2]), "the selected item stays selected as rows move")

    // The whole tree.
    outline.expandItem(nil, expandChildren: true)
    check(outline.numberOfRows == 7 && outline.isItemExpanded(a1) && outline.isItemExpanded(c), "QUIRK: expanding nil with its children opens the whole tree")
    outline.collapseItem(nil, collapseChildren: true)
    check(outline.numberOfRows == 3 && !outline.isItemExpanded(a) && !outline.isItemExpanded(a1), "QUIRK: collapsing nil with its children closes it")
    outline.expandItem(b)
    check(outline.numberOfRows == 3 && !outline.isItemExpanded(b), "an item without children does not expand")

    outline.indentationPerLevel = 20
    outline.expandItem(a)
    check(outline.frameOfCell(atColumn: 0, row: 1).minX - outline.frameOfCell(atColumn: 0, row: 0).minX == 20, "the indentation per level")
}

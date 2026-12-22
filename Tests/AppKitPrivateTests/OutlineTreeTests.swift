import Testing
@testable import AppKitPrivate

private final class Node {
    let name: String
    let children: [Node]
    init(_ name: String, _ children: [Node] = []) {
        self.name = name
        self.children = children
    }
}

private let roots = [Node("a", [Node("a1"), Node("a2", [Node("a2x")])]), Node("b"), Node("c", [Node("c1")])]

private let source = OutlineTree.Source(
    count: { ($0 as? Node)?.children.count ?? roots.count },
    child: { index, parent in ((parent as? Node)?.children ?? roots)[index] },
    expandable: { !($0 as! Node).children.isEmpty })

private func names(_ tree: OutlineTree) -> [String] { tree.rows.map { ($0.item as! Node).name } }

@Test func expandedItemsShowTheirChildren() {
    var tree = OutlineTree()
    tree.rebuild(from: source)
    #expect(names(tree) == ["a", "b", "c"])
    tree.expand(roots[0])
    tree.rebuild(from: source)
    #expect(names(tree) == ["a", "a1", "a2", "b", "c"])
    #expect(tree.rows.map(\.level) == [0, 1, 1, 0, 0])
    let a2 = roots[0].children[1]
    #expect(tree.row(of: a2) == 2 && tree.level(of: a2) == 1 && tree.parent(of: a2) === roots[0])
    #expect(tree.childIndex(of: a2) == 1 && tree.childIndex(of: roots[1]) == 1 && tree.parent(of: roots[1]) == nil)
    #expect(tree.level(of: a2.children[0]) == -1 && tree.row(of: nil) == -1 && tree.level(ofRow: 9) == -1 && tree.item(atRow: 9) == nil)
    tree.expand(a2)
    tree.rebuild(from: source)
    #expect(names(tree) == ["a", "a1", "a2", "a2x", "b", "c"])
    tree.collapse(roots[0], descendants: false)
    tree.rebuild(from: source)
    #expect(names(tree) == ["a", "b", "c"])
    tree.expand(roots[0])
    tree.rebuild(from: source)
    #expect(names(tree) == ["a", "a1", "a2", "a2x", "b", "c"], "a child hidden under a collapsed parent stays expanded")
    tree.collapse(roots[0], descendants: true)
    tree.expand(roots[0])
    tree.rebuild(from: source)
    #expect(names(tree) == ["a", "a1", "a2", "b", "c"])
    #expect(tree.rows(of: [a2, a2.children[0], roots[2]]) == [2, 4])
}

@Test func arrowKeys() {
    var tree = OutlineTree()
    tree.expand(roots[0])
    tree.rebuild(from: source)
    #expect(tree.keyAction(row: 0, right: true, expandable: true) == .select(1))
    #expect(tree.keyAction(row: 0, right: false, expandable: true) == .collapse)
    #expect(tree.keyAction(row: 2, right: true, expandable: true) == .expand)
    #expect(tree.keyAction(row: 1, right: false, expandable: false) == .select(0))
    #expect(tree.keyAction(row: 3, right: true, expandable: false) == .none)
    #expect(tree.keyAction(row: 9, right: true, expandable: false) == .none)
}

@Test func outlineIndentation() {
    #expect(OutlineLayout.indentation(level: 0, perLevel: 13) == 13)
    #expect(OutlineLayout.indentation(level: 1, perLevel: 20) == 33)
    let row = LayoutRect(x: 0, y: 24, width: 117, height: 24)
    #expect(OutlineLayout.disclosureFrame(row: row, columnX: 8, level: 1, perLevel: 13, expandable: true) == LayoutRect(x: 21, y: 24, width: 13, height: 24))
    #expect(OutlineLayout.disclosureFrame(row: row, columnX: 8, level: 1, perLevel: 13, expandable: false) == .zero)
}

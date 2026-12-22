import Testing
@testable import AppKitPrivate

@Test func pathsAreKeptInTreeOrder() {
    let selection = TreeSelection([[1, 0], [0], [1], [0], []])
    #expect(selection.paths == [[0], [1], [1, 0]])
    #expect(TreeSelection.precedes([1], [1, 0]) && TreeSelection.precedes([0, 5], [1]))
    #expect(TreeSelection.isPrefix([1], of: [1, 2]) && !TreeSelection.isPrefix([1, 2], of: [1]))
    var changed = selection
    changed.remove([[1]])
    changed.add([[2]])
    #expect(changed.paths == [[0], [1, 0], [2]])
    changed.select([[3]])
    #expect(changed.paths == [[3]])
}

@Test func insertingMovesLaterSiblings() {
    var selected = TreeSelection([[1, 1]])
    selected.insert(at: [1, 1], selectingInserted: true)
    #expect(selected.paths == [[1, 1]])
    var kept = TreeSelection([[1, 1], [1, 0], [1, 1, 3], [2]])
    kept.insert(at: [1, 1], selectingInserted: false)
    #expect(kept.paths == [[1, 0], [1, 2], [1, 2, 3], [2]])
}

@Test func removingFallsBackToANeighbour() {
    var same = TreeSelection([[1, 1]])
    same.remove(at: [1, 1], avoiding: true) { $0 == [1, 1] || $0 == [1, 0] }
    #expect(same.paths == [[1, 1]])
    var sibling = TreeSelection([[1, 1]])
    sibling.remove(at: [1, 1], avoiding: true) { $0 == [1, 0] }
    #expect(sibling.paths == [[1, 0]])
    var parent = TreeSelection([[1, 0, 2]])
    parent.remove(at: [1, 0], avoiding: true) { $0 == [1] }
    #expect(parent.paths == [[1]])
    var none = TreeSelection([[1, 1]])
    none.remove(at: [1, 1], avoiding: false) { _ in true }
    #expect(none.paths.isEmpty)
    var other = TreeSelection([[2]])
    other.remove(at: [0], avoiding: true) { _ in true }
    #expect(other.paths == [[1]])
}

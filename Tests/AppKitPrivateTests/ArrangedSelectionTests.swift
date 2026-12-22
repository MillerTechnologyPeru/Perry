import Testing
@testable import AppKitPrivate

@Test func selectingDropsIndexesPastTheEnd() {
    var selection = ArrangedSelection()
    selection.select([2, 0, 5], count: 3)
    #expect(selection.indexes == [0, 2])
    selection.add([1], count: 3)
    #expect(selection.indexes == [0, 1, 2])
    selection.remove([0, 2])
    #expect(selection.indexes == [1] && selection.first == 1)
}

@Test func rearrangingKeepsTheSelectedObjects() {
    var selection = ArrangedSelection([0])
    selection.rearrange(from: ["a", "b", "c"], to: ["b", "c", "a"], preserving: true)
    #expect(selection.indexes == [2])
    selection.rearrange(from: ["b", "c", "a"], to: ["c", "b"], preserving: true)
    #expect(selection.indexes.isEmpty)
    var unkept = ArrangedSelection([1])
    unkept.rearrange(from: ["a", "b"], to: ["b", "a"], preserving: false)
    #expect(unkept.indexes.isEmpty)
    unkept.avoidEmpty(count: 2, avoiding: true)
    #expect(unkept.indexes == [0])
    var empty = ArrangedSelection()
    empty.avoidEmpty(count: 0, avoiding: true)
    #expect(empty.indexes.isEmpty)
}

@Test func insertingSelectsTheInsertedObjects() {
    var selection = ArrangedSelection([1])
    selection.insert(at: [3, 0], selectingInserted: true)
    #expect(selection.indexes == [0, 3])
    var kept = ArrangedSelection([1])
    kept.insert(at: [0], selectingInserted: false)
    #expect(kept.indexes == [2])
    var empty = ArrangedSelection()
    empty.insert(at: [0], selectingInserted: false)
    #expect(empty.indexes.isEmpty)
}

@Test func removingFallsBackToTheNextObject() {
    var first = ArrangedSelection([0])
    first.remove(at: [0], count: 2, avoiding: true)
    #expect(first.indexes == [0])
    var last = ArrangedSelection([2])
    last.remove(at: [2], count: 2, avoiding: true)
    #expect(last.indexes == [1])
    var both = ArrangedSelection([0, 1])
    both.remove(at: [0, 1], count: 1, avoiding: true)
    #expect(both.indexes == [0])
    var none = ArrangedSelection([1])
    none.remove(at: [1], count: 2, avoiding: false)
    #expect(none.indexes.isEmpty)
    var gone = ArrangedSelection([0])
    gone.remove(at: [0], count: 0, avoiding: true)
    #expect(gone.indexes.isEmpty)
    var other = ArrangedSelection([2])
    other.remove(at: [0], count: 2, avoiding: true)
    #expect(other.indexes == [1])
}

@Test func theSelectionMovesAsAWhole() {
    let empty = ArrangedSelection()
    #expect(empty.canSelectNext(count: 3) && empty.canSelectPrevious(count: 3))
    #expect(!empty.canSelectNext(count: 0) && !empty.canSelectPrevious(count: 0))
    let ends = ArrangedSelection([0, 2])
    #expect(!ends.canSelectNext(count: 3) && !ends.canSelectPrevious(count: 3))
    var moving = ArrangedSelection([0, 1])
    moving.selectNext(count: 3)
    #expect(moving.indexes == [1, 2])
    moving.selectNext(count: 3)
    #expect(moving.indexes == [1, 2])
    moving.selectPrevious(count: 3)
    #expect(moving.indexes == [0, 1])
    var next = ArrangedSelection()
    next.selectNext(count: 3)
    #expect(next.indexes == [0])
    var previous = ArrangedSelection()
    previous.selectPrevious(count: 3)
    #expect(previous.indexes == [2])
}

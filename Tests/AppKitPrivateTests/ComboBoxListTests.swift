import Testing
@testable import AppKitPrivate

@Test func theChoiceIsANumber() {
    var list = ComboBoxList<String>()
    for item in ["a", "b", "c"] { list.append(item) }
    let chose = list.select(1, count: 3)
    #expect(chose)
    list.insert("z", at: 0)
    #expect(list.selectedIndex == 1)
    list.remove(at: 0)
    #expect(list.selectedIndex == 1)
    list.remove(at: 1)
    #expect(list.selectedIndex == 1 && list.items == ["a", "c"])
    list.remove(at: 0)
    #expect(list.selectedIndex == -1)
}

@Test func choosingAndUnchoosing() {
    var list = ComboBoxList<String>()
    list.append("a")
    let outside = list.select(4, count: 1)
    #expect(!outside && list.selectedIndex == -1)
    let inside = list.select(0, count: 1)
    #expect(inside)
    let other = list.deselect(2)
    #expect(!other)
    let chosen = list.deselect(0)
    #expect(chosen && list.selectedIndex == -1)
}

@Test func removingEqualItems() {
    var list = ComboBoxList<String>()
    for item in ["a", "b", "a", "c"] { list.append(item) }
    list.select(3, count: 4)
    list.removeAll { $0 == "a" }
    #expect(list.items == ["b", "c"] && list.selectedIndex == -1)
    list.removeAll()
    #expect(list.items.isEmpty)
}

@Test func completionAndSize() {
    let texts = ["Alpha", "alphabet", "Beta"]
    #expect(ComboBoxList<String>.completion(of: "al", among: texts) == "alphabet")
    #expect(ComboBoxList<String>.completion(of: "Al", among: texts) == "Alpha")
    #expect(ComboBoxList<String>.completion(of: "", among: texts) == nil)
    #expect(ComboBoxList<String>.completion(of: "x", among: texts) == nil)
    #expect(ComboBoxList<String>.cellSize(textWidth: 0) == LayoutSize(width: 41.5, height: 24))
    #expect(ComboBoxList<String>.cellSize(textWidth: 28.95) == LayoutSize(width: 70.5, height: 24))
}

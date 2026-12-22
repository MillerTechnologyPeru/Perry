import Testing
@testable import AppKitPrivate

@Test func aPopUpShowsItsFirstItem() {
    var choice = PopUpChoice()
    #expect(choice.chosen(count: 0, pullsDown: false) == -1)
    #expect(choice.chosen(count: 3, pullsDown: false) == 0)
    #expect(choice.chosen(count: 3, pullsDown: true) == -1)
    choice.choose(7, count: 3)
    #expect(choice.chosen(count: 3, pullsDown: false) == -1)
    choice.choose(2, count: 3)
    #expect(choice.chosen(count: 3, pullsDown: false) == 2)
}

@Test func insertionsAndRemovals() {
    var choice = PopUpChoice()
    choice.inserted(at: 0, pullsDown: false)
    #expect(choice.index == 0)
    choice.inserted(at: 0, pullsDown: false)
    #expect(choice.index == 1)
    choice.inserted(at: 2, pullsDown: false)
    #expect(choice.index == 1)
    choice.removed(at: 0, count: 2)
    #expect(choice.index == 0)
    choice.choose(1, count: 2)
    choice.removed(at: 1, count: 1)
    #expect(choice.index == 0)
    choice.removed(at: 0, count: 0)
    #expect(choice.index == -1)
    choice.removedAll()
    #expect(choice == PopUpChoice())
}

@Test func aPullDownChoosesNothingAsItemsArrive() {
    var choice = PopUpChoice()
    choice.inserted(at: 0, pullsDown: true)
    choice.inserted(at: 1, pullsDown: true)
    #expect(choice.index == -1)
}

@Test func popUpSizes() {
    #expect(PopUpLayout.size(widestTitle: 0, bordered: true, arrow: true) == LayoutSize(width: 57.5, height: 24))
    #expect(PopUpLayout.size(widestTitle: 30.2, bordered: true, arrow: true) == LayoutSize(width: 78, height: 24))
    #expect(PopUpLayout.size(widestTitle: 30.2, bordered: true, arrow: false) == LayoutSize(width: 54.5, height: 24))
    #expect(PopUpLayout.height(bordered: false) == 25)
}

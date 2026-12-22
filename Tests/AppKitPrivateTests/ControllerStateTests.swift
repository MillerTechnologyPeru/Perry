import Testing
@testable import AppKitPrivate

private final class Box {}

@Test func presentationsAreKeptInOrder() {
    var list = PresentationList<Box>()
    let first = Box(), second = Box()
    let presentedFirst = list.present(first, as: .sheet), presentedSecond = list.present(second, as: .popover(edge: 1, behavior: 2))
    #expect(presentedFirst && presentedSecond)
    let again = list.present(first, as: .modalWindow)
    #expect(!again)
    #expect(list.controllers.count == 2 && list.kind(of: second) == .popover(edge: 1, behavior: 2))
    let dismissed = list.dismiss(first), twice = list.dismiss(first)
    #expect(dismissed == .sheet && twice == nil && list.controllers.count == 1)
    #expect(clampedInsertionIndex(9, count: 2) == 2 && clampedInsertionIndex(-1, count: 2) == 0 && clampedInsertionIndex(1, count: 2) == 1)
}

@Test func splitItemDefaultsMatchTheSystem() {
    // Values the system's NSSplitViewItem factories report.
    let plain = SplitItemDefaults.behavior(0)
    #expect(!plain.canCollapse && plain.minimumThickness == -1 && plain.holdingPriority == 250 && !plain.canCollapseFromWindowResize)
    let sidebar = SplitItemDefaults.behavior(1)
    #expect(sidebar.canCollapse && sidebar.minimumThickness == 144 && sidebar.holdingPriority == 260 && sidebar.preferredThicknessFraction == 0.15)
    #expect(sidebar.isSpringLoaded && sidebar.automaticMaximumThickness == 250 && sidebar.canCollapseFromWindowResize)
    let list = SplitItemDefaults.behavior(2)
    #expect(!list.canCollapse && list.minimumThickness == 200 && list.holdingPriority == 255 && list.automaticMaximumThickness == 576)
    let inspector = SplitItemDefaults.behavior(3)
    #expect(inspector.canCollapse && inspector.minimumThickness == 270 && inspector.maximumThickness == 270 && inspector.holdingPriority == 261)
    #expect(SplitItemDefaults.sidebarIndex(behaviors: [0, 1, 1], canCollapse: [true, true, true]) == 1)
    #expect(SplitItemDefaults.sidebarIndex(behaviors: [0, 0], canCollapse: [false, true]) == 1)
    #expect(SplitItemDefaults.sidebarIndex(behaviors: [0], canCollapse: [false]) == nil)
    #expect(SplitItemDefaults.inspectorIndex(behaviors: [3, 0, 3]) == 2)
}

@Test func pageNavigation() {
    var pages = PageNavigation()
    pages.setCount(3)
    #expect(pages.selectedIndex == 0 && !pages.canGoBack && pages.canGoForward)
    let selections = [pages.select(2), pages.select(2), pages.select(3)]
    #expect(selections == [true, false, false] && !pages.canGoForward)
    pages.setCount(2)
    #expect(pages.selectedIndex == 1)
    let back = pages.select(0)
    let pushed = pages.pushNew()
    #expect(back && pushed == (1, 1) && pages.count == 2 && pages.selectedIndex == 1)
    var empty = PageNavigation()
    let first = empty.pushNew()
    #expect(first == (0, 0) && empty.count == 1)
}

@Test func popoversGoWhereThereIsRoom() {
    let screen = PlacementRect(x: 0, y: 0, width: 1000, height: 800)
    let anchor = PlacementRect(x: 400, y: 400, width: 100, height: 20)
    // Below the anchor, the arrow on the window's top pointing up at it.
    let below = PopoverPlacement.place(content: (200, 100), anchor: anchor, preferredEdge: 1, flipped: false, screen: screen)
    #expect(below.frame == PlacementRect(x: 337, y: 274, width: 226, height: 126) && below.arrowEdge == 3 && below.tip == 113)
    // A flipped view's min y edge is its top: the popover goes above.
    let above = PopoverPlacement.place(content: (200, 100), anchor: anchor, preferredEdge: 1, flipped: true, screen: screen)
    #expect(above.frame.minY == 420 && above.arrowEdge == 1)
    // No room below: across.
    let low = PlacementRect(x: 400, y: 10, width: 100, height: 20)
    let moved = PopoverPlacement.place(content: (200, 100), anchor: low, preferredEdge: 1, flipped: false, screen: screen)
    #expect(moved.frame.minY == 30 && moved.arrowEdge == 1)
    // Beside, kept on the screen along its side, the tip clamped clear of the corner.
    let corner = PlacementRect(x: 10, y: 780, width: 10, height: 10)
    let side = PopoverPlacement.place(content: (100, 100), anchor: corner, preferredEdge: 2, flipped: false, screen: screen)
    #expect(side.frame.minX == 20 && side.frame.maxY == 813 && side.arrowEdge == 0 && side.tip == 126 - 36)
}

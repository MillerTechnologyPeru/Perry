import Testing
@testable import AppKitPrivate

@Test func flowLinesFillTheWidth() {
    var flow = FlowLayoutModel()
    flow.itemSize = LayoutSize(width: 50, height: 40)
    flow.interitemSpacing = 10
    flow.lineSpacing = 5
    flow.sectionInset = LayoutInsets(top: 3, left: 4, bottom: 6, right: 7)
    var frames = flow.layout(counts: [5, 2], bounds: LayoutSize(width: 200, height: 300))
    #expect(frames.items[0].map(\.x) == [4, 73.5, 143, 4, 73.5])
    #expect(frames.items[0].map(\.y) == [3, 3, 3, 48, 48])
    #expect(frames.items[1].map(\.y) == [97, 97])
    #expect(frames.contentSize == LayoutSize(width: 200, height: 143))
    flow.headerSize = LayoutSize(width: 0, height: 20)
    flow.footerSize = LayoutSize(width: 0, height: 8)
    frames = flow.layout(counts: [5, 2], bounds: LayoutSize(width: 200, height: 300))
    #expect(frames.items[0][0].y == 23 && frames.items[1][0].y == 145)
    #expect(frames.headers[1] == LayoutRect(x: 0, y: 122, width: 200, height: 20))
    #expect(frames.footers[0] == LayoutRect(x: 0, y: 114, width: 200, height: 8))
    #expect(frames.contentSize.height == 199)
    flow.headerSize = .zero
    flow.footerSize = .zero
    flow.itemSize = LayoutSize(width: 60, height: 40)
    flow.horizontal = true
    frames = flow.layout(counts: [5, 2], bounds: LayoutSize(width: 200, height: 300))
    #expect(frames.items[0].map(\.x) == [4, 4, 4, 4, 4] && frames.items[1][0].x == 75)
    #expect(abs(frames.items[0][1].y - 53.2) < 0.0001)
    #expect(frames.contentSize == LayoutSize(width: 142, height: 300))
    #expect(flow.layout(counts: [], bounds: LayoutSize(width: 200, height: 300)).contentSize == LayoutSize(width: 0, height: 300))
}

@Test func gridColumnsShareTheWidth() {
    var grid = GridLayoutModel()
    grid.minimumItemSize = LayoutSize(width: 40, height: 30)
    grid.maximumItemSize = LayoutSize(width: 70, height: 50)
    grid.margins = LayoutInsets(top: 2, left: 3, bottom: 4, right: 5)
    grid.interitemSpacing = 6
    grid.lineSpacing = 7
    var frames = grid.layout(count: 7, width: 200, itemSize: .zero, itemHeight: grid.itemHeight)
    #expect(frames.items[0].map(\.x) == [3, 52.5, 102, 151.5, 3, 52.5, 102])
    #expect(frames.items[0][4] == LayoutRect(x: 3, y: 59, width: 43.5, height: 50))
    #expect(frames.contentSize == LayoutSize(width: 200, height: 113))
    grid.maximumColumns = 2
    frames = grid.layout(count: 7, width: 200, itemSize: .zero, itemHeight: grid.itemHeight)
    #expect(frames.items[0][1] == LayoutRect(x: 79, y: 2, width: 70, height: 50))
    #expect(frames.contentSize == LayoutSize(width: 154, height: 227))
    grid.maximumColumns = 0
    grid.maximumRows = 1
    #expect(grid.columns(count: 7, width: 200, itemWidth: 40) == 7)
    var legacy = GridLayoutModel()
    legacy.maximumItemSize = LayoutSize(width: 120, height: 0)
    frames = legacy.layout(count: 3, width: 200, itemSize: LayoutSize(width: 60, height: 30), itemHeight: 30)
    #expect(frames.items[0].count == 3 && frames.items[0][0].x == 0 && abs(frames.items[0][2].x - 400.0 / 3) < 0.0001)
    #expect(abs(frames.items[0][0].width - 200.0 / 3) < 0.0001 && frames.contentSize.height == 30)
}

@Test func collectionSelection() {
    var selection = CollectionSelection()
    selection.click([0, 2], extend: false)
    #expect(selection.paths == [[0, 2]])
    selection.click([1, 0], extend: true)
    #expect(selection.paths == [[1, 0]])
    selection.allowsMultiple = true
    selection.click([0, 1], extend: true)
    #expect(selection.paths == [[0, 1], [1, 0]])
    selection.clip(to: [5, 0])
    #expect(selection.paths == [[0, 1]])
    selection.allowsEmpty = false
    selection.click(nil, extend: false)
    #expect(selection.paths == [[0, 1]])
    selection.deselect([[0, 1]])
    #expect(selection.paths.isEmpty)
}

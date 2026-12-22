import Testing
@testable import AppKitPrivate

@Suite("View placement") struct ViewPlacementTests {
    // NSAlignAllEdgesNearest: the four edges, each to the nearest pixel.
    private let allEdgesNearest: UInt64 = (1 << 16) | (1 << 17) | (1 << 18) | (1 << 19)

    @Test func edgesRoundToThePixelGrid() {
        // Observed on macOS 27.0.1 at 2x: (0.3, 0.6, 10.2, 10.7) becomes (0.5, 0.5, 10, 11).
        let rect = PlainRect(x: 0.3, y: 0.6, width: 10.2, height: 10.7)
        #expect(BackingAlignment.align(rect, options: allEdgesNearest, scale: 2) == PlainRect(x: 0.5, y: 0.5, width: 10, height: 11))
        #expect(BackingAlignment.align(rect, options: allEdgesNearest, scale: 1) == PlainRect(x: 0, y: 1, width: 11, height: 10))
    }

    @Test func enclosingGrowsOutward() {
        let rect = BackingAlignment.enclosing(PlainRect(x: 0.5, y: 0.5, width: 1, height: 1), scale: 1)
        #expect(rect == PlainRect(x: 0, y: 0, width: 2, height: 2))
    }

    @Test func readingOrderGoesByRowsThenLeftToRight() {
        let rects = [PlainRect(x: 150, y: 100, width: 100, height: 20),
                     PlainRect(x: 10, y: 150, width: 100, height: 20),
                     PlainRect(x: 10, y: 100, width: 100, height: 20)]
        #expect(KeyViewOrder.readingOrder(rects) == [1, 2, 0])
    }

    @Test func drawersSitOutsideTheEdge() {
        let parent = PlainRect(x: 100, y: 100, width: 300, height: 200)
        let left = DrawerGeometry.frame(parent: parent, edge: .minX, contentSize: (80, 150), leadingOffset: 10, trailingOffset: 20)
        #expect(left == PlainRect(x: 20, y: 120, width: 80, height: 170))
        let bottom = DrawerGeometry.frame(parent: parent, edge: .minY, contentSize: (80, 50), leadingOffset: 0, trailingOffset: 0)
        #expect(bottom == PlainRect(x: 100, y: 50, width: 300, height: 50))
    }

    @Test func contentSizesAreClamped() {
        let size = DrawerGeometry.clamp((10, 500), min: (50, 50), max: (0, 300))
        #expect(size.width == 50 && size.height == 300)
    }
}

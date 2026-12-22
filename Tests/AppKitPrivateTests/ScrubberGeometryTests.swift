import Testing
@testable import AppKitPrivate

// The frames were read back from the system's flow and proportional
// scrubber layouts on macOS 27.0.1, for a scrubber 300 by 30.
@Suite("Scrubber geometry") struct ScrubberGeometryTests {
    private let sizes = Array(repeating: (width: 50.0, height: 30.0), count: 10)

    @Test func rows() {
        let frames = ScrubberGeometry.flowFrames(sizes: sizes, spacing: 0, contentHeight: 30)
        #expect(frames[2] == .init(x: 100, y: 0, width: 50, height: 30))
        #expect(ScrubberGeometry.contentWidth(of: frames) == 500)
        let spaced = ScrubberGeometry.flowFrames(sizes: Array(repeating: (40, 30), count: 10), spacing: 5, contentHeight: 30)
        #expect(spaced[1] == .init(x: 45, y: 0, width: 40, height: 30))
        #expect(ScrubberGeometry.contentWidth(of: spaced) == 445)
        #expect(ScrubberGeometry.contentWidth(of: []) == 0)
    }

    @Test func centredSizes() {
        let frames = ScrubberGeometry.flowFrames(sizes: [(10, 20), (20, 20), (30, 20)], spacing: 0, contentHeight: 30)
        #expect(frames[1] == .init(x: 10, y: 5, width: 20, height: 20))
        #expect(ScrubberGeometry.contentWidth(of: frames) == 60)
    }

    @Test func beyondTheRow() {
        let frames = ScrubberGeometry.flowFrames(sizes: sizes, spacing: 0, contentHeight: 30)
        #expect(ScrubberGeometry.flowFrame(beyond: 99, frames: frames, standard: (50, 30), spacing: 0, contentHeight: 30).x == 4950)
        #expect(ScrubberGeometry.flowFrame(beyond: -1, frames: frames, standard: (50, 30), spacing: 0, contentHeight: 30).x == -50)
    }

    @Test func visibleItems() {
        let frames = ScrubberGeometry.flowFrames(sizes: sizes, spacing: 0, contentHeight: 30)
        #expect(ScrubberGeometry.indexes(in: frames, fromX: 0, toX: 130) == [0, 1, 2, 3])
        #expect(ScrubberGeometry.indexes(in: frames, fromX: 0, toX: 150) == [0, 1, 2, 3])
        #expect(ScrubberGeometry.indexes(in: [], fromX: 0, toX: 100).isEmpty)
    }

    @Test func shares() {
        let frames = ScrubberGeometry.proportionalFrames(count: 3, visibleItems: 4, width: 300, height: 30)
        #expect(frames[1] == .init(x: 75, y: 0, width: 75, height: 30))
        #expect(ScrubberGeometry.contentWidth(of: frames) == 225)
        #expect(ScrubberGeometry.proportionalFrames(count: 3, visibleItems: 0, width: 300, height: 30).isEmpty)
    }

    @Test func indexesFollowTheirItems() {
        #expect(ScrubberIndexes.afterInserting([0], into: 3) == 4)
        #expect(ScrubberIndexes.afterInserting([5], into: 3) == 3)
        #expect(ScrubberIndexes.afterInserting([0], into: -1) == -1)
        #expect(ScrubberIndexes.afterRemoving([1], from: 4) == 3)
        #expect(ScrubberIndexes.afterRemoving([4], from: 4) == -1)
        #expect(ScrubberIndexes.afterMoving(from: 5, to: 1, index: 5) == 1)
        #expect(ScrubberIndexes.afterMoving(from: 5, to: 1, index: 2) == 3)
        #expect(ScrubberIndexes.afterMoving(from: 1, to: 5, index: 3) == 2)
    }
}

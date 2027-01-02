// On Linux: swiftc Darwin/Frameworks/SwiftUI/Sources/SwiftUI/Compat/HSplitView.swift Scripts/test-search-split.swift -o /tmp/test-search-split
import Foundation

@main
struct SearchSplitTest {
    static func main() {
        let initial = HorizontalSplitPositions()
        precondition(initial.edges(count: 0).isEmpty)
        precondition(initial.edges(count: 1) == [0, 1])
        let left = initial.dragging(1, count: 2, width: 800, by: -200)
        precondition(left.edges(count: 2) == [0, 0.25, 1])
        precondition(initial.edges(count: 2) == [0, 0.5, 1])
        let resized = left.dragging(1, count: 2, width: 400, by: 100)
        precondition(resized.edges(count: 2) == [0, 0.5, 1])
        let four = left.edges(count: 4)
        precondition(four == [0, 0.25, 0.5, 0.75, 1])
        for delta in [-1000.0, 1000.0] {
            let moved = left.dragging(2, count: 4, width: 800, by: CGFloat(delta))
            let edges = moved.edges(count: 4)
            precondition(edges[2] == (delta < 0 ? 0.25 : 0.75))
            precondition(edges[1] == four[1] && edges[3] == four[3])
        }
        precondition(left.dragging(1, count: 2, width: 0, by: 10).edges(count: 2) == left.edges(count: 2))
        print("PASS split proportions, resize, pane count changes and drag limits")
    }
}

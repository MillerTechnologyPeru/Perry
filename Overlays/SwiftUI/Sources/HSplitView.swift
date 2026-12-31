import Foundation
#if os(macOS)
public import SwiftUICore

/// Side-by-side panes with draggable separators.
public struct HSplitView<Content: View>: View {
    private let content: Content

    public init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    public var body: some View {
        _VariadicView.Tree(HorizontalSplitRoot()) { content }
    }
}

private struct HorizontalSplitRoot: _VariadicView.UnaryViewRoot {
    func body(children: _VariadicView.Children) -> some View {
        HorizontalSplitPanes(children: children)
    }
}

private struct HorizontalSplitPanes: View {
    let children: _VariadicView.Children
    @State private var positions = HorizontalSplitPositions()
    @GestureState private var preview: HorizontalSplitPositions? = nil

    var body: some View {
        GeometryReader { geometry in
            let count = children.count
            let width = max(0, geometry.size.width - CGFloat(max(0, count - 1)))
            let edges = (preview ?? positions).edges(count: count)
            HStack(spacing: 0) {
                ForEach(children.indices, id: \.self) { index in
                    children[index]
                        .frame(width: width * (edges[index + 1] - edges[index]))
                        .clipped()
                    if index + 1 < count {
                        Color.secondary.opacity(0.4)
                            .frame(width: 1)
                            .overlay {
                                Color.clear.frame(width: 7).contentShape(Rectangle())
                                    .gesture(drag(index + 1, width: width))
                            }
                            .zIndex(1)
                    }
                }
            }
        }
    }

    private func drag(_ index: Int, width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .updating($preview) { value, state, _ in
                state = positions.dragging(index, count: children.count, width: width, by: value.translation.width)
            }
            .onEnded { value in
                positions = positions.dragging(index, count: children.count, width: width, by: value.translation.width)
            }
    }
}
#endif

/// Store proportions so resizing the window preserves a user's split.
/// When the pane count changes, start with evenly spaced separators.
struct HorizontalSplitPositions {
    private var fractions: [CGFloat] = []

    func edges(count: Int) -> [CGFloat] {
        guard count > 0 else { return [] }
        if fractions.count == count + 1 { return fractions }
        return (0...count).map { CGFloat($0) / CGFloat(count) }
    }

    func dragging(_ index: Int, count: Int, width: CGFloat, by distance: CGFloat) -> Self {
        guard index > 0, index < count, width > 0, width.isFinite, distance.isFinite else { return self }
        var result = self
        let edges = edges(count: count)
        result.fractions = edges
        let target = edges[index] + distance / width
        result.fractions[index] = min(edges[index + 1], max(edges[index - 1], target))
        return result
    }
}

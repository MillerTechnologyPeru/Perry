#if os(macOS)
import AppKit
@_spi(ForSwiftUIOnly)
@_spi(Private)
public import SwiftUICore

/// An AppKit viewport with a flipped SwiftUI document.
public struct ScrollView<Content: View>: View {
    public var axes: Axis.Set
    public var showsIndicators: Bool
    public var content: Content

    public init(_ axes: Axis.Set = .vertical, showsIndicators: Bool = true,
                @ViewBuilder content: () -> Content) {
        self.axes = axes
        self.showsIndicators = showsIndicators
        self.content = content()
    }

    public var body: some View {
        GeometryReader { geometry in
            ScrollSurface(scroll: self, size: geometry.size)
                .frame(width: geometry.size.width, height: geometry.size.height)
        }
    }
}

private struct ScrollSurface<Content: View>: NSViewRepresentable {
    let scroll: ScrollView<Content>
    let size: CGSize

    func makeNSView(context: Context) -> NSScrollView {
        let view = NSScrollView(frame: CGRect(origin: .zero, size: size))
        view.drawsBackground = false
        view.documentView = NSHostingView(rootView: scroll.content)
        return view
    }

    func updateNSView(_ view: NSScrollView, context: Context) {
        guard let document = view.documentView as? NSHostingView<Content> else { return }
        let horizontal = scroll.axes.contains(.horizontal)
        let vertical = scroll.axes.contains(.vertical)
        view.hasHorizontalScroller = horizontal && scroll.showsIndicators
        view.hasVerticalScroller = vertical && scroll.showsIndicators
        document.rootView = scroll.content

        // SwiftUI can update the representable before setting its new frame.
        // Account for space taken by the scrollers at the proposed size.
        if view.frame.size != size { view.setFrameSize(size) }
        let viewport = view.contentSize
        let ideal = document.sizeThatFits(.init(width: horizontal ? nil : viewport.width,
                                                height: vertical ? nil : viewport.height))
        let extent = CGSize(width: horizontal ? max(viewport.width, ideal.width) : viewport.width,
                            height: vertical ? max(viewport.height, ideal.height) : viewport.height)
        if document.frame.size != extent { document.setFrameSize(extent) }
    }
}
#endif

#if os(macOS)
import AppKit
public import Foundation
public import SwiftUICore

@frozen
public enum HoverPhase: Equatable, Sendable {
    case active(CGPoint)
    case ended
}

@frozen
nonisolated public struct _HoverRegionModifier: ViewModifier {
    public let callback: (Bool) -> Void

    nonisolated public init(_ callback: @escaping (Bool) -> Void) {
        self.callback = callback
    }

    public func body(content: Content) -> some View {
        content.background(HoverSurface(region: callback, phase: nil))
    }
}

extension View {
    nonisolated public func onHover(perform action: @escaping (Bool) -> Void) -> some View {
        modifier(_HoverRegionModifier(action))
    }

    nonisolated public func onContinuousHover(
        coordinateSpace: some CoordinateSpaceProtocol = .local,
        perform action: @escaping (HoverPhase) -> Void
    ) -> some View {
        background(GeometryReader { geometry in
            let origin = geometry.frame(in: coordinateSpace).origin
            HoverSurface(region: nil, phase: action, origin: origin)
        })
    }
}

private struct HoverSurface: NSViewRepresentable {
    var region: ((Bool) -> Void)?
    var phase: ((HoverPhase) -> Void)?
    var origin: CGPoint = .zero

    func makeNSView(context: Context) -> HoverTrackingView {
        let view = HoverTrackingView(frame: .zero)
        view.surface = self
        view.addTrackingArea(NSTrackingArea(rect: .zero, options: [
            .mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect
        ], owner: view, userInfo: nil))
        return view
    }

    func updateNSView(_ view: HoverTrackingView, context: Context) {
        view.surface = self
    }

    static func dismantleNSView(_ view: HoverTrackingView, coordinator: ()) {
        view.endHover()
        view.surface = nil
    }
}

private final class HoverTrackingView: NSView {
    var surface: HoverSurface?
    private var lastPoint: CGPoint?

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func mouseEntered(with event: NSEvent) { update(event) }
    override func mouseMoved(with event: NSEvent) { update(event) }
    override func mouseExited(with event: NSEvent) { endHover() }

    private func update(_ event: NSEvent) {
        guard let surface else { return }
        let local = convert(event.locationInWindow, from: nil)
        let point = CGPoint(x: local.x + surface.origin.x, y: local.y + surface.origin.y)
        // AppKit can report entry and movement at the same location.
        guard point != lastPoint else { return }
        let entering = lastPoint == nil
        lastPoint = point
        if entering { surface.region?(true) }
        surface.phase?(.active(point))
    }

    func endHover() {
        guard lastPoint != nil else { return }
        lastPoint = nil
        surface?.region?(false)
        surface?.phase?(.ended)
    }
}
#endif

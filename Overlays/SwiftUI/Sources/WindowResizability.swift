#if os(macOS)
import AppKit
import Foundation

/// How a window's content constrains its initial resize limits.
public struct WindowResizability: Sendable, Hashable {
    private enum Role: Hashable, Sendable { case automatic, contentMinSize, contentSize }
    private let role: Role

    public static var automatic: Self { Self(role: .automatic) }
    public static var contentMinSize: Self { Self(role: .contentMinSize) }
    public static var contentSize: Self { Self(role: .contentSize) }

    @MainActor
    func apply(to window: NSWindow, measure: (CGSize) -> CGSize) {
        guard role != .automatic else { return }
        let minimum = measure(.zero)
        window.contentMinSize = minimum
        guard role == .contentSize else { return }
        let maximum = measure(CGSize(width: CGFloat.infinity, height: CGFloat.infinity))
        // AppKit represents an unconstrained dimension with a finite limit.
        let limit = window.contentMaxSize
        window.contentMaxSize = CGSize(
            width: max(minimum.width, maximum.width.isFinite ? maximum.width : limit.width),
            height: max(minimum.height, maximum.height.isFinite ? maximum.height : limit.height)
        )
    }
}

@available(SwiftUI_v4_0, *)
extension Scene {
    nonisolated public func windowResizability(_ resizability: WindowResizability) -> some Scene {
        transformPreference(SceneList.Key.self) { list in
            for index in list.items.indices {
                list.items[index].resizability = resizability
            }
        }
    }
}
#endif

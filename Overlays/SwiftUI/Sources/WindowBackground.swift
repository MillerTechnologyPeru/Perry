// Window styles used by macOS views hosted in rectangular containers.
#if os(macOS)
public import SwiftUICore

/// Use the environment's background, including its color scheme.
@available(SwiftUI_v5_0, *)
@frozen
public struct WindowBackgroundShapeStyle: ShapeStyle {
    public init() {}

    public func _apply(to shape: inout _ShapeStyle_Shape) {
        BackgroundStyle()._apply(to: &shape)
    }

    public static func _apply(to type: inout _ShapeStyle_ShapeType) {
        BackgroundStyle._apply(to: &type)
    }
}

@available(SwiftUI_v7_0, *)
extension View {
    /// Perry's window hosts expose no corner insets. For a rectangular
    /// container, neither moving the content nor resizing it is necessary.
    nonisolated public func containerCornerOffset(_ edges: Edge.Set = .all, sizeToFit: Bool = false) -> some View {
        self
    }
}
#endif

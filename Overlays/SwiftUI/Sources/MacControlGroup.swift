#if os(macOS)
public import SwiftUICore

@MainActor
public protocol ControlGroupStyle {
    associatedtype Body: View
    typealias Configuration = ControlGroupStyleConfiguration

    @ViewBuilder func makeBody(configuration: Configuration) -> Body
}

public struct ControlGroupStyleConfiguration {
    public struct Content: View {
        fileprivate let row: @MainActor (Bool) -> AnyView
        public var body: some View { row(false) }
    }

    public let content: Content
}

public struct NavigationControlGroupStyle: ControlGroupStyle {
    nonisolated public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        configuration.content.row(true)
    }
}

extension ControlGroupStyle where Self == NavigationControlGroupStyle {
    public static var navigation: Self { .init() }
}

private struct GroupStyleKey: EnvironmentKey {
    typealias Value = @MainActor (ControlGroupStyleConfiguration) -> AnyView
    static let defaultValue: Value = { AnyView($0.content) }
}

extension EnvironmentValues {
    fileprivate var groupStyle: GroupStyleKey.Value {
        get { self[GroupStyleKey.self] }
        set { self[GroupStyleKey.self] = newValue }
    }
}

extension View {
    nonisolated public func controlGroupStyle<S: ControlGroupStyle>(_ style: S) -> some View {
        environment(\.groupStyle, { AnyView(style.makeBody(configuration: $0)) })
    }
}

nonisolated public struct ControlGroup<Content: View>: View {
    @Environment(\.groupStyle) private var style
    private let content: Content

    nonisolated public init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    @MainActor public var body: some View {
        // Lay out the controls before erasing their type so a tuple of buttons
        // keeps its order and each button remains independently interactive.
        let controls = ControlGroupStyleConfiguration.Content { [content] compact in
            AnyView(HStack(spacing: compact ? 4 : nil) { content })
        }
        return style(.init(content: controls))
    }
}
#endif

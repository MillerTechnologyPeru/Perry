#if os(macOS)
import AppKit
public import SwiftUICore

private struct SingleWindowAttributes: WindowSceneConfigurationAttributes {
    func sceneListValue(_ configuration: WindowSceneConfiguration<Self>) -> SceneList.Item.Value {
        .singleWindow(SingleWindowConfiguration(title: configuration.title, content: configuration.mainContent))
    }
}

/// A scene with one window for its identifier.
@MainActor
public struct Window<Content: View>: Scene {
    private let title: Text
    private let id: String
    private let content: Content

    public init(_ title: LocalizedStringKey, id: String, @ViewBuilder content: () -> Content) {
        self.title = Text(title)
        self.id = id
        self.content = content()
    }

    public var body: some Scene {
        WindowSceneList(
            configuration: WindowSceneConfiguration(
                attributes: SingleWindowAttributes(), mainContent: AnyView(content), title: title
            ),
            id: id, contentType: Content.self
        )
    }
}

private struct WindowInputKey: EnvironmentKey {
    static var defaultValue: AnyHashable? { nil }
}

extension EnvironmentValues {
    fileprivate var windowInput: AnyHashable? {
        get { self[WindowInputKey.self] }
        set { self[WindowInputKey.self] = newValue }
    }

    public var openWindow: OpenWindowAction { OpenWindowAction() }
}

/// Keep a separate binding for each window, initialized by its opening action.
public struct PresentedWindowContent<Value: Codable & Hashable, Content: View>: View {
    @Environment(\.windowInput) private var input
    fileprivate let content: (Binding<Value?>) -> Content

    fileprivate init(content: @escaping (Binding<Value?>) -> Content) {
        self.content = content
    }

    public var body: some View {
        BoundContent(value: input?.base as? Value, content: content)
    }

    private struct BoundContent: View {
        @State var value: Value?
        let content: (Binding<Value?>) -> Content

        var body: some View { content($value) }
    }
}

extension WindowGroup {
    public init<Title: StringProtocol, Value: Codable & Hashable, Root: View>(
        _ title: Title, id: String, for type: Value.Type,
        @ViewBuilder content: @escaping (Binding<Value?>) -> Root
    ) where Content == PresentedWindowContent<Value, Root> {
        self.init(id: id, title: Text(verbatim: String(title))) {
            PresentedWindowContent(content: content)
        }
        presentationDataType = type
    }
}

/// Opens a named scene from the running application.
public struct OpenWindowAction: Sendable {
    @MainActor public func callAsFunction(id: String) {
        open(id: id, value: nil)
    }

    @MainActor public func callAsFunction<Value: Codable & Hashable>(id: String, value: Value) {
        open(id: id, value: AnyHashable(value))
    }

    @MainActor private func open(id: String, value: AnyHashable?) {
        guard let graph = AppGraph.shared, let scenes = graph.rootSceneList,
              let item = scenes.items.first(where: { $0.id == .string(id) }) else { return }
        let reuse: Bool
        switch item.value {
        case .singleWindow:
            guard value == nil else { return }
            if scenes.items.first?.id == item.id,
               let initial = (NSApp.delegate as? AppDelegate)?.windowVC {
                initial.showWindow(nil)
                return
            }
            reuse = true
        case let .windowGroup(group):
            if let value, group.presentationDataType != type(of: value.base) { return }
            reuse = value != nil
        case .settings:
            return
        }

        let windows = PresentedWindows.shared
        if reuse, let existing = windows.controller(id: id, value: value) {
            existing.showWindow(nil)
            return
        }
        let root = item.value.view.rootEnvironment(sceneID: item.id)
            .environment(\.windowInput, value)
        let host = NSHostingController(rootView: root)
        host.host.frame.size = item.defaultSize ?? WindowSizeConstants.defaultProposedSize.fixingUnspecifiedDimensions()
        if let configuration = graph.rendererConfiguration {
            host._rendererConfiguration = configuration
        }
        let controller = WindowController(host, item: item)
        windows.show(controller, id: id, value: value)
    }
}

@MainActor
private final class PresentedWindows: NSObject {
    static let shared = PresentedWindows()
    private var entries: [ObjectIdentifier: (id: String, value: AnyHashable?, controller: NSWindowController)] = [:]

    override init() {
        super.init()
        NotificationCenter.default.addObserver(self, selector: #selector(closed(_:)),
                                                name: NSWindow.willCloseNotification, object: nil)
    }

    func controller(id: String, value: AnyHashable?) -> NSWindowController? {
        entries.values.first { $0.id == id && $0.value == value }?.controller
    }

    func show(_ controller: NSWindowController, id: String, value: AnyHashable?) {
        guard let window = controller.window else { return }
        entries[ObjectIdentifier(window)] = (id, value, controller)
        controller.showWindow(nil)
    }

    @objc private func closed(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        entries.removeValue(forKey: ObjectIdentifier(window))
    }
}
#endif

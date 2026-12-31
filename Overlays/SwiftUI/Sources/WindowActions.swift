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

private struct SettingsAttributes: WindowSceneConfigurationAttributes {
    func sceneListValue(_ configuration: WindowSceneConfiguration<Self>) -> SceneList.Item.Value {
        .settings(configuration.mainContent)
    }
}

/// The application's settings window, presented on demand.
@MainActor
public struct Settings<Content: View>: Scene {
    private let content: Content

    public init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    public var body: some Scene {
        WindowSceneList(
            configuration: WindowSceneConfiguration(
                attributes: SettingsAttributes(), mainContent: AnyView(content), title: nil
            ),
            id: nil, contentType: Content.self
        )
    }
}

extension SceneList {
    var initialWindowItem: Item? {
        var fallback: Item?
        for item in items {
            if case .settings = item.value { continue }
            let launch = item.windowBehavior.launch
            if launch == .presented { return item }
            if launch == .automatic && fallback == nil { fallback = item }
        }
        return fallback
    }
}

public struct OpenSettingsAction: Sendable {
    @MainActor public func callAsFunction() {
        guard let graph = AppGraph.shared,
              let item = graph.rootSceneList?.items.first(where: {
                  if case .settings = $0.value { return true }
                  return false
              }) else { return }
        PresentedWindows.shared.open(item, in: graph, value: nil, reuse: true)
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

    public var openSettings: OpenSettingsAction { OpenSettingsAction() }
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
            if scenes.initialWindowItem?.id == item.id,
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

        PresentedWindows.shared.open(item, in: graph, value: value, reuse: reuse)
    }
}

@MainActor
private final class PresentedWindows: NSObject {
    static let shared = PresentedWindows()
    private var entries: [ObjectIdentifier: (id: SceneID, value: AnyHashable?, controller: NSWindowController)] = [:]

    override init() {
        super.init()
        NotificationCenter.default.addObserver(self, selector: #selector(closed(_:)),
                                                name: NSWindow.willCloseNotification, object: nil)
    }

    func open(_ item: SceneList.Item, in graph: AppGraph, value: AnyHashable?, reuse: Bool) {
        if reuse, let existing = entries.values.first(where: { $0.id == item.id && $0.value == value })?.controller {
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
        guard let window = controller.window else { return }
        entries[ObjectIdentifier(window)] = (item.id, value, controller)
        controller.showWindow(nil)
    }

    @objc private func closed(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        entries.removeValue(forKey: ObjectIdentifier(window))
    }
}
#endif

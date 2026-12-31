#if os(macOS)
import AppKit
public import SwiftUICore

public struct SceneLaunchBehavior: Sendable, Hashable {
    private let presentedAtLaunch: Bool?
    public static var automatic: Self { Self(presentedAtLaunch: nil) }
    public static var presented: Self { Self(presentedAtLaunch: true) }
    public static var suppressed: Self { Self(presentedAtLaunch: false) }
}

public struct SceneRestorationBehavior: Sendable, Hashable {
    fileprivate let enabledValue: Bool?
    public static var automatic: Self { Self(enabledValue: nil) }
    public static var disabled: Self { Self(enabledValue: false) }
    public static var enabled: Self { Self(enabledValue: true) }
}

public struct WindowInteractionBehavior: Sendable, Hashable {
    fileprivate let enabledValue: Bool?
    public static var automatic: Self { Self(enabledValue: nil) }
    public static var enabled: Self { Self(enabledValue: true) }
    public static var disabled: Self { Self(enabledValue: false) }
}

public protocol WindowToolbarStyle {}

public struct UnifiedWindowToolbarStyle: WindowToolbarStyle, Sendable {
    fileprivate let showsTitle: Bool
    public init() { self.init(showsTitle: true) }
    public init(showsTitle: Bool) { self.showsTitle = showsTitle }
}

struct WindowBehavior {
    var launch: SceneLaunchBehavior = .automatic
    var restoration: SceneRestorationBehavior = .automatic
    var backgroundDrag: WindowInteractionBehavior = .automatic
    var unifiedToolbar: UnifiedWindowToolbarStyle?

    @MainActor
    func apply(to window: NSWindow) {
        if let restore = restoration.enabledValue { window.isRestorable = restore }
        if let drag = backgroundDrag.enabledValue { window.isMovableByWindowBackground = drag }
        if let toolbar = unifiedToolbar {
            if #available(macOS 11, *) { window.toolbarStyle = .unified }
            if !toolbar.showsTitle { window.titleVisibility = .hidden }
        }
    }
}

@available(SwiftUI_v4_0, *)
extension Scene {
    nonisolated private func configureWindows(
        _ configure: @escaping @Sendable (inout SceneList.Item) -> Void
    ) -> some Scene {
        transformPreference(SceneList.Key.self) { list in
            for index in list.items.indices { configure(&list.items[index]) }
        }
    }

    nonisolated public func commandsRemoved() -> some Scene {
        configureWindows { $0.options.insert(.commandsRemoved) }
    }

    nonisolated public func defaultLaunchBehavior(_ behavior: SceneLaunchBehavior) -> some Scene {
        configureWindows { $0.windowBehavior.launch = behavior }
    }

    nonisolated public func restorationBehavior(_ behavior: SceneRestorationBehavior) -> some Scene {
        configureWindows { $0.windowBehavior.restoration = behavior }
    }

    nonisolated public func windowBackgroundDragBehavior(_ behavior: WindowInteractionBehavior) -> some Scene {
        configureWindows { $0.windowBehavior.backgroundDrag = behavior }
    }

    nonisolated public func windowToolbarStyle<S: WindowToolbarStyle>(_ style: S) -> some Scene {
        let unified = style as? UnifiedWindowToolbarStyle
        return configureWindows { $0.windowBehavior.unifiedToolbar = unified }
    }
}

extension View {
    nonisolated public func windowMinimizeBehavior(_ behavior: WindowInteractionBehavior) -> some View {
        background(MinimizeControl(behavior: behavior))
    }
}

private struct MinimizeControl: NSViewRepresentable {
    let behavior: WindowInteractionBehavior

    func makeNSView(context: Context) -> MinimizeView {
        let view = MinimizeView(frame: .zero)
        view.behavior = behavior
        return view
    }

    func updateNSView(_ view: MinimizeView, context: Context) {
        view.behavior = behavior
    }

    static func dismantleNSView(_ view: MinimizeView, coordinator: ()) {
        view.behavior = .automatic
    }
}

private final class MinimizeView: NSView {
    private var original: Bool?
    var behavior: WindowInteractionBehavior = .automatic {
        didSet { apply(behavior) }
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        apply(.automatic)
        super.viewWillMove(toWindow: newWindow)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        apply(behavior)
    }

    private func apply(_ behavior: WindowInteractionBehavior) {
        guard let window, let enabled = behavior.enabledValue ?? original else { return }
        if original == nil { original = window.styleMask.contains(.miniaturizable) }
        if enabled {
            window.styleMask.insert(.miniaturizable)
        } else {
            window.styleMask.remove(.miniaturizable)
        }
        if behavior == .automatic { original = nil }
    }
}
#endif

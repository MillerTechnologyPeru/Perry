#if os(macOS)
public protocol WindowStyle {}

public struct HiddenTitleBarWindowStyle: WindowStyle {
    public init() {}
}

@available(SwiftUI_v4_0, *)
extension Scene {
    nonisolated public func windowStyle<S: WindowStyle>(_ style: S) -> some Scene {
        let hidden = style is HiddenTitleBarWindowStyle
        return transformPreference(SceneList.Key.self) { list in
            guard hidden else { return }
            for index in list.items.indices {
                list.items[index].hidesTitleBar = true
            }
        }
    }
}
#endif

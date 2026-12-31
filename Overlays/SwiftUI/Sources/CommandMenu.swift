#if os(macOS)
import Foundation
public import SwiftUICore

@available(SwiftUI_v2_0, *)
extension CommandGroupPlacement {
    fileprivate init(menuTitle: Text) {
        menuTitle.assertUnstyled()
        name = menuTitle
        id = UUID()
    }
}

@available(SwiftUI_v2_0, *)
extension CommandGroup {
    fileprivate init(menu: CommandGroupPlacement, content: Content) {
        change = CommandOperation(mutation: .topLevel, placement: menu, content: content)
    }
}

/// A top-level menu in the Mac menu bar.
@available(SwiftUI_v2_0, *)
public struct CommandMenu<Content: View>: Commands {
    private let group: CommandGroup<Content>

    public init(_ name: Text, @ViewBuilder content: () -> Content) {
        // Keep the placement stable across body reads. The menu bar resolves
        // its Text in the current environment when building the menu.
        group = CommandGroup(menu: CommandGroupPlacement(menuTitle: name), content: content())
    }

    public init(_ nameKey: LocalizedStringKey, @ViewBuilder content: () -> Content) {
        self.init(Text(nameKey), content: content)
    }

    @_disfavoredOverload
    public init<S: StringProtocol>(_ name: S, @ViewBuilder content: () -> Content) {
        self.init(Text(verbatim: String(name)), content: content)
    }

    public var body: some Commands { group }
}
#endif

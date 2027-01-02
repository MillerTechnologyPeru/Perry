// The protocol that ties a SwiftUI environment key to a trait. SwiftUI
// declared it first, so its symbols keep that module's name; the protocol it
// refines is SwiftUICore's, the framework under both. SwiftUI reads its
// descriptor as it starts.
public import SwiftUICore

/// An environment key whose value is also a trait.
@available(iOS 17.0, tvOS 17.0, *)
@_originallyDefinedIn(module: "SwiftUI", iOS 26.0)
@_originallyDefinedIn(module: "SwiftUI", tvOS 26.0)
@available(macOS, unavailable)
@available(watchOS, unavailable)
public protocol UITraitBridgedEnvironmentKey : SwiftUICore.EnvironmentKey {
  /// The key's value as a trait collection has it.
  static func read(from traitCollection: UITraitCollection) -> Self.Value
  /// Sets the traits that stand for the key's value.
  static func write(to mutableTraits: inout any UIKit.UIMutableTraits, value: Self.Value)
}

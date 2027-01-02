// Renaming from a navigation bar's title: the delegate, which is a Swift
// protocol, and its defaults. Declarations are the SDK interface's.

@available(iOS 16.0, *)
@available(tvOS, unavailable)
@available(watchOS, unavailable)
@preconcurrency @_Concurrency.MainActor public protocol UINavigationItemRenameDelegate : AnyObject {
  @_Concurrency.MainActor @preconcurrency func navigationItem(_: UINavigationItem, didEndRenamingWith title: Swift.String)
  @_Concurrency.MainActor @preconcurrency func navigationItemShouldBeginRenaming(_: UINavigationItem) -> Swift.Bool
  @_Concurrency.MainActor @preconcurrency func navigationItem(_: UINavigationItem, willBeginRenamingWith suggestedTitle: Swift.String, selectedRange: Swift.Range<Swift.String.Index>) -> (Swift.String, Swift.Range<Swift.String.Index>)
  @_Concurrency.MainActor @preconcurrency func navigationItem(_: UINavigationItem, shouldEndRenamingWith title: Swift.String) -> Swift.Bool
}

@available(iOS 16.0, *)
@available(tvOS, unavailable)
@available(watchOS, unavailable)
extension UIKit.UINavigationItemRenameDelegate {
  @_Concurrency.MainActor @preconcurrency public func navigationItemShouldBeginRenaming(_ navigationItem: UINavigationItem) -> Swift.Bool { true }
  @_Concurrency.MainActor @preconcurrency public func navigationItem(_ navigationItem: UINavigationItem, willBeginRenamingWith suggestedTitle: Swift.String, selectedRange: Swift.Range<Swift.String.Index>) -> (Swift.String, Swift.Range<Swift.String.Index>) { (suggestedTitle, selectedRange) }
  @_Concurrency.MainActor @preconcurrency public func navigationItem(_ navigationItem: UINavigationItem, shouldEndRenamingWith title: Swift.String) -> Swift.Bool { true }
}

extension UINavigationItem {
  /// Not retained.
  @available(iOS 16.0, *)
  @available(tvOS, unavailable)
  @available(watchOS, unavailable)
  @_Concurrency.MainActor @preconcurrency weak public var renameDelegate: (any UIKit.UINavigationItemRenameDelegate)? {
    get { value(forKey: "renameDelegate") as? any UIKit.UINavigationItemRenameDelegate }
    set { setValue(newValue, forKey: "renameDelegate") }
  }
}

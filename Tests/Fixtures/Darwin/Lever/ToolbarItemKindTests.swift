import AppKit
import Foundation

// Menu, search and tracking separator toolbar items. Values were read back
// from the system's own AppKit on macOS 27.0.1 with the same calls.

func runToolbarItemKindTests() {
    let menuItem = NSMenuToolbarItem(itemIdentifier: NSToolbarItem.Identifier("menu"))
    check(menuItem.menu.items.isEmpty && menuItem.showsIndicator, "a menu item starts with an empty menu and an indicator")
    let menu = NSMenu(title: "Choices")
    menuItem.menu = menu
    menuItem.showsIndicator = false
    check(menuItem.menu === menu && !menuItem.showsIndicator, "a menu item keeps its menu and indicator")

    let search = NSSearchToolbarItem(itemIdentifier: NSToolbarItem.Identifier("search"))
    check(search.preferredWidthForSearchField == 240, "the preferred width starts at 240: \(search.preferredWidthForSearchField)")
    check(search.resignsFirstResponderWithCancel, "cancelling resigns by default")
    check(search.searchField === search.searchField, "the search field is made once")
    search.preferredWidthForSearchField = 300
    check(search.preferredWidthForSearchField == 300, "the preferred width is kept")
    let field = NSSearchField(frame: .zero)
    search.searchField = field
    check(search.searchField === field, "a search field given is kept")
    search.beginSearchInteraction()
    search.endSearchInteraction()

    let splitView = NSSplitView()
    let separator = NSTrackingSeparatorToolbarItem(identifier: NSToolbarItem.Identifier("tracking"), splitView: splitView, dividerIndex: 2)
    check(separator.splitView === splitView && separator.dividerIndex == 2 && separator.itemIdentifier.rawValue == "tracking",
          "a tracking separator keeps its split view and divider")
    let plain = NSTrackingSeparatorToolbarItem(itemIdentifier: NSToolbarItem.Identifier("plain"))
    check(plain.dividerIndex == 0, "the divider starts at 0")
}

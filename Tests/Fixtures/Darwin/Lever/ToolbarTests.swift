import AppKit
import Foundation

// Toolbars. The values were read back from the system's own AppKit on
// macOS 27.0.1 with the same calls.

private final class ToolbarMaker: NSObject, NSToolbarDelegate {
    var log: [String] = []

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        log.append("make \(identifier.rawValue)")
        if identifier.rawValue == "none" { return nil }
        let item = NSToolbarItem(itemIdentifier: identifier)
        item.label = identifier.rawValue.uppercased()
        return item
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [NSToolbarItem.Identifier("a"), .flexibleSpace, NSToolbarItem.Identifier("b"), NSToolbarItem.Identifier("none")]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [NSToolbarItem.Identifier("a"), NSToolbarItem.Identifier("b"), NSToolbarItem.Identifier("c")]
    }

    func toolbarWillAddItem(_ notification: Notification) {
        let item = notification.userInfo?["item"] as? NSToolbarItem
        log.append("will \(item?.itemIdentifier.rawValue ?? "?") \(notification.userInfo?["newIndex"] as? Int ?? -1)")
    }

    func toolbarDidRemoveItem(_ notification: Notification) {
        log.append("removed \((notification.userInfo?["item"] as? NSToolbarItem)?.itemIdentifier.rawValue ?? "?")")
    }
}

func runToolbarTests() {
    let toolbar = NSToolbar(identifier: "T")
    check(toolbar.identifier == "T" && NSToolbar().identifier == "", "a toolbar's identifier")
    check(!toolbar.isVisible && toolbar.displayMode == .iconAndLabel && toolbar.sizeMode == .regular, "a toolbar's display")
    check(!toolbar.allowsUserCustomization && toolbar.allowsDisplayModeCustomization && !toolbar.autosavesConfiguration
          && !toolbar.allowsExtensionItems && !toolbar.customizationPaletteIsRunning && !toolbar.showsBaselineSeparator,
          "a toolbar's settings")
    check(toolbar.items.isEmpty && toolbar.visibleItems?.isEmpty == true && toolbar.selectedItemIdentifier == nil
          && toolbar.centeredItemIdentifiers.isEmpty, "a new toolbar is empty")

    let maker = ToolbarMaker()
    toolbar.delegate = maker
    check(toolbar.items.isEmpty && maker.log.isEmpty, "the delegate is not asked until the toolbar is in a window")
    toolbar.isVisible = true
    check(toolbar.items.isEmpty && maker.log.isEmpty, "showing the toolbar alone loads nothing")
    toolbar.isVisible = false
    let configuration = toolbar.configuration
    check(configuration["TB Display Mode"] as? Int == 1 && configuration["TB Size Mode"] as? Int == 1
          && configuration["TB Icon Size Mode"] as? Int == 1 && configuration["TB Is Shown"] as? Int == 1, "the configuration")

    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 200), styleMask: [.titled], backing: .buffered, defer: true)
    window.toolbar = toolbar
    check(window.toolbar === toolbar && toolbar.isVisible, "a window's toolbar is shown")
    check(toolbar.items.map(\.itemIdentifier.rawValue) == ["a", "NSToolbarFlexibleSpaceItem", "b"], "the default items, without the missing one")
    check(maker.log == ["make a", "will a 0", "will NSToolbarFlexibleSpaceItem 1", "make b", "will b 2", "make none"],
          "the delegate makes the items and hears them added: \(maker.log)")
    check(toolbar.items.allSatisfy { $0.toolbar === toolbar } && toolbar.items[0].label == "A", "the items know their toolbar")
    check(toolbar.items[0].isVisible && toolbar.visibleItems?.count == 3, "the items are shown")

    maker.log = []
    toolbar.insertItem(withItemIdentifier: NSToolbarItem.Identifier("c"), at: 1)
    check(toolbar.itemIdentifiers.map(\.rawValue) == ["a", "c", "NSToolbarFlexibleSpaceItem", "b"], "an item is inserted")
    let removed = toolbar.items[0]
    toolbar.removeItem(at: 0)
    check(maker.log.last == "removed a" && removed.toolbar === toolbar && !removed.isVisible, "an item is removed but names its toolbar")
    toolbar.removeItem(identifier: NSToolbarItem.Identifier("b"))
    check(toolbar.itemIdentifiers.map(\.rawValue) == ["c", "NSToolbarFlexibleSpaceItem"], "an item is removed by identifier")

    let kept = toolbar.items[0]
    toolbar.itemIdentifiers = [.space, NSToolbarItem.Identifier("c")]
    check(toolbar.itemIdentifiers == [.space, NSToolbarItem.Identifier("c")] && toolbar.items[1] === kept, "setting the identifiers keeps items")
    check(toolbar.items[0].paletteLabel == "Space", "the space's palette label")
    window.toggleToolbarShown(nil)
    check(!toolbar.isVisible && kept.isVisible, "the toolbar is hidden; its items still count as visible")

    let item = NSToolbarItem(itemIdentifier: NSToolbarItem.Identifier("x"))
    check(item.label == "" && item.paletteLabel == "" && item.title == "" && item.toolTip == nil, "an item's texts")
    check(item.isEnabled && !item.isBordered && item.tag == -1 && item.visibilityPriority == .standard && item.autovalidates,
          "an item's settings")
    check(!item.isNavigational && !item.isVisible && !item.isHidden && item.possibleLabels.isEmpty && !item.allowsDuplicatesInToolbar,
          "an item's state")
    check(item.minSize == NSSize(width: 32, height: 32) && item.maxSize == NSSize(width: 32, height: 32), "an item's sizes")
    item.label = "L"
    check(item.paletteLabel == "L" && item.title == "", "the label is the palette label until that is set")
    item.title = "T"
    check(item.label == "L" && item.title == "T", "the title is apart from the label")
    let copy = item.copy() as! NSToolbarItem
    check(copy !== item && copy.label == "L" && copy.itemIdentifier == item.itemIdentifier, "a copy")

    let group = NSToolbarItemGroup(itemIdentifier: NSToolbarItem.Identifier("g"), titles: ["one", "two"], selectionMode: .selectOne,
                                   labels: ["L1", "L2"], target: nil, action: nil)
    check(group.subitems.map(\.title) == ["one", "two"] && group.subitems.map(\.label) == ["L1", "L2"], "a group of titles")
    check(group.subitems.allSatisfy { UUID(uuidString: $0.itemIdentifier.rawValue) != nil }, "the items have unique identifiers")
    check(group.selectedIndex == -1 && group.selectionMode == .selectOne && group.controlRepresentation == .automatic && group.label == "",
          "a group's defaults")
    group.selectedIndex = 1
    check(group.isSelected(at: 1) && !group.isSelected(at: 0), "selecting one item")
    group.setSelected(true, at: 0)
    check(group.selectedIndex == 0 && !group.isSelected(at: 1), "selecting another deselects the first")
    group.selectionMode = .selectAny
    group.setSelected(true, at: 1)
    check(group.selectedIndex == 1 && group.isSelected(at: 0) && group.isSelected(at: 1), "selecting any number")
    check(NSToolbarItemGroup(itemIdentifier: NSToolbarItem.Identifier("h")).subitems.isEmpty, "an empty group")
}

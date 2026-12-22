import AppKit
import Foundation

// Touch bars, their items and scrubbers. The expected values were read back
// from the system's own AppKit on macOS 27.0.1 with the same calls, on a Mac
// without a Touch Bar.

/// Makes the item for "made" and counts how often it is asked.
private final class CountingBarDelegate: NSObject, NSTouchBarDelegate {
    var asked: [String] = []
    func touchBar(_ touchBar: NSTouchBar, makeItemForIdentifier identifier: NSTouchBarItem.Identifier) -> NSTouchBarItem? {
        asked.append(identifier.rawValue)
        return identifier.rawValue == "made" ? NSCustomTouchBarItem(identifier: identifier) : nil
    }
}

/// A responder that offers a bar of its own and counts how often it makes one.
private final class BarMakingResponder: NSResponder {
    var made = 0
    override func makeTouchBar() -> NSTouchBar? {
        made += 1
        return NSTouchBar()
    }
}

/// Says how many items a scrubber has and makes a plain view for each.
private final class CountingScrubberSource: NSObject, NSScrubberDataSource, NSScrubberDelegate {
    var countAsked = 0
    var selections: [Int] = []
    func numberOfItems(for scrubber: NSScrubber) -> Int {
        countAsked += 1
        return 10
    }
    func scrubber(_ scrubber: NSScrubber, viewForItemAt index: Int) -> NSScrubberItemView {
        NSScrubberItemView()
    }
    func scrubber(_ scrubber: NSScrubber, didSelectItemAt selectedIndex: Int) { selections.append(selectedIndex) }
}

func runTouchBarTests() {
    let bar = NSTouchBar()
    check(bar.customizationIdentifier == nil && bar.defaultItemIdentifiers.isEmpty && bar.templateItems.isEmpty,
          "a bar starts empty")
    check(bar.principalItemIdentifier == nil && bar.escapeKeyReplacementItemIdentifier == nil && bar.delegate == nil,
          "a bar has no principal item, escape item or delegate")
    check(bar.customizationAllowedItemIdentifiers.isEmpty && bar.customizationRequiredItemIdentifiers.isEmpty,
          "a bar allows no customization")
    check(!bar.isVisible, "a bar is not showing without a Touch Bar")
    check(!NSTouchBar.isAutomaticCustomizeTouchBarMenuItemEnabled, "the customize item is off")

    let ids = [NSTouchBarItem.Identifier("a"), NSTouchBarItem.Identifier("made")]
    bar.customizationIdentifier = "bar"
    bar.defaultItemIdentifiers = ids
    check(bar.itemIdentifiers == ids, "the bar shows its default items, even with a customization name")

    let template = NSCustomTouchBarItem(identifier: NSTouchBarItem.Identifier("a"))
    bar.templateItems = [template]
    let delegate = CountingBarDelegate()
    bar.delegate = delegate
    check(bar.item(forIdentifier: NSTouchBarItem.Identifier("a")) === template && delegate.asked.isEmpty,
          "a template item is used without asking the delegate")
    let made = bar.item(forIdentifier: NSTouchBarItem.Identifier("made"))
    check(made != nil && bar.item(forIdentifier: NSTouchBarItem.Identifier("made")) === made && delegate.asked == ["made"],
          "an item the delegate made is kept")
    check(bar.item(forIdentifier: NSTouchBarItem.Identifier("none")) == nil
          && bar.item(forIdentifier: NSTouchBarItem.Identifier("none")) == nil
          && delegate.asked == ["made", "none", "none"], "a missing item is asked for again")
    check(bar.item(forIdentifier: .flexibleSpace) != nil && !delegate.asked.contains(NSTouchBarItem.Identifier.flexibleSpace.rawValue),
          "the bar makes its own spaces")

    let archived = try? NSKeyedArchiver.archivedData(withRootObject: bar, requiringSecureCoding: false)
    let restored = archived.flatMap { try? NSKeyedUnarchiver.unarchiveTopLevelObjectWithData($0) } as? NSTouchBar
    check(restored?.customizationIdentifier == "bar" && restored?.defaultItemIdentifiers == ids
          && restored?.templateItems.count == 1, "a bar keeps its names and templates through an archive")

    let item = NSTouchBarItem(identifier: NSTouchBarItem.Identifier("plain"))
    check(item.identifier.rawValue == "plain" && item.visibilityPriority.rawValue == 0, "an item's identifier and priority")
    check(item.view == nil && item.viewController == nil && item.customizationLabel == "" && !item.isVisible,
          "a plain item has no view and no label")

    let custom = NSCustomTouchBarItem(identifier: NSTouchBarItem.Identifier("custom"))
    let lazyView = custom.view
    check(custom.view === lazyView && custom.viewController == nil, "a custom item makes a view once")
    let controller = NSViewController()
    controller.view = NSView()
    custom.viewController = controller
    check(custom.view === controller.view, "a controller's view is the item's")
    let own = NSView()
    custom.view = own
    check(custom.view === own && custom.viewController == nil, "setting the view lets go of the controller")
    custom.customizationLabel = "Name"
    check(custom.customizationLabel == "Name", "a custom item's label")
    custom.setValue(nil, forKey: "customizationLabel")
    check(custom.customizationLabel == "", "a nil label is empty")

    let first = NSCustomTouchBarItem(identifier: NSTouchBarItem.Identifier("one"))
    let second = NSCustomTouchBarItem(identifier: NSTouchBarItem.Identifier("two"))
    let group = NSGroupTouchBarItem(identifier: NSTouchBarItem.Identifier("group"), items: [first, second])
    check(group.groupTouchBar.defaultItemIdentifiers.map { $0.rawValue } == ["one", "two"]
          && group.groupTouchBar.templateItems == [first, second], "a group's bar holds its items in order")
    check(group.customizationLabel == "" && !group.prefersEqualWidths && group.groupUserInterfaceLayoutDirection == .leftToRight,
          "a group's defaults")

    let responder = NSResponder()
    check(responder.touchBar == nil, "a responder offers no bar")
    let maker = BarMakingResponder()
    let offered = maker.touchBar
    check(offered != nil && maker.touchBar === offered && maker.made == 1, "a responder's bar is made once")
    maker.touchBar = nil
    check(maker.touchBar != nil && maker.made == 2, "a cleared bar is made again")
    check(NSView().allowedTouchTypes == .direct, "a view takes direct touches")

    let scrubber = NSScrubber(frame: NSRect(x: 0, y: 0, width: 200, height: 30))
    check(scrubber.scrubberLayout is NSScrubberFlowLayout && scrubber.numberOfItems == 0 && scrubber.selectedIndex == -1,
          "a scrubber starts with a flow layout and no items")
    check(scrubber.mode == .fixed && scrubber.itemAlignment == .none && !scrubber.isContinuous && !scrubber.floatsSelectionViews,
          "a scrubber's interaction defaults")
    check(scrubber.selectionBackgroundStyle == nil && scrubber.selectionOverlayStyle == nil && !scrubber.showsArrowButtons,
          "a scrubber has no selection styles or arrows")
    check(scrubber.backgroundColor == NSColor.controlBackgroundColor, "a scrubber's background colour")

    let source = CountingScrubberSource()
    scrubber.dataSource = source
    scrubber.delegate = source
    check(source.countAsked == 0 && scrubber.numberOfItems == 0, "setting a data source asks nothing")
    scrubber.reloadData()
    check(source.countAsked > 0 && scrubber.numberOfItems == 10, "a reload asks for the count")
    scrubber.selectedIndex = 3
    check(scrubber.selectedIndex == 3 && source.selections.isEmpty, "selecting in code does not tell the delegate")
    scrubber.selectedIndex = 99
    check(scrubber.selectedIndex == 99, "an index past the end is kept")

    let flow = NSScrubberFlowLayout()
    check(flow.itemSpacing == 0 && flow.itemSize == NSSize(width: 50, height: 30), "a flow layout's defaults")
    flow.itemSpacing = 5
    flow.itemSize = NSSize(width: 40, height: 20)
    check(flow.itemSpacing == 5 && flow.itemSize == NSSize(width: 40, height: 20), "a flow layout keeps its sizes")

    let identifier = NSUserInterfaceItemIdentifier("cell")
    scrubber.register(NSScrubberItemView.self, forItemIdentifier: identifier)
    let itemView = scrubber.makeItem(withIdentifier: identifier, owner: nil)
    check(itemView != nil, "a registered class makes item views")
    check(scrubber.makeItem(withIdentifier: NSUserInterfaceItemIdentifier("unknown"), owner: nil) == nil,
          "an unknown identifier makes nothing")
    let arranged = NSScrubberItemView()
    check(!arranged.isSelected && !arranged.isHighlighted, "an item view starts unselected")
    arranged.isSelected = true
    arranged.isHighlighted = true
    check(arranged.isSelected && arranged.isHighlighted, "an item view keeps its state")
}

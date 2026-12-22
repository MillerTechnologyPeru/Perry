import AppKit
import Foundation
import QuartzCore

// View controllers' editing, transition, split, tab and title bar members;
// the glass view, popover, scroller and scroll view additions; gesture
// recognizers' subclass hooks; and a window's animations, identifier and
// validation. The values were read back from the system's own AppKit with the
// same objects and calls (macOS 27.0.1), off screen.

/// An item for validation that names only its action.
private final class ActionItem: NSObject, NSValidatedUserInterfaceItem {
    let action: Selector?
    let tag = 0
    init(_ name: String?) { action = name.map(NSSelectorFromString) }
}

private func controller() -> NSViewController {
    let controller = NSViewController()
    controller.view = NSView(frame: NSRect(x: 0, y: 0, width: 100, height: 100))
    return controller
}

private func checkViewControllers() {
    let parent = controller()
    check(parent.preferredScreenOrigin == .zero && parent.identifier == nil, "no screen origin and no identifier until set")
    parent.identifier = NSUserInterfaceItemIdentifier("main")
    check(parent.identifier?.rawValue == "main", "the identifier is kept")
    check((try? parent.commitEditingWithoutPresentingError()) != nil, "committing with nothing pending succeeds")
    let first = controller(), second = controller()
    parent.addChild(first)
    parent.addChild(second)
    parent.view.addSubview(first.view)
    var finished = false
    parent.transition(from: first, to: second, options: []) { finished = true }
    check(second.view.superview === parent.view && first.view.superview == nil && finished, "a transition swaps the children's views")

    let split = NSSplitViewController()
    let content = controller(), sidebar = controller()
    split.addSplitViewItem(NSSplitViewItem(viewController: content))
    split.addSplitViewItem(NSSplitViewItem(sidebarWithViewController: sidebar))
    _ = split.view
    check(!split.splitView(split.splitView, shouldCollapseSubview: content.view, forDoubleClickOnDividerAt: 0), "a double click collapses nothing")
    let proposed = NSRect(x: 1, y: 2, width: 3, height: 4)
    check(split.splitView(split.splitView, effectiveRect: proposed, forDrawnRect: NSRect(x: 5, y: 6, width: 7, height: 8), ofDividerAt: 0) == proposed, "the divider takes clicks where proposed")
    check(split.splitView(split.splitView, additionalEffectiveRectOfDividerAt: 0) == .zero, "and nowhere else")
    check(split.validateUserInterfaceItem(ActionItem("toggleSidebar:")), "a split with a sidebar can toggle it")
    check(!split.validateUserInterfaceItem(ActionItem("toggleInspector:")), "one without an inspector cannot toggle that")
    check(split.validateUserInterfaceItem(ActionItem("copy:")) && split.validateUserInterfaceItem(ActionItem(nil)), "other actions are valid")

    let tabs = NSTabViewController()
    tabs.tabStyle = .toolbar
    tabs.addTabViewItem(NSTabViewItem(viewController: controller()))
    let toolbar = NSToolbar(identifier: "other")
    check(tabs.toolbarDefaultItemIdentifiers(toolbar).isEmpty && tabs.toolbarAllowedItemIdentifiers(toolbar).isEmpty, "a toolbar that is not the controller's gets no tabs")
    check(tabs.toolbarSelectableItemIdentifiers(toolbar).isEmpty, "and none to select")
    check(tabs.toolbar(toolbar, itemForItemIdentifier: NSToolbarItem.Identifier("zz"), willBeInsertedIntoToolbar: true) == nil, "nor items")

    let accessory = NSTitlebarAccessoryViewController()
    if #available(macOS 26.1, *) {
        check(accessory.preferredScrollEdgeEffectStyle === NSScrollEdgeEffectStyle.automatic, "an accessory prefers the automatic edge effect")
    }
    check(NSTitlebarAccessoryViewController.defaultAnimation(forKey: "hidden") is CABasicAnimation, "an accessory animates being hidden")
    check(NSTitlebarAccessoryViewController.defaultAnimation(forKey: "frame") == nil, "and nothing else")
}

private func checkWindows() {
    check(NSWindow.defaultAnimation(forKey: "frame") is CABasicAnimation && NSWindow.defaultAnimation(forKey: "alphaValue") is CABasicAnimation, "a window animates its frame and alpha")
    check(NSWindow.defaultAnimation(forKey: "frameOrigin") == nil, "and nothing else")
    check((NSWindow.defaultAnimation(forKey: "frame") as? CAAnimation)?.fillMode == .removed, "its animations are removed when they end")
    let full = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 100, height: 100), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: true)
    let titled = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 100, height: 100), styleMask: [.titled], backing: .buffered, defer: true)
    check(full.identifier == nil, "a window has no identifier until set")
    full.identifier = NSUserInterfaceItemIdentifier("w")
    check(full.identifier?.rawValue == "w", "the identifier is kept")
    check(full.validateUserInterfaceItem(ActionItem("performClose:")) && !titled.validateUserInterfaceItem(ActionItem("performClose:")), "closing needs a close button")
    check(full.validateUserInterfaceItem(ActionItem("performZoom:")) && !titled.validateUserInterfaceItem(ActionItem("performZoom:")), "zooming needs resizing")
    check(!full.validateUserInterfaceItem(ActionItem("toggleToolbarShown:")), "a window without a toolbar cannot show one")
    titled.toolbar = NSToolbar(identifier: "t")
    check(titled.validateUserInterfaceItem(ActionItem("toggleToolbarShown:")), "one with a toolbar can")
    check(!titled.validateUserInterfaceItem(ActionItem("runToolbarCustomizationPalette:")), "a toolbar the user may not change has no palette")
    check(full.validateUserInterfaceItem(ActionItem("toggleTabBar:")) && !full.validateUserInterfaceItem(ActionItem("selectNextTab:")), "a lone window shows its tab bar but has no next tab")
    check(full.validateUserInterfaceItem(ActionItem("zz:")), "other actions are valid")
    let fullScreen = NSMenuItem(title: "x", action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "")
    _ = full.validateMenuItem(fullScreen)
    check(fullScreen.title == "Enter Full Screen", "the full-screen item is titled for entering")
    check(NSWindow().tabbingIdentifier == "NSWindow-(null)-(null)-VT-", "a window's tabbing identifier comes from its class")
}

private func checkViewsAndPopover() {
    if #available(macOS 26.0, *) {
        let glass = NSGlassEffectView()
        check(glass.cornerRadius == 8, "glass has 8-point corners")
        glass.cornerRadius = 3
        check(glass.cornerRadius == 3, "the corner radius is kept")
    }
    check(!NSPopover().hasFullSizeContent, "a popover's content stays inside its frame")
    let scroller = NSScroller()
    check(scroller.controlSize == .regular, "a scroller is regular size")
    scroller.controlSize = .small
    check(scroller.controlSize == .small, "the size is kept")

    let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 200, height: 200))
    check(!scrollView.isFindBarVisible && scrollView.findBarView == nil, "no find bar until given")
    let bar = NSView(frame: NSRect(x: 0, y: 0, width: 50, height: 20))
    scrollView.findBarView = bar
    scrollView.isFindBarVisible = true
    scrollView.tile()
    check(bar.superview === scrollView && bar.frame == NSRect(x: 0, y: 0, width: 200, height: 20), "a visible find bar runs along the top")
    check(scrollView.contentView.frame.height == 200, "the content keeps its frame under it")
}

func runViewControllerAdditionTests() {
    _ = NSApplication.shared
    checkViewControllers()
    checkWindows()
    checkViewsAndPopover()
}

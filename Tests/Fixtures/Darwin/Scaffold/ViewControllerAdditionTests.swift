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
    if #available(macOS 27.0, *) {
        check(!NSGlassEffectView().effectIsInteractive, "glass does not react until asked")
    }
    check(!NSPopover().hasFullSizeContent, "a popover's content stays inside its frame")
    let scroller = NSScroller()
    check(scroller.controlSize == .regular, "a scroller is regular size")
    scroller.controlSize = .small
    check(scroller.controlSize == .small, "the size is kept")

    let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 200, height: 200))
    if #available(macOS 27.0, *) {
        let gesture = scrollView.scrollGestureForRelationships
        check(gesture is NSPanGestureRecognizer && gesture.view === scrollView, "the scroll gesture is a pan on the scroll view")
        check(scrollView.scrollGestureForRelationships === gesture, "and stays the same one")
        let refresh = NSRefreshController()
        check(!refresh.isRefreshing && refresh.tintColor == nil && refresh.attributedTitle == nil, "a refresh controller starts idle")
        scrollView.refreshController = refresh
        check(scrollView.refreshController === refresh, "the scroll view keeps its refresh controller")
        refresh.beginRefreshing()
        check(!refresh.isRefreshing, "outside a window no refresh starts")
        scrollView.refreshController = nil
    }
    check(!scrollView.isFindBarVisible && scrollView.findBarView == nil, "no find bar until given")
    let bar = NSView(frame: NSRect(x: 0, y: 0, width: 50, height: 20))
    scrollView.findBarView = bar
    scrollView.isFindBarVisible = true
    scrollView.tile()
    check(bar.superview === scrollView && bar.frame == NSRect(x: 0, y: 0, width: 200, height: 20), "a visible find bar runs along the top")
    check(scrollView.contentView.frame.height == 200, "the content keeps its frame under it")
}

@available(macOS 27.0, *)
private func checkGestures() {
    let plain = NSGestureRecognizer()
    check(plain.pressureConfiguration.pressureBehavior == .primaryDefault && !plain.isCancellableByScrollGesture, "a recognizer has the default pressure behavior and no scroll cancelling")
    check(plain.name == nil && plain.modifierFlags.isEmpty, "no name and no flags")
    let pan = NSPanGestureRecognizer()
    check(pan.minimumNumberOfTouches == 1 && pan.maximumNumberOfTouches == Int.max, "a pan takes one finger or more")
    pan.minimumNumberOfTouches = 2
    check(pan.numberOfTouchesRequired == 2, "the touches required are the minimum")
    check(NSPressGestureRecognizer().numberOfTouchesRequired == 1, "a press takes one finger")
    let rotation = NSRotationGestureRecognizer()
    rotation.rotation = .pi / 2
    check(abs(rotation.rotationInDegrees - 90) < 1e-9, "the rotation reads in degrees")
    rotation.rotationInDegrees = 45
    check(abs(rotation.rotation - .pi / 4) < 1e-9, "and is set in degrees")
    let click = NSClickGestureRecognizer(), double = NSClickGestureRecognizer()
    double.numberOfClicksRequired = 2
    check(plain.canPrevent(pan) && pan.canBePrevented(by: plain) && !plain.shouldRequireFailure(of: pan) && !plain.shouldBeRequiredToFail(by: pan), "recognizers prevent each other and wait for none")
    check(!click.canPrevent(double) && double.canPrevent(click), "a single click cannot prevent a double click")
    let down = NSEvent.mouseEvent(with: .leftMouseDown, location: .zero, modifierFlags: [.shift], timestamp: 0, windowNumber: 0, context: nil,
                                  eventNumber: 0, clickCount: 1, pressure: 1)!
    pan.mouseDown(with: down)
    check(pan.state == .possible && pan.modifierFlags == [.shift], "a pan notes the keys of the press")
    plain.mouseDown(with: down)
    check(plain.modifierFlags.isEmpty, "the base class does not")
    plain.name = "named"
    let archived = try? NSKeyedArchiver.archivedData(withRootObject: plain, requiringSecureCoding: false)
    let read = archived.flatMap { try? NSKeyedUnarchiver.unarchiveTopLevelObjectWithData($0) } as? NSGestureRecognizer
    check(read != nil && read?.name == nil, "the name is not archived")
}

func runViewControllerAdditionTests() {
    _ = NSApplication.shared
    checkViewControllers()
    checkWindows()
    checkViewsAndPopover()
    if #available(macOS 27.0, *) { checkGestures() }
}

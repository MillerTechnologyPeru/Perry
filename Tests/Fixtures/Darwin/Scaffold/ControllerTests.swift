import AppKit
import Foundation

// A controller that counts its view's loading.
final class CountingController: NSViewController {
    var loads = 0
    var didLoad = 0
    override func loadView() {
        loads += 1
        view = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: 200))
    }
    override func viewDidLoad() { didLoad += 1 }
}

// An animator that records what it was asked to do.
final class RecordingAnimator: NSObject, NSViewControllerPresentationAnimator {
    var log: [String] = []
    func animatePresentation(of viewController: NSViewController, from fromViewController: NSViewController) { log.append("present") }
    func animateDismissal(of viewController: NSViewController, from fromViewController: NSViewController) { log.append("dismiss") }
}

final class PopoverLog: NSObject, NSPopoverDelegate {
    var log: [String] = []
    var allowClose = true
    func popoverShouldClose(_ popover: NSPopover) -> Bool { log.append("should"); return allowClose }
    func popoverWillShow(_ notification: Notification) { log.append("willShow") }
    func popoverDidShow(_ notification: Notification) { log.append("didShow") }
    func popoverWillClose(_ notification: Notification) {
        log.append("willClose \(notification.userInfo?["NSPopoverCloseReasonKey"] as? String ?? "-")")
    }
    func popoverDidClose(_ notification: Notification) { log.append("didClose") }
}

final class PageSource: NSObject, NSPageControllerDelegate {
    var made: [String] = []
    var shown: [String] = []
    func pageController(_ pageController: NSPageController, identifierFor object: Any) -> NSPageController.ObjectIdentifier { "page" }
    func pageController(_ pageController: NSPageController, viewControllerForIdentifier identifier: NSPageController.ObjectIdentifier) -> NSViewController {
        made.append(identifier)
        return NSViewController(nibName: nil, bundle: nil)
    }
    func pageController(_ pageController: NSPageController, prepare viewController: NSViewController, with object: Any?) {
        viewController.representedObject = object
    }
    func pageController(_ pageController: NSPageController, didTransitionTo object: Any) { shown.append(object as? String ?? "?") }
}

func runControllerTests() {
    // Defaults, as the system's view controllers report them.
    let plain = NSViewController(nibName: nil, bundle: nil)
    check(plain.title == nil && plain.nibName == nil && plain.nibBundle == nil && !plain.isViewLoaded, "a new controller has no title, nib or view")
    check(plain.preferredContentSize == .zero && plain.preferredMinimumSize == NSSize(width: 20, height: 20), "the preferred sizes start at zero and 20 by 20")
    check(plain.preferredMaximumSize.width == .greatestFiniteMagnitude && plain.presentedViewControllers?.isEmpty == true, "no maximum, nothing presented")
    check(plain.nextResponder == nil && plain.viewIfLoaded == nil, "a new controller is in no responder chain")
    check(plain.view.frame.size == NSSize(width: 480, height: 270) && plain.isViewLoaded, "a controller with no nib makes an empty view")
    check(plain.view.nextResponder === plain, "the view's next responder is its controller")
    check(NSViewController(nibName: "Named", bundle: Bundle.main).nibName == "Named", "the nib name is kept")

    // The view loads once, through loadView, followed by viewDidLoad.
    let counting = CountingController(nibName: nil, bundle: nil)
    _ = counting.view
    counting.loadViewIfNeeded()
    check(counting.loads == 1 && counting.didLoad == 1 && counting.view.frame.width == 300, "the view loads once and viewDidLoad follows")

    // Children.
    let parent = NSViewController(nibName: nil, bundle: nil), other = NSViewController(nibName: nil, bundle: nil)
    let first = NSViewController(nibName: nil, bundle: nil), second = NSViewController(nibName: nil, bundle: nil)
    parent.addChild(first)
    parent.addChild(second)
    let third = NSViewController(nibName: nil, bundle: nil)
    parent.insertChild(third, at: 1)
    check(parent.children == [first, third, second] && third.parent === parent, "children are inserted at their index")
    other.addChild(third)
    check(parent.children == [first, second] && third.parent === other, "adding a child takes it from its parent")
    second.removeFromParent()
    check(parent.children == [first] && second.parent == nil, "a child leaves its parent")
    parent.children = [second]
    check(first.parent == nil && second.parent === parent, "setting the children replaces them")

    // Presenting through an animator.
    let animator = RecordingAnimator()
    let shown = NSViewController(nibName: nil, bundle: nil)
    parent.present(shown, animator: animator)
    check(parent.presentedViewControllers?.count == 1 && shown.presentingViewController === parent && animator.log == ["present"], "an animator presents")
    shown.dismiss(nil as Any?)
    check(parent.presentedViewControllers?.isEmpty == true && shown.presentingViewController == nil && animator.log == ["present", "dismiss"], "a presented controller dismisses itself through the animator")

    // As a sheet on a window.
    let host = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 400, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
    let hostController = NSViewController(nibName: nil, bundle: nil)
    host.contentViewController = hostController
    let sheet = NSViewController(nibName: nil, bundle: nil)
    hostController.presentAsSheet(sheet)
    check(host.attachedSheet === sheet.view.window && host.attachedSheet != nil, "a sheet goes on the presenter's window")
    hostController.dismiss(sheet)
    check(host.attachedSheet == nil, "dismissing ends the sheet")

    // A window's content view controller.
    let content = CountingController(nibName: nil, bundle: nil)
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 100, height: 100), styleMask: [.titled], backing: .buffered, defer: false)
    window.contentViewController = content
    check(window.contentView === content.view && content.nextResponder === window && content.view.nextResponder === content, "the controller sits between its view and the window")
    check(window.contentRect(forFrameRect: window.frame).size == NSSize(width: 300, height: 200), "the window takes the view's size")
    content.title = "Renamed"
    check(window.title == "Renamed", "the content controller's title becomes the window's")
    let made = NSWindow(contentViewController: NSViewController(nibName: nil, bundle: nil))
    check(made.styleMask.rawValue == 15 && made.title == "Untitled", "a window made for a controller is titled, closable, minimizable and resizable, and untitled")

    // Window controllers.
    let empty = NSWindowController(window: nil)
    check(empty.shouldCascadeWindows && empty.windowFrameAutosaveName == "" && empty.isWindowLoaded, "a controller with no window counts as loaded")
    check(empty.windowNibName == nil && empty.owner === empty && empty.document == nil, "it owns itself and has no nib or document")
    let named = NSWindowController(windowNibName: "Missing")
    check(named.windowNibName == "Missing" && named.windowNibPath == nil && named.owner === named && !named.isWindowLoaded, "a nib name waits to be loaded")
    let pathNamed = NSWindowController(windowNibPath: "/tmp/Panel.nib", owner: parent)
    check(pathNamed.windowNibName == "Panel" && pathNamed.windowNibPath == "/tmp/Panel.nib" && pathNamed.owner === parent, "a nib path names the nib")
    let controlled = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 100), styleMask: [.titled], backing: .buffered, defer: false)
    let windowController = NSWindowController(window: nil)
    windowController.windowFrameAutosaveName = "ControllerTestsFrame"
    windowController.window = controlled
    check(controlled.windowController === windowController && controlled.nextResponder === windowController, "the window's controller follows it")
    check(controlled.frameAutosaveName == "ControllerTestsFrame", "the autosave name is given to the window")
    check(windowController.nextResponder == nil, "the window controller's own next responder is nil")
    windowController.contentViewController = content
    check(controlled.contentViewController === content && windowController.contentViewController === content, "the window controller sets the content view controller")
    windowController.showWindow(nil)
    check(controlled.isVisible, "showWindow shows the window")
    windowController.close()
    check(!controlled.isVisible, "close closes it")

    // Split view items take their behavior's values.
    let sidebar = NSSplitViewItem(sidebarWithViewController: NSViewController(nibName: nil, bundle: nil))
    check(sidebar.behavior == .sidebar && sidebar.canCollapse && sidebar.minimumThickness == 144 && sidebar.holdingPriority.rawValue == 260, "a sidebar collapses and is at least 144 thick")
    check(sidebar.preferredThicknessFraction == 0.15 && sidebar.isSpringLoaded && sidebar.canCollapseFromWindowResize && sidebar.automaticMaximumThickness == 250, "a sidebar prefers 15% and springs open")
    let list = NSSplitViewItem(contentListWithViewController: NSViewController(nibName: nil, bundle: nil))
    check(list.behavior == .contentList && !list.canCollapse && list.minimumThickness == 200 && list.holdingPriority.rawValue == 255, "a content list is at least 200 thick")
    let inspector = NSSplitViewItem(inspectorWithViewController: NSViewController(nibName: nil, bundle: nil))
    check(inspector.minimumThickness == 270 && inspector.maximumThickness == 270 && inspector.holdingPriority.rawValue == 261, "an inspector is 270 thick")
    let pane = NSSplitViewItem(viewController: NSViewController(nibName: nil, bundle: nil))
    check(pane.behavior == .default && !pane.canCollapse && pane.minimumThickness == -1 && pane.holdingPriority.rawValue == 250 && pane.allowsFullHeightLayout, "a plain pane has no limits")

    let split = NSSplitViewController(nibName: nil, bundle: nil)
    split.addSplitViewItem(sidebar)
    split.addSplitViewItem(pane)
    split.insertSplitViewItem(inspector, at: 2)
    check(split.splitViewItems == [sidebar, pane, inspector] && split.children == [sidebar.viewController, pane.viewController, inspector.viewController], "panes and their controllers are kept in order")
    check(split.splitViewItem(for: pane.viewController) === pane, "a pane is found by its controller")
    _ = split.view
    check(split.view.subviews.count == 3, "the panes' views are the split view's subviews")
    split.toggleSidebar(nil)
    check(sidebar.isCollapsed && sidebar.viewController.view.isHidden, "toggling the sidebar collapses it")
    split.toggleSidebar(nil)
    split.toggleInspector(nil)
    check(!sidebar.isCollapsed && inspector.isCollapsed, "toggling again expands it; the inspector toggles alone")
    split.removeSplitViewItem(pane)
    check(split.splitViewItems.count == 2 && pane.viewController.parent == nil, "removing a pane removes its controller")

    // Tab view controllers.
    let tabs = NSTabViewController(nibName: nil, bundle: nil)
    check(tabs.tabStyle == .segmentedControlOnTop && tabs.transitionOptions.rawValue == 0x1000 && tabs.canPropagateSelectedChildViewControllerTitle, "tab defaults")
    check(tabs.selectedTabViewItemIndex == -1 && tabs.tabViewItems.isEmpty, "no tab is selected at first")
    let pageOne = NSViewController(nibName: nil, bundle: nil), pageTwo = NSViewController(nibName: nil, bundle: nil)
    pageOne.title = "One"
    pageTwo.title = "Two"
    let itemOne = NSTabViewItem(), itemTwo = NSTabViewItem()
    itemOne.viewController = pageOne
    itemTwo.viewController = pageTwo
    tabs.addTabViewItem(itemOne)
    tabs.addTabViewItem(itemTwo)
    check(tabs.selectedTabViewItemIndex == 0 && tabs.children == [pageOne, pageTwo] && tabs.title == "One", "the first tab is selected and gives its title")
    tabs.selectedTabViewItemIndex = 1
    check(tabs.view.subviews == [pageTwo.view] && tabs.title == "Two", "the selected page alone fills the view")
    check(tabs.tabViewItem(for: pageOne) === itemOne, "an item is found by its controller")
    tabs.removeTabViewItem(itemTwo)
    check(tabs.selectedTabViewItemIndex == 0 && tabs.children == [pageOne] && tabs.view.subviews == [pageOne.view], "removing the selected tab selects the one before")

    // Page controllers.
    let pages = NSPageController(nibName: nil, bundle: nil)
    check(pages.transitionStyle == .stackHistory && pages.selectedIndex == 0 && pages.arrangedObjects.isEmpty, "page controller defaults")
    let source = PageSource()
    pages.delegate = source
    pages.arrangedObjects = ["a", "b", "c"]
    check(pages.selectedViewController?.representedObject as? String == "a" && source.made == ["page"], "the delegate gives and prepares the shown controller")
    pages.navigateForward(nil)
    pages.navigateForward(nil)
    pages.navigateForward(nil)
    check(pages.selectedIndex == 2 && source.shown == ["b", "c"] && source.made == ["page"], "navigating forward stops at the end; controllers are reused by identifier")
    pages.navigateBack(nil)
    pages.navigateForward(to: "d")
    check((pages.arrangedObjects as? [String]) == ["a", "b", "d"] && pages.selectedIndex == 2, "navigating to an object drops the ones after the selection")

    // Title bar accessories.
    let accessory = NSTitlebarAccessoryViewController(nibName: nil, bundle: nil)
    check(accessory.layoutAttribute == .bottom && accessory.fullScreenMinHeight == 0 && !accessory.isHidden && accessory.automaticallyAdjustsSize, "accessory defaults")
    window.addTitlebarAccessoryViewController(accessory)
    window.addTitlebarAccessoryViewController(accessory)
    check(window.titlebarAccessoryViewControllers == [accessory], "an accessory is added once")
    window.removeTitlebarAccessoryViewController(at: 0)
    check(window.titlebarAccessoryViewControllers.isEmpty, "and removed by index")

    runPopoverTests()
    runApplicationIconTests()
}

func runPopoverTests() {
    let popover = NSPopover()
    check(popover.behavior == .applicationDefined && popover.animates && popover.contentSize == .zero, "popover defaults")
    check(!popover.isShown && !popover.isDetached && popover.positioningRect == .zero, "a new popover is closed")

}

func runApplicationIconTests() {
    let app = NSApplication.shared
    check(app.applicationIconImage.size == NSSize(width: 128, height: 128) && app.applicationIconImage.name() == nil, "the default icon is 128 by 128 with no name")
    let icon = NSImage(size: NSSize(width: 16, height: 16))
    app.applicationIconImage = icon
    check(app.applicationIconImage !== icon && app.applicationIconImage.size == icon.size, "QUIRK: a set icon is kept as a copy")
    app.applicationIconImage = nil
    check(app.applicationIconImage.size.width == 128, "setting nil goes back to the default")
    app.preventWindowOrdering()
}

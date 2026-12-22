import AppKitPrivate
import CPerryGeometry
import PerryObjCInterop

/// NSTabViewController: its items' view controllers as the pages of a tab
/// view, which is its view, one at a time. The tab view is the
/// controller's delegate, so choosing a tab selects that child; the
/// window takes the selected page's size and, unless told otherwise, its
/// title. Every style but "unspecified" shows the tabs across the top.
///
/// NSTabViewControllerTabStyle: segmented control on top 0, on bottom 1,
/// toolbar 2, unspecified -1.
@ObjCClass("NSTabViewController")
open class NSTabViewController: NSViewController {
    var tabViewObject: NSTabView?
    var tabStyle = 0
    var transitionOptions: UInt = 0
    var propagatesTitle = true
    /// While items are added, a selection doesn't resize the window.
    private var settingUp = false

    public required init() { super.init() }

    @ObjCMethod("initWithNibName:bundle:")
    public required init(nibName: String?, bundle: NSObject?) { super.init(nibName: nibName, bundle: bundle) }

    @ObjCMethod("initWithCoder:")
    public required init(coder: NSObject?) { super.init(coder: coder) }

    /// The tab view, made the first time it is asked for.
    var tabView: NSTabView {
        if let tabViewObject { return tabViewObject }
        let view = NSTabView(frame: .zero)
        install(view)
        return view
    }

    private func install(_ view: NSTabView) {
        tabViewObject = view
        view.setTabViewType(tabStyle == -1 ? 6 : 0)
        if view.tabDelegate() == nil { view.setDelegate(self) }
    }

    @ObjCMethod("tabView") func controllerTabView() -> NSTabView { tabView }
    @ObjCMethod("setTabView:")
    func setTabView(_ view: NSTabView?) {
        guard let view, view !== tabViewObject else { return }
        let items = tabViewObject?.items ?? []
        install(view)
        for item in items where !view.items.contains(where: { $0 === item }) { view.addTabViewItem(item) }
        if viewObject != nil { setView(view) }
    }

    @ObjCMethod("loadView")
    override func loadView() {
        if nibName != nil { super.loadView() }
        if viewObject == nil {
            tabView.setFrameSize(fittedSize())
            setView(tabView)
        }
    }

    // MARK: Items

    @ObjCMethod("tabViewItems") func tabViewItems() -> NSObject { NSMutableArray.of(tabView.items) }
    @ObjCMethod("setTabViewItems:")
    func setTabViewItems(_ value: NSObject?) {
        for item in tabView.items { removeTabViewItem(item) }
        for case let item? in (value?.as(NSArray.self)?.elements ?? []).map({ $0.as(NSTabViewItem.self) }) { addTabViewItem(item) }
    }
    @ObjCMethod("addTabViewItem:") func addTabViewItem(_ item: NSTabViewItem?) { insertTabViewItem(item, at: tabView.items.count) }
    @ObjCMethod("insertTabViewItem:atIndex:")
    func insertTabViewItem(_ item: NSTabViewItem?, at index: Int) {
        guard let item, !tabView.items.contains(where: { $0 === item }) else { return }
        let index = max(0, min(index, tabView.items.count))
        if let child = item.viewControllerObject { insertChild(child, at: index) }
        settingUp = true
        tabView.insertTabViewItem(item, at: index)
        settingUp = false
    }
    @ObjCMethod("removeTabViewItem:")
    func removeTabViewItem(_ item: NSTabViewItem?) {
        guard let item else { return }
        tabView.removeTabViewItem(item)
        item.viewControllerObject?.removeFromParent()
    }
    @ObjCMethod("tabViewItemForViewController:")
    func tabViewItem(for controller: NSViewController?) -> NSTabViewItem? {
        tabView.items.first { $0.viewControllerObject === controller }
    }

    @ObjCMethod("selectedTabViewItemIndex")
    func selectedTabViewItemIndex() -> Int {
        guard let selected = tabView.selected else { return -1 }
        return tabView.index(of: selected)
    }
    @ObjCMethod("setSelectedTabViewItemIndex:") func setSelectedTabViewItemIndex(_ index: Int) { tabView.selectTabViewItem(at: index) }

    @ObjCMethod("tabStyle") func controllerTabStyle() -> Int { tabStyle }
    @ObjCMethod("setTabStyle:")
    func setTabStyle(_ value: Int) {
        tabStyle = value
        tabView.setTabViewType(value == -1 ? 6 : 0)
        if viewObject != nil { resizeToSelected() }
    }
    @ObjCMethod("transitionOptions") func controllerTransitionOptions() -> UInt { transitionOptions }
    @ObjCMethod("setTransitionOptions:") func setTransitionOptions(_ value: UInt) { transitionOptions = value }
    @ObjCMethod("canPropagateSelectedChildViewControllerTitle") func canPropagateTitle() -> Bool { propagatesTitle }
    @ObjCMethod("setCanPropagateSelectedChildViewControllerTitle:") func setCanPropagateTitle(_ value: Bool) { propagatesTitle = value }

    // MARK: The tab view's delegate

    @ObjCMethod("tabView:shouldSelectTabViewItem:")
    func tabView(_ view: NSTabView?, shouldSelect item: NSTabViewItem?) -> Bool { true }
    @ObjCMethod("tabView:willSelectTabViewItem:") func tabView(_ view: NSTabView?, willSelect item: NSTabViewItem?) {}
    @ObjCMethod("tabView:didSelectTabViewItem:")
    func tabView(_ view: NSTabView?, didSelect item: NSTabViewItem?) {
        if !settingUp { resizeToSelected() }
    }
    @ObjCMethod("tabViewDidChangeNumberOfTabViewItems:") func tabViewDidChangeNumberOfTabViewItems(_ view: NSTabView?) {}

    // MARK: Size

    /// The selected page's size, with the tabs around it.
    private func fittedSize() -> CGSize {
        guard let item = tabView.selected, let page = item.contentView else { return CGSize(width: 480, height: 270) }
        let preferred = item.viewControllerObject?.preferredContentSize ?? .zero
        var size = preferred != .zero ? preferred : Send.size(page.objcObject, "fittingSize")
        if size.width <= 0 || size.height <= 0 { size = page.frame.size }
        // The page with the border and tabs around it.
        let insets = tabView.layout.insets
        size.width += CGFloat(insets.left + insets.right)
        size.height += CGFloat(insets.top + insets.bottom)
        if tabView.hasTabs {
            // At least as long as the tabs, with a margin each end.
            let tabs = tabView.items.reduce(0) { $0 + Text.width($1.label, font: tabView.font) + 24 }
            if tabView.tabViewType == 1 || tabView.tabViewType == 3 {
                size.height = max(size.height, tabs + 32)
            } else {
                size.width = max(size.width, tabs + 32)
            }
        }
        return CGSize(width: max(size.width, 200), height: max(size.height, 100))
    }

    /// The window takes the selected page's size, keeping its top left,
    /// and its title.
    private func resizeToSelected() {
        guard viewObject != nil else { return }
        let size = fittedSize()
        if let window = tabView.window, window.contentViewControllerObject === self {
            let frame = window.frame
            window.place(CGRect(x: frame.minX, y: frame.maxY - size.height, width: size.width, height: size.height))
            if propagatesTitle, let title = tabView.selected?.viewControllerObject?.title ?? tabView.selected?.label {
                window.setTitle(title)
            }
        } else {
            tabView.setFrameSize(size)
        }
    }
}

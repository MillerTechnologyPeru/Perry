import CPerryGeometry
import PerryObjCInterop

// A compact split view collapses its columns onto the primary navigation
// stack. A regular-width split view on iOS or Mac Catalyst keeps each
// visible column in its own controller beside the secondary column.

final class SplitViewState: ObjectState {
    var viewControllers: [UIViewController] = []
    var delegate: UnsafeMutableRawPointer?
    var preferredDisplayMode = 0
    var preferredPrimaryColumnWidthFraction: CGFloat = -3.40282347e38      // UISplitViewControllerAutomaticDimension
    var preferredPrimaryColumnWidth: CGFloat = -3.40282347e38
    var maximumPrimaryColumnWidth: CGFloat = -3.40282347e38
    var minimumPrimaryColumnWidth: CGFloat = -3.40282347e38
    var presentsWithGesture = true
    var displayModeButtonItem: UIBarButtonItem?
    var collapsed = false
    var collapseScheduled = false
    // Use the same size class as UITraitCollection, including iPad layouts.
    var expanded = Screen.bounds.width >= 700
    var hiddenColumns: Set<Int> = []
    /// UISplitViewControllerStyle: unspecified 0, double column 1, triple
    /// column 2.
    var style = 0
    /// Column controllers by UISplitViewControllerColumn: primary 0,
    /// supplementary 1, secondary 2, compact 3.
    var columns: [Int: UIViewController] = [:]
    /// The navigation controller the columns are stacked in, collapsed.
    var stack: UINavigationController?
    var preferredSplitBehavior = 0
    var preferredSupplementaryColumnWidth: CGFloat = -3.40282347e38
    var minimumSupplementaryColumnWidth: CGFloat = -3.40282347e38
    var maximumSupplementaryColumnWidth: CGFloat = -3.40282347e38
    var showsSecondaryOnlyButton = false
    var primaryBackgroundStyle = 0
    var usesExtraWidePrimaryColumn = false
    var wantsFloatingSidebar = false
}

@ObjCClass("UISplitViewController")
open class UISplitViewController: UIViewController {
    static let splitStates = StateTable<SplitViewState>()
    var split: SplitViewState { UISplitViewController.splitStates[objcObject] }

    @ObjCMethod("initWithNibName:bundle:")
    override func initialize(nibName: String?, bundle: NSObject?) -> Self {
        _ = super.initialize(nibName: nibName, bundle: bundle)
        _ = loadedView
        return self
    }

    /// From a storyboard: the primary and secondary controllers.
    @ObjCMethod("initWithCoder:")
    override func initialize(coder: NSObject) -> Self {
        _ = super.initialize(coder: coder)
        _ = loadedView
        let decoded = Coder(coder: coder)
        split.style = decoded.integer("UISplitViewControllerStyle")
        split.preferredDisplayMode = decoded.integer("UISplitViewControllerPreferredDisplayMode")
        if split.preferredDisplayMode == 1 { split.hiddenColumns = [0, 1] }
        split.preferredSplitBehavior = decoded.integer("UISplitViewControllerPreferredSplitBehavior")
        if split.style != 0 {
            // The columns' controllers, primary first, as the storyboard's
            // relationships list them.
            let controllers = decoded.array("UIChildViewControllers").compactMap { $0.as(UIViewController.self) }
            let order = split.style == 2 ? [0, 1, 2] : [0, 2]
            for (column, controller) in zip(order, controllers) { split.columns[column] = controller }
            state.children = []
            adoptColumns()
        } else {
            adopt(decoded.array("UIViewControllers").compactMap { $0.as(UIViewController.self) })
        }
        return self
    }

    @ObjCMethod("initWithStyle:")
    func initialize(style: Int) -> Self {
        _ = initialize(nibName: nil, bundle: nil)
        split.style = style
        return self
    }

    @ObjCMethod("style") func style() -> Int { split.style }

    // MARK: Columns

    /// The columns of the style, in the order they stack.
    private var columnOrder: [Int] { split.style == 2 ? [0, 1, 2] : [0, 2] }

    /// The column controller itself, not the navigation controller UIKit
    /// keeps it in.
    @ObjCMethod("viewControllerForColumn:")
    func viewController(forColumn column: Int) -> UIViewController? { split.columns[column] }

    @ObjCMethod("setViewController:forColumn:")
    func setViewController(_ controller: UIViewController?, forColumn column: Int) {
        if split.expanded {
            replaceExpandedColumn(column, with: controller)
            return
        }
        if column == 3 {
            detachCompactStack()
            split.columns[column] = controller
            adoptColumns()
            return
        }
        if let old = split.columns[column], let stack = split.stack, stack.navigation.viewControllers.contains(where: { $0.objcObject == old.objcObject }) {
            // Shown: what was above it goes, and the new one takes its place.
            let kept = stack.navigation.viewControllers.prefix { $0.objcObject != old.objcObject }
            stack.setViewControllers(NSMutableArray.of(Array(kept) + (controller.map { [$0] } ?? [])), animated: false)
        }
        split.columns[column] = controller
        if split.stack == nil, column == 0 { adoptColumns() }
    }

    /// The stack the columns are shown in: the primary's navigation
    /// controller, or one made for it, as the view's content.
    private func adoptColumns() {
        if split.expanded {
            adoptExpandedColumns()
            return
        }
        guard split.stack == nil, let primary = split.columns[3] ?? split.columns[0] else { return }
        let stack = primary.as(UINavigationController.self) ?? {
            let made = UINavigationController.objCClass.object.allocated().unsafeCast(to: UINavigationController.self)
            return made.initialize(rootViewController: primary).unsafeCast(to: UINavigationController.self)
        }()
        split.stack = stack
        split.viewControllers = [stack]
        stack.sendWillMove(toParent: self)
        state.children.append(stack)
        stack.state.parent = objcObject
        stack.sendDidMove(toParent: self)
        if let view = state.view {
            let stackView = stack.loadedView
            stackView.sendSetFrame(view.state.bounds)
            stackView.setAutoresizingMask(18)
            view.addSubview(stackView)
        }
        // Collapsing, the delegate picks the column on top: the secondary,
        // unless it says otherwise.
        guard split.columns[3] == nil else { return }
        Updates.transition { [self] in
            guard !split.expanded, split.columns[3] == nil else { return }
            var top = 2
            if let delegate = split.delegate.map({ NSObject($0) }),
               delegate.responds(to: "splitViewController:topColumnForCollapsingToProposedTopColumn:") {
                top = delegate.sendSplitViewController(self, topColumnForCollapsingToProposedTopColumn: 2)
            }
            showColumn(top, animated: false)
        }
    }

    // MARK: Regular-width columns

    /// Restore the separate column controllers before changing presentation.
    private func detachCompactStack() {
        guard let stack = split.stack else { return }
        let root = split.columns[3] ?? split.columns[0]
        let otherColumns = columnOrder.filter { $0 != 0 }.compactMap { split.columns[$0] }
        if stack.objcObject != root?.objcObject {
            stack.setViewControllers(NSMutableArray.empty(), animated: false)
        } else if split.columns[3] == nil {
            let retained = stack.navigation.viewControllers.filter { controller in
                !otherColumns.contains { $0.objcObject == controller.objcObject }
            }
            stack.setViewControllers(NSMutableArray.of(retained), animated: false)
        }
        stack.sendWillMove(toParent: nil)
        stack.state.view?.removeFromSuperview()
        stack.removeFromParent()
        split.stack = nil
    }

    private func updatePresentation() {
        guard split.style != 0, let view = state.view else { return }
        let regular = view.state.bounds.width >= 700
        guard regular != split.expanded else { return }
        if regular {
            detachCompactStack()
            split.expanded = true
            adoptExpandedColumns()
        } else {
            for controller in split.viewControllers {
                controller.sendWillMove(toParent: nil)
                controller.state.view?.removeFromSuperview()
                controller.removeFromParent()
            }
            split.expanded = false
            adoptColumns()
        }
    }

    private func replaceExpandedColumn(_ column: Int, with controller: UIViewController?) {
        if let old = split.columns[column], old.objcObject != controller?.objcObject {
            old.sendWillMove(toParent: nil)
            old.state.view?.removeFromSuperview()
            old.removeFromParent()
        }
        split.columns[column] = controller
        adoptExpandedColumns()
    }

    private func adoptExpandedColumns() {
        split.viewControllers = columnOrder.compactMap { split.columns[$0] }
        let newChildren = split.viewControllers.filter { $0.state.parent != objcObject }
        for controller in newChildren { addChild(controller) }
        layoutExpandedColumns()
        for controller in newChildren { controller.sendDidMove(toParent: self) }
    }

    private var visibleColumns: [Int] {
        columnOrder.filter { split.columns[$0] != nil && !split.hiddenColumns.contains($0) }
    }

    private func columnWidth(_ column: Int, available width: CGFloat) -> CGFloat {
        let preferred = column == 0 ? split.preferredPrimaryColumnWidth : split.preferredSupplementaryColumnWidth
        let minimum = column == 0 ? split.minimumPrimaryColumnWidth : split.minimumSupplementaryColumnWidth
        let maximum = column == 0 ? split.maximumPrimaryColumnWidth : split.maximumSupplementaryColumnWidth
        let fraction = column == 0 && split.preferredPrimaryColumnWidthFraction > 0
            ? split.preferredPrimaryColumnWidthFraction : 0.25
        let desired = preferred > 0 ? preferred : width * fraction
        return min(maximum > 0 ? maximum : 360, max(minimum > 0 ? minimum : 180, desired))
    }

    private func layoutExpandedColumns() {
        guard split.expanded, let view = state.view else { return }
        let visible = visibleColumns
        let bounds = view.state.bounds
        var x = bounds.minX
        for (index, column) in visible.enumerated() {
            guard let controller = split.columns[column] else { continue }
            let child = controller.loadedView
            let remaining = max(0, bounds.maxX - x)
            let width = index == visible.count - 1 ? remaining
                : min(columnWidth(column, available: bounds.width), remaining / CGFloat(visible.count - index))
            let frame = CGRect(x: x, y: bounds.minY, width: width, height: bounds.height)
            if child.state.frame != frame { child.sendSetFrame(frame) }
            if child.state.superview != view.objcObject { view.addSubview(child) }
            x += width
        }
        for column in columnOrder where !visible.contains(column) {
            split.columns[column]?.state.view?.removeFromSuperview()
        }
    }

    @ObjCMethod("viewWillLayoutSubviews")
    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        updatePresentation()
        layoutExpandedColumns()
    }

    @ObjCMethod("isShowingColumn:")
    func isShowingColumn(_ column: Int) -> Bool {
        if split.expanded { return visibleColumns.contains(column) }
        if split.columns[3] != nil { return column == 3 }
        guard let stack = split.stack else { return column == 0 && primary != nil }
        guard let controller = split.columns[column] else { return false }
        if controller.objcObject == stack.objcObject {
            return !columnOrder.filter { $0 != column }.contains { other in
                split.columns[other].map { candidate in stack.navigation.viewControllers.contains { $0.objcObject == candidate.objcObject } } ?? false
            }
        }
        return stack.navigation.viewControllers.last?.objcObject == controller.objcObject
    }

    /// Shows a column: collapsed, its controller on top of the stack, with
    /// the columns before it under it.
    @ObjCMethod("showColumn:")
    func showColumn(_ column: Int) { showColumn(column, animated: true) }

    func showColumn(_ column: Int, animated: Bool) {
        if split.expanded {
            split.hiddenColumns.remove(column)
            layoutExpandedColumns()
            return
        }
        guard split.columns[3] == nil, let stack = split.stack else { return }
        let order = columnOrder
        guard let index = order.firstIndex(of: column) else { return }
        let wanted = order[...index].compactMap { split.columns[$0] }.filter { $0.objcObject != stack.objcObject }
        let current = stack.navigation.viewControllers
        if let target = wanted.last, current.contains(where: { $0.objcObject == target.objcObject }) {
            _ = stack.popTo(target, animated: animated)
            return
        }
        // The column controllers below it that aren't there yet, pushed in
        // order; anything the app pushed above an earlier column stays.
        var stackList = current
        for controller in wanted where !stackList.contains(where: { $0.objcObject == controller.objcObject }) {
            stackList.append(controller)
        }
        if stackList.count == current.count + 1, let last = stackList.last {
            stack.push(last, animated: animated)
        } else {
            stack.setViewControllers(NSMutableArray.of(stackList), animated: false)
        }
    }

    /// Hides a column: collapsed, pops back to the column before it.
    @ObjCMethod("hideColumn:")
    func hideColumn(_ column: Int) {
        if split.expanded {
            if column != 2 { split.hiddenColumns.insert(column) }
            layoutExpandedColumns()
            return
        }
        guard let stack = split.stack, let controller = split.columns[column],
              let index = stack.navigation.viewControllers.firstIndex(where: { $0.objcObject == controller.objcObject }), index > 0 else { return }
        _ = stack.popTo(stack.navigation.viewControllers[index - 1], animated: true)
    }

    @ObjCMethod("preferredSplitBehavior") func preferredSplitBehavior() -> Int { split.preferredSplitBehavior }
    @ObjCMethod("setPreferredSplitBehavior:") func setPreferredSplitBehavior(_ value: Int) { split.preferredSplitBehavior = value }
    @ObjCMethod("splitBehavior") func splitBehavior() -> Int { split.preferredSplitBehavior == 0 ? 1 : split.preferredSplitBehavior }
    @ObjCMethod("preferredSupplementaryColumnWidth") func preferredSupplementaryColumnWidth() -> CGFloat { split.preferredSupplementaryColumnWidth }
    @ObjCMethod("setPreferredSupplementaryColumnWidth:")
    func setPreferredSupplementaryColumnWidth(_ value: CGFloat) {
        split.preferredSupplementaryColumnWidth = value
        layoutExpandedColumns()
    }
    @ObjCMethod("minimumSupplementaryColumnWidth") func minimumSupplementaryColumnWidth() -> CGFloat { split.minimumSupplementaryColumnWidth }
    @ObjCMethod("setMinimumSupplementaryColumnWidth:")
    func setMinimumSupplementaryColumnWidth(_ value: CGFloat) {
        split.minimumSupplementaryColumnWidth = value
        layoutExpandedColumns()
    }
    @ObjCMethod("maximumSupplementaryColumnWidth") func maximumSupplementaryColumnWidth() -> CGFloat { split.maximumSupplementaryColumnWidth }
    @ObjCMethod("setMaximumSupplementaryColumnWidth:")
    func setMaximumSupplementaryColumnWidth(_ value: CGFloat) {
        split.maximumSupplementaryColumnWidth = value
        layoutExpandedColumns()
    }
    @ObjCMethod("supplementaryColumnWidth") func supplementaryColumnWidth() -> CGFloat {
        split.expanded ? (split.columns[1]?.state.view?.state.frame.width ?? 0) : primaryColumnWidth()
    }
    @ObjCMethod("showsSecondaryOnlyButton") func showsSecondaryOnlyButton() -> Bool { split.showsSecondaryOnlyButton }
    @ObjCMethod("setShowsSecondaryOnlyButton:") func setShowsSecondaryOnlyButton(_ value: Bool) { split.showsSecondaryOnlyButton = value }
    @ObjCMethod("primaryBackgroundStyle") func primaryBackgroundStyle() -> Int { split.primaryBackgroundStyle }
    @ObjCMethod("setPrimaryBackgroundStyle:") func setPrimaryBackgroundStyle(_ value: Int) { split.primaryBackgroundStyle = value }
    @ObjCMethod("_usesExtraWidePrimaryColumn")
    final func usesExtraWidePrimaryColumn() -> Bool { split.usesExtraWidePrimaryColumn }
    @ObjCMethod("_setUsesExtraWidePrimaryColumn:")
    final func setUsesExtraWidePrimaryColumn(_ value: Bool) { split.usesExtraWidePrimaryColumn = value }
    @ObjCMethod("_wantsFloatingSidebar")
    final func wantsFloatingSidebar() -> Bool { split.wantsFloatingSidebar }
    @ObjCMethod("_setWantsFloatingSidebar:")
    final func setWantsFloatingSidebar(_ value: Bool) { split.wantsFloatingSidebar = value }
    @ObjCMethod("displayModeButtonVisibility") func displayModeButtonVisibility() -> Int { 0 }
    @ObjCMethod("setDisplayModeButtonVisibility:") func setDisplayModeButtonVisibility(_ value: Int) {}

    @ObjCMethod("dealloc")
    override func dealloc() {
        UISplitViewController.splitStates.remove(objcObject)
        super.dealloc()
    }

    @ObjCMethod("loadView")
    override func loadView() {
        let view = UILayoutContainerView.objCClass.object.allocated().initializeView(frame: Screen.bounds).unsafeCast(to: UIView.self)
        view.setAutoresizingMask(18)
        setView(view)
    }

    // MARK: The controllers

    @ObjCMethod("viewControllers") func viewControllers() -> NSObject { NSMutableArray.of(split.viewControllers) }

    @ObjCMethod("setViewControllers:")
    func setViewControllers(_ controllers: NSArray?) {
        for controller in split.viewControllers {
            controller.state.view?.removeFromSuperview()
            controller.removeFromParent()
        }
        adopt(controllers?.elements.compactMap { $0.as(UIViewController.self) } ?? [])
    }

    /// Makes the controllers children, the primary's view the view's
    /// content, and schedules collapsing the secondary.
    private func adopt(_ controllers: [UIViewController]) {
        if split.expanded {
            split.columns = Dictionary(uniqueKeysWithValues: zip(columnOrder, controllers))
            adoptExpandedColumns()
            return
        }
        split.viewControllers = controllers
        split.collapsed = false
        for controller in controllers {
            controller.sendWillMove(toParent: self)
            state.children.append(controller)
            controller.state.parent = objcObject
            controller.sendDidMove(toParent: self)
        }
        if let primary = controllers.first, let view = state.view {
            let primaryView = primary.loadedView
            primaryView.sendSetFrame(view.state.bounds)
            primaryView.setAutoresizingMask(18)
            view.addSubview(primaryView)
        }
        scheduleCollapse()
    }

    private var primary: UIViewController? { split.viewControllers.first }
    private var primaryNavigation: UINavigationController? { primary?.as(UINavigationController.self) }

    private func scheduleCollapse() {
        guard !split.collapseScheduled, split.viewControllers.count > 1 else { return }
        split.collapseScheduled = true
        Updates.transition { [self] in
            split.collapseScheduled = false
            collapse()
        }
    }

    /// Collapses the secondary onto the primary: the delegate's choice, or
    /// the secondary's controllers pushed onto the primary navigation
    /// controller.
    private func collapse() {
        guard !split.collapsed, split.viewControllers.count > 1, let primary else { return }
        split.collapsed = true
        let secondary = split.viewControllers[1]
        if let delegate = split.delegate.map({ NSObject($0) }),
           delegate.responds(to: "splitViewController:collapseSecondaryViewController:ontoPrimaryViewController:"),
           delegate.sendSplitViewController(self, collapseSecondary: secondary, ontoPrimary: primary) {
            return
        }
        push(secondary, animated: false)
    }

    /// Pushes a controller onto the primary navigation controller: a
    /// navigation controller's own stack, taken from it.
    private func push(_ controller: UIViewController, animated: Bool) {
        guard let navigation = primaryNavigation else { return }
        if let nested = controller.as(UINavigationController.self) {
            let controllers = nested.navigation.viewControllers
            nested.navigation.viewControllers = []
            for child in controllers {
                nested.state.children.removeAll { $0.objcObject == child.objcObject }
                child.state.parent = nil
                navigation.push(child, animated: animated && child.objcObject == controllers.last?.objcObject)
            }
        } else {
            navigation.push(controller, animated: animated)
        }
    }

    // MARK: Showing

    @ObjCMethod("showViewController:sender:")
    override func show(_ controller: UIViewController, sender: NSObject?) {
        guard let primary else { return super.show(controller, sender: sender) }
        primary.show(controller, sender: sender)
    }

    /// The delegate's, or pushed onto the primary navigation controller.
    @ObjCMethod("showDetailViewController:sender:")
    override func showDetail(_ controller: UIViewController, sender: NSObject?) {
        if let delegate = split.delegate.map({ NSObject($0) }),
           delegate.responds(to: "splitViewController:showDetailViewController:sender:"),
           delegate.sendSplitViewController(self, showDetail: controller, sender: sender) {
            return
        }
        if split.expanded {
            replaceExpandedColumn(2, with: controller)
            showColumn(2, animated: true)
            return
        }
        guard primaryNavigation != nil else { return super.showDetail(controller, sender: sender) }
        push(controller, animated: true)
    }

    // MARK: Properties

    @ObjCMethod("delegate") func delegate() -> NSObject? { split.delegate.map { NSObject($0) } }
    @ObjCMethod("setDelegate:") func setDelegate(_ delegate: NSObject?) { split.delegate = delegate?.objcObject }

    @ObjCMethod("isCollapsed") func isCollapsed() -> Bool { !split.expanded }
    @ObjCMethod("collapsed") func collapsed() -> Bool { isCollapsed() }

    @ObjCMethod("preferredDisplayMode") func preferredDisplayMode() -> Int { split.preferredDisplayMode }
    @ObjCMethod("setPreferredDisplayMode:")
    func setPreferredDisplayMode(_ mode: Int) {
        guard split.preferredDisplayMode != mode else { return }
        split.preferredDisplayMode = mode
        split.hiddenColumns = mode == 1 ? [0, 1] : []
        layoutExpandedColumns()
    }
    @ObjCMethod("displayMode") func displayMode() -> Int {
        guard split.expanded else { return 1 }
        let visible = visibleColumns.filter { $0 != 2 }
        return visible.isEmpty ? 1 : visible.count == 1 ? 2 : 4
    }

    @ObjCMethod("presentsWithGesture") func presentsWithGesture() -> Bool { split.presentsWithGesture }
    @ObjCMethod("setPresentsWithGesture:") func setPresentsWithGesture(_ presents: Bool) { split.presentsWithGesture = presents }

    @ObjCMethod("preferredPrimaryColumnWidthFraction")
    func preferredPrimaryColumnWidthFraction() -> CGFloat { split.preferredPrimaryColumnWidthFraction }
    @ObjCMethod("setPreferredPrimaryColumnWidthFraction:")
    func setPreferredPrimaryColumnWidthFraction(_ fraction: CGFloat) {
        split.preferredPrimaryColumnWidthFraction = fraction
        layoutExpandedColumns()
    }
    @ObjCMethod("preferredPrimaryColumnWidth")
    final func preferredPrimaryColumnWidth() -> CGFloat { split.preferredPrimaryColumnWidth }
    @ObjCMethod("setPreferredPrimaryColumnWidth:")
    final func setPreferredPrimaryColumnWidth(_ width: CGFloat) {
        split.preferredPrimaryColumnWidth = width
        layoutExpandedColumns()
    }
    @ObjCMethod("maximumPrimaryColumnWidth") func maximumPrimaryColumnWidth() -> CGFloat { split.maximumPrimaryColumnWidth }
    @ObjCMethod("setMaximumPrimaryColumnWidth:")
    func setMaximumPrimaryColumnWidth(_ width: CGFloat) {
        split.maximumPrimaryColumnWidth = width
        layoutExpandedColumns()
    }
    @ObjCMethod("minimumPrimaryColumnWidth") func minimumPrimaryColumnWidth() -> CGFloat { split.minimumPrimaryColumnWidth }
    @ObjCMethod("setMinimumPrimaryColumnWidth:")
    func setMinimumPrimaryColumnWidth(_ width: CGFloat) {
        split.minimumPrimaryColumnWidth = width
        layoutExpandedColumns()
    }
    /// Collapsed, the primary fills the screen.
    @ObjCMethod("primaryColumnWidth") func primaryColumnWidth() -> CGFloat {
        split.expanded ? (split.columns[0]?.state.view?.state.frame.width ?? 0) : (state.view?.state.bounds.width ?? Screen.bounds.width)
    }

    /// The item that shows and hides the primary column, which a collapsed
    /// split view never shows: a plain item with no action.
    @ObjCMethod("displayModeButtonItem")
    func displayModeButtonItem() -> UIBarButtonItem {
        if let item = split.displayModeButtonItem { return item }
        let item = UIBarButtonItem.objCClass.object.allocated().initialized().unsafeCast(to: UIBarButtonItem.self)
        split.displayModeButtonItem = item
        return item
    }
}

/// UISplitViewControllerDelegate's messages.
extension NSObject {
    @ObjCMethod("splitViewController:collapseSecondaryViewController:ontoPrimaryViewController:")
    func sendSplitViewController(_ controller: UISplitViewController, collapseSecondary secondary: UIViewController,
                                 ontoPrimary primary: UIViewController) -> Bool

    @ObjCMethod("splitViewController:showDetailViewController:sender:")
    func sendSplitViewController(_ controller: UISplitViewController, showDetail detail: UIViewController, sender: NSObject?) -> Bool

    @ObjCMethod("splitViewController:topColumnForCollapsingToProposedTopColumn:")
    func sendSplitViewController(_ controller: UISplitViewController, topColumnForCollapsingToProposedTopColumn column: Int) -> Int
}

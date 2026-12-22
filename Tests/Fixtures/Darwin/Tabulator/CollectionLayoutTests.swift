import AppKit
import Foundation

// The parts of collection view layouts beyond placing items: invalidation
// contexts, update items, transition layouts, drop targets and gaps, and the
// compositional layout. Values marked QUIRK were read from the system's
// AppKit (macOS 27.0.1) through its public API, with the same calls.

/// A data source of two sections of five and two items, with supplementary views of any kind.
final class CompositionalSource: NSObject, NSCollectionViewDataSource {
    func numberOfSections(in collectionView: NSCollectionView) -> Int { 2 }
    func collectionView(_ collectionView: NSCollectionView, numberOfItemsInSection section: Int) -> Int { section == 0 ? 5 : 2 }
    func collectionView(_ collectionView: NSCollectionView, itemForRepresentedObjectAt indexPath: IndexPath) -> NSCollectionViewItem {
        collectionView.makeItem(withIdentifier: NSUserInterfaceItemIdentifier("i"), for: indexPath)
    }
    func collectionView(_ collectionView: NSCollectionView, viewForSupplementaryElementOfKind kind: NSCollectionView.SupplementaryElementKind, at indexPath: IndexPath) -> NSView {
        collectionView.makeSupplementaryView(ofKind: kind, withIdentifier: NSUserInterfaceItemIdentifier("s"), for: indexPath)
    }
}

/// An item whose view is a plain view.
final class PlainLayoutItem: NSCollectionViewItem {
    override func loadView() { view = NSView() }
}

/// The views the tests' collection views need kept alive.
private var layoutKeptAlive: [AnyObject] = []

/// A collection view of the size in a window's scroll view, laid out by the layout.
private func layOut(_ layout: NSCollectionViewLayout, width: CGFloat = 300, height: CGFloat = 400) -> NSCollectionView {
    let view = NSCollectionView(frame: NSRect(x: 0, y: 0, width: width, height: height))
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: height), styleMask: [.titled], backing: .buffered, defer: true)
    window.isReleasedWhenClosed = false
    let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: width, height: height))
    scroll.documentView = view
    window.contentView = scroll
    view.collectionViewLayout = layout
    view.register(PlainLayoutItem.self, forItemWithIdentifier: NSUserInterfaceItemIdentifier("i"))
    for kind in ["header", "badge", "top"] {
        view.register(NSView.self, forSupplementaryViewOfKind: kind, withIdentifier: NSUserInterfaceItemIdentifier("s"))
    }
    let source = CompositionalSource()
    layoutKeptAlive += [window, source]
    view.dataSource = source
    view.reloadData()
    view.layoutSubtreeIfNeeded()
    layout.prepare()
    return view
}

/// An element's frame and z index, by kind, or nil.
private func placed(_ layout: NSCollectionViewLayout, _ kind: String?, _ path: [Int]) -> (NSRect, Int)? {
    let attributes = layout.layoutAttributesForElements(in: NSRect(x: -1000, y: -1000, width: 5000, height: 5000))
    return attributes.first { $0.representedElementKind == kind && $0.indexPath.map(Array.init) == path }.map { ($0.frame, $0.zIndex) }
}

/// Attributes from one of the class's factories, called by its selector, whose Swift name differs between SDKs.
private func attributesMade(_ selector: String, _ path: IndexPath) -> NSCollectionViewLayoutAttributes {
    NSCollectionViewLayoutAttributes.perform(NSSelectorFromString(selector), with: path as NSIndexPath).takeUnretainedValue() as! NSCollectionViewLayoutAttributes
}

private func size(_ width: NSCollectionLayoutDimension, _ height: NSCollectionLayoutDimension) -> NSCollectionLayoutSize {
    NSCollectionLayoutSize(widthDimension: width, heightDimension: height)
}

func runCollectionLayoutTests() {
    // Invalidation contexts.
    let context = NSCollectionViewLayoutInvalidationContext()
    check(!context.invalidateEverything && !context.invalidateDataSourceCounts && context.invalidatedItemIndexPaths == nil
          && context.invalidatedSupplementaryIndexPaths == nil && context.invalidatedDecorationIndexPaths == nil
          && context.contentOffsetAdjustment == .zero && context.contentSizeAdjustment == .zero, "QUIRK: a new context names nothing")
    context.invalidateItems(at: [IndexPath(item: 1, section: 0)])
    context.invalidateItems(at: [IndexPath(item: 2, section: 0)])
    context.invalidateSupplementaryElements(ofKind: "h", at: [IndexPath(item: 0, section: 0)])
    context.invalidateDecorationElements(ofKind: "d", at: [IndexPath(item: 0, section: 1)])
    check(context.invalidatedItemIndexPaths == [IndexPath(item: 1, section: 0), IndexPath(item: 2, section: 0)]
          && context.invalidatedSupplementaryIndexPaths == ["h": [IndexPath(item: 0, section: 0)]]
          && context.invalidatedDecorationIndexPaths == ["d": [IndexPath(item: 0, section: 1)]] && !context.invalidateEverything, "a context gathers what it is told")
    let flowContext = NSCollectionViewFlowLayoutInvalidationContext()
    check(flowContext.invalidateFlowLayoutDelegateMetrics && flowContext.invalidateFlowLayoutAttributes, "QUIRK: a new flow context asks for both")

    let base = NSCollectionViewLayout()
    let flow = NSCollectionViewFlowLayout()
    check(NSCollectionViewLayout.invalidationContextClass == NSCollectionViewLayoutInvalidationContext.self
          && NSCollectionViewFlowLayout.invalidationContextClass == NSCollectionViewFlowLayoutInvalidationContext.self
          && NSCollectionViewGridLayout.invalidationContextClass == NSCollectionViewLayoutInvalidationContext.self, "the context classes")
    let bounds = base.invalidationContext(forBoundsChange: NSRect(x: 0, y: 0, width: 10, height: 10))
    check(type(of: bounds) == NSCollectionViewLayoutInvalidationContext.self && !bounds.invalidateEverything && bounds.invalidatedItemIndexPaths == nil, "a context for a change of bounds")
    let flowBounds = flow.invalidationContext(forBoundsChange: .zero) as? NSCollectionViewFlowLayoutInvalidationContext
    check(flowBounds.map { !$0.invalidateFlowLayoutDelegateMetrics && !$0.invalidateFlowLayoutAttributes } == true, "QUIRK: a flow layout's bounds context asks for neither")
    let attributes = attributesMade("layoutAttributesForItemWithIndexPath:", IndexPath(item: 0, section: 0))
    check(!base.shouldInvalidateLayout(forPreferredLayoutAttributes: attributes, withOriginalAttributes: attributes)
          && base.invalidationContext(forPreferredLayoutAttributes: attributes, withOriginalAttributes: attributes).invalidatedItemIndexPaths == nil, "QUIRK: preferred attributes change nothing")
    check(base.targetContentOffset(forProposedContentOffset: NSPoint(x: 3, y: 4), withScrollingVelocity: NSPoint(x: 1, y: 1)) == NSPoint(x: 3, y: 4)
          && base.targetContentOffset(forProposedContentOffset: NSPoint(x: 5, y: 6)) == NSPoint(x: 5, y: 6), "the proposed offset stands")
    let path = IndexPath(item: 0, section: 0)
    check(base.layoutAttributesForDecorationView(ofKind: "x", at: path) == nil && base.layoutAttributesForDropTarget(at: .zero) == nil
          && base.layoutAttributesForInterItemGap(before: path) == nil, "the base layout has no decorations, drops or gaps")
    check(base.initialLayoutAttributesForAppearingItem(at: path) == nil && base.finalLayoutAttributesForDisappearingItem(at: path) == nil
          && base.initialLayoutAttributesForAppearingSupplementaryElement(ofKind: "x", at: path) == nil
          && base.finalLayoutAttributesForDisappearingDecorationElement(ofKind: "x", at: path) == nil, "nor animations")
    check(base.indexPathsToDeleteForSupplementaryView(ofKind: "x").isEmpty && base.indexPathsToInsertForDecorationView(ofKind: "x").isEmpty
          && base.indexPathsToDeleteForDecorationView(ofKind: "x").isEmpty && base.indexPathsToInsertForSupplementaryView(ofKind: "x").isEmpty, "nor changed elements")
    base.prepare(forCollectionViewUpdates: [])
    base.finalizeCollectionViewUpdates()
    base.prepare(forAnimatedBoundsChange: .zero)
    base.finalizeAnimatedBoundsChange()
    base.prepareForTransition(to: flow)
    base.prepareForTransition(from: flow)
    base.finalizeLayoutTransition()
    base.invalidateLayout(with: context)

    let update = NSCollectionViewUpdateItem()
    check(update.indexPathBeforeUpdate == nil && update.indexPathAfterUpdate == nil && update.updateAction == .insert, "QUIRK: a new update item")

    let gap = attributesMade("layoutAttributesForInterItemGapBeforeIndexPath:", IndexPath(item: 2, section: 0))
    check(gap.representedElementCategory == .interItemGap && gap.representedElementKind == "NSCollectionElementKindInterItemGapIndicator", "QUIRK: gap attributes name the indicator")

    // Transition layouts.
    let transition = NSCollectionViewTransitionLayout(currentLayout: base, nextLayout: flow)
    check(transition.currentLayout === base && transition.nextLayout === flow && transition.transitionProgress == 0, "a transition starts at its current layout")
    transition.transitionProgress = 3
    check(transition.transitionProgress == 3, "QUIRK: the progress is not held to 1")
    transition.updateValue(2.5, forAnimatedKey: NSCollectionViewTransitionLayout.AnimatedKey("k"))
    check(transition.value(forAnimatedKey: NSCollectionViewTransitionLayout.AnimatedKey("k")) == 0, "QUIRK: animated values read back as 0")
    checkRaises("transition-init", "NSInternalInconsistencyException", "QUIRK: a transition layout needs its two layouts") {
        _ = NSCollectionViewTransitionLayout()
    }

    // Drop targets and gaps of a flow layout.
    let dropFlow = NSCollectionViewFlowLayout()
    dropFlow.itemSize = NSSize(width: 50, height: 40)
    dropFlow.minimumInteritemSpacing = 10
    dropFlow.minimumLineSpacing = 10
    let empty = dropFlow.layoutAttributesForDropTarget(at: NSPoint(x: 5, y: 5))
    check(empty?.representedElementCategory == .interItemGap && empty?.indexPath == path && empty?.frame == .zero, "QUIRK: with no items a drop goes before the first")
    let dropping = layOut(dropFlow, width: 200, height: 300)
    _ = dropping
    func drop(_ x: CGFloat, _ y: CGFloat) -> (Int, [Int], NSRect)? {
        dropFlow.layoutAttributesForDropTarget(at: NSPoint(x: x, y: y)).map { ($0.representedElementCategory.rawValue, Array($0.indexPath ?? []), $0.frame) }
    }
    check(dropFlow.layoutAttributesForItem(at: IndexPath(item: 1, section: 0))?.frame == NSRect(x: 75, y: 0, width: 50, height: 40), "the flow spreads the first line")
    check(drop(5, 5)! == (0, [0, 0], NSRect(x: 0, y: 0, width: 50, height: 40)), "QUIRK: a drop on an item")
    check(drop(55, 20)! == (3, [0, 1], NSRect(x: 50, y: 0, width: 25, height: 40)), "QUIRK: a drop between items")
    check(drop(150, 290)! == (3, [1, 2], NSRect(x: 75, y: 130, width: 50, height: 10)), "QUIRK: a drop past the end goes below the last item")
    func gapFrame(_ item: Int) -> NSRect? { dropFlow.layoutAttributesForInterItemGap(before: IndexPath(item: item, section: 0))?.frame }
    check(gapFrame(0) == NSRect(x: -10, y: 0, width: 10, height: 40) && gapFrame(1) == NSRect(x: 50, y: 0, width: 25, height: 40)
          && gapFrame(3) == NSRect(x: -10, y: 50, width: 10, height: 40) && gapFrame(5) == NSRect(x: 125, y: 50, width: 10, height: 40), "QUIRK: the gaps between items")

    // The frames below were read on a screen of scale 2, which they round to.

    // The parts of a compositional layout.
    let absolute = NSCollectionLayoutDimension.absolute(10)
    check(absolute.isAbsolute && !absolute.isEstimated && absolute.dimension == 10 && NSCollectionLayoutDimension.fractionalWidth(0.5).isFractionalWidth, "dimensions")
    let plain = NSCollectionLayoutItem(layoutSize: size(.absolute(1), .absolute(1)))
    check(plain.edgeSpacing?.leading?.isFixed == true && plain.edgeSpacing?.leading?.spacing == 0 && plain.supplementaryItems.isEmpty, "QUIRK: an item's edge spacing is fixed at zero")
    let badge = NSCollectionLayoutSupplementaryItem(layoutSize: size(.absolute(10), .absolute(10)), elementKind: "badge",
                                                    containerAnchor: NSCollectionLayoutAnchor(edges: [.top, .trailing], absoluteOffset: NSPoint(x: 3, y: -3)))
    check(badge.zIndex == 1 && badge.itemAnchor == nil && badge.containerAnchor.isAbsoluteOffset, "QUIRK: a supplementary item sits above")
    let header = NSCollectionLayoutBoundarySupplementaryItem(layoutSize: size(.fractionalWidth(1), .absolute(30)), elementKind: "header", alignment: .top)
    check(header.extendsBoundary && !header.pinToVisibleBounds && header.offset == .zero, "QUIRK: a boundary item makes its section longer")
    let configuration = NSCollectionViewCompositionalLayoutConfiguration()
    check(configuration.scrollDirection == .vertical && configuration.interSectionSpacing == 0 && configuration.boundarySupplementaryItems.isEmpty, "QUIRK: a new configuration")

    // A section of items in a group, with insets, a header, badges and a background.
    let item = NSCollectionLayoutItem(layoutSize: size(.fractionalWidth(1.0 / 3), .fractionalHeight(1)), supplementaryItems: [badge])
    item.contentInsets = NSDirectionalEdgeInsets(top: 2, leading: 2, bottom: 2, trailing: 2)
    let section = NSCollectionLayoutSection(group: .horizontal(layoutSize: size(.fractionalWidth(1), .absolute(50)), subitems: [item]))
    section.contentInsets = NSDirectionalEdgeInsets(top: 10, leading: 10, bottom: 10, trailing: 10)
    section.interGroupSpacing = 5
    section.boundarySupplementaryItems = [header]
    let background = NSCollectionLayoutDecorationItem.background(elementKind: "bg")
    background.contentInsets = NSDirectionalEdgeInsets(top: 1, leading: 1, bottom: 1, trailing: 1)
    section.decorationItems = [background]
    configuration.interSectionSpacing = 7
    configuration.boundarySupplementaryItems = [NSCollectionLayoutBoundarySupplementaryItem(layoutSize: size(.fractionalWidth(1), .absolute(20)), elementKind: "top", alignment: .top)]
    let composed = NSCollectionViewCompositionalLayout(section: section, configuration: configuration)
    composed.register(NSView.self, forDecorationViewOfKind: "bg")
    _ = layOut(composed)
    check(placed(composed, nil, [0, 0])?.0 == NSRect(x: 12, y: 62, width: 89.5, height: 46) && placed(composed, nil, [0, 2])?.0 == NSRect(x: 198.5, y: 62, width: 89.5, height: 46)
          && placed(composed, nil, [0, 3])?.0 == NSRect(x: 12, y: 117, width: 89.5, height: 46) && placed(composed, nil, [1, 1])?.0 == NSRect(x: 105.5, y: 224, width: 89.5, height: 46), "QUIRK: items in a section with insets and a header")
    check(placed(composed, "badge", [0, 0])?.0 == NSRect(x: 94.5, y: 59, width: 10, height: 10) && placed(composed, "badge", [0, 2])?.0 == NSRect(x: 281, y: 59, width: 10, height: 10), "QUIRK: badges at their items' corners")
    check(placed(composed, "header", [0, 0])?.0 == NSRect(x: 10, y: 20, width: 280, height: 30) && placed(composed, "header", [1, 0])?.0 == NSRect(x: 10, y: 182, width: 280, height: 30)
          && placed(composed, "top", [0])?.0 == NSRect(x: 0, y: 0, width: 300, height: 20), "QUIRK: section headers and the layout's header")
    check(placed(composed, "bg", [0, 0])?.0 == NSRect(x: 1, y: 21, width: 298, height: 153) && placed(composed, "bg", [1, 0])?.0 == NSRect(x: 1, y: 183, width: 298, height: 98)
          && placed(composed, "bg", [0, 0])?.1 == 0 && composed.collectionViewContentSize == NSSize(width: 300, height: 282), "QUIRK: backgrounds behind the sections, and the content size")

    // A group that does not fit beside the item holds the one item.
    let half = NSCollectionLayoutItem(layoutSize: size(.fractionalWidth(1), .fractionalHeight(0.5)))
    let column = NSCollectionLayoutGroup.vertical(layoutSize: size(.fractionalWidth(0.5), .fractionalHeight(1)), subitem: half, count: 2)
    column.interItemSpacing = .fixed(4)
    let big = NSCollectionLayoutItem(layoutSize: size(.fractionalWidth(0.5), .fractionalHeight(1)))
    let pair = NSCollectionLayoutGroup.horizontal(layoutSize: size(.fractionalWidth(1), .absolute(100)), subitems: [big, column])
    pair.interItemSpacing = .fixed(6)
    let nested = NSCollectionViewCompositionalLayout(section: NSCollectionLayoutSection(group: pair))
    _ = layOut(nested)
    check(placed(nested, nil, [0, 1])?.0 == NSRect(x: 0, y: 100, width: 150, height: 100) && nested.collectionViewContentSize == NSSize(width: 300, height: 700), "QUIRK: subitems that do not fit are left out")

    // Items of a fixed size with flexible spacing and edge spacing.
    let fixed = NSCollectionLayoutItem(layoutSize: size(.absolute(60), .absolute(40)))
    fixed.edgeSpacing = NSCollectionLayoutEdgeSpacing(leading: .fixed(3), top: .fixed(5), trailing: nil, bottom: nil)
    let spread = NSCollectionLayoutGroup.horizontal(layoutSize: size(.fractionalWidth(1), .estimated(44)), subitems: [fixed])
    spread.interItemSpacing = .flexible(8)
    let spaced = NSCollectionViewCompositionalLayout(section: NSCollectionLayoutSection(group: spread))
    _ = layOut(spaced)
    check(placed(spaced, nil, [0, 0])?.0 == NSRect(x: 3, y: 5, width: 60, height: 40) && placed(spaced, nil, [0, 1])?.0 == NSRect(x: 86, y: 5, width: 60, height: 40)
          && placed(spaced, nil, [0, 3])?.0 == NSRect(x: 252, y: 5, width: 60, height: 40) && placed(spaced, nil, [0, 4])?.0 == NSRect(x: 3, y: 50, width: 60, height: 40)
          && spaced.collectionViewContentSize == NSSize(width: 300, height: 135), "QUIRK: flexible spacing shares the room left over")

    // Sections side by side when the layout scrolls across.
    let across = NSCollectionViewCompositionalLayoutConfiguration()
    across.scrollDirection = .horizontal
    let tall = NSCollectionLayoutGroup.vertical(layoutSize: size(.absolute(80), .fractionalHeight(1)),
                                                subitem: NSCollectionLayoutItem(layoutSize: size(.fractionalWidth(1), .fractionalHeight(1))), count: 3)
    let sideways = NSCollectionViewCompositionalLayout(section: NSCollectionLayoutSection(group: tall), configuration: across)
    _ = layOut(sideways)
    check(placed(sideways, nil, [0, 1])?.0 == NSRect(x: 0, y: 133.5, width: 80, height: 133.5) && placed(sideways, nil, [0, 3])?.0 == NSRect(x: 80, y: 0, width: 80, height: 133.5)
          && placed(sideways, nil, [1, 0])?.0 == NSRect(x: 160, y: 0, width: 80, height: 133.5) && sideways.collectionViewContentSize == NSSize(width: 240, height: 400), "QUIRK: a layout that scrolls across")

    // A custom group.
    let custom = NSCollectionLayoutGroup.custom(layoutSize: size(.fractionalWidth(1), .absolute(70))) { environment in
        [NSCollectionLayoutGroupCustomItem(frame: NSRect(x: 5, y: 5, width: 20, height: 20)),
         NSCollectionLayoutGroupCustomItem(frame: NSRect(x: 30, y: 10, width: environment.container.contentSize.width / 4, height: 30), zIndex: 2)]
    }
    let customLayout = NSCollectionViewCompositionalLayout(section: NSCollectionLayoutSection(group: custom))
    _ = layOut(customLayout)
    check(placed(customLayout, nil, [0, 1])! == (NSRect(x: 30, y: 10, width: 75, height: 30), 2) && placed(customLayout, nil, [0, 2])?.0 == NSRect(x: 5, y: 75, width: 20, height: 20)
          && placed(customLayout, nil, [1, 1])?.0 == NSRect(x: 30, y: 205, width: 75, height: 30) && customLayout.collectionViewContentSize == NSSize(width: 300, height: 265), "QUIRK: a custom group repeats its frames")
}

import CPerryGeometry
import PerryObjCInterop

// UICollectionReusableView and UICollectionViewCell: a cell's content view
// fills it, in front of its background view, and the selected background
// view shows while it is selected or highlighted. Its configuration is
// updated in its layout when asked for (CellConfiguration.swift).

final class ReusableViewState: ObjectState {
    var reuseIdentifier: String?
}

@ObjCClass("UICollectionReusableView")
open class UICollectionReusableView: UIView {
    static let reusableStates = StateTable<ReusableViewState>()
    var reusable: ReusableViewState { UICollectionReusableView.reusableStates[objcObject] }

    @ObjCMethod("initWithCoder:")
    override func initialize(coder: NSObject) -> Self {
        _ = super.initialize(coder: coder)
        reusable.reuseIdentifier = Coder(coder: coder).string("UIReuseIdentifier")
        return self
    }

    @ObjCMethod("dealloc")
    override func dealloc() {
        UICollectionReusableView.reusableStates.remove(objcObject)
        super.dealloc()
    }

    @ObjCMethod("reuseIdentifier") func reuseIdentifier() -> String? { reusable.reuseIdentifier }
    @ObjCMethod("prepareForReuse") func prepareForReuse() {}
    @ObjCMethod("applyLayoutAttributes:") func apply(_ attributes: NSObject?) {}
    /// The attributes with the height the view's constraints give at their
    /// width, found through -systemLayoutSizeFittingSize:…, which a class
    /// may have of its own; unchanged when the constraints give none.
    @ObjCMethod("preferredLayoutAttributesFittingAttributes:")
    func preferredLayoutAttributes(fitting attributes: NSObject?) -> NSObject? {
        guard let given = attributes?.as(UICollectionViewLayoutAttributes.self) else { return attributes }
        let size = given.attributes.frame.size
        let fitted = sendSystemLayoutSizeFitting(size, horizontalPriority: 1000, verticalPriority: 50)
        guard fitted.height > 0, fitted.height != size.height else { return attributes }
        let preferred = given.copied().unsafeCast(to: UICollectionViewLayoutAttributes.self)
        preferred.attributes.frame.size.height = fitted.height
        return preferred
    }
}

final class CollectionCellState: ObjectState {
    var contentView: UIView?
    /// What a list section last styled the cell for, and its separators.
    var listPlace: ListCellPlace?
    var topSeparator: UIView?
    var bottomSeparator: UIView?
    var backgroundView: UIView?
    var selectedBackgroundView: UIView?
    var selected = false
    var highlighted = false
    var listAccessories: NSArray?
    var indentationLevel = 0
    var indentationWidth: CGFloat = 10
    var selectionStyle = 0
    var allowsStateUpdatesWhenEvaluatingBackgroundAppearance = true
    var automaticallyUpdatesContentConfiguration = true
}

@ObjCClass("UICollectionViewCell")
open class UICollectionViewCell: UICollectionReusableView {
    static let cellStates = StateTable<CollectionCellState>()
    var collectionCell: CollectionCellState { UICollectionViewCell.cellStates[objcObject] }

    @ObjCMethod("initWithFrame:")
    override func initialize(frame: CGRect) -> Self {
        _ = super.initialize(frame: frame)
        makeContentView()
        CellConfigurations.setNeeded(self)
        return self
    }

    @ObjCMethod("initWithCoder:")
    override func initialize(coder: NSObject) -> Self {
        _ = super.initialize(coder: coder)
        let decoded = Coder(coder: coder)
        let cell = collectionCell
        cell.contentView = decoded.object("UIContentView")?.as(UIView.self)
        cell.backgroundView = decoded.object("UIBackgroundView")?.as(UIView.self)
        cell.selectedBackgroundView = decoded.object("UISelectedBackgroundView")?.as(UIView.self)
        if cell.contentView == nil { makeContentView() }
        CellConfigurations.setNeeded(self)
        return self
    }

    /// A cell's fitting size is its content view's: the size asked for
    /// when no constraints bear on the height.
    @ObjCMethod("systemLayoutSizeFittingSize:withHorizontalFittingPriority:verticalFittingPriority:")
    override func systemLayoutSizeFitting(_ size: CGSize, horizontalPriority: Float, verticalPriority: Float) -> CGSize {
        let width = size.width > 0 ? size.width : state.bounds.width
        guard let height = AutoLayout.fittingHeight(collectionCell.contentView ?? self, width: width) else { return size }
        return CGSize(width: width, height: height)
    }

    private func makeContentView() {
        guard collectionCell.contentView == nil else { return }
        let content = UIView.objCClass.object.allocated().initializeView(frame: state.bounds).unsafeCast(to: UIView.self)
        content.setAutoresizingMask(18)
        collectionCell.contentView = content
        addSubview(content)
    }

    @ObjCMethod("dealloc")
    override func dealloc() {
        UICollectionViewCell.cellStates.remove(objcObject)
        CellConfigurations.forget(self)
        super.dealloc()
    }

    @ObjCMethod("contentView") func contentView() -> UIView? { collectionCell.contentView }
    @ObjCMethod("_contentViewInset") func contentViewInset() -> UIEdgeInsets { .zero }
    @ObjCMethod("backgroundView") func backgroundView() -> UIView? { collectionCell.backgroundView }
    @ObjCMethod("setBackgroundView:")
    func setBackgroundView(_ view: UIView?) {
        collectionCell.backgroundView?.removeFromSuperview()
        collectionCell.backgroundView = view
        if let view { insertSubview(view, at: 0) }
        setNeedsLayout()
    }
    @ObjCMethod("selectedBackgroundView") func selectedBackgroundView() -> UIView? { collectionCell.selectedBackgroundView }
    @ObjCMethod("setSelectedBackgroundView:")
    func setSelectedBackgroundView(_ view: UIView?) {
        collectionCell.selectedBackgroundView?.removeFromSuperview()
        collectionCell.selectedBackgroundView = view
        showSelection()
    }
    @ObjCMethod("isSelected") func isSelected() -> Bool { collectionCell.selected }
    @ObjCMethod("setSelected:")
    func setSelected(_ selected: Bool) {
        if collectionCell.selected != selected { CellConfigurations.setNeeded(self) }
        collectionCell.selected = selected
        showSelection()
    }
    @ObjCMethod("isHighlighted") func isHighlighted() -> Bool { collectionCell.highlighted }
    @ObjCMethod("setHighlighted:")
    func setHighlighted(_ highlighted: Bool) {
        if collectionCell.highlighted != highlighted { CellConfigurations.setNeeded(self) }
        collectionCell.highlighted = highlighted
        showSelection()
    }

    // MARK: Configuration

    @ObjCMethod("configurationState")
    func configurationState() -> UICellConfigurationState {
        UICellConfigurationState.of(self, selected: collectionCell.selected, highlighted: collectionCell.highlighted)
    }
    @ObjCMethod("_allowsStateUpdatesWhenEvaluatingBackgroundAppearance")
    final func allowsStateUpdatesWhenEvaluatingBackgroundAppearance() -> Bool {
        collectionCell.allowsStateUpdatesWhenEvaluatingBackgroundAppearance
    }
    @ObjCMethod("_setAllowsStateUpdatesWhenEvaluatingBackgroundAppearance:")
    final func setAllowsStateUpdatesWhenEvaluatingBackgroundAppearance(_ value: Bool) {
        collectionCell.allowsStateUpdatesWhenEvaluatingBackgroundAppearance = value
    }
    @ObjCMethod("automaticallyUpdatesContentConfiguration")
    final func automaticallyUpdatesContentConfiguration() -> Bool { collectionCell.automaticallyUpdatesContentConfiguration }
    @ObjCMethod("setAutomaticallyUpdatesContentConfiguration:")
    final func setAutomaticallyUpdatesContentConfiguration(_ value: Bool) {
        collectionCell.automaticallyUpdatesContentConfiguration = value
        if value { CellConfigurations.setNeeded(self) }
    }
    @ObjCMethod("setNeedsUpdateConfiguration") func setNeedsUpdateConfiguration() { CellConfigurations.setNeeded(self) }
    /// What an Objective-C subclass overrides; Swift ones override the
    /// overlay's bridged method instead.
    @ObjCMethod("updateConfigurationUsingState:") func updateConfiguration(using state: UICellConfigurationState?) {}

    /// The selected background view, behind the content, while selected or highlighted.
    private func showSelection() {
        guard let view = collectionCell.selectedBackgroundView else { return }
        if collectionCell.selected || collectionCell.highlighted {
            if let content = collectionCell.contentView { insertSubview(view, below: content) } else { addSubview(view) }
        } else {
            view.removeFromSuperview()
        }
        setNeedsLayout()
    }

    @ObjCMethod("layoutSubviews")
    override func layoutSubviews() {
        let bounds = state.bounds
        collectionCell.backgroundView?.sendSetFrame(bounds)
        collectionCell.selectedBackgroundView?.sendSetFrame(bounds)
        collectionCell.contentView?.sendSetFrame(bounds)
        CellConfigurations.updateIfNeeded(self, selected: collectionCell.selected, highlighted: collectionCell.highlighted)
        super.layoutSubviews()
    }
}

/// A list cell uses the same reusable content view and configurations as a
/// collection cell. Its indentation follows the list cell's own level.
@ObjCClass("UICollectionViewListCell")
open class UICollectionViewListCell: UICollectionViewCell {
    @ObjCMethod("accessories")
    final func accessories() -> NSArray { collectionCell.listAccessories ?? NSMutableArray.of([]) }
    @ObjCMethod("setAccessories:")
    final func setAccessories(_ value: NSArray?) {
        collectionCell.listAccessories = value
        setNeedsLayout()
    }

    @ObjCMethod("indentationLevel")
    final func indentationLevel() -> Int { collectionCell.indentationLevel }
    @ObjCMethod("setIndentationLevel:")
    final func setIndentationLevel(_ value: Int) {
        collectionCell.indentationLevel = value
        setNeedsLayout()
    }
    @ObjCMethod("indentationWidth")
    final func indentationWidth() -> CGFloat { collectionCell.indentationWidth }
    @ObjCMethod("setIndentationWidth:")
    final func setIndentationWidth(_ value: CGFloat) {
        collectionCell.indentationWidth = value
        setNeedsLayout()
    }
    @ObjCMethod("_setIndentationWidth:")
    final func setPrivateIndentationWidth(_ value: CGFloat) { setIndentationWidth(value) }

    @ObjCMethod("selectionStyle")
    final func selectionStyle() -> Int { collectionCell.selectionStyle }
    @ObjCMethod("setSelectionStyle:")
    final func setSelectionStyle(_ value: Int) { collectionCell.selectionStyle = value }

    @ObjCMethod("_contentViewInset")
    override func contentViewInset() -> UIEdgeInsets {
        let inset = max(0, CGFloat(collectionCell.indentationLevel) * collectionCell.indentationWidth)
        return traitCollection().layoutDirection() == 1
            ? UIEdgeInsets(top: 0, left: 0, bottom: 0, right: inset)
            : UIEdgeInsets(top: 0, left: inset, bottom: 0, right: 0)
    }

    @ObjCMethod("layoutSubviews")
    override func layoutSubviews() {
        super.layoutSubviews()
        let inset = contentViewInset()
        guard inset.left > 0 || inset.right > 0 else { return }
        let bounds = state.bounds
        let width = max(0, bounds.width - inset.left - inset.right)
        collectionCell.contentView?.sendSetFrame(CGRect(x: bounds.minX + inset.left, y: bounds.minY, width: width, height: bounds.height))
    }
}

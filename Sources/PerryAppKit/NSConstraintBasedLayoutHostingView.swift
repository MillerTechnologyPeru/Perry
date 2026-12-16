import CPerryGeometry
import PerryObjCInterop

/// The AppKit container SwiftUI uses for an NSViewRepresentable.
@ObjCClass("_NSConstraintBasedLayoutHostingView")
open class NSConstraintBasedLayoutHostingView: NSView {
    private var child: NSView?
    private var representedSafeArea = NSEdgeInsets(
        top: .greatestFiniteMagnitude, left: .greatestFiniteMagnitude,
        bottom: .greatestFiniteMagnitude, right: .greatestFiniteMagnitude
    )

    @ObjCClassMethod("requiresConstraintBasedLayout")
    static func requiresConstraintBasedLayout() -> Bool { true }

    public required init() { super.init() }
    public required init(frame: CGRect) { super.init(frame: frame) }
    public required init(coder: NSObject?) { super.init(coder: coder) }

    @ObjCMethod("initWithHostedView:")
    init(hostedView: NSView?) {
        super.init(frame: .zero)
        setHostedView(hostedView)
    }

    @ObjCMethod("hostedView") func hostedView() -> NSView? { child }

    @ObjCMethod("setHostedView:")
    func setHostedView(_ view: NSView?) {
        guard child?.objcObject != view?.objcObject else { return }
        replaceSubview(child, with: view)
        child = view
        layoutMetricsInvalidatedForHostedView()
    }

    @ObjCMethod("willRemoveSubview:")
    override func willRemoveSubview(_ view: NSObject?) {
        super.willRemoveSubview(view)
        if child?.objcObject == view?.objcObject { child = nil }
    }

    @ObjCMethod("layout")
    override func layout() {
        if let child { child.setFrame(child.frame(forAlignmentRect: bounds)) }
        super.layout()
    }

    @ObjCMethod("fittingSize")
    override func fittingSize() -> CGSize {
        child.map { Send.size($0.objcObject, "fittingSize") } ?? super.fittingSize()
    }

    @ObjCMethod("intrinsicContentSize")
    override func intrinsicContentSize() -> CGSize {
        child.map { Send.size($0.objcObject, "intrinsicContentSize") } ?? super.intrinsicContentSize()
    }

    @ObjCMethod("_layoutMetricsInvalidatedForHostedView")
    func layoutMetricsInvalidatedForHostedView() {
        setNeedsUpdateConstraints(true)
        invalidateIntrinsicContentSize()
    }

    @ObjCMethod("_setWantsToHostAutolayoutEngine:")
    func setWantsToHostAutolayoutEngine(_ wants: Bool) {
        if wants { setNeedsUpdateConstraints(true) }
    }

    @ObjCMethod("_safeAreaInsets") func representedSafeAreaInsets() -> NSEdgeInsets { representedSafeArea }
    @ObjCMethod("set_safeAreaInsets:") func setRepresentedSafeAreaInsets(_ insets: NSEdgeInsets) { representedSafeArea = insets }
}

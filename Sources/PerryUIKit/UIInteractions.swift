import CPerryGeometry
import PerryObjCInterop

// Interactions that an app attaches to its views.

@ObjCProtocol("UIInteraction")
protocol UIInteraction: NSObjectProtocol {
    @ObjCRequired("view") func view() -> NSObject?
    @ObjCRequired("willMoveToView:") func willMove(toView view: NSObject?)
    @ObjCRequired("didMoveToView:") func didMove(toView view: NSObject?)
}

@ObjCClass("UILargeContentViewerInteraction")
open class UILargeContentViewerInteraction: NSObject, UIInteraction {
    /// Neither is retained.
    var interactionDelegate: NSObject?
    var interactionView: NSObject?

    @ObjCMethod("init") public required override init() { super.init() }

    @ObjCMethod("initWithDelegate:")
    public required init(delegate: NSObject?) {
        super.init()
        interactionDelegate = delegate
    }

    @ObjCClassMethod("isEnabled") static func isEnabled(_ cls: ObjCClass) -> Bool { false }

    @ObjCMethod("delegate") func delegate() -> NSObject? { interactionDelegate }
    @ObjCMethod("view") func view() -> NSObject? { interactionView }
    @ObjCMethod("gestureRecognizerForExclusionRelationship") func gestureRecognizerForExclusionRelationship() -> NSObject? { nil }
    @ObjCMethod("willMoveToView:") func willMove(toView view: NSObject?) {}
    @ObjCMethod("didMoveToView:") func didMove(toView view: NSObject?) { interactionView = view }
}

@ObjCClass("UIContextMenuInteraction")
open class UIContextMenuInteraction: NSObject, UIInteraction {
    private let contextDelegate = WeakObject()
    private let contextView = WeakObject()
    private weak var presentedMenu: PerryMenuSheetController?
    private var anchor: CGPoint = .zero

    @ObjCMethod("init") public required override init() { super.init() }

    @ObjCMethod("initWithDelegate:")
    public required init(delegate: NSObject?) {
        super.init()
        contextDelegate.object = delegate?.objcObject
    }

    @ObjCMethod("delegate") func delegate() -> NSObject? { contextDelegate.object.map(NSObject.init) }
    @ObjCMethod("view") func view() -> NSObject? { contextView.object.map(NSObject.init) }
    /// UIContextMenuInteractionAppearanceUnknown.
    @ObjCMethod("menuAppearance") func menuAppearance() -> Int { 0 }

    @ObjCMethod("locationInView:")
    func location(in view: NSObject?) -> CGPoint {
        view?.as(UIView.self)?.convert(anchor, from: nil) ?? anchor
    }

    @ObjCMethod("dismissMenu")
    func dismissMenu() { presentedMenu?.dismiss(animated: true, completion: nil) }

    @ObjCMethod("updateVisibleMenuWithBlock:") func updateVisibleMenu(block: NSObject?) {}
    @ObjCMethod("willMoveToView:") func willMove(toView view: NSObject?) {}
    @ObjCMethod("didMoveToView:") func didMove(toView view: NSObject?) { contextView.object = view?.objcObject }

    func show(at point: CGPoint, from presenter: UIViewController) -> Bool {
        guard let delegate = delegate(), delegate.responds(to: "contextMenuInteraction:configurationForMenuAtLocation:") else { return false }
        anchor = point
        guard let configuration = delegate.contextMenuConfiguration(self, at: location(in: view())),
              let provider = configuration.actionProvider else { return false }
        typealias MakeMenu = @convention(c) (UnsafeMutableRawPointer, UnsafeMutableRawPointer) -> UnsafeMutableRawPointer?
        let suggested = NSMutableArray.empty()
        let result = withExtendedLifetime(suggested) { provider.function(as: MakeMenu.self)(provider.object, suggested.objcObject) }
        guard let result, let menu = NSObject(result).as(UIMenu.self), !menu.entries.isEmpty else { return false }
        let sheet = PerryMenuSheetController.sheet(for: menu)
        presentedMenu = sheet
        presenter.present(sheet, animated: true, completion: nil)
        return true
    }
}

extension NSObject {
    @ObjCMethod("contextMenuInteraction:configurationForMenuAtLocation:")
    func contextMenuConfiguration(_ interaction: UIContextMenuInteraction, at location: CGPoint) -> UIContextMenuConfiguration?
}

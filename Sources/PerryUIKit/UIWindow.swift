import CPerryGeometry
import PerryObjCInterop

// UIWindow: the root of a view hierarchy, in a window scene. Its root view
// controller's view is installed when the window becomes visible.

final class WindowState: ObjectState {
    /// The window's scene, which lists the window; not retained.
    var scene: UnsafeMutableRawPointer?
    var rootViewController: UIViewController?
    /// The view between the window and the root view, once installed.
    var transitionView: UIView?
    /// UIWindowLevel: normal 0, status bar 1000, alert 2000.
    var level: CGFloat = 0
    /// Traits an app sets on the window through key-value coding
    /// ("localOverrideTraitCollection", private to UIKit).
    var localOverrideTraits: UITraitCollection?
}

enum Windows {
    /// The application's key window; not retained.
    nonisolated(unsafe) static var key: UnsafeMutableRawPointer?
    /// Every window, in the order made; not retained.
    nonisolated(unsafe) static var all: [UnsafeMutableRawPointer] = []
    /// The windows shown inside AppKit (-_perryShowInAppKit), which aren't
    /// among UIKit's windows but are laid out with them; not retained.
    nonisolated(unsafe) static var inAppKit: [UnsafeMutableRawPointer] = []

    /// The windows that are not hidden, back to front: by level, then in
    /// the order made.
    static var visible: [UIWindow] {
        all.map { UIWindow(objcObject: $0, ownership: .retain) }.filter { !$0.state.hidden }
            .enumerated().sorted { ($0.element.windowState.level, $0.offset) < ($1.element.windowState.level, $1.offset) }
            .map(\.element)
    }
}

@ObjCClass("UIWindow")
open class UIWindow: UIView {
    static let windowStates = StateTable<WindowState>()
    var windowState: WindowState { UIWindow.windowStates[objcObject] }

    /// Windows start hidden.
    @ObjCMethod("initWithFrame:")
    override func initialize(frame: CGRect) -> Self {
        _ = super.initialize(frame: frame)
        state.hidden = true
        if !Windows.all.contains(objcObject) { Windows.all.append(objcObject) }
        return self
    }

    /// From a nib, as a main nib's window: hidden until shown, and the
    /// size of the screen when it resizes to fill it, as nib windows do.
    @ObjCMethod("initWithCoder:")
    override func initialize(coder: NSObject) -> Self {
        _ = super.initialize(coder: coder)
        state.hidden = true
        if Coder(coder: coder).bool("UIResizesToFullScreen") { sendSetFrame(Screen.bounds) }
        if !Windows.all.contains(objcObject) { Windows.all.append(objcObject) }
        return self
    }

    /// Private to UIKit, and set by key: traits that override the window's
    /// own (WhatsApp for Mac sets its appearance so). The interface style
    /// is the one of them the window has to give.
    @ObjCMethod("localOverrideTraitCollection") func localOverrideTraitCollection() -> UITraitCollection? { windowState.localOverrideTraits }
    @ObjCMethod("setLocalOverrideTraitCollection:")
    func setLocalOverrideTraitCollection(_ traits: UITraitCollection?) {
        windowState.localOverrideTraits = traits
        setOverrideUserInterfaceStyle(traits?.userInterfaceStyle() ?? 0)
    }

    @ObjCMethod("windowLevel") func windowLevel() -> CGFloat { windowState.level }
    @ObjCMethod("setWindowLevel:")
    func setWindowLevel(_ level: CGFloat) {
        windowState.level = level
        Display.markDirty()
        Updates.schedule()
    }

    /// A window in `scene`, the size of the screen; in none when an app
    /// without scenes passes the nil it found. It is a designated
    /// initializer, so it does not send -initWithFrame: to the window: a
    /// Swift subclass's init(frame:) would run inside its init(windowScene:).
    @ObjCMethod("initWithWindowScene:")
    func initialize(windowScene scene: UIWindowScene?) -> NSObject {
        let window = initialize(frame: Screen.bounds)
        window.setWindowScene(scene)
        return window
    }

    @ObjCMethod("dealloc")
    override func dealloc() {
        if Windows.key == objcObject { Windows.key = nil }
        Windows.all.removeAll { $0 == objcObject }
        Windows.inAppKit.removeAll { $0 == objcObject }
        if let scene = windowState.scene { UIWindowScene.remove(window: objcObject, from: scene) }
        UIWindow.windowStates.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: UIWindow.objCClass.pointer)
    }

    @ObjCMethod("windowScene")
    func windowScene() -> UIWindowScene? {
        // A window made without a scene is in the implicit one.
        if windowState.scene == nil, let scene = Lifecycle.implicitScene?.as(UIWindowScene.self) { setWindowScene(scene) }
        return windowState.scene.map { UIWindowScene(objcObject: $0, ownership: .retain) }
    }

    @ObjCMethod("interfaceOrientation")
    func interfaceOrientation() -> Int { windowScene()?.interfaceOrientation() ?? Screen.orientation }

    /// UIKit's private name for the scene the window shows in.
    @ObjCMethod("_windowHostingScene")
    func windowHostingScene() -> UIWindowScene? { windowScene() }

    /// Posts UIKit's private _UIWindowDidMoveToSceneNotification when the
    /// scene changes: SwiftUI's hosting views follow their window's scene
    /// with it.
    @ObjCMethod("setWindowScene:")
    func setWindowScene(_ scene: UIWindowScene?) {
        let old = windowState.scene
        guard old != scene?.objcObject else { return }
        if let old { UIWindowScene.remove(window: objcObject, from: old) }
        windowState.scene = scene?.objcObject
        scene?.windowSceneState.windows.append(objcObject)
        Application.post("_UIWindowDidMoveToSceneNotification", object: self)
    }

    // MARK: The root view controller

    @ObjCMethod("rootViewController")
    func rootViewController() -> UIViewController? { windowState.rootViewController }

    @ObjCMethod("setRootViewController:")
    func setRootViewController(_ controller: UIViewController?) {
        windowState.transitionView?.removeFromSuperview()
        windowState.transitionView = nil
        windowState.rootViewController = controller
        if !state.hidden { installRootView() }
    }

    /// Puts the root view controller's view in the window, inside the
    /// transition and drop shadow views UIKit uses, loading it if needed.
    private func installRootView() {
        guard windowState.transitionView == nil, let controller = windowState.rootViewController else { return }
        let bounds = state.bounds
        let transition = UITransitionView.objCClass.object.allocated().initializeView(frame: bounds)
            .unsafeCast(to: UIView.self)
        let shadow = UIDropShadowView.objCClass.object.allocated().initializeView(frame: bounds)
            .unsafeCast(to: UIView.self)
        ViewLoading.rootBounds = bounds
        let root = controller.sendView()
        ViewLoading.rootBounds = nil
        root.sendSetFrame(bounds)
        // All three follow the window's size, as the screen's can change.
        for view in [transition, shadow, root] { view.setAutoresizingMask(18) }
        shadow.addSubview(root)
        transition.addSubview(shadow)
        windowState.transitionView = transition
        addSubview(transition)
    }

    // MARK: Visibility and the key window

    /// Perry's: the window is shown inside AppKit, its layer a sublayer of
    /// an NSView's (SwiftUI's NSHostingView puts its content in one). UIKit
    /// no longer counts it among its windows, so it never gets a display of
    /// its own or takes touches, and its layer is no longer hidden, so
    /// AppKit draws it. The view that holds it sets its frame; update
    /// passes still lay it out, so its content shows what changes in it.
    /// It is in an active scene, the implicit one, made here in an AppKit
    /// app: SwiftUI updates a hosting view's display only while its
    /// window's scene is active, and draws just the first frame otherwise.
    @ObjCMethod("_perryShowInAppKit")
    func showInAppKit() {
        Windows.all.removeAll { $0 == objcObject }
        if !Windows.inAppKit.contains(objcObject) { Windows.inAppKit.append(objcObject) }
        if Windows.key == objcObject { Windows.key = nil }
        if windowState.scene == nil, Lifecycle.implicitScene == nil { Scenes.makeImplicitScene() }
        _ = windowScene()
        state.hidden = false
        Updates.schedule()
    }

    @ObjCMethod("setHidden:")
    override func setHidden(_ hidden: Bool) {
        state.hidden = hidden
        if !hidden {
            _ = windowScene()
            installRootView()
            Display.startIfWanted()
            TapScript.startIfRequested()
        }
        Updates.schedule()
    }

    /// The one screen.
    @ObjCMethod("screen") func screen() -> UIScreen { UIScreen.mainScreen() }
    @ObjCMethod("setScreen:") func setScreen(_ screen: UIScreen?) {}

    // Window coordinates: a window's own space is its bounds; the screen's
    // is shifted by the window's frame origin. A nil window is the screen.

    private var screenOrigin: CGPoint { UIView.state(of: objcObject).frame.origin }

    @ObjCMethod("convertPoint:toWindow:")
    func convert(_ point: CGPoint, toWindow window: UIWindow?) -> CGPoint {
        let origin = screenOrigin, target = window?.screenOrigin ?? .zero
        return CGPoint(x: point.x + origin.x - target.x, y: point.y + origin.y - target.y)
    }

    @ObjCMethod("convertPoint:fromWindow:")
    func convert(_ point: CGPoint, fromWindow window: UIWindow?) -> CGPoint {
        let origin = screenOrigin, source = window?.screenOrigin ?? .zero
        return CGPoint(x: point.x + source.x - origin.x, y: point.y + source.y - origin.y)
    }

    @ObjCMethod("convertRect:toWindow:")
    func convert(_ rect: CGRect, toWindow window: UIWindow?) -> CGRect {
        CGRect(origin: convert(rect.origin, toWindow: window), size: rect.size)
    }

    @ObjCMethod("convertRect:fromWindow:")
    func convert(_ rect: CGRect, fromWindow window: UIWindow?) -> CGRect {
        CGRect(origin: convert(rect.origin, fromWindow: window), size: rect.size)
    }

    @ObjCMethod("makeKeyAndVisible")
    func makeKeyAndVisible() {
        sendSetHidden(false)
        makeKeyWindow()
        // Its views are laid out in the next pass, as UIKit lays a shown
        // window out at the run loop's next commit, not inside this call:
        // Unity's view layout makes its keyboard delegate, and
        // +[KeyboardDelegate Initialize], which Unity calls once this
        // returns, asserts when one exists. A program that waits in its
        // launch method for what layoutSubviews sets up runs the run loop,
        // which runs the pass.
        Updates.schedule()
    }

    @ObjCMethod("makeKeyWindow")
    func makeKeyWindow() {
        guard Windows.key != objcObject else { return }
        if let previous = Windows.key { NSObject(previous).sendResignKeyWindow() }
        Windows.key = objcObject
        sendBecomeKeyWindow()
    }

    @ObjCMethod("isKeyWindow") func isKeyWindow() -> Bool { Windows.key == objcObject }
    @ObjCMethod("becomeKeyWindow") func becomeKeyWindow() {}
    @ObjCMethod("resignKeyWindow") func resignKeyWindow() {}

    /// The window's scene, or the application.
    @ObjCMethod("nextResponder")
    override func nextResponder() -> NSObject? {
        if let scene = windowState.scene { return NSObject(scene) }
        return Application.shared
    }

    // Current SwiftUI hosts use the _compat selectors. Older runtimes
    // still send the _perry variants to the same embedded window.
    @ObjCMethod("_compatShowInAppKit")
    func compatShowInAppKit() { showInAppKit() }

    @ObjCMethod("_compatPointerDownAt:")
    func compatPointerDown(at point: CGPoint) { pointerDown(at: point) }

    @ObjCMethod("_compatPointerMovedTo:")
    func compatPointerMoved(to point: CGPoint) { pointerMoved(to: point) }

    @ObjCMethod("_compatPointerUpAt:")
    func compatPointerUp(at point: CGPoint) { pointerUp(at: point) }

    // MARK: A pointer from AppKit

    // A window UIKit doesn't show, whose layer an AppKit view shows
    // (SwiftUI's NSHostingView in a Mac app), is sent that view's mouse as a
    // touch, at a point in the window's coordinates: down, moved, then up.
    // The window takes the touch while it is down, whichever is key.

    @ObjCMethod("_perryPointerDownAt:")
    func pointerDown(at point: CGPoint) {
        Touches.pointerWindow = self
        Touches.down(at: point)
        Updates.schedule()
    }

    @ObjCMethod("_perryPointerMovedTo:")
    func pointerMoved(to point: CGPoint) {
        guard Touches.pointerWindow?.objcObject == objcObject else { return }
        Touches.move(to: point)
        Updates.schedule()
    }

    @ObjCMethod("_perryPointerUpAt:")
    func pointerUp(at point: CGPoint) {
        guard Touches.pointerWindow?.objcObject == objcObject else { return }
        Touches.up(at: point)
        Touches.pointerWindow = nil
        Updates.schedule()
    }
}

/// UIWindow's messages, sent so subclasses' overrides run.
extension NSObject {
    @ObjCMethod("setFrame:") func sendSetFrame(_ frame: CGRect)
    @ObjCMethod("setHidden:") func sendSetHidden(_ hidden: Bool)
    @ObjCMethod("becomeKeyWindow") func sendBecomeKeyWindow()
    @ObjCMethod("resignKeyWindow") func sendResignKeyWindow()
}

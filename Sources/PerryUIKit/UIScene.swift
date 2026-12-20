import CPerryGeometry
import PerryObjCInterop

// Scenes: the session that describes one, the configuration that names its
// classes, and the scene itself.

/// UISceneActivationState.
enum SceneActivationState: Int {
    case unattached = -1
    case foregroundActive = 0
    case foregroundInactive = 1
    case background = 2
}

// MARK: - UISceneConfiguration

final class SceneConfigurationState: ObjectState {
    var name: String?
    var role = ""
    var bridgingID: String?
    var delegateClass: ObjCClass?
    var sceneClass: ObjCClass?
    /// Not retained by the copy's owner: the storyboard the scene's window
    /// shows the initial controller of.
    var storyboard: NSObject?
    /// The delegate made for whoever asks the configuration for one.
    var sceneDelegate: NSObject?
}

/// The classes a scene of one role is made from.
@ObjCClass("UISceneConfiguration")
open class UISceneConfiguration: NSObject {
    static let states = StateTable<SceneConfigurationState>()
    var state: SceneConfigurationState { Self.states[objcObject] }

    /// A new configuration, +1.
    static func make(name: String?, role: String) -> UISceneConfiguration {
        let configuration = UISceneConfiguration.objCClass.object.newInstance().unsafeCast(to: UISceneConfiguration.self)
        configuration.state.name = name
        configuration.state.role = role
        return configuration
    }

    @ObjCClassMethod("configurationWithName:sessionRole:")
    static func configuration(name: String?, sessionRole role: String) -> UISceneConfiguration {
        make(name: name, role: role)
    }

    @ObjCMethod("initWithName:sessionRole:")
    func initialize(name: String?, sessionRole role: String) -> Self {
        state.name = name
        state.role = role
        return self
    }

    @ObjCMethod("name") func name() -> String? { state.name }
    @ObjCMethod("role") func role() -> String { state.role }
    @ObjCMethod("_bridgingID") func bridgingID() -> String? { state.bridgingID }
    @ObjCMethod("set_bridgingID:") func setBridgingID(_ value: String?) { state.bridgingID = value }
    @ObjCMethod("delegateClass") func delegateClass() -> ObjCClass? { state.delegateClass }
    @ObjCMethod("setDelegateClass:") func setDelegateClass(_ cls: ObjCClass?) { state.delegateClass = cls }
    @ObjCMethod("sceneClass") func sceneClass() -> ObjCClass? { state.sceneClass }
    @ObjCMethod("setSceneClass:") func setSceneClass(_ cls: ObjCClass?) { state.sceneClass = cls }
    @ObjCMethod("storyboard") func storyboard() -> NSObject? { state.storyboard }
    @ObjCMethod("setStoryboard:") func setStoryboard(_ storyboard: NSObject?) { state.storyboard = storyboard }

    /// An instance of the delegate class, made when first asked for; SwiftUI
    /// gives it the scene's events when an app's own delegate names a class.
    @ObjCMethod("sceneDelegate")
    func sceneDelegate() -> NSObject? {
        if state.sceneDelegate == nil, let delegateClass = state.delegateClass {
            state.sceneDelegate = delegateClass.object.newInstance()
        }
        return state.sceneDelegate
    }

    @ObjCMethod("copyWithZone:")
    func copy(zone: UnsafeMutableRawPointer?) -> UISceneConfiguration {
        let copy = UISceneConfiguration.make(name: state.name, role: state.role)
        copy.state.bridgingID = state.bridgingID
        copy.state.delegateClass = state.delegateClass
        copy.state.sceneClass = state.sceneClass
        copy.state.storyboard = state.storyboard
        return copy
    }

    @ObjCMethod("dealloc")
    func dealloc() {
        Self.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: UISceneConfiguration.objCClass.pointer)
    }
}

// MARK: - UISceneSession

final class SceneSessionState: ObjectState {
    var role = ""
    var identifier = ""
    var configuration: UISceneConfiguration?
    /// The scene, which holds the session; not retained.
    var scene: UnsafeMutableRawPointer?
    var userInfo: NSObject?
    var restorationActivity: NSObject?
}

/// A scene's session: its role, configuration and identity.
@ObjCClass("UISceneSession")
open class UISceneSession: NSObject {
    static let states = StateTable<SceneSessionState>()
    var state: SceneSessionState { Self.states[objcObject] }

    /// A new session for `configuration`, +1.
    static func make(role: String, configuration: UISceneConfiguration) -> UISceneSession {
        let session = UISceneSession.objCClass.object.newInstance().unsafeCast(to: UISceneSession.self)
        session.state.role = role
        session.state.identifier = NSUUID.make().uuidString()
        session.state.configuration = configuration.copied().unsafeCast(to: UISceneConfiguration.self)
        return session
    }

    @ObjCMethod("role") func role() -> String { state.role }
    @ObjCMethod("persistentIdentifier") func persistentIdentifier() -> String { state.identifier }
    @ObjCMethod("configuration") func configuration() -> UISceneConfiguration? { state.configuration }
    @ObjCMethod("scene") func scene() -> NSObject? { state.scene.map(NSObject.init) }
    @ObjCMethod("userInfo") func userInfo() -> NSObject? { state.userInfo }
    @ObjCMethod("setUserInfo:") func setUserInfo(_ userInfo: NSObject?) { state.userInfo = userInfo }
    @ObjCMethod("stateRestorationActivity")
    func stateRestorationActivity() -> NSObject? { state.restorationActivity }

    @ObjCMethod("dealloc")
    func dealloc() {
        Self.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: UISceneSession.objCClass.pointer)
    }
}

// MARK: - UISceneConnectionOptions

/// Why a scene connected: URLs, activities and the like. Empty for a launch.
/// A URL a scene is asked to open, and how: the app's own URLs, which it
/// opens itself (IncomingURLs), from no other app.
@ObjCClass("UIOpenURLContext")
open class UIOpenURLContext: NSObject {
    nonisolated(unsafe) static var urls: [UnsafeMutableRawPointer: NSObject] = [:]

    @ObjCMethod("dealloc")
    func dealloc() {
        UIOpenURLContext.urls[objcObject] = nil
        ObjCRuntime.superDealloc(objcObject, definedOn: UIOpenURLContext.objCClass.pointer)
    }

    @ObjCMethod("URL") func url() -> NSObject? { UIOpenURLContext.urls[objcObject] }
    @ObjCMethod("options") func options() -> NSObject? { UISceneOpenURLOptions.objCClass.object.newInstance() }

    static func make(_ url: NSObject) -> UIOpenURLContext {
        let context = UIOpenURLContext.objCClass.object.newInstance().unsafeCast(to: UIOpenURLContext.self)
        urls[context.objcObject] = url
        return context
    }
}

/// How a URL is opened: by the app itself, so from no other application,
/// with no annotation, never in place.
@ObjCClass("UISceneOpenURLOptions")
open class UISceneOpenURLOptions: NSObject {
    @ObjCMethod("sourceApplication") func sourceApplication() -> String? { nil }
    @ObjCMethod("annotation") func annotation() -> NSObject? { nil }
    @ObjCMethod("openInPlace") func openInPlace() -> Bool { false }
    @ObjCMethod("eventAttribution") func eventAttribution() -> NSObject? { nil }
}

@ObjCClass("UISceneConnectionOptions")
open class UISceneConnectionOptions: NSObject {
    @ObjCMethod("URLContexts") func urlContexts() -> NSObject { NSMutableSet.empty() }
    @ObjCMethod("sourceApplication") func sourceApplication() -> String? { nil }
    @ObjCMethod("userActivities") func userActivities() -> NSObject { NSMutableSet.empty() }
    @ObjCMethod("handoffUserActivityType") func handoffUserActivityType() -> String? { nil }
    /// The quick action the scene was opened from: none, with no home screen.
    @ObjCMethod("shortcutItem") func shortcutItem() -> NSObject? { nil }
    @ObjCMethod("notificationResponse") func notificationResponse() -> NSObject? { nil }
}

// MARK: - UIScene

final class SceneState: ObjectState {
    var session: UISceneSession?
    var delegate: NSObject?
    var activationState = SceneActivationState.unattached
    var title = ""
    lazy var activationConditions = UISceneActivationConditions()
}

/// UIScene: one instance of the app's UI.
@ObjCClass("UIScene")
open class UIScene: UIResponder {
    static let states = StateTable<SceneState>()
    var state: SceneState { Self.states[objcObject] }

    @ObjCMethod("initWithSession:connectionOptions:")
    func initialize(session: UISceneSession, connectionOptions options: UISceneConnectionOptions) -> Self {
        state.session = session
        return self
    }

    @ObjCMethod("session") func session() -> UISceneSession? { state.session }
    @ObjCMethod("delegate") func delegate() -> NSObject? { state.delegate }
    @ObjCMethod("setDelegate:") func setDelegate(_ delegate: NSObject?) { state.delegate = delegate }
    @ObjCMethod("activationState") func activationState() -> Int { state.activationState.rawValue }
    @ObjCMethod("activationConditions")
    final func activationConditions() -> UISceneActivationConditions { state.activationConditions }
    @ObjCMethod("setActivationConditions:")
    final func setActivationConditions(_ conditions: UISceneActivationConditions) {
        state.activationConditions = conditions
    }
    @ObjCMethod("title") func title() -> String { state.title }
    @ObjCMethod("setTitle:") func setTitle(_ title: String?) { state.title = title ?? "" }

    /// The application.
    @ObjCMethod("nextResponder")
    override func nextResponder() -> NSObject? { Application.shared }

    @ObjCMethod("dealloc")
    func dealloc() {
        Self.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: UIScene.objCClass.pointer)
    }
}

/// A Catalyst window hosts the toolbar above its UIKit content.
@ObjCClass("UITitlebar")
open class UITitlebar: NSObject {
    var toolbar: NSObject?
    private var visibility = 0
    private var style = 0
    @ObjCMethod("toolbar") func getToolbar() -> NSObject? { toolbar }
    @ObjCMethod("setToolbar:")
    func setToolbar(_ value: NSObject?) {
        toolbar = value
        if let value { loadToolbarItems(for: value) }
    }

    private func loadToolbarItems(for value: NSObject) {
        guard value.responds(to: "items") else { return }
        // Catalyst has no AppKit window attaching the toolbar. Ask for its
        // items after the scene callback so its delegate can build them.
        Updates.afterPass { [weak self] in
            guard self?.toolbar?.objcObject == value.objcObject else { return }
            _ = value.catalystToolbarItems()
        }
    }
    @ObjCMethod("titleVisibility") func titleVisibility() -> Int { visibility }
    @ObjCMethod("setTitleVisibility:") func setTitleVisibility(_ value: Int) { visibility = value }
    @ObjCMethod("toolbarStyle") func toolbarStyle() -> Int { style }
    @ObjCMethod("setToolbarStyle:") func setToolbarStyle(_ value: Int) { style = value }
}

final class WindowSceneState: ObjectState {
    /// The scene's windows, in the order made; not retained.
    var windows: [UnsafeMutableRawPointer] = []
    lazy var titlebar = UITitlebar()
    var traitObservers: [TraitObserver] = []
}

/// A scene with windows: the kind the application role uses.
@ObjCClass("UIWindowScene")
open class UIWindowScene: UIScene {
    @ObjCMethod("titlebar") final func titlebar() -> UITitlebar? {
        guard MainProgram.isMac else { return nil }
        if Display.sheetHost == nil, let cls = ObjCRuntime.registeredClassPair("NSWindow")?.cls {
            let host = NSObject(cls)
            if host.responds(to: "_perryAttachCatalystWindow:") {
                Display.sheetHost = host
                host.attachCatalystWindow(Screen.bounds)
            }
        }
        return windowSceneState.titlebar
    }

    static let windowSceneStates = StateTable<WindowSceneState>()
    var windowSceneState: WindowSceneState { UIWindowScene.windowSceneStates[objcObject] }

    static func remove(window: UnsafeMutableRawPointer, from scene: UnsafeMutableRawPointer) {
        windowSceneStates[scene].windows.removeAll { $0 == window }
    }

    @ObjCMethod("windows")
    func windows() -> NSObject { NSMutableArray.of(windowSceneState.windows.map(NSObject.init)) }

    @ObjCMethod("_isKeyWindowScene")
    final func isKeyWindowScene() -> Bool {
        guard let key = Windows.key else { return false }
        return windowSceneState.windows.contains(key)
    }

    @ObjCMethod("isFullScreen")
    final func isFullScreen() -> Bool { !Screen.isResizable }

    /// The orientation the interface is in, the screen's.
    @ObjCMethod("interfaceOrientation") func interfaceOrientation() -> Int { Screen.orientation }

    /// The limits on a resizable scene's size: none, as an iPhone's scene
    /// can't be resized.
    @ObjCMethod("sizeRestrictions") func sizeRestrictions() -> NSObject? { nil }

    /// The device's traits, in the system's appearance.
    @ObjCMethod("traitCollection") func traitCollection() -> UITraitCollection { UITraitCollection.device() }

    /// The host appearance before a view applies any style override.
    @ObjCMethod("_systemUserInterfaceStyle")
    final func systemUserInterfaceStyle() -> Int { SystemAppearance.style }

    @ObjCMethod("_registerForTraitTokenChanges:withTarget:action:")
    func registerTraitTokens(_ traits: NSObject?, target: NSObject?, action: ObjCSelector?) -> NSObject {
        let token = ObjCClass(named: "NSObject").object.newInstance()
        windowSceneState.traitObservers.append(TraitObserver(token: token, block: nil, target: target, action: action))
        return token
    }

    @ObjCMethod("unregisterForTraitChanges:")
    func unregisterTraitChanges(_ token: NSObject?) {
        windowSceneState.traitObservers.removeAll { $0.token.objcObject == token?.objcObject }
    }

    func announceTraitChange(from previous: UITraitCollection) {
        let current = traitCollection()
        guard current.traits.horizontalSizeClass != previous.traits.horizontalSizeClass ||
              current.traits.verticalSizeClass != previous.traits.verticalSizeClass else { return }
        TraitObserver.call(windowSceneState.traitObservers, for: objcObject, previous: previous)
    }

    /// The one screen, which the scene fills.
    @ObjCMethod("screen") func screen() -> UIScreen { UIScreen.mainScreen() }

    /// The scene's coordinate space, the screen's in its orientation: the
    /// key window, which fills the screen, or before there is one the
    /// screen, for its bounds.
    @ObjCMethod("coordinateSpace")
    func coordinateSpace() -> NSObject? { UIScreen.mainScreen().coordinateSpace() ?? UIScreen.mainScreen() }

    @ObjCMethod("keyWindow")
    func keyWindow() -> NSObject? {
        guard let key = Windows.key, windowSceneState.windows.contains(key) else { return nil }
        return NSObject(key)
    }

    /// The scene's size and orientation: the screen's, which it fills.
    @ObjCMethod("effectiveGeometry")
    func effectiveGeometry() -> UIWindowSceneGeometry {
        let geometry = UIWindowSceneGeometry.objCClass.object.newInstance().unsafeCast(to: UIWindowSceneGeometry.self)
        geometry.state.scene = objcObject
        return geometry
    }

    /// The scene's status bar, which is the application's.
    @ObjCMethod("statusBarManager")
    func statusBarManager() -> UIStatusBarManager {
        UIStatusBarManager.objCClass.object.newInstance().unsafeCast(to: UIStatusBarManager.self)
    }

    /// Asks for another size or orientation, which the screen doesn't
    /// change to here.
    @ObjCMethod("requestGeometryUpdateWithPreferences:errorHandler:")
    func requestGeometryUpdate(preferences: NSObject?, errorHandler: ObjCBlock?) {}

    @ObjCMethod("dealloc")
    override func dealloc() {
        UIWindowScene.windowSceneStates.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: UIWindowScene.objCClass.pointer)
    }
}

final class SceneGeometryState: ObjectState {
    /// The scene whose geometry this is; not retained.
    var scene: UnsafeMutableRawPointer?
}

/// A window scene's geometry, as UIWindowScene.effectiveGeometry gives it.
@ObjCClass("UIWindowSceneGeometry")
open class UIWindowSceneGeometry: NSObject {
    static let states = StateTable<SceneGeometryState>()
    var state: SceneGeometryState { UIWindowSceneGeometry.states[objcObject] }

    @ObjCMethod("dealloc")
    func dealloc() {
        UIWindowSceneGeometry.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: UIWindowSceneGeometry.objCClass.pointer)
    }

    @ObjCMethod("interfaceOrientation") func interfaceOrientation() -> Int { Screen.orientation }
    @ObjCMethod("coordinateSpace") func coordinateSpace() -> NSObject? { UIScreen.mainScreen().coordinateSpace() }
    @ObjCMethod("systemFrame") func systemFrame() -> CGRect { Screen.bounds }
    /// UIWindowSceneResizingRestrictions: unspecified 0.
    @ObjCMethod("resizingRestrictions") func resizingRestrictions() -> Int { 0 }
    @ObjCMethod("isInteractivelyResizing") func isInteractivelyResizing() -> Bool { false }
    @ObjCMethod("copyWithZone:") func copy(zone: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer { ObjCRuntime.retain(objcObject)! }
}

/// A window scene's status bar: the one the application has.
@ObjCClass("UIStatusBarManager")
open class UIStatusBarManager: NSObject {
    @ObjCMethod("statusBarFrame")
    func statusBarFrame() -> CGRect {
        CGRect(x: 0, y: 0, width: Screen.bounds.width, height: Application.statusBarHidden ? 0 : Screen.safeAreaInsets.top)
    }
    @ObjCMethod("isStatusBarHidden") func isStatusBarHidden() -> Bool { Application.statusBarHidden }
    @ObjCMethod("statusBarStyle") func statusBarStyle() -> Int { Application.statusBarStyle }
}

/// UIScene's initializer as a message, so a subclass's runs.
extension NSObject {
    @ObjCMethod("initWithSession:connectionOptions:")
    func initializeScene(session: UISceneSession, options: UISceneConnectionOptions) -> NSObject
}

/// A scene's delegate: its lifecycle.
@ObjCProtocol("UISceneDelegate")
protocol UISceneDelegate {
    @ObjCOptional("scene:willConnectToSession:options:")
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UISceneConnectionOptions)

    @ObjCOptional("sceneDidDisconnect:")
    func sceneDidDisconnect(_ scene: UIScene)

    @ObjCOptional("sceneDidBecomeActive:")
    func sceneDidBecomeActive(_ scene: UIScene)

    @ObjCOptional("sceneWillResignActive:")
    func sceneWillResignActive(_ scene: UIScene)

    @ObjCOptional("sceneWillEnterForeground:")
    func sceneWillEnterForeground(_ scene: UIScene)

    @ObjCOptional("sceneDidEnterBackground:")
    func sceneDidEnterBackground(_ scene: UIScene)
}

/// A window scene's delegate, which may hold the scene's window.
@ObjCProtocol("UIWindowSceneDelegate")
protocol UIWindowSceneDelegate: UISceneDelegate {
    @ObjCOptional("window")
    func window() -> UIWindow?

    @ObjCOptional("setWindow:")
    func setWindow(_ window: UIWindow?)
}

extension NSObject {
    @ObjCMethod("items") func catalystToolbarItems() -> NSObject?
}

import PerryInterface
import PerryObjCInterop

func providerWillStart(_ info: perry_startup_info) -> Bool {
    guard info.version >= 2, let lookup = info.lookup_symbol else { return false }
    return ObjCRuntime.load { name in
        name.withCString { lookup("/usr/lib/libobjc.A.dylib", $0) }
    }
}

@ObjCConstants
enum PaneConstants {
    static let NSPrefPaneHelpMenuInfoPListKey = "NSPrefPaneHelpAnchors"
    static let NSPrefPaneHelpMenuTitleKey = "title"
    static let NSPrefPaneHelpMenuAnchorKey = "anchor"
    static let NSPreferencePaneDoUnselectNotification = "NSPreferencePaneDoUnselectNotification"
    static let NSPreferencePaneCancelUnselectNotification = "NSPreferencePaneCancelUnselectNotification"
    static let NSPreferencePaneSwitchToPaneNotification = "NSPreferencePaneSwitchToPaneNotification"
    static let NSPreferencePaneUpdateHelpMenuNotification = "NSPreferencePaneUpdateHelpMenuNotification"
}

@ObjCWrapper("NSNotificationCenter")
class NSNotificationCenter: NSObject {
    @ObjCClassMethod("defaultCenter") static func defaultCenter() -> NSNotificationCenter
    @ObjCMethod("postNotificationName:object:") func post(name: String, object: NSObject?)
}

/// Programmatic panes override loadMainView, install their view and then
/// send mainViewDidLoad. The host keeps the pane across selection changes.
@ObjCClass("NSPreferencePane")
open class NSPreferencePane: NSObject {
    private var paneBundle: NSObject?
    private var view: NSObject?
    private var initial: NSObject?
    private var first: NSObject?
    private var last: NSObject?
    private var selected = false

    @ObjCMethod("initWithBundle:")
    public required init(bundle: NSObject?) {
        super.init()
        paneBundle = bundle
    }

    @ObjCMethod("bundle") func bundle() -> NSObject? { paneBundle }
    @ObjCMethod("mainView") func mainView() -> NSObject? { view }
    @ObjCMethod("setMainView:") func setMainView(_ value: NSObject?) { view = value }
    @ObjCMethod("loadMainView") func loadMainView() -> NSObject? { view }
    @ObjCMethod("mainViewDidLoad") func mainViewDidLoad() {}

    @ObjCMethod("initialKeyView") func initialKeyView() -> NSObject? { initial }
    @ObjCMethod("setInitialKeyView:") func setInitialKeyView(_ value: NSObject?) { initial = value }
    @ObjCMethod("firstKeyView") func firstKeyView() -> NSObject? { first }
    @ObjCMethod("setFirstKeyView:") func setFirstKeyView(_ value: NSObject?) { first = value }
    @ObjCMethod("lastKeyView") func lastKeyView() -> NSObject? { last }
    @ObjCMethod("setLastKeyView:") func setLastKeyView(_ value: NSObject?) { last = value }

    @ObjCMethod("willSelect") func willSelect() {}
    @ObjCMethod("didSelect") func didSelect() { selected = true }
    @ObjCMethod("isSelected") func isSelected() -> Bool { selected }
    @ObjCMethod("autoSaveTextFields") func autoSaveTextFields() -> Bool { true }
    @ObjCMethod("shouldUnselect") func shouldUnselect() -> UInt { 1 } // NSUnselectNow
    @ObjCMethod("willUnselect") func willUnselect() {}
    @ObjCMethod("didUnselect") func didUnselect() { selected = false }

    @ObjCMethod("replyToShouldUnselect:")
    func replyToShouldUnselect(_ allow: Bool) {
        let name = allow ? PaneConstants.NSPreferencePaneDoUnselectNotification
                         : PaneConstants.NSPreferencePaneCancelUnselectNotification
        NSNotificationCenter.defaultCenter().post(name: name, object: self)
    }
}

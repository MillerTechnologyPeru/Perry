import CPerryGeometry
import PerryObjCInterop

/// NSAccessibilityRemoteUIElement: AppKit's private stand-in for another
/// process's accessibility elements, by which Chromium joins its renderers'
/// trees to its windows'. There is no accessibility server here to carry
/// them, so there are no tokens: a process registered is noted and nothing
/// more, a remote element has no attributes and is ignored, and the
/// elements it is given are kept for their getters.
@ObjCClass("NSAccessibilityRemoteUIElement")
open class NSAccessibilityRemoteUIElement: NSObject {
    nonisolated(unsafe) static var remoteUIApp = false
    var windowElement: NSObject?
    var topLevelElement: NSObject?
    var presenter: NSObject?

    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCMethod("initWithRemoteToken:")
    public required init(remoteToken: NSObject?) { super.init() }

    @ObjCClassMethod("setRemoteUIApp:") static func setRemoteUIApp(_ value: Bool) { remoteUIApp = value }
    @ObjCClassMethod("isRemoteUIApp") static func isRemoteUIApp() -> Bool { remoteUIApp }
    @ObjCClassMethod("registerRemoteUIProcessIdentifier:") static func registerRemoteUIProcess(_ pid: Int32) {}
    @ObjCClassMethod("unregisterRemoteUIProcessIdentifier:") static func unregisterRemoteUIProcess(_ pid: Int32) {}
    @ObjCClassMethod("remoteTokenForLocalUIElement:") static func remoteToken(forLocalUIElement element: NSObject?) -> NSObject? { nil }

    @ObjCMethod("processIdentifier") func processIdentifier() -> Int32 { 0 }
    @ObjCMethod("windowUIElement") func windowUIElement() -> NSObject? { windowElement }
    @ObjCMethod("setWindowUIElement:") func setWindowUIElement(_ element: NSObject?) { windowElement = element }
    @ObjCMethod("topLevelUIElement") func topLevelUIElement() -> NSObject? { topLevelElement }
    @ObjCMethod("setTopLevelUIElement:") func setTopLevelUIElement(_ element: NSObject?) { topLevelElement = element }
    @ObjCMethod("presenterView") func presenterView() -> NSObject? { presenter }
    @ObjCMethod("setPresenterView:") func setPresenterView(_ view: NSObject?) { presenter = view }

    @ObjCMethod("accessibilityAttributeNames") func remoteAttributeNames() -> NSObject { NSMutableArray.empty() }
    @ObjCMethod("accessibilityAttributeValue:") func remoteAttributeValue(_ attribute: String?) -> NSObject? { nil }
    @ObjCMethod("accessibilityIsAttributeSettable:") func remoteIsAttributeSettable(_ attribute: String?) -> Bool { false }
    @ObjCMethod("accessibilityIsIgnored") func remoteIsIgnored() -> Bool { true }
    @ObjCMethod("accessibilityHitTest:") func remoteHitTest(_ point: CGPoint) -> NSObject? { nil }
    @ObjCMethod("accessibilityFocusedUIElement") func remoteFocusedUIElement() -> NSObject? { nil }
}

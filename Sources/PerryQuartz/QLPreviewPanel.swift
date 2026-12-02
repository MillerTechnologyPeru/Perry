import Glibc
import PerryObjCInterop

// QLPreviewPanel: Quick Look's panel, one for the app. An app shows it with
// -makeKeyAndOrderFront:; the panel asks the key window's responders, the
// window, its delegate and controller, then the app and its delegate, for
// one that accepts control (-acceptsPreviewPanelControl:), tells it so
// (-beginPreviewPanelControl:, where it sets the panel's data source and
// delegate), and asks the data source for its items: how many, then the one
// at the current index. Closing the panel tells the controller
// (-endPreviewPanelControl:) and clears the data source and delegate. The
// panel is a floating panel; the item is not drawn here, as Linux has no
// Quick Look generators.

final class PreviewPanelState {
    /// The data source and delegate, not retained, as the panel does not.
    var dataSource: UnsafeMutableRawPointer?
    var delegate: UnsafeMutableRawPointer?
    var controller: NSObject?
    var index = 0
    var item: NSObject?
    var displayState: NSObject?
    var forcedContentType: String?
    var open = false
    var transient = false
    var focusMode: Int32 = 0

    deinit {
        if let controller { ObjCRuntime.release(controller.objcObject) }
        if let item { ObjCRuntime.release(item.objcObject) }
        if let displayState { ObjCRuntime.release(displayState.objcObject) }
    }
}

/// Swift state per panel, as the panel's class has no stored state.
final class PreviewPanelStates: @unchecked Sendable {
    static let shared = PreviewPanelStates()
    private var mutex = pthread_mutex_t()
    private var states: [UnsafeMutableRawPointer: PreviewPanelState] = [:]

    private init() { pthread_mutex_init(&mutex, nil) }

    subscript(object: UnsafeMutableRawPointer) -> PreviewPanelState {
        pthread_mutex_lock(&mutex)
        defer { pthread_mutex_unlock(&mutex) }
        if let state = states[object] { return state }
        let state = PreviewPanelState()
        states[object] = state
        return state
    }

    func remove(_ object: UnsafeMutableRawPointer) {
        pthread_mutex_lock(&mutex)
        let state = states.removeValue(forKey: object)
        pthread_mutex_unlock(&mutex)
        _ = state
    }
}

extension ObjCClass {
    var object: NSObject { NSObject(pointer) }
}

extension NSObject {
    @ObjCMethod("alloc") func allocated() -> NSObject
    @ObjCMethod("init") func initialized() -> NSObject
}

enum SharedPreviewPanel {
    nonisolated(unsafe) static var panel: UnsafeMutableRawPointer?
}

@ObjCClass("QLPreviewPanel")
class QLPreviewPanel: NSPanel {
    var state: PreviewPanelState { PreviewPanelStates.shared[objcObject] }

    @ObjCMethod("dealloc")
    func dealloc() {
        if SharedPreviewPanel.panel == objcObject { SharedPreviewPanel.panel = nil }
        PreviewPanelStates.shared.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: QLPreviewPanel.objCClass.pointer)
    }

    // MARK: The shared panel

    @ObjCClassMethod("sharedPreviewPanel")
    static func sharedPreviewPanel(_ cls: ObjCClass) -> QLPreviewPanel {
        if let panel = SharedPreviewPanel.panel { return NSObject(objCArgument: panel).unsafeCast(to: QLPreviewPanel.self) }
        let panel = cls.object.allocated().initialized().unsafeCast(to: QLPreviewPanel.self)
        // The panel is kept for the app's life, as a Mac's is.
        SharedPreviewPanel.panel = panel.objcObject
        return panel
    }

    @ObjCClassMethod("newPreviewPanel") static func newPreviewPanel(_ cls: ObjCClass) -> QLPreviewPanel { sharedPreviewPanel(cls) }
    @ObjCClassMethod("sharedPreviewPanelExists") static func sharedPreviewPanelExists(_ cls: ObjCClass) -> Bool { SharedPreviewPanel.panel != nil }
    @ObjCClassMethod("sharedPreviewPanelIsControlledByApplication")
    static func sharedPreviewPanelIsControlledByApplication(_ cls: ObjCClass) -> Bool { true }

    // MARK: Data source, delegate and items

    @ObjCMethod("dataSource") func dataSource() -> NSObject? { state.dataSource.map { NSObject(objCArgument: $0) } }
    @ObjCMethod("setDataSource:") func setDataSource(_ dataSource: NSObject?) { state.dataSource = dataSource?.objcObject }
    @ObjCMethod("delegate") func delegate() -> NSObject? { state.delegate.map { NSObject(objCArgument: $0) } }
    @ObjCMethod("setDelegate:") func setDelegate(_ delegate: NSObject?) { state.delegate = delegate?.objcObject }

    @ObjCMethod("currentPreviewItemIndex") func currentPreviewItemIndex() -> Int { state.index }
    @ObjCMethod("setCurrentPreviewItemIndex:")
    func setCurrentPreviewItemIndex(_ index: Int) {
        state.index = index
        refreshItem()
    }
    @ObjCMethod("currentPreviewItem") func currentPreviewItem() -> NSObject? { state.item }
    @ObjCMethod("refreshCurrentPreviewItem") func refreshCurrentPreviewItem() { refreshItem() }
    @ObjCMethod("reloadData") func reloadData() { refreshItem() }
    @ObjCMethod("reloadDataPreservingDisplayState:") func reloadData(preservingDisplayState: Bool) { refreshItem() }

    @ObjCMethod("displayState") func displayState() -> NSObject? { state.displayState }
    @ObjCMethod("setDisplayState:")
    func setDisplayState(_ displayState: NSObject?) {
        let old = state.displayState
        state.displayState = displayState.map { NSObject(ObjCRuntime.retain($0.objcObject)!) }
        if let old { ObjCRuntime.release(old.objcObject) }
    }
    @ObjCMethod("forcedContentTypeUTI") func forcedContentTypeUTI() -> String? { state.forcedContentType }
    @ObjCMethod("setForcedContentTypeUTI:") func setForcedContentTypeUTI(_ uti: String?) { state.forcedContentType = uti }
    @ObjCMethod("focusMode") func focusMode() -> Int32 { state.focusMode }
    @ObjCMethod("setFocusMode:") func setFocusMode(_ mode: Int32) { state.focusMode = mode }
    @ObjCMethod("isTransient") func isTransient() -> Bool { state.transient }
    @ObjCMethod("setTransient:") func setTransient(_ transient: Bool) { state.transient = transient }

    /// The data source's item at the current index (retained); none when it has
    /// no data source, or fewer items than the index.
    private func refreshItem() {
        var item: NSObject?
        if let source = state.dataSource.map({ NSObject(objCArgument: $0) }), Send.responds(source, "numberOfPreviewItemsInPreviewPanel:") {
            let count = Send.integer(source, "numberOfPreviewItemsInPreviewPanel:", self)
            if state.index >= 0, state.index < count, Send.responds(source, "previewPanel:previewItemAtIndex:") {
                item = Send.object(source, "previewPanel:previewItemAtIndex:", self, state.index).map { NSObject(ObjCRuntime.retain($0)!) }
            }
        }
        let old = state.item
        state.item = item
        if let old { ObjCRuntime.release(old.objcObject) }
    }

    // MARK: Control

    @ObjCMethod("isOpen") func isOpen() -> Bool { state.open }

    @ObjCMethod("makeKeyAndOrderFront:")
    func makeKeyAndOrderFront(_ sender: NSObject?) {
        if !state.open { takeControl() }
        setLevel(3)
        Send.superVoid(objcObject, "makeKeyAndOrderFront:", sender, definedOn: QLPreviewPanel.objCClass)
        state.open = true
    }

    @ObjCMethod("orderFront:")
    func orderFront(_ sender: NSObject?) {
        if !state.open { takeControl() }
        setLevel(3)
        Send.superVoid(objcObject, "orderFront:", sender, definedOn: QLPreviewPanel.objCClass)
        state.open = true
    }

    /// Hides the panel; the controller is told, and the panel forgets its
    /// data source and delegate. The panel stays, to be shown again.
    @ObjCMethod("close")
    func close() {
        releaseControl()
        orderOut(nil)
    }

    @ObjCMethod("closePanel") func closePanel() { close() }

    /// The first of the responders that accepts control of the panel.
    private func takeControl() {
        for candidate in QLPreviewPanel.candidates() where Send.responds(candidate, "acceptsPreviewPanelControl:") {
            guard Send.bool(candidate, "acceptsPreviewPanelControl:", self) else { continue }
            if let old = state.controller, old.objcObject != candidate.objcObject { releaseControl() }
            state.controller = NSObject(ObjCRuntime.retain(candidate.objcObject)!)
            if Send.responds(candidate, "beginPreviewPanelControl:") { Send.void(candidate, "beginPreviewPanelControl:", self) }
            break
        }
        refreshItem()
    }

    private func releaseControl() {
        state.open = false
        if let controller = state.controller {
            state.controller = nil
            if Send.responds(controller, "endPreviewPanelControl:") { Send.void(controller, "endPreviewPanelControl:", self) }
            ObjCRuntime.release(controller.objcObject)
        }
        state.dataSource = nil
        state.delegate = nil
        let old = state.item
        state.item = nil
        if let old { ObjCRuntime.release(old.objcObject) }
    }

    /// The objects that may control the panel, in order: the key window's
    /// responders from its first responder, the window, its delegate and
    /// window controller, then the app and its delegate.
    private static func candidates() -> [NSObject] {
        var found: [NSObject] = []
        let application = NSApplication.shared()
        if let window = application.keyWindow() {
            var responder = window.firstResponder()
            while let current = responder, !found.contains(where: { $0.objcObject == current.objcObject }) {
                found.append(current)
                responder = current.nextResponder()
            }
            found.append(window)
            if let delegate = window.windowDelegate() { found.append(delegate) }
            if let controller = window.windowController() { found.append(controller) }
        }
        found.append(application)
        if let delegate = application.appDelegate() { found.append(delegate) }
        return found
    }
}

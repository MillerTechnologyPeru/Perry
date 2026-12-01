import PerryObjCInterop

// SecurityInterface's certificate panels, which are AppKit panels: the
// certificate viewer and the trust panel that asks the user whether to
// trust a certificate. Neither has its views here, so neither is shown: the
// viewer ends as when the user closes it (NSModalResponseOK), and the trust
// panel as when the user doesn't choose to trust (NSModalResponseCancel),
// which leaves the trust as it was. A sheet's modal delegate hears so at
// once, on the main queue.

private let modalResponseOK = 1, modalResponseCancel = 0

@ObjCClass("SFCertificatePanel")
open class SFCertificatePanel: NSObject {
    nonisolated(unsafe) private static var shared: SFCertificatePanel?

    var policies: NSObject?
    var showsHelp = false
    var helpAnchor: String?
    var defaultButtonTitle: String?
    var alternateButtonTitle: String?

    @ObjCMethod("init")
    public required override init() { super.init() }

    /// What closing the panel answers.
    var response: Int { modalResponseOK }

    @ObjCClassMethod("sharedCertificatePanel")
    static func sharedCertificatePanel(_ cls: ObjCClass) -> NSObject {
        if let shared { return shared }
        let panel = SFCertificatePanel()
        shared = panel
        return panel
    }

    /// Calls the delegate's (panel, returnCode, contextInfo) selector, as a
    /// sheet that has ended does.
    func end(_ delegate: NSObject?, _ selector: ObjCSelector?, _ contextInfo: UnsafeMutableRawPointer?) {
        appKitWarning("\(String(describing: type(of: self))): no certificate panel here; not shown")
        guard let delegate, let selector else { return }
        let response = self.response
        Dispatch.onMain {
            typealias DidEnd = @convention(c) (UnsafeMutableRawPointer?, UnsafeRawPointer, UnsafeMutableRawPointer?, Int, UnsafeMutableRawPointer?) -> Void
            withExtendedLifetime((delegate, self)) {
                unsafeBitCast(ObjCRuntime.msgSend, to: DidEnd.self)(delegate.objcObject, selector.pointer, self.objcObject, response, contextInfo)
            }
        }
    }

    @ObjCMethod("runModalForCertificates:showGroup:")
    func runModal(forCertificates certificates: NSObject?, showGroup: Bool) -> Int {
        appKitWarning("SFCertificatePanel: no certificate panel here; not shown")
        return response
    }

    @ObjCMethod("runModalForTrust:showGroup:")
    func runModal(forTrust trust: UnsafeMutableRawPointer?, showGroup: Bool) -> Int { runModal(forCertificates: nil, showGroup: showGroup) }

    @ObjCMethod("beginSheetForWindow:modalDelegate:didEndSelector:contextInfo:certificates:showGroup:")
    func beginSheet(for window: NSObject?, modalDelegate: NSObject?, didEndSelector: ObjCSelector?, contextInfo: UnsafeMutableRawPointer?,
                    certificates: NSObject?, showGroup: Bool) {
        end(modalDelegate, didEndSelector, contextInfo)
    }

    @ObjCMethod("beginSheetForWindow:modalDelegate:didEndSelector:contextInfo:trust:showGroup:")
    func beginSheet(for window: NSObject?, modalDelegate: NSObject?, didEndSelector: ObjCSelector?, contextInfo: UnsafeMutableRawPointer?,
                    trust: UnsafeMutableRawPointer?, showGroup: Bool) {
        end(modalDelegate, didEndSelector, contextInfo)
    }

    @ObjCMethod("setPolicies:") func setPolicies(_ value: NSObject?) { policies = value }
    @ObjCMethod("policies") func panelPolicies() -> NSObject? { policies }
    @ObjCMethod("setShowsHelp:") func setShowsHelp(_ value: Bool) { showsHelp = value }
    @ObjCMethod("showsHelp") func panelShowsHelp() -> Bool { showsHelp }
    @ObjCMethod("setHelpAnchor:") func setHelpAnchor(_ value: String?) { helpAnchor = value }
    @ObjCMethod("helpAnchor") func panelHelpAnchor() -> String? { helpAnchor }
    @ObjCMethod("setDefaultButtonTitle:") func setDefaultButtonTitle(_ value: String?) { defaultButtonTitle = value }
    @ObjCMethod("setAlternateButtonTitle:") func setAlternateButtonTitle(_ value: String?) { alternateButtonTitle = value }
    @ObjCMethod("certificateView") func certificateView() -> NSObject? { nil }
}

@ObjCClass("SFCertificateTrustPanel")
open class SFCertificateTrustPanel: SFCertificatePanel {
    nonisolated(unsafe) private static var sharedTrust: SFCertificateTrustPanel?

    var informativeText: String?

    @ObjCMethod("init")
    public required init() { super.init() }

    override var response: Int { modalResponseCancel }

    @ObjCClassMethod("sharedCertificateTrustPanel")
    static func sharedCertificateTrustPanel(_ cls: ObjCClass) -> NSObject {
        if let sharedTrust { return sharedTrust }
        let panel = SFCertificateTrustPanel()
        sharedTrust = panel
        return panel
    }

    @ObjCMethod("runModalForTrust:message:")
    func runModal(forTrust trust: UnsafeMutableRawPointer?, message: String?) -> Int {
        appKitWarning("SFCertificateTrustPanel: no certificate panel here; not shown")
        return response
    }

    @ObjCMethod("beginSheetForWindow:modalDelegate:didEndSelector:contextInfo:trust:message:")
    func beginSheet(for window: NSObject?, modalDelegate: NSObject?, didEndSelector: ObjCSelector?, contextInfo: UnsafeMutableRawPointer?,
                    trust: UnsafeMutableRawPointer?, message: String?) {
        end(modalDelegate, didEndSelector, contextInfo)
    }

    @ObjCMethod("setInformativeText:") func setInformativeText(_ value: String?) { informativeText = value }
    @ObjCMethod("informativeText") func panelInformativeText() -> String? { informativeText }
}

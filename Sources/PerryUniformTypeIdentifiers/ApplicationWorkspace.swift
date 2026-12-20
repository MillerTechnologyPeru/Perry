import Glibc
import PerryObjCInterop

// Launch Services' private workspace, through which SwiftUI's OpenURLAction
// opens URLs. An iOS app's URLs go to UIKit's -[UIApplication openURL:],
// which opens the app's own schemes in the app and web pages in the
// desktop's browser. Without UIKit, no app is installed to open a URL here,
// as this provider's Launch Services says: the open fails with
// kLSApplicationNotFoundErr.

@ObjCClass("_LSOpenConfiguration")
open class _LSOpenConfiguration: NSObject {
    var sensitive = false
    var allowURLOverrides = false
    var ignoreOpenStrategy = false
    var ignoreAppLinkEnabledProperty = false
    var includeAppLinksForCallingApplication = false
    var shouldSetHandlerOnDocumentOpen = false
    var useOneTapOpenBehavior = false
    var frontBoardOptions: NSObject?
    var referrerURL: NSObject?
    var clickAttribution: NSObject?
    var pasteSharingToken: NSObject?
    var targetConnectionEndpoint: NSObject?

    @ObjCMethod("init") public required override init() { super.init() }
    @ObjCClassMethod("supportsSecureCoding") static func supportsSecureCoding() -> Bool { true }

    @ObjCMethod("isSensitive") func isSensitive() -> Bool { sensitive }
    @ObjCMethod("setSensitive:") func setSensitive(_ value: Bool) { sensitive = value }
    @ObjCMethod("allowURLOverrides") func getAllowURLOverrides() -> Bool { allowURLOverrides }
    @ObjCMethod("setAllowURLOverrides:") func setAllowURLOverrides(_ value: Bool) { allowURLOverrides = value }
    @ObjCMethod("ignoreOpenStrategy") func getIgnoreOpenStrategy() -> Bool { ignoreOpenStrategy }
    @ObjCMethod("setIgnoreOpenStrategy:") func setIgnoreOpenStrategy(_ value: Bool) { ignoreOpenStrategy = value }
    @ObjCMethod("ignoreAppLinkEnabledProperty") func getIgnoreAppLinkEnabledProperty() -> Bool { ignoreAppLinkEnabledProperty }
    @ObjCMethod("setIgnoreAppLinkEnabledProperty:") func setIgnoreAppLinkEnabledProperty(_ value: Bool) { ignoreAppLinkEnabledProperty = value }
    @ObjCMethod("includeAppLinksForCallingApplication") func getIncludeAppLinks() -> Bool { includeAppLinksForCallingApplication }
    @ObjCMethod("setIncludeAppLinksForCallingApplication:")
    func setIncludeAppLinks(_ value: Bool) { includeAppLinksForCallingApplication = value }
    @ObjCMethod("shouldSetHandlerOnDocumentOpen") func getShouldSetHandler() -> Bool { shouldSetHandlerOnDocumentOpen }
    @ObjCMethod("setShouldSetHandlerOnDocumentOpen:") func setShouldSetHandler(_ value: Bool) { shouldSetHandlerOnDocumentOpen = value }
    @ObjCMethod("useOneTapOpenBehavior") func getUseOneTapOpenBehavior() -> Bool { useOneTapOpenBehavior }
    @ObjCMethod("setUseOneTapOpenBehavior:") func setUseOneTapOpenBehavior(_ value: Bool) { useOneTapOpenBehavior = value }
    @ObjCMethod("frontBoardOptions") func getFrontBoardOptions() -> NSObject? { frontBoardOptions }
    @ObjCMethod("setFrontBoardOptions:") func setFrontBoardOptions(_ value: NSObject?) { frontBoardOptions = value }
    @ObjCMethod("referrerURL") func getReferrerURL() -> NSObject? { referrerURL }
    @ObjCMethod("setReferrerURL:") func setReferrerURL(_ value: NSObject?) { referrerURL = value }
    @ObjCMethod("clickAttribution") func getClickAttribution() -> NSObject? { clickAttribution }
    @ObjCMethod("setClickAttribution:") func setClickAttribution(_ value: NSObject?) { clickAttribution = value }
    @ObjCMethod("pasteSharingToken") func getPasteSharingToken() -> NSObject? { pasteSharingToken }
    @ObjCMethod("setPasteSharingToken:") func setPasteSharingToken(_ value: NSObject?) { pasteSharingToken = value }
    @ObjCMethod("targetConnectionEndpoint") func getTargetConnectionEndpoint() -> NSObject? { targetConnectionEndpoint }
    @ObjCMethod("setTargetConnectionEndpoint:") func setTargetConnectionEndpoint(_ value: NSObject?) { targetConnectionEndpoint = value }
}

extension NSObject {
    @ObjCMethod("mainBundle") func sendMainBundle() -> NSObject?
    @ObjCMethod("bundleIdentifier") func sendBundleIdentifier() -> String?
    @ObjCMethod("sharedApplication") func sendSharedApplication() -> NSObject?
    @ObjCMethod("openURL:") func sendOpenURL(_ url: NSObject?) -> Bool
    @ObjCMethod("errorWithDomain:code:userInfo:")
    func sendErrorWithDomain(_ domain: String, code: Int, userInfo: NSObject?) -> NSObject
}

@ObjCClass("LSApplicationWorkspace")
open class LSApplicationWorkspace: NSObject {
    @ObjCMethod("init") public required override init() { super.init() }

    nonisolated(unsafe) static let shared = LSApplicationWorkspace()

    @ObjCClassMethod("defaultWorkspace") static func defaultWorkspace() -> LSApplicationWorkspace { shared }

    // The workspace can identify the app running in this Perry process.
    // Other bundle identifiers have no installed application registration.
    @ObjCMethod("applicationIsInstalled:")
    func applicationIsInstalled(_ identifier: String?) -> Bool {
        guard let identifier, let cls = ObjCRuntime.functions.getClass("NSBundle") else { return false }
        return NSObject(cls).sendMainBundle()?.sendBundleIdentifier() == identifier
    }

    /// Opens the URL through UIKit when the app has it; calls the completion
    /// handler (NSDictionary *result, NSError *error) with no result, and an
    /// error when nothing opened it.
    @ObjCMethod("openURL:configuration:completionHandler:")
    func open(_ url: NSObject?, configuration: NSObject?, completionHandler: ObjCBlock?) {
        var opened = false
        if let url, let cls = ObjCRuntime.functions.getClass("UIApplication"), let application = NSObject(cls).sendSharedApplication() {
            opened = application.sendOpenURL(url)
        }
        guard let completionHandler else { return }
        // kLSApplicationNotFoundErr.
        let error = opened ? nil : NSObject(ObjCRuntime.classObject("NSError")).sendErrorWithDomain("NSOSStatusErrorDomain", code: -10814, userInfo: nil)
        typealias Invoke = @convention(c) (UnsafeMutableRawPointer, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> Void
        completionHandler.function(as: Invoke.self)(completionHandler.object, nil, error?.objcObject)
    }
}

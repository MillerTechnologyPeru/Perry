import Foundation

extension WKWebView {
    /// Forward the Swift API to WebKit's swift_private Objective-C method.
    @MainActor
    public func find(_ string: String, configuration: WKFindConfiguration = WKFindConfiguration(),
                     completionHandler: @escaping (WKFindResult) -> Void) {
        __find(string, with: configuration, completionHandler: completionHandler)
    }
}

import Foundation

extension WKWebView {
    @available(macOS 11.0, *)
    @MainActor
    public func createPDF(configuration: WKPDFConfiguration = WKPDFConfiguration(),
                          completionHandler: @escaping (Result<Data, Error>) -> Void) {
        __createPDF(with: configuration) { data, error in
            if let error {
                completionHandler(.failure(error))
            } else if let data {
                completionHandler(.success(data))
            } else {
                completionHandler(.failure(CocoaError(.fileWriteUnknown)))
            }
        }
    }
}

import AppKit
import Foundation

// File promise providers: their types, options and property lists. Values
// were read back from the system's own AppKit on macOS 27.0.1 with the same
// calls.

private final class FilePromiseNamer: NSObject, NSFilePromiseProviderDelegate {
    func filePromiseProvider(_ filePromiseProvider: NSFilePromiseProvider, fileNameForType fileType: String) -> String { "name.txt" }
    func filePromiseProvider(_ filePromiseProvider: NSFilePromiseProvider, writePromiseTo url: URL, completionHandler: @escaping (Error?) -> Void) {
        completionHandler(nil)
    }
}

func runFilePromiseTests() {
    let plain = NSFilePromiseProvider()
    check(plain.fileType == "" && plain.delegate == nil && plain.userInfo == nil, "a plain provider has an empty type and no delegate")
    let namer = FilePromiseNamer()
    let provider = NSFilePromiseProvider(fileType: "public.plain-text", delegate: namer)
    check(provider.fileType == "public.plain-text" && provider.delegate === namer, "the type and delegate are kept")
    provider.userInfo = "kept"
    check(provider.userInfo as? String == "kept", "the user info is kept")
    let pasteboard = NSPasteboard.general
    let types = provider.writableTypes(for: pasteboard).map(\.rawValue)
    check(types == ["com.apple.NSFilePromiseItemMetaData", "com.apple.pasteboard.promised-file-name", "com.apple.pasteboard.promised-suggested-file-name",
                    "com.apple.pasteboard.promised-file-content-type", "com.apple.pasteboard.NSFilePromiseID"], "the promise's types: \(types)")
    let options = types.map { provider.writingOptions(forType: NSPasteboard.PasteboardType($0), pasteboard: pasteboard).rawValue }
    check(options == [0, 512, 512, 0, 0], "the names are promised: \(options)")
    func list(_ index: Int) -> Any? { provider.pasteboardPropertyList(forType: NSPasteboard.PasteboardType(types[index])) }
    check((list(0) as? [String: String]) == ["com.apple.pasteboard.promised-file-content-type": "public.plain-text"], "the details")
    check(list(1) == nil, "no file name yet")
    check(list(2) as? String == "name.txt", "the suggested name comes from the delegate")
    check(list(3) as? String == "public.plain-text", "the content type")
    check((list(4) as? Data)?.count == 8, "the promise's identity")
}

import AppKit
import CloudKit
import Foundation

// Item providers' CloudKit shares and source details, share-picker
// restrictions, preview items, and file promise receivers. The values were
// read back from the system's own AppKit on macOS 27.0.1 with the same calls.

private final class PromiseWriter: NSObject, NSFilePromiseProviderDelegate {
    var written: [URL] = []
    func filePromiseProvider(_ filePromiseProvider: NSFilePromiseProvider, fileNameForType fileType: String) -> String { "promised.txt" }
    func filePromiseProvider(_ filePromiseProvider: NSFilePromiseProvider, writePromiseTo url: URL, completionHandler: @escaping (Error?) -> Void) {
        written.append(url)
        completionHandler(nil)
    }
}

private typealias Restriction = NSSharingServicePicker.CollaborationModeRestriction

/// The restriction's values, in declaration order.
private func values(_ r: Restriction) -> [String] {
    ["\(r.disabledMode.rawValue)", r.alertTitle ?? "-", r.alertMessage ?? "-", r.alertDismissButtonTitle ?? "-",
     r.alertRecoverySuggestionButtonTitle ?? "-", r.alertRecoverySuggestionButtonLaunchURL?.absoluteString ?? "-"]
}

func runSharingServicesTests() {
    // Item providers.
    let empty = NSItemProvider()
    check(empty.sourceFrame == .zero && empty.containerFrame == .zero && empty.preferredPresentationSize == .zero, "no source details")
    var prepared = false
    empty.registerCloudKitShare { completion in prepared = true; completion(nil, nil, nil) }
    check(empty.registeredTypeIdentifiers == ["com.apple.cloudkitshare.pre"], "the share's type: \(empty.registeredTypeIdentifiers)")
    var loaded: Data?
    let done = DispatchSemaphore(value: 0)
    _ = empty.loadDataRepresentation(forTypeIdentifier: "com.apple.cloudkitshare.pre") { data, _ in loaded = data; done.signal() }
    _ = done.wait(timeout: .now() + 5)
    check(prepared, "loading the share runs the handler")
    let archive = loaded.flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) as? [String: Any] }
    check(archive?["$archiver"] as? String == "NSKeyedArchiver" && (archive?["$objects"] as? [Any])?.count == 1, "a keyed archive of nothing")

    // Restrictions.
    let plain = Restriction(disabledMode: .collaborate)
    check(values(plain) == ["1", "-", "-", "-", "-", "-"], "a plain restriction: \(values(plain))")
    let alert = Restriction(disabledMode: .sendCopy, alertTitle: "T", alertMessage: "M")
    check(values(alert) == ["0", "T", "M", "OK", "-", "-"], "an alert dismisses with OK: \(values(alert))")
    let titled = Restriction(disabledMode: .sendCopy, alertTitle: "T", alertMessage: "M", alertDismissButtonTitle: "D")
    check(values(titled) == ["0", "T", "M", "D", "-", "-"], "a dismiss title: \(values(titled))")
    let full = Restriction(disabledMode: .collaborate, alertTitle: "T", alertMessage: "M", alertDismissButtonTitle: "D",
                           alertRecoverySuggestionButtonTitle: "S", alertRecoverySuggestionButtonLaunch: URL(string: "https://example.com")!)
    check(values(full) == ["1", "T", "M", "D", "S", "https://example.com"], "every value: \(values(full))")
    let copy = full.copy() as! Restriction
    check(copy !== full && values(copy) == values(full) && !copy.isEqual(full), "a copy has the values and is a separate object")
    check(Restriction.supportsSecureCoding, "restrictions code securely")
    for restriction in [plain, full] {
        guard let data = try? NSKeyedArchiver.archivedData(withRootObject: restriction, requiringSecureCoding: true),
              let back = try? NSKeyedUnarchiver.unarchivedObject(ofClass: Restriction.self, from: data) else {
            check(false, "restrictions archive"); continue
        }
        check(values(back) == values(restriction), "the archive keeps the values: \(values(back))")
        let top = (try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])?["$objects"] as? [Any]
        let root = top?[1] as? [String: Any]
        check(root?["allowContinueToMode"] as? Bool == false && root?["disabledMode"] as? Int == restriction.disabledMode.rawValue,
              "the archive's keys: \(root?.keys.sorted() ?? [])")
        check((root?["alertTitle"] != nil) == (restriction.alertTitle != nil), "a missing title is left out")
    }

    // Preview items.
    let image = NSImage(size: NSSize(width: 2, height: 2))
    let item = NSPreviewRepresentingActivityItem(item: "hello" as NSString, title: "Title", image: image, icon: nil)
    check(item.item as? String == "hello" && item.title == "Title", "the item and title are kept")
    check(item.imageProvider?.registeredTypeIdentifiers.contains("public.png") == true, "the image is given as an image")
    check(item.iconProvider?.registeredTypeIdentifiers == [], "a missing icon is an empty provider")
    let icon = NSItemProvider(object: image)
    let provided = NSPreviewRepresentingActivityItem(item: URL(string: "https://example.com")! as NSURL, title: nil, imageProvider: nil, iconProvider: icon)
    check(provided.title == nil && provided.imageProvider == nil && provided.iconProvider === icon, "the providers are kept as given")

    // File promise receivers.
    check(NSFilePromiseReceiver.readableDraggedTypes.count == 3 && NSFilePromiseReceiver.readableDraggedTypes.first == "com.apple.NSFilePromiseItemMetaData"
          && NSFilePromiseReceiver.readableDraggedTypes.last == "com.apple.pasteboard.promised-file-content-type"
          && NSFilePromiseReceiver.readableDraggedTypes[1].hasPrefix("dyn."), "the dragged types: \(NSFilePromiseReceiver.readableDraggedTypes)")
    let pasteboard = NSPasteboard.withUniqueName()
    check(NSFilePromiseReceiver.readableTypes(for: pasteboard).map(\.rawValue) == NSFilePromiseReceiver.readableDraggedTypes, "the readable types")
    let writer = PromiseWriter()
    let promise = NSFilePromiseProvider(fileType: "public.plain-text", delegate: writer)
    pasteboard.clearContents()
    pasteboard.writeObjects([promise])
    let receivers = pasteboard.readObjects(forClasses: [NSFilePromiseReceiver.self]) as? [NSFilePromiseReceiver] ?? []
    check(receivers.count == 1 && receivers.first?.fileTypes == ["public.plain-text"] && receivers.first?.fileNames == [],
          "one receiver of the type, no names yet: \(receivers.map(\.fileTypes))")
    pasteboard.releaseGlobally()
}

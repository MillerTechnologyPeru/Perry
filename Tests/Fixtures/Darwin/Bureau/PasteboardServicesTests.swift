import AppKit
import Foundation

// The typed file name functions, pattern and metadata detection, filtering,
// file contents and wrappers, and URLs and colors on pasteboards. The values
// were read back from the system's own AppKit on macOS 27.0.1 with the same
// calls.

/// Waits on the main run loop until the handler has been called.
private func waitFor(_ body: (@escaping () -> Void) -> Void) {
    var done = false
    body { DispatchQueue.main.async { done = true } }
    let limit = Date().addingTimeInterval(5)
    while !done && Date() < limit { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
}

/// A unique pasteboard holding the text.
private func pasteboard(with text: String) -> NSPasteboard {
    let board = NSPasteboard.withUniqueName()
    board.clearContents()
    board.setString(text, forType: .string)
    return board
}

// Detection is refined for Swift by the SDK's overlay, so the messages are
// sent through their implementations with the patterns' raw names.

private let webURL = "com.apple.appkit.pasteboard-detection-pattern.probable-web-url"
private let webSearch = "com.apple.appkit.pasteboard-detection-pattern.probable-web-search"
private let number = "com.apple.appkit.pasteboard-detection-pattern.number"
private let link = "com.apple.appkit.pasteboard-detection-pattern.dd.link"
private let phone = "com.apple.appkit.pasteboard-detection-pattern.dd.phone"
private let email = "com.apple.appkit.pasteboard-detection-pattern.dd.email"
private let contentType = "com.apple.appkit.pasteboard-metadata-type.contenttype"

private typealias DetectionHandler = @convention(block) (AnyObject?, NSError?) -> Void
private typealias Detection = @convention(c) (AnyObject, Selector, NSSet, DetectionHandler) -> Void

/// Sends a detection message and waits for its answer.
private func detect(_ receiver: AnyObject, _ selector: String, _ names: [String]) -> (AnyObject?, NSError?) {
    let sel = NSSelectorFromString(selector)
    guard let method = class_getMethodImplementation(object_getClass(receiver), sel) else { return (nil, nil) }
    var answer: (AnyObject?, NSError?) = (nil, nil)
    waitFor { done in
        let handler: DetectionHandler = { result, error in
            answer = (result, error)
            done()
        }
        unsafeBitCast(method, to: Detection.self)(receiver, sel, NSSet(array: names), handler)
    }
    return answer
}

private func patterns(in text: String) -> Set<String> {
    let found = detect(pasteboard(with: text), "detectPatternsForPatterns:completionHandler:", [webURL, webSearch, number, link, phone, email]).0
    return (found as? Set<String>) ?? []
}

func runPasteboardServicesTests() {
    // Typed file names.
    check(NSPasteboard.PasteboardType.fileNameType(forPathExtension: "txt")?.rawValue == "NSTypedFilenamesPboardType:txt", "a typed file name type")
    check(NSPasteboard.PasteboardType.fileNameType(forPathExtension: "public.plain-text")?.rawValue == "NSTypedFilenamesPboardType:public.plain-text"
          && NSPasteboard.PasteboardType.fileNameType(forPathExtension: "'TEXT'")?.rawValue == "NSTypedFilenamesPboardType:'TEXT'", "of an identifier and a code")
    check(NSPasteboard.PasteboardType.fileNameType(forPathExtension: "") == nil, "no type gives none")
    check(NSPasteboard.PasteboardType("NSTypedFilenamesPboardType:rtf").representedPathExtension == "rtf"
          && NSPasteboard.PasteboardType("NXTypedFileContentsPboardType:pdf").representedPathExtension == "pdf", "the file type back")
    check(NSPasteboard.PasteboardType("NSTypedFilenamesPboardType:").representedPathExtension == "", "an empty file type")
    check(NSPasteboard.PasteboardType.string.representedPathExtension == nil, "no file type in a plain type")
    check(NSPasteboard.PasteboardType.representedPathExtensions(from: [NSPasteboard.PasteboardType("NSTypedFilenamesPboardType:txt"), .string,
                                                                     NSPasteboard.PasteboardType("NXTypedFileContentsPboardType:rtf"),
                                                                     NSPasteboard.PasteboardType("NSTypedFilenamesPboardType:rtf")]) == ["rtf", "txt"],
          "the file types, sorted, each once")
    check(NSPasteboard.PasteboardType.representedPathExtensions(from: [.string]) == nil, "none")

    // Detection.
    let board = NSPasteboard.withUniqueName()
    if #available(macOS 15.4, *) { check(board.accessBehavior == .alwaysAllow, "reading is allowed") }
    check(patterns(in: "https://www.example.com") == [webURL, link], "a web address: \(patterns(in: "https://www.example.com").sorted())")
    check(patterns(in: "hello there") == [webSearch], "words: \(patterns(in: "hello there").sorted())")
    check(patterns(in: "42") == [webSearch, number], "a number: \(patterns(in: "42").sorted())")
    let values = detect(pasteboard(with: "42"), "detectValuesForPatterns:completionHandler:", [number, webSearch]).0 as? [String: Any]
    check((values?[number] as? NSNumber)?.intValue == 42 && values?[webSearch] as? String == "42", "a number's value and the text: \(values.map { $0.keys.sorted() } ?? [])")
    board.clearContents()
    let metadata = detect(board, "detectMetadataForTypes:completionHandler:", [contentType])
    check((metadata.0 as? [String: Any])?.isEmpty == true && metadata.1 == nil, "no metadata on an empty pasteboard: \(metadata.1?.code ?? 0)")
    let textMetadata = detect(pasteboard(with: "hello"), "detectMetadataForTypes:completionHandler:", [contentType])
    check(textMetadata.1?.code == 67587, "text has no metadata: \(textMetadata.1?.code ?? 0)")
    let loose = NSPasteboardItem()
    loose.setString("hello", forType: .string)
    let looseAnswer = detect(loose, "detectPatternsForPatterns:completionHandler:", [webSearch])
    check(looseAnswer.0 == nil && looseAnswer.1?.code == 67587, "an item on no pasteboard cannot be read: \(looseAnswer.1?.code ?? 0)")

    // Filtering.
    check(NSPasteboard.types(filterableTo: .string) == [.string] && NSPasteboard.types(filterableTo: .tiff) == [.tiff], "types filter only to themselves")
    let filtered = NSPasteboard(byFilteringData: Data("abc".utf8), ofType: .string)
    check(filtered.string(forType: .string) == "abc", "filtering data")

    // File contents.
    let folder = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("PasteboardServicesTests-\(getpid())")
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let file = folder.appendingPathComponent("note.txt")
    try? "contents".write(to: file, atomically: true, encoding: .utf8)
    let files = NSPasteboard.withUniqueName()
    files.clearContents()
    check(files.writeFileContents(file.path), "writing a file's contents")
    check(files.types?.map(\.rawValue).filter { !$0.hasPrefix("dyn.") } == ["NXTypedFileContentsPboardType:txt", "NXFileContentsPboardType"], "under both types: \(String(describing: files.types))")
    let wrapper = files.readFileWrapper()
    check(wrapper?.regularFileContents == Data("contents".utf8), "and reads back as a wrapper")
    try? FileManager.default.removeItem(at: folder)

    // URLs and colors.
    let urls = NSPasteboard.withUniqueName()
    urls.clearContents()
    let url = URL(string: "https://www.example.com/a")! as NSURL
    url.write(to: urls)
    check(urls.types?.isEmpty != false, "a URL is not written to a pasteboard without its type")
    urls.declareTypes([.URL], owner: nil)
    url.write(to: urls)
    check(NSURL(from: urls) == url, "a URL reads back")
    let colors = NSPasteboard.withUniqueName()
    colors.clearContents()
    NSColor.red.write(to: colors)
    check(colors.types?.isEmpty != false, "a color is not written to a pasteboard without its type")
    colors.declareTypes([.color], owner: nil)
    NSColor.red.write(to: colors)
    check(NSColor(from: colors)?.usingColorSpace(.sRGB)?.redComponent == 1, "a color reads back")
}

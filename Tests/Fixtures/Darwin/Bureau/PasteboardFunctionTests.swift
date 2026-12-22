import AppKit
import Foundation

// The older pasteboard type functions. The values were read back from the
// system's own AppKit on macOS 27.0.1 with the same calls. The system's
// headers offer the function to Swift under another name only, so it is
// looked up by name.

func runPasteboardFunctionTests() {
    typealias Create = @convention(c) (NSString) -> NSString?
    guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "NSCreateFileContentsPboardType") else { return check(false, "the function") }
    let create = unsafeBitCast(symbol, to: Create.self)
    check(create("txt") as String? == "NXTypedFileContentsPboardType:txt", "an extension")
    check(create("file.txt") as String? == "NXTypedFileContentsPboardType:file.txt", "a file name is kept whole")
    check(create("'TEXT'") as String? == "NXTypedFileContentsPboardType:'TEXT'", "a file type code")
    check(create("") == nil, "an empty type gives nil")
}

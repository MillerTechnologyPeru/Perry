// The name of the image a class and its code are in, which the Objective-C
// runtime (class_getImageName, objc_copyImageNames,
// objc_copyClassNamesForImage), dladdr and dyld's image list each give, and
// which is one name: a system framework's is the path it has on a Mac,
// wherever its code comes from, and NSBundle finds the class's bundle from
// it. Each line prints what they report; the run on macOS is the reference.
import AppKit

/// Prints a name and a value on one line.
func show(_ name: String, _ value: Any) {
    print("\(name): \(value)")
    fflush(stdout)
}

/// A class of the program's own.
final class Plaque: NSObject {
    @objc dynamic func engrave() {}
}

/// The name dladdr gives the image holding a method's code, and where that image begins.
func code(_ type: AnyClass, _ selector: Selector) -> (name: String, header: UnsafeRawPointer)? {
    var info = Dl_info()
    guard let method = class_getInstanceMethod(type, selector),
          dladdr(unsafeBitCast(method_getImplementation(method), to: UnsafeRawPointer.self), &info) != 0,
          let name = info.dli_fname, let header = info.dli_fbase else { return nil }
    return (String(cString: name), UnsafeRawPointer(header))
}

/// The name dyld's list gives the image that begins at a header.
func listed(_ header: UnsafeRawPointer) -> String? {
    (0..<_dyld_image_count()).first { UnsafeRawPointer(_dyld_get_image_header($0)) == header }
        .flatMap { _dyld_get_image_name($0) }.map { String(cString: $0) }
}

/// The strings of an array the runtime copies, which the caller frees.
func strings(_ list: UnsafeMutablePointer<UnsafePointer<CChar>>?, _ count: UInt32) -> [String] {
    defer { free(list) }
    return (0..<Int(count)).compactMap { list?[$0] }.map { String(cString: $0) }
}

var count: UInt32 = 0
let framework = class_getImageName(NSView.self).map { String(cString: $0) }
show("a framework's class", framework ?? "none")
let method = code(NSView.self, #selector(NSView.addSubview(_:)))
show("its method's code has the class's image name", method?.name == framework)
show("dyld lists the image by that name", method.flatMap { listed($0.header) } == framework)
show("the runtime lists the image", framework.map { strings(objc_copyImageNames(&count), count).contains($0) } ?? false)
show("the image's classes include the class", framework.map { strings(objc_copyClassNamesForImage($0, &count), count).contains("NSView") } ?? false)
show("the class's bundle", Bundle(for: NSView.self).bundlePath)
show("the bundle is the one of the framework's identifier", Bundle(for: NSView.self) === Bundle(identifier: "com.apple.AppKit"))
show("the bundle is loaded", Bundle(for: NSView.self).isLoaded)
show("the bundle is one of all the frameworks'", Bundle.allFrameworks.contains { $0 === Bundle(for: NSView.self) })

let program = class_getImageName(Plaque.self).map { String(cString: $0) }
show("the program's class is in the program", program.map { $0.hasSuffix("/Nameplate") } ?? false)
let own = code(Plaque.self, #selector(Plaque.engrave))
show("its method's code has the class's image name", own?.name == program)
show("dyld lists the program by that name, first", own.flatMap { listed($0.header) } == program && _dyld_get_image_name(0).map { String(cString: $0) } == program)

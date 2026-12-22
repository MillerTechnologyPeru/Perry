import AppKit
import Foundation

// The older C functions, the older nib, sound and colour messages, AppleScript
// rich text, NSMovie, colour names and pasteboard types, and archived Bézier
// paths. The values were read back from the system's own AppKit on macOS
// 27.0.1 with the same calls.

/// An older (non-keyed) archive of the values, written by the block.
private func olderArchive(_ write: (NSArchiver) -> Void) -> Data {
    let data = NSMutableData()
    let archiver = NSArchiver(forWritingWith: data)
    write(archiver)
    return data as Data
}

// Messages deprecated before macOS 10.10 cannot be named in Swift, so they
// are sent through their implementations.

/// Sends a message that takes nothing and returns an object.
private func send(_ receiver: AnyObject, _ selector: String) -> AnyObject? {
    let sel = NSSelectorFromString(selector)
    guard let method = class_getMethodImplementation(object_getClass(receiver), sel) else { return nil }
    return unsafeBitCast(method, to: (@convention(c) (AnyObject, Selector) -> AnyObject?).self)(receiver, sel)
}

/// Sends a message that takes an object and returns an object (or nothing).
private func send(_ receiver: AnyObject, _ selector: String, _ argument: AnyObject?) -> AnyObject? {
    let sel = NSSelectorFromString(selector)
    guard let method = class_getMethodImplementation(object_getClass(receiver), sel) else { return nil }
    return unsafeBitCast(method, to: (@convention(c) (AnyObject, Selector, AnyObject?) -> AnyObject?).self)(receiver, sel, argument)
}

/// Sends a message that takes an object and returns a Boolean.
private func sendForBool(_ receiver: AnyObject, _ selector: String, _ argument: AnyObject?) -> Bool {
    let sel = NSSelectorFromString(selector)
    guard let method = class_getMethodImplementation(object_getClass(receiver), sel) else { return false }
    return unsafeBitCast(method, to: (@convention(c) (AnyObject, Selector, AnyObject?) -> ObjCBool).self)(receiver, sel, argument).boolValue
}

/// The colour an older archive's NeXT colour decodes as.
private func nextColor(_ write: (NSArchiver) -> Void) -> NSColor? {
    guard let unarchiver = NSUnarchiver(forReadingWith: olderArchive(write)) else { return nil }
    return send(unarchiver, "decodeNXColor") as? NSColor
}

/// Encodes one value of the C type.
private func put<T>(_ archiver: NSArchiver, _ type: String, _ value: T) {
    var value = value
    archiver.encodeValue(ofObjCType: type, at: &value)
}

private func near(_ a: CGFloat, _ b: CGFloat) -> Bool { abs(a - b) < 0.0001 }

/// An owner that takes whatever outlets the nib connects to it.
private final class NibTableOwner: NSObject {
    var outlets: [String: Any] = [:]
    override func setValue(_ value: Any?, forUndefinedKey key: String) { outlets[key] = value }
    override func value(forUndefinedKey key: String) -> Any? { outlets[key] }
}

func runDeprecatedServicesTests() {
    // C functions.
    check(NSShowsServicesMenuItem("Anything"), "every service is shown in the menu")
    check(NSSetShowsServicesMenuItem("Anything", false) == 0, "hiding a service reports no error")
    check(NSShowsServicesMenuItem("Anything"), "hiding a service changes nothing")
    let provider = NSObject()
    NSRegisterServicesProvider(provider, "DeprecatedServicesTestsProvider")
    check((NSApplication.shared.servicesProvider as AnyObject?) !== provider, "a provider registered by name is not the application's")
    NSUnregisterServicesProvider("DeprecatedServicesTestsProvider")
    typealias StyleFunction = @convention(c) (NSString?, NSResponder?) -> UInt
    if let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "NSInterfaceStyleForKey") {
        let interfaceStyle = unsafeBitCast(symbol, to: StyleFunction.self)
        check(interfaceStyle(nil, nil) == 3, "the interface style is always the Macintosh one")
        check(interfaceStyle("NSMenuInterfaceStyle", NSResponder()) == 3, "for every key")
    } else {
        check(false, "the interface style function")
    }

    check(NSIsControllerMarker(NSMultipleValuesMarker), "the multiple values marker is a marker")
    check(NSIsControllerMarker(NSNoSelectionMarker), "the no selection marker is a marker")
    check(NSIsControllerMarker(NSNotApplicableMarker), "the not applicable marker is a marker")
    check(!NSIsControllerMarker(nil), "nil is no marker")
    check(!NSIsControllerMarker("NSMultipleValuesMarker"), "a string is no marker")

    var glyphs: [NSGlyph] = [0x41, 0x1234, 0xFFFF]
    var packed = [CChar](repeating: 0x7F, count: 16)
    let packedLength = NSConvertGlyphsToPackedGlyphs(&glyphs, 3, NSMultibyteGlyphPacking.nativeShortGlyphPacking, &packed)
    check(packedLength == 8, "native shorts take two bytes a glyph and a terminator: \(packedLength)")
    let shorts = packed.withUnsafeBytes { Array($0.bindMemory(to: UInt16.self).prefix(4)) }
    check(shorts == [0x41, 0x1234, 0xFFFF, 0], "the glyphs are packed in native order: \(shorts)")
    check(NSConvertGlyphsToPackedGlyphs(&glyphs, 3, NSMultibyteGlyphPacking(rawValue: 1)!, &packed) == 0, "other packings pack nothing")

    // Nibs: the owner and top-level objects come from the table.
    if let nib = NSNib(nibNamed: "NSAlertPanel", bundle: Bundle(path: "/System/Library/Frameworks/AppKit.framework")!) {
        let owner = NibTableOwner()
        let topLevel = NSMutableArray()
        let loaded = sendForBool(nib, "instantiateNibWithExternalNameTable:", ["NSOwner": owner, "NSTopLevelObjects": topLevel] as NSDictionary)
        check(loaded && topLevel.count > 0, "the top-level objects are added to the table's array: \(loaded) \(topLevel.count)")
    } else {
        check(false, "the alert panel nib")
    }

    // Sounds.
    if let sound = NSSound(named: "Ping") {
        check(send(sound, "channelMapping") == nil, "no mapping until one is set")
        _ = send(sound, "setChannelMapping:", [0, 1] as NSArray)
        check((send(sound, "channelMapping") as? [Int]) == [0, 1], "the mapping is kept")
    }
    let fileTypes = send(NSSound.self, "soundUnfilteredFileTypes") as? [String] ?? []
    check(fileTypes == ["aiff", "AIFF", "'AIFF'", "aif", "AIF", "aifc", "AIFC", "wav", "WAV", "'WAVE'", "snd", "SND", "au", "AU",
                        "'ULAW'", "'ALAW'", "mp3", "MP3", "'Mp3 '", "ulw", "ULW", "m4p", "m4a"], "the sound files: \(fileTypes)")
    check((send(NSSound.self, "soundUnfilteredPasteboardTypes") as? [String]) == ["NSSoundPboardType"], "the sound pasteboard type")

    // NeXT colours.
    let gray = nextColor { put($0, "c", CChar(1)); put($0, "s", UInt16(32768)); put($0, "s", Int16(0)); put($0, "s", UInt16(65535)) }
    check(gray.map { $0.colorSpaceName == .deviceCMYK && near($0.cyanComponent, 1 - 32768.0 / 65535) && $0.cyanComponent == $0.magentaComponent
                     && $0.magentaComponent == $0.yellowComponent && $0.blackComponent == 0 && near($0.alphaComponent, 1) } == true,
          "model 1 is a gray as device CMYK: \(gray as Any)")
    check(nextColor { put($0, "c", CChar(2)) } == nil, "model 2 decodes nothing")

    // AppleScript.
    let script = NSAppleScript(source: "return 1")!
    check(script.richTextSource == nil, "an uncompiled script has no rich text")
    // Compiling a script loads the system's own AppKit through OpenScripting, so
    // the compiled case is not run here.

    // Movies.
    if let movieClass = NSClassFromString("NSMovie") {
        let movie: AnyObject = class_createInstance(movieClass, 0) as AnyObject
        let archive = NSKeyedArchiver(requiringSecureCoding: false)
        let decoded = send(movie, "initWithCoder:", try! NSKeyedUnarchiver(forReadingFrom: archive.encodedData))
        check(decoded != nil && send(decoded!, "QTMovie") == nil, "a movie decodes empty")
        if let decoded, let data = try? NSKeyedArchiver.archivedData(withRootObject: decoded, requiringSecureCoding: false),
           let objects = (try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])?["$objects"] as? [Any] {
            check((objects[1] as? [String: Any])?["NSMovieData"] as? String == "$null", "the movie's data is archived as nil")
        }
    } else {
        check(false, "the movie class")
    }

    // Colours.
    check(NSColor.readableTypes(for: NSPasteboard.withUniqueName()).map(\.rawValue) == ["com.apple.cocoa.pasteboard.color"],
          "colours read their own pasteboard type")
    let red = NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)
    check(red.writableTypes(for: NSPasteboard.withUniqueName()).map(\.rawValue) == ["com.apple.cocoa.pasteboard.color"],
          "colours write their own pasteboard type")
    if let archived = red.pasteboardPropertyList(forType: NSPasteboard.PasteboardType("com.apple.cocoa.pasteboard.color")) as? Data {
        let back = try? NSKeyedUnarchiver.unarchivedObject(ofClass: NSColor.self, from: archived)
        check(back == red, "the property list is an archive of the colour: \(back as Any)")
    } else {
        check(false, "colours give a property list")
    }
    for (color, name) in [(NSColor(white: 0, alpha: 1), "black"), (NSColor(white: 1, alpha: 1), "white")] {
        check(color.accessibilityName == name, "\(color) is named \(color.accessibilityName)")
    }
    check(!NSColor.red.accessibilityName.isEmpty, "a hue is named")

    // Bézier paths.
    let path = NSBezierPath(rect: NSRect(x: 1, y: 2, width: 3, height: 4))
    path.lineWidth = 2
    path.setLineDash([1, 2], count: 2, phase: 0.5)
    if let data = try? NSKeyedArchiver.archivedData(withRootObject: path, requiringSecureCoding: false),
       let back = try? NSKeyedUnarchiver.unarchiveTopLevelObjectWithData(data) as? NSBezierPath {
        check(back.elementCount == 6 && back.bounds == path.bounds, "a move follows the close: \(back.elementCount) \(back.bounds)")
        check(back.lineWidth == 2, "the line width: \(back.lineWidth)")
        var count = 0, phase: CGFloat = 0
        back.getLineDash(nil, count: &count, phase: &phase)
        check(count == 2 && phase == 0.5, "the dash: \(count) \(phase)")
    } else {
        check(false, "paths archive")
    }
}

import CPerryAppKit
import CPerryGeometry
import Glibc
import PerryObjCInterop
import SDL3Swift

// The system around the app: the pasteboard (SDL's clipboard, for text),
// sounds (silent), the running application, and the workspace, which
// opens nothing here and says so.

@c(_NSCreateFileContentsPboardType)
public func NSCreateFileContentsPboardType(_ fileType: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    guard let fileType else { return nil }
    let ext = Send.object(fileType, "pathExtension").map { String(objCArgument: $0) } ?? ""
    let suffix = ext.isEmpty ? String(objCArgument: fileType) : ext
    return ("NSTypedFileContentsPboardType:" + suffix).objCReturnValue()
}

@ObjCClass("NSPasteboard")
open class NSPasteboard: NSObject {
    var changeCount = 0
    var name = "Apple CFPasteboard general"

    private var lastClipboardText = ""
    private var declaredTypes: [String] = []
    private var payloads: [String: NSData] = [:]
    private var strings: [String: String] = [:]
    private final var dragItems: [NSPasteboardItem] = []

    nonisolated(unsafe) static var general: NSPasteboard?
    nonisolated(unsafe) private static var namedBoards: [String: NSPasteboard] = [:]

    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCClassMethod("generalPasteboard")
    static func generalPasteboard() -> NSPasteboard {
        if let general { return general }
        let board = NSPasteboard()
        general = board
        return board
    }

    @ObjCClassMethod("pasteboardWithName:")
    static func pasteboard(name: String?) -> NSPasteboard {
        guard let name, name != generalPasteboard().name else { return generalPasteboard() }
        if let board = namedBoards[name] { return board }
        let board = NSPasteboard()
        board.name = name
        namedBoards[name] = board
        return board
    }

    private var isGeneral: Bool { self === Self.general }

    private static func isText(_ type: String) -> Bool {
        type == Constants.NSPasteboardTypeString || type == Constants.NSStringPboardType ||
        type == "NeXT plain ascii pasteboard type"
    }

    private func register(_ types: [String]) {
        for type in types where !declaredTypes.contains(type) { declaredTypes.append(type) }
    }

    @ObjCMethod("name") func boardName() -> String { name }

    // Another application can replace the SDL clipboard without calling
    // clearContents here. Discard the old owner's private formats without
    // writing anything back to the new owner.
    private func resetContents() {
        changeCount += 1
        dragItems.removeAll()
        declaredTypes.removeAll()
        payloads.removeAll()
        strings.removeAll()
    }

    @discardableResult
    private func syncClipboard() -> String? {
        guard isGeneral, SDLSession.start() else { return nil }
        let text = SDL.clipboardText
        if !text.utf8.elementsEqual(lastClipboardText.utf8) {
            resetContents()
            lastClipboardText = text
        }
        return text.isEmpty ? nil : text
    }

    @ObjCMethod("changeCount") func boardChangeCount() -> Int {
        syncClipboard()
        return changeCount
    }

    @ObjCMethod("clearContents")
    func clearContents() -> Int {
        resetContents()
        if isGeneral, SDLSession.start() {
            SDL.clipboardText = ""
            lastClipboardText = ""
        }
        return changeCount
    }

    @ObjCMethod("prepareForNewContentsWithOptions:")
    func prepareForNewContents(_ options: UInt) -> Int {
        // The current-host-only option is already satisfied. Perry writes
        // to the local SDL clipboard and has no Universal Clipboard service.
        clearContents()
    }

    @ObjCMethod("declareTypes:owner:")
    func declareTypes(_ types: NSObject?, owner: NSObject?) -> Int {
        _ = clearContents()
        return addTypes(types, owner: owner)
    }

    @ObjCMethod("addTypes:owner:")
    func addTypes(_ types: NSObject?, owner: NSObject?) -> Int {
        syncClipboard()
        register(types?.as(NSArray.self)?.elements.map(\.stringValue) ?? [])
        return changeCount
    }

    @ObjCMethod("setString:forType:")
    func setString(_ string: String?, forType type: String?) -> Bool {
        guard let type, let string else { return false }
        if isGeneral, Self.isText(type) {
            guard SDLSession.start() else { return false }
            SDL.clipboardText = string
            lastClipboardText = string
        } else {
            syncClipboard()
        }
        register([type])
        strings[type] = string
        payloads[type] = nil
        changeCount += 1
        return true
    }

    @ObjCMethod("stringForType:")
    func string(forType type: String?) -> String? {
        if isGeneral, type == nil || type.map(Self.isText) == true { return syncClipboard() }
        if let type, strings[type] != nil { syncClipboard() }
        return type.flatMap { strings[$0] }
    }

    private var availableTypes: [String] {
        if isGeneral, string(forType: nil) != nil, !declaredTypes.contains(Constants.NSPasteboardTypeString) {
            return declaredTypes + [Constants.NSPasteboardTypeString]
        }
        return declaredTypes
    }

    @ObjCMethod("types")
    func types() -> NSObject { NSMutableArray.of(availableTypes.compactMap { $0.objCArgument().map(NSObject.init) }) }

    @ObjCMethod("availableTypeFromArray:")
    func availableType(from types: NSObject?) -> String? {
        let available = availableTypes
        return types?.as(NSArray.self)?.elements.map(\.stringValue).first {
            available.contains($0) || (Self.isText($0) && available.contains(where: Self.isText))
        }
    }

    @ObjCMethod("dataForType:")
    func data(forType type: String?) -> NSObject? {
        guard let type else { return nil }
        let current = syncClipboard()
        if let data = payloads[type] { return data }
        guard Self.isText(type), let text = current ?? strings[type] else { return nil }
        return Array(text.utf8).withUnsafeBytes { NSData.make(bytes: $0.baseAddress, length: UInt($0.count)) }
    }

    @ObjCMethod("setData:forType:")
    func setData(_ data: NSObject?, forType type: String?) -> Bool {
        guard let type, let data = data?.as(NSData.self) else { return false }
        // Some applications, including Ghostty, publish text as raw UTF-8.
        if Self.isText(type), let text = String(validating: data.byteArray, as: UTF8.self), !text.utf8.contains(0) {
            return setString(text, forType: type)
        }
        syncClipboard()
        register([type])
        payloads[type] = data
        strings[type] = nil
        changeCount += 1
        return true
    }

    @ObjCMethod("setPropertyList:forType:")
    func setPropertyList(_ value: NSObject?, forType type: String?) -> Bool {
        let cf = "/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation"
        typealias Encode = @convention(c) (
            UnsafeMutableRawPointer?, UnsafeMutableRawPointer, UInt, UInt, UnsafeRawPointer?
        ) -> UnsafeMutableRawPointer?
        guard let value, let type, let symbol = Symbols.symbol(cf, "_CFPropertyListCreateData"),
              let data = unsafeBitCast(symbol, to: Encode.self)(nil, value.objcObject, 200, 0, nil) else { return false }
        return setData(NSObject(objCOwned: data), forType: type)
    }

    @ObjCMethod("propertyListForType:")
    func propertyList(forType type: String?) -> NSObject? {
        if let data = data(forType: type), let value = Self.decodePropertyList(data) { return value }
        return string(forType: type).flatMap { $0.objCArgument().map(NSObject.init) }
    }

    fileprivate static func decodePropertyList(_ data: NSObject) -> NSObject? {
        let cf = "/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation"
        typealias Decode = @convention(c) (
            UnsafeMutableRawPointer?, UnsafeMutableRawPointer, UInt, UnsafeRawPointer?, UnsafeRawPointer?
        ) -> UnsafeMutableRawPointer?
        guard let symbol = Symbols.symbol(cf, "_CFPropertyListCreateWithData"),
              let value = unsafeBitCast(symbol, to: Decode.self)(nil, data.objcObject, 0, nil, nil) else {
            return nil
        }
        return NSObject(objCOwned: value)
    }

    // A drag exposes the first writer through the board's single-item
    // accessors and all writers, in row order, through pasteboardItems.
    final func writeDragItems(_ writers: [NSObject], matching types: NSObject?) -> Bool {
        var items: [NSPasteboardItem] = []
        for writer in writers {
            let board = items.isEmpty ? self : NSPasteboard()
            guard board.writeDragItem(writer), board.availableType(from: types) != nil,
                  let item = board.snapshot() else { return false }
            items.append(item)
        }
        dragItems = items
        return !items.isEmpty
    }

    // Materialize a single writer on an isolated board for a local drag.
    // Keep the original property lists for clients reading pasteboardItems.
    private func writeDragItem(_ writer: NSObject) -> Bool {
        guard writer.responds(to: "writableTypesForPasteboard:"),
              writer.responds(to: "pasteboardPropertyListForType:"),
              let types = Send.object(writer.objcObject, "writableTypesForPasteboard:", objcObject)
                .flatMap({ NSObject($0).as(NSArray.self) }) else { return false }
        for entry in types.elements {
            let type = entry.stringValue
            guard let raw = Send.object(writer.objcObject, "pasteboardPropertyListForType:", entry.objcObject) else { continue }
            let value = NSObject(raw)
            if ObjCRuntime.isKind(raw, of: ObjCRuntime.classObject("NSString")) {
                _ = setString(value.stringValue, forType: type)
            } else if value.as(NSData.self) != nil {
                _ = setData(value, forType: type)
            } else {
                _ = setPropertyList(value, forType: type)
            }
        }
        return !declaredTypes.isEmpty
    }

    /// Strings, and pasteboard items' strings, go on the clipboard.
    @ObjCMethod("writeObjects:")
    func writeObjects(_ objects: NSObject?) -> Bool {
        guard let first = objects?.as(NSArray.self)?.elements.first else { return false }
        if let item = first.as(NSPasteboardItem.self) {
            guard let text = item.strings[Constants.NSPasteboardTypeString] ?? item.strings.values.first else { return false }
            return setString(text, forType: Constants.NSPasteboardTypeString)
        }
        guard ObjCRuntime.isKind(first.objcObject, of: ObjCRuntime.classObject("NSString")) else { return false }
        return setString(first.stringValue, forType: Constants.NSPasteboardTypeString)
    }
    @ObjCMethod("readObjectsForClasses:options:")
    func readObjects(forClasses classes: NSObject?, options: NSObject?) -> NSObject? {
        guard let text = string(forType: nil) else { return NSMutableArray.empty() }
        let array = NSMutableArray.empty()
        if let object = text.objCArgument() { array.add(NSObject(object)) }
        return array
    }
    @ObjCMethod("canReadObjectForClasses:options:")
    func canReadObject(forClasses classes: NSObject?, options: NSObject?) -> Bool { string(forType: nil) != nil }
    @ObjCMethod("pasteboardItems")
    func pasteboardItems() -> NSObject {
        if !dragItems.isEmpty { return NSMutableArray.of(dragItems) }
        return NSMutableArray.of(snapshot().map { [$0] } ?? [])
    }

    private func snapshot() -> NSPasteboardItem? {
        // Snapshot the current owner before copying private formats. A client
        // can keep this item even after another app takes the clipboard.
        let text = syncClipboard()
        let item = NSPasteboardItem()
        item.strings = strings
        item.data = payloads
        if let text, payloads[Constants.NSPasteboardTypeString] == nil {
            item.strings[Constants.NSPasteboardTypeString] = text
        }
        return item.strings.isEmpty && item.data.isEmpty ? nil : item
    }
}

/// NSPasteboardItem: an item's data, by type; strings are what the
/// clipboard takes.
@ObjCClass("NSPasteboardItem")
open class NSPasteboardItem: NSObject {
    var strings: [String: String] = [:]
    var data: [String: NSObject] = [:]

    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCMethod("types")
    func types() -> NSObject { NSMutableArray.of((Array(strings.keys) + Array(data.keys)).compactMap { $0.objCArgument().map(NSObject.init) }) }
    @ObjCMethod("setString:forType:")
    func setString(_ string: String?, forType type: String?) -> Bool {
        guard let type else { return false }
        strings[type] = string
        return true
    }
    @ObjCMethod("stringForType:") func string(forType type: String?) -> String? { type.flatMap { strings[$0] } }
    @ObjCMethod("setData:forType:")
    func setData(_ value: NSObject?, forType type: String?) -> Bool {
        guard let type else { return false }
        data[type] = value
        return true
    }
    @ObjCMethod("dataForType:") func data(forType type: String?) -> NSObject? { type.flatMap { data[$0] } }
    @ObjCMethod("setPropertyList:forType:") func setPropertyList(_ value: NSObject?, forType type: String?) -> Bool { setData(value, forType: type) }
    @ObjCMethod("propertyListForType:") func propertyList(forType type: String?) -> NSObject? {
        guard let type else { return nil }
        if let bytes = data[type]?.as(NSData.self) {
            return NSPasteboard.decodePropertyList(bytes) ?? bytes
        }
        return data[type] ?? strings[type]?.objCArgument().map(NSObject.init)
    }
    @ObjCMethod("availableTypeFromArray:")
    func availableType(from types: NSObject?) -> String? {
        types?.as(NSArray.self)?.elements.map(\.stringValue).first { strings[$0] != nil || data[$0] != nil }
    }
    @ObjCMethod("setDataProvider:forTypes:") func setDataProvider(_ provider: NSObject?, forTypes types: NSObject?) -> Bool { false }
    @ObjCMethod("pasteboardPropertyListForType:") func pasteboardPropertyList(forType type: String?) -> NSObject? { data(forType: type) }
    @ObjCMethod("writableTypesForPasteboard:") func writableTypes(for pasteboard: NSObject?) -> NSObject { types() }
}

@ObjCClass("NSSound")
open class NSSound: NSObject {
    private static let namesLock = RecursiveLock()
    nonisolated(unsafe) private static var named: [String: WeakObject] = [:]
    private var name: String?
    var volume: Float = 1

    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCMethod("initWithContentsOfFile:byReference:")
    public required init(contentsOfFile path: String?, byReference: Bool) { super.init() }

    @ObjCMethod("initWithContentsOfURL:byReference:")
    public required init(contentsOf url: NSObject?, byReference: Bool) { super.init() }

    @ObjCClassMethod("soundNamed:")
    static func sound(named name: String?) -> NSSound? {
        guard let name else { return nil }
        return namesLock.withLock {
            if let object = named[name]?.object { return NSObject(object).as(NSSound.self) }
            let sound = NSSound()
            _ = sound.setName(name)
            return sound
        }
    }

    /// A name belongs to one live sound. Clearing or changing it frees
    /// the old name, and a failed rename leaves the sound registered.
    @ObjCMethod("setName:")
    func setName(_ value: String?) -> Bool {
        Self.namesLock.withLock {
            if name == value { return true }
            if let value, Self.named[value]?.object != nil { return false }
            if let name { Self.named.removeValue(forKey: name) }
            name = value
            if let value { Self.named[value] = WeakObject(objcObject) }
            return true
        }
    }

    @ObjCMethod("play") func play() -> Bool { false }
    @ObjCMethod("stop") func stop() -> Bool { true }
    @ObjCMethod("pause") func pause() -> Bool { true }
    @ObjCMethod("resume") func resume() -> Bool { true }
    @ObjCMethod("isPlaying") func isPlaying() -> Bool { false }
    @ObjCMethod("volume") func soundVolume() -> Float { volume }
    @ObjCMethod("setVolume:") func setVolume(_ volume: Float) { self.volume = volume }
    @ObjCMethod("setLoops:") func setLoops(_ value: Bool) {}
    @ObjCMethod("setDelegate:") func setDelegate(_ delegate: NSObject?) {}
    @ObjCMethod("name") func soundName() -> String? { Self.namesLock.withLock { name } }
    @ObjCMethod("duration") func duration() -> Double { 0 }
}

@ObjCClass("NSRunningApplication")
open class NSRunningApplication: NSObject {
    nonisolated(unsafe) static var current: NSRunningApplication?
    nonisolated(unsafe) static var dockApplication: NSRunningApplication?

    /// The Dock's bundle identifier: a Mac always runs it, and apps look it
    /// up to activate it, handing the menu bar back and forth.
    static let dockIdentifier = "com.apple.dock"

    /// Whether this stands for the desktop's dock rather than this app.
    var isDock = false

    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCClassMethod("currentApplication")
    static func currentApplication() -> NSRunningApplication {
        if let current { return current }
        let app = NSRunningApplication()
        current = app
        return app
    }

    /// The desktop's dock, as the Mac's Dock.
    static func dock() -> NSRunningApplication {
        if let dockApplication { return dockApplication }
        let app = NSRunningApplication()
        app.isDock = true
        dockApplication = app
        return app
    }

    /// This app, and the Dock: none other matches a bundle identifier.
    @ObjCClassMethod("runningApplicationsWithBundleIdentifier:")
    static func runningApplications(withBundleIdentifier identifier: String?) -> NSObject {
        if identifier == dockIdentifier { return NSMutableArray.of([dock()]) }
        return identifier == NSBundle.main().bundleIdentifier() ? NSMutableArray.of([currentApplication()]) : NSMutableArray.empty()
    }

    @ObjCClassMethod("runningApplicationWithProcessIdentifier:")
    static func runningApplication(withProcessIdentifier pid: Int32) -> NSRunningApplication? { pid == getpid() ? currentApplication() : nil }

    @ObjCClassMethod("terminateAutomaticallyTerminableApplications") static func terminateAutomaticallyTerminableApplications() {}

    /// The Dock has no process of Perry's: -1, as for an application that
    /// has none.
    @ObjCMethod("processIdentifier") func processIdentifier() -> Int32 { isDock ? -1 : getpid() }
    @ObjCMethod("bundleIdentifier") func bundleIdentifier() -> String? { isDock ? Self.dockIdentifier : NSBundle.main().bundleIdentifier() }
    @ObjCMethod("localizedName")
    func localizedName() -> String? {
        if isDock { return "Dock" }
        let bundle = NSBundle.main()
        return (bundle.infoObject(forKey: "CFBundleDisplayName") ?? bundle.infoObject(forKey: "CFBundleName"))?.stringValue
    }
    @ObjCMethod("bundleURL") func bundleURL() -> NSObject? { isDock ? nil : NSURL.make(fileURLWithPath: NSBundle.main().bundlePath()) }
    @ObjCMethod("executableURL") func executableURL() -> NSObject? { nil }
    @ObjCMethod("launchDate") func launchDate() -> NSObject? { nil }
    @ObjCMethod("icon") func icon() -> NSObject? { isDock ? nil : App.shared?.applicationIconImage }
    @ObjCMethod("isActive") func isActive() -> Bool { isDock ? false : App.shared?.active ?? false }
    @ObjCMethod("isHidden") func isHidden() -> Bool { isDock ? false : App.shared?.hidden ?? false }
    @ObjCMethod("isFinishedLaunching") func isFinishedLaunching() -> Bool { isDock ? true : App.shared?.launched ?? false }
    @ObjCMethod("isTerminated") func isTerminated() -> Bool { false }
    @ObjCMethod("ownsMenuBar") func ownsMenuBar() -> Bool { !isDock }
    /// The Dock is an agent: NSApplicationActivationPolicyAccessory.
    @ObjCMethod("activationPolicy") func activationPolicy() -> Int { isDock ? 1 : App.shared?.activationPolicy ?? 0 }
    /// NSBundleExecutableArchitectureARM64.
    @ObjCMethod("executableArchitecture") func executableArchitecture() -> Int { 0x0100000c }
    @ObjCMethod("activateWithOptions:")
    func activate(options: UInt) -> Bool {
        // The desktop's dock takes nothing from this app.
        if !isDock { App.shared?.activate(true) }
        return true
    }
    @ObjCMethod("activateFromApplication:options:") func activate(from application: NSObject?, options: UInt) -> Bool { activate(options: options) }
    @ObjCMethod("hide") func hide() -> Bool { if isDock { return false }; App.shared?.hide(nil); return true }
    @ObjCMethod("unhide") func unhide() -> Bool { if isDock { return false }; App.shared?.unhide(nil); return true }
    @ObjCMethod("terminate")
    func terminate() -> Bool {
        if isDock { return false }
        App.shared.map { Send.void($0.objcObject, "terminate:", nil) }
        return true
    }
    @ObjCMethod("forceTerminate") func forceTerminate() -> Bool { if isDock { return false }; exit(0) }
}

@ObjCClass("NSWorkspace")
open class NSWorkspace: NSObject {
    // Finder label numbers are stable. Index zero denotes an unlabeled file.
    @ObjCMethod("fileLabels")
    func fileLabels() -> NSObject {
        NSMutableArray.of(["None", "Gray", "Green", "Purple", "Blue", "Yellow", "Red", "Orange"].map { NSObject.string($0) })
    }

    @ObjCMethod("fileLabelColors")
    func fileLabelColors() -> NSObject {
        NSMutableArray.of([NSColor.clearColor(), NSColor.grayColor(), NSColor.greenColor(), NSColor.purpleColor(),
                           NSColor.blueColor(), NSColor.yellowColor(), NSColor.redColor(), NSColor.orangeColor()])
    }

    // The deprecated Finder invalidation call has no Finder cache to update.
    @ObjCMethod("noteFileSystemChanged:") func noteFileSystemChanged(_ path: String?) {}

    @ObjCMethod("performFileOperation:source:destination:files:tag:")
    func performFileOperation(_ operation: String?, source: String?, destination: String?,
                              files: NSObject?, tag: UnsafeMutablePointer<Int>?) -> Bool {
        tag?.pointee = 0
        guard operation == AppKitNames.NSWorkspaceRecycleOperation, let source,
              let files = files?.as(NSArray.self),
              let manager = Send.object(Classes.named("NSFileManager")?.pointer, "defaultManager") else { return false }
        let names = files.elements.map(\.stringValue)
        guard names.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." && !$0.contains("/") }) else { return false }
        typealias Trash = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafeMutableRawPointer?,
                                         UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> Bool
        let trash = unsafeBitCast(ObjCRuntime.msgSend, to: Trash.self)
        let selector = ObjCRuntime.selector("trashItemAtURL:resultingItemURL:error:")
        for name in names {
            let path = source.hasSuffix("/") ? source + name : source + "/" + name
            guard let url = NSURL.make(fileURLWithPath: path),
                  trash(manager, selector, url.objcObject, nil, nil) else { return false }
        }
        return true
    }

    @ObjCMethod("mountedLocalVolumePaths")
    func mountedLocalVolumePaths() -> NSObject { mountedVolumePaths(matching: "NSURLVolumeIsLocalKey") }

    @ObjCMethod("mountedRemovableMedia")
    func mountedRemovableMedia() -> NSObject { mountedVolumePaths(matching: "NSURLVolumeIsRemovableKey") }

    @ObjCMethod("getFileSystemInfoForPath:isRemovable:isWritable:isUnmountable:description:type:")
    func getFileSystemInfo(_ path: String?, isRemovable: UnsafeMutablePointer<Bool>?, isWritable: UnsafeMutablePointer<Bool>?,
                           isUnmountable: UnsafeMutablePointer<Bool>?, description: UnsafeMutablePointer<UnsafeMutableRawPointer?>?,
                           type: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Bool {
        guard let path, !path.isEmpty, access(path, F_OK) == 0, let url = NSURL.make(fileURLWithPath: path) else { return false }
        typealias Resource = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafeMutablePointer<UnsafeMutableRawPointer?>,
                                              UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> Bool
        let read = unsafeBitCast(ObjCRuntime.msgSend, to: Resource.self)
        let selector = ObjCRuntime.selector("getResourceValue:forKey:error:")
        func value(_ key: String) -> UnsafeMutableRawPointer? {
            var result: UnsafeMutableRawPointer?
            return read(url.objcObject, selector, &result, key.objCArgument(), nil) ? result : nil
        }
        guard let readOnly = value("NSURLVolumeIsReadOnlyKey") else { return false }
        isWritable?.pointee = !Send.bool(readOnly, "boolValue")
        isRemovable?.pointee = Send.bool(value("NSURLVolumeIsRemovableKey"), "boolValue")
        isUnmountable?.pointee = Send.bool(value("NSURLVolumeIsEjectableKey"), "boolValue")
        let format = value("NSURLVolumeTypeNameKey")
        description?.pointee = value("NSURLVolumeLocalizedFormatDescriptionKey") ?? format
        type?.pointee = format
        return true
    }

    private func mountedVolumePaths(matching key: String) -> NSObject {
        let manager = Send.object(Classes.named("NSFileManager")?.pointer, "defaultManager")
        typealias Volumes = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafeMutableRawPointer?, UInt) -> UnsafeMutableRawPointer?
        typealias Resource = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafeMutablePointer<UnsafeMutableRawPointer?>,
                                              UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> Bool
        let list = unsafeBitCast(ObjCRuntime.msgSend, to: Volumes.self)
        let read = unsafeBitCast(ObjCRuntime.msgSend, to: Resource.self)
        guard let manager, let urls = list(manager, ObjCRuntime.selector("mountedVolumeURLsIncludingResourceValuesForKeys:options:"), nil, 0) else {
            return NSMutableArray.empty()
        }
        let selector = ObjCRuntime.selector("getResourceValue:forKey:error:")
        let paths = NSArray(urls).elements.compactMap { url -> NSObject? in
            var value: UnsafeMutableRawPointer?
            guard read(url.objcObject, selector, &value, key.objCArgument(), nil),
                  Send.bool(value, "boolValue"), let path = Send.object(url.objcObject, "path") else { return nil }
            return NSObject(path)
        }
        return NSMutableArray.of(paths)
    }

    var notificationCenter: NSObject?

    nonisolated(unsafe) static var shared: NSWorkspace?

    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCClassMethod("sharedWorkspace")
    static func sharedWorkspace() -> NSWorkspace {
        if let shared { return shared }
        let workspace = NSWorkspace()
        shared = workspace
        return workspace
    }

    /// The workspace's own center, which posts nothing here.
    @ObjCMethod("notificationCenter")
    func workspaceNotificationCenter() -> NSObject? {
        if notificationCenter == nil { notificationCenter = Classes.named("NSNotificationCenter")?.object.newInstance() }
        return notificationCenter
    }

    // MARK: Types

    static func typesFunction(_ name: String) -> UnsafeMutableRawPointer? {
        guard let library = dlopen("libPerryUniformTypeIdentifiers.so", RTLD_NOW | RTLD_NOLOAD) else { return nil }
        return dlsym(library, name)
    }

    /// A file's type identifier: a folder's by its extension when it is a
    /// package (an app, a framework), else public.folder; a file's by its
    /// extension, else public.data.
    @ObjCMethod("typeOfFile:error:")
    func type(ofFile path: String?, error: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> String? {
        guard let path else { return nil }
        var info = stat()
        guard stat(path, &info) == 0 else { return nil }
        let isFolder = info.st_mode & S_IFMT == S_IFDIR
        let name = path.split(separator: "/").last.map(String.init) ?? path
        let dot = name.lastIndex(of: ".")
        let pathExtension = dot.map { String(name[name.index(after: $0)...]) } ?? ""
        if !pathExtension.isEmpty, let symbol = Self.typesFunction("_UTTypeCreatePreferredIdentifierForTag") {
            typealias Preferred = @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer?
            let preferred = unsafeBitCast(symbol, to: Preferred.self)
            let found = preferred("public.filename-extension".objCArgument(), pathExtension.objCArgument(),
                                  (isFolder ? "public.directory" : "public.data").objCArgument())
            if let found {
                defer { ObjCRuntime.release(found) }
                let identifier = String(objCArgument: found)
                if !identifier.hasPrefix("dyn.") { return identifier }
            }
        }
        return isFolder ? "public.folder" : "public.data"
    }

    @ObjCMethod("preferredFilenameExtensionForType:")
    func preferredFilenameExtension(forType type: String?) -> String? {
        guard let type, let symbol = Self.typesFunction("_UTTypeCopyPreferredTagWithClass") else { return nil }
        typealias CopyTag = @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer?
        let copyTag = unsafeBitCast(symbol, to: CopyTag.self)
        guard let tag = copyTag(type.objCArgument(), "public.filename-extension".objCArgument()) else { return nil }
        defer { ObjCRuntime.release(tag) }
        return String(objCArgument: tag)
    }

    @ObjCMethod("type:conformsToType:")
    func type(_ type: String?, conformsTo other: String?) -> Bool {
        guard let type, let other else { return false }
        if type == other { return true }
        guard let symbol = Self.typesFunction("_UTTypeConformsTo") else { return false }
        typealias Conforms = @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> Bool
        return unsafeBitCast(symbol, to: Conforms.self)(type.objCArgument(), other.objCArgument())
    }

    private func cannotOpen(_ what: String) {
        appKitWarning("NSWorkspace: no app here to open \(what)")
    }

    /// Opens a URL in the desktop's app for it (the browser for web pages)
    /// through xdg-open.
    @ObjCMethod("openURL:")
    func open(_ url: NSObject?) -> Bool {
        guard let string = url?.as(NSURL.self)?.absoluteString(), !string.isEmpty else {
            cannotOpen("a URL")
            return false
        }
        Trace.log("NSWorkspace: opening \(string) with xdg-open")
        // From a shell that leaves it running and ends at once, so the
        // browser outlives no zombie of ours.
        var pid: pid_t = 0
        let arguments = ["sh", "-c", "xdg-open \"$1\" >/dev/null 2>&1 &", "sh", string]
        var argv: [UnsafeMutablePointer<CChar>?] = arguments.map { strdup($0) } + [nil]
        defer { argv.forEach { free($0) } }
        guard posix_spawnp(&pid, "sh", nil, nil, &argv, perry_appkit_environment()) == 0 else {
            cannotOpen(string)
            return false
        }
        var status: Int32 = 0
        waitpid(pid, &status, 0)
        return true
    }

    @ObjCMethod("openURL:configuration:completionHandler:")
    func open(_ url: NSObject?, configuration: NSObject?, completionHandler: ObjCBlock?) {
        _ = open(url)
        if let completionHandler { Dispatch.onMain { Blocks.call(completionHandler, nil, nil) } }
    }

    @ObjCMethod("openURLs:withApplicationAtURL:configuration:completionHandler:")
    func open(_ urls: NSObject?, withApplicationAt application: NSObject?, configuration: NSObject?, completionHandler: ObjCBlock?) {
        cannotOpen("URLs")
        if let completionHandler { Dispatch.onMain { Blocks.call(completionHandler, nil, nil) } }
    }

    @ObjCMethod("openApplicationAtURL:configuration:completionHandler:")
    func openApplication(at url: NSObject?, configuration: NSObject?, completionHandler: ObjCBlock?) {
        cannotOpen(url?.as(NSURL.self)?.absoluteString() ?? "an application")
        if let completionHandler { Dispatch.onMain { Blocks.call(completionHandler, nil, nil) } }
    }

    @ObjCMethod("openFile:") func openFile(_ path: String?) -> Bool { cannotOpen(path ?? "a file"); return false }
    @ObjCMethod("openFile:withApplication:")
    func openFile(_ path: String?, withApplication application: String?) -> Bool { openFile(path) }

    /// Whether there is a file at `path`, the app that opens it and its
    /// extension. Perry keeps no list of apps, so only an app's own is
    /// known. As on macOS, the extension is given for a file that is not
    /// there too, and a file with neither extension nor HFS type has the
    /// type "''".
    /// Both object pointers are outputs for bridges such as PyObjC.
    @ObjCMethod("getInfoForFile:application:type:", types: "c40@0:8@16o^@24o^@32")
    func getInfo(forFile path: String?, application: UnsafeMutablePointer<UnsafeMutableRawPointer?>?,
                 type: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Bool {
        var info = stat()
        let exists = path.map { stat($0, &info) == 0 } ?? false
        let isFolder = exists && info.st_mode & S_IFMT == S_IFDIR
        let name = path?.split(separator: "/").last.map(String.init) ?? ""
        let dot = name.lastIndex(of: ".").flatMap { $0 == name.startIndex ? nil : $0 }
        let pathExtension = dot.map { String(name[name.index(after: $0)...]) } ?? ""
        // Without a Launch Services database the running app is the one
        // known handler. Match explicit declarations, including packages.
        let ext = pathExtension.lowercased()
        var handler: String?
        if isFolder && ext == "app" {
            handler = path
        } else if exists && !ext.isEmpty && Documents.declared.contains(where: { declaration in
            declaration.isPackage == isFolder && ["Editor", "Viewer"].contains(declaration.role)
                && declaration.extensions.contains { $0.lowercased() == ext }
        }) {
            let bundle = NSBundle.main().bundlePath()
            if bundle.lowercased().hasSuffix(".app") { handler = bundle }
        }
        application?.pointee = handler?.objCArgument()
        type?.pointee = (pathExtension.isEmpty && exists && !isFolder ? "''" : pathExtension).objCArgument()
        return exists
    }

    // FileManager1 takes an array of URIs and a startup ID. Keep each URI
    // in its own argument, including paths containing commas or quotes.
    private func showInFileViewer(_ urls: [String], folders: Bool = false) -> Bool {
        guard !urls.isEmpty else { return false }
        let service = "org.freedesktop.FileManager1"
        let arguments = ["busctl", "--user", "--timeout=2s", "--quiet", "call", service,
                         "/org/freedesktop/FileManager1", service, folders ? "ShowFolders" : "ShowItems",
                         "ass", String(urls.count)] + urls + [""]
        var argv: [UnsafeMutablePointer<CChar>?] = arguments.map { strdup($0) } + [nil]
        defer { argv.forEach { free($0) } }
        var pid: pid_t = 0
        guard posix_spawnp(&pid, "busctl", nil, nil, &argv, perry_appkit_environment()) == 0 else { return false }
        var status: Int32 = 0
        while waitpid(pid, &status, 0) == -1 {
            if errno != EINTR { return false }
        }
        return status == 0
    }

    @ObjCMethod("selectFile:inFileViewerRootedAtPath:")
    func selectFile(_ path: String?, inFileViewerRootedAtPath root: String?) -> Bool {
        guard let target = path ?? root, target.hasPrefix("/"), !target.utf8.contains(0),
              access(target, F_OK) == 0, let uri = NSURL.make(fileURLWithPath: target)?.absoluteString() else { return false }
        return showInFileViewer([uri], folders: path == nil)
    }

    @ObjCMethod("activateFileViewerSelectingURLs:")
    func activateFileViewer(selecting urls: NSObject?) {
        guard let array = urls?.as(NSArray.self) else { return }
        let items = array.elements.compactMap { item -> String? in
            guard let uri = item.as(NSURL.self)?.absoluteString(), uri.hasPrefix("file:///"),
                  !uri.utf8.contains(0) else { return nil }
            return uri
        }
        if !items.isEmpty && !showInFileViewer(items) { cannotOpen("a file viewer") }
    }

    @ObjCMethod("URLForApplicationWithBundleIdentifier:")
    func urlForApplication(withBundleIdentifier identifier: String?) -> NSObject? {
        let bundle = NSBundle.main()
        guard let identifier, identifier == bundle.bundleIdentifier() else { return nil }
        return NSURL.make(fileURLWithPath: bundle.bundlePath())
    }
    @ObjCMethod("absolutePathForAppBundleWithIdentifier:")
    func absolutePathForAppBundle(withIdentifier identifier: String?) -> String? {
        urlForApplication(withBundleIdentifier: identifier)?.as(NSURL.self)?.path()
    }
    // Use the desktop entry for the default web handler. This identifies
    // the application without launching it or treating it as a Mac bundle.
    // Keep GIO loaded once its object types have been registered.
    nonisolated(unsafe) private static let gio = dlopen("libgio-2.0.so.0", RTLD_NOW | RTLD_LOCAL)

    @ObjCMethod("URLForApplicationToOpenURL:")
    func urlForApplication(toOpen url: NSObject?) -> NSObject? {
        typealias Pointer = UnsafeMutableRawPointer
        typealias Handler = @convention(c) (UnsafePointer<CChar>) -> Pointer?
        typealias Filename = @convention(c) (Pointer) -> UnsafePointer<CChar>?
        typealias Unref = @convention(c) (Pointer) -> Void
        guard let value = Send.object(url?.objcObject, "scheme") else { return nil }
        let scheme = String(objCArgument: value).lowercased()
        guard scheme == "http" || scheme == "https", let library = Self.gio,
              let handler = dlsym(library, "g_app_info_get_default_for_uri_scheme"),
              let filename = dlsym(library, "g_desktop_app_info_get_filename"),
              let unref = dlsym(library, "g_object_unref"),
              let app = scheme.withCString(unsafeBitCast(handler, to: Handler.self)) else { return nil }
        defer { unsafeBitCast(unref, to: Unref.self)(app) }
        guard let path = unsafeBitCast(filename, to: Filename.self)(app), access(path, R_OK) == 0 else { return nil }
        return NSURL.make(fileURLWithPath: String(cString: path))
    }

    @ObjCMethod("URLsForApplicationsToOpenURL:")
    func urlsForApplications(toOpen url: NSObject?) -> NSObject {
        NSMutableArray.of(urlForApplication(toOpen: url).map { [$0] } ?? [])
    }
    // There is no Launch Services database of content type handlers.
    // Match the URL lookup above when no application is registered.
    @ObjCMethod("URLForApplicationToOpenContentType:")
    func urlForApplication(toOpenContentType type: NSObject?) -> NSObject? { nil }
    @ObjCMethod("URLsForApplicationsToOpenContentType:")
    func urlsForApplications(toOpenContentType type: NSObject?) -> NSObject { NSMutableArray.of([]) }
    @ObjCMethod("fullPathForApplication:") func fullPath(forApplication name: String?) -> String? { nil }
    @ObjCMethod("runningApplications") func runningApplications() -> NSObject { NSMutableArray.of([NSRunningApplication.currentApplication()]) }
    @ObjCMethod("frontmostApplication") func frontmostApplication() -> NSObject? { NSRunningApplication.currentApplication() }
    @ObjCMethod("menuBarOwningApplication") func menuBarOwningApplication() -> NSObject? { NSRunningApplication.currentApplication() }
    /// The desktop icon theme and app bundles are read-only here. Report
    /// failure to install or remove a Finder custom icon.
    @ObjCMethod("setIcon:forFile:options:")
    func setIcon(_ image: NSImage?, forFile path: String?, options: UInt) -> Bool { false }

    /// Icons from the desktop's icon theme (FileIcons).
    @ObjCMethod("iconForFile:")
    func icon(forFile path: String?) -> NSObject? {
        // An app's icon is its own, as the Finder shows it.
        if let file = path.flatMap(IconRecord.iconFile) {
            let image = NSImage(contentsOfFile: file)
            image.decodeSize()
            if image.bitmap() != nil {
                image.size = CGSize(width: 32, height: 32)
                return image
            }
        }
        return FileIcons.icon(forMIMEType: path.map(FileIcons.type(ofFile:)) ?? "text/plain")
    }
    @ObjCMethod("iconForContentType:")
    func icon(forContentType type: NSObject?) -> NSObject? {
        if let mime = Send.object(type?.objcObject, "preferredMIMEType") {
            return FileIcons.icon(forMIMEType: String(objCArgument: mime))
        }
        return icon(forFileType: Send.object(type?.objcObject, "identifier").map(String.init(objCArgument:)))
    }
    @ObjCMethod("iconForFileType:")
    func icon(forFileType type: String?) -> NSObject? { FileIcons.icon(forMIMEType: type.map(FileIcons.type(forFileType:)) ?? "text/plain") }
    /// Several files: their icon if they're all of one type, else a
    /// generic document's.
    @ObjCMethod("iconForFiles:")
    func icon(forFiles paths: NSObject?) -> NSObject? {
        let types = Set((paths?.as(NSArray.self)?.elements ?? []).map { String(objCArgument: $0.objcObject) }.map(FileIcons.type(ofFile:)))
        return FileIcons.icon(forMIMEType: types.count == 1 ? types.first! : "application/octet-stream")
    }
    @ObjCMethod("isFilePackageAtPath:") func isFilePackage(atPath path: String?) -> Bool { path?.hasSuffix(".app") ?? false }
    @ObjCMethod("accessibilityDisplayShouldReduceMotion") func reduceMotion() -> Bool { false }
    @ObjCMethod("accessibilityDisplayShouldReduceTransparency") func reduceTransparency() -> Bool { false }
    /// The desktop's contrast setting, from the settings portal.
    @ObjCMethod("accessibilityDisplayShouldIncreaseContrast") func increaseContrast() -> Bool { Appearances.desktop.increasedContrast }
    @ObjCMethod("accessibilityDisplayShouldDifferentiateWithoutColor") func differentiateWithoutColor() -> Bool { false }
    @ObjCMethod("accessibilityDisplayShouldInvertColors") func invertColors() -> Bool { false }
    @ObjCMethod("isVoiceOverEnabled") func isVoiceOverEnabled() -> Bool { false }
    @ObjCMethod("isSwitchControlEnabled") func isSwitchControlEnabled() -> Bool { false }
}

@ObjCClass("NSWorkspaceOpenConfiguration")
open class NSWorkspaceOpenConfiguration: NSObject {
    var activates = true
    var createsNewApplicationInstance = false
    var arguments: NSObject?
    var promptsUserIfNeeded = true
    /// No app claims universal links here: web pages go to the browser.
    var requiresUniversalLinks = false

    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCClassMethod("configuration") static func configuration() -> NSWorkspaceOpenConfiguration { NSWorkspaceOpenConfiguration() }

    @ObjCMethod("activates") func configurationActivates() -> Bool { activates }
    @ObjCMethod("setActivates:") func setActivates(_ value: Bool) { activates = value }
    @ObjCMethod("createsNewApplicationInstance") func configurationCreatesNewApplicationInstance() -> Bool { createsNewApplicationInstance }
    @ObjCMethod("setCreatesNewApplicationInstance:") func setCreatesNewApplicationInstance(_ value: Bool) { createsNewApplicationInstance = value }
    @ObjCMethod("arguments") func configurationArguments() -> NSObject? { arguments }
    @ObjCMethod("setArguments:") func setArguments(_ arguments: NSObject?) { self.arguments = arguments }
    @ObjCMethod("promptsUserIfNeeded") func configurationPromptsUserIfNeeded() -> Bool { promptsUserIfNeeded }
    @ObjCMethod("setPromptsUserIfNeeded:") func setPromptsUserIfNeeded(_ value: Bool) { promptsUserIfNeeded = value }
    @ObjCMethod("requiresUniversalLinks") func configurationRequiresUniversalLinks() -> Bool { requiresUniversalLinks }
    @ObjCMethod("setRequiresUniversalLinks:") func setRequiresUniversalLinks(_ value: Bool) { requiresUniversalLinks = value }
    @ObjCMethod("setAddsToRecentItems:") func setAddsToRecentItems(_ value: Bool) {}
    @ObjCMethod("setHides:") func setHides(_ value: Bool) {}
    @ObjCMethod("setEnvironment:") func setEnvironment(_ environment: NSObject?) {}
}

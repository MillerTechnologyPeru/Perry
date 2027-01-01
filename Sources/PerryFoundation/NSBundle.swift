import CPerryFoundation
import FoundationEssentials
import Glibc
import PerryObjCInterop
import Synchronization

/// A bundle on disk. iOS bundles keep Info.plist, the executable and
/// resources at the top level; macOS bundles keep them under Contents.
final class BundleStorage {
    let path: String
    let contentsPath: String
    let resourcePath: String
    /// The Info.plist's values; a bundle without the file has the ones its
    /// executable embeds or names, found when first asked for.
    private(set) lazy var info: [String: PropertyValue] = infoWithoutFile()
    private let standInExecutable: String?
    /// The Info.plist as an NSDictionary, built once so it keeps its identity.
    private(set) lazy var infoDictionary: id = {
        let dictionary = PropertyValue.dictionary(info).object() ?? Dictionaries.autoreleased([])
        return ObjC.retain(dictionary)!
    }()

    /// `executable` names the executable of a bundle with no Info.plist to
    /// say so: a system framework's, which a provider stands in for.
    init(path: String, executable: String? = nil) {
        self.path = Paths.normalized(path)
        let macOS = FileManager.default.fileExists(atPath: self.path + "/Contents/Info.plist")
        // A Mac framework is versioned: its Info.plist and resources are in
        // Resources, a link to Versions/Current/Resources.
        let versioned = !macOS && FileManager.default.fileExists(atPath: self.path + "/Resources/Info.plist")
        contentsPath = macOS ? self.path + "/Contents" : self.path
        resourcePath = macOS ? contentsPath + "/Resources" : versioned ? self.path + "/Resources" : self.path
        let plist = (try? Data(contentsOf: URL(filePath: (versioned ? resourcePath : contentsPath) + "/Info.plist")))
            .flatMap { try? PropertyListDecoder().decode(PropertyValue.self, from: $0) }
        standInExecutable = executable
        isMacOSLayout = macOS
        if case .dictionary(let values) = plist { info = values }
    }

    let isMacOSLayout: Bool

    /// A tool's embedded Info.plist, else a stand-in framework's names.
    private func infoWithoutFile() -> [String: PropertyValue] {
        if case .dictionary(let values) = BundleStorage.embeddedInfo(forDirectory: path) { return values }
        guard let executable = standInExecutable else { return [:] }
        return ["CFBundleExecutable": .string(executable), "CFBundleName": .string(executable),
                "CFBundleIdentifier": .string("com.apple." + executable)]
    }

    /// A command-line tool's Info.plist, which it keeps in its executable's
    /// __TEXT,__info_plist section (ibtool's names it com.apple.ibtool): the
    /// main bundle's, when the tool's directory is that bundle.
    static func embeddedInfo(forDirectory directory: String) -> PropertyValue? {
        guard let header = Process.mainHeader,
              Paths.normalized(Paths.deletingLastComponent(Process.executablePath)) == directory else { return nil }
        typealias Section = @convention(c) (UnsafeRawPointer?, UnsafePointer<CChar>, UnsafePointer<CChar>, UnsafeMutablePointer<UInt>) -> UnsafePointer<UInt8>?
        guard let system = dlopen("libPerrySystem.so", RTLD_NOW | RTLD_NOLOAD),
              let section = dlsym(system, "_getsectiondata").map({ unsafeBitCast($0, to: Section.self) }) else { return nil }
        var size: UInt = 0
        guard let bytes = section(header, "__TEXT", "__info_plist", &size), size > 0 else { return nil }
        return try? PropertyListDecoder().decode(PropertyValue.self, from: Data(bytes: bytes, count: Int(size)))
    }

    var identifier: String? {
        if case .string(let value) = info["CFBundleIdentifier"] { return value }
        return nil
    }

    /// Whether this is the bundle of a system framework with no directory
    /// here, which a provider or a native framework stands in for.
    var standsIn: Bool { standInExecutable != nil }

    var executablePath: String? {
        guard case .string(let name) = info["CFBundleExecutable"] else { return nil }
        return (isMacOSLayout ? contentsPath + "/MacOS/" : path + "/") + name
    }

    /// The localization directories searched after the unlocalized resources.
    static let localizations = ["Base.lproj", "en.lproj", "English.lproj"]

    /// pathForResource:ofType:inDirectory: — the file name, with the type
    /// appended unless empty, in the resources directory or a subdirectory,
    /// then in the localization directories; an iPhone variant (name~iphone)
    /// is preferred in each.
    func resource(_ name: String?, type: String?, directory: String?) -> String? {
        // No name, with a type: the first resource of the type, as
        // Foundation gives (Xcode finds its frameworks' plug-in data so).
        guard let name, !name.isEmpty else {
            guard let type, !type.isEmpty else { return nil }
            return resources(type: type.hasPrefix(".") ? String(type.dropFirst()) : type, directory: directory).sorted().first
        }
        // The type may come with its dot, as Foundation allows.
        let type = type.map { $0.hasPrefix(".") ? String($0.dropFirst()) : $0 }
        let suffix = type.map { $0.isEmpty ? "" : "." + $0 } ?? ""
        var directoryPath = resourcePath
        if let directory, !directory.isEmpty { directoryPath = Paths.appending(directoryPath, directory) }
        var passes = [[name + "~iphone" + suffix, name + suffix]]
        // An image asked for without a scale is found at one, as on iOS,
        // where "icon" and "png" give icon@2x.png when that is the file
        // there is.
        if let type, ["png", "jpg", "jpeg", "gif"].contains(type.lowercased()), !name.hasSuffix("@2x"), !name.hasSuffix("@3x") {
            passes.append(["@2x", "@3x"].flatMap { [name + $0 + "~iphone" + suffix, name + $0 + suffix] })
        }
        for files in passes {
            for localization in [""] + BundleStorage.localizations {
                let base = localization.isEmpty ? directoryPath : Paths.appending(directoryPath, localization)
                for file in files {
                    let candidate = Paths.appending(base, file)
                    if FileManager.default.fileExists(atPath: candidate) { return candidate }
                }
            }
        }
        BundleTrace.log("\(Paths.lastComponent(path)): no resource \(name)\(suffix) in \(directory ?? "/")")
        return nil
    }

    /// The localizations: the .lproj directories' names, without Base,
    /// which holds resources for every localization. Read once.
    private(set) lazy var localizations: [String] = resources(type: "lproj", directory: nil)
        .map { Paths.deletingPathExtension(Paths.lastComponent($0)) }
        .filter { $0 != "Base" }

    // MARK: Strings tables

    private let tablesLock: UnsafeMutablePointer<pthread_mutex_t> = {
        let lock = UnsafeMutablePointer<pthread_mutex_t>.allocate(capacity: 1)
        pthread_mutex_init(lock, nil)
        return lock
    }()
    private var tables: [String: [String: String]] = [:]
    /// The Objective-C strings contributed by the bundle's loaded tables.
    /// Readers may keep a table value while its bundle is still loaded.
    private var localizedObjects: [String: id] = [:]

    func localizedObject(_ text: String) -> id {
        pthread_mutex_lock(tablesLock)
        defer { pthread_mutex_unlock(tablesLock) }
        if let cached = localizedObjects[text] { return cached }
        let string = Strings.make(text)
        localizedObjects[text] = string
        return string
    }

    deinit {
        localizedObjects.values.forEach { ObjC.release($0) }
        pthread_mutex_destroy(tablesLock)
        tablesLock.deallocate()
    }

    /// The device-specific entries of .stringsdict files, by path.
    private var devices: [String: [String: String]] = [:]

    /// The table in `<table>.strings` in a directory of the resources,
    /// read once.
    private func table(_ name: String, in directory: String) -> [String: String] {
        let path = Paths.appending(Paths.appending(resourcePath, directory), name + ".strings")
        pthread_mutex_lock(tablesLock)
        defer { pthread_mutex_unlock(tablesLock) }
        if let table = tables[path] { return table }
        var table = (try? Data(contentsOf: URL(filePath: path))).flatMap { PropertyLists.stringsTable(Array($0)) } ?? [:]
        // Newer bundles collect all localizations in a single binary
        // property list. Cache each language under its .strings path.
        if directory.hasSuffix(".lproj") {
            let combined = Paths.appending(resourcePath, name + ".loctable")
            if tables[combined] == nil {
                tables[combined] = [:]
                if let data = try? Data(contentsOf: URL(filePath: combined)),
                   let (root, _) = PropertyLists.parse(Array(data)), case .dictionary(let languages) = root {
                    for (language, entry) in languages {
                        guard case .dictionary(let strings) = entry else { continue }
                        let key = combined + "/" + language.replacingOccurrences(of: "_", with: "-")
                        tables[key] = strings.compactMapValues {
                            if case .string(let text) = $0 { return text }
                            return nil
                        }
                    }
                }
            }
            let language = String(directory.dropLast(6)).replacingOccurrences(of: "_", with: "-")
            if let translations = tables[combined + "/" + language] {
                table.merge(translations) { existing, _ in existing }
            }
        }
        tables[path] = table
        return table
    }

    /// The directories a table is looked up in, most preferred first: the
    /// localization asked for, else the user's preferred one the bundle
    /// has, then the development localization, Base, and the unlocalized
    /// resources.
    func localizationDirectories(_ localization: String?, available: [String], development: String) -> [String] {
        var names: [String] = []
        if let localization, !localization.isEmpty {
            names.append(localization)
        } else if let preferred = Bundles.preferred(from: available, preferences: nil) {
            names.append(preferred)
        }
        names += [development, "Base", "en", "English"]
        var directories: [String] = []
        for name in names where !directories.contains(name + ".lproj") {
            directories.append(name + ".lproj")
        }
        return directories + [""]
    }

    /// The string for `key` in `table` (Localizable by default): from the
    /// first of the directories whose table has it.
    func localizedString(_ key: String, table name: String?, directories: [String]) -> String? {
        let name = name.flatMap { $0.isEmpty ? nil : $0 } ?? "Localizable"
        for directory in directories {
            if let value = deviceSpecificString(key, table: name, in: directory) ?? table(name, in: directory)[key] { return value }
        }
        return nil
    }

    /// A .stringsdict entry that varies by device
    /// (NSStringDeviceSpecificRuleType): the Mac's, else the default.
    private func deviceSpecificString(_ key: String, table name: String, in directory: String) -> String? {
        let path = Paths.appending(Paths.appending(resourcePath, directory), name + ".stringsdict")
        pthread_mutex_lock(tablesLock)
        defer { pthread_mutex_unlock(tablesLock) }
        if devices[path] == nil {
            var table: [String: String] = [:]
            if let data = try? Data(contentsOf: URL(filePath: path)), let (value, _) = PropertyLists.parse(Array(data)),
               case .dictionary(let entries) = value {
                for (entryKey, entry) in entries {
                    guard case .dictionary(let rules) = entry, case .dictionary(let variants)? = rules["NSStringDeviceSpecificRuleType"]
                    else { continue }
                    for variant in ["mac", "other"] {
                        if case .string(let text)? = variants[variant] { table[entryKey] = text; break }
                    }
                }
            }
            devices[path] = table
        }
        return devices[path]?[key]
    }

    func resources(type: String?, directory: String?) -> [String] {
        let type = type.map { $0.hasPrefix(".") ? String($0.dropFirst()) : $0 }
        var directoryPath = resourcePath
        if let directory, !directory.isEmpty { directoryPath = Paths.appending(directoryPath, directory) }
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directoryPath)) ?? []
        return names.sorted()
            .filter { type == nil || type!.isEmpty || Paths.pathExtension($0) == type }
            .map { Paths.appending(directoryPath, $0) }
    }
}

enum Bundles {
    /// The first localization in `available` that one of `preferences` (the
    /// user's languages by default) names, matching "en-US" to "en" and
    /// "English" to "en".
    static func preferred(from available: [String], preferences: [String]?) -> String? {
        let languages = preferences ?? Locale.preferredLanguages
        func base(_ name: String) -> String {
            let lowered = name.lowercased()
            if lowered == "english" { return "en" }
            return String(lowered.split(whereSeparator: { $0 == "-" || $0 == "_" }).first ?? Substring(lowered))
        }
        for language in languages {
            if let exact = available.first(where: { $0.lowercased() == language.lowercased() }) { return exact }
            if let close = available.first(where: { base($0) == base(language) }) { return close }
        }
        return nil
    }

    /// When no preference matches: the main bundle's development
    /// localization, if `available` has it.
    static func developmentFallback(in available: [String]) -> String? {
        var region = "en"
        if case .string(let value)? = storage(main)?.info["CFBundleDevelopmentRegion"] { region = value }
        return preferred(from: available, preferences: [region])
    }

    nonisolated(unsafe) static var bundleClass: Class!
    nonisolated(unsafe) static var main: id!
    private static let cache = Mutex<[String: UInt]>([:])

    // Enumeration works on a snapshot so identifier lookups can load other bundles.
    static var byPath: [String: id] {
        cache.withLock { $0 }.mapValues { id(bitPattern: $0)! }
    }

    private static func cached(_ key: String) -> id? {
        cache.withLock { $0[key] }.flatMap { id(bitPattern: $0) }
    }

    static func storage(_ object: id?) -> BundleStorage? {
        Storage.get(object, as: BundleStorage.self)
    }

    /// One NSBundle per path, kept for the life of the process.
    static func bundle(path: String) -> id? {
        var key = standardized(path)
        if let existing = cached(key) { return existing }
        var info = stat()
        if stat(key, &info) != 0, let rooted = darwinRootFile(key) {
            key = rooted
            if let existing = cached(key) { return existing }
        }
        let provided = stat(key, &info) == 0 && info.st_mode & S_IFMT == S_IFDIR ? nil : providedFramework(key)
        guard provided != nil || info.st_mode & S_IFMT == S_IFDIR else { return nil }
        // Read the plist outside the lock. Another thread may publish this path meanwhile.
        let storage = BundleStorage(path: key, executable: provided)
        let address = cache.withLock { entries -> UInt? in
            if let existing = entries[key] { return existing }
            guard let object = Storage.allocate(UnsafeMutableRawPointer(bundleClass)) else { return nil }
            Storage.set(object, storage)
            entries[key] = UInt(bitPattern: object)
            return UInt(bitPattern: object)
        }
        return address.flatMap { id(bitPattern: $0) }
    }

    /// The same path in PERRY_DARWIN_ROOT, a Mac OS X install, if it's
    /// there and not on this machine: Apple's own programs open their
    /// system's bundles by absolute paths, and Perry's file calls answer
    /// them from there.
    static func darwinRootFile(_ path: String) -> String? {
        guard path.hasPrefix("/"), let root = getenv("PERRY_DARWIN_ROOT").map({ String(cString: $0) }), !root.isEmpty else {
            return nil
        }
        var info = stat()
        let rooted = root + path
        return stat(rooted, &info) == 0 ? rooted : nil
    }

    /// A bundle's path with "." and ".." resolved, as CFBundle keeps it:
    /// one bundle for a framework however its path was spelled (Xcode's
    /// load commands reach its frameworks through Contents/MacOS/../../..).
    static func standardized(_ path: String) -> String {
        let normalized = Paths.normalized(path)
        guard normalized.hasPrefix("/"), normalized.contains("/.") else { return normalized }
        var parts: [Substring] = []
        for part in normalized.split(separator: "/") {
            if part == "." { continue }
            if part == ".." { if !parts.isEmpty { parts.removeLast() }; continue }
            parts.append(part)
        }
        return "/" + parts.joined(separator: "/")
    }

    /// The identifiers of system frameworks, and their names.
    static let systemFrameworks: [String: String] = [
        "com.apple.CoreFoundation": "CoreFoundation", "com.apple.Foundation": "Foundation",
        "com.apple.AppKit": "AppKit",
        "com.apple.opengles": "OpenGLES", "com.apple.GLKit": "GLKit", "com.apple.Metal": "Metal",
        "com.apple.MetalKit": "MetalKit", "com.apple.AVFoundation": "AVFoundation",
        "com.apple.CoreLocation": "CoreLocation", "com.apple.CoreGraphics": "CoreGraphics",
        "com.apple.QuartzCore": "QuartzCore", "com.apple.UIKit": "UIKit", "com.apple.CFNetwork": "CFNetwork",
    ]

    /// Resource-only bundles consulted by system frameworks without an
    /// executable image in dyld's loaded framework list.
    static let systemResourceBundles: [String: String] = [
        "com.apple.systemappearance": "/System/Library/CoreServices/SystemAppearance.bundle",
    ]

    /// A bundle already made whose identifier is `identifier`, as
    /// +bundleWithIdentifier: finds bundles the process has opened.
    static func known(identifier: String) -> id? {
        byPath.sorted { $0.key < $1.key }.first { storage($0.value)?.identifier == identifier }?.value
    }

    /// The Mach-O images the loader has loaded, in the order of dyld's image
    /// list: the file of each, and the name dyld's list gives it. The two
    /// differ for a framework standing for the system's, whose name is the
    /// system's path, where no file is.
    static func images() -> [(file: String, name: String)] {
        typealias Count = @convention(c) () -> UInt32
        typealias Text = @convention(c) (UInt32) -> UnsafePointer<CChar>?
        guard let system = dlopen("libPerrySystem.so", RTLD_NOW | RTLD_NOLOAD),
              let countSymbol = dlsym(system, "__dyld_image_count"), let fileSymbol = dlsym(system, "perry_system_image_file"),
              let nameSymbol = dlsym(system, "__dyld_get_image_name") else {
            return []
        }
        let count = unsafeBitCast(countSymbol, to: Count.self)()
        let file = unsafeBitCast(fileSymbol, to: Text.self), name = unsafeBitCast(nameSymbol, to: Text.self)
        var images: [(file: String, name: String)] = []
        for index in 0..<count {
            guard let path = file(index), let named = name(index) else { continue }
            images.append((String(cString: path), String(cString: named)))
        }
        return images
    }

    /// A path with its symbolic links and ".." resolved, if there is a file at it.
    private static func resolved(_ path: String) -> String? {
        guard let resolved = realpath(path, nil) else { return nil }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    /// The files of the Mach-O images the loader has loaded, each with its
    /// symbolic links and ".." resolved.
    static func loadedImages() -> [String] {
        images().compactMap { resolved($0.file) }
    }

    /// The directories of the frameworks the loader has loaded Mach-O
    /// images from, by dyld's image list. A framework standing for the
    /// system's is at the system's path, as its image's name has it: the
    /// bundle there is the one +bundleForClass: gives its classes.
    static func loadedFrameworks() -> [String] {
        var frameworks: [String] = []
        for image in images() {
            guard let path = image.name == image.file ? resolved(image.file) : image.name else { continue }
            // The image's own framework, cut at the last ".framework/" of its
            // resolved path (Xcode loads XcodeEdit through
            // DevToolsInterface.framework/Versions/A/../../../XcodeEdit.framework).
            guard let range = path.range(of: ".framework/", options: .backwards) else { continue }
            let framework = String(path[..<range.lowerBound]) + ".framework"
            if !frameworks.contains(framework) { frameworks.append(framework) }
        }
        return frameworks
    }

    /// The executable's name of a system framework that has no directory
    /// here and that the loader has a provider for
    /// (/System/Library/Frameworks/Metal.framework), or nil. Unity finds
    /// Metal so: it asks for the framework's bundle, loads it, and looks
    /// MTLCreateSystemDefaultDevice up by name; with no bundle it draws
    /// nothing.
    static func providedFramework(_ path: String) -> String? {
        let suffix = ".framework"
        guard path.hasPrefix("/System/Library/"), path.hasSuffix(suffix), let load = BundleLoading.loadLibrary,
              let last = path.split(separator: "/").last else { return nil }
        let name = String(last.dropLast(suffix.count))
        return (path + "/" + name).withCString { load($0) } ? name : nil
    }

}

/// NSBundle.
@ObjCClass("NSBundle")
public final class NSBundle: NSObject {
    /// Set-up after the class is defined.
    override public class func didDefineObjCClass(_ cls: ObjCClass) {
        NSObject.registerObjCCategoryStorageAllocated(cls)
        Bundles.bundleClass = cls.storage
        // The app bundle, or the executable's directory for a bare executable.
        Bundles.main = Bundles.bundle(path: Process.bundlePath ?? Paths.deletingLastComponent(Process.executablePath))
    }

    private var storage: BundleStorage {
        guard let storage = Bundles.storage(objcObject) else { foundationFatal("message sent to an uninitialized NSBundle") }
        return storage
    }

    @ObjCClassMethod("mainBundle")
    static func mainBundle() -> UnsafeMutableRawPointer? { Bundles.main }

    /// The app's classes are all in its executable, and Perry's framework
    /// classes have no bundle of their own: the main bundle.
    /// The bundle of the image defining the class: a framework's, for a
    /// class in one, otherwise the main bundle.
    @ObjCClassMethod("bundleForClass:")
    static func bundle(for cls: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
        var info: (UnsafePointer<CChar>?, UnsafeRawPointer?, UnsafePointer<CChar>?, UnsafeRawPointer?) = (nil, nil, nil, nil)
        guard let cls else { return Bundles.main }
        // The image the runtime registered the class from (Objective-C 1's
        // classes, on i386, it keeps apart from their image), else the one
        // the class is in.
        var image = ObjC.imageName?(cls)
        if image == nil, let addressInfo = ObjC.addressInfo, withUnsafeMutableBytes(of: &info, { addressInfo(cls, $0.baseAddress) }) != 0 {
            image = info.0
        }
        guard let name = image else { return Bundles.main }
        let path = String(cString: name)
        // …/Name.framework/Name: the framework's directory.
        let bytes = Array(path.utf8), marker = Array(".framework/".utf8)
        if bytes.count > marker.count,
           let start = (0...(bytes.count - marker.count)).last(where: { bytes[$0..<$0 + marker.count].elementsEqual(marker) }) {
            return Bundles.bundle(path: String(decoding: bytes[..<(start + marker.count - 1)], as: UTF8.self)) ?? Bundles.main
        }
        // …/Name.bundle/Contents/MacOS/Name: a Mac bundle's (a plug-in's,
        // or the app's own).
        let contents = Array("/Contents/MacOS/".utf8)
        guard bytes.count > contents.count,
              let start = (0...(bytes.count - contents.count)).last(where: { bytes[$0..<$0 + contents.count].elementsEqual(contents) })
        else { return Bundles.main }
        let directory = Bundles.standardized(String(decoding: bytes[..<start], as: UTF8.self))
        if let main = Bundles.storage(Bundles.main), main.path == directory { return Bundles.main }
        return Bundles.bundle(path: directory) ?? Bundles.main
    }

    /// No path or URL gives no bundle, as on Darwin.
    @ObjCClassMethod("bundleWithPath:")
    static func bundle(path: String?) -> UnsafeMutableRawPointer? { path.flatMap { Bundles.bundle(path: $0) } }

    /// The resources of the bundle at a path, without making a bundle of
    /// it first: the class methods of NSBundle's first versions.
    @ObjCClassMethod("pathsForResourcesOfType:inDirectory:")
    static func paths(forResourcesOfType type: String?, inBundle bundlePath: String?) -> NSArray? {
        guard let bundle = bundlePath.flatMap({ Bundles.bundle(path: $0) }), let storage = Bundles.storage(bundle) else {
            return Arrays.owned([])
        }
        return Arrays.owned(storage.resources(type: type, directory: nil).map { Strings.autoreleased($0) })
    }

    @ObjCClassMethod("pathForResource:ofType:inDirectory:")
    static func path(forResource name: String?, ofType type: String?, inBundle bundlePath: String?) -> String? {
        guard let bundle = bundlePath.flatMap({ Bundles.bundle(path: $0) }), let storage = Bundles.storage(bundle) else { return nil }
        return storage.resource(name, type: type, directory: nil)
    }

    @ObjCClassMethod("bundleWithURL:")
    static func bundle(url: NSURL?) -> UnsafeMutableRawPointer? { url.flatMap { Bundles.bundle(path: $0.url.path(percentEncoded: false)) } }

    /// The bundle at the path, made once: the receiver, newly allocated,
    /// is set aside for it.
    @ObjCMethod("initWithPath:")
    func initialize(path: String?) -> UnsafeMutableRawPointer? { path.flatMap { Bundles.bundle(path: $0) } }

    @ObjCMethod("initWithURL:")
    func initialize(url: NSURL?) -> UnsafeMutableRawPointer? { url.flatMap { Bundles.bundle(path: $0.url.path(percentEncoded: false)) } }

    /// The app's own frameworks, which Darwin has loaded with it.
    static func frameworkBundles() -> [UnsafeMutableRawPointer] {
        guard let main = Bundles.storage(Bundles.main) else { return [] }
        // The frameworks images were loaded from, as Darwin's: a Mac app's
        // are in Contents/Frameworks and wherever else it links them (Xcode
        // 4's SharedFrameworks), and Xcode 4 finds its plug-ins' extension
        // points in theirs. Then the app's own, an iOS app's Frameworks.
        let frameworks = main.path + "/Frameworks"
        let own = ((try? FileManager.default.contentsOfDirectory(atPath: frameworks)) ?? []).sorted()
            .filter { $0.hasSuffix(".framework") }.map { frameworks + "/" + $0 }
        var paths: [String] = []
        // A path with no directory has a bundle only when it is a system
        // framework's that something loaded stands for.
        for path in Bundles.loadedFrameworks() + own where !paths.contains(path) {
            paths.append(path)
        }
        return paths.compactMap { Bundles.bundle(path: $0) }
    }

    /// The main bundle: no other non-framework bundles are loaded.
    @ObjCClassMethod("allBundles")
    static func allBundles() -> UnsafeMutableRawPointer? { Arrays.autoreleased([Bundles.main].compactMap { $0 }) }

    @ObjCClassMethod("allFrameworks")
    static func allFrameworks() -> UnsafeMutableRawPointer? { Arrays.autoreleased(frameworkBundles()) }

    @ObjCClassMethod("bundleWithIdentifier:")
    static func bundle(identifier: String?) -> UnsafeMutableRawPointer? {
        guard let identifier, let main = Bundles.storage(Bundles.main) else { return nil }
        if main.identifier == identifier { return Bundles.main }
        // A bundle the program has opened: a resource bundle is found by
        // its identifier once it has been made from its path.
        if let known = Bundles.known(identifier: identifier) { return known }
        // The app's own frameworks, which Darwin has loaded with it.
        let frameworks = main.path + "/Frameworks"
        for name in (try? FileManager.default.contentsOfDirectory(atPath: frameworks)) ?? [] where name.hasSuffix(".framework") {
            if let bundle = Bundles.bundle(path: frameworks + "/" + name), Bundles.storage(bundle)?.identifier == identifier {
                return bundle
            }
        }
        // A system framework a provider stands in for, by its identifier:
        // Mapbox GL finds OpenGLES this way, to look the GL functions up in.
        if let name = Bundles.systemFrameworks[identifier], let bundle = Bundles.bundle(path: "/System/Library/Frameworks/" + name + ".framework") {
            return bundle
        }
        if let path = Bundles.systemResourceBundles[identifier], let bundle = Bundles.bundle(path: path),
           Bundles.storage(bundle)?.identifier == identifier {
            return bundle
        }
        // A framework the process has loaded from anywhere (Xcode's, from
        // /Developer/Library/PrivateFrameworks through @rpath), as Darwin
        // finds those too.
        for framework in Bundles.loadedFrameworks() {
            if let bundle = Bundles.bundle(path: framework), Bundles.storage(bundle)?.identifier == identifier {
                return bundle
            }
        }
        return nil
    }

    // Bundles live for the whole process.
    @ObjCMethod("retain") func retain() -> UnsafeMutableRawPointer { objcObject }
    @ObjCMethod("release", types: "Vv16@0:8") func release() {}
    @ObjCMethod("autorelease") func autorelease() -> UnsafeMutableRawPointer { objcObject }

    @ObjCMethod("bundlePath") func bundlePath() -> String { storage.path }
    @ObjCMethod("bundleURL") func bundleURL() -> NSURL? { URLs.wrapped(URL(filePath: storage.path, directoryHint: .isDirectory)) }
    @ObjCMethod("resourcePath") func resourcePath() -> String { storage.resourcePath }
    @ObjCMethod("resourceURL") func resourceURL() -> NSURL? { URLs.wrapped(URL(filePath: storage.resourcePath, directoryHint: .isDirectory)) }
    @ObjCMethod("executablePath") func executablePath() -> String? { storage.executablePath }
    // The standard folders inside a bundle, whether or not they exist: a Mac
    // bundle's under Contents, an iOS bundle's at its top level.
    @ObjCMethod("builtInPlugInsPath") func builtInPlugInsPath() -> String { storage.contentsPath + "/PlugIns" }
    @ObjCMethod("builtInPlugInsURL") func builtInPlugInsURL() -> NSURL? { folderURL(builtInPlugInsPath()) }
    @ObjCMethod("privateFrameworksPath") func privateFrameworksPath() -> String { storage.contentsPath + "/Frameworks" }
    @ObjCMethod("privateFrameworksURL") func privateFrameworksURL() -> NSURL? { folderURL(privateFrameworksPath()) }
    @ObjCMethod("sharedFrameworksPath") func sharedFrameworksPath() -> String { storage.contentsPath + "/SharedFrameworks" }
    @ObjCMethod("sharedFrameworksURL") func sharedFrameworksURL() -> NSURL? { folderURL(sharedFrameworksPath()) }
    @ObjCMethod("sharedSupportPath") func sharedSupportPath() -> String { storage.contentsPath + "/SharedSupport" }
    @ObjCMethod("sharedSupportURL") func sharedSupportURL() -> NSURL? { folderURL(sharedSupportPath()) }
    private func folderURL(_ path: String) -> NSURL? { URLs.wrapped(URL(filePath: path, directoryHint: .isDirectory)) }
    /// Where the App Store's receipt is: a Mac app's in Contents/_MASReceipt,
    /// as the Mac App Store installs it; an iOS app's in StoreKit, where
    /// there is none.
    @ObjCMethod("appStoreReceiptURL")
    func appStoreReceiptURL() -> NSURL? {
        let path = storage.isMacOSLayout ? storage.contentsPath + "/_MASReceipt/receipt" : storage.path + "/StoreKit/receipt"
        return URLs.wrapped(URL(filePath: path))
    }
    @ObjCMethod("executableURL") func executableURL() -> NSURL? { URLs.wrapped(storage.executablePath.map { URL(filePath: $0) }) }

    /// An executable beside the bundle's own (in Contents/MacOS), if there
    /// is one by that name.
    @ObjCMethod("pathForAuxiliaryExecutable:")
    func pathForAuxiliaryExecutable(_ name: String) -> String? {
        guard let executable = storage.executablePath, let slash = executable.lastIndex(of: "/") else { return nil }
        let path = String(executable[..<slash]) + "/" + name
        return access(path, F_OK) == 0 ? path : nil
    }

    @ObjCMethod("URLForAuxiliaryExecutable:")
    func urlForAuxiliaryExecutable(_ name: String) -> NSURL? {
        URLs.wrapped(pathForAuxiliaryExecutable(name).map { URL(filePath: $0) })
    }
    @ObjCMethod("bundleIdentifier") func bundleIdentifier() -> String? { storage.identifier }
    /// The main bundle is; another is once it has been loaded, by -load or
    /// by the loader with the program that links it, as an app's own
    /// frameworks are (OmniBase finds the bundle of a framework's code
    /// among the loaded ones).
    @ObjCMethod("isLoaded") func isLoaded() -> Bool {
        guard let path = storage.executablePath, BundleLoading.loadLibrary != nil else { return true }
        // What stands in for a system framework was loaded before its bundle was made.
        if objcObject == Bundles.main || storage.standsIn || BundleLoading.loaded.contains(path) { return true }
        guard let resolved = realpath(path, nil) else { return false }
        defer { free(resolved) }
        return Bundles.loadedImages().contains(String(cString: resolved))
    }
    /// A bundle's executable that isn't loaded yet, a framework the app
    /// opens while it runs, is loaded by the loader with what it links.
    @ObjCMethod("load") func load() -> Bool {
        guard let path = storage.executablePath, let load = BundleLoading.loadLibrary else { return true }
        guard path.withCString({ load($0) }) else { return false }
        BundleLoading.loaded.insert(path)
        return true
    }
    /// -load, with NSExecutableLoadError (3587) when the executable couldn't
    /// be loaded.
    @ObjCMethod("loadAndReturnError:")
    func load(error: UnsafeMutablePointer<id?>?) -> Bool {
        if load() { return true }
        error?.pointee = Errors.autoreleased(domain: Errors.cocoaDomain, code: 3587,
                                             description: "The bundle “\(storage.executablePath ?? "")” couldn’t be loaded.")
        return false
    }
    /// Whether the bundle has an executable that could be loaded:
    /// NSExecutableNotLoadableError (3584) when it names one that isn't there.
    @ObjCMethod("preflightAndReturnError:")
    func preflight(error: UnsafeMutablePointer<id?>?) -> Bool {
        guard let path = storage.executablePath, access(path, F_OK) != 0 else { return true }
        error?.pointee = Errors.autoreleased(domain: Errors.cocoaDomain, code: 3584,
                                             description: "The bundle’s executable “\(path)” couldn’t be found.")
        return false
    }
    /// Code once loaded stays, as Darwin's Objective-C code does: unloading
    /// answers that it could not.
    @ObjCMethod("unload") func unload() -> Bool { false }

    /// The class Info.plist names as principal, else the one named as the
    /// bundle's executable is: a framework's first class is, by convention,
    /// the one it is named for.
    /// The class of that name: every class loaded is found, whichever
    /// bundle it came with.
    @ObjCMethod("classNamed:")
    func classNamed(_ name: String) -> UnsafeMutableRawPointer? {
        if let known = name.withCString({ ObjC.getClass($0) }) { return UnsafeMutableRawPointer(known) }
        guard load() else { return nil }
        return name.withCString { ObjC.getClass($0) }.map { UnsafeMutableRawPointer($0) }
    }

    @ObjCMethod("principalClass")
    func principalClass() -> UnsafeMutableRawPointer? {
        // The bundle's code is loaded first, as Darwin's does: plug-ins
        // (Xcode's diagram layouters) are asked for their class unloaded.
        _ = load()
        let key = Strings.make("NSPrincipalClass")
        defer { ObjC.release(key) }
        let named = Dictionaries.value(storage.infoDictionary, for: key).flatMap { Strings.value(of: $0) }
        let executable = storage.executablePath.map { String($0.split(separator: "/").last ?? "") }
        for name in [named, executable].compactMap({ $0 }) where !name.isEmpty {
            if let cls = name.withCString({ ObjC.getClass($0) }) { return UnsafeMutableRawPointer(cls) }
        }
        // Else the first class the executable defines, as Darwin's is:
        // Interface Builder's Carbon placeholder names a class it doesn't have.
        guard let path = storage.executablePath, let copy = ObjC.classNamesForImage else { return nil }
        var count: UInt32 = 0
        guard let names = path.withCString({ copy($0, &count) }) else { return nil }
        defer { free(names) }
        guard count > 0, let first = names[0], let cls = ObjC.getClass(first) else { return nil }
        return UnsafeMutableRawPointer(cls)
    }

    @ObjCMethod("infoDictionary")
    func infoDictionary() -> NSDictionary { NSDictionary(objCArgument: storage.infoDictionary) }

    /// The info dictionary; its localized InfoPlist.strings aren't merged.
    @ObjCMethod("localizedInfoDictionary")
    func localizedInfoDictionary() -> NSDictionary { infoDictionary() }

    /// The localized value from InfoPlist.strings when there is one, as
    /// Darwin gives it: iWeb's Info.plist has no CFBundleName, only its
    /// English.lproj does.
    @ObjCMethod("objectForInfoDictionaryKey:")
    func object(forInfoDictionaryKey key: ObjCObject) -> ObjCObject? {
        if let name = Strings.value(of: key.id) {
            let directories = storage.localizationDirectories(nil, available: storage.localizations,
                                                              development: developmentLocalization() ?? "en")
            if let localized = storage.localizedString(name, table: "InfoPlist", directories: directories) {
                return ObjCObject(Strings.autoreleased(localized))
            }
        }
        let value = Dictionaries.value(storage.infoDictionary, for: key.id)
        if BundleTrace.on {
            let described = value.flatMap { Strings.value(of: ObjC.send($0, ObjC.selector("description"))) } ?? "nil"
            BundleTrace.log("\(Paths.lastComponent(storage.path)): info \(Strings.value(of: key.id) ?? "?") = \(described.prefix(200))")
        }
        return value.map(ObjCObject.init)
    }

    @ObjCMethod("developmentLocalization")
    func developmentLocalization() -> String? {
        if case .string(let value) = storage.info["CFBundleDevelopmentRegion"] { return value }
        return "en"
    }

    /// The localizations the bundle has: its .lproj directories' names,
    /// without Base, which holds resources for every localization.
    @ObjCMethod("localizations")
    func localizations() -> NSArray {
        Arrays.owned(storage.localizations.map { Strings.autoreleased($0) })
    }

    /// The localizations used: the first of the user's languages the bundle
    /// has, else its development localization.
    @ObjCMethod("preferredLocalizations")
    func preferredLocalizations() -> NSArray {
        let chosen = Bundles.preferred(from: storage.localizations, preferences: nil) ?? developmentLocalization() ?? "en"
        return Arrays.owned([Strings.autoreleased(chosen)])
    }

    @ObjCClassMethod("preferredLocalizationsFromArray:")
    static func preferredLocalizations(from localizations: NSArray?) -> NSArray {
        preferredLocalizations(from: localizations, forPreferences: nil)
    }

    @ObjCClassMethod("preferredLocalizationsFromArray:forPreferences:")
    static func preferredLocalizations(from localizations: NSArray?, forPreferences preferences: NSArray?) -> NSArray {
        let available = Arrays.elements(localizations?.objcObject).compactMap(Strings.value(of:))
        let chosen = Bundles.preferred(from: available, preferences: preferences.map {
            Arrays.elements($0.objcObject).compactMap(Strings.value(of:))
        }) ?? Bundles.developmentFallback(in: available)
        return Arrays.owned(chosen.map { [Strings.autoreleased($0)] } ?? [])
    }

    // MARK: Resources

    @ObjCMethod("pathForResource:ofType:")
    func path(forResource name: String?, ofType type: String?) -> String? {
        storage.resource(name, type: type, directory: nil)
    }

    /// AppKit's: an image of the name, with an extension or with each image
    /// type NSImage reads.
    @ObjCMethod("pathForImageResource:")
    func path(forImageResource name: String?) -> String? {
        guard let name else { return nil }
        if name.contains("."), let found = storage.resource(name, type: nil, directory: nil) { return found }
        for type in ["tiff", "tif", "png", "icns", "jpg", "jpeg", "gif", "pdf", "bmp", "pict"] {
            if let found = storage.resource(name, type: type, directory: nil) { return found }
        }
        return nil
    }

    @ObjCMethod("URLForImageResource:")
    func url(forImageResource name: String?) -> NSURL? {
        URLs.wrapped(path(forImageResource: name).map { URL(filePath: $0) })
    }

    /// AppKit's: a sound of the name, with an extension or with each sound
    /// type NSSound reads.
    @ObjCMethod("pathForSoundResource:")
    func path(forSoundResource name: String?) -> String? {
        guard let name else { return nil }
        if name.contains("."), let found = storage.resource(name, type: nil, directory: nil) { return found }
        for type in ["aiff", "aif", "wav", "caf", "mp3", "m4a", "snd"] {
            if let found = storage.resource(name, type: type, directory: nil) { return found }
        }
        return nil
    }

    @ObjCMethod("pathForResource:ofType:inDirectory:")
    func path(forResource name: String?, ofType type: String?, inDirectory directory: String?) -> String? {
        storage.resource(name, type: type, directory: directory)
    }

    /// A localization's resource: in its .lproj, else as for no localization.
    @ObjCMethod("pathForResource:ofType:inDirectory:forLocalization:")
    func path(forResource name: String?, ofType type: String?, inDirectory directory: String?, forLocalization localization: String?) -> String? {
        if let localization, !localization.isEmpty,
           let path = storage.resource(name, type: type, directory: Paths.appending(directory ?? "", localization + ".lproj")) {
            return path
        }
        return storage.resource(name, type: type, directory: directory)
    }

    @ObjCMethod("URLForResource:withExtension:")
    func url(forResource name: String?, withExtension type: String?) -> NSURL? {
        URLs.wrapped(storage.resource(name, type: type, directory: nil).map { URL(filePath: $0) })
    }

    @ObjCMethod("URLForResource:withExtension:subdirectory:")
    func url(forResource name: String?, withExtension type: String?, subdirectory: String?) -> NSURL? {
        URLs.wrapped(storage.resource(name, type: type, directory: subdirectory).map { URL(filePath: $0) })
    }

    /// A resource in a localization's folder, else outside any (Xcode 4
    /// finds its plug-ins' .xcplugindata so).
    @ObjCMethod("URLForResource:withExtension:subdirectory:localization:")
    func url(forResource name: String?, withExtension type: String?, subdirectory: String?, localization: String?) -> NSURL? {
        URLs.wrapped(path(forResource: name, ofType: type, inDirectory: subdirectory, forLocalization: localization).map { URL(filePath: $0) })
    }

    @ObjCMethod("URLsForResourcesWithExtension:subdirectory:")
    func urls(forResourcesWithExtension type: String?, subdirectory: String?) -> NSArray {
        Arrays.owned(storage.resources(type: type, directory: subdirectory).compactMap { URLs.autoreleased(URL(filePath: $0)) })
    }

    @ObjCMethod("pathsForResourcesOfType:inDirectory:")
    func paths(forResourcesOfType type: String?, inDirectory directory: String?) -> NSArray {
        Arrays.owned(storage.resources(type: type, directory: directory).map { Strings.autoreleased($0) })
    }

    @ObjCMethod("pathsForResourcesOfType:inDirectory:forLocalization:")
    func paths(forResourcesOfType type: String?, inDirectory directory: String?, forLocalization localization: String?) -> NSArray {
        Arrays.owned(storage.resources(type: type, directory: directory, localization: localization).map { Strings.autoreleased($0) })
    }

    @ObjCMethod("URLsForResourcesWithExtension:subdirectory:localization:")
    func urls(forResourcesWithExtension type: String?, subdirectory: String?, localization: String?) -> NSArray {
        Arrays.owned(storage.resources(type: type, directory: subdirectory, localization: localization)
            .compactMap { URLs.autoreleased(URL(filePath: $0)) })
    }

    /// The bundle at a URL's resources, without keeping a bundle for it.
    @ObjCClassMethod("URLForResource:withExtension:subdirectory:inBundleWithURL:")
    static func url(forResource name: String?, withExtension type: String?, subdirectory: String?, inBundleWith bundleURL: NSURL?) -> NSURL? {
        guard let bundle = bundleURL.flatMap({ Bundles.bundle(path: $0.url.path(percentEncoded: false)) }),
              let storage = Bundles.storage(bundle) else { return nil }
        return URLs.wrapped(storage.resource(name, type: type, directory: subdirectory).map { URL(filePath: $0) })
    }

    @ObjCClassMethod("URLsForResourcesWithExtension:subdirectory:inBundleWithURL:")
    static func urls(forResourcesWithExtension type: String?, subdirectory: String?, inBundleWith bundleURL: NSURL?) -> NSArray? {
        guard let bundle = bundleURL.flatMap({ Bundles.bundle(path: $0.url.path(percentEncoded: false)) }),
              let storage = Bundles.storage(bundle) else { return nil }
        let localization = Bundles.preferred(from: storage.localizations, preferences: nil)
            ?? Bundles.developmentFallback(in: storage.localizations)
        return Arrays.owned(storage.resources(type: type, directory: subdirectory, localization: localization)
            .compactMap { URLs.autoreleased(URL(filePath: $0)) })
    }

    /// The CPU types the executable has code for (NSBundleExecutableArchitecture…),
    /// from its Mach-O header or its fat header's architectures.
    @ObjCMethod("executableArchitectures")
    func executableArchitectures() -> NSArray? {
        guard let path = storage.executablePath, let file = fopen(path, "rb") else { return nil }
        defer { fclose(file) }
        var header = [UInt8](repeating: 0, count: 4096)
        let count = fread(&header, 1, header.count, file)
        guard count >= 8 else { return nil }
        func little(_ offset: Int) -> UInt32 {
            (0..<4).reduce(UInt32(0)) { $0 | UInt32(header[offset + $1]) << (8 * UInt32($1)) }
        }
        func big(_ offset: Int) -> UInt32 {
            (0..<4).reduce(UInt32(0)) { $0 << 8 | UInt32(header[offset + $1]) }
        }
        var types: [UInt32] = []
        switch big(0) {
        case 0xcafe_babe, 0xcafe_babf:  // FAT_MAGIC, FAT_MAGIC_64: 20- or 32-byte entries
            let size = big(0) == 0xcafe_babe ? 20 : 32
            for index in 0..<Int(min(big(4), 64)) where 8 + (index + 1) * size <= count {
                types.append(big(8 + index * size))
            }
        default:
            // MH_MAGIC and MH_MAGIC_64, as the file stores them.
            guard [0xfeed_face, 0xfeed_facf].contains(little(0)) else { return nil }
            types.append(little(4))
        }
        return Arrays.owned(types.compactMap { Numbers.make(nil, .signed(Int64(Int32(bitPattern: $0)))) })
    }

    /// The string in the localization of `localizations` the user prefers.
    @ObjCMethod("localizedStringForKey:value:table:localizations:")
    func localizedString(forKey key: ObjCObject?, value: ObjCObject?, table: String?, localizations: NSArray?) -> UnsafeMutableRawPointer? {
        let given = Arrays.elements(localizations?.objcObject).compactMap(Strings.value(of:))
        let chosen = Bundles.preferred(from: given, preferences: nil) ?? Bundles.developmentFallback(in: given) ?? given.first
        return localizedString(forKey: key, value: value, table: table, localization: chosen)
    }

    @ObjCMethod("localizedStringForKey:value:table:")
    func localizedString(forKey key: ObjCObject?, value: ObjCObject?, table: String?) -> UnsafeMutableRawPointer? {
        localizedString(forKey: key, value: value, table: table, localization: nil)
    }

    @ObjCMethod("localizedStringForKey:value:table:localization:")
    func localizedString(forKey key: ObjCObject?, value: ObjCObject?, table: String?, localization: String?) -> UnsafeMutableRawPointer? {
        guard let key, let text = Strings.value(of: key.id) else { return value?.id ?? Strings.autoreleased("") }
        if let translation = localizedTranslation(forKey: text, table: table, localization: localization) {
            return storage.localizedObject(translation)
        }
        if let value, let fallback = Strings.value(of: value.id), !fallback.isEmpty { return value.id }
        return key.id
    }

    private func localizedTranslation(forKey key: String, table: String?, localization: String?) -> String? {
        let directories = storage.localizationDirectories(localization, available: storage.localizations,
                                                          development: developmentLocalization() ?? "en")
        let translation = storage.localizedString(key, table: table, directories: directories)
        if translation == nil {
            BundleTrace.log("\(bundlePath()): no string \(key) in table \(table ?? "Localizable") of \(directories)")
        }
        return translation
    }

    /// The localized string's inline Markdown, as Foundation reads strings
    /// tables: emphasis, code, links and ^[…](…) attributes, with its
    /// whitespace kept and what cannot be parsed left as text, in the
    /// localization's language (NSLanguage). Foundation inflects the text
    /// that asks to be (NSInflect) and drops the request; with no grammar
    /// engine here the text stays as written.
    @ObjCMethod("localizedAttributedStringForKey:value:table:localization:")
    func localizedAttributedString(forKey key: String, value: String?, table: String?, localization: String?) -> id? {
        let fallback = value.flatMap { $0.isEmpty ? nil : $0 } ?? key
        let text = localizedTranslation(forKey: key, table: table, localization: localization) ?? fallback
        let options = MarkdownOptionsStorage()
        options.interpretedSyntax = Markdown.Syntax.inlineOnlyPreservingWhitespace.rawValue
        options.allowsExtendedAttributes = true
        options.failurePolicy = 1
        let storage = MarkdownObjects.storage(text, options: options, baseURL: nil, error: nil)
            ?? AttributedStorage(units: Array(text.utf16), attributes: nil)
        let language = localization.flatMap { $0.isEmpty ? nil : $0 }
            ?? Bundles.preferred(from: self.storage.localizations, preferences: nil) ?? developmentLocalization() ?? "en"
        let languageKey = Strings.autoreleased("NSLanguage"), inflect = Strings.autoreleased("NSInflect")
        let languageValue = Strings.autoreleased(language)
        storage.update(NSRange(location: 0, length: storage.units.count)) { entries in
            entries.filter { !AttributedStorage.equal($0.key, inflect) && !AttributedStorage.equal($0.key, languageKey) }
                + [(key: languageKey, value: languageValue)]
        }
        return ObjC.autorelease(AttributedStrings.make(storage, mutable: false))
    }

    /// The localized string, as an attributed string of its Markdown.
    @ObjCMethod("localizedAttributedStringForKey:value:table:")
    func localizedAttributedString(forKey key: String, value: String?, table: String?) -> id? {
        localizedAttributedString(forKey: key, value: value, table: table, localization: nil)
    }
}

extension BundleStorage {
    /// The resources of a type outside any localization, then those in a
    /// localization's .lproj, as Darwin lists both.
    func resources(type: String?, directory: String?, localization: String?) -> [String] {
        let unlocalized = resources(type: type, directory: directory)
        guard let localization, !localization.isEmpty else { return unlocalized }
        return unlocalized + resources(type: type, directory: Paths.appending(directory ?? "", localization + ".lproj"))
    }
}

/// With PERRY_BUNDLE_TRACE set, the info dictionary keys asked for, with
/// their values, and the resources looked for but not found.
enum BundleTrace {
    nonisolated(unsafe) static let on = getenv("PERRY_BUNDLE_TRACE") != nil

    static func log(_ line: @autoclosure () -> String) {
        guard on else { return }
        let text = "perry: bundle: " + line() + "\n"
        text.withCString { _ = write(2, $0, strlen($0)) }
    }
}

/// The loader's way to load a Mach-O library while the program runs.
enum BundleLoading {
    nonisolated(unsafe) static var loadLibrary: (@convention(c) (UnsafePointer<CChar>?) -> Bool)?
    /// The executables of the bundles loaded so.
    nonisolated(unsafe) static var loaded: Set<String> = []
}

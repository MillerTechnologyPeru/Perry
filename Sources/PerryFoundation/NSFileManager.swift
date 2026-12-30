import CPerryFoundation
import FoundationEssentials
import Glibc
import PerryObjCInterop
import Synchronization

/// NSFileManager over swift-foundation's FileManager.
enum FileManagers {
    nonisolated(unsafe) static var managerClass: Class!
    nonisolated(unsafe) static var defaultManager: id!


    static func isDirectory(_ path: String) -> Bool? {
        var info = stat()
        guard stat(path, &info) == 0 else { return nil }
        return info.st_mode & S_IFMT == S_IFDIR
    }

    /// NSSearchPathDirectory values apps ask for, in the user's home.
    static func directory(_ kind: UInt) -> String? {
        let home = getenv("HOME").map { String(cString: $0) } ?? "/"
        // Every domain's directory is the home's, as an app's sandbox has them.
        switch kind {
        case 1, 100: return home + "/Applications"              // NSApplicationDirectory, NSAllApplicationsDirectory
        case 2: return home + "/Applications/Demos"             // NSDemoApplicationDirectory
        case 3: return home + "/Developer/Applications"         // NSDeveloperApplicationDirectory
        case 4: return home + "/Applications/Utilities"         // NSAdminApplicationDirectory
        case 5, 101: return home + "/Library"                   // NSLibraryDirectory, NSAllLibrariesDirectory
        case 6: return home + "/Developer"                      // NSDeveloperDirectory
        case 7: return "/" + home.split(separator: "/").dropLast().joined(separator: "/")   // NSUserDirectory: the homes' folder
        case 8: return home + "/Library/Documentation"          // NSDocumentationDirectory
        case 9: return home + "/Documents"                      // NSDocumentDirectory
        case 10: return home + "/Library/CoreServices"          // NSCoreServiceDirectory
        case 11: return home + "/Library/Autosave Information"  // NSAutosavedInformationDirectory
        case 12: return home + "/Desktop"                       // NSDesktopDirectory
        case 13: return home + "/Library/Caches"                // NSCachesDirectory
        case 14: return home + "/Library/Application Support"   // NSApplicationSupportDirectory
        case 15: return home + "/Downloads"                     // NSDownloadsDirectory
        case 16: return home + "/Library/Input Methods"         // NSInputMethodsDirectory
        case 17: return home + "/Movies"                        // NSMoviesDirectory
        case 18: return home + "/Music"                         // NSMusicDirectory
        case 19: return home + "/Pictures"                      // NSPicturesDirectory
        case 20: return home + "/Library/Printers/PPDs"         // NSPrinterDescriptionDirectory
        case 21: return home + "/Public"                        // NSSharedPublicDirectory
        case 22: return home + "/Library/PreferencePanes"       // NSPreferencePanesDirectory
        case 23: return home + "/Library/Application Scripts"   // NSApplicationScriptsDirectory
        case 102: return home + "/.Trash"                       // NSTrashDirectory
        default: return nil
        }
    }

    /// The directories a search of several domains gives: the one in the
    /// home first, as before, then for the local domain (NSLocalDomainMask)
    /// the directory at the root, as a Mac has it: /Applications,
    /// /Library and the folders in it. An app run from /Applications finds
    /// itself there, and apps that take the first directory get the one in
    /// their home as they did.
    static func directories(_ kind: UInt, _ domains: UInt) -> [String] {
        guard let home = directory(kind) else { return [] }
        if domains & 8 != 0, kind == 5 || kind == 101 {
            var paths = domains & 1 != 0 ? [home] : []
            if domains & 2 != 0, let local = localDirectory(kind) { paths.append(local) }
            paths.append("/System/Library")
            return paths
        }
        guard domains & 2 != 0, let local = localDirectory(kind), local != home else { return [home] }
        return [home, local]
    }

    /// A standard directory in the local domain, nil for one that's only
    /// a user's, such as Documents or Desktop.
    static func localDirectory(_ kind: UInt) -> String? {
        switch kind {
        case 1, 100: return "/Applications"
        case 2: return "/Applications/Demos"
        case 3: return "/Developer/Applications"
        case 4: return "/Applications/Utilities"
        case 5, 101: return "/Library"
        case 6: return "/Developer"
        case 8: return "/Library/Documentation"
        case 10: return "/Library/CoreServices"
        case 13: return "/Library/Caches"
        case 14: return "/Library/Application Support"
        case 16: return "/Library/Input Methods"
        case 20: return "/Library/Printers/PPDs"
        case 22: return "/Library/PreferencePanes"
        default: return nil
        }
    }
}

/// Item attribute keys and file types.
@ObjCConstants
enum FileAttributes {
    static let NSFileType = "NSFileType"
    static let NSFileTypeDirectory = "NSFileTypeDirectory"
    static let NSFileTypeRegular = "NSFileTypeRegular"
    static let NSFileTypeSymbolicLink = "NSFileTypeSymbolicLink"
    static let NSFileSize = "NSFileSize"
    static let NSFileModificationDate = "NSFileModificationDate"
    static let NSFilePosixPermissions = "NSFilePosixPermissions"
    /// HFS type and creator codes, which Linux's files have no place for:
    /// setting them changes nothing, and they read as 0.
    static let NSFileHFSTypeCode = "NSFileHFSTypeCode"
    static let NSFileHFSCreatorCode = "NSFileHFSCreatorCode"
    static let NSFileImmutable = "NSFileImmutable"
    static let NSFileSystemSize = "NSFileSystemSize"
    static let NSFileSystemFreeSize = "NSFileSystemFreeSize"
    static let NSFileSystemNodes = "NSFileSystemNodes"
    static let NSFileSystemFreeNodes = "NSFileSystemFreeNodes"
    static let NSFileSystemNumber = "NSFileSystemNumber"
    static let NSFileSystemFileNumber = "NSFileSystemFileNumber"
    static let NSFileOwnerAccountName = "NSFileOwnerAccountName"
    static let NSFileOwnerAccountID = "NSFileOwnerAccountID"
    static let NSFileGroupOwnerAccountName = "NSFileGroupOwnerAccountName"
    static let NSFileGroupOwnerAccountID = "NSFileGroupOwnerAccountID"
    static let NSFileTypeCharacterSpecial = "NSFileTypeCharacterSpecial"
    static let NSFileTypeBlockSpecial = "NSFileTypeBlockSpecial"
    static let NSFileTypeSocket = "NSFileTypeSocket"
    static let NSFileTypeUnknown = "NSFileTypeUnknown"
    /// Keys Linux's files have no value for, named for a program's sets
    /// and dictionaries of keys (Xcode 4 makes a set of every key).
    static let NSFileAppendOnly = "NSFileAppendOnly"
    static let NSFileBusy = "NSFileBusy"
    static let NSFileDeviceIdentifier = "NSFileDeviceIdentifier"
    static let NSFileExtensionHidden = "NSFileExtensionHidden"
    static let NSFileReferenceCount = "NSFileReferenceCount"
}

/// NSFileManager.
@ObjCClass("NSFileManager")
final class NSFileManager: NSObject {
    /// Set-up after the class is defined.
    override class func didDefineObjCClass(_ cls: ObjCClass) {
        FileManagers.managerClass = cls.storage
        FileManagers.defaultManager = ObjC.createInstance(cls.storage, 0)
    }

    private var files: FileManager { FileManager.default }

    @ObjCClassMethod("defaultManager")
    static func defaultManager() -> UnsafeMutableRawPointer? { FileManagers.defaultManager }

    /// Each manager's delegate, not retained. It is kept for -delegate to
    /// return; the delegate is not asked whether to copy, move or remove.
    private static let delegates = Mutex<[UInt: UInt]>([:])

    @ObjCMethod("delegate")
    func delegate() -> UnsafeMutableRawPointer? {
        let manager = UInt(bitPattern: objcObject)
        return UnsafeMutableRawPointer(bitPattern: NSFileManager.delegates.withLock { $0[manager] ?? 0 })
    }

    @ObjCMethod("setDelegate:")
    func setDelegate(_ delegate: UnsafeMutableRawPointer?) {
        let manager = UInt(bitPattern: objcObject), value = delegate.map { UInt(bitPattern: $0) }
        NSFileManager.delegates.withLock { $0[manager] = value }
    }

    /// No path names no file.
    /// A path's bytes on disk, UTF-8 here: kept as the string's own, which
    /// lasts as long as the path does (an autoreleased one, as programs
    /// pass, outlasts the caller's use).
    @ObjCMethod("fileSystemRepresentationWithPath:")
    func fileSystemRepresentation(withPath path: ObjCObject?) -> UnsafePointer<CChar>? {
        guard let path else { return nil }
        return Strings.utf8(path.id)
    }

    /// A path from its bytes on disk, which are UTF-8 here.
    @ObjCMethod("stringWithFileSystemRepresentation:length:")
    func string(fileSystemRepresentation bytes: UnsafePointer<UInt8>?, length: UInt) -> String? {
        guard let bytes else { return nil }
        return String(decoding: UnsafeBufferPointer(start: bytes, count: Int(length)), as: UTF8.self)
    }

    @ObjCMethod("fileExistsAtPath:")
    func exists(atPath path: String?) -> Bool { exists(atPath: path, isDirectory: nil) }

    /// The name Finder shows: the last path component, without the
    /// extension of a bundle (.app and the like), whose extension Finder
    /// hides. No file is localized here.
    @ObjCMethod("displayNameAtPath:")
    func displayName(atPath path: String?) -> String {
        guard let path, !path.isEmpty else { return "" }
        var name = path
        while name.count > 1, name.hasSuffix("/") { name.removeLast() }
        name = String(name.split(separator: "/").last ?? Substring(name))
        for suffix in [".app", ".bundle", ".framework", ".plugin"] where name.hasSuffix(suffix) {
            name.removeLast(suffix.count)
        }
        return name
    }

    /// Each component's display name, from the root.
    @ObjCMethod("componentsToDisplayForPath:")
    func componentsToDisplay(forPath path: String?) -> NSArray? {
        guard let path, path.hasPrefix("/") else { return nil }
        var components: [String] = [], prefix = ""
        for part in path.split(separator: "/") {
            prefix += "/" + part
            components.append(displayName(atPath: prefix))
        }
        return Arrays.owned(components.map { Strings.autoreleased($0) })
    }

    @ObjCMethod("fileExistsAtPath:isDirectory:")
    func exists(atPath path: String?, isDirectory: UnsafeMutablePointer<Bool>?) -> Bool {
        guard let path else { return false }
        if let directory = FileManagers.isDirectory(Tasks.program(path)) {
            isDirectory?.pointee = directory
            return true
        }
        guard path.hasPrefix("/System/Library/"), path.hasSuffix(".framework") else { return false }
        // Apps can check for a framework directory before passing it to CFBundle.
        if let rooted = Bundles.darwinRootFile(path), let directory = FileManagers.isDirectory(rooted) {
            isDirectory?.pointee = directory
            return true
        }
        guard Bundles.providedFramework(path) != nil else { return false }
        isDirectory?.pointee = true
        return true
    }

    @ObjCMethod("isReadableFileAtPath:") func isReadable(_ path: String) -> Bool { access(path, R_OK) == 0 }
    @ObjCMethod("isWritableFileAtPath:") func isWritable(_ path: String) -> Bool { access(path, W_OK) == 0 }
    @ObjCMethod("isExecutableFileAtPath:") func isExecutable(_ path: String) -> Bool { access(Tasks.program(path), X_OK) == 0 }
    @ObjCMethod("isDeletableFileAtPath:")
    func isDeletable(_ path: String) -> Bool { access(Paths.deletingLastComponent(path), W_OK) == 0 }

    @ObjCMethod("currentDirectoryPath") func currentDirectoryPath() -> String { files.currentDirectoryPath }

    @ObjCMethod("changeCurrentDirectoryPath:")
    func changeCurrentDirectory(_ path: String) -> Bool { files.changeCurrentDirectoryPath(path) }

    // MARK: Creating and reading

    /// Before -createDirectoryAtPath:withIntermediateDirectories:attributes:error:'s day.
    @ObjCMethod("createDirectoryAtPath:attributes:")
    func createDirectory(atPath path: String?, attributes: ObjCObject?) -> Bool {
        guard let path else { return false }
        return createDirectory(atPath: path, intermediates: false, attributes: attributes, error: nil)
    }

    @ObjCMethod("createDirectoryAtPath:withIntermediateDirectories:attributes:error:")
    func createDirectory(atPath path: String, intermediates: Bool, attributes: ObjCObject?,
                         error errorPointer: UnsafeMutablePointer<id?>?) -> Bool {
        do {
            try files.createDirectory(atPath: path, withIntermediateDirectories: intermediates)
            return true
        } catch {
            FileManagers.report(errorPointer, path)
            return false
        }
    }

    @ObjCMethod("createDirectoryAtURL:withIntermediateDirectories:attributes:error:")
    func createDirectory(at url: ObjCObject, intermediates: Bool, attributes: ObjCObject?,
                         error errorPointer: UnsafeMutablePointer<id?>?) -> Bool {
        createDirectory(atPath: FileManagers.path(URLs.url(url.id)), intermediates: intermediates,
                        attributes: attributes, error: errorPointer)
    }

    @ObjCMethod("createFileAtPath:contents:attributes:")
    func createFile(atPath path: String?, contents: NSData?, attributes: ObjCObject?) -> Bool {
        guard let path else { return false }
        return files.createFile(atPath: path, contents: contents?.data)
    }

    @ObjCMethod("contentsAtPath:")
    func contents(atPath path: String?) -> NSData? {
        guard let path else { return nil }
        return files.contents(atPath: path).map { DataObjects.owned(DataStorage($0)) }
    }

    /// Before -contentsOfDirectoryAtPath:error:'s day.
    @ObjCMethod("directoryContentsAtPath:")
    func directoryContents(atPath path: String) -> NSArray? { contentsOfDirectory(atPath: path, error: nil) }

    @ObjCMethod("contentsOfDirectoryAtPath:error:")
    func contentsOfDirectory(atPath path: String?, error errorPointer: UnsafeMutablePointer<id?>?) -> NSArray? {
        guard let path else { return nil }
        do {
            // Legacy Mac games take the first matching sprite name. Preserve
            // HFS-style name order so font.raw precedes font_small.raw.
            let names = try files.contentsOfDirectory(atPath: path).sorted()
            return Arrays.owned(names.map { Strings.autoreleased($0) })
        } catch {
            FileManagers.report(errorPointer, path)
            return nil
        }
    }

    /// The directory's entries as file URLs. Properties are not prefetched;
    /// option 4 (NSDirectoryEnumerationSkipsHiddenFiles) leaves out names
    /// starting with ".".
    @ObjCMethod("contentsOfDirectoryAtURL:includingPropertiesForKeys:options:error:")
    func contentsOfDirectory(at url: ObjCObject, keys: ObjCObject?, options: UInt,
                             error errorPointer: UnsafeMutablePointer<id?>?) -> NSArray? {
        let path = FileManagers.path(URLs.url(url.id))
        do {
            let names = try files.contentsOfDirectory(atPath: path).filter { options & 4 == 0 || !$0.hasPrefix(".") }
            return Arrays.owned(names.compactMap { URLs.autoreleased(URLs.fileURL(Paths.appending(path, $0), isDirectory: nil)) })
        } catch {
            FileManagers.report(errorPointer, path)
            return nil
        }
    }

    @ObjCMethod("subpathsOfDirectoryAtPath:error:")
    func subpaths(atPath path: String?, error errorPointer: UnsafeMutablePointer<id?>?) -> NSArray? {
        guard let path else { return nil }
        do {
            return Arrays.owned(try files.subpathsOfDirectory(atPath: path).sorted().map { Strings.autoreleased($0) })
        } catch {
            FileManagers.report(errorPointer, path)
            return nil
        }
    }

    /// The deprecated form, with no error: nil when the path is missing.
    @ObjCMethod("subpathsAtPath:")
    func subpaths(atPath path: String) -> NSArray? { subpaths(atPath: path, error: nil) }

    /// The directory's subpaths, as they are when it is made; none if it is
    /// missing. Skipping descendants isn't supported.
    @ObjCMethod("enumeratorAtPath:")
    func enumerator(atPath path: String) -> ObjCObject {
        let paths = ((try? files.subpathsOfDirectory(atPath: path)) ?? []).sorted()
        return NSDirectoryEnumerator.make(manager: self, root: path, paths: paths) { Strings.autoreleased($0) }
    }

    /// The directory's contents as URLs, as they are when it is made, by
    /// NSDirectoryEnumerationOptions: 1 skips subdirectories' contents, 4
    /// hidden files. Missing directories give none; the keys and the error
    /// handler aren't used.
    @ObjCMethod("enumeratorAtURL:includingPropertiesForKeys:options:errorHandler:")
    func enumerator(at url: NSURL?, keys: ObjCObject?, options: UInt, errorHandler: ObjCObject?) -> ObjCObject? {
        guard let url else { return nil }
        let root = url.url.path(percentEncoded: false)
        let paths = options & 1 != 0
            ? (try? files.contentsOfDirectory(atPath: root)) ?? []
            : (try? files.subpathsOfDirectory(atPath: root)) ?? []
        let visible = options & 4 != 0 ? paths.filter { !$0.split(separator: "/").contains { $0.hasPrefix(".") } } : paths
        let base = root.hasSuffix("/") ? root : root + "/"
        return NSDirectoryEnumerator.make(manager: self, root: root, paths: visible.sorted()) {
            URLs.wrapped(URL(filePath: base + $0))?.objcObject
        }
    }

    // MARK: Changing

    @ObjCMethod("removeItemAtPath:error:")
    func removeItem(atPath path: String?, error errorPointer: UnsafeMutablePointer<id?>?) -> Bool {
        guard let path else { return false }
        do {
            try files.removeItem(atPath: path)
            return true
        } catch {
            FileManagers.report(errorPointer, path)
            return false
        }
    }

    // Mac OS X 10.4's forms, whose handler is told of errors: there is
    // none to tell here, and failure is the result.

    @ObjCMethod("removeFileAtPath:handler:")
    func removeFile(atPath path: String?, handler: ObjCObject?) -> Bool { removeItem(atPath: path, error: nil) }

    @ObjCMethod("copyPath:toPath:handler:")
    func copyPath(_ source: String?, toPath destination: String?, handler: ObjCObject?) -> Bool {
        copyItem(atPath: source, toPath: destination, error: nil)
    }

    @ObjCMethod("movePath:toPath:handler:")
    func movePath(_ source: String?, toPath destination: String?, handler: ObjCObject?) -> Bool {
        moveItem(atPath: source, toPath: destination, error: nil)
    }

    @ObjCMethod("removeItemAtURL:error:")
    func removeItem(at url: ObjCObject, error errorPointer: UnsafeMutablePointer<id?>?) -> Bool {
        removeItem(atPath: FileManagers.path(URLs.url(url.id)), error: errorPointer)
    }

    @ObjCMethod("copyItemAtPath:toPath:error:")
    func copyItem(atPath source: String?, toPath destination: String?, error errorPointer: UnsafeMutablePointer<id?>?) -> Bool {
        guard let source, let destination else { return false }
        do {
            try files.copyItem(atPath: source, toPath: destination)
            return true
        } catch {
            FileManagers.report(errorPointer, source)
            return false
        }
    }

    @ObjCMethod("copyItemAtURL:toURL:error:")
    func copyItem(at source: NSURL, to destination: NSURL, error errorPointer: UnsafeMutablePointer<id?>?) -> Bool {
        copyItem(atPath: FileManagers.path(source.url), toPath: FileManagers.path(destination.url), error: errorPointer)
    }

    @ObjCMethod("createSymbolicLinkAtPath:withDestinationPath:error:")
    func createSymbolicLink(atPath path: String?, withDestinationPath destination: String?, error errorPointer: UnsafeMutablePointer<id?>?) -> Bool {
        guard let path, let destination else { return false }
        guard symlink(destination, path) == 0 else {
            FileManagers.report(errorPointer, path)
            return false
        }
        return true
    }

    @ObjCMethod("moveItemAtURL:toURL:error:")
    func moveItem(at source: NSURL, to destination: NSURL, error errorPointer: UnsafeMutablePointer<id?>?) -> Bool {
        moveItem(atPath: FileManagers.path(source.url), toPath: FileManagers.path(destination.url), error: errorPointer)
    }

    /// Puts the new item in the original's place: the original, if there
    /// is one, is removed (or kept under the backup name beside it), and
    /// the new item moved there. The resulting URL is the original's.
    @ObjCMethod("replaceItemAtURL:withItemAtURL:backupItemName:options:resultingItemURL:error:")
    func replaceItem(at original: NSURL, withItemAt new: NSURL, backupItemName: String?, options: UInt,
                     resultingItemURL: UnsafeMutablePointer<id?>?, error errorPointer: UnsafeMutablePointer<id?>?) -> Bool {
        let (target, source) = (FileManagers.path(original.url), FileManagers.path(new.url))
        if files.fileExists(atPath: target) {
            if let backupItemName {
                let directory = target.lastIndex(of: "/").map { String(target[..<$0]) } ?? "."
                let backup = directory + "/" + backupItemName
                _ = try? files.removeItem(atPath: backup)
                guard moveItem(atPath: target, toPath: backup, error: errorPointer) else { return false }
            } else {
                guard removeItem(atPath: target, error: errorPointer) else { return false }
            }
        }
        guard moveItem(atPath: source, toPath: target, error: errorPointer) else { return false }
        // Autoreleased, as a result given through a pointer is.
        resultingItemURL?.pointee = ObjCRuntime.autorelease(ObjCRuntime.retain(original.objcObject))
        return true
    }

    @ObjCMethod("destinationOfSymbolicLinkAtPath:error:")
    func destinationOfSymbolicLink(atPath path: String?, error errorPointer: UnsafeMutablePointer<id?>?) -> String? {
        guard let path else { return nil }
        do {
            return try files.destinationOfSymbolicLink(atPath: path)
        } catch {
            FileManagers.report(errorPointer, path)
            return nil
        }
    }

    @ObjCMethod("moveItemAtPath:toPath:error:")
    func moveItem(atPath source: String?, toPath destination: String?, error errorPointer: UnsafeMutablePointer<id?>?) -> Bool {
        guard let source, let destination else { return false }
        do {
            try files.moveItem(atPath: source, toPath: destination)
            return true
        } catch {
            FileManagers.report(errorPointer, source)
            return false
        }
    }

    /// NSFileType, NSFileSize, NSFileModificationDate, NSFileCreationDate
    /// and NSFilePosixPermissions.
    @ObjCMethod("attributesOfItemAtPath:error:", types: "@32@0:8@16o^@24")
    func attributes(atPath path: String?, error errorPointer: UnsafeMutablePointer<id?>?) -> NSDictionary? {
        guard let path else { return nil }
        var info = stat()
        guard lstat(path, &info) == 0 else {
            FileManagers.report(errorPointer, path)
            return nil
        }
        let type: String
        switch info.st_mode & S_IFMT {
        case S_IFDIR: type = "NSFileTypeDirectory"
        case S_IFLNK: type = "NSFileTypeSymbolicLink"
        default: type = "NSFileTypeRegular"
        }
        let modified = Date(timeIntervalSince1970: Double(info.st_mtim.tv_sec) + Double(info.st_mtim.tv_nsec) / 1e9)
        var entries: [(key: id, value: id)] = []
        func add(_ key: String, _ value: id?) {
            if let value { entries.append((ObjCConstantExports.shared.object(key), value)) }
        }
        add("NSFileType", ObjCConstantExports.shared.object(type))
        add("NSFileSize", Numbers.make(nil, .unsigned(UInt64(info.st_size))))
        add("NSFileModificationDate", Dates.autoreleased(modified))
        add("NSFileCreationDate", Dates.autoreleased(FileManagers.creationDate(path) ?? modified))
        add("NSFilePosixPermissions", Numbers.make(nil, .unsigned(UInt64(info.st_mode & 0o7777))))
        return Dictionaries.owned(entries)
    }

    /// The deprecated form: the item's attributes, or the link's target's.
    @ObjCMethod("fileAttributesAtPath:traverseLink:")
    func fileAttributes(atPath path: String?, traverseLink: Bool) -> NSDictionary? {
        guard let path else { return nil }
        guard traverseLink, let resolved = realpath(path, nil) else { return attributes(atPath: path, error: nil) }
        defer { free(resolved) }
        return attributes(atPath: String(cString: resolved), error: nil)
    }

    /// Permissions and the modification date are applied; other keys are
    /// accepted and left as they are.
    @ObjCMethod("setAttributes:ofItemAtPath:error:")
    func setAttributes(_ attributes: NSDictionary?, ofItemAtPath path: String?, error errorPointer: UnsafeMutablePointer<id?>?) -> Bool {
        guard let path else { return false }
        guard access(path, F_OK) == 0 else {
            FileManagers.report(errorPointer, path)
            return false
        }
        let constants = ObjCConstantExports.shared
        if let permissions = Dictionaries.value(attributes?.objcObject, for: constants.object("NSFilePosixPermissions")) {
            _ = chmod(path, mode_t(truncatingIfNeeded: ObjC.sendUInt(permissions, ObjC.selector("unsignedLongValue"))))
        }
        if let date = Dictionaries.value(attributes?.objcObject, for: constants.object("NSFileModificationDate")) {
            let seconds = Dates.date(date).timeIntervalSince1970
            var times = [timespec(tv_sec: 0, tv_nsec: (1 << 30) - 2), // UTIME_OMIT: the access time stays
                         timespec(tv_sec: Int(seconds), tv_nsec: Int((seconds - seconds.rounded(.down)) * 1e9))]
            _ = utimensat(AT_FDCWD, path, &times, 0)
        }
        return true
    }

    /// The size and free space of the file system holding `path`.
    @ObjCMethod("attributesOfFileSystemForPath:error:")
    func fileSystemAttributes(forPath path: String?, error errorPointer: UnsafeMutablePointer<id?>?) -> NSDictionary? {
        guard let path else { return nil }
        var info = statvfs()
        guard statvfs(path, &info) == 0 else {
            FileManagers.report(errorPointer, path)
            return nil
        }
        let constants = ObjCConstantExports.shared
        let block = UInt64(info.f_frsize)
        var entries: [(key: id, value: id)] = []
        func add(_ key: String, _ value: UInt64) {
            if let number = Numbers.make(nil, .unsigned(value)) { entries.append((constants.object(key), number)) }
        }
        add("NSFileSystemSize", UInt64(info.f_blocks) * block)
        add("NSFileSystemFreeSize", UInt64(info.f_bavail) * block)
        add("NSFileSystemNodes", UInt64(info.f_files))
        add("NSFileSystemFreeNodes", UInt64(info.f_favail))
        add("NSFileSystemNumber", UInt64(info.f_fsid))
        return Dictionaries.owned(entries)
    }

    // MARK: Comparing, linking and trashing

    /// Whether two items have the same contents: the same bytes for files,
    /// the same destination for symbolic links, and for directories the
    /// same names, each with the same contents. An item that isn't there
    /// equals nothing.
    @ObjCMethod("contentsEqualAtPath:andPath:")
    func contentsEqual(atPath first: String?, andPath second: String?) -> Bool {
        guard let first, let second else { return false }
        return FileManagers.contentsEqual(first, second)
    }

    @ObjCMethod("createSymbolicLinkAtURL:withDestinationURL:error:")
    func createSymbolicLink(at url: NSURL?, withDestinationURL destination: NSURL?, error errorPointer: UnsafeMutablePointer<id?>?) -> Bool {
        guard let url, let destination else { return false }
        // A URL with no scheme is a relative path, which the link keeps.
        let target = destination.url.scheme == nil ? destination.url.relativePath : FileManagers.path(destination.url)
        let path = FileManagers.path(url.url)
        guard symlink(target, path) == 0 else {
            FileManagers.reportErrno(errorPointer, errno, path)
            return false
        }
        return true
    }

    /// The deprecated form, with no error.
    @ObjCMethod("createSymbolicLinkAtPath:pathContent:")
    func createSymbolicLink(atPath path: String?, pathContent destination: String?) -> Bool {
        guard let path, let destination else { return false }
        return symlink(destination, path) == 0
    }

    @ObjCMethod("pathContentOfSymbolicLinkAtPath:")
    func pathContentOfSymbolicLink(atPath path: String?) -> String? {
        guard let path else { return nil }
        return try? files.destinationOfSymbolicLink(atPath: path)
    }

    /// The deprecated form of -setAttributes:ofItemAtPath:error:.
    @ObjCMethod("changeFileAttributes:atPath:")
    func changeFileAttributes(_ attributes: NSDictionary?, atPath path: String?) -> Bool {
        setAttributes(attributes, ofItemAtPath: path, error: nil)
    }

    /// The deprecated form of -attributesOfFileSystemForPath:error:.
    @ObjCMethod("fileSystemAttributesAtPath:")
    func fileSystemAttributes(atPath path: String?) -> NSDictionary? { fileSystemAttributes(forPath: path, error: nil) }

    /// A hard link to a file; a directory is made anew, with links to
    /// what it holds, as Darwin links one.
    @ObjCMethod("linkItemAtPath:toPath:error:")
    func linkItem(atPath source: String?, toPath destination: String?, error errorPointer: UnsafeMutablePointer<id?>?) -> Bool {
        guard let source, let destination else { return false }
        let failure = FileManagers.hardLink(source, destination)
        guard failure == 0 else {
            FileManagers.reportErrno(errorPointer, failure, failure == ENOENT ? source : destination)
            return false
        }
        return true
    }

    @ObjCMethod("linkItemAtURL:toURL:error:")
    func linkItem(at source: NSURL?, to destination: NSURL?, error errorPointer: UnsafeMutablePointer<id?>?) -> Bool {
        guard let source, let destination else { return false }
        return linkItem(atPath: FileManagers.path(source.url), toPath: FileManagers.path(destination.url), error: errorPointer)
    }

    @ObjCMethod("linkPath:toPath:handler:")
    func linkPath(_ source: String?, toPath destination: String?, handler: ObjCObject?) -> Bool {
        linkItem(atPath: source, toPath: destination, error: nil)
    }

    /// Moves the item to the Trash in the home directory, under a name of
    /// its own there ("name 2.ext" when the name is taken).
    @ObjCMethod("trashItemAtURL:resultingItemURL:error:")
    func trashItem(at url: NSURL?, resultingItemURL: UnsafeMutablePointer<id?>?, error errorPointer: UnsafeMutablePointer<id?>?) -> Bool {
        guard let url, url.url.isFileURL, let trash = FileManagers.directory(102) else { return false }
        let source = FileManagers.path(url.url)
        guard access(source, F_OK) == 0 || FileManagers.isSymbolicLink(source) else {
            FileManagers.reportErrno(errorPointer, ENOENT, source)
            return false
        }
        guard createDirectory(atPath: trash, intermediates: true, attributes: nil, error: errorPointer) else { return false }
        let name = Paths.lastComponent(source)
        let ext = Paths.pathExtension(name)
        let stem = ext.isEmpty ? name : String(name.dropLast(ext.count + 1))
        var destination = Paths.appending(trash, name)
        var number = 2
        while access(destination, F_OK) == 0 || FileManagers.isSymbolicLink(destination) {
            destination = Paths.appending(trash, "\(stem) \(number)" + (ext.isEmpty ? "" : "." + ext))
            number += 1
        }
        guard moveItem(atPath: source, toPath: destination, error: errorPointer) else { return false }
        resultingItemURL?.pointee = URLs.autoreleased(URLs.fileURL(destination, isDirectory: nil))
        return true
    }

    /// The volumes a person would see, the root first. The keys' values
    /// aren't fetched ahead: they're read when asked for.
    @ObjCMethod("mountedVolumeURLsIncludingResourceValuesForKeys:options:")
    func mountedVolumeURLs(includingResourceValuesForKeys keys: ObjCObject?, options: UInt) -> NSArray? {
        Arrays.owned(FileVolume.browsable().compactMap { URLs.autoreleased($0.url) })
    }

    // MARK: iCloud

    /// No file is in iCloud, so none can be shared: Darwin's error for a
    /// file it can't publish.
    @ObjCMethod("URLForPublishingUbiquitousItemAtURL:expirationDate:error:")
    func urlForPublishingUbiquitousItem(at url: NSURL?, expirationDate: UnsafeMutablePointer<id?>?,
                                        error errorPointer: UnsafeMutablePointer<id?>?) -> NSURL? {
        let name = url.map { Paths.lastComponent(FileManagers.path($0.url)) } ?? ""
        errorPointer?.pointee = Errors.autoreleased(domain: Errors.cocoaDomain, code: 256, description: "The file “\(name)” couldn’t be opened.")
        return nil
    }

    /// Without iCloud nothing can be moved into it
    /// (NSUbiquitousFileUnavailableError), and nothing is in it to move out.
    @ObjCMethod("setUbiquitous:itemAtURL:destinationURL:error:")
    func setUbiquitous(_ flag: Bool, itemAt url: ObjCObject?, destinationURL: ObjCObject?,
                       error errorPointer: UnsafeMutablePointer<id?>?) -> Bool {
        if flag {
            FileManagers.reportNotUbiquitous(errorPointer, url)
        } else {
            let name = url.map { Paths.lastComponent(FileManagers.path(URLs.url($0.id))) } ?? ""
            errorPointer?.pointee = Errors.autoreleased(domain: Errors.cocoaDomain, code: 256, description: "The file “\(name)” couldn’t be opened.")
        }
        return false
    }

    /// The error a file that isn't in iCloud gets, autoreleased.
    private func notUbiquitous(_ url: ObjCObject?) -> id? {
        var error: id?
        FileManagers.reportNotUbiquitous(&error, url)
        return error
    }

    @ObjCMethod("fetchLatestRemoteVersionOfItemAtURL:completionHandler:")
    func fetchLatestRemoteVersionOfItem(at url: ObjCObject?, completionHandler: ObjCObject?) {
        FileServiceCompletions.fail(completionHandler?.id, error: notUbiquitous(url), takesResult: true)
    }

    @ObjCMethod("uploadLocalVersionOfUbiquitousItemAtURL:withConflictResolutionPolicy:completionHandler:")
    func uploadLocalVersionOfUbiquitousItem(at url: ObjCObject?, withConflictResolutionPolicy policy: Int, completionHandler: ObjCObject?) {
        FileServiceCompletions.fail(completionHandler?.id, error: notUbiquitous(url), takesResult: true)
    }

    @ObjCMethod("pauseSyncForUbiquitousItemAtURL:completionHandler:")
    func pauseSyncForUbiquitousItem(at url: ObjCObject?, completionHandler: ObjCObject?) {
        FileServiceCompletions.fail(completionHandler?.id, error: notUbiquitous(url), takesResult: false)
    }

    @ObjCMethod("resumeSyncForUbiquitousItemAtURL:withBehavior:completionHandler:")
    func resumeSyncForUbiquitousItem(at url: ObjCObject?, withBehavior behavior: Int, completionHandler: ObjCObject?) {
        FileServiceCompletions.fail(completionHandler?.id, error: notUbiquitous(url), takesResult: false)
    }

    /// No file provider has the file: the handler gets Darwin's error.
    @ObjCMethod("getFileProviderServicesForItemAtURL:completionHandler:")
    func getFileProviderServicesForItem(at url: NSURL?, completionHandler: ObjCObject?) {
        FileServiceCompletions.fail(completionHandler?.id, error: FileServiceCompletions.noFileProvider(url?.url), takesResult: true)
    }

    // MARK: Standard directories

    /// NSSearchPathDirectory in NSUserDomainMask: one URL, in the home directory.
    /// No iCloud: as when the user isn't signed in to it.
    @ObjCMethod("URLForUbiquityContainerIdentifier:")
    func urlForUbiquityContainer(identifier: ObjCObject?) -> NSURL? { nil }

    @ObjCMethod("ubiquityIdentityToken") func ubiquityIdentityToken() -> ObjCObject? { nil }

    /// No file is in iCloud: there is none to download or evict, and each
    /// asks fails with NSUbiquitousFileUnavailableError.
    @ObjCMethod("isUbiquitousItemAtURL:") func isUbiquitousItem(at url: ObjCObject?) -> Bool { false }

    @ObjCMethod("startDownloadingUbiquitousItemAtURL:error:")
    func startDownloadingUbiquitousItem(at url: ObjCObject?, error errorPointer: UnsafeMutablePointer<id?>?) -> Bool {
        FileManagers.reportNotUbiquitous(errorPointer, url)
        return false
    }

    @ObjCMethod("evictUbiquitousItemAtURL:error:")
    func evictUbiquitousItem(at url: ObjCObject?, error errorPointer: UnsafeMutablePointer<id?>?) -> Bool {
        FileManagers.reportNotUbiquitous(errorPointer, url)
        return false
    }

    /// An app group's shared container: a directory of the group's in the
    /// app's container, made the first time it's asked for, as the app
    /// were the group's only member.
    @ObjCMethod("containerURLForSecurityApplicationGroupIdentifier:")
    func containerURL(forSecurityApplicationGroupIdentifier identifier: String?) -> NSURL? {
        guard let identifier, !identifier.isEmpty, !identifier.contains("/") else { return nil }
        let home = getenv("HOME").map { String(cString: $0) } ?? "/tmp"
        let path = home + "/Shared/AppGroup/" + identifier
        guard createDirectory(atPath: path, intermediates: true, attributes: nil, error: nil) else { return nil }
        return URLs.wrapped(URL(filePath: path, directoryHint: .isDirectory))
    }

    @ObjCMethod("URLsForDirectory:inDomains:")
    func urls(for directory: UInt, inDomains domains: UInt) -> NSArray {
        let found = FileManagers.directories(directory, domains).compactMap {
            URLs.autoreleased(URL(filePath: $0, directoryHint: .isDirectory))
        }
        return Arrays.owned(found)
    }

    /// How the item is placed against a directory: 0 inside it, 1 the
    /// directory itself, 2 elsewhere. Paths are compared with their links
    /// resolved.
    private func relationship(ofDirectory directory: String, to item: String) -> Int {
        func resolved(_ path: String) -> String {
            guard let real = realpath(path, nil) else { return path }
            defer { free(real) }
            return String(cString: real)
        }
        let directory = resolved(directory), item = resolved(item)
        if directory == item { return 1 }
        return item.hasPrefix(directory.hasSuffix("/") ? directory : directory + "/") ? 0 : 2
    }

    @ObjCMethod("getRelationship:ofDirectory:inDomain:toItemAtURL:error:")
    func getRelationship(_ relationship: UnsafeMutablePointer<Int>?, ofDirectory directory: UInt, inDomain domain: UInt,
                         toItemAt url: ObjCObject, error errorPointer: UnsafeMutablePointer<id?>?) -> Bool {
        guard let path = FileManagers.directory(directory) else {
            FileManagers.report(errorPointer, "directory \(directory)")
            return false
        }
        relationship?.pointee = self.relationship(ofDirectory: path, to: FileManagers.path(URLs.url(url.id)))
        return true
    }

    @ObjCMethod("getRelationship:ofDirectoryAtURL:toItemAtURL:error:")
    func getRelationship(_ relationship: UnsafeMutablePointer<Int>?, ofDirectoryAt directory: ObjCObject,
                         toItemAt url: ObjCObject, error errorPointer: UnsafeMutablePointer<id?>?) -> Bool {
        relationship?.pointee = self.relationship(ofDirectory: FileManagers.path(URLs.url(directory.id)),
                                                  to: FileManagers.path(URLs.url(url.id)))
        return true
    }

    /// The directory, made if asked; the item replacement directory is a
    /// new temporary one.
    @ObjCMethod("URLForDirectory:inDomain:appropriateForURL:create:error:")
    func url(for directory: UInt, in domain: UInt, appropriateFor url: ObjCObject?, create: Bool,
             error errorPointer: UnsafeMutablePointer<id?>?) -> NSURL? {
        let path: String
        if directory == 99 {    // NSItemReplacementDirectory
            path = (getenv("TMPDIR").map { String(cString: $0) } ?? "/tmp") + "/(A Document Being Saved By Perry \(UInt32.random(in: 0...UInt32.max)))"
        } else if let found = FileManagers.directory(directory) {
            path = found
        } else {
            FileManagers.report(errorPointer, "directory \(directory)")
            return nil
        }
        if create || directory == 99 {
            guard createDirectory(atPath: path, intermediates: true, attributes: nil, error: errorPointer) else { return nil }
        }
        return URLs.wrapped(URL(filePath: path, directoryHint: .isDirectory))
    }

    /// The temporary directory, as NSTemporaryDirectory() names it.
    @ObjCMethod("temporaryDirectory")
    func temporaryDirectory() -> NSURL? {
        var path = getenv("TMPDIR").map { String(cString: $0) } ?? "/tmp/"
        if !path.hasSuffix("/") { path += "/" }
        return URLs.wrapped(URL(filePath: path, directoryHint: .isDirectory))
    }

    /// The user's home directory.
    @ObjCMethod("homeDirectoryForCurrentUser")
    func homeDirectoryForCurrentUser() -> NSURL? {
        URLs.wrapped(URL(filePath: getenv("HOME").map { String(cString: $0) } ?? "/", directoryHint: .isDirectory))
    }
}

extension FileManagers {
    /// A URL's file path as -path gives it: without the trailing slash of a
    /// directory URL, which would make a file's path a directory's.
    static func path(_ url: URL?) -> String {
        var path = url?.path(percentEncoded: false) ?? ""
        if path.count > 1 && path.hasSuffix("/") { path.removeLast() }
        return path
    }

    /// NSUbiquitousFileUnavailableError, for a file that isn't in iCloud.
    static func reportNotUbiquitous(_ error: UnsafeMutablePointer<id?>?, _ url: ObjCObject?) {
        let name = url.map { path(URLs.url($0.id)) } ?? ""
        error?.pointee = Errors.autoreleased(domain: Errors.cocoaDomain, code: 4353,
                                             description: "The file “\(name.split(separator: "/").last.map(String.init) ?? name)” is not available in iCloud.")
    }

    /// A failed call's errno as Foundation's file error:
    /// NSFileWriteFileExistsError (516), NSFileReadNoSuchFileError (260),
    /// NSFileWriteNoPermissionError (513), NSFileWriteOutOfSpaceError (640),
    /// else NSFileWriteUnknownError (512).
    static func reportErrno(_ error: UnsafeMutablePointer<id?>?, _ code: Int32, _ path: String) {
        let cocoa: Int
        switch code {
        case EEXIST: cocoa = 516
        case ENOENT: cocoa = 260
        case EACCES, EPERM, EROFS: cocoa = 513
        case ENOSPC: cocoa = 640
        default: cocoa = 512
        }
        error?.pointee = Errors.autoreleased(domain: Errors.cocoaDomain, code: cocoa,
                                             description: "The operation couldn’t be completed. (\(path))")
    }

    static func isSymbolicLink(_ path: String) -> Bool {
        var info = stat()
        return lstat(path, &info) == 0 && info.st_mode & S_IFMT == S_IFLNK
    }

    /// Links `destination` to `source`'s file, or makes a directory of
    /// links for a directory; 0, or the errno that stopped it.
    static func hardLink(_ source: String, _ destination: String) -> Int32 {
        var info = stat()
        guard lstat(source, &info) == 0 else { return errno }
        guard info.st_mode & S_IFMT == S_IFDIR else { return Glibc.link(source, destination) == 0 ? 0 : errno }
        guard mkdir(destination, info.st_mode & 0o7777) == 0 else { return errno }
        for name in ((try? FileManager.default.contentsOfDirectory(atPath: source)) ?? []).sorted() {
            let failure = hardLink(Paths.appending(source, name), Paths.appending(destination, name))
            if failure != 0 { return failure }
        }
        return 0
    }

    /// Whether two items' contents are the same.
    static func contentsEqual(_ first: String, _ second: String) -> Bool {
        var a = stat(), b = stat()
        guard lstat(first, &a) == 0, lstat(second, &b) == 0 else { return false }
        if first == second { return true }
        let type = a.st_mode & S_IFMT
        guard type == b.st_mode & S_IFMT else { return false }
        switch type {
        case S_IFREG:
            guard a.st_size == b.st_size else { return false }
            if a.st_dev == b.st_dev && a.st_ino == b.st_ino { return true }
            return FileManager.default.contents(atPath: first) == FileManager.default.contents(atPath: second)
        case S_IFLNK:
            let files = FileManager.default
            return (try? files.destinationOfSymbolicLink(atPath: first)) == (try? files.destinationOfSymbolicLink(atPath: second))
        case S_IFDIR:
            let firstNames = ((try? FileManager.default.contentsOfDirectory(atPath: first)) ?? []).sorted()
            let secondNames = ((try? FileManager.default.contentsOfDirectory(atPath: second)) ?? []).sorted()
            guard firstNames == secondNames else { return false }
            return firstNames.allSatisfy { contentsEqual(Paths.appending(first, $0), Paths.appending(second, $0)) }
        default:
            return a.st_rdev == b.st_rdev
        }
    }

    /// Reports a failure as Foundation does: an NSError in the Cocoa domain.
    static func report(_ error: UnsafeMutablePointer<id?>?, _ path: String) {
        error?.pointee = Errors.autoreleased(domain: Errors.cocoaDomain, code: 4,
                                             description: "The operation couldn’t be completed. (\(path))")
    }
}

/// NSSearchPathForDirectoriesInDomains(directory, domains, expandTilde)
@c(_NSSearchPathForDirectoriesInDomains)
public func NSSearchPathForDirectoriesInDomains(_ directory: UInt, _ domains: UInt, _ expandTilde: Bool) -> UnsafeMutableRawPointer? {
    return Arrays.autoreleased(FileManagers.directories(directory, domains).map { Strings.autoreleased($0) })
}

/// File attributes and protection classes; files here are not encrypted
/// by class, so protection is only recorded.
@ObjCConstants
enum FileProtectionConstants {
    static let NSFileCreationDate = "NSFileCreationDate"
    static let NSFileProtectionKey = "NSFileProtectionKey"
    static let NSFileProtectionNone = "NSFileProtectionNone"
    static let NSFileProtectionComplete = "NSFileProtectionComplete"
    static let NSFileProtectionCompleteUnlessOpen = "NSFileProtectionCompleteUnlessOpen"
    static let NSFileProtectionCompleteUntilFirstUserAuthentication = "NSFileProtectionCompleteUntilFirstUserAuthentication"
}

extension FileManagers {
    /// When the file was made: its birth time, which statx gives where the
    /// file system keeps it.
    static func creationDate(_ path: String) -> Date? {
        var seconds: Int64 = 0, nanoseconds: UInt32 = 0
        guard perry_foundation_birth_time(path, &seconds, &nanoseconds) else { return nil }
        return Date(timeIntervalSince1970: Double(seconds) + Double(nanoseconds) / 1e9)
    }
}

#if arch(x86_64)
/// Initialize the guest's resilient Swift URL using its own Foundation overlay.
@_cdecl("perry_foundation_directory_url")
func swiftDirectoryURL(_ result: id, _ directory: UInt, _ domain: UInt, _ create: Bool,
                       _ initialize: @convention(c) (id, id, id) -> Void,
                       _ convert: UnsafeMutablePointer<id?>) -> id? {
    let library = "/usr/lib/swift/libswiftFoundation.dylib"
    guard let lookup = BundleLoading.lookupSymbol,
          let fromURL = lookup(library, "_$s10Foundation3URLV36_unconditionallyBridgeFromObjectiveCyACSo5NSURLCSgFZ") else {
        foundationFatal("Swift directory lookup needs the Foundation URL bridge")
    }
    let manager = NSFileManager(objcObject: FileManagers.defaultManager, ownership: .retain)
    var error: id?
    guard let url = manager.url(for: directory, in: domain, appropriateFor: nil, create: create, error: &error) else {
        guard let error, let bridge = lookup(library, "_$s10Foundation22_convertNSErrorToErrorys0E0_pSo0C0CSgF") else {
            foundationFatal("Swift directory lookup needs the Foundation error bridge")
        }
        convert.pointee = bridge
        return error
    }
    withExtendedLifetime(url) { initialize(fromURL, result, url.objcObject) }
    return nil
}
#endif

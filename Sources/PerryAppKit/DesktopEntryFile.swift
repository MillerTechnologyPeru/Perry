#if canImport(DBus) && !os(Android)
import Glibc
import PerryDesktopDock
import PerryObjCInterop

// The app's desktop entry, written as it launches: the file a dock reads
// for the app's name and icon, named by its app_id (its bundle identifier),
// in the user's applications folder ($XDG_DATA_HOME/applications). Its
// command is this Perry and the bundle, so the dock's icon starts the app
// again; its icon is the bundle's (CFBundleIconFile), as a PNG beside
// Perry's other files in $XDG_DATA_HOME/perry/icons.
//
// An entry of the same name that Perry didn't write, in the user's folder
// or the system's, is the app's own: nothing is written over it or beside
// it. Perry's own is written again when the app has moved, or Perry has.
//
// PERRY_DESKTOP_ENTRY=0 writes nothing, as it does for an iOS app.

enum DesktopEntryFile {
    static var enabled: Bool { getenv("PERRY_DESKTOP_ENTRY").map { String(cString: $0) != "0" } ?? true }

    nonisolated(unsafe) private static var written = false

    /// Writes the entry, once, for an app in a bundle with an identifier.
    static func write() {
        guard enabled, !written, SDLSession.wanted, let appID = SDLSession.appID else { return }
        written = true
        let bundle = NSBundle.main().bundlePath()
        guard bundle.hasSuffix(".app"), let perry = executable, let dataHome else { return }
        let file = dataHome + "/applications/" + appID + ".desktop"
        let existing = contents(of: file)
        if let existing, !DesktopAppEntry.isOwn(existing) { return }
        if existing == nil, systemHasEntry(appID) { return }

        let entry = DesktopAppEntry(name: DesktopMenus.appName, command: [perry, bundle],
                                    icon: icon(appID: appID, dataHome: dataHome), appID: appID, bundle: bundle)
        guard entry.contents != existing else { return }
        makeDirectories(dataHome + "/applications")
        if !replace(file, with: Array(entry.contents.utf8)) {
            appKitWarning("couldn't write the desktop entry \(file)")
        }
    }

    /// $XDG_DATA_HOME, or its default in the home folder.
    private static var dataHome: String? {
        if let value = getenv("XDG_DATA_HOME").map({ String(cString: $0) }), value.hasPrefix("/") { return value }
        guard let home = getenv("HOME").map({ String(cString: $0) }), home.hasPrefix("/") else { return nil }
        return home + "/.local/share"
    }

    /// Whether a folder of $XDG_DATA_DIRS has an entry for the app.
    private static func systemHasEntry(_ appID: String) -> Bool {
        let folders = getenv("XDG_DATA_DIRS").map { String(cString: $0) }.flatMap { $0.isEmpty ? nil : $0 } ?? "/usr/local/share:/usr/share"
        return folders.split(separator: ":").contains { access($0 + "/applications/" + appID + ".desktop", F_OK) == 0 }
    }

    /// This program's file.
    private static var executable: String? {
        var buffer = [CChar](repeating: 0, count: 4096)
        let length = readlink("/proc/self/exe", &buffer, buffer.count - 1)
        guard length > 0 else { return nil }
        return String(decoding: buffer[..<length].map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    /// The bundle's icon as a PNG file, written when there is none or the
    /// bundle's is newer; nil for an app with no icon Perry reads.
    private static func icon(appID: String, dataHome: String) -> String? {
        guard let image = NSImage.bundleIcon() else { return nil }
        let file = dataHome + "/perry/icons/" + appID + ".png"
        if let made = modified(file), let source = image.path.flatMap(modified), made >= source { return file }
        guard let bitmap = image.bitmap(),
              let data = Classes.named("NSMutableData").flatMap({ Send.object($0.pointer, "data") }),
              ImageIO.write(bitmap, type: "public.png", to: data, options: nil),
              let bytes = Send.object(data, "bytes")
        else { return access(file, F_OK) == 0 ? file : nil }
        let count = Int(Send.uint(data, "length", nil))
        makeDirectories(dataHome + "/perry/icons")
        guard count > 0, replace(file, with: Array(UnsafeRawBufferPointer(start: bytes, count: count))) else {
            return access(file, F_OK) == 0 ? file : nil
        }
        return file
    }

    /// When a file was last changed, in seconds.
    private static func modified(_ path: String) -> Int? {
        var info = stat()
        guard stat(path, &info) == 0 else { return nil }
        return Int(info.st_mtim.tv_sec)
    }

    private static func contents(of path: String) -> String? {
        guard let file = fopen(path, "r") else { return nil }
        defer { fclose(file) }
        var bytes = [UInt8]()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while true {
            let count = fread(&buffer, 1, buffer.count, file)
            guard count > 0 else { break }
            bytes += buffer[..<count]
        }
        return String(decoding: bytes, as: UTF8.self)
    }

    /// Writes a file beside its place and moves it there, so a reader sees
    /// the old file or the new one.
    private static func replace(_ path: String, with bytes: [UInt8]) -> Bool {
        let temporary = path + ".perry-\(getpid())"
        guard let file = fopen(temporary, "w") else { return false }
        let count = fwrite(bytes, 1, bytes.count, file)
        guard fclose(file) == 0, count == bytes.count, rename(temporary, path) == 0 else {
            unlink(temporary)
            return false
        }
        return true
    }

    /// Makes a folder and those above it that are missing.
    private static func makeDirectories(_ path: String) {
        var made = ""
        for part in path.split(separator: "/") {
            made += "/" + part
            mkdir(made, 0o755)
        }
    }
}
#else
/// No desktop entries on Android: the launcher has the app already.
enum DesktopEntryFile {
    static func write() {}
}
#endif

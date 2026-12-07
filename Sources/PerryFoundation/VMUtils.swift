import Glibc
import PerryObjCInterop

// The private vmutils framework's process list, which Xcode 2.5 builds its
// "attach to process" menu from. The processes are the user's own, read from
// /proc; the loader gives vmutils to this provider.

/// NSProcList: the processes running when it was made.
@ObjCClass("NSProcList")
open class NSProcList: NSObject {
    /// Arrays of VMProcInfo, one per process.
    @ObjCMethod("allProcInfos")
    func allProcInfos() -> NSArray {
        Arrays.owned(ProcEntry.all().map { entry in
            let info = VMProcInfo()
            info.entry = entry
            return ObjCRuntime.autorelease(ObjCRuntime.retain(info.objcObject))!
        })
    }
}

/// What NSProcList says about one process. Nothing here is a CFM program or
/// an application with a bundle's icon.
@ObjCClass("VMProcInfo")
open class VMProcInfo: NSObject {
    var entry = ProcEntry(pid: 0, name: "")

    @ObjCMethod("pid") func processIdentifier() -> Int32 { entry.pid }
    @ObjCMethod("name") func name() -> String? { entry.name }
    @ObjCMethod("requestedAppName") func requestedAppName() -> String? { entry.name }
    @ObjCMethod("isCFM") func isCFM() -> Bool { false }
    @ObjCMethod("isApp") func isApp() -> Bool { false }
}

struct ProcEntry {
    let pid: Int32
    let name: String

    /// The user's processes, in the order of their numbers.
    static func all() -> [ProcEntry] {
        guard let directory = opendir("/proc") else { return [] }
        defer { closedir(directory) }
        var entries: [ProcEntry] = []
        while let item = readdir(directory) {
            let file = withUnsafeBytes(of: item.pointee.d_name) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
            guard let pid = Int32(file) else { continue }
            var status = stat()
            guard stat("/proc/\(file)", &status) == 0, status.st_uid == getuid(),
                  let name = commandName("/proc/\(file)/comm") else { continue }
            entries.append(ProcEntry(pid: pid, name: name))
        }
        return entries.sorted { $0.pid < $1.pid }
    }

    private static func commandName(_ path: String) -> String? {
        guard let file = fopen(path, "r") else { return nil }
        defer { fclose(file) }
        var line = [UInt8](repeating: 0, count: 256)
        let count = fread(&line, 1, line.count, file)
        let name = String(decoding: line.prefix(count).prefix { $0 != UInt8(ascii: "\n") }, as: UTF8.self)
        return name.isEmpty ? nil : name
    }
}

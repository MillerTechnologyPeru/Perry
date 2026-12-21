import Glibc

// AMSBackupWithOptions: a backup of the device over com.apple.mobilebackup2,
// which Apple's own AppleMobileBackup helper (not shipped with iTunes) speaks.
// The device drives it: it asks for files the last backup left, sends the
// files it is backing up, and asks for folders to be made, moved and removed,
// all by name under the backup folder on this computer.

/// The messages and the bytes of the device-link protocol mobilebackup2 uses.
private final class DeviceLink {
    let service: ServiceConnection
    init(_ service: ServiceConnection) { self.service = service }

    func read(_ count: Int, wait: UInt32 = 120_000) -> [UInt8]? {
        var bytes = [UInt8](repeating: 0, count: count)
        var done = 0
        while done < count {
            let got = bytes.withUnsafeMutableBytes { service.receive(into: $0.baseAddress! + done, count: count - done, timeout: wait) }
            guard got > 0 else { return nil }
            done += got
        }
        return bytes
    }

    func write(_ bytes: [UInt8]) -> Bool {
        guard !bytes.isEmpty else { return true }
        return bytes.withUnsafeBytes { service.send($0.baseAddress!, count: bytes.count) } == bytes.count
    }

    func number(_ value: Int) -> [UInt8] { [UInt8(truncatingIfNeeded: value >> 24), UInt8(truncatingIfNeeded: value >> 16), UInt8(truncatingIfNeeded: value >> 8), UInt8(truncatingIfNeeded: value)] }

    func readNumber() -> Int? {
        guard let bytes = read(4) else { return nil }
        return bytes.reduce(0) { ($0 << 8) | Int($1) }
    }

    func send(_ plist: Plist) -> Bool {
        let body = plist.binary()
        return write(number(body.count) + body)
    }

    func receive() -> Plist? {
        guard let length = readNumber(), length > 0, length < 64 << 20, let body = read(length) else { return nil }
        return Plist(binary: body)
    }

    func process(_ dictionary: [(String, Plist)]) -> Bool { send(.array([.string("DLMessageProcessMessage"), .dictionary(dictionary)])) }

    func status(_ code: Int, _ text: String? = nil, _ detail: Plist? = nil) -> Bool {
        let empty = "___EmptyParameterString___"
        return send(.array([.string("DLMessageStatusResponse"), .int(Int64(code)), .string(text ?? empty), detail ?? .string(empty)]))
    }
}

private let fileData: UInt8 = 0x0C, fileSuccess: UInt8 = 0x00, fileErrorLocal: UInt8 = 0x06, fileErrorRemote: UInt8 = 0x0B

private func now() -> Double { Double(time(nil)) - 978_307_200 }

private func makeFolders(_ path: String) {
    var built = path.hasPrefix("/") ? "/" : ""
    for part in path.split(separator: "/") {
        built += part + "/"
        mkdir(built, 0o755)
    }
}

private func folder(of path: String) -> String {
    guard let slash = path.lastIndex(of: "/") else { return "." }
    return String(path[..<slash])
}

func readFile(_ path: String) -> [UInt8]? {
    let descriptor = open(path, O_RDONLY)
    guard descriptor >= 0 else { return nil }
    defer { close(descriptor) }
    var all: [UInt8] = []
    var chunk = [UInt8](repeating: 0, count: 1 << 16)
    while true {
        let got = read(descriptor, &chunk, chunk.count)
        if got <= 0 { break }
        all += chunk[0..<got]
    }
    return all
}

private func writeFile(_ path: String, _ bytes: [UInt8]) {
    makeFolders(folder(of: path))
    let descriptor = open(path, O_WRONLY | O_CREAT | O_TRUNC, 0o644)
    guard descriptor >= 0 else { return }
    defer { close(descriptor) }
    var done = 0
    while done < bytes.count {
        let wrote = bytes.withUnsafeBytes { write(descriptor, $0.baseAddress! + done, bytes.count - done) }
        if wrote <= 0 { break }
        done += wrote
    }
}

/// How many bytes are free where the path is.
private func freeSpace(_ path: String) -> Int64 {
    var info = statvfs()
    guard statvfs(path, &info) == 0 else { return 0 }
    return Int64(info.f_bavail) * Int64(info.f_frsize)
}

/// What the device is told of an errno: its own small negative numbers.
private func deviceError(_ code: Int32) -> Int {
    switch code {
    case ENOENT: -6
    case EEXIST: -7
    case ENOTDIR: -8
    case EISDIR: -9
    case ELOOP: -10
    case EIO: -11
    case ENOSPC: -15
    default: -1
    }
}

private func uuidText() -> String {
    var bytes = (0..<16).map { _ in UInt8.random(in: 0...255) }
    bytes[6] = bytes[6] & 0x0F | 0x40
    bytes[8] = bytes[8] & 0x3F | 0x80
    let hex = bytes.map { String($0, radix: 16, uppercase: true) }.map { $0.count == 1 ? "0" + $0 : $0 }
    return hex[0..<4].joined() + "-" + hex[4..<6].joined() + "-" + hex[6..<8].joined() + "-" + hex[8..<10].joined() + "-" + hex[10..<16].joined()
}

/// The folder backups go in, as iTunes keeps them.
func backupRoot() -> String {
    let home = getenv("HOME").map { String(cString: $0) } ?? "/tmp"
    return home + "/Library/Application Support/MobileSync/Backup"
}

private func status(_ plist: Plist, state: String, full: Bool) -> Plist {
    .dictionary([("BackupState", .string(state)), ("Date", .date(now())), ("IsFullBackup", .bool(full)),
                 ("SnapshotState", .string("finished")), ("UUID", .string(uuidText())), ("Version", .string("2.4"))])
}

/// The Info.plist iTunes lists a backup by.
private func infoPlist(_ device: Device) -> Plist {
    func value(_ key: String) -> Plist? {
        let result = device.copyValue(domain: nil, key: key)
        defer { CF.release(result.value) }
        return CF.text(of: result.value).map { .string($0) }
    }
    var pairs: [(String, Plist)] = []
    for (name, key) in [("Build Version", "BuildVersion"), ("Device Name", "DeviceName"), ("Display Name", "DeviceName"),
                        ("GUID", "UniqueDeviceID"), ("Product Type", "ProductType"), ("Product Version", "ProductVersion"),
                        ("Serial Number", "SerialNumber"), ("Phone Number", "PhoneNumber"), ("IMEI", "InternationalMobileEquipmentIdentity")] {
        if let found = value(key) { pairs.append((name, found)) }
    }
    pairs += [("Target Identifier", .string(device.udid)), ("Unique Identifier", .string(device.udid)), ("Target Type", .string("Device")),
              ("Last Backup Date", .date(now())), ("iTunes Version", .string("12.6.5.3")), ("iTunes Settings", .dictionary([]))]
    return .dictionary(pairs)
}

typealias BackupProgress = @convention(c) (Int, Int32, UnsafeMutableRawPointer?) -> Void

/// Runs a backup of the device into the backup folder; true if it finished.
private func backUp(_ device: Device, report: (Int32) -> Void) -> Bool {
    let root = backupRoot(), directory = root + "/" + device.udid
    makeFolders(directory)
    writeFile(directory + "/Info.plist", infoPlist(device).binary())
    writeFile(directory + "/Status.plist", status(.null, state: "new", full: true).binary())
    if readFile(directory + "/Manifest.plist") == nil { writeFile(directory + "/Manifest.plist", Plist.dictionary([]).binary()) }

    // iTunes does not hold a session on the device while it backs up, so this
    // makes one of its own, and ends it afterwards.
    var ownSession = false
    if !device.hasSession {
        if !device.isConnected { _ = device.connect() }
        ownSession = device.startSession() == AMDError.success
        mobileTrace("backup: session \(ownSession ? "started" : "failed")")
    }
    _ = ownSession   // iTunes reads the device's values after, and needs the session to stay
    let started = device.startService("com.apple.mobilebackup2")
    guard let connection = started.connection else {
        mobileTrace("backup: com.apple.mobilebackup2 did not start (\(started.error))")
        return false
    }
    defer { connection.invalidate() }
    let link = DeviceLink(connection)

    // The versions both ends speak, then that the device is ready.
    guard let hello = link.receive(), hello.array?.first?.string == "DLMessageVersionExchange",
          link.send(.array([.string("DLMessageVersionExchange"), .string("DLVersionsOk"), .int(300)])),
          link.receive()?.array?.first?.string == "DLMessageDeviceReady" else {
        mobileTrace("backup: device link version exchange failed")
        return false
    }
    guard link.process([("MessageName", .string("Hello")), ("SupportedProtocolVersions", .array([.real(2.0), .real(2.1)]))]),
          let answer = link.receive(), let code = answer.array?.dropFirst().first?["ErrorCode"]?.int, code == 0 else {
        mobileTrace("backup: hello was refused")
        return false
    }
    guard link.process([("MessageName", .string("Backup")), ("TargetIdentifier", .string(device.udid)), ("SourceIdentifier", .string(device.udid))]) else { return false }
    mobileTrace("backup: started")
    report(0)

    var succeeded = false, files = 0, bytes = 0
    while let message = link.receive(), let items = message.array, let kind = items.first?.string {
        if let progress = items.count > 3 ? items[3].double : nil, progress > 0, progress <= 100 { report(Int32(progress)) }
        switch kind {
        case "DLMessageDownloadFiles":
            // Files the device wants from the last backup.
            var errors: [(String, Plist)] = []
            for path in items.count > 1 ? (items[1].array ?? []).compactMap(\.string) : [] {
                _ = link.write(link.number(path.utf8.count) + Array(path.utf8))
                if let contents = readFile(root + "/" + path) {
                    var at = 0
                    while at < contents.count {
                        let end = min(at + 32768, contents.count)
                        _ = link.write(link.number(end - at + 1) + [fileData] + contents[at..<end])
                        at = end
                    }
                    _ = link.write(link.number(1) + [fileSuccess])
                } else {
                    let text = Array("No such file or directory".utf8)
                    _ = link.write(link.number(text.count + 1) + [fileErrorLocal] + text)
                    errors.append((path, .dictionary([("DLFileErrorString", .string("No such file or directory")), ("DLFileErrorCode", .int(-6))])))
                }
            }
            _ = link.write(link.number(0))
            _ = errors.isEmpty ? link.status(0, nil, .dictionary([])) : link.status(-13, "Multi status", .dictionary(errors))
        case "DLMessageUploadFiles":
            // The files being backed up, each as a name, a path and chunks.
            var failure = 0, failureText: String?
            receiving: while true {
                guard let nameLength = link.readNumber() else { return false }
                if nameLength == 0 { break }
                guard let name = link.read(nameLength), let pathLength = link.readNumber(), let path = link.read(pathLength) else { return false }
                let target = root + "/" + String(decoding: path, as: UTF8.self)
                makeFolders(folder(of: target))
                unlink(target)
                let output = open(target, O_WRONLY | O_CREAT | O_TRUNC, 0o644)
                if output < 0 { failure = deviceError(errno); failureText = String(cString: strerror(errno)) }
                _ = name
                guard var length = link.readNumber(), var code = link.read(1)?.first else { if output >= 0 { close(output) }; return false }
                while code == fileData {
                    guard let chunk = link.read(length - 1) else { if output >= 0 { close(output) }; return false }
                    if output >= 0 {
                        var done = 0
                        while done < chunk.count {
                            let wrote = chunk.withUnsafeBytes { write(output, $0.baseAddress! + done, chunk.count - done) }
                            if wrote <= 0 { failure = deviceError(errno); failureText = String(cString: strerror(errno)); break }
                            done += wrote
                        }
                    }
                    bytes += chunk.count
                    guard let next = link.readNumber() else { if output >= 0 { close(output) }; return false }
                    length = next
                    if length > 0 { guard let nextCode = link.read(1)?.first else { if output >= 0 { close(output) }; return false }; code = nextCode } else { break }
                }
                if output >= 0 { close(output) }
                if code == fileErrorRemote, length > 1, let text = link.read(length - 1) {
                    mobileTrace("backup: the device could not read a file: \(String(decoding: text, as: UTF8.self))")
                }
                files += 1
            }
            _ = failure == 0 ? link.status(0, nil, .dictionary([])) : link.status(failure, failureText, .dictionary([]))
        case "DLMessageGetFreeDiskSpace":
            _ = link.status(0, nil, .int(freeSpace(root)))
        case "DLContentsOfDirectory":
            var listing: [(String, Plist)] = []
            if items.count > 1, let path = items[1].string, let handle = opendir(root + "/" + path) {
                while let entry = readdir(handle) {
                    let name = withUnsafePointer(to: entry.pointee.d_name) { $0.withMemoryRebound(to: CChar.self, capacity: 256) { String(cString: $0) } }
                    guard name != ".", name != ".." else { continue }
                    var info = stat()
                    guard stat(root + "/" + path + "/" + name, &info) == 0 else { continue }
                    let isFolder = info.st_mode & S_IFMT == S_IFDIR
                    listing.append((name, .dictionary([("DLFileType", .string(isFolder ? "DLFileTypeDirectory" : "DLFileTypeRegular")),
                                                      ("DLFileSize", .int(Int64(info.st_size))),
                                                      ("DLFileModificationDate", .date(Double(info.st_mtim.tv_sec) - 978_307_200))])))
                }
                closedir(handle)
            }
            _ = link.status(0, nil, .dictionary(listing))
        case "DLMessageCreateDirectory":
            if items.count > 1, let path = items[1].string { makeFolders(root + "/" + path) }
            _ = link.status(0, nil, .dictionary([]))
        case "DLMessageMoveFiles", "DLMessageMoveItems":
            for (from, to) in items.count > 1 ? (items[1].dictionary ?? []) : [] {
                if let target = to.string {
                    makeFolders(folder(of: root + "/" + target))
                    rename(root + "/" + from, root + "/" + target)
                }
            }
            _ = link.status(0, nil, .dictionary([]))
        case "DLMessageRemoveFiles", "DLMessageRemoveItems":
            for path in items.count > 1 ? (items[1].array ?? []).compactMap(\.string) : [] {
                if unlink(root + "/" + path) != 0 { rmdir(root + "/" + path) }
            }
            _ = link.status(0, nil, .dictionary([]))
        case "DLMessageCopyItem":
            if items.count > 2, let from = items[1].string, let to = items[2].string, let contents = readFile(root + "/" + from) { writeFile(root + "/" + to, contents) }
            _ = link.status(0, nil, .dictionary([]))
        case "DLMessagePurgeDiskSpace":
            _ = link.status(-1, "Not enough space", .dictionary([]))
        case "DLMessageProcessMessage":
            let result = items.count > 1 ? items[1] : .null
            let error = result["ErrorCode"]?.int ?? 0
            mobileTrace("backup: finished (\(error)), \(files) files, \(bytes) bytes \(result)")
            succeeded = error == 0
            writeFile(directory + "/Status.plist", status(.null, state: "finished", full: true).binary())
            writeFile(directory + "/Info.plist", infoPlist(device).binary())
            report(100)
            return succeeded
        case "DLMessageDisconnect":
            mobileTrace("backup: the device hung up")
            return succeeded
        default:
            mobileTrace("backup: unknown message \(kind)")
        }
    }
    mobileTrace("backup: the connection ended")
    return succeeded
}

/// int AMSBackupWithOptions(sync, device, CFDictionaryRef options, ?, progress, context):
/// backs the device up, calling progress(sync, percent, context) as it goes,
/// and returns 0 when the backup is whole.
@c(_AMSBackupWithOptions)
public func AMSBackupWithOptions(_ first: Int, _ second: Int, _ options: Int, _ unused: Int, _ progress: Int, _ context: Int) -> Int {
    mobileTrace("AMSBackupWithOptions(\(String(first, radix: 16)), \(String(second, radix: 16)))")
    // The second is the device's identifier, a string; the first is not a device.
    let udid = CF.text(of: CFRef(bitPattern: second))
    mobileTrace("AMSBackupWithOptions device \(udid ?? "?")")
    let device = udid.flatMap { Devices.find(udid: $0) } ?? Devices.all().first
    guard let device else {
        mobileTrace("AMSBackupWithOptions: no device")
        return 3
    }
    let callback = unsafeBitCast(progress, to: BackupProgress?.self)
    let done = backUp(device) { percent in callback?(first, percent, UnsafeMutableRawPointer(bitPattern: context)) }
    mobileTrace("AMSBackupWithOptions -> \(done ? 0 : 1)")
    return done ? 0 : 1
}

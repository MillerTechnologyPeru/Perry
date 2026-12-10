#if canImport(Glibc)
import Glibc
#endif
import CPerryCarbon
import GraphiteCore
import GraphiteFiles
import Synchronization

// The Desktop Manager: a volume's desktop database of the applications that
// made files of a creator, the icons of a creator's file types, and the
// comments of files. A volume has a database whose reference number is
// positive, the same each time it is asked for. Here it is kept while the
// program runs; what is not in it is afpItemNotFound (-5012), as Mac OS
// 9.2.2 answers for a volume with an empty one
// (ReferenceTests/Retro68/DesktopManager-macos-9.2.2-ppc.txt), and a number
// that is no database's is rfNumErr.

private final class DesktopDatabases: @unchecked Sendable {

    struct Application: Equatable {
        var creator: UInt32
        var directory: Int32
        var name: [UInt8]
    }

    struct IconKey: Hashable {
        var creator: UInt32
        var type: UInt32
        var kind: UInt8
    }

    struct Database {
        var applications: [Application] = []
        var icons: [IconKey: [UInt8]] = [:]
        var iconOrder: [IconKey] = []
        var comments: [String: [UInt8]] = [:]
    }

    private struct State {
        var references: [Int16: Int16] = [:]
        var databases: [Int16: Database] = [:]
    }

    private let state = Mutex(State())

    /// The reference number of a volume's database, made the first time.
    func reference(volume: Int16) -> Int16 {
        state.withLock { state in
            if let number = state.references[volume] { return number }
            let number = Int16(state.references.count + 1)
            state.references[volume] = number
            state.databases[number] = Database()
            return number
        }
    }

    /// Runs a call on the database a reference number names: rfNumErr for
    /// one that isn't any.
    func with<Result>(_ reference: Int16, _ body: (inout Database) -> Result) -> Result? {
        state.withLock { state in
            guard state.databases[reference] != nil else { return nil }
            return body(&state.databases[reference]!)
        }
    }
}

private let desktops = DesktopDatabases()

private let notFound = MacError.desktopItemNotFound.osErr

/// The key of a file's comment: its folder and its name in any case.
private func commentKey(_ block: UnsafeMutablePointer<DTPB>) -> String {
    let name = block.pointee.header.ioNamePtr.map { pascalString(at: UnsafeRawPointer($0)).string } ?? ""
    return "\(block.pointee.ioDirID):\(name.lowercased())"
}

/// A call on a block's database; rfNumErr if there is none.
private func database(_ block: UnsafeMutablePointer<DTPB>, _ body: (inout DesktopDatabases.Database) -> Int16) -> Int16 {
    desktops.with(block.pointee.ioDTRefNum, body) ?? MacError.referenceNumber.osErr
}

private func path(_ block: UnsafeMutablePointer<DTPB>) -> Int16 {
    let found: (number: Int16, disc: Disc?)
    do {
        found = try namedVolume(block.pointee.header.ioNamePtr.map { UnsafePointer($0) }, block.pointee.header.ioVRefNum)
    } catch {
        return error.osErr
    }
    block.pointee.ioDTRefNum = desktops.reference(volume: found.number)
    return 0
}

private func addApplication(_ block: UnsafeMutablePointer<DTPB>) -> Int16 {
    let name = block.pointee.header.ioNamePtr.map { Array(pascalString(at: UnsafeRawPointer($0)).bytes) } ?? []
    let entry = DesktopDatabases.Application(creator: block.pointee.ioFileCreator, directory: block.pointee.ioDirID, name: name)
    return database(block) { database in
        database.applications.removeAll { $0.creator == entry.creator && $0.directory == entry.directory && $0.name == entry.name }
        database.applications.append(entry)
        return 0
    }
}

/// PBDTGetAPPL: the application of a creator by index, the latest added
/// first for index 0 and 1 and so on.
private func application(_ block: UnsafeMutablePointer<DTPB>) -> Int16 {
    database(block) { database in
        let matches = database.applications.filter { $0.creator == block.pointee.ioFileCreator }
        let index = max(1, Int(block.pointee.ioIndex))
        guard index <= matches.count else { return notFound }
        let entry = matches[matches.count - index]
        if let storage = block.pointee.header.ioNamePtr {
            storage[0] = UInt8(min(entry.name.count, 255))
            for (offset, byte) in entry.name.prefix(255).enumerated() { storage[1 + offset] = byte }
        }
        block.pointee.ioAPPLParID = entry.directory
        return 0
    }
}

private func removeApplication(_ block: UnsafeMutablePointer<DTPB>) -> Int16 {
    let name = block.pointee.header.ioNamePtr.map { Array(pascalString(at: UnsafeRawPointer($0)).bytes) } ?? []
    return database(block) { database in
        let before = database.applications.count
        database.applications.removeAll {
            $0.creator == block.pointee.ioFileCreator && $0.directory == block.pointee.ioDirID && $0.name == name
        }
        return database.applications.count < before ? 0 : notFound
    }
}

private func setComment(_ block: UnsafeMutablePointer<DTPB>) -> Int16 {
    guard block.pointee.ioDTReqCount >= 0 else { return MacError.parameter.osErr }
    let count = min(Int(block.pointee.ioDTReqCount), 200)
    let bytes = block.pointee.ioDTBuffer.map { buffer in
        (0 ..< count).map { buffer.load(fromByteOffset: $0, as: UInt8.self) }
    } ?? []
    let key = commentKey(block)
    return database(block) { database in
        database.comments[key] = bytes
        return 0
    }
}

private func comment(_ block: UnsafeMutablePointer<DTPB>) -> Int16 {
    let key = commentKey(block)
    return database(block) { database in
        guard let bytes = database.comments[key] else {
            block.pointee.ioDTActCount = 0
            return notFound
        }
        let count = max(0, min(Int(block.pointee.ioDTReqCount), bytes.count))
        if let buffer = block.pointee.ioDTBuffer {
            for index in 0 ..< count { buffer.storeBytes(of: bytes[index], toByteOffset: index, as: UInt8.self) }
        }
        block.pointee.ioDTActCount = Int32(count)
        return 0
    }
}

private func removeComment(_ block: UnsafeMutablePointer<DTPB>) -> Int16 {
    let key = commentKey(block)
    return database(block) { database in database.comments.removeValue(forKey: key) == nil ? notFound : 0 }
}

private func addIcon(_ block: UnsafeMutablePointer<DTPB>) -> Int16 {
    guard block.pointee.ioDTReqCount >= 0 else { return MacError.parameter.osErr }
    let count = Int(block.pointee.ioDTReqCount)
    let bytes = block.pointee.ioDTBuffer.map { buffer in (0 ..< count).map { buffer.load(fromByteOffset: $0, as: UInt8.self) } } ?? []
    let key = DesktopDatabases.IconKey(creator: block.pointee.ioFileCreator, type: block.pointee.ioFileType, kind: block.pointee.ioIconType)
    return database(block) { database in
        if database.icons[key] == nil { database.iconOrder.append(key) }
        database.icons[key] = bytes
        return 0
    }
}

private func icon(_ block: UnsafeMutablePointer<DTPB>) -> Int16 {
    let key = DesktopDatabases.IconKey(creator: block.pointee.ioFileCreator, type: block.pointee.ioFileType, kind: block.pointee.ioIconType)
    return database(block) { database in
        guard let bytes = database.icons[key] else {
            block.pointee.ioDTActCount = 0
            return notFound
        }
        let count = max(0, min(Int(block.pointee.ioDTReqCount), bytes.count))
        if let buffer = block.pointee.ioDTBuffer {
            for index in 0 ..< count { buffer.storeBytes(of: bytes[index], toByteOffset: index, as: UInt8.self) }
        }
        block.pointee.ioDTActCount = Int32(count)
        return 0
    }
}

/// PBDTGetIconInfo: the file types a creator has icons for, by index from 1,
/// each with the icon type, as many as there are kinds of icon.
private func iconInformation(_ block: UnsafeMutablePointer<DTPB>) -> Int16 {
    database(block) { database in
        let matches = database.iconOrder.filter { $0.creator == block.pointee.ioFileCreator }
        let index = Int(block.pointee.ioIndex)
        guard index >= 1, index <= matches.count else { return notFound }
        block.pointee.ioFileType = matches[index - 1].type
        block.pointee.ioIconType = matches[index - 1].kind
        return 0
    }
}

/// PBDTGetInfo: the database's size, which is what it keeps.
private func information(_ block: UnsafeMutablePointer<DTPB>) -> Int16 {
    database(block) { database in
        block.pointee.ioDTLgLen = Int32(database.comments.values.reduce(0) { $0 + $1.count } + database.icons.values.reduce(0) { $0 + $1.count })
        block.pointee.ioDTPyLen = block.pointee.ioDTLgLen
        return 0
    }
}

/// A call that does what a database that is only kept while the program runs
/// has no need to: PBDTFlush, PBDTCloseDown.
private func nothing(_ block: UnsafeMutablePointer<DTPB>) -> Int16 {
    database(block) { _ in 0 }
}

private func reset(_ block: UnsafeMutablePointer<DTPB>) -> Int16 {
    database(block) { database in
        database = DesktopDatabases.Database()
        return 0
    }
}

/// PBDTDelete: what a database has of a file, its comment.
private func delete(_ block: UnsafeMutablePointer<DTPB>) -> Int16 {
    let key = commentKey(block)
    return database(block) { database in
        database.comments.removeValue(forKey: key)
        return 0
    }
}

@c(_PBDTGetPath) public func PBDTGetPath(_ block: UnsafeMutablePointer<DTPB>?) -> Int16 { perform(block, asynchronous: false, path) }
@c(_PBDTOpenInform) public func PBDTOpenInform(_ block: UnsafeMutablePointer<DTPB>?) -> Int16 { perform(block, asynchronous: false, path) }
@c(_PBDTCloseDown) public func PBDTCloseDown(_ block: UnsafeMutablePointer<DTPB>?) -> Int16 { perform(block, asynchronous: false, nothing) }
@c(_PBDTAddAPPLSync) public func PBDTAddAPPLSync(_ block: UnsafeMutablePointer<DTPB>?) -> Int16 { perform(block, asynchronous: false, addApplication) }
@c(_PBDTAddAPPLAsync) public func PBDTAddAPPLAsync(_ block: UnsafeMutablePointer<DTPB>?) -> Int16 { perform(block, asynchronous: true, addApplication) }
@c(_PBDTGetAPPLSync) public func PBDTGetAPPLSync(_ block: UnsafeMutablePointer<DTPB>?) -> Int16 { perform(block, asynchronous: false, application) }
@c(_PBDTGetAPPLAsync) public func PBDTGetAPPLAsync(_ block: UnsafeMutablePointer<DTPB>?) -> Int16 { perform(block, asynchronous: true, application) }
@c(_PBDTRemoveAPPLSync) public func PBDTRemoveAPPLSync(_ block: UnsafeMutablePointer<DTPB>?) -> Int16 { perform(block, asynchronous: false, removeApplication) }
@c(_PBDTRemoveAPPLAsync) public func PBDTRemoveAPPLAsync(_ block: UnsafeMutablePointer<DTPB>?) -> Int16 { perform(block, asynchronous: true, removeApplication) }
@c(_PBDTSetCommentSync) public func PBDTSetCommentSync(_ block: UnsafeMutablePointer<DTPB>?) -> Int16 { perform(block, asynchronous: false, setComment) }
@c(_PBDTSetCommentAsync) public func PBDTSetCommentAsync(_ block: UnsafeMutablePointer<DTPB>?) -> Int16 { perform(block, asynchronous: true, setComment) }
@c(_PBDTGetCommentSync) public func PBDTGetCommentSync(_ block: UnsafeMutablePointer<DTPB>?) -> Int16 { perform(block, asynchronous: false, comment) }
@c(_PBDTGetCommentAsync) public func PBDTGetCommentAsync(_ block: UnsafeMutablePointer<DTPB>?) -> Int16 { perform(block, asynchronous: true, comment) }
@c(_PBDTRemoveCommentSync) public func PBDTRemoveCommentSync(_ block: UnsafeMutablePointer<DTPB>?) -> Int16 { perform(block, asynchronous: false, removeComment) }
@c(_PBDTRemoveCommentAsync) public func PBDTRemoveCommentAsync(_ block: UnsafeMutablePointer<DTPB>?) -> Int16 { perform(block, asynchronous: true, removeComment) }
@c(_PBDTAddIconSync) public func PBDTAddIconSync(_ block: UnsafeMutablePointer<DTPB>?) -> Int16 { perform(block, asynchronous: false, addIcon) }
@c(_PBDTAddIconAsync) public func PBDTAddIconAsync(_ block: UnsafeMutablePointer<DTPB>?) -> Int16 { perform(block, asynchronous: true, addIcon) }
@c(_PBDTGetIconSync) public func PBDTGetIconSync(_ block: UnsafeMutablePointer<DTPB>?) -> Int16 { perform(block, asynchronous: false, icon) }
@c(_PBDTGetIconAsync) public func PBDTGetIconAsync(_ block: UnsafeMutablePointer<DTPB>?) -> Int16 { perform(block, asynchronous: true, icon) }
@c(_PBDTGetIconInfoSync) public func PBDTGetIconInfoSync(_ block: UnsafeMutablePointer<DTPB>?) -> Int16 { perform(block, asynchronous: false, iconInformation) }
@c(_PBDTGetIconInfoAsync) public func PBDTGetIconInfoAsync(_ block: UnsafeMutablePointer<DTPB>?) -> Int16 { perform(block, asynchronous: true, iconInformation) }
@c(_PBDTGetInfoSync) public func PBDTGetInfoSync(_ block: UnsafeMutablePointer<DTPB>?) -> Int16 { perform(block, asynchronous: false, information) }
@c(_PBDTGetInfoAsync) public func PBDTGetInfoAsync(_ block: UnsafeMutablePointer<DTPB>?) -> Int16 { perform(block, asynchronous: true, information) }
@c(_PBDTFlushSync) public func PBDTFlushSync(_ block: UnsafeMutablePointer<DTPB>?) -> Int16 { perform(block, asynchronous: false, nothing) }
@c(_PBDTFlushAsync) public func PBDTFlushAsync(_ block: UnsafeMutablePointer<DTPB>?) -> Int16 { perform(block, asynchronous: true, nothing) }
@c(_PBDTResetSync) public func PBDTResetSync(_ block: UnsafeMutablePointer<DTPB>?) -> Int16 { perform(block, asynchronous: false, reset) }
@c(_PBDTResetAsync) public func PBDTResetAsync(_ block: UnsafeMutablePointer<DTPB>?) -> Int16 { perform(block, asynchronous: true, reset) }
@c(_PBDTDeleteSync) public func PBDTDeleteSync(_ block: UnsafeMutablePointer<DTPB>?) -> Int16 { perform(block, asynchronous: false, delete) }
@c(_PBDTDeleteAsync) public func PBDTDeleteAsync(_ block: UnsafeMutablePointer<DTPB>?) -> Int16 { perform(block, asynchronous: true, delete) }

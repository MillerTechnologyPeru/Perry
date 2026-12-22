import Testing
import Foundation
@testable import AppKitPrivate

/// A NIBArchive written from its parts, as the format lays it out: the
/// "NIBArchive" mark, two version words, then the count and offset of the
/// objects, keys, values and classes, and those tables.
private func nibArchiveBytes(classes: [String], keys: [String], values: [(key: Int, kind: UInt8, payload: [UInt8])],
                             objects: [(cls: Int, first: Int, count: Int)]) -> [UInt8] {
    func varint(_ value: Int) -> [UInt8] {
        var bytes: [UInt8] = [], rest = value
        while rest >= 0x80 { bytes.append(UInt8(rest & 0x7f)); rest >>= 7 }
        return bytes + [UInt8(rest) | 0x80]
    }
    func u32(_ value: Int) -> [UInt8] { (0..<4).map { UInt8(truncatingIfNeeded: value >> (8 * $0)) } }
    var objectTable: [UInt8] = [], keyTable: [UInt8] = [], valueTable: [UInt8] = [], classTable: [UInt8] = []
    for object in objects { objectTable += varint(object.cls) + varint(object.first) + varint(object.count) }
    for key in keys { keyTable += varint(key.utf8.count) + Array(key.utf8) }
    for value in values { valueTable += varint(value.key) + [value.kind] + value.payload }
    for name in classes { classTable += varint(name.utf8.count + 1) + varint(0) + Array(name.utf8) + [0] }
    var bytes: [UInt8] = Array("NIBArchive".utf8) + u32(1) + u32(10)
    var offset = 50
    let tables: [(Int, [UInt8])] = [(objects.count, objectTable), (keys.count, keyTable), (values.count, valueTable), (classes.count, classTable)]
    for (count, table) in tables {
        bytes += u32(count) + u32(offset)
        offset += table.count
    }
    return bytes + objectTable + keyTable + valueTable + classTable
}

@Test func nibArchiveReadsItsTables() throws {
    let bytes = nibArchiveBytes(
        classes: ["NSObject", "NSString"],
        keys: ["NSTag", "NSOn", "NSScale", "NSName", "NS.bytes", "NSNothing"],
        values: [(0, 2, [42, 0, 0, 0]), (1, 5, []), (2, 7, (0..<8).map { UInt8(truncatingIfNeeded: 2.5.bitPattern >> (8 * $0)) }),
                 (3, 10, [1, 0, 0, 0]), (5, 9, []), (4, 8, [0x83] + Array("abc".utf8))],
        objects: [(0, 0, 5), (1, 5, 1)])
    #expect(NibArchive.isNIBArchive(bytes))
    let archive = try #require(NibArchive(bytes))
    #expect(archive.objects.map(\.className) == ["NSObject", "NSString"])
    let root = archive.objects[0]
    #expect(archive.number(root.value("NSTag"))?.integer == 42)
    #expect(root.value("NSOn") == .bool(true))
    #expect(archive.number(root.value("NSScale"))?.real == 2.5)
    #expect(root.reference("NSName") == 1)
    #expect(archive.string("NSName", of: root) == "abc")
    #expect(root.value("NSNothing") == .null)
    #expect(root.value("NSMissing") == nil)
}

@Test func nibArchiveRefusesDamagedBytes() {
    #expect(NibArchive(Array("NIBArchive".utf8)) == nil)
    var bytes = nibArchiveBytes(classes: ["NSObject"], keys: ["NSTag"], values: [(0, 2, [1, 0, 0, 0])], objects: [(0, 0, 1)])
    #expect(NibArchive(bytes) != nil)
    bytes.removeLast(4)
    #expect(NibArchive(bytes) == nil)
    #expect(NibArchive([1, 2, 3]) == nil)
}

@Test func nibArchiveReadsAKeyedArchive() throws {
    let archiver = NSKeyedArchiver(requiringSecureCoding: false)
    archiver.encode(["title": "Hello", "count": 3] as NSDictionary, forKey: "IB.objectdata")
    archiver.finishEncoding()
    let archive = try #require(NibArchive([UInt8](archiver.encodedData)))
    #expect(archive.keyed)
    #expect(archive.objects.contains { $0.className == "NSDictionary" })
    let strings = archive.objects.indices.compactMap { archive.string(at: $0) }
    let inline = archive.objects.flatMap { $0.values.map(\.value) }.contains(.string("Hello"))
    #expect(strings.contains("Hello") || inline)
}

@Test func geometryStringsGiveTheirNumbers() {
    #expect(NibArchive.doubles("{{14, 13}, {96, 32}}") == [14, 13, 96, 32])
    #expect(NibArchive.doubles("{-1.5, 2e2}") == [-1.5, 200])
    #expect(NibArchive.doubles("") == [])
}

@Test func connectionsHaveTheirSelectorsAndSetters() {
    #expect(NibConnection.actionSelector("pressed:") == "pressed:")
    #expect(NibConnection.actionSelector("pressed") == "pressed:")
    #expect(NibConnection.setter("window") == "setWindow:")
    #expect(NibConnection.setter("") == nil)
}

@Test func nibObjectDataFindsItsLists() throws {
    // Objects: 0 the archive's root, 1 the object data, 2 the nib's root
    // object, 3 an outlet connector, 4 its label, 5 the connections array.
    let bytes = nibArchiveBytes(
        classes: ["NSObject", "NSIBObjectData", "NSCustomObject", "NSNibOutletConnector", "NSString", "NSArray"],
        keys: ["IB.objectdata", "NSRoot", "NSConnections", "NSSource", "NSDestination", "NSLabel", "NS.bytes", "UINibEncoderEmptyKey"],
        values: [(0, 10, [1, 0, 0, 0]),
                 (1, 10, [2, 0, 0, 0]), (2, 10, [5, 0, 0, 0]),
                 (3, 10, [2, 0, 0, 0]), (4, 10, [2, 0, 0, 0]), (5, 10, [4, 0, 0, 0]),
                 (6, 8, [0x86] + Array("window".utf8)),
                 (7, 10, [3, 0, 0, 0])],
        objects: [(0, 0, 1), (1, 1, 2), (2, 3, 0), (3, 3, 3), (4, 6, 1), (5, 7, 1)])
    let archive = try #require(NibArchive(bytes))
    let data = try #require(NibObjectData(archive))
    #expect(data.index == 1 && data.root == 2)
    #expect(data.connections == [3])
    #expect(NibConnection(archive, at: 3) == .outlet(source: 2, destination: 2, label: "window"))
    #expect(NibConnection(archive, at: 4) == nil)
}

@Test func storyboardInfoNamesItsNibs() {
    let info = StoryboardInfo([
        "NSStoryboardDesignatedEntryPointIdentifier": "Main",
        "NSStoryboardMainMenu": "MainMenu",
        "NSViewControllerIdentifiersToNibNames": ["Main": "Main-nib", "Detail": "Detail-nib"],
    ])
    #expect(info.entryPoint == "Main" && info.mainMenu == "MainMenu")
    #expect(info.nibName(for: "Detail") == "Detail-nib")
    #expect(info.nibName(for: "Nope") == nil)
    #expect(StoryboardInfo(directory: "/nonexistent.storyboardc") == nil)
}

@Test func nibFilesLookInsideNibDirectories() {
    let candidates = NibFiles.candidates(named: "Main", in: "/r")
    #expect(candidates.first == "/r/Main.nib")
    #expect(candidates.contains("/r/Main.nib/keyedobjects.nib"))
    #expect(NibFiles.directories(resources: "/r").prefix(2) == ["/r", "/r/Base.lproj"])
    #expect(NibFiles.unqualifiedClassName("App.Controller") == "Controller")
    #expect(NibFiles.unqualifiedClassName("Controller") == "Controller")
}

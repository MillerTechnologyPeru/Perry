import Testing
import Foundation
@testable import AppKitPrivate

private let header: [UInt8] = [4, 11] + Array("typedstream".utf8) + [0x81, 0xE8, 0x03]

@Test func typedStreamRecognizesItsHeader() {
    #expect(TypedStream.matches(header))
    #expect(!TypedStream.matches([1, 2, 3]))
    #expect(!TypedStream.matches([4, 11] + Array("notastream!!".utf8)))
}

@Test func typedStreamReadsNumbersAndStrings() {
    // A group of type "i" holding 7, then a group of type "f" holding 1.0 (the signature makes the stream big-endian).
    var bytes = header
    bytes += [0x84, 1, 0x69, 7]
    bytes += [0x84, 1, 0x66, 0x83, 0x3F, 0x80, 0, 0]
    let values = TypedStream.values(bytes)
    #expect(values?.count == 2)
    #expect(values?[0].integer == 7)
    #expect(values?[1].real == 1.0)
}

@Test func typedStreamReadsObjectsWithClasses() {
    var bytes = header
    // group "@": a new object of class "Thing" (version 1), one group "c" with 5, then the end marker.
    bytes += [0x84, 1, 0x40, 0x84, 0x84]
    bytes += [0x84, 5] + Array("Thing".utf8) + [1, 0x85]
    bytes += [0x84, 1, 0x63, 5, 0x86]
    let values = TypedStream.values(bytes)
    let object = values?.first?.object
    #expect(object?.className == "Thing")
    #expect(object?.classes.first?.version == 1)
    #expect(object?.values.first?.integer == 5)
}

@Test func typedStreamRejectsCutOffStreams() {
    #expect(TypedStream.values(header + [0x84, 1]) == nil)
}

@Test func typeEncodingsSplit() {
    #expect(TypeEncoding.split("@@i").map(String.init) == ["@", "@", "i"])
    #expect(TypeEncoding.split("{_NSPoint=ff}c").map(String.init) == ["{_NSPoint=ff}", "c"])
    #expect(TypeEncoding.array("[36c]")?.0 == 36)
}

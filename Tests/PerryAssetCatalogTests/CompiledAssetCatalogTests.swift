import Foundation
@testable import PerryAssetCatalog
import Testing

/// A compiled asset catalog of one image, as a BOM file: its key format,
/// its name's facet, and its rendition.
private struct Catalog {
    private var blocks: [[UInt8]] = [[]]

    private static func be32(_ value: Int) -> [UInt8] { (0..<4).map { UInt8(truncatingIfNeeded: value >> (24 - 8 * $0)) } }
    private static func be16(_ value: Int) -> [UInt8] { [UInt8(truncatingIfNeeded: value >> 8), UInt8(truncatingIfNeeded: value)] }
    static func le32(_ value: Int) -> [UInt8] { (0..<4).map { UInt8(truncatingIfNeeded: value >> (8 * $0)) } }
    static func le16(_ value: Int) -> [UInt8] { [UInt8(truncatingIfNeeded: value), UInt8(truncatingIfNeeded: value >> 8)] }

    private mutating func add(_ bytes: [UInt8]) -> Int {
        blocks.append(bytes)
        return blocks.count - 1
    }

    /// A tree of one leaf.
    private mutating func tree(_ entries: [(key: [UInt8], value: [UInt8])]) -> Int {
        var leaf = Self.be16(1) + Self.be16(entries.count) + Self.be32(0) + Self.be32(0)
        for entry in entries {
            let value = add(entry.value), key = add(entry.key)
            leaf += Self.be32(value) + Self.be32(key)
        }
        let node = add(leaf)
        return add(Array("tree".utf8) + Self.be32(1) + Self.be32(node) + Self.be32(4096) + Self.be32(entries.count) + [0])
    }

    /// The image `name`, `width` pixels wide, whose rendition at scale 1 is
    /// `data` after its CSI header.
    static func file(name: String, width: Int, height: Int, data: [UInt8]) -> [UInt8] {
        var catalog = Catalog()
        // Element, part, identifier and scale, as iTunes 12's catalog has
        // them among more.
        let format = [1, 2, 17, 12]
        let keyFormat = catalog.add(Array("tmfk".utf8) + le32(0) + le32(format.count) + format.flatMap(le32))
        let identifier = 42
        let facet = le32(0) + le16(1) + le16(17) + le16(identifier)
        let facets = catalog.tree([(Array(name.utf8), facet)])
        var csi = Array("ISTC".utf8) + le32(1) + le32(0) + le32(width) + le32(height) + le32(100) + Array("BGRA".utf8)
        csi += le32(0) + le32(0) + le16(12) + le16(0)
        csi += Array((name + ".png").utf8) + [UInt8](repeating: 0, count: 128 - name.utf8.count - 4)
        csi += le32(0) + [UInt8](repeating: 0, count: 12) + data
        let renditions = catalog.tree([(le16(0) + le16(0) + le16(identifier) + le16(1), csi)])
        let variables: [(String, Int)] = [("RENDITIONS", renditions), ("FACETKEYS", facets), ("KEYFORMAT", keyFormat)]
        var variableBytes = be32(variables.count)
        for (variable, index) in variables { variableBytes += be32(index) + [UInt8(variable.utf8.count)] + Array(variable.utf8) }
        // The header, then the blocks, the index of blocks and the variables.
        var file = Array("BOMStore".utf8) + be32(1) + be32(catalog.blocks.count)
        file += [UInt8](repeating: 0, count: 512 - file.count)
        var index = be32(catalog.blocks.count)
        for block in catalog.blocks {
            index += be32(block.isEmpty ? 0 : file.count) + be32(block.count)
            file += block
        }
        let indexOffset = file.count
        file += index
        let variablesOffset = file.count
        file += variableBytes
        file.replaceSubrange(16..<20, with: be32(indexOffset))
        file.replaceSubrange(24..<28, with: be32(variablesOffset))
        return file
    }
}

private func catalog(_ bytes: [UInt8]) throws -> CompiledAssetCatalog {
    let path = NSTemporaryDirectory() + "/perry-catalog-\(UUID().uuidString).car"
    try Data(bytes).write(to: URL(fileURLWithPath: path))
    defer { try? FileManager.default.removeItem(atPath: path) }
    return try #require(CompiledAssetCatalog(path: path))
}

/// Pixels in bands of rows, each LZVN without LZFSE's container, as older
/// catalogs (iTunes 12's) keep them: decoded without libcompression.
@Test func bareLZVNBandsDecode() throws {
    let rows: [[UInt8]] = [[1, 2, 3, 255, 4, 5, 6, 255], [7, 8, 9, 255, 10, 11, 12, 255]]
    // MLEC version 1, LZVN (3), two bands: KCBC, two zeros, its rows, its
    // length, then eight literals (0xe8) and the end of the stream (6).
    var data = Array("MLEC".utf8) + Catalog.le32(1) + Catalog.le32(3) + Catalog.le32(rows.count)
    for row in rows {
        let stream: [UInt8] = [0xe8] + row + [6, 0, 0, 0, 0, 0, 0, 0]
        data += Array("KCBC".utf8) + Catalog.le32(0) + Catalog.le32(0) + Catalog.le32(1) + Catalog.le32(stream.count) + stream
    }
    let images = try catalog(Catalog.file(name: "TransportPrev", width: 2, height: 2, data: data))
    #expect(images.contains(named: "TransportPrev"))
    let (content, scale) = try #require(images.content(named: "TransportPrev", dark: false, screenScale: 1))
    #expect(scale == 1)
    guard case .pixels(let pixels) = content else { Issue.record("no pixels"); return }
    #expect(pixels.width == 2 && pixels.height == 2)
    #expect(pixels.bytes == rows[0] + rows[1])
}

@Test func deepmap2PredictorTiles() throws {
    // One-pixel tiles with literal LZVN payloads. Each encodes an opaque
    // gray pixel with no prediction and zero chroma.
    func tile(_ gray: UInt8) -> [UInt8] {
        let bytes: [UInt8] = [0xe8, 255, 0, 0, 0, 0, gray * 2, 0, 0, 6, 0, 0, 0, 0, 0, 0, 0]
        return Catalog.le32(bytes.count) + bytes
    }
    func band(_ tiles: [UInt8], rows: Int = 1) -> [UInt8] {
        var payload = Array("dmp2".utf8) + [2, 1, 10, 4]
        payload += Catalog.le16(1) + Catalog.le16(rows) + tiles
        return Catalog.le32(1) + Catalog.le32(4) + Catalog.le32(payload.count) + Catalog.le32(0) + payload
    }
    func pixels(_ version: Int, _ data: [UInt8]) throws -> [UInt8]? {
        let header = Array("MLEC".utf8) + Catalog.le32(version) + Catalog.le32(11)
        let length = Catalog.le32(version == 3 ? 2 : data.count)
        let file = Catalog.file(name: "Art", width: 1, height: 2, data: header + length + data)
        let images = try catalog(file)
        guard case .pixels(let pixels)? = images.content(named: "Art", dark: false, screenScale: 1)?.content else { return nil }
        return pixels.bytes
    }
    let expected: [UInt8] = [10, 10, 10, 255, 20, 20, 20, 255]
    // Version zero also uses the predictor, with tile dimensions that
    // need not match the enclosing rendition.
    #expect(try pixels(0, band(tile(10) + tile(20))) == expected)
    #expect(try pixels(0, band(tile(10))) == nil)
    #expect(try pixels(0, band(tile(10), rows: 0)) == nil)
    #expect(try pixels(2, band(tile(10) + tile(20))) == expected)
    var chunks: [UInt8] = []
    for gray: UInt8 in [10, 20] {
        let block = band(tile(gray))
        chunks += Array("KCBC".utf8) + Catalog.le32(0) + Catalog.le32(0)
        chunks += Catalog.le32(1) + Catalog.le32(block.count) + block
    }
    #expect(try pixels(3, chunks) == expected)
    #expect(try pixels(2, band(tile(10), rows: 0)) == nil)
    #expect(try pixels(3, Array(chunks.dropLast())) == nil)
}

@Test func deepmap2IndexedTile() throws {
    func pixels(_ index: UInt8, colors: Int = 2, stride: Int = 4) throws -> [UInt8]? {
        // Transparent and half-opaque premultiplied BGRA entries, then
        // two literal LZVN indices with no separate alpha plane.
        var payload = Array("dmp2".utf8) + [4, 1, 10, 4]
        payload += Catalog.le16(2) + Catalog.le16(1)
        payload += Catalog.le16(colors) + Catalog.le16(stride)
        payload += [0, 0, 0, 0, 72, 50, 20, 128]
        let stream: [UInt8] = [0xe2, 0, index, 6, 0, 0, 0, 0, 0, 0, 0]
        payload += Catalog.le32(stream.count) + stream
        var block = Catalog.le32(1) + Catalog.le32(4)
        block += Catalog.le32(payload.count) + Catalog.le32(0) + payload
        var data = Array("MLEC".utf8) + Catalog.le32(0) + Catalog.le32(11)
        data += Catalog.le32(block.count) + block
        let images = try catalog(Catalog.file(name: "Logo", width: 2, height: 1, data: data))
        guard case .pixels(let pixels)? = images.content(named: "Logo", dark: false, screenScale: 1)?.content else { return nil }
        return pixels.bytes
    }
    #expect(try pixels(1) == [0, 0, 0, 0, 72, 50, 20, 128])
    #expect(try pixels(2) == nil)
    #expect(try pixels(1, colors: 256) == nil)
    #expect(try pixels(1, stride: 3) == nil)
}

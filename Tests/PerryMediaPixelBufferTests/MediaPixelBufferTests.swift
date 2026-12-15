import Testing
@testable import PerryAVFoundation

struct MediaPixelBufferTests {
    @Test func packedAndPlanarStorage() throws {
        let packed = try #require(MediaPixelBufferStorage.make(width: 3, height: 2, format: 0x4247_5241))
        #expect(packed.planes.isEmpty)
        #expect(packed.bytesPerRow >= 12)
        #expect(packed.dataSize >= packed.bytesPerRow * 2)
        packed.address.storeBytes(of: UInt8(42), as: UInt8.self)
        #expect(packed.address.load(as: UInt8.self) == 42)

        let planar = try #require(MediaPixelBufferStorage.make(width: 5, height: 3, format: 0x3432_3076))
        #expect(planar.planes.count == 2)
        #expect(planar.planes[0].width == 5)
        #expect(planar.planes[1].width == 3)
        #expect(planar.planes[1].height == 2)
        #expect(MediaPixelBufferStorage.make(width: 0, height: 1, format: 0x4247_5241) == nil)
        #expect(MediaPixelBufferStorage.make(width: 1, height: 1, format: 0) == nil)
    }

    @Test func poolKeepsOutstandingBuffersAlive() throws {
        let pool = try #require(MediaPixelBufferPool(width: 3, height: 2, format: 0x4247_5241,
                                                     rowAlignment: 128, minimumCount: 2))
        let first = try #require(pool.makeBuffer())
        #expect(first.bytesPerRow % 128 == 0)
        first.address.storeBytes(of: UInt8(73), as: UInt8.self)
        let second = try #require(pool.makeBuffer())
        #expect(first.address != second.address)
        pool.flush(flags: 1)
        #expect(first.address.load(as: UInt8.self) == 73)
    }

    @Test func wrapsCallerOwnedMemory() throws {
        let memory = UnsafeMutableRawPointer.allocate(byteCount: 32, alignment: 16)
        defer { memory.deallocate() }
        let packed = try #require(MediaPixelBufferStorage.wrapping(width: 2, height: 2, format: 0x4247_5241,
                                                                   address: memory, bytesPerRow: 16))
        #expect(packed.address == memory)
        packed.address.storeBytes(of: UInt8(17), as: UInt8.self)
        packed.unlock()
        packed.unlock()
        #expect(memory.load(as: UInt8.self) == 17)

        let planes: [MediaPixelBufferStorage.Plane] = [
            .init(address: memory, width: 4, height: 4, bytesPerRow: 4),
            .init(address: memory + 16, width: 2, height: 2, bytesPerRow: 4)
        ]
        let planar = try #require(MediaPixelBufferStorage.wrapping(width: 4, height: 4, format: 0x3432_3076,
                                                                  data: memory, size: 24, planes: planes))
        #expect(planar.planes[1].address == memory + 16)
        planar.unlock()
    }

    @Test func copiesRowsWithoutOverwritingPadding() {
        let input: [UInt8] = [1, 2, 3, 4, 5, 6, 7, 8]
        var output = [UInt8](repeating: 99, count: 16)
        let copied = input.withUnsafeBytes { source in
            output.withUnsafeMutableBytes { destination in
                PackedPixelFrame.copy(from: source.baseAddress!, count: source.count, to: destination.baseAddress!,
                                      capacity: destination.count, width: 1, height: 2, bytesPerRow: 8,
                                      swappingRedAndBlue: true)
            }
        }
        #expect(copied)
        #expect(output == [3, 2, 1, 4, 99, 99, 99, 99, 7, 6, 5, 8, 99, 99, 99, 99])
    }
}

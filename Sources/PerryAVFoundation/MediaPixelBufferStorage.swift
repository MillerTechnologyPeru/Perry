#if PERRY_COREVIDEO
import CoreVideo
import Foundation

/// Keeps a Media pixel buffer locked for the lifetime of the Darwin buffer.
/// The addresses handed to Darwin callers remain valid until this object goes away.
final class MediaPixelBufferStorage {
    struct Plane {
        let address: UnsafeMutableRawPointer
        let width: Int
        let height: Int
        let bytesPerRow: Int
    }

    private var buffer: CoreVideo.CVPixelBuffer?
    let address: UnsafeMutableRawPointer
    let dataSize: Int
    let bytesPerRow: Int
    let planes: [Plane]

    private init?(_ buffer: CoreVideo.CVPixelBuffer) {
        guard CoreVideo.CVPixelBufferLockBaseAddress(buffer, []) == 0 else { return nil }
        guard let address = CoreVideo.CVPixelBufferGetBaseAddress(buffer) else {
            _ = CoreVideo.CVPixelBufferUnlockBaseAddress(buffer, [])
            return nil
        }
        var planes: [Plane] = []
        for index in 0..<CoreVideo.CVPixelBufferGetPlaneCount(buffer) {
            guard let base = CoreVideo.CVPixelBufferGetBaseAddressOfPlane(buffer, index) else {
                _ = CoreVideo.CVPixelBufferUnlockBaseAddress(buffer, [])
                return nil
            }
            planes.append(Plane(address: base, width: CoreVideo.CVPixelBufferGetWidthOfPlane(buffer, index),
                                height: CoreVideo.CVPixelBufferGetHeightOfPlane(buffer, index),
                                bytesPerRow: CoreVideo.CVPixelBufferGetBytesPerRowOfPlane(buffer, index)))
        }
        self.buffer = buffer
        self.address = address
        self.dataSize = CoreVideo.CVPixelBufferGetDataSize(buffer)
        self.bytesPerRow = CoreVideo.CVPixelBufferGetBytesPerRow(buffer)
        self.planes = planes
    }

    /// Unlock before returning caller-owned memory through its release callback.
    func unlock() {
        guard let buffer else { return }
        _ = CoreVideo.CVPixelBufferUnlockBaseAddress(buffer, [])
        self.buffer = nil
    }

    deinit { unlock() }

    static func make(width: Int, height: Int, format: UInt32, rowAlignment: Int? = nil) -> MediaPixelBufferStorage? {
        guard validSize(width: width, height: height), validAlignment(rowAlignment) else { return nil }
        let attributes = rowAlignment.map { NSDictionary(dictionary: ["BytesPerRowAlignment": $0]) }
        var buffer: CoreVideo.CVPixelBuffer?
        guard CoreVideo.CVPixelBufferCreate(nil, width, height, format, attributes, &buffer) == 0, let buffer else { return nil }
        return MediaPixelBufferStorage(buffer)
    }

    static func wrapping(width: Int, height: Int, format: UInt32, address: UnsafeMutableRawPointer,
                         bytesPerRow: Int) -> MediaPixelBufferStorage? {
        guard validSize(width: width, height: height), bytesPerRow > 0, height <= Int.max / bytesPerRow else { return nil }
        var buffer: CoreVideo.CVPixelBuffer?
        guard CoreVideo.CVPixelBufferCreateWithBytes(nil, width, height, format, address, bytesPerRow,
                                                     nil, nil, nil, &buffer) == 0, let buffer else { return nil }
        return MediaPixelBufferStorage(buffer)
    }

    static func wrapping(width: Int, height: Int, format: UInt32, data: UnsafeMutableRawPointer?, size: Int,
                         planes: [Plane]) -> MediaPixelBufferStorage? {
        guard validSize(width: width, height: height), !planes.isEmpty, planes.count <= 16, size >= 0 else { return nil }
        var addresses: [UnsafeMutableRawPointer?] = planes.map { $0.address }
        var widths = planes.map(\.width), heights = planes.map(\.height), strides = planes.map(\.bytesPerRow)
        var buffer: CoreVideo.CVPixelBuffer?
        let result = CoreVideo.CVPixelBufferCreateWithPlanarBytes(nil, width, height, format, data, size, planes.count,
                                                                  &addresses, &widths, &heights, &strides, nil, nil, nil, &buffer)
        guard result == 0, let buffer, let storage = MediaPixelBufferStorage(buffer),
              storage.planes.count == planes.count,
              zip(storage.planes, planes).allSatisfy({ actual, given in
                  actual.address == given.address && actual.width == given.width && actual.height == given.height
                      && actual.bytesPerRow == given.bytesPerRow
              }) else { return nil }
        return storage
    }

    static func validSize(width: Int, height: Int) -> Bool {
        width > 0 && height > 0 && width <= (Int.max - 4_194_304) / 8 &&
            height <= Int.max / (width * 8 + 4_194_304)
    }

    static func validAlignment(_ alignment: Int?) -> Bool {
        guard let alignment else { return true }
        return alignment > 0 && alignment <= 1_048_576
    }

    fileprivate convenience init?(pool: MediaPixelBufferPool) {
        var buffer: CoreVideo.CVPixelBuffer?
        guard CoreVideo.CVPixelBufferPoolCreatePixelBuffer(nil, pool.pool, &buffer) == 0, let buffer else { return nil }
        self.init(buffer)
    }
}

/// Owns Media's reusable pixel storage for a Darwin pixel-buffer pool.
final class MediaPixelBufferPool {
    fileprivate let pool: CoreVideo.CVPixelBufferPool

    init?(width: Int, height: Int, format: UInt32, rowAlignment: Int?, minimumCount: Int?) {
        guard MediaPixelBufferStorage.validSize(width: width, height: height),
              MediaPixelBufferStorage.validAlignment(rowAlignment) else { return nil }
        var attributes: [String: Any] = ["Width": width, "Height": height, "PixelFormatType": format]
        if let rowAlignment { attributes["BytesPerRowAlignment"] = rowAlignment }
        let poolAttributes = minimumCount.map { NSDictionary(dictionary: ["MinimumBufferCount": max(0, $0)]) }
        var pool: CoreVideo.CVPixelBufferPool?
        guard CoreVideo.CVPixelBufferPoolCreate(nil, poolAttributes, attributes as NSDictionary, &pool) == 0, let pool else { return nil }
        self.pool = pool
    }

    func makeBuffer() -> MediaPixelBufferStorage? { MediaPixelBufferStorage(pool: self) }

    func flush(flags: UInt64) {
        CoreVideo.CVPixelBufferPoolFlush(pool, CVPixelBufferPoolFlushFlags(rawValue: flags))
    }
}
#endif

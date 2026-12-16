// The PVR texture container (version 3), which MetalKit's texture loader
// reads beside picture files. A 52-byte header gives the pixel format, the
// color space and the size; metadata follows, then the levels, largest
// first. Read here: eight-bit RGBA and PVRTC (decoded to RGBA, since other
// GPUs can't sample it), of one 2D surface, and its largest level only.
// Its pixels are the file's: nothing is premultiplied.

struct PVRTexture {
    var pixels: TextureImages.Pixels
    let sRGB: Bool

    private static let magic: [UInt8] = [0x50, 0x56, 0x52, 3]
    private static let headerSize = 52
    /// "rgba" in the low half, each channel's eight bits in the high half.
    private static let rgba8888: UInt64 = 0x0808_0808_6162_6772

    /// Whether the data starts as a PVR file does.
    static func matches(_ data: [UInt8]) -> Bool { data.starts(with: magic) }

    /// Nil for a PVR file of a kind not read here, or one cut short.
    init?(_ data: [UInt8]) {
        guard Self.matches(data), data.count >= Self.headerSize else { return nil }
        func word(_ offset: Int) -> UInt32 {
            (0..<4).reduce(0) { $0 | UInt32(data[offset + $1]) << (8 * $1) }
        }
        let format = UInt64(word(8)) | UInt64(word(12)) << 32
        let height = Int(word(24)), width = Int(word(28))
        // Depth, surfaces and faces: a plain 2D texture.
        guard word(32) == 1, word(36) == 1, word(40) == 1,
              (1...16384).contains(width), (1...16384).contains(height) else { return nil }
        let start = Self.headerSize + Int(word(48))
        guard start <= data.count else { return nil }
        let bytes: [UInt8]
        switch format {
        case Self.rgba8888:
            let size = width * height * 4
            guard data.count - start >= size else { return nil }
            bytes = Array(data[start..<start + size])
        case 0...3:   // PVRTC: 2 bits RGB and RGBA, then 4 bits RGB and RGBA
            let level = Array(data[start...])
            let decoded = level.withUnsafeBytes {
                PVRTC.decode($0.baseAddress!, $0.count, width: width, height: height, twoBit: format < 2)
            }
            guard let decoded else { return nil }
            defer { decoded.deallocate() }
            bytes = Array(UnsafeBufferPointer(start: decoded, count: width * height * 4))
        default:
            return nil
        }
        pixels = TextureImages.Pixels(width: width, height: height, bytes: bytes)
        sRGB = word(16) == 1
    }
}

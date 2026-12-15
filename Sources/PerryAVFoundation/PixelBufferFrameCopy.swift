/// Copies a tightly packed 32-bit frame into a buffer with a possibly padded stride.
enum PackedPixelFrame {
    static func copy(from source: UnsafeRawPointer, count: Int, to destination: UnsafeMutableRawPointer,
                     capacity: Int, width: Int, height: Int, bytesPerRow: Int, swappingRedAndBlue: Bool) -> Bool {
        guard width > 0, height > 0, width <= Int.max / 4 else { return false }
        let rowSize = width * 4
        guard bytesPerRow >= rowSize, height <= Int.max / bytesPerRow, height <= Int.max / rowSize,
              count >= rowSize * height, capacity >= bytesPerRow * height else { return false }
        for row in 0..<height {
            let target = destination + row * bytesPerRow
            target.copyMemory(from: source + row * rowSize, byteCount: rowSize)
            if swappingRedAndBlue {
                for column in 0..<width {
                    let pixel = target + column * 4
                    let red = pixel.load(fromByteOffset: 0, as: UInt8.self)
                    let blue = pixel.load(fromByteOffset: 2, as: UInt8.self)
                    pixel.storeBytes(of: blue, toByteOffset: 0, as: UInt8.self)
                    pixel.storeBytes(of: red, toByteOffset: 2, as: UInt8.self)
                }
            }
        }
        return true
    }
}

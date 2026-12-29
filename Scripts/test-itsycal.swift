// Check Itsycal 0.15.15's packed Deepmap2 images on Linux.
// swiftc Sources/PerryAssetCatalog/*.swift Scripts/test-itsycal.swift -o /tmp/test-itsycal
// /tmp/test-itsycal .build/debug/libPerrycompression.so /path/to/Itsycal.app
import Glibc

@main
enum ItsycalImages {
    static func fail(_ message: String) -> Never {
        print(message)
        exit(1)
    }

    static func main() {
        let args = CommandLine.arguments
        guard args.count == 3 else { fail("Usage: test-itsycal libPerrycompression.so Itsycal.app") }
        guard let library = dlopen(args[1], RTLD_NOW),
              let decode = dlsym(library, "_compression_decode_buffer") else {
            fail("Cannot load the compression decoder from \(args[1])")
        }
        CompiledAssetCatalog.decode = unsafeBitCast(decode, to: CompiledAssetCatalog.Decode.self)
        guard let catalog = CompiledAssetCatalog(path: args[2] + "/Contents/Resources/Assets.car") else {
            fail("Cannot open the app's asset catalog")
        }

        let navigation = ["btnPrev", "btnToday", "btnNext"]
        let toolbar = ["btnAdd", "btnPin", "btnCal", "btnOpt"]
        for scale in [1, 2] {
            var masks = Set<[UInt8]>()
            for name in navigation + toolbar {
                let side = (navigation.contains(name) ? 18 : 22) * scale
                guard let (image, actualScale) = catalog.content(named: name, dark: false, screenScale: scale),
                      case .pixels(let pixels) = image, actualScale == Double(scale),
                      pixels.width == side, pixels.height == side else {
                    fail("Expected \(name) at \(scale)x to decode to \(side)×\(side) pixels")
                }
                let mask = stride(from: 3, to: pixels.bytes.count, by: 4).map { pixels.bytes[$0] }
                guard mask.contains(0), mask.contains(where: { $0 > 0 }), masks.insert(mask).inserted else {
                    fail("Empty, solid or duplicate image for \(name) at \(scale)x")
                }
            }
            print("Verified \(masks.count) Itsycal button images at \(scale)x")
        }
    }
}

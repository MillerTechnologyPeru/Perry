import Glibc
import CPerryGeometry
import PerryAssetCatalog
import PerryObjCInterop

// The main bundle's compiled asset catalog (Contents/Resources/Assets.car),
// which +[NSColor colorNamed:] and +[NSImage imageNamed:] fall back to for
// names that are neither system colors nor loose image files.

enum AppKitAssets {
    nonisolated(unsafe) static let main: CompiledAssetCatalog? = catalog(resources: NSBundle.main().bundlePath() + "/Contents/Resources")

    nonisolated(unsafe) private static var catalogs: [String: CompiledAssetCatalog?] = [:]

    /// The compiled asset catalog among a bundle's resources, read once:
    /// -[NSBundle imageForResource:] looks in a framework's own.
    static func catalog(resources: String) -> CompiledAssetCatalog? {
        if let catalog = catalogs[resources] { return catalog }
        if CompiledAssetCatalog.decode == nil {
            CompiledAssetCatalog.decode = Symbols.symbol("/usr/lib/libcompression.dylib", "_compression_decode_buffer")
                .map { unsafeBitCast($0, to: CompiledAssetCatalog.Decode.self) }
        }
        let catalog = CompiledAssetCatalog(path: resources + "/Assets.car")
        catalogs[resources] = catalog
        return catalog
    }

    /// A named color, in the current appearance's variant.
    static func color(named name: String) -> NSColor? {
        guard let components = main?.color(named: name, dark: Appearances.currentIsDark) else { return nil }
        switch components.count {
        case 2: return NSColor(white: CGFloat(components[0]), alpha: CGFloat(components[1]))
        case 4...: return NSColor(red: CGFloat(components[0]), green: CGFloat(components[1]), blue: CGFloat(components[2]), alpha: CGFloat(components[3]))
        default: return nil
        }
    }

    /// The scale of the images picked for the display: its own, rounded up,
    /// from @1x to @3x, so an image is never shown larger than it was made
    /// (@2x for a desktop scaled by 166%).
    static var displayScale: Int { max(1, min(3, Int((Screens.display.density - 0.01).rounded(.up)))) }

    /// A named image's bitmap at the display's scale (see displayScale), and
    /// its size in points.
    static func image(named name: String, in catalog: CompiledAssetCatalog? = AppKitAssets.main) -> (image: CGRef, size: CGSize)? {
        guard CG.ready, let (pixels, scale) = catalog?.pixels(named: name, dark: Appearances.currentIsDark, screenScale: displayScale),
              let space = CG.colorSpaceCreateDeviceRGB() else { return nil }
        defer { CG.release(space) }
        var bytes = pixels.bytes
        let image: CGRef? = bytes.withUnsafeMutableBytes { buffer in
            // Premultiplied alpha first in 32-bit little-endian words: BGRA.
            guard let context = CG.bitmapContextCreate(buffer.baseAddress, pixels.width, pixels.height, 8, pixels.width * 4, space, 2 | 0x2000)
            else { return nil }
            defer { CG.release(context) }
            return CG.bitmapContextCreateImage(context)
        }
        guard let image else { return nil }
        return (image, CGSize(width: CGFloat(pixels.width) / CGFloat(scale), height: CGFloat(pixels.height) / CGFloat(scale)))
    }

    /// A PNG Scripts/extract-assets.sh decoded on a Mac for a rendition
    /// Perry can't decode (vector and deepmap ones), and its scale.
    static func extractedImage(named name: String, in catalog: CompiledAssetCatalog? = AppKitAssets.main) -> (path: String, scale: Int)? {
        catalog?.extractedImageFiles(named: name, dark: Appearances.currentIsDark, screenScale: displayScale)
            .first { access($0.path, R_OK) == 0 }
    }

    /// A named image kept as a PDF, which ImageIO renders.
    static func pdf(named name: String, in catalog: CompiledAssetCatalog? = AppKitAssets.main) -> [UInt8]? {
        catalog?.pdf(named: name, dark: Appearances.currentIsDark)
    }

    static func isTemplate(named name: String, in catalog: CompiledAssetCatalog? = AppKitAssets.main) -> Bool { catalog?.isTemplate(named: name) ?? false }
}

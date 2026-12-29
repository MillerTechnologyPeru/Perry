import Glibc
import CPerryGeometry
import PerryAssetCatalog
import PerryObjCInterop

// The main bundle's compiled asset catalog (Contents/Resources/Assets.car),
// which +[NSColor colorNamed:] and +[NSImage imageNamed:] fall back to for
// names that are neither system colors nor loose image files.

enum AppKitAssets {
    nonisolated(unsafe) static let main: CompiledAssetCatalog? = catalog(resources: NSBundle.main().bundlePath() + "/Contents/Resources")
    nonisolated(unsafe) static let systemGlyphs = glyphCatalog(named: "CoreGlyphs")
    nonisolated(unsafe) static let privateGlyphs = glyphCatalog(named: "CoreGlyphsPrivate")

    private static func glyphCatalog(named name: String) -> CompiledAssetCatalog? {
        let root = getenv("PERRY_DARWIN_ROOT").map { String(cString: $0) } ?? ""
        let resources = "/System/Library/PrivateFrameworks/SFSymbols.framework/Versions/A/Resources/"
        return catalog(resources: root + resources + name + ".bundle/Contents/Resources")
    }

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
    static func color(named name: String, in catalog: CompiledAssetCatalog? = AppKitAssets.main) -> NSColor? {
        guard let catalog, let components = catalog.color(named: name, dark: Appearances.currentIsDark) else { return nil }
        let color: NSColor
        switch components.count {
        case 2: color = NSColor(white: CGFloat(components[0]), alpha: CGFloat(components[1]))
        case 4...: color = NSColor(red: CGFloat(components[0]), green: CGFloat(components[1]), blue: CGFloat(components[2]), alpha: CGFloat(components[3]))
        default: return nil
        }
        color.colorAsset = (name, catalog)
        color.markResolved()
        return color
    }

    /// The scale of the images picked for the display: its own, rounded up,
    /// from @1x to @3x, so an image is never shown larger than it was made
    /// (@2x for a desktop scaled by 166%).
    static var displayScale: Int { max(1, min(3, Int((Screens.display.density - 0.01).rounded(.up)))) }

    /// A named image's bitmap at the display's scale (see displayScale), and
    /// its size in points.
    static func image(named name: String, in catalog: CompiledAssetCatalog? = AppKitAssets.main) -> (image: CGRef, size: CGSize)? {
        guard CG.ready, let (content, scale) = catalog?.content(named: name, dark: Appearances.currentIsDark, screenScale: displayScale) else { return nil }
        guard case .pixels(let pixels) = content else {
            guard case .file(let file) = content, let image = decode(file) else { return nil }
            return (image, CGSize(width: CGFloat(CG.imageGetWidth(image)) / CGFloat(scale), height: CGFloat(CG.imageGetHeight(image)) / CGFloat(scale)))
        }
        guard let space = CG.colorSpaceCreateDeviceRGB() else { return nil }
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

    /// The image ImageIO decodes from a file's bytes.
    private static func decode(_ file: [UInt8]) -> CGRef? {
        let data = file.withUnsafeBytes { NSData.make(bytes: $0.baseAddress, length: UInt($0.count)) }
        guard let source = CG.imageSourceCreateWithData(data.objcObject, nil) else { return nil }
        defer { CG.release(source) }
        return CG.imageSourceCreateImageAtIndex(source, 0, nil)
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

    /// A named image kept as an SVG, drawn at the display's scale, and its
    /// size in points.
    static func svg(named name: String, in catalog: CompiledAssetCatalog? = AppKitAssets.main) -> (image: CGRef, size: CGSize)? {
        guard let bytes = catalog?.svg(named: name, dark: Appearances.currentIsDark), let svg = SVGImage(bytes) else { return nil }
        return draw(svg)
    }

    static func symbol(named name: String, in catalog: CompiledAssetCatalog? = AppKitAssets.main) -> (image: CGRef, size: CGSize)? {
        guard let bytes = catalog?.symbolSVG(named: name, dark: Appearances.currentIsDark),
              let svg = SVGImage(bytes, monochromeSymbol: true), !svg.shapes.isEmpty else { return nil }
        return draw(svg)
    }

    private static func draw(_ svg: SVGImage) -> (image: CGRef, size: CGSize)? {
        guard CG.ready, let space = CG.colorSpaceCreateDeviceRGB() else { return nil }
        defer { CG.release(space) }
        let scale = CGFloat(displayScale)
        let width = max(1, Int((CGFloat(svg.width) * scale).rounded(.up))), height = max(1, Int((CGFloat(svg.height) * scale).rounded(.up)))
        // Premultiplied alpha first in 32-bit little-endian words: BGRA.
        guard let context = CG.bitmapContextCreate(nil, width, height, 8, width * 4, space, 2 | 0x2000) else { return nil }
        defer { CG.release(context) }
        // SVG's y grows down.
        CG.translateCTM(context, 0, CGFloat(height))
        CG.scaleCTM(context, scale, -scale)
        for shape in svg.shapes {
            guard let path = CG.pathCreateMutable() else { continue }
            defer { CG.release(path) }
            for segment in shape.path {
                switch segment {
                case .move(let p): CG.pathMoveToPoint(path, nil, CGFloat(p.x), CGFloat(p.y))
                case .line(let p): CG.pathAddLineToPoint(path, nil, CGFloat(p.x), CGFloat(p.y))
                case .curve(let c1, let c2, let p):
                    CG.pathAddCurveToPoint(path, nil, CGFloat(c1.x), CGFloat(c1.y), CGFloat(c2.x), CGFloat(c2.y), CGFloat(p.x), CGFloat(p.y))
                case .close: CG.pathCloseSubpath(path)
                }
            }
            if let fill = shape.fill, let color = CG.colorCreateSRGB(CGFloat(fill.red), CGFloat(fill.green), CGFloat(fill.blue), CGFloat(fill.alpha)) {
                CG.setFillColorWithColor(context, color)
                CG.release(color)
                Compositing.drawing(shape.clearsBehind ? 0 : 2, in: context) { context in
                    CG.addPath(context, path)
                    if shape.evenOdd { CG.eoFillPath(context) } else { CG.fillPath(context) }
                }
            }
            if let stroke = shape.stroke, shape.strokeWidth > 0,
               let color = CG.colorCreateSRGB(CGFloat(stroke.red), CGFloat(stroke.green), CGFloat(stroke.blue), CGFloat(stroke.alpha)) {
                CG.setStrokeColorWithColor(context, color)
                CG.release(color)
                CG.setLineWidth(context, CGFloat(shape.strokeWidth))
                CG.addPath(context, path)
                CG.strokePath(context)
            }
        }
        guard let image = CG.bitmapContextCreateImage(context) else { return nil }
        return (image, CGSize(width: CGFloat(svg.width), height: CGFloat(svg.height)))
    }

    static func isTemplate(named name: String, in catalog: CompiledAssetCatalog? = AppKitAssets.main) -> Bool { catalog?.isTemplate(named: name) ?? false }
}

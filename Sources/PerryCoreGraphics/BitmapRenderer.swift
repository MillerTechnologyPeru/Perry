import CoreGraphicsPrivate
import struct Foundation.Data
import struct Foundation.URL
import Silica
import SilicaCairo
import SilicaOnyx2D

/// Onyx2D is the bitmap destination. Keep a Cairo renderer with the same
/// state for the existing PDF-style pattern and image-mask operations that
/// don't yet have a Silica renderer command.
final class BitmapRenderer: Renderer {
    let bitmap: CoreGraphicsPrivate.BitmapContext
    let cairo: CairoRenderer
    private var useCairo = false
    private var layers = 0
    private var fonts: [String: Onyx2DFontFace] = [:]

    init?(width: Int, height: Int, cairo: CairoRenderer) {
        guard let bitmap = CoreGraphicsPrivate.BitmapContext(width: width, height: height, origin: .topLeft) else { return nil }
        self.bitmap = bitmap
        self.cairo = cairo
    }

    var size: Size { bitmap.graphics.size }
    var usesOnyx: Bool { !useCairo }
    private var mirrorPainting: Bool { !usesOnyx || layers > 0 }
    private var onyx: any Renderer { bitmap.graphics.renderer }

    /// Switches to the compatibility renderer before an operation requiring
    /// a Cairo-specific pattern or mask. State has been mirrored from creation.
    func requireCairo() { useCairo = true }

    func saveState() { onyx.saveState(); cairo.saveState() }
    func restoreState() { onyx.restoreState(); cairo.restoreState() }
    func concatenate(_ transform: Silica.AffineTransform) { onyx.concatenate(transform); cairo.concatenate(transform) }
    func setAlpha(_ alpha: Double) { onyx.setAlpha(alpha); cairo.setAlpha(alpha) }
    func setBlendMode(_ mode: BlendMode) { onyx.setBlendMode(mode); cairo.setBlendMode(mode) }
    func setShouldAntialias(_ enabled: Bool) { onyx.setShouldAntialias(enabled); cairo.setShouldAntialias(enabled) }
    func setFillColor(_ color: Color) { onyx.setFillColor(bitmapColor(color)); cairo.setFillColor(color) }
    func setStrokeColor(_ color: Color) { onyx.setStrokeColor(bitmapColor(color)); cairo.setStrokeColor(color) }
    func setStrokeStyle(_ style: StrokeStyle) { onyx.setStrokeStyle(style); cairo.setStrokeStyle(style) }
    func setShadow(_ shadow: Shadow?) { onyx.setShadow(shadow); cairo.setShadow(shadow) }
    func setInterpolationQuality(_ quality: InterpolationQuality) {
        onyx.setInterpolationQuality(quality)
        cairo.setInterpolationQuality(quality)
    }

    func fill(_ path: Path, rule: FillRule) {
        if usesOnyx { onyx.fill(path, rule: rule) }
        if mirrorPainting { cairo.fill(path, rule: rule) }
    }

    func stroke(_ path: Path) {
        if usesOnyx { onyx.stroke(path) }
        if mirrorPainting { cairo.stroke(path) }
    }

    func clip(to path: Path, rule: FillRule) {
        onyx.clip(to: path, rule: rule)
        cairo.clip(to: path, rule: rule)
    }

    func resetClip() { onyx.resetClip(); cairo.resetClip() }

    func clear(_ rect: Rect) {
        if usesOnyx { onyx.clear(rect) }
        if mirrorPainting { cairo.clear(rect) }
    }

    func draw(_ image: Silica.Image, in rect: Rect) {
        if usesOnyx { onyx.draw(image, in: rect) }
        if mirrorPainting { cairo.draw(image, in: rect) }
    }

    func drawLinearGradient(_ gradient: Gradient, start: Point, end: Point, options: GradientOptions) {
        if usesOnyx { onyx.drawLinearGradient(gradient, start: start, end: end, options: options) }
        if mirrorPainting { cairo.drawLinearGradient(gradient, start: start, end: end, options: options) }
    }

    func drawRadialGradient(_ gradient: Gradient, startCenter: Point, startRadius: Double,
                            endCenter: Point, endRadius: Double, options: GradientOptions) {
        if usesOnyx {
            onyx.drawRadialGradient(gradient, startCenter: startCenter, startRadius: startRadius,
                                   endCenter: endCenter, endRadius: endRadius, options: options)
        }
        if mirrorPainting {
            cairo.drawRadialGradient(gradient, startCenter: startCenter, startRadius: startRadius,
                                     endCenter: endCenter, endRadius: endRadius, options: options)
        }
    }

    func beginTransparencyLayer(in rect: Rect?) {
        layers += 1
        onyx.beginTransparencyLayer(in: rect)
        cairo.beginTransparencyLayer(in: rect)
    }

    func endTransparencyLayer() {
        guard layers > 0 else { return }
        layers -= 1
        onyx.endTransparencyLayer()
        cairo.endTransparencyLayer()
    }

    func draw(_ glyphs: [Glyph], at positions: [Point], font: Font, textMatrix: Silica.AffineTransform, mode: TextDrawingMode) {
        if usesOnyx {
            if let face = outlineFace(font.face) {
                onyx.draw(glyphs, at: positions, font: Font(face: face, size: font.size), textMatrix: textMatrix, mode: mode)
            } else {
                requireCairo()
            }
        }
        cairo.draw(glyphs, at: positions, font: font, textMatrix: textMatrix, mode: mode)
    }

    private func outlineFace(_ face: any FontFace) -> Onyx2DFontFace? {
        if let face = face as? Onyx2DFontFace { return face }
        guard let face = face as? CairoFontHandle, let file = face.file else { return nil }
        let key = "\(file.path)#\(file.index)"
        if let cached = fonts[key] { return cached }
        // FontConfig's upper index bits encode named variable-font instances.
        guard file.index < 0x10000,
              let data = try? Data(contentsOf: URL(fileURLWithPath: file.path)),
              let outline = Onyx2DFontFace(bytes: Array(data), index: file.index) else { return nil }
        fonts[key] = outline
        return outline
    }

    func beginPage() { cairo.beginPage() }
    func endPage() { cairo.endPage() }
    func finish() throws(SilicaError) { try cairo.finish() }
    func makeImage() -> Silica.Image? { usesOnyx ? bitmap.image : cairo.makeImage() }
}

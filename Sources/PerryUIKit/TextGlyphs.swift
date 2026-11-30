import Glibc
import PerryObjCInterop

// Text classes from UIFoundation and CoreText that SwiftUI's text names:
// adaptive image glyphs (Genmoji), the platters text can be encapsulated in,
// and the class that chooses text's graphics contexts.
//
// An adaptive image glyph's content is a HEIC image of several strikes whose
// metadata holds the glyph's identifier and description. That format is not
// read here, so no content makes a glyph: the initializers fail, as Darwin's
// do for content they can't read.

/// UTType for public.heic, the content type of adaptive image glyphs.
private func heicType() -> NSObject? {
    ObjCClass(named: "UTType").object.sendTypeWithIdentifier("public.heic")
}

extension NSObject {
    @ObjCMethod("typeWithIdentifier:") func sendTypeWithIdentifier(_ identifier: String) -> NSObject?
}

@ObjCClass("NSAdaptiveImageGlyph")
open class NSAdaptiveImageGlyph: NSObject {
    @ObjCClassMethod("contentType") static func contentType() -> NSObject? { heicType() }
    @ObjCClassMethod("supportsSecureCoding") static func supportsSecureCoding() -> Bool { true }

    @ObjCMethod("initWithImageContent:")
    func initialize(imageContent: NSObject?) -> Self? { nil }

    @ObjCMethod("initWithCoder:")
    func initialize(coder: NSObject?) -> Self? { nil }
}

@ObjCClass("CTAdaptiveImageGlyph")
open class CTAdaptiveImageGlyph: NSObject {
    @ObjCClassMethod("contentType") static func contentType() -> NSObject? { heicType() }
    @ObjCClassMethod("supportsSecureCoding") static func supportsSecureCoding() -> Bool { true }

    @ObjCMethod("initWithImageContent:")
    func initialize(imageContent: NSObject?) -> Self? { nil }

    @ObjCMethod("initWithCoder:")
    func initialize(coder: NSObject?) -> Self? { nil }
}

/// How text is drawn in a platter: its shape, style, platter size and scale
/// (all 0 by default, as Darwin's), color, line weight and minimum width.
@ObjCClass("NSTextEncapsulation")
open class NSTextEncapsulation: NSObject {
    var shape: UInt = 0
    var style: UInt = 0
    var platterSize: UInt = 0
    var scale: UInt = 0
    var color: NSObject?
    var lineWeight = 0.0
    var minimumWidth = 0.0

    @ObjCMethod("init") public required override init() { super.init() }

    @ObjCMethod("initWithShape:")
    public required init(shape: UInt) {
        super.init()
        self.shape = shape
    }

    @ObjCClassMethod("supportsSecureCoding") static func supportsSecureCoding() -> Bool { true }

    @ObjCMethod("shape") func getShape() -> UInt { shape }
    @ObjCMethod("setShape:") func setShape(_ value: UInt) { shape = value }
    @ObjCMethod("style") func getStyle() -> UInt { style }
    @ObjCMethod("setStyle:") func setStyle(_ value: UInt) { style = value }
    @ObjCMethod("platterSize") func getPlatterSize() -> UInt { platterSize }
    @ObjCMethod("setPlatterSize:") func setPlatterSize(_ value: UInt) { platterSize = value }
    @ObjCMethod("scale") func getScale() -> UInt { scale }
    @ObjCMethod("setScale:") func setScale(_ value: UInt) { scale = value }
    @ObjCMethod("color") func getColor() -> NSObject? { color }
    @ObjCMethod("setColor:") func setColor(_ value: NSObject?) { color = value }
    /// The platform's color (UIColor here), which is the color.
    @ObjCMethod("setPlatformColor:") func setPlatformColor(_ value: NSObject?) { color = value }
    @ObjCMethod("lineWeight") func getLineWeight() -> Double { lineWeight }
    @ObjCMethod("setLineWeight:") func setLineWeight(_ value: Double) { lineWeight = value }
    @ObjCMethod("minimumWidth") func getMinimumWidth() -> Double { minimumWidth }
    @ObjCMethod("setMinimumWidth:") func setMinimumWidth(_ value: Double) { minimumWidth = value }

    @ObjCMethod("copyWithZone:")
    func copy(zone: UnsafeMutableRawPointer?) -> NSTextEncapsulation {
        let copy = NSTextEncapsulation()
        (copy.shape, copy.style, copy.platterSize, copy.scale) = (shape, style, platterSize, scale)
        (copy.color, copy.lineWeight, copy.minimumWidth) = (color, lineWeight, minimumWidth)
        return copy
    }

    @ObjCMethod("encodeWithCoder:")
    func encode(with coder: NSObject) {
        coder.sendEncodeInteger(Int(bitPattern: shape), forKey: "NSShape")
        coder.sendEncodeInteger(Int(bitPattern: style), forKey: "NSStyle")
        coder.sendEncodeInteger(Int(bitPattern: platterSize), forKey: "NSPlatterSize")
        coder.sendEncodeInteger(Int(bitPattern: scale), forKey: "NSScale")
        coder.sendEncodeObject(color, forKey: "NSColor")
        coder.sendEncodeDouble(lineWeight, forKey: "NSLineWeight")
        coder.sendEncodeDouble(minimumWidth, forKey: "NSMinimumWidth")
    }

    @ObjCMethod("initWithCoder:")
    public required init(coder: NSObject) {
        super.init()
        let decoded = Coder(coder: coder)
        shape = UInt(bitPattern: decoded.integer("NSShape"))
        style = UInt(bitPattern: decoded.integer("NSStyle"))
        platterSize = UInt(bitPattern: decoded.integer("NSPlatterSize"))
        scale = UInt(bitPattern: decoded.integer("NSScale"))
        color = decoded.object("NSColor")
        lineWeight = decoded.double("NSLineWeight")
        minimumWidth = decoded.double("NSMinimumWidth")
    }
}

extension NSObject {
    @ObjCMethod("encodeInteger:forKey:") func sendEncodeInteger(_ value: Int, forKey key: String)
    @ObjCMethod("encodeDouble:forKey:") func sendEncodeDouble(_ value: Double, forKey key: String)
    @ObjCMethod("encodeObject:forKey:") func sendEncodeObject(_ value: NSObject?, forKey key: String)
}

/// The classes text asks for its graphics context and colors: whichever the
/// application framework sets (UIKit on Darwin), none until then here. The
/// current context set for a block is kept for the block's duration.
@ObjCClass("NSTextGraphicsContextProvider")
open class NSTextGraphicsContextProvider: NSObject {
    nonisolated(unsafe) static var providerClass: UnsafeMutableRawPointer?
    nonisolated(unsafe) static var contextClass: UnsafeMutableRawPointer?
    nonisolated(unsafe) static var current: NSObject?

    @ObjCClassMethod("textGraphicsContextProviderClass")
    static func textGraphicsContextProviderClass() -> UnsafeMutableRawPointer? { providerClass }
    @ObjCClassMethod("setTextGraphicsContextProviderClass:")
    static func setTextGraphicsContextProviderClass(_ cls: UnsafeMutableRawPointer?) { providerClass = cls }
    @ObjCClassMethod("textGraphicsContextClass")
    static func textGraphicsContextClass() -> UnsafeMutableRawPointer? { contextClass }
    @ObjCClassMethod("setTextGraphicsContextClass:")
    static func setTextGraphicsContextClass(_ cls: UnsafeMutableRawPointer?) { contextClass = cls }

    /// Whether the provider class answers the colors text should use.
    @ObjCClassMethod("textGraphicsContextProviderClassRespondsToColorQuery")
    static func respondsToColorQuery() -> Bool {
        guard let providerClass else { return false }
        return NSObject(providerClass).responds(to: "colorClassForApplicationFrameworkContext:")
    }

    @ObjCClassMethod("setCurrentTextGraphicsContext:duringBlock:")
    static func setCurrent(_ context: NSObject?, during block: ObjCBlock?) {
        let previous = current
        current = context
        defer { current = previous }
        guard let block else { return }
        typealias Invoke = @convention(c) (UnsafeMutableRawPointer) -> Void
        block.function(as: Invoke.self)(block.object)
    }
}

import CPerryAppKit
import CPerryGeometry
import Glibc
import PerryObjCInterop

// NSVisualEffectView (a translucent material behind other views, drawn as
// its plain color), NSTitlebarAccessoryViewController, NSAnimationContext
// (changes made at once, then the completion handler) and NSGradient.

/// NSVisualEffectMaterial's colors, light: titlebar 3, selection 4, menu 5,
/// popover 6, sidebar 7, header 10, sheet 11, window background 12, HUD
/// 13, full-screen UI 15, tooltip 17, content background 18, under window
/// background 21, under page background 22.
@ObjCClass("NSVisualEffectView")
open class NSVisualEffectView: NSView {
    var material = 0
    var blendingMode = 0
    var state = 0
    var emphasized = false
    var maskImage: NSImage?

    public required init() { super.init() }

    @ObjCMethod("initWithFrame:")
    public required init(frame: CGRect) { super.init(frame: frame) }

    @ObjCMethod("initWithCoder:")
    public required init(coder: NSObject?) {
        super.init(coder: coder)
        guard let coder else { return }
        let decoded = Coder(coder: coder)
        material = decoded.integer("NSVisualEffectViewMaterial")
        blendingMode = decoded.integer("NSVisualEffectViewBlendingMode")
        state = decoded.integer("NSVisualEffectViewState")
    }

    /// The material's gray, in the light or dark appearance.
    var fillWhite: CGFloat {
        let dark = Appearances.currentIsDark
        switch material {
        case 4: return dark ? 0.27 : 0.84
        case 3, 10, 7: return dark ? 0.2 : 0.93
        case 5, 6, 17: return dark ? 0.16 : 0.97
        case 13: return 0.2
        case 18, 22: return dark ? 0.12 : 1
        default: return dark ? 0.2 : 0.95
        }
    }

    @ObjCMethod("drawRect:")
    override func draw(_ dirty: CGRect) {
        NSColor(white: fillWhite, alpha: 1).setFill()
        NSRectFill(bounds)
    }

    @ObjCMethod("material") func materialValue() -> Int { material }
    @ObjCMethod("setMaterial:") func setMaterial(_ value: Int) { material = value; setNeedsDisplay(true) }
    @ObjCMethod("blendingMode") func blendingModeValue() -> Int { blendingMode }
    @ObjCMethod("setBlendingMode:") func setBlendingMode(_ value: Int) { blendingMode = value }
    @ObjCMethod("state") func stateValue() -> Int { state }
    @ObjCMethod("setState:") func setState(_ value: Int) { state = value }
    @ObjCMethod("isEmphasized") func isEmphasized() -> Bool { emphasized }
    @ObjCMethod("setEmphasized:") func setEmphasized(_ value: Bool) { emphasized = value }
    @ObjCMethod("maskImage") func maskImageValue() -> NSImage? { maskImage }
    @ObjCMethod("setMaskImage:") func setMaskImage(_ value: NSImage?) { maskImage = value }
    @ObjCMethod("interiorBackgroundStyle") func interiorBackgroundStyle() -> Int { material == 13 ? 2 : 1 }
}

private final class GlassContent {
    private(set) var content: NSView?
    private var contentConstraints: [NSLayoutConstraint] = []

    func set(_ view: NSView?, in owner: NSView) {
        guard view !== content, view !== owner else { return }
        for constraint in contentConstraints { constraint.setActive(false) }
        contentConstraints.removeAll()
        content?.removeFromSuperview()
        content = view
        guard let view else { return }
        view.setFrame(owner.bounds)
        view.setTranslatesAutoresizingMaskIntoConstraints(false)
        owner.addSubview(view)
        // Pin all four edges so the content's constraints can size the glass.
        contentConstraints = [1, 2, 3, 4].map { edge in
            NSLayoutConstraint(item: view, attribute: edge, relation: 0, to: owner,
                               attribute: edge, multiplier: 1, constant: 0)
        }
        for constraint in contentConstraints { constraint.setActive(true) }
    }
}

/// Groups glass views without drawing another sheet of glass. The software
/// renderer keeps the spacing but draws each glass view independently.
@ObjCClass("NSGlassEffectContainerView")
open class NSGlassEffectContainerView: NSView {
    private let hosted = GlassContent()

    @ObjCMethod("contentView")
    func glassContentView() -> NSView? { hosted.content }

    @ObjCMethod("setContentView:")
    func setGlassContentView(_ view: NSView?) { hosted.set(view, in: self) }

    private var spacing: CGFloat = 0

    @ObjCMethod("spacing") func glassSpacing() -> CGFloat { spacing }
    @ObjCMethod("setSpacing:")
    func setGlassSpacing(_ value: CGFloat) {
        spacing = value
        setNeedsDisplay(true)
    }
}

/// The glass's content sits over a translucent fill in the software renderer.
@ObjCClass("NSGlassEffectView")
open class NSGlassEffectView: NSView {
    private var tint: NSColor?
    private var style = 0
    private let hosted = GlassContent()

    @ObjCMethod("contentView")
    func glassContentView() -> NSView? { hosted.content }

    @ObjCMethod("setContentView:")
    func setGlassContentView(_ view: NSView?) { hosted.set(view, in: self) }

    @ObjCMethod("style") func glassStyle() -> Int { style }
    @ObjCMethod("setStyle:")
    func setGlassStyle(_ value: Int) {
        style = value
        setNeedsDisplay(true)
    }

    @ObjCMethod("tintColor") func glassTintColor() -> NSColor? { tint }
    @ObjCMethod("setTintColor:")
    func setGlassTintColor(_ color: NSColor?) {
        tint = color
        setNeedsDisplay(true)
    }

    @ObjCMethod("drawRect:")
    override func draw(_ dirty: CGRect) {
        guard let context = NSGraphicsContext.currentCG else { return }
        let dark = Appearances.currentIsDark
        let alpha: CGFloat = style == 1 ? 0.32 : 0.73
        let fill = tint ?? NSColor(white: dark ? 0.19 : 0.94, alpha: alpha)
        CG.fill(CG.roundedRect(bounds, radius: viewCornerRadius()), fill, in: context)
    }
}

@ObjCClass("NSGlassView")
open class NSGlassView: NSGlassEffectView {}

/// A view controller whose view goes in a window's titlebar, at its bottom
/// (NSLayoutAttributeBottom, 4) or beside its buttons (left 1, right 2).
@ObjCClass("NSTitlebarAccessoryViewController")
open class NSTitlebarAccessoryViewController: NSViewController {
    var layoutAttribute = 4
    var fullScreenMinHeight: CGFloat = 0
    var hidden = false
    var automaticallyAdjustsSize = true

    public required init() { super.init() }

    @ObjCMethod("initWithNibName:bundle:")
    public required init(nibName: String?, bundle: NSObject?) { super.init(nibName: nibName, bundle: bundle) }

    @ObjCMethod("initWithCoder:")
    public required init(coder: NSObject?) { super.init(coder: coder) }

    @ObjCMethod("layoutAttribute") func layoutAttributeValue() -> Int { layoutAttribute }
    @ObjCMethod("setLayoutAttribute:") func setLayoutAttribute(_ value: Int) { layoutAttribute = value }
    @ObjCMethod("fullScreenMinHeight") func fullScreenMinHeightValue() -> CGFloat { fullScreenMinHeight }
    @ObjCMethod("setFullScreenMinHeight:") func setFullScreenMinHeight(_ value: CGFloat) { fullScreenMinHeight = value }
    @ObjCMethod("isHidden") func isHidden() -> Bool { hidden }
    @ObjCMethod("setHidden:") func setHidden(_ value: Bool) { hidden = value }
    @ObjCMethod("automaticallyAdjustsSize") func automaticallyAdjustsSizeValue() -> Bool { automaticallyAdjustsSize }
    @ObjCMethod("setAutomaticallyAdjustsSize:") func setAutomaticallyAdjustsSize(_ value: Bool) { automaticallyAdjustsSize = value }
}

/// Animation groups: there is no animation, so changes take effect at once
/// and the completion handler runs once the group ends.
@ObjCClass("NSAnimationContext")
open class NSAnimationContext: NSObject {
    nonisolated(unsafe) static var stack: [NSAnimationContext] = []
    nonisolated(unsafe) static var idle: NSAnimationContext?
    var duration: Double = 0.25
    var timingFunction: NSObject?
    var allowsImplicitAnimation = false
    var completionHandler: ObjCBlock?

    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCClassMethod("currentContext")
    static func currentContext() -> NSAnimationContext {
        if let context = stack.last { return context }
        if let idle { return idle }
        let context = NSAnimationContext()
        idle = context
        return context
    }

    @ObjCClassMethod("beginGrouping")
    static func beginGrouping() { stack.append(NSAnimationContext()) }

    @ObjCClassMethod("endGrouping")
    static func endGrouping() {
        guard let context = stack.popLast() else { return }
        if let handler = context.completionHandler { Blocks.call(handler) }
    }

    @ObjCClassMethod("runAnimationGroup:completionHandler:")
    static func runAnimationGroup(_ changes: ObjCBlock?, completionHandler: ObjCBlock?) {
        beginGrouping()
        if let changes { Blocks.call(changes, stack.last?.objcObject) }
        endGrouping()
        if let completionHandler { Blocks.call(completionHandler) }
    }

    @ObjCClassMethod("runAnimationGroup:")
    static func runAnimationGroup(_ changes: ObjCBlock?) { runAnimationGroup(changes, completionHandler: nil) }

    @ObjCMethod("duration") func durationValue() -> Double { duration }
    @ObjCMethod("setDuration:") func setDuration(_ value: Double) { duration = value }
    @ObjCMethod("timingFunction") func timingFunctionValue() -> NSObject? { timingFunction }
    @ObjCMethod("setTimingFunction:") func setTimingFunction(_ value: NSObject?) { timingFunction = value }
    @ObjCMethod("allowsImplicitAnimation") func allowsImplicitAnimationValue() -> Bool { allowsImplicitAnimation }
    @ObjCMethod("setAllowsImplicitAnimation:") func setAllowsImplicitAnimation(_ value: Bool) { allowsImplicitAnimation = value }
    @ObjCMethod("completionHandler") func completionHandlerValue() -> ObjCBlock? { completionHandler }
    @ObjCMethod("setCompletionHandler:") func setCompletionHandler(_ value: ObjCBlock?) { completionHandler = value }
}

/// Colors at locations from 0 to 1, drawn as bands of the colors between.
@ObjCClass("NSGradient")
open class NSGradient: NSObject {
    var stops: [(color: NSColor, location: CGFloat)] = []

    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCMethod("initWithStartingColor:endingColor:")
    public required init(startingColor: NSColor?, endingColor: NSColor?) {
        super.init()
        if let startingColor, let endingColor { stops = [(startingColor, 0), (endingColor, 1)] }
    }

    @ObjCMethod("initWithColors:")
    public required init(colors: NSObject?) {
        super.init()
        let list = colors?.as(NSArray.self)?.elements.compactMap { $0.as(NSColor.self) } ?? []
        setStops(list, locations: nil)
    }

    private func setStops(_ colors: [NSColor], locations: UnsafePointer<CGFloat>?) {
        let intervals = CGFloat(max(1, colors.count - 1))
        stops = colors.enumerated().map { index, color in
            (color: color, location: locations?[index] ?? CGFloat(index) / intervals)
        }.sorted { $0.location < $1.location }
    }

    @ObjCMethod("initWithColors:atLocations:colorSpace:")
    public required init(colors: NSObject?, atLocations locations: UnsafePointer<CGFloat>?, colorSpace: NSObject?) {
        super.init()
        let list = colors?.as(NSArray.self)?.elements.compactMap { $0.as(NSColor.self) } ?? []
        setStops(list, locations: locations)
    }

    @ObjCMethod("getColor:location:atIndex:")
    func getColor(_ color: UnsafeMutablePointer<UnsafeMutableRawPointer?>?, location: UnsafeMutablePointer<CGFloat>?, at index: Int) {
        guard stops.indices.contains(index) else {
            color?.pointee = nil
            location?.pointee = 0
            return
        }
        color?.pointee = stops[index].color.objcObject
        location?.pointee = stops[index].location
    }

    @ObjCMethod("numberOfColorStops") func numberOfColorStops() -> Int { stops.count }

    func color(at location: CGFloat) -> NSColor {
        guard let first = stops.first, let last = stops.last else { return NSColor.clearColor() }
        if location <= first.location { return first.color }
        if location >= last.location { return last.color }
        for (a, b) in zip(stops, stops.dropFirst()) where location <= b.location {
            let t = b.location > a.location ? (location - a.location) / (b.location - a.location) : 0
            return NSColor(red: a.color.red + (b.color.red - a.color.red) * t, green: a.color.green + (b.color.green - a.color.green) * t,
                           blue: a.color.blue + (b.color.blue - a.color.blue) * t, alpha: a.color.alpha + (b.color.alpha - a.color.alpha) * t)
        }
        return last.color
    }

    @ObjCMethod("interpolatedColorAtLocation:") func interpolatedColor(atLocation location: CGFloat) -> NSColor { color(at: location) }

    /// Bands a point apart across the rectangle, at the angle in degrees
    /// (0 is left to right, 90 bottom to top) along whichever axis is nearer.
    @ObjCMethod("drawInRect:angle:")
    func draw(in rect: CGRect, angle: CGFloat) {
        guard let context = NSGraphicsContext.currentCG, !stops.isEmpty else { return }
        let normalized = (angle.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
        let vertical = (45..<135).contains(normalized) || (225..<315).contains(normalized)
        let reversed = (135..<315).contains(normalized)
        let length = vertical ? rect.height : rect.width
        let bands = max(1, Int(length.rounded(.up)))
        CG.saveGState(context)
        defer { CG.restoreGState(context) }
        for band in 0..<bands {
            var t = (CGFloat(band) + 0.5) / CGFloat(bands)
            if reversed { t = 1 - t }
            let step = length / CGFloat(bands)
            let strip = vertical ? CGRect(x: rect.minX, y: rect.minY + CGFloat(band) * step, width: rect.width, height: step + 0.5)
                                 : CGRect(x: rect.minX + CGFloat(band) * step, y: rect.minY, width: step + 0.5, height: rect.height)
            color(at: t).setFill()
            CG.fillRect(context, strip)
        }
    }

    @ObjCMethod("drawInBezierPath:angle:")
    func draw(in path: NSBezierPath?, angle: CGFloat) {
        guard let path, let context = NSGraphicsContext.currentCG else { return }
        CG.saveGState(context)
        path.addClip()
        draw(in: path.bounds(), angle: angle)
        CG.restoreGState(context)
    }

    @ObjCMethod("drawFromPoint:toPoint:options:")
    func draw(from start: CGPoint, to end: CGPoint, options: UInt) {
        let angle = atan2(end.y - start.y, end.x - start.x) * 180 / .pi
        let rect = CGRect(x: min(start.x, end.x), y: min(start.y, end.y), width: max(1, abs(end.x - start.x)), height: max(1, abs(end.y - start.y)))
        draw(in: rect, angle: angle)
    }

    @ObjCMethod("drawInRect:relativeCenterPosition:")
    func draw(in rect: CGRect, relativeCenterPosition: CGPoint) { draw(in: rect, angle: 90) }
}

extension NSGradient {
    /// -initWithColorsAndLocations: takes a color, then a location and a
    /// color for as many stops as there are, then nil: a method of no fixed
    /// arity, added by hand. Its entry point is in CPerryAppKit's
    /// variadic.S.
    static func registerColorsAndLocations() {
        let entry = unsafeBitCast(perry_imp_gradient_init_with_colors_and_locations as @convention(c) () -> Void, to: UnsafeRawPointer.self)
        #if arch(powerpc)
        // The entry point takes Darwin's arguments itself, which the loader
        // is told, so that it moves none for it.
        typealias Mark = @convention(c) (UnsafeRawPointer?) -> Void
        dlsym(nil, "perry_ppc_darwin_code").map { unsafeBitCast($0, to: Mark.self) }?(entry)
        #endif
        NSGradient.objCClass.addMethod("initWithColorsAndLocations:", types: "@@:@", implementation: entry, isClassMethod: false)
    }
}

/// The locations and colors after the first color, as Darwin lays out
/// variadic arguments: the memory a Darwin va_list points to. On x86_64 that
/// is a structure over the saved registers, where pointers and doubles come
/// from separate registers until those run out; elsewhere the arguments are
/// one after another, a word for a pointer and eight bytes for a double.
private struct GradientArguments {
    #if arch(x86_64)
    private var gpOffset: UInt32, fpOffset: UInt32
    private var overflow: UnsafeRawPointer
    private let registers: UnsafeRawPointer

    init(_ list: UnsafeRawPointer) {
        gpOffset = list.load(as: UInt32.self)
        fpOffset = list.load(fromByteOffset: 4, as: UInt32.self)
        overflow = list.load(fromByteOffset: 8, as: UnsafeRawPointer.self)
        registers = list.load(fromByteOffset: 16, as: UnsafeRawPointer.self)
    }

    private mutating func nextOverflow() -> UInt64 {
        defer { overflow += 8 }
        return overflow.loadUnaligned(as: UInt64.self)
    }

    mutating func nextPointer() -> UnsafeMutableRawPointer? {
        guard gpOffset < 48 else { return UnsafeMutableRawPointer(bitPattern: UInt(nextOverflow())) }
        defer { gpOffset += 8 }
        return (registers + Int(gpOffset)).loadUnaligned(as: UnsafeMutableRawPointer?.self)
    }

    mutating func nextDouble() -> Double {
        guard fpOffset < 176 else { return Double(bitPattern: nextOverflow()) }
        defer { fpOffset += 16 }
        return (registers + Int(fpOffset)).loadUnaligned(as: Double.self)
    }
    #else
    private var cursor: UnsafeRawPointer

    init(_ list: UnsafeRawPointer) { cursor = list }

    mutating func nextPointer() -> UnsafeMutableRawPointer? {
        defer { cursor += MemoryLayout<UInt>.size }
        return cursor.loadUnaligned(as: UnsafeMutableRawPointer?.self)
    }

    mutating func nextDouble() -> Double {
        defer { cursor += 8 }
        return cursor.loadUnaligned(as: Double.self)
    }
    #endif
}

/// - (instancetype)initWithColorsAndLocations:(NSColor *)firstColor, ...
@c
public func perry_appkit_gradient_init_with_colors_and_locations(_ object: UnsafeMutableRawPointer?, _ selector: UnsafeRawPointer?,
                                                                 _ first: UnsafeMutableRawPointer?,
                                                                 _ arguments: UnsafeRawPointer?) -> UnsafeMutableRawPointer? {
    guard let object, let made = Send.object(object, "init"), let gradient = NSObject(made).as(NSGradient.self) else { return nil }
    guard let arguments else { return made }
    var rest = GradientArguments(arguments)
    var color = first
    // A list that never ends in nil stops at a gradient's worth of stops.
    while let next = color, gradient.stops.count < 256 {
        let location = CGFloat(rest.nextDouble())
        if let color = NSObject(next).as(NSColor.self) { gradient.stops.append((color, location)) }
        color = rest.nextPointer()
    }
    gradient.stops.sort { $0.location < $1.location }
    return made
}

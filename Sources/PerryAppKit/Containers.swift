import CPerryGeometry
import PerryObjCInterop

// Views that hold others: NSBox (a titled, bordered or filled box, or a
// separator line), NSSplitView (panes side by side or one above another,
// between dividers that can be dragged) and NSStackView (views in a row or
// column, spaced evenly).

/// NSBoxType: primary 0, separator 2, custom 4. NSTitlePosition: none 0,
/// above top 1, at top 2.
@ObjCClass("NSBox")
open class NSBox: NSView {
    var boxType: UInt = 0
    var borderType: UInt = 3
    var titlePosition: UInt = 2
    // ProKit replaces the title cell and tiles both rectangles directly.
    override public class var objCInstanceVariables: [ObjCInstanceVariable] {
        let rect = "{CGRect={CGPoint=dd}{CGSize=dd}}"
        return [ObjCInstanceVariable("_titleCell", types: "@"),
                ObjCInstanceVariable("_contentView", types: "@"),
                ObjCInstanceVariable("_offsets", size: 16, alignment: 3, types: "{CGSize=dd}"),
                ObjCInstanceVariable("_borderRect", size: 32, alignment: 3, types: rect),
                ObjCInstanceVariable("_titleRect", size: 32, alignment: 3, types: rect),
                ObjCInstanceVariable("_bFlags", size: 4, alignment: 2, types: "I")]
    }

    private static let titleOffset = ObjCRuntime.ivarOffset(NSBox.objCClass, "_titleCell")!
    private static let contentOffset = ObjCRuntime.ivarOffset(NSBox.objCClass, "_contentView")!
    private static let marginsOffset = ObjCRuntime.ivarOffset(NSBox.objCClass, "_offsets")!
    private static let flagsOffset = ObjCRuntime.ivarOffset(NSBox.objCClass, "_bFlags")!

    var titleCell: NSCell? {
        get {
            objcObject.load(fromByteOffset: Self.titleOffset, as: UnsafeMutableRawPointer?.self)
                .map { NSCell.objCInstance($0, ownership: .retain) }
        }
        set {
            let old = objcObject.load(fromByteOffset: Self.titleOffset, as: UnsafeMutableRawPointer?.self)
            objcObject.storeBytes(of: ObjCRuntime.retain(newValue?.objcObject), toByteOffset: Self.titleOffset, as: UnsafeMutableRawPointer?.self)
            ObjCRuntime.release(old)
        }
    }

    deinit { ObjCRuntime.release(objcObject.load(fromByteOffset: Self.titleOffset, as: UnsafeMutableRawPointer?.self)) }

    private func syncBoxLayout() {
        objcObject.storeBytes(of: contentView?.objcObject, toByteOffset: Self.contentOffset, as: UnsafeMutableRawPointer?.self)
        objcObject.storeBytes(of: contentViewMargins, toByteOffset: Self.marginsOffset, as: CGSize.self)
        let bits = (borderType & 3) | ((titlePosition & 7) << 2) | ((boxType & 7) << 11)
        let flags = UInt32(bits) | (transparent ? 1 << 9 : 0)
        objcObject.storeBytes(of: flags, toByteOffset: Self.flagsOffset, as: UInt32.self)
    }

    var contentViewMargins = CGSize(width: 5, height: 5)
    var fillColor: NSColor = NSColor.clearColor()
    var borderColor: NSColor = NSColor(white: 0, alpha: 0.15)
    var borderWidth: CGFloat = 1
    var cornerRadius: CGFloat = 5
    var transparent = false
    var contentView: NSView?

    public required init() { super.init(); syncBoxLayout() }

    @ObjCMethod("initWithFrame:")
    public required init(frame: CGRect) {
        super.init(frame: frame)
        let content = NSView(frame: CGRect(origin: .zero, size: frame.size))
        contentView = content
        addSubview(content)
        syncBoxLayout()
    }

    @ObjCMethod("initWithCoder:")
    public required init(coder: NSObject?) {
        super.init(coder: coder)
        guard let coder else { return }
        let decoded = Coder(coder: coder)
        boxType = UInt(decoded.integer("NSBoxType"))
        if decoded.has("NSBorderType") { borderType = UInt(decoded.integer("NSBorderType")) }
        if decoded.has("NSTitlePosition") { titlePosition = UInt(decoded.integer("NSTitlePosition")) }
        titleCell = decoded.object("NSTitleCell")?.as(NSCell.self)
        if decoded.has("NSOffsets") { contentViewMargins = decoded.size("NSOffsets") }
        fillColor = decoded.object("NSFillColor2")?.as(NSColor.self) ?? fillColor
        if let color = decoded.object("NSBorderColor2")?.as(NSColor.self) { borderColor = color }
        if decoded.has("NSBorderWidth2") { borderWidth = decoded.double("NSBorderWidth2") }
        if decoded.has("NSCornerRadius2") { cornerRadius = decoded.double("NSCornerRadius2") }
        transparent = decoded.bool("NSTransparent")
        contentView = decoded.object("NSContentView")?.as(NSView.self)
        syncBoxLayout()
        if let contentView, contentView.superview !== self { addSubview(contentView) }
    }

    /// A view's keys and the ones initWithCoder: reads.
    @ObjCMethod("encodeWithCoder:")
    override func encode(with coder: NSObject?) {
        super.encode(with: coder)
        guard let coder else { return }
        let encoder = Encoder(coder: coder)
        encoder.integer(Int(boxType), "NSBoxType")
        encoder.integer(Int(borderType), "NSBorderType")
        encoder.integer(Int(titlePosition), "NSTitlePosition")
        encoder.object(titleCell, "NSTitleCell")
        encoder.size(contentViewMargins, "NSOffsets")
        if boxType == 4 {
            encoder.object(fillColor, "NSFillColor2")
            encoder.object(borderColor, "NSBorderColor2")
            encoder.double(Double(borderWidth), "NSBorderWidth2")
            encoder.double(Double(cornerRadius), "NSCornerRadius2")
        }
        encoder.bool(transparent, "NSTransparent")
        encoder.object(contentView, "NSContentView")
    }

    var title: String { titleCell?.cellString ?? "" }
    var showsTitle: Bool { titlePosition != 0 && !title.isEmpty && boxType == 0 }

    @ObjCMethod("title") func boxTitle() -> String { title }
    @ObjCMethod("setTitle:")
    func setTitle(_ value: String?) {
        if titleCell == nil { titleCell = NSTextFieldCell(textCell: value) } else { titleCell?.setStringValue(value) }
        setNeedsDisplay(true)
    }
    @ObjCMethod("titleFont") func titleFont() -> NSFont? { titleCell?.font }
    @ObjCMethod("setTitleFont:") func setTitleFont(_ font: NSFont?) { titleCell?.font = font; setNeedsDisplay(true) }
    @ObjCMethod("titlePosition") func boxTitlePosition() -> UInt { titlePosition }
    @ObjCMethod("setTitlePosition:")
    func setTitlePosition(_ value: UInt) {
        guard titlePosition != value else { return }
        titlePosition = value
        layoutContentForDecoration()
    }
    @ObjCMethod("boxType") func boxBoxType() -> UInt { boxType }
    @ObjCMethod("setBoxType:") func setBoxType(_ value: UInt) { boxType = value; setNeedsDisplay(true) }
    @ObjCMethod("borderType") func boxBorderType() -> UInt { borderType }
    @ObjCMethod("setBorderType:")
    func setBorderType(_ value: UInt) {
        guard borderType != value else { return }
        borderType = value
        layoutContentForDecoration()
    }
    @ObjCMethod("fillColor") func boxFillColor() -> NSColor { fillColor }
    @ObjCMethod("setFillColor:") func setFillColor(_ color: NSColor?) { fillColor = color ?? NSColor.clearColor(); setNeedsDisplay(true) }
    @ObjCMethod("borderColor") func boxBorderColor() -> NSColor { borderColor }
    @ObjCMethod("setBorderColor:") func setBorderColor(_ color: NSColor?) { borderColor = color ?? borderColor; setNeedsDisplay(true) }
    @ObjCMethod("borderWidth") func boxBorderWidth() -> CGFloat { borderWidth }
    @ObjCMethod("setBorderWidth:") func setBorderWidth(_ value: CGFloat) { borderWidth = value; setNeedsDisplay(true) }
    @ObjCMethod("cornerRadius") func boxCornerRadius() -> CGFloat { cornerRadius }
    @ObjCMethod("setCornerRadius:") func setCornerRadius(_ value: CGFloat) { cornerRadius = value; setNeedsDisplay(true) }
    @ObjCMethod("isTransparent") func isTransparent() -> Bool { transparent }
    @ObjCMethod("setTransparent:") func setTransparent(_ value: Bool) { transparent = value; setNeedsDisplay(true) }
    @ObjCMethod("contentViewMargins") func boxContentViewMargins() -> CGSize { contentViewMargins }
    @ObjCMethod("setContentViewMargins:") func setContentViewMargins(_ value: CGSize) { contentViewMargins = value }
    @ObjCMethod("contentView") func boxContentView() -> NSView? { contentView }
    /// The new content view fills the box where the old one did (its
    /// content area), as AppKit sizes it.
    @ObjCMethod("setContentView:")
    func setContentView(_ view: NSView?) {
        let area = contentView?.frame ?? CGRect(origin: .zero, size: frame.size)
        contentView?.removeFromSuperview()
        contentView = view
        syncBoxLayout()
        guard let view else { return }
        addSubview(view)
        Send.void(view.objcObject, "setFrame:", rect: area)
    }
    @ObjCMethod("sizeToFit") func sizeToFit() {}
    @ObjCMethod("setFrameFromContentFrame:") func setFrame(fromContentFrame frame: CGRect) { Send.void(objcObject, "setFrame:", rect: frame) }

    /// Changing a box's border or title position also changes its content
    /// area. A box moved into a tab can give its title space back to its
    /// controls while keeping the same frame.
    private func layoutContentForDecoration() {
        setNeedsDisplay(true)
        guard let contentView else { return }
        let border: CGFloat = borderType == 0 ? 0 : borderType == 1 ? 1 : 2
        let horizontal = contentViewMargins.width + border
        var bottom = contentViewMargins.height + border
        var top = bottom
        if showsTitle {
            let height = Text.lineHeight(titleCell?.font ?? NSFont.system(size: 11))
            if titlePosition <= 3 { top += height } else { bottom += height }
        }
        let size = CGSize(width: bounds.width - 2 * horizontal, height: bounds.height - bottom - top)
        unclampedContentSize = size
        let rect = CGRect(x: bounds.minX + horizontal, y: bounds.minY + (isFlipped() ? top : bottom),
                          width: max(0, size.width), height: max(0, size.height))
        Send.void(contentView.objcObject, "setFrame:", rect: rect)
    }

    /// The content view keeps filling the box's content area, whatever its
    /// own autoresizing mask: it grows and shrinks by what the box does, in
    /// each direction its mask doesn't already have the box resize it in.
    /// (Only by the change, so a size set again moves nothing.) Calculator's
    /// display box shrinks to one line around a content view with no mask.
    /// A flexible margin doesn't move it: NetNewsWire 3's condition box
    /// grows around a content view whose bottom margin is flexible.
    @ObjCMethod("setFrameSize:")
    override func setFrameSize(_ size: CGSize) {
        let old = frame.size
        let before = contentView.flatMap { $0.superview === self ? $0.frame : nil }
        super.setFrameSize(size)
        guard let contentView, let before else { return }
        let mask = autoresizesSubviews ? contentView.autoresizingMask : 0
        let change = CGSize(width: mask & 2 != 0 ? 0 : size.width - old.width,
                            height: mask & 16 != 0 ? 0 : size.height - old.height)
        guard change.width != 0 || change.height != 0 else { return }
        // What the content's size would be were a size not kept from going
        // below zero: a box squeezed narrower than its margins and widened
        // again has its content fill it as before. (Xcode lays its editor
        // pane out at no width, and less, before its window has a size.)
        var wanted = before.size
        if let unclamped = unclampedContentSize, max(0, unclamped.width) == before.width, max(0, unclamped.height) == before.height {
            wanted = unclamped
        }
        var content = contentView.frame
        if change.width != 0 {
            content.origin.x = before.origin.x
            wanted.width += change.width
            content.size.width = max(0, wanted.width)
        }
        if change.height != 0 {
            content.origin.y = before.origin.y
            wanted.height += change.height
            content.size.height = max(0, wanted.height)
        }
        unclampedContentSize = wanted
        Send.void(contentView.objcObject, "setFrame:", rect: content)
    }

    /// The content view's size before it was kept from going below zero.
    private var unclampedContentSize: CGSize?

    @ObjCMethod("drawRect:")
    override func draw(_ rect: CGRect) {
        guard !transparent, let context = NSGraphicsContext.currentCG else { return }
        // Draw the decorations from the top while exposing ordinary Cocoa
        // coordinates to views that callers add to the box.
        CG.saveGState(context)
        defer { CG.restoreGState(context) }
        if !isFlipped() {
            CG.translateCTM(context, 0, bounds.minY + bounds.maxY)
            CG.scaleCTM(context, 1, -1)
        }
        if boxType == 2 {
            // A separator: a line across its longer side.
            CG.setFill(context, NSColor.separatorColor())
            if bounds.width >= bounds.height {
                CG.fillRect(context, CGRect(x: 0, y: (bounds.height / 2).rounded(.down), width: bounds.width, height: 1))
            } else {
                CG.fillRect(context, CGRect(x: (bounds.width / 2).rounded(.down), y: 0, width: 1, height: bounds.height))
            }
            return
        }
        let font = titleCell?.font ?? NSFont.system(size: 11)
        let titleHeight = showsTitle ? Text.lineHeight(font) : 0
        let frame = CGRect(x: 0.5, y: titleHeight + 0.5, width: bounds.width - 1, height: bounds.height - titleHeight - 1)
        if boxType == 4 {
            if fillColor.alpha > 0 { CG.fill(CG.roundedRect(frame, radius: cornerRadius), fillColor, in: context) }
            if borderWidth > 0 { CG.stroke(CG.roundedRect(frame, radius: cornerRadius), borderColor, width: borderWidth, in: context) }
        } else if borderType != 0 {
            CG.fill(CG.roundedRect(frame, radius: 5), NSColor(white: 0, alpha: 0.04), in: context)
            CG.stroke(CG.roundedRect(frame, radius: 5), NSColor(white: 0, alpha: 0.12), in: context)
        }
        if showsTitle {
            var style = TextStyle()
            style.maximumLines = 1
            Text.draw([TextRun(text: title, font: font, color: NSColor.labelColor())], in: CGRect(x: 6, y: 0, width: bounds.width - 12, height: titleHeight),
                      style: style)
        }
    }
}

/// NSSplitView: its arranged subviews side by side (vertical dividers) or
/// one above another, a thin divider between each.
@ObjCClass("NSSplitView")
open class NSSplitView: NSView {
    // AppKit's private methods that Xcode 4's Interface Builder swizzles,
    // so they must be here.
    /// Saves the panes' sizes under the autosave name, which isn't done here.
    @ObjCMethod("_autosaveSubviewLayoutIfNecessary") func autosaveSubviewLayoutIfNecessary() {}

    var vertical = false
    /// NSSplitViewDividerStyle: thick 1, thin 2, pane splitter 3.
    var dividerStyle = 2
    var autosaveName: String?
    var holdingPriorities: [Float] = []
    var arrangesAllSubviews = true
    var arranged: [NSView] = []
    /// Not retained.
    var delegateObject: UnsafeMutableRawPointer?
    var dragging: (index: Int, start: CGFloat, position: CGFloat)?
    /// The thinnest and thickest a pane may be (a split view controller's
    /// items say), where something limits it.
    var paneLimits: ((NSView) -> (minimum: CGFloat, maximum: CGFloat))?

    func limits(of pane: NSView) -> (minimum: CGFloat, maximum: CGFloat) {
        paneLimits?(pane) ?? (0, .greatestFiniteMagnitude)
    }

    public required init() { super.init() }

    @ObjCMethod("initWithFrame:")
    public required init(frame: CGRect) { super.init(frame: frame) }

    @ObjCMethod("initWithCoder:")
    public required init(coder: NSObject?) {
        super.init(coder: coder)
        guard let coder else { return }
        let decoded = Coder(coder: coder)
        vertical = decoded.bool("NSIsVertical")
        if decoded.has("NSDividerStyle") {
            dividerStyle = decoded.integer("NSDividerStyle")
        } else if decoded.has("NSIsPaneSplitter") {
            dividerStyle = decoded.bool("NSIsPaneSplitter") ? 3 : 1
        }
        autosaveName = decoded.string("NSAutosaveName")
        arrangesAllSubviews = !decoded.bool("NSDoesNotArrangeAllSubviews")
        arranged = decoded.array("NSArrangedSubviews").compactMap { $0.as(NSView.self) }
        holdingPriorities = decoded.array("NSHoldingPriorities").map { Float(Send.double($0.objcObject, "doubleValue")) }
        // A split view and its panes resize what they hold, as AppKit's
        // (and GNUstep's) decoding has them.
        autoresizesSubviews = true
        for pane in subviews { pane.autoresizesSubviews = true }
    }

    var panes: [NSView] { arrangesAllSubviews || arranged.isEmpty ? subviews : arranged }

    @ObjCMethod("isFlipped") override func isFlipped() -> Bool { true }
    @ObjCMethod("isVertical") func isVertical() -> Bool { vertical }
    @ObjCMethod("setVertical:") func setVertical(_ value: Bool) { vertical = value; adjustSubviews() }
    @ObjCMethod("dividerStyle") func splitDividerStyle() -> Int { dividerStyle }
    @ObjCMethod("setDividerStyle:") func setDividerStyle(_ value: Int) { dividerStyle = value; adjustSubviews() }
    @ObjCMethod("isPaneSplitter") func isPaneSplitter() -> Bool { dividerStyle == 3 }
    @ObjCMethod("setIsPaneSplitter:") func setIsPaneSplitter(_ value: Bool) { setDividerStyle(value ? 3 : 1) }
    @ObjCMethod("dividerThickness") func dividerThickness() -> CGFloat { dividerStyle == 1 ? 9 : dividerStyle == 3 ? 10 : 1 }
    /// The thickness the panes are laid out and the dividers drawn with:
    /// sent, so a subclass's -dividerThickness counts.
    var sentDividerThickness: CGFloat {
        typealias Thickness = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer) -> CGFloat
        return unsafeBitCast(ObjCRuntime.msgSend, to: Thickness.self)(objcObject, ObjCRuntime.selector("dividerThickness"))
    }
    // CotEditor sets dividerColor by key while loading its document nib.
    private var customDividerColor: NSColor?
    @ObjCMethod("dividerColor") func dividerColor() -> NSColor { customDividerColor ?? NSColor.separatorColor() }
    @ObjCMethod("setDividerColor:")
    func setDividerColor(_ color: NSColor?) {
        customDividerColor = color
        setNeedsDisplay(true)
    }

    @ObjCMethod("autosaveName") func splitAutosaveName() -> String? { autosaveName }
    @ObjCMethod("setAutosaveName:") func setAutosaveName(_ name: String?) { autosaveName = name }
    @ObjCMethod("delegate") func splitDelegate() -> NSObject? { delegateObject.map(NSObject.init) }
    @ObjCMethod("setDelegate:") func setDelegate(_ value: NSObject?) { delegateObject = value?.objcObject }
    @ObjCMethod("arrangedSubviews") func arrangedSubviews() -> NSObject { NSMutableArray.of(panes) }
    @ObjCMethod("arrangesAllSubviews") func splitArrangesAllSubviews() -> Bool { arrangesAllSubviews }
    @ObjCMethod("setArrangesAllSubviews:") func setArrangesAllSubviews(_ value: Bool) { arrangesAllSubviews = value }
    @ObjCMethod("addArrangedSubview:")
    func addArrangedSubview(_ view: NSView?) {
        guard let view else { return }
        arranged.append(view)
        if view.superview !== self { addSubview(view) }
        adjustSubviews()
    }
    /// A pane at a place among the panes: before the one there, else last.
    @ObjCMethod("insertArrangedSubview:atIndex:")
    func insertArrangedSubview(_ view: NSView?, at index: Int) {
        guard let view else { return }
        var list = panes.filter { $0 !== view }
        let place = max(0, min(index, list.count))
        let following = place < list.count ? list[place] : nil
        list.insert(view, at: place)
        arranged = list
        // With every subview a pane, the subviews' order is the panes'.
        if view.superview === self, arrangesAllSubviews { view.removeFromSuperview() }
        if view.superview !== self { addSubview(view, positioned: following == nil ? 1 : -1, relativeTo: following ?? list.dropLast().last) }
        adjustSubviews()
    }
    @ObjCMethod("removeArrangedSubview:") func removeArrangedSubview(_ view: NSView?) { arranged.removeAll { $0 === view }; adjustSubviews() }
    @ObjCMethod("holdingPriorityForSubviewAtIndex:")
    func holdingPriority(forSubviewAt index: Int) -> Float { holdingPriorities.indices.contains(index) ? holdingPriorities[index] : 250 }
    @ObjCMethod("setHoldingPriority:forSubviewAtIndex:")
    func setHoldingPriority(_ priority: Float, forSubviewAt index: Int) {
        while holdingPriorities.count <= index { holdingPriorities.append(250) }
        holdingPriorities[index] = priority
    }
    @ObjCMethod("isSubviewCollapsed:")
    func isSubviewCollapsed(_ view: NSView?) -> Bool {
        guard let view else { return false }
        return view.hidden || view.frame.width <= 0 || view.frame.height <= 0
    }

    /// Where a divider can go: from the start of the pane before it to the
    /// end of the pane after it.
    @ObjCMethod("minPossiblePositionOfDividerAtIndex:")
    func minPossiblePosition(ofDividerAt index: Int) -> CGFloat {
        let panes = self.panes.filter { !$0.hidden }
        guard index >= 0, index + 1 < panes.count else { return 0 }
        return vertical ? panes[index].frame.minX : panes[index].frame.minY
    }

    @ObjCMethod("maxPossiblePositionOfDividerAtIndex:")
    func maxPossiblePosition(ofDividerAt index: Int) -> CGFloat {
        let panes = self.panes.filter { !$0.hidden }
        guard index >= 0, index + 1 < panes.count else { return vertical ? bounds.width : bounds.height }
        return (vertical ? panes[index + 1].frame.maxX : panes[index + 1].frame.maxY) - sentDividerThickness
    }

    /// The delegate's -splitView:shouldAdjustSizeOfSubview:, YES without one.
    func shouldAdjust(_ pane: NSView) -> Bool {
        guard Send.responds(delegateObject, "splitView:shouldAdjustSizeOfSubview:") else { return true }
        typealias Should = @convention(c) (UnsafeMutableRawPointer?, UnsafeRawPointer, UnsafeMutableRawPointer, UnsafeMutableRawPointer) -> Bool
        return unsafeBitCast(ObjCRuntime.msgSend, to: Should.self)(delegateObject, ObjCRuntime.selector("splitView:shouldAdjustSizeOfSubview:"),
                                                                    objcObject, pane.objcObject)
    }

    /// Whether the panes' holding priorities differ, as views set up since
    /// Mac OS X 10.8 have them; equal ones share a change in proportion.
    var prioritized: Bool {
        let all = panes.indices.map { holdingPriority(forSubviewAt: $0) }
        return Set(all).count > 1
    }

    /// Each pane keeps its size along the split, but the panes fill it:
    /// the last pane, or the one holding least, takes what is left.
    @ObjCMethod("adjustSubviews")
    func adjustSubviews() {
        let panes = self.panes.filter { !$0.hidden }
        guard !panes.isEmpty else { return }
        let thickness = sentDividerThickness
        let total = vertical ? bounds.width : bounds.height
        // Laid out once there is room: squeezed into nothing, the panes'
        // own subviews would lose their layout.
        guard total > 0 else { return }
        post("NSSplitViewWillResizeSubviewsNotification", object: self)
        defer { post("NSSplitViewDidResizeSubviewsNotification", object: self) }
        if !prioritized {
            // As AppKit's before holding priorities (and GNUstep's): the
            // panes keep their proportions, those the delegate says not to
            // adjust keep their size, and the last takes what is left.
            let available = total - thickness * CGFloat(panes.count - 1)
            let sizes = panes.map { vertical ? $0.frame.width : $0.frame.height }
            let oldTotal = sizes.reduce(0, +)
            let fixed = zip(panes, sizes).dropLast().filter { !shouldAdjust($0.0) }.map(\.1).reduce(0, +)
            let scale = oldTotal - fixed > 0 ? (available - fixed) / (oldTotal - fixed) : 0
            var offset: CGFloat = 0
            for (index, pane) in panes.enumerated() {
                var size: CGFloat
                if index == panes.count - 1 {
                    size = max(0, total - offset)
                } else if !shouldAdjust(pane) {
                    size = sizes[index]
                } else {
                    size = oldTotal > 0 ? (sizes[index] * scale).rounded() : (available / CGFloat(panes.count)).rounded()
                }
                size = max(0, size)
                let frame = vertical ? CGRect(x: offset, y: 0, width: size, height: bounds.height)
                    : CGRect(x: 0, y: offset, width: bounds.width, height: size)
                if pane.frame != frame { Send.void(pane.objcObject, "setFrame:", rect: frame) }
                offset += size + thickness
            }
            setNeedsDisplay(true)
            dividersMoved()
            return
        }
        var sizes = panes.map { pane in
            let limits = limits(of: pane)
            return min(max(vertical ? pane.frame.width : pane.frame.height, limits.minimum), limits.maximum)
        }
        let available = total - thickness * CGFloat(panes.count - 1)
        let extra = available - sizes.reduce(0, +)
        // The pane with the lowest holding priority grows or shrinks: the
        // last of those, when several hold as little.
        let all = self.panes
        var flexible = panes.count - 1
        var lowest = Float.greatestFiniteMagnitude
        for (index, pane) in panes.enumerated() {
            let priority = holdingPriority(forSubviewAt: all.firstIndex(where: { $0 === pane }) ?? index)
            if priority <= lowest {
                lowest = priority
                flexible = index
            }
        }
        sizes[flexible] = max(limits(of: panes[flexible]).minimum, sizes[flexible] + extra)
        var offset: CGFloat = 0
        for (pane, size) in zip(panes, sizes) {
            let frame = vertical ? CGRect(x: offset, y: 0, width: size, height: bounds.height) : CGRect(x: 0, y: offset, width: bounds.width, height: size)
            if pane.frame != frame { Send.void(pane.objcObject, "setFrame:", rect: frame) }
            offset += size + thickness
        }
        setNeedsDisplay(true)
        dividersMoved()
    }

    /// Toolbar sections that track the dividers follow them.
    func dividersMoved() {
        if vertical { window?.toolbarView?.arrange() }
    }

    @ObjCMethod("setPosition:ofDividerAtIndex:")
    func setPosition(_ position: CGFloat, ofDividerAt index: Int) {
        let panes = self.panes.filter { !$0.hidden }
        guard index + 1 < panes.count else { return }
        let first = panes[index], second = panes[index + 1]
        let start = vertical ? first.frame.minX : first.frame.minY
        let end = vertical ? second.frame.maxX : second.frame.maxY
        let thickness = sentDividerThickness
        let (firstLimits, secondLimits) = (limits(of: first), limits(of: second))
        let lowest = max(start + firstLimits.minimum, end - thickness - secondLimits.maximum)
        let highest = min(start + firstLimits.maximum, end - thickness - secondLimits.minimum)
        let clamped = max(start, min(end - thickness, max(lowest, min(highest, position))))
        if vertical {
            first.setFrame(CGRect(x: start, y: 0, width: clamped - start, height: bounds.height))
            second.setFrame(CGRect(x: clamped + thickness, y: 0, width: end - clamped - thickness, height: bounds.height))
        } else {
            first.setFrame(CGRect(x: 0, y: start, width: bounds.width, height: clamped - start))
            second.setFrame(CGRect(x: 0, y: clamped + thickness, width: bounds.width, height: end - clamped - thickness))
        }
        post("NSSplitViewDidResizeSubviewsNotification", object: self)
        setNeedsDisplay(true)
        dividersMoved()
    }

    @ObjCMethod("setFrameSize:")
    override func setFrameSize(_ size: CGSize) {
        let old = frame.size
        super.setFrameSize(size)
        // A split view lays its panes out as it changes, autoresizing or not.
        if old != size, !autoresizesSubviews { resizeSubviews(withOldSize: old) }
    }

    /// The delegate lays the panes out, when it says how; else
    /// -adjustSubviews does.
    @ObjCMethod("resizeSubviewsWithOldSize:")
    override func resizeSubviews(withOldSize old: CGSize) {
        if Send.responds(delegateObject, "splitView:resizeSubviewsWithOldSize:") {
            typealias Resize = @convention(c) (UnsafeMutableRawPointer?, UnsafeRawPointer, UnsafeMutableRawPointer, CGSize) -> Void
            unsafeBitCast(ObjCRuntime.msgSend, to: Resize.self)(delegateObject, ObjCRuntime.selector("splitView:resizeSubviewsWithOldSize:"),
                                                                 objcObject, old)
        } else {
            adjustSubviews()
        }
    }

    /// The dividers' rectangles.
    var dividers: [CGRect] {
        let panes = self.panes.filter { !$0.hidden }
        let thickness = sentDividerThickness
        return panes.dropLast().map { pane in
            vertical ? CGRect(x: pane.frame.maxX, y: 0, width: thickness, height: bounds.height)
                : CGRect(x: 0, y: pane.frame.maxY, width: bounds.width, height: thickness)
        }
    }

    @ObjCMethod("drawDividerInRect:")
    func drawDivider(in rect: CGRect) {
        guard let context = NSGraphicsContext.currentCG else { return }
        CG.saveGState(context)
        CG.setFill(context, dividerColor())
        CG.fillRect(context, rect)
        CG.restoreGState(context)
    }

    @ObjCMethod("drawRect:")
    override func draw(_ rect: CGRect) {
        for divider in dividers { Send.void(objcObject, "drawDividerInRect:", rect: divider) }
    }

    /// The divider under a point, a few points either side of it.
    @ObjCMethod("hitTest:")
    override func hitTest(_ point: CGPoint) -> NSView? {
        guard !hidden, frame.contains(point) else { return nil }
        let local = fromSuperview(point)
        if dividers.contains(where: { $0.insetBy(dx: vertical ? -3 : 0, dy: vertical ? 0 : -3).contains(local) }) { return self }
        return super.hitTest(point)
    }

    @ObjCMethod("mouseDown:")
    override func mouseDown(_ event: NSObject?) {
        guard let event = event?.as(NSEvent.self) else { return }
        let point = convert(event.locationInWindow, from: nil)
        for (index, divider) in dividers.enumerated() where divider.insetBy(dx: vertical ? -3 : 0, dy: vertical ? 0 : -3).contains(point) {
            dragging = (index, vertical ? point.x : point.y, vertical ? divider.minX : divider.minY)
            return
        }
    }

    @ObjCMethod("mouseDragged:")
    override func mouseDragged(_ event: NSObject?) {
        guard let dragging, let event = event?.as(NSEvent.self) else { return }
        let point = convert(event.locationInWindow, from: nil)
        var position = dragging.position + (vertical ? point.x : point.y) - dragging.start
        // The delegate's limits and say, as a drag asks for them.
        typealias Constrain = @convention(c) (UnsafeMutableRawPointer?, UnsafeRawPointer, UnsafeMutableRawPointer, CGFloat, Int) -> CGFloat
        let constrain = unsafeBitCast(ObjCRuntime.msgSend, to: Constrain.self)
        if Send.responds(delegateObject, "splitView:constrainMinCoordinate:ofSubviewAt:") {
            let minimum = constrain(delegateObject, ObjCRuntime.selector("splitView:constrainMinCoordinate:ofSubviewAt:"), objcObject,
                                    minPossiblePosition(ofDividerAt: dragging.index), dragging.index)
            position = max(position, minimum)
        }
        if Send.responds(delegateObject, "splitView:constrainMaxCoordinate:ofSubviewAt:") {
            let maximum = constrain(delegateObject, ObjCRuntime.selector("splitView:constrainMaxCoordinate:ofSubviewAt:"), objcObject,
                                    maxPossiblePosition(ofDividerAt: dragging.index), dragging.index)
            position = min(position, maximum)
        }
        if Send.responds(delegateObject, "splitView:constrainSplitPosition:ofSubviewAt:") {
            position = constrain(delegateObject, ObjCRuntime.selector("splitView:constrainSplitPosition:ofSubviewAt:"), objcObject,
                                 position, dragging.index)
        }
        setPosition(position, ofDividerAt: dragging.index)
    }

    @ObjCMethod("mouseUp:") override func mouseUp(_ event: NSObject?) { dragging = nil }
}

/// NSStackView: its views in a row (orientation 0) or column (1), with
/// spacing between, inside its edge insets.
@ObjCClass("NSStackView")
open class NSStackView: NSView {
    var orientation = 0
    var alignment = 0
    var spacing: CGFloat = 8
    var edgeInsets = NSEdgeInsets()
    var distribution = 0
    var detachesHiddenViews = true
    var views: [NSView] = []

    public required init() { super.init() }

    @ObjCMethod("initWithFrame:")
    public required init(frame: CGRect) { super.init(frame: frame) }

    @ObjCMethod("initWithCoder:")
    public required init(coder: NSObject?) {
        super.init(coder: coder)
        guard let coder else { return }
        let decoded = Coder(coder: coder)
        orientation = decoded.integer("NSStackViewOrientation")
        alignment = decoded.integer("NSStackViewAlignment")
        if decoded.has("NSStackViewSpacing") { spacing = decoded.double("NSStackViewSpacing") }
        edgeInsets = NSEdgeInsets(top: decoded.double("NSStackViewEdgeInsets.top"), left: decoded.double("NSStackViewEdgeInsets.left"),
                                  bottom: decoded.double("NSStackViewEdgeInsets.bottom"), right: decoded.double("NSStackViewEdgeInsets.right"))
        distribution = decoded.integer("NSStackViewdistribution")
        detachesHiddenViews = decoded.bool("NSStackViewDetachesHiddenViews")
        // The views are in its containers: beginning, center, end.
        for key in ["NSStackViewBeginningContainer", "NSStackViewMiddleContainer", "NSStackViewEndContainer"] {
            guard let container = decoded.object(key)?.as(NSStackViewContainer.self) else { continue }
            views += container.views
            container.removeFromSuperview()
        }
        if views.isEmpty { views = subviews }
        for view in views where view.superview !== self { addSubview(view) }
        needsLayout = true
    }

    @ObjCClassMethod("stackViewWithViews:")
    static func stackView(views: NSObject?) -> NSStackView {
        let stack = NSStackView(frame: .zero)
        stack.setViews(views)
        return stack
    }

    @ObjCMethod("isFlipped") override func isFlipped() -> Bool { true }
    @ObjCMethod("orientation") func stackOrientation() -> Int { orientation }
    @ObjCMethod("setOrientation:") func setOrientation(_ value: Int) { orientation = value; needsLayout = true }
    @ObjCMethod("alignment") func stackAlignment() -> Int { alignment }
    @ObjCMethod("setAlignment:") func setAlignment(_ value: Int) { alignment = value; needsLayout = true }
    @ObjCMethod("spacing") func stackSpacing() -> CGFloat { spacing }
    @ObjCMethod("setSpacing:") func setSpacing(_ value: CGFloat) { spacing = value; needsLayout = true }
    @ObjCMethod("edgeInsets") func stackEdgeInsets() -> NSEdgeInsets { edgeInsets }
    @ObjCMethod("setEdgeInsets:") func setEdgeInsets(_ value: NSEdgeInsets) { edgeInsets = value; needsLayout = true }
    @ObjCMethod("distribution") func stackDistribution() -> Int { distribution }
    @ObjCMethod("setDistribution:") func setDistribution(_ value: Int) { distribution = value; needsLayout = true }
    @ObjCMethod("detachesHiddenViews") func stackDetachesHiddenViews() -> Bool { detachesHiddenViews }
    @ObjCMethod("setDetachesHiddenViews:") func setDetachesHiddenViews(_ value: Bool) { detachesHiddenViews = value }
    @ObjCMethod("arrangedSubviews") func arrangedSubviews() -> NSObject { NSMutableArray.of(views) }
    @ObjCMethod("views") func stackViews() -> NSObject { NSMutableArray.of(views) }
    @ObjCMethod("setViews:")
    func setViews(_ list: NSObject?) {
        for view in views { view.removeFromSuperview() }
        views = list?.as(NSArray.self)?.elements.compactMap { $0.as(NSView.self) } ?? []
        for view in views { addSubview(view) }
        needsLayout = true
    }
    @ObjCMethod("addArrangedSubview:") func addArrangedSubview(_ view: NSView?) { insertArrangedSubview(view, at: views.count) }
    @ObjCMethod("insertArrangedSubview:atIndex:")
    func insertArrangedSubview(_ view: NSView?, at index: Int) {
        guard let view else { return }
        views.removeAll { $0 === view }
        views.insert(view, at: max(0, min(index, views.count)))
        if view.superview !== self { addSubview(view) }
        needsLayout = true
    }
    @ObjCMethod("removeArrangedSubview:") func removeArrangedSubview(_ view: NSView?) { views.removeAll { $0 === view }; needsLayout = true }
    @ObjCMethod("addView:inGravity:") func addView(_ view: NSView?, inGravity gravity: Int) { addArrangedSubview(view) }
    @ObjCMethod("setCustomSpacing:afterView:") func setCustomSpacing(_ spacing: CGFloat, after view: NSView?) {}
    @ObjCMethod("setHuggingPriority:forOrientation:") func setHuggingPriority(_ priority: Float, for orientation: Int) {}
    @ObjCMethod("setClippingResistancePriority:forOrientation:") func setClippingResistancePriority(_ priority: Float, for orientation: Int) {}
    @ObjCMethod("setVisibilityPriority:forView:") func setVisibilityPriority(_ priority: Float, for view: NSView?) {}

    private final func arrangedSize(_ view: NSView) -> CGSize {
        var size = NSGridView.naturalSize(view)
        for constraint in view.constraints where constraint.firstItem?.objcObject == view.objcObject &&
            constraint.secondItem == nil && constraint.relation == 0 && constraint.priority >= 1000 {
            switch constraint.firstAttribute {
            case 7: size.width = max(0, constraint.constant)
            case 8: size.height = max(0, constraint.constant)
            default: break
            }
        }
        return size
    }

    /// Its shown views' sizes along it with the spacing between, the
    /// largest across it, inside its edge insets.
    @ObjCMethod("fittingSize")
    override func fittingSize() -> CGSize {
        let shown = views.filter { !($0.hidden && detachesHiddenViews) }
        guard !shown.isEmpty else { return super.fittingSize() }
        let sizes = shown.map(arrangedSize)
        let along = sizes.reduce(0) { $0 + (orientation == 0 ? $1.width : $1.height) } + spacing * CGFloat(shown.count - 1)
        let across = sizes.map { orientation == 0 ? $0.height : $0.width }.max() ?? 0
        return orientation == 0 ? CGSize(width: along + edgeInsets.left + edgeInsets.right, height: across + edgeInsets.top + edgeInsets.bottom)
            : CGSize(width: across + edgeInsets.left + edgeInsets.right, height: along + edgeInsets.top + edgeInsets.bottom)
    }

    /// The views one after another along the orientation, at their
    /// intrinsic (or current) sizes; filling the stack across it.
    @ObjCMethod("layout")
    override func layout() {
        let shown = views.filter { !($0.hidden && detachesHiddenViews) }
        let horizontal = orientation == 0
        var offset = horizontal ? edgeInsets.left : edgeInsets.top
        let across = horizontal ? bounds.height - edgeInsets.top - edgeInsets.bottom : bounds.width - edgeInsets.left - edgeInsets.right
        let intrinsics = shown.map { Send.size($0.objcObject, "intrinsicContentSize") }
        let sizes = shown.map(arrangedSize)
        // Fill: the remaining length goes to the views that stretch most
        // readily: those with no length of their own along the stack that
        // no constraint of theirs fixes (editable fields, custom views),
        // else those hugging their content least; shared among them.
        let length = horizontal ? bounds.width - edgeInsets.left - edgeInsets.right : bounds.height - edgeInsets.top - edgeInsets.bottom
        let used = sizes.reduce(0) { $0 + (horizontal ? $1.width : $1.height) } + spacing * CGFloat(max(0, shown.count - 1))
        let axis = horizontal ? 0 : 1
        func fixed(_ view: NSView) -> Bool {
            view.constraints.contains { $0.firstItem?.objcObject == view.objcObject && $0.secondItem == nil && $0.relation == 0
                && $0.firstAttribute == (horizontal ? 7 : 8) && $0.priority >= 1000 }
        }
        func leastHugging(_ indices: [Int]) -> [Int] {
            guard let lowest = indices.map({ shown[$0].hugging[axis] }).min() else { return [] }
            return indices.filter { shown[$0].hugging[axis] == lowest }
        }
        let stretchy = shown.indices.filter { (horizontal ? intrinsics[$0].width : intrinsics[$0].height) < 0 && !fixed(shown[$0]) }
        var flexible = leastHugging(stretchy)
        if flexible.isEmpty {
            let all = leastHugging(Array(shown.indices.filter { !fixed(shown[$0]) }))
            flexible = all.count == shown.count ? [shown.count - 1] : all
        }
        // A flexible field's fitting width can be its archived frame.
        // If a label needs more room, give up that spare length before
        // letting the row overflow. Respect required minimum dimensions.
        var lengths = sizes.map { horizontal ? $0.width : $0.height }
        if distribution == 0, used > length {
            var excess = used - length
            for index in stretchy.sorted(by: { shown[$0].compressionResistance[axis] < shown[$1].compressionResistance[axis] }) {
                let view = shown[index]
                var minimum: CGFloat = 0
                for constraint in view.constraints where constraint.firstItem?.objcObject == view.objcObject &&
                    constraint.secondItem == nil && constraint.relation == 1 && constraint.priority >= 1000 &&
                    constraint.firstAttribute == (horizontal ? 7 : 8) {
                    minimum = max(minimum, constraint.constant)
                }
                let reduction = min(excess, max(0, lengths[index] - minimum))
                lengths[index] -= reduction
                excess -= reduction
                if excess <= 0 { break }
            }
        }
        for (index, (view, size)) in zip(shown, sizes).enumerated() {
            var along = lengths[index]
            if distribution == 0, used < length, flexible.contains(index) {
                along += ((length - used) / CGFloat(max(1, flexible.count))).rounded(.down)
            }
            // Across: filled, or at the view's size where the alignment
            // places it (centred, or at one edge).
            let own = horizontal ? size.height : size.width
            let fills = alignment == 0 || (horizontal ? intrinsics[index].height : intrinsics[index].width) < 0 && own <= 0
            let thickness = fills ? across : min(own, across)
            let start: CGFloat
            switch alignment {
            case 9, 10: start = ((across - thickness) / 2).rounded(.down)
            case 4 where horizontal, 2 where !horizontal, 6 where !horizontal: start = across - thickness
            default: start = 0
            }
            let frame = horizontal ? CGRect(x: offset, y: edgeInsets.top + start, width: along, height: thickness)
                : CGRect(x: edgeInsets.left + start, y: offset, width: thickness, height: along)
            if view.frame != frame { Send.void(view.objcObject, "setFrame:", rect: frame) }
            offset += along + spacing
        }
        super.layout()
    }
}

/// One of a stack view's archived containers of views.
@ObjCClass("NSStackViewContainer")
open class NSStackViewContainer: NSView {
    var views: [NSView] = []

    public required init() { super.init() }

    @ObjCMethod("initWithFrame:")
    public required init(frame: CGRect) { super.init(frame: frame) }

    @ObjCMethod("initWithCoder:")
    public required init(coder: NSObject?) {
        super.init(coder: coder)
        guard let coder else { return }
        views = Coder(coder: coder).array("NSStackViewContainerNonDroppedViews").compactMap { $0.as(NSView.self) }
        if views.isEmpty { views = subviews }
    }
}

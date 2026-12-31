import CPerryGeometry
import Glibc
import PerryObjCInterop

// Scrolling: NSScrollView tiles a clip view (and a table's header clip
// view above it) inside its border, with overlay scrollers over the
// clip view's right and bottom edges. The clip view shows part of its
// document view by moving its bounds origin, which moves the document's
// layer; wheel turns and scroller drags move it, kept within the document.
// NSScrollView is flipped, as AppKit's is: its header sits at its top.

@ObjCClass("NSScrollView")
open class NSScrollView: NSView {
    /// Interface Builder and ProKit read these view pointers directly.
    override public class var objCInstanceVariables: [ObjCInstanceVariable] {
        [ObjCInstanceVariable("_contentView", types: "@"),
         ObjCInstanceVariable("_headerClipView", types: "@"),
         ObjCInstanceVariable("_vScroller", types: "@"),
         ObjCInstanceVariable("_hScroller", types: "@"),
         ObjCInstanceVariable("_cornerView", types: "@"),
         ObjCInstanceVariable("_sFlags", size: 8, alignment: 2, types: "Q")]
    }

    private func storeView(_ view: NSView?, in variable: String) {
        if let offset = ObjCRuntime.ivarOffset(NSScrollView.objCClass, variable) {
            objcObject.storeBytes(of: view?.objcObject, toByteOffset: offset, as: UnsafeMutableRawPointer?.self)
        }
    }

    var contentClip: NSClipView? { didSet { storeView(contentClip, in: "_contentView") } }
    var headerClip: NSClipView? { didSet { storeView(headerClip, in: "_headerClipView") } }
    var verticalScroller: NSScroller? { didSet { storeView(verticalScroller, in: "_vScroller") } }
    var horizontalScroller: NSScroller? { didSet { storeView(horizontalScroller, in: "_hScroller") } }
    var cornerView: NSView? { didSet { storeView(cornerView, in: "_cornerView") } }
    var hasVerticalScroller = false
    var hasHorizontalScroller = false
    var autohidesScrollers = true
    /// NSBorderType: none 0, line 1, bezel 2, groove 3.
    var borderType: UInt = 0
    var lineScroll: CGFloat = 10
    var pageScroll: CGFloat = 10
    var contentInsets = NSEdgeInsets()
    var automaticallyAdjustsContentInsets = true
    var magnification: CGFloat = 1
    var allowsMagnification = false
    var verticalScrollElasticity = 0
    var horizontalScrollElasticity = 0
    var usesPredominantAxisScrolling = true
    var findBarPosition = 1
    var hasVerticalRuler = false
    var hasHorizontalRuler = false
    var rulersVisible = false
    var verticalRuler: NSRulerView?
    var horizontalRuler: NSRulerView?
    /// The top and bottom scroll-edge pockets are both enabled by default.
    private final var allowedPocketEdgeMask = 3
    private final var alwaysShownPocketEdgeMask = 0
    private final var scrollPocketStyles = [0, 0]

    @ObjCMethod("allowedPocketEdges")
    final func allowedPocketEdges() -> Int { allowedPocketEdgeMask }

    @ObjCMethod("setAllowedPocketEdges:")
    final func setAllowedPocketEdges(_ edges: Int) {
        guard allowedPocketEdgeMask != edges else { return }
        allowedPocketEdgeMask = edges
        setNeedsLayout(true)
    }

    @ObjCMethod("alwaysShownPocketEdges")
    final func alwaysShownPocketEdges() -> Int { alwaysShownPocketEdgeMask }

    @ObjCMethod("setAlwaysShownPocketEdges:")
    final func setAlwaysShownPocketEdges(_ edges: Int) {
        guard alwaysShownPocketEdgeMask != edges else { return }
        alwaysShownPocketEdgeMask = edges
        setNeedsLayout(true)
    }

    /// Edge 0 is the top and edge 1 is the bottom.
    @ObjCMethod("scrollPocketStyleOnEdge:")
    final func scrollPocketStyle(on edge: Int) -> Int {
        scrollPocketStyles.indices.contains(edge) ? scrollPocketStyles[edge] : 0
    }

    @ObjCMethod("setScrollPocketStyle:onEdge:")
    final func setScrollPocketStyle(_ style: Int, on edge: Int) {
        guard scrollPocketStyles.indices.contains(edge), scrollPocketStyles[edge] != style else { return }
        scrollPocketStyles[edge] = style
        setNeedsLayout(true)
    }

    public required init() {
        super.init()
        setUpClip()
    }

    @ObjCMethod("initWithFrame:")
    public required init(frame: CGRect) {
        super.init(frame: frame)
        setUpClip()
    }

    /// NSScrollView's archive: "NSContentView", "NSHeaderClipView", the
    /// scrollers, and "NSsFlags" (the border type in its low two bits,
    /// vertical 0x10 and horizontal 0x20 scrollers, autohiding 0x200).
    @ObjCMethod("initWithCoder:")
    public required init(coder: NSObject?) {
        super.init(coder: coder)
        guard let coder else {
            setUpClip()
            return
        }
        let decoded = Coder(coder: coder)
        let flags = decoded.integer("NSsFlags")
        borderType = UInt(flags & 3)
        hasVerticalScroller = flags & 0x10 != 0
        hasHorizontalScroller = flags & 0x20 != 0
        autohidesScrollers = flags & 0x200 != 0
        contentClip = decoded.object("NSContentView")?.as(NSClipView.self)
        headerClip = decoded.object("NSHeaderClipView")?.as(NSClipView.self)
        verticalScroller = decoded.object("NSVScroller")?.as(NSScroller.self)
        horizontalScroller = decoded.object("NSHScroller")?.as(NSScroller.self)
        cornerView = decoded.object("NSCornerView")?.as(NSView.self)
        if decoded.has("NSScrollAmts"), let amounts = decoded.bytes("NSScrollAmts"), amounts.count >= 16 {
            // Four big-endian floats: vertical line, vertical page, horizontal line, horizontal page.
            func float(_ at: Int) -> CGFloat {
                CGFloat(Float(bitPattern: UInt32(amounts[at]) << 24 | UInt32(amounts[at + 1]) << 16 | UInt32(amounts[at + 2]) << 8 | UInt32(amounts[at + 3])))
            }
            lineScroll = max(1, float(0))
        }
        if contentClip == nil { setUpClip() }
        for scroller in [verticalScroller, horizontalScroller].compactMap({ $0 }) {
            scroller.scrollView = objcObject
            if scroller.superview !== self { addSubview(scroller) }
        }
        if let headerClip, headerClip.superview !== self { addSubview(headerClip) }
        // An outline or table view's corner sits over the vertical scroller.
        cornerView?.removeFromSuperview()
        tile()
    }

    private func setUpClip() {
        let clip = NSClipView(frame: CGRect(origin: .zero, size: frame.size))
        contentClip = clip
        addSubview(clip)
        tile()
    }

    @ObjCMethod("isFlipped") override func isFlipped() -> Bool { true }

    @ObjCMethod("contentView") func contentView() -> NSClipView? { contentClip }
    @ObjCMethod("setContentView:")
    func setContentView(_ clip: NSClipView?) {
        contentClip?.removeFromSuperview()
        contentClip = clip
        if let clip { addSubview(clip, positioned: -1, relativeTo: nil) }
        tile()
    }
    @ObjCMethod("documentView") func documentView() -> NSView? { contentClip?.documentView }
    @ObjCMethod("setDocumentView:") func setDocumentView(_ view: NSView?) { contentClip?.setDocumentView(view); tile() }
    @ObjCMethod("documentVisibleRect") func documentVisibleRect() -> CGRect { contentClip?.documentVisibleRect() ?? .zero }
    @ObjCMethod("contentSize") func contentSize() -> CGSize { contentClip?.frame.size ?? .zero }
    @ObjCMethod("hasVerticalScroller") func scrollHasVerticalScroller() -> Bool { hasVerticalScroller }
    @ObjCMethod("setHasVerticalScroller:")
    func setHasVerticalScroller(_ value: Bool) {
        hasVerticalScroller = value
        if value, verticalScroller == nil { setVerticalScroller(NSScroller(frame: CGRect(x: 0, y: 0, width: 15, height: 100))) }
        tile()
    }
    @ObjCMethod("hasHorizontalScroller") func scrollHasHorizontalScroller() -> Bool { hasHorizontalScroller }
    @ObjCMethod("setHasHorizontalScroller:")
    func setHasHorizontalScroller(_ value: Bool) {
        hasHorizontalScroller = value
        if value, horizontalScroller == nil { setHorizontalScroller(NSScroller(frame: CGRect(x: 0, y: 0, width: 100, height: 15))) }
        tile()
    }
    @ObjCMethod("verticalScroller") func scrollVerticalScroller() -> NSScroller? { verticalScroller }
    @ObjCMethod("setVerticalScroller:")
    func setVerticalScroller(_ scroller: NSScroller?) {
        verticalScroller?.removeFromSuperview()
        verticalScroller = scroller
        if let scroller { scroller.scrollView = objcObject; addSubview(scroller) }
        tile()
    }
    @ObjCMethod("horizontalScroller") func scrollHorizontalScroller() -> NSScroller? { horizontalScroller }
    @ObjCMethod("setHorizontalScroller:")
    func setHorizontalScroller(_ scroller: NSScroller?) {
        horizontalScroller?.removeFromSuperview()
        horizontalScroller = scroller
        if let scroller { scroller.scrollView = objcObject; addSubview(scroller) }
        tile()
    }
    @ObjCMethod("autohidesScrollers") func scrollAutohidesScrollers() -> Bool { autohidesScrollers }
    @ObjCMethod("setAutohidesScrollers:") func setAutohidesScrollers(_ value: Bool) { autohidesScrollers = value; tile() }
    // A vertical ruler shows at the clip view's left when the scroll view
    // has one and its rulers are visible (Xcode's editor gutter). A
    // horizontal ruler is kept but not shown.
    @ObjCMethod("hasVerticalRuler") func hasVerticalRulerValue() -> Bool { hasVerticalRuler }
    @ObjCMethod("setHasVerticalRuler:")
    func setHasVerticalRuler(_ value: Bool) {
        hasVerticalRuler = value
        if value, verticalRuler == nil { setVerticalRulerView(makeRuler(orientation: 1)) }
        tile()
    }
    @ObjCMethod("hasHorizontalRuler") func hasHorizontalRulerValue() -> Bool { hasHorizontalRuler }
    @ObjCMethod("setHasHorizontalRuler:") func setHasHorizontalRuler(_ value: Bool) {
        hasHorizontalRuler = value
        if value, horizontalRuler == nil { setHorizontalRulerView(makeRuler(orientation: 0)) }
    }
    @ObjCMethod("rulersVisible") func rulersVisibleValue() -> Bool { rulersVisible }
    @ObjCMethod("setRulersVisible:") func setRulersVisible(_ value: Bool) { rulersVisible = value; tile() }
    @ObjCMethod("verticalRulerView") func verticalRulerView() -> NSRulerView? { verticalRuler }
    @ObjCMethod("setVerticalRulerView:")
    func setVerticalRulerView(_ ruler: NSRulerView?) {
        verticalRuler?.removeFromSuperview()
        verticalRuler = ruler
        ruler?.scrollViewObject = objcObject
        tile()
    }
    @ObjCMethod("horizontalRulerView") func horizontalRulerView() -> NSRulerView? { horizontalRuler }
    @ObjCMethod("setHorizontalRulerView:") func setHorizontalRulerView(_ ruler: NSRulerView?) { horizontalRuler = ruler }
    nonisolated(unsafe) private static var rulerClass: ObjCClass?
    @ObjCClassMethod("rulerViewClass")
    static func rulerViewClass(_ cls: ObjCClass) -> ObjCClass { rulerClass ?? NSRulerView.objCClass }
    @ObjCClassMethod("setRulerViewClass:")
    static func setRulerViewClass(_ cls: ObjCClass, _ ruler: ObjCClass?) { rulerClass = ruler }

    /// Allocate through Objective-C so the app's ruler subclass receives its initializer.
    private func makeRuler(orientation: UInt) -> NSRulerView? {
        typealias Initialize = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafeMutableRawPointer, UInt) -> UnsafeMutableRawPointer?
        guard let cls = Send.object(objCClass.pointer, "rulerViewClass"),
              let allocated = Send.object(cls, "alloc"),
              let initialized = unsafeBitCast(ObjCRuntime.msgSend, to: Initialize.self)(
                  allocated, ObjCRuntime.selector("initWithScrollView:orientation:"), objcObject, orientation) else { return nil }
        return NSObject(objcObject: initialized, ownership: .adopt).as(NSRulerView.self)
    }
    @ObjCMethod("borderType") func scrollBorderType() -> UInt { borderType }
    @ObjCMethod("setBorderType:") func setBorderType(_ value: UInt) { borderType = value; tile(); setNeedsDisplay(true) }
    @ObjCMethod("drawsBackground") func drawsBackground() -> Bool { contentClip?.drawsBackground ?? false }
    @ObjCMethod("setDrawsBackground:") func setDrawsBackground(_ value: Bool) { contentClip?.setDrawsBackground(value) }
    @ObjCMethod("backgroundColor") func backgroundColor() -> NSColor? { contentClip?.backgroundColor }
    @ObjCMethod("setBackgroundColor:") func setBackgroundColor(_ color: NSColor?) { contentClip?.setBackgroundColor(color) }
    @ObjCMethod("lineScroll") func scrollLineScroll() -> CGFloat { lineScroll }
    @ObjCMethod("setLineScroll:") func setLineScroll(_ value: CGFloat) { lineScroll = value }
    @ObjCMethod("verticalLineScroll") func verticalLineScroll() -> CGFloat { lineScroll }
    @ObjCMethod("setVerticalLineScroll:") func setVerticalLineScroll(_ value: CGFloat) { lineScroll = value }
    @ObjCMethod("horizontalLineScroll") func horizontalLineScroll() -> CGFloat { lineScroll }
    @ObjCMethod("setHorizontalLineScroll:") func setHorizontalLineScroll(_ value: CGFloat) { lineScroll = value }
    @ObjCMethod("pageScroll") func scrollPageScroll() -> CGFloat { pageScroll }
    @ObjCMethod("setPageScroll:") func setPageScroll(_ value: CGFloat) { pageScroll = value }
    @ObjCMethod("setVerticalPageScroll:") func setVerticalPageScroll(_ value: CGFloat) { pageScroll = value }
    @ObjCMethod("setHorizontalPageScroll:") func setHorizontalPageScroll(_ value: CGFloat) { pageScroll = value }
    @ObjCMethod("scrollsDynamically") func scrollsDynamically() -> Bool { true }
    @ObjCMethod("setScrollsDynamically:") func setScrollsDynamically(_ value: Bool) {}
    @ObjCMethod("scrollerStyle") func scrollerStyle() -> Int { 1 }
    @ObjCMethod("setScrollerStyle:") func setScrollerStyle(_ value: Int) {}
    @ObjCMethod("scrollerKnobStyle") func scrollerKnobStyle() -> Int { 0 }
    @ObjCMethod("setScrollerKnobStyle:") func setScrollerKnobStyle(_ value: Int) {}
    @ObjCMethod("contentInsets") func scrollContentInsets() -> NSEdgeInsets {
        var result = contentInsets
        result.top += toolbarInset
        return result
    }
    @ObjCMethod("setContentInsets:") func setContentInsets(_ value: NSEdgeInsets) { contentInsets = value; tile() }
    @ObjCMethod("scrollerInsets") func scrollerInsets() -> NSEdgeInsets { NSEdgeInsets() }
    @ObjCMethod("setScrollerInsets:") func setScrollerInsets(_ value: NSEdgeInsets) {}
    @ObjCMethod("automaticallyAdjustsContentInsets") func scrollAutomaticallyAdjustsContentInsets() -> Bool { automaticallyAdjustsContentInsets }
    @ObjCMethod("setAutomaticallyAdjustsContentInsets:") func setAutomaticallyAdjustsContentInsets(_ value: Bool) {
        automaticallyAdjustsContentInsets = value
        updateToolbarInset()
    }
    @ObjCMethod("magnification") func scrollMagnification() -> CGFloat { magnification }
    @ObjCMethod("setMagnification:") func setMagnification(_ value: CGFloat) { magnification = value }
    @ObjCMethod("allowsMagnification") func scrollAllowsMagnification() -> Bool { allowsMagnification }
    @ObjCMethod("setAllowsMagnification:") func setAllowsMagnification(_ value: Bool) { allowsMagnification = value }
    @ObjCMethod("setMinMagnification:") func setMinMagnification(_ value: CGFloat) {}
    @ObjCMethod("setMaxMagnification:") func setMaxMagnification(_ value: CGFloat) {}
    @ObjCMethod("verticalScrollElasticity") func scrollVerticalScrollElasticity() -> Int { verticalScrollElasticity }
    @ObjCMethod("setVerticalScrollElasticity:") func setVerticalScrollElasticity(_ value: Int) { verticalScrollElasticity = value }
    @ObjCMethod("horizontalScrollElasticity") func scrollHorizontalScrollElasticity() -> Int { horizontalScrollElasticity }
    @ObjCMethod("setHorizontalScrollElasticity:") func setHorizontalScrollElasticity(_ value: Int) { horizontalScrollElasticity = value }
    @ObjCMethod("usesPredominantAxisScrolling") func scrollUsesPredominantAxisScrolling() -> Bool { usesPredominantAxisScrolling }
    @ObjCMethod("setUsesPredominantAxisScrolling:") func setUsesPredominantAxisScrolling(_ value: Bool) { usesPredominantAxisScrolling = value }
    @ObjCMethod("setFindBarPosition:") func setFindBarPosition(_ value: Int) { findBarPosition = value }
    @ObjCMethod("flashScrollers") func flashScrollers() {}
    @ObjCMethod("setDocumentCursor:") func setDocumentCursor(_ cursor: NSObject?) {}
    @ObjCMethod("addFloatingSubview:forAxis:") func addFloatingSubview(_ view: NSView?, forAxis axis: Int) { view.map(addSubview) }
    @ObjCClassMethod("contentSizeForFrameSize:horizontalScrollerClass:verticalScrollerClass:borderType:controlSize:scrollerStyle:")
    static func contentSize(forFrameSize size: CGSize, horizontalScrollerClass: ObjCClass?, verticalScrollerClass: ObjCClass?, borderType: UInt,
                            controlSize: UInt, scrollerStyle: Int) -> CGSize {
        let inset: CGFloat = borderType == 0 ? 0 : 2
        return CGSize(width: size.width - inset, height: size.height - inset)
    }
    @ObjCClassMethod("frameSizeForContentSize:horizontalScrollerClass:verticalScrollerClass:borderType:controlSize:scrollerStyle:")
    static func frameSize(forContentSize size: CGSize, horizontalScrollerClass: ObjCClass?, verticalScrollerClass: ObjCClass?, borderType: UInt,
                          controlSize: UInt, scrollerStyle: Int) -> CGSize {
        let inset: CGFloat = borderType == 0 ? 0 : 2
        return CGSize(width: size.width + inset, height: size.height + inset)
    }
    /// The forms from before scroller classes: the scrollers lie over the
    /// content here, so only the border counts.
    @ObjCClassMethod("contentSizeForFrameSize:hasHorizontalScroller:hasVerticalScroller:borderType:")
    static func contentSize(forFrameSize size: CGSize, hasHorizontalScroller: Bool, hasVerticalScroller: Bool, borderType: UInt) -> CGSize {
        contentSize(forFrameSize: size, horizontalScrollerClass: nil, verticalScrollerClass: nil, borderType: borderType, controlSize: 0,
                    scrollerStyle: 0)
    }
    @ObjCClassMethod("frameSizeForContentSize:hasHorizontalScroller:hasVerticalScroller:borderType:")
    static func frameSize(forContentSize size: CGSize, hasHorizontalScroller: Bool, hasVerticalScroller: Bool, borderType: UInt) -> CGSize {
        frameSize(forContentSize: size, horizontalScrollerClass: nil, verticalScrollerClass: nil, borderType: borderType, controlSize: 0,
                  scrollerStyle: 0)
    }

    // The toolbar overlays full-size window content. Only reserve the
    // part covering this scroll view, once at the outermost scroll view.
    private var toolbarInset: CGFloat = 0

    private var toolbarOverlap: CGFloat {
        guard automaticallyAdjustsContentInsets, let window, window.toolbarOverlay > 0,
              enclosingScrollView() == nil else { return 0 }
        let top = convert(bounds, to: nil).maxY
        return min(frame.height, window.toolbarOverlay, max(0, top - window.contentLayoutRect().maxY))
    }

    func updateToolbarInset() {
        if toolbarInset != toolbarOverlap { tile() }
    }

    @ObjCMethod("viewDidMoveToWindow")
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        updateToolbarInset()
    }

    @ObjCMethod("setFrameOrigin:")
    override func setFrameOrigin(_ origin: CGPoint) {
        super.setFrameOrigin(origin)
        updateToolbarInset()
    }

    @ObjCMethod("setFrameSize:")
    override func setFrameSize(_ size: CGSize) {
        super.setFrameSize(size)
        tile()
    }

    /// The header clip view on top, the clip view under it, inside the
    /// border; the scrollers over the clip view's edges.
    @ObjCMethod("_fixHeaderAndCornerViews") func fixHeaderAndCornerViews() { tile() }

    @ObjCMethod("tile")
    func tile() {
        let inset: CGFloat = borderType == 0 ? 0 : 1
        var content = CGRect(x: inset, y: inset, width: max(0, frame.width - 2 * inset), height: max(0, frame.height - 2 * inset))
        toolbarInset = toolbarOverlap
        let covered = min(content.height, max(0, toolbarInset - inset))
        content.origin.y += covered
        content.size.height -= covered
        let inspector = subviews.compactMap { $0.as(TextInspector.self) }.first
        if let view = contentClip?.documentView?.as(NSTextView.self), view.usesInspectorBar(), view.richText {
            let bar = inspector ?? TextInspector(frame: .zero)
            if inspector == nil { addSubview(bar) }
            bar.editor = view
            let height = bar.layout(in: content)
            content.origin.y += height
            content.size.height -= height
        } else {
            inspector?.removeFromSuperview()
        }
        // A document with a header view (a table's) has it shown above it,
        // in a clip view of its own made for it when the scroll view was
        // put together in code.
        if let document = contentClip?.documentView, Send.responds(document.objcObject, "headerView"),
           let header = Send.object(document.objcObject, "headerView") {
            if headerClip == nil {
                let clip = NSClipView(frame: .zero)
                addSubview(clip)
                headerClip = clip
            }
            if let headerClip, headerClip.documentView?.objcObject != header { headerClip.setDocumentView(NSView.wrap(header)) }
        } else if let clip = headerClip {
            // A scroll view can switch between a table and a plain document.
            // Detach the old header so it can be reused with its table.
            headerClip = nil
            clip.removeFromSuperview()
            clip.setDocumentView(nil)
        }
        if let headerClip, let header = headerClip.documentView {
            let height = header.frame.height > 0 ? header.frame.height : 23
            Send.void(headerClip.objcObject, "setFrame:", rect: CGRect(x: content.minX, y: content.minY, width: content.width, height: height))
            content.origin.y += height
            content.size.height = max(0, content.height - height)
        }
        // The vertical ruler, as thick as it asks, at the clip view's left.
        if let verticalRuler {
            if hasVerticalRuler && rulersVisible {
                if verticalRuler.superview !== self { addSubview(verticalRuler) }
                let thickness = min(content.width, verticalRuler.requiredThickness())
                verticalRuler.autoresizingMask = 16
                verticalRuler.setFrame(CGRect(x: content.minX, y: content.minY, width: thickness, height: content.height))
                content.origin.x += thickness
                content.size.width = max(0, content.width - thickness)
            } else if verticalRuler.superview === self {
                verticalRuler.removeFromSuperview()
            }
        }
        // As tiling places them, also when constraints resize the scroll
        // view: the clip view grows with it, the scrollers keep to its
        // right and bottom edges.
        contentClip?.autoresizingMask = 2 | 16
        verticalScroller?.autoresizingMask = 1 | 16
        horizontalScroller?.autoresizingMask = 2 | 32
        if let contentClip, contentClip.frame != content { Send.void(contentClip.objcObject, "setFrame:", rect: content) }
        // A document view set to fill its scroll view (width- or height-sizable)
        // grows to the clip view's size when it would be smaller, as its
        // autoresizing asks: the nib's fixed sizes leave no resize delta to
        // carry it there, so a page or other filling view would stay narrow and
        // bare the clip's background beside it. A larger document (one scrolled
        // through) keeps its size.
        if let contentClip, let document = contentClip.documentView {
            var size = document.frame.size
            let mask = document.autoresizingMask
            if mask & 2 != 0 { size.width = max(size.width, contentClip.bounds.width) }
            if mask & 16 != 0 { size.height = max(size.height, contentClip.bounds.height) }
            if size != document.frame.size { Send.void(document.objcObject, "setFrameSize:", size: size) }
        }
        if let verticalScroller {
            verticalScroller.setFrame(CGRect(x: content.maxX - 15, y: content.minY, width: 15, height: content.height))
        }
        if let horizontalScroller {
            horizontalScroller.setFrame(CGRect(x: content.minX, y: content.maxY - 15, width: max(0, content.width - (hasVerticalScroller ? 15 : 0)), height: 15))
        }
        reflectScrolledClipView(contentClip)
        setNeedsDisplay(true)
    }

    /// The scrollers show what part of the document the clip view shows.
    @ObjCMethod("reflectScrolledClipView:")
    func reflectScrolledClipView(_ clip: NSClipView?) {
        guard let clip = contentClip, let document = clip.documentView else {
            verticalScroller?.setHidden(true)
            horizontalScroller?.setHidden(true)
            return
        }
        let visible = clip.bounds, whole = document.frame
        func update(_ scroller: NSScroller?, has: Bool, visible length: CGFloat, whole total: CGFloat, offset: CGFloat) {
            guard let scroller else { return }
            let scrollable = total > length + 0.5
            // One that doesn't autohide stays, an empty track, when there
            // is nothing to scroll (its knob hides itself).
            scroller.setHidden(!has || (!scrollable && autohidesScrollers))
            scroller.knobProportion = total > 0 ? min(1, length / total) : 1
            scroller.value = scrollable ? max(0, min(1, offset / (total - length))) : 0
            scroller.knobChanged()
        }
        update(verticalScroller, has: hasVerticalScroller, visible: visible.height, whole: whole.height,
               offset: document.flipped ? visible.minY - whole.minY : whole.maxY - visible.maxY)
        update(horizontalScroller, has: hasHorizontalScroller, visible: visible.width, whole: whole.width, offset: visible.minX - whole.minX)
        // A table's header scrolls sideways with it; a ruler shows what's
        // now in view.
        if let headerClip, headerClip.boundsOrigin.x != visible.minX { headerClip.setBoundsOrigin(CGPoint(x: visible.minX, y: headerClip.boundsOrigin.y)) }
        if rulersVisible, let verticalRuler, verticalRuler.superview === self { verticalRuler.setNeedsDisplay(true) }
    }

    /// Scrolls by a wheel turn: lines, or points for a trackpad's precise
    /// deltas.
    @ObjCMethod("scrollWheel:")
    override func scrollWheel(_ eventObject: NSObject?) {
        guard let event = eventObject?.as(NSEvent.self), let clip = contentClip, let document = clip.documentView else {
            return super.scrollWheel(eventObject)
        }
        // Precise deltas are points; a wheel's are lines, each about four
        // of the view's line scrolls, as a notch scrolls on a Mac.
        let scale = event.hasPreciseScrollingDeltas ? 1 : lineScroll * 4
        let start = Clock.now
        if !scroll(contentBy: CGPoint(x: event.scrollingDeltaX * scale, y: event.scrollingDeltaY * scale)) {
            return super.scrollWheel(eventObject)
        }
        Trace.log("scroll: wheel \(event.scrollingDeltaY) precise \(event.hasPreciseScrollingDeltas) line \(lineScroll) in \(Int((Clock.now - start) * 1000)) ms")
    }

    /// Moves the content by `delta` points, as a wheel's scrolling deltas
    /// or a finger move it (positive y: the content moves down, showing
    /// what is above); whether it moved.
    @discardableResult
    func scroll(contentBy delta: CGPoint) -> Bool {
        guard let clip = contentClip, let document = clip.documentView else { return false }
        var dx = -delta.x, dy = -delta.y
        if usesPredominantAxisScrolling { if abs(dx) > abs(dy) { dy = 0 } else { dx = 0 } }
        if !hasHorizontalScroller && document.frame.width <= clip.bounds.width + 0.5 { dx = 0 }
        if !document.flipped { dy = -dy }
        guard dx != 0 || dy != 0 else { return false }
        let target = CGRect(origin: CGPoint(x: clip.bounds.minX + dx, y: clip.bounds.minY + dy), size: clip.bounds.size)
        let constrained = clip.constrainedBounds(target)
        guard constrained.origin != clip.bounds.origin else { return false }
        let previous = clip.bounds.origin
        Send.void(clip.objcObject, "scrollToPoint:", point: constrained.origin)
        return clip.bounds.origin != previous
    }

    /// Whether the content is bigger than the view, so there is somewhere
    /// to scroll.
    var canScroll: Bool {
        guard let clip = contentClip, let document = clip.documentView else { return false }
        return document.frame.height > clip.bounds.height + 0.5 || document.frame.width > clip.bounds.width + 0.5
    }

    /// Fingers it takes to scroll by touch; more than one turns off
    /// one-finger scrolling, leaving a finger's drag to the content.
    var minimumNumberOfTouchesForScrolling = 1
    @ObjCMethod("minimumNumberOfTouchesForScrolling") func scrollMinimumNumberOfTouchesForScrolling() -> Int { minimumNumberOfTouchesForScrolling }
    @ObjCMethod("setMinimumNumberOfTouchesForScrolling:")
    func setMinimumNumberOfTouchesForScrolling(_ value: Int) { minimumNumberOfTouchesForScrolling = max(1, value) }

    /// A scroller's knob moved to `value` (0 to 1).
    func scrollerMoved(_ scroller: NSScroller) {
        guard let clip = contentClip, let document = clip.documentView else { return }
        var origin = clip.bounds.origin
        let whole = document.frame
        if scroller === verticalScroller {
            let range = max(0, whole.height - clip.bounds.height)
            origin.y = document.flipped ? whole.minY + range * scroller.value : whole.minY + range * (1 - scroller.value)
        } else {
            origin.x = whole.minX + max(0, whole.width - clip.bounds.width) * scroller.value
        }
        let target = clip.constrainedBounds(CGRect(origin: origin, size: clip.bounds.size))
        Send.void(clip.objcObject, "scrollToPoint:", point: target.origin)
    }

    @ObjCMethod("drawRect:")
    override func draw(_ rect: CGRect) {
        guard borderType != 0, let context = NSGraphicsContext.currentCG else { return }
        CG.saveGState(context)
        CG.setFill(context, NSColor(white: 0.75, alpha: 1))
        NSFrameRect(bounds)
        CG.restoreGState(context)
    }
}

@ObjCClass("NSClipView")
open class NSClipView: NSView {
    // Scrolling is synchronous in this backend.
    @ObjCMethod("_setCanAnimateScrolls:") final func setCanAnimateScrolls(_ flag: Bool) {}

    var documentView: NSView?
    var drawsBackground = true
    var backgroundColor: NSColor? = NSColor.controlBackgroundColor()
    var copiesOnScroll = true
    var contentInsets = NSEdgeInsets()
    var automaticallyAdjustsContentInsets = true

    public required init() { super.init() }

    @ObjCMethod("initWithFrame:")
    public required init(frame: CGRect) { super.init(frame: frame) }

    @ObjCMethod("initWithCoder:")
    public required init(coder: NSObject?) {
        super.init(coder: coder)
        guard let coder else { return }
        let decoded = Coder(coder: coder)
        documentView = decoded.object("NSDocView")?.as(NSView.self)
        backgroundColor = decoded.object("NSBGColor")?.as(NSColor.self) ?? backgroundColor
        // NScvFlags: draws the background 4.
        if decoded.has("NScvFlags") { drawsBackground = decoded.integer("NScvFlags") & 4 != 0 }
        if let documentView, documentView.superview !== self { addSubview(documentView) }
    }

    /// A clip view's coordinates are its document's.
    @ObjCMethod("isFlipped") override func isFlipped() -> Bool { documentView?.flipped ?? false }

    @ObjCMethod("documentView") func clipDocumentView() -> NSView? { documentView }
    @ObjCMethod("setDocumentView:")
    func setDocumentView(_ view: NSView?) {
        documentView?.removeFromSuperview()
        documentView = view
        if let view {
            addSubview(view)
            view.updateLayerGeometry()
        }
        Send.void(objcObject, "setBoundsOrigin:", point: view?.frame.origin ?? .zero)
        documentFrameChanged()
    }
    @ObjCMethod("drawsBackground") func clipDrawsBackground() -> Bool { drawsBackground }
    @ObjCMethod("setDrawsBackground:") func setDrawsBackground(_ value: Bool) { drawsBackground = value; setNeedsDisplay(true) }
    @ObjCMethod("backgroundColor") func clipBackgroundColor() -> NSColor? { backgroundColor }
    @ObjCMethod("setBackgroundColor:")
    func setBackgroundColor(_ color: NSColor?) {
        backgroundColor = color
        if Trace.enabled, let color { Trace.log("\(describedByObject() ?? "clip") of \(documentView?.describedByObject() ?? "nothing") background \(color.red) \(color.green) \(color.blue) \(color.alpha), draws \(drawsBackground)") }
        setNeedsDisplay(true)
    }
    @ObjCMethod("copiesOnScroll") func clipCopiesOnScroll() -> Bool { copiesOnScroll }
    @ObjCMethod("setCopiesOnScroll:") func setCopiesOnScroll(_ value: Bool) { copiesOnScroll = value }
    @ObjCMethod("contentInsets") func clipContentInsets() -> NSEdgeInsets { contentInsets }
    @ObjCMethod("setContentInsets:") func setContentInsets(_ value: NSEdgeInsets) { contentInsets = value }
    @ObjCMethod("automaticallyAdjustsContentInsets") func clipAutomaticallyAdjustsContentInsets() -> Bool { automaticallyAdjustsContentInsets }
    @ObjCMethod("setAutomaticallyAdjustsContentInsets:") func setAutomaticallyAdjustsContentInsets(_ value: Bool) { automaticallyAdjustsContentInsets = value }
    @ObjCMethod("documentRect") func documentRect() -> CGRect { documentView?.frame ?? bounds }
    @ObjCMethod("documentVisibleRect")
    func documentVisibleRect() -> CGRect {
        guard let documentView else { return .zero }
        return documentView.convert(bounds, from: self)
    }
    @ObjCMethod("documentCursor") func documentCursor() -> NSObject? { nil }
    @ObjCMethod("setDocumentCursor:") func setDocumentCursor(_ cursor: NSObject?) {}

    /// Ask the actual clip view so guest subclasses can limit scrolling.
    final func constrainedBounds(_ proposed: CGRect) -> CGRect {
        typealias F = @convention(c) (Send.Object, Send.Selector, CGRect) -> CGRect
        let send = unsafeBitCast(ObjCRuntime.msgSend(returning: CGRect.self), to: F.self)
        return send(objcObject, ObjCRuntime.selector("constrainBoundsRect:"), proposed)
    }

    /// The bounds kept within the document: no further than its far edges,
    /// and at its near edge when it is smaller.
    @ObjCMethod("constrainBoundsRect:")
    func constrainBoundsRect(_ rect: CGRect) -> CGRect {
        guard let documentView else { return rect }
        let document = documentView.frame
        var result = rect
        func clamp(_ value: CGFloat, _ low: CGFloat, _ high: CGFloat) -> CGFloat { high < low ? low : min(max(value, low), high) }
        result.origin.x = clamp(rect.minX, document.minX, document.maxX - rect.width)
        if documentView.flipped {
            result.origin.y = clamp(rect.minY, document.minY, document.maxY - rect.height)
        } else {
            // A document shorter than the clip view sits at the top.
            result.origin.y = document.height < rect.height ? document.maxY - rect.height : clamp(rect.minY, document.minY, document.maxY - rect.height)
        }
        return result
    }

    @ObjCMethod("scrollToPoint:")
    func scroll(to point: CGPoint) {
        Send.void(objcObject, "setBoundsOrigin:", point: point)
        superview?.as(NSScrollView.self)?.reflectScrolledClipView(self)
        documentView?.as(NSTableView.self)?.visibleRectChanged()
    }

    @ObjCMethod("autoscroll:") override func autoscroll(_ event: NSObject?) -> Bool { false }
    @ObjCMethod("viewBoundsChanged:") func viewBoundsChanged(_ notification: NSObject?) {}
    @ObjCMethod("viewFrameChanged:") func viewFrameChanged(_ notification: NSObject?) { documentFrameChanged() }

    /// The document grew or shrank: the bounds stay within it, and the
    /// scrollers show its new size.
    func documentFrameChanged() {
        let constrained = constrainBoundsRect(bounds)
        if constrained.origin != boundsOrigin { Send.void(objcObject, "setBoundsOrigin:", point: constrained.origin) }
        superview?.as(NSScrollView.self)?.reflectScrolledClipView(self)
    }

    /// Zoomed: the bounds show more or less of the document, which they
    /// stay within, and the scrollers show how much.
    override func boundsScaleChanged() { documentFrameChanged() }

    @ObjCMethod("setFrameSize:")
    override func setFrameSize(_ size: CGSize) {
        super.setFrameSize(size)
        // A view-based table's width follows its clip view's.
        if let table = documentView?.as(NSTableView.self) { table.clipResized() }
        documentFrameChanged()
    }

    /// The background fills the bounds wherever they are, so scrolling
    /// doesn't draw it again (unless a subclass draws more).
    override var redrawsWhenScrolled: Bool { Methods.overrides(objcObject, "drawRect:", of: NSClipView.objCClass.pointer) }

    @ObjCMethod("drawRect:")
    override func draw(_ rect: CGRect) {
        guard drawsBackground, let backgroundColor, let context = NSGraphicsContext.currentCG else { return }
        CG.saveGState(context)
        CG.setFill(context, backgroundColor)
        CG.fillRect(context, bounds)
        CG.restoreGState(context)
    }

    override func ensureLayer() {
        super.ensureLayer()
        layer.map { CALayer(objcObject: $0.objcObject, ownership: .retain).setMasksToBounds(true) }
    }
}

/// NSScroller: an overlay knob, as proportionally long as the part of the
/// document shown, dragged to scroll.
@ObjCClass("NSScroller")
open class NSScroller: NSControl {
    // NSProScroller stores the theme variant in sFlags.
    override public class var objCInstanceVariables: [ObjCInstanceVariable] {
        [ObjCInstanceVariable("sFlags", size: 4, alignment: 2, types: "I"),
         ObjCInstanceVariable("_sFlags2", size: 4, alignment: 2, types: "I"),
         ObjCInstanceVariable("_target", types: "@"),
         ObjCInstanceVariable("_action", types: ":"),
         ObjCInstanceVariable("_knobSize", types: "d")]
    }

    private final func storeScrollerValue<T>(_ value: T, in name: String) {
        if let offset = ObjCRuntime.ivarOffset(NSScroller.objCClass, name) {
            objcObject.storeBytes(of: value, toByteOffset: offset, as: T.self)
        }
    }
    override var target: UnsafeMutableRawPointer? { didSet { storeScrollerValue(target, in: "_target") } }
    override var action: ObjCSelector? { didSet { storeScrollerValue(action?.pointer, in: "_action") } }
    var knobProportion: CGFloat = 1 { didSet { storeScrollerValue(knobProportion, in: "_knobSize") } }
    var value: CGFloat = 0
    /// Not retained.
    var scrollView: UnsafeMutableRawPointer?
    var dragStart: (point: CGFloat, value: CGFloat)?

    @ObjCMethod("initWithCoder:")
    public required init(coder: NSObject?) {
        super.init(coder: coder)
        guard let coder else { return }
        let decoded = Coder(coder: coder)
        value = decoded.double("NSCurValue")
        if decoded.has("NSPercent") { knobProportion = decoded.double("NSPercent") }
    }

    public required init() { super.init() }

    @ObjCMethod("initWithFrame:")
    public required init(frame: CGRect) { super.init(frame: frame) }

    @ObjCClassMethod("cellClass") static func scrollerCellClass() -> ObjCClass? { nil }
    @ObjCClassMethod("scrollerWidth") static func scrollerWidth() -> CGFloat { 15 }
    @ObjCClassMethod("scrollerWidthForControlSize:") static func scrollerWidth(forControlSize size: UInt) -> CGFloat { size == 1 ? 11 : 15 }
    @ObjCClassMethod("scrollerWidthForControlSize:scrollerStyle:")
    static func scrollerWidth(forControlSize size: UInt, scrollerStyle: Int) -> CGFloat { size == 1 ? 11 : 15 }
    @ObjCClassMethod("preferredScrollerStyle") static func preferredScrollerStyle() -> Int { 1 }
    @ObjCClassMethod("isCompatibleWithOverlayScrollers") static func isCompatibleWithOverlayScrollers() -> Bool { true }

    var vertical: Bool { frame.height >= frame.width }

    @ObjCMethod("knobProportion") func scrollerKnobProportion() -> CGFloat { knobProportion }
    @ObjCMethod("setKnobProportion:") func setKnobProportion(_ value: CGFloat) { knobProportion = value; knobChanged() }
    @ObjCMethod("doubleValue") func scrollerDoubleValue() -> Double { Double(value) }
    @ObjCMethod("setDoubleValue:") func setScrollerDoubleValue(_ value: Double) { self.value = CGFloat(value); knobChanged() }
    @ObjCMethod("floatValue") func scrollerFloatValue() -> Float { Float(value) }
    @ObjCMethod("setFloatValue:knobProportion:")
    func setFloatValue(_ value: Float, knobProportion: CGFloat) {
        self.value = CGFloat(value)
        self.knobProportion = knobProportion
        knobChanged()
    }
    // The legacy arrowsLoc field occupies bits 1 and 2. Preserve the tint
    // in the second byte, which ProKit updates before changing the arrows.
    private static let flagsOffset = ObjCRuntime.ivarOffset(NSScroller.objCClass, "sFlags")
    @ObjCMethod("arrowsPosition")
    final func arrowsPosition() -> UInt {
        guard let offset = Self.flagsOffset else { return 0 }
        return UInt((objcObject.load(fromByteOffset: offset, as: UInt8.self) >> 1) & 3)
    }

    @ObjCMethod("setArrowsPosition:")
    final func setArrowsPosition(_ position: UInt) {
        guard let offset = Self.flagsOffset, position <= 2 else { return }
        let flags = objcObject.advanced(by: offset).assumingMemoryBound(to: UInt8.self)
        flags.pointee = (flags.pointee & ~6) | UInt8(position << 1)
        knobChanged()
    }

    @ObjCMethod("scrollerStyle") func scrollerStyle() -> Int { 1 }
    @ObjCMethod("setScrollerStyle:") func setScrollerStyle(_ value: Int) {}
    @ObjCMethod("knobStyle") func knobStyle() -> Int { 0 }
    @ObjCMethod("setKnobStyle:") func setKnobStyle(_ value: Int) {}
    @ObjCMethod("hitPart") func hitPart() -> UInt { 2 }
    @ObjCMethod("usableParts") func usableParts() -> UInt { 2 }
    /// Works out which parts fit, which -usableParts answers from here.
    @ObjCMethod("checkSpaceForParts") func checkSpaceForParts() {}
    @ObjCMethod("isFlipped") override func isFlipped() -> Bool { true }

    /// The knob's rectangle in the scroller.
    var knobRect: CGRect {
        let length = vertical ? bounds.height : bounds.width
        let knob = max(20, length * knobProportion)
        let offset = (length - knob) * value
        return vertical ? CGRect(x: 4, y: offset + 2, width: max(0, bounds.width - 7), height: knob - 4)
            : CGRect(x: offset + 2, y: 4, width: knob - 4, height: max(0, bounds.height - 7))
    }

    @ObjCMethod("rectForPart:") func rect(forPart part: UInt) -> CGRect { drawingRect(forPart: part) }

    // ProKit uses the same rectangles for its tracking areas and its theme.
    @ObjCMethod("_drawingRectForPart:")
    final func drawingRect(forPart part: UInt) -> CGRect {
        switch part {
        case 2: return knobRect
        case 4, 5: return .zero // overlay scrollers have no arrow buttons
        case 6: return bounds
        case 1, 3:
            let knob = knobRect
            var page = bounds
            if vertical {
                if part == 1 { page.size.height = max(0, knob.minY - page.minY) }
                else { page.size.height = max(0, page.maxY - knob.maxY); page.origin.y = knob.maxY }
            } else {
                if part == 1 { page.size.width = max(0, knob.minX - page.minX) }
                else { page.size.width = max(0, page.maxX - knob.maxX); page.origin.x = knob.maxX }
            }
            return page
        default: return .zero
        }
    }

    @ObjCMethod("testPart:")
    final func testPart(_ point: CGPoint) -> UInt {
        let local = convert(point, from: nil)
        guard bounds.contains(local) else { return 0 }
        for part: UInt in [2, 1, 3] where drawingRect(forPart: part).contains(local) { return part }
        return 6
    }

    @ObjCMethod("_windowChangedKeyState")
    final func windowChangedKeyState() { setNeedsDisplay(true) }

    // The knob is a layer of its own, a rounded rectangle the compositor
    // keeps as a texture, moved as the document scrolls instead of drawn
    // again (a subclass that draws draws it itself).
    nonisolated(unsafe) private static let knobColor = NSColor(white: 0, alpha: 0.35)
    private var knobLayer: CALayer?

    override var draws: Bool { Methods.overrides(objcObject, "drawRect:", of: NSScroller.objCClass.pointer) }

    /// The knob moved or changed size.
    func knobChanged() {
        if draws { return setNeedsDisplay(true) }
        guard let layer else { return }
        let knob = knobLayer ?? {
            let made = CALayer.make()
            CATransaction.withoutActions { CALayer(objcObject: layer.objcObject, ownership: .retain).addSublayer(made) }
            knobLayer = made
            return made
        }()
        let rect = knobRect
        CATransaction.withoutActions {
            knob.setHidden(knobProportion >= 1 || rect.width <= 0 || rect.height <= 0)
            knob.setFrame(rect)
            knob.setCornerRadius(min(rect.width, rect.height) / 2)
            knob.setBackgroundColor(Self.knobColor.cgColorRef)
        }
        Windows.layersChanged()
    }

    override func ensureLayer() {
        super.ensureLayer()
        knobChanged()
    }

    @ObjCMethod("setFrameSize:")
    override func setFrameSize(_ size: CGSize) {
        super.setFrameSize(size)
        knobChanged()
    }

    @ObjCMethod("drawKnob") func drawKnob() {}
    @ObjCMethod("drawKnobSlotInRect:highlight:") func drawKnobSlot(in rect: CGRect, highlight: Bool) {}

    @ObjCMethod("mouseDown:")
    override func mouseDown(_ event: NSObject?) {
        guard let event = event?.as(NSEvent.self) else { return }
        let point = convert(event.locationInWindow, from: nil)
        if !knobRect.contains(point) {
            // A click in the slot moves the knob there.
            let length = vertical ? bounds.height : bounds.width
            let knob = max(20, length * knobProportion)
            let position = (vertical ? point.y : point.x) - knob / 2
            value = max(0, min(1, position / max(1, length - knob)))
            moved()
        }
        dragStart = (vertical ? point.y : point.x, value)
    }

    @ObjCMethod("mouseDragged:")
    override func mouseDragged(_ event: NSObject?) {
        guard let start = dragStart, let event = event?.as(NSEvent.self) else { return }
        let point = convert(event.locationInWindow, from: nil)
        let length = vertical ? bounds.height : bounds.width
        let knob = max(20, length * knobProportion)
        let delta = (vertical ? point.y : point.x) - start.point
        value = max(0, min(1, start.value + delta / max(1, length - knob)))
        moved()
    }

    @ObjCMethod("mouseUp:") override func mouseUp(_ event: NSObject?) { dragStart = nil }

    private func moved() {
        knobChanged()
        if let scrollView { NSScrollView.objCInstance(scrollView, ownership: .retain).scrollerMoved(self) }
        _ = sendAction(action, to: target.map(NSObject.init))
    }
}

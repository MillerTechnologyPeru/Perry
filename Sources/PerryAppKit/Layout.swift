import CPerryGeometry
import AppKitPrivate
import PerryObjCInterop
import Synchronization

// Auto Layout: constraints between views, their superviews and siblings,
// each attribute (relation) multiplier × other attribute + constant at a
// priority, solved over a whole view tree at once (see Layout).
// NSLayoutAttribute: left 1, right 2, top 3, bottom 4, leading 5, trailing
// 6, width 7, height 8, center x 9, center y 10, last baseline 11, first
// baseline 12, and the margins 13 to 20.

@ObjCClass("NSLayoutConstraint")
open class NSLayoutConstraint: NSObject {
    var firstItem: NSObject?
    var firstAttribute = 0
    /// NSLayoutRelation: less than or equal -1, equal 0, greater 1.
    var relation = 0
    var secondItem: NSObject?
    var secondAttribute = 0
    var multiplier: CGFloat = 1
    var constant: CGFloat = 0
    var priority: Float = 1000
    var active = false
    var identifier: String?
    var shouldBeArchived = false

    private typealias GetAssociation = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer) -> UnsafeMutableRawPointer?
    private typealias SetAssociation = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafeMutableRawPointer?, UInt) -> Void
    nonisolated(unsafe) private static let animationsKey = UnsafeMutablePointer<UInt8>.allocate(capacity: 1)
    private static let getAssociation = Symbols.symbol("/usr/lib/libobjc.A.dylib", "_objc_getAssociatedObject")
        .map { unsafeBitCast($0, to: GetAssociation.self) }
    private static let setAssociation = Symbols.symbol("/usr/lib/libobjc.A.dylib", "_objc_setAssociatedObject")
        .map { unsafeBitCast($0, to: SetAssociation.self) }

    private final var animationOverrides: NSDictionary? {
        Self.getAssociation?(objcObject, Self.animationsKey).map(NSDictionary.init)
    }

    @ObjCMethod("init")
    public required override init() { super.init() }

    init(item: NSObject?, attribute: Int, relation: Int, to other: NSObject?, attribute otherAttribute: Int, multiplier: CGFloat, constant: CGFloat) {
        super.init()
        (firstItem, firstAttribute, self.relation) = (item, attribute, relation)
        (secondItem, secondAttribute, self.multiplier, self.constant) = (other, otherAttribute, multiplier, constant)
    }

    @ObjCMethod("initWithCoder:")
    public required init(coder: NSObject?) {
        super.init()
        guard let coder else { return }
        let decoded = Coder(coder: coder)
        firstItem = decoded.object("NSFirstItem")
        firstAttribute = decoded.has("NSFirstAttributeV2") ? decoded.integer("NSFirstAttributeV2") : decoded.integer("NSFirstAttribute")
        secondItem = decoded.object("NSSecondItem")
        secondAttribute = decoded.has("NSSecondAttributeV2") ? decoded.integer("NSSecondAttributeV2") : decoded.integer("NSSecondAttribute")
        relation = decoded.integer("NSRelation")
        if decoded.has("NSMultiplier") { multiplier = decoded.double("NSMultiplier") }
        constant = decoded.has("NSConstantV2") ? decoded.double("NSConstantV2") : decoded.double("NSConstant")
        // Interface Builder's standard spacing: to a superview's same edge, or
        // to a sibling's facing one.
        if decoded.string("NSSymbolicConstant") == "NSSpace" { constant = firstAttribute == secondAttribute ? 20 : 8 }
        if decoded.has("NSPriority") { priority = Float(decoded.integer("NSPriority")) }
        identifier = decoded.string("NSLayoutIdentifier")
        shouldBeArchived = decoded.bool("NSShouldBeArchived")
        active = true
    }

    @ObjCClassMethod("constraintWithItem:attribute:relatedBy:toItem:attribute:multiplier:constant:")
    static func constraint(item: NSObject?, attribute: Int, relatedBy relation: Int, toItem other: NSObject?, attribute otherAttribute: Int,
                           multiplier: CGFloat, constant: CGFloat) -> NSLayoutConstraint {
        NSLayoutConstraint(item: item, attribute: attribute, relation: relation, to: other, attribute: otherAttribute, multiplier: multiplier,
                           constant: constant)
    }

    @ObjCClassMethod("constraintsWithVisualFormat:options:metrics:views:")
    static func constraints(visualFormat format: String?, options: UInt, metrics: NSObject?, views: NSObject?) -> NSObject {
        guard let format else { return NSMutableArray.empty() }
        return NSMutableArray.of(visualFormatConstraints(format, options: options, metrics: metrics, views: views))
    }

    @ObjCClassMethod("activateConstraints:")
    static func activate(_ constraints: NSObject?) {
        for item in constraints?.as(NSArray.self)?.elements ?? [] { item.as(NSLayoutConstraint.self)?.setActive(true) }
    }

    @ObjCClassMethod("deactivateConstraints:")
    static func deactivate(_ constraints: NSObject?) {
        for item in constraints?.as(NSArray.self)?.elements ?? [] { item.as(NSLayoutConstraint.self)?.setActive(false) }
    }

    /// The view that holds the constraint: the nearest common ancestor of
    /// its items.
    var holder: NSView? {
        let views = referencedItems.compactMap { $0.item.as(NSView.self) }
        guard var ancestor = views.first else { return nil }
        for view in views.dropFirst() {
            guard let shared = ancestor.ancestorShared(with: view) else { return nil }
            ancestor = shared
        }
        return ancestor
    }

    final var referencedItems: [(item: NSObject, attribute: Int)] {
        NSLayoutAnchor.referencedItems(firstItem, firstAttribute) + NSLayoutAnchor.referencedItems(secondItem, secondAttribute)
    }

    @ObjCMethod("isActive") func isActive() -> Bool { active }
    @ObjCMethod("setActive:")
    func setActive(_ value: Bool) {
        guard value != active else { return }
        active = value
        guard let holder else { return }
        if value { holder.addConstraint(self) } else { holder.removeConstraint(self) }
    }

    @ObjCMethod("firstItem") func constraintFirstItem() -> NSObject? { firstItem }
    @ObjCMethod("secondItem") func constraintSecondItem() -> NSObject? { secondItem }
    @ObjCMethod("firstAttribute") func constraintFirstAttribute() -> Int { NSLayoutAnchor.symbolicAttribute(firstAttribute) }
    @ObjCMethod("secondAttribute") func constraintSecondAttribute() -> Int { NSLayoutAnchor.symbolicAttribute(secondAttribute) }
    @ObjCMethod("relation") func constraintRelation() -> Int { relation }
    @ObjCMethod("multiplier") func constraintMultiplier() -> CGFloat { multiplier }
    /// Changes are made at once: there's no animation to go through.
    @ObjCMethod("animator") func animator() -> NSLayoutConstraint { self }
    @ObjCMethod("animations")
    final func animations() -> NSObject { animationOverrides ?? NSMutableDictionary.empty() }

    @ObjCMethod("setAnimations:")
    final func setAnimations(_ animations: NSObject?) {
        Self.setAssociation?(objcObject, Self.animationsKey, animations?.objcObject, 3)  // OBJC_ASSOCIATION_COPY_NONATOMIC.
    }

    @ObjCMethod("animationForKey:")
    final func animation(forKey key: String) -> NSObject? { animationOverrides?.object(forKey: key) }

    @ObjCMethod("constant") func constraintConstant() -> CGFloat { constant }
    @ObjCMethod("setConstant:")
    func setConstant(_ value: CGFloat) {
        guard constant != value else { return }
        constant = value
        if let holder {
            holder.setNeedsLayout(true)
            // A nested constraint can change a window's fitting size.
            // NSWindow remeasures it when the content view needs layout.
            holder.window?.contentView?.setNeedsLayout(true)
        }
        (firstItem?.as(NSView.self))?.superview?.setNeedsLayout(true)
    }
    @ObjCMethod("priority") func constraintPriority() -> Float { priority }
    @ObjCMethod("setPriority:") func setPriority(_ value: Float) { priority = value }
    @ObjCMethod("identifier") func constraintIdentifier() -> String? { identifier }
    @ObjCMethod("setIdentifier:") func setIdentifier(_ value: String?) { identifier = value }
    @ObjCMethod("shouldBeArchived") func constraintShouldBeArchived() -> Bool { shouldBeArchived }
    @ObjCMethod("setShouldBeArchived:") func setShouldBeArchived(_ value: Bool) { shouldBeArchived = value }
    @ObjCMethod("firstAnchor") func firstAnchor() -> NSLayoutAnchor? { firstItem.map { NSLayoutAnchor.make($0, firstAttribute) } }
    @ObjCMethod("secondAnchor") func secondAnchor() -> NSLayoutAnchor? { secondItem.map { NSLayoutAnchor.make($0, secondAttribute) } }
}

/// A view's edge, center or size, which makes constraints to another's.
/// NSLayoutGuide: a rectangle in its owning view that constraints can use
/// in place of a view. Constraints on a guide stand for its owning view's
/// here (see Layout), which is what a safe area or layout margins guide
/// is when nothing covers the view.
@ObjCClass("NSLayoutGuide")
open class NSLayoutGuide: NSObject {
    /// Not retained: the view owns its guides.
    var owningViewObject: UnsafeMutableRawPointer?
    var identifier = ""

    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCMethod("initWithCoder:")
    public required init(coder: NSObject?) {
        super.init()
        guard let coder else { return }
        let decoded = Coder(coder: coder)
        identifier = decoded.string("NSIdentifier") ?? ""
        owningViewObject = decoded.object("NSOwningView")?.objcObject
    }

    var owningView: NSView? { owningViewObject.map(NSView.wrap) }

    @ObjCMethod("owningView") func guideOwningView() -> NSView? { owningView }
    @ObjCMethod("setOwningView:") func setOwningView(_ view: NSView?) { owningViewObject = view?.objcObject }
    @ObjCMethod("identifier") func guideIdentifier() -> String { identifier }
    @ObjCMethod("setIdentifier:") func setIdentifier(_ value: String?) { identifier = value ?? "" }
    @ObjCMethod("frame") func frame() -> CGRect { owningView?.bounds ?? .zero }
    @ObjCMethod("hasAmbiguousLayout") func hasAmbiguousLayout() -> Bool { false }

    @ObjCMethod("leadingAnchor") func leadingAnchor() -> NSLayoutAnchor { NSLayoutAnchor.make(self, 5) }
    @ObjCMethod("trailingAnchor") func trailingAnchor() -> NSLayoutAnchor { NSLayoutAnchor.make(self, 6) }
    @ObjCMethod("leftAnchor") func leftAnchor() -> NSLayoutAnchor { NSLayoutAnchor.make(self, 1) }
    @ObjCMethod("rightAnchor") func rightAnchor() -> NSLayoutAnchor { NSLayoutAnchor.make(self, 2) }
    @ObjCMethod("topAnchor") func topAnchor() -> NSLayoutAnchor { NSLayoutAnchor.make(self, 3) }
    @ObjCMethod("bottomAnchor") func bottomAnchor() -> NSLayoutAnchor { NSLayoutAnchor.make(self, 4) }
    @ObjCMethod("widthAnchor") func widthAnchor() -> NSLayoutAnchor { NSLayoutAnchor.make(self, 7) }
    @ObjCMethod("heightAnchor") func heightAnchor() -> NSLayoutAnchor { NSLayoutAnchor.make(self, 8) }
    @ObjCMethod("centerXAnchor") func centerXAnchor() -> NSLayoutAnchor { NSLayoutAnchor.make(self, 9) }
    @ObjCMethod("centerYAnchor") func centerYAnchor() -> NSLayoutAnchor { NSLayoutAnchor.make(self, 10) }
}

// Named anchors carry independent variables in an item's layout. Negative
// identifiers distinguish them from the public NSLayoutAttribute values.
private struct NamedLayoutAttribute: Equatable, @unchecked Sendable {
    let name: String
    // Objective-C class objects have process lifetime.
    let receiver: ObjCClass
    let symbolic: Int
    private static let attributes = Mutex<[Self]>([])

    static func at(_ identifier: Int) -> Self? {
        guard identifier < 0 else { return nil }
        return attributes.withLock { entries in
            guard identifier >= -entries.count else { return nil }
            return entries[-identifier - 1]
        }
    }

    static func identifier(for attribute: Self) -> Int {
        attributes.withLock { entries in
            if let index = entries.firstIndex(of: attribute) { return -index - 1 }
            entries.append(attribute)
            return -entries.count
        }
    }
}

@ObjCClass("NSLayoutAnchor")
open class NSLayoutAnchor: NSObject {
    // The pair of operands lives in the item slot for a difference anchor.
    fileprivate static let dimensionDifference = Int.min
    var item: NSObject?
    var attribute = 0

    @ObjCMethod("init")
    public required override init() { super.init() }

    static func make(_ item: NSObject, _ attribute: Int) -> NSLayoutAnchor {
        if let named = NamedLayoutAttribute.at(attribute),
           let anchor = makeNamed(named.receiver, item: item, attribute: attribute) { return anchor }
        let anchor: NSLayoutAnchor
        switch attribute {
        case 7, 8, dimensionDifference: anchor = NSLayoutDimension()
        case 3, 4, 10, 11, 12, 15, 16, 20: anchor = NSLayoutYAxisAnchor()
        default: anchor = NSLayoutXAxisAnchor()
        }
        (anchor.item, anchor.attribute) = (item, attribute)
        return anchor
    }

    fileprivate static func symbolicAttribute(_ attribute: Int) -> Int {
        if attribute == dimensionDifference { return 0 }
        return NamedLayoutAttribute.at(attribute)?.symbolic ?? attribute
    }

    fileprivate static func differenceOperands(_ item: NSObject, _ attribute: Int) -> (NSLayoutDimension, NSLayoutDimension)? {
        guard attribute == dimensionDifference, let elements = item.as(NSArray.self)?.elements, elements.count == 2,
              let first = elements[0].as(NSLayoutDimension.self), let second = elements[1].as(NSLayoutDimension.self) else { return nil }
        return (first, second)
    }

    fileprivate static func referencedItems(_ item: NSObject?, _ attribute: Int) -> [(item: NSObject, attribute: Int)] {
        guard let item else { return [] }
        guard let (first, second) = differenceOperands(item, attribute) else { return [(item, attribute)] }
        return referencedItems(first.item, first.attribute) + referencedItems(second.item, second.attribute)
    }

    private static func makeNamed(_ cls: ObjCClass, item: NSObject, attribute: Int) -> NSLayoutAnchor? {
        guard let allocated = Send.object(cls.pointer, "alloc"),
              let initialized = Send.object(allocated, "init"),
              let anchor = NSObject(objcObject: initialized, ownership: .adopt).as(NSLayoutAnchor.self) else { return nil }
        (anchor.item, anchor.attribute) = (item, attribute)
        return anchor
    }

    @ObjCClassMethod("anchorNamed:inItem:")
    static func named(_ cls: ObjCClass, name: String?, item: NSObject?) -> NSLayoutAnchor? {
        named(cls, name: name, item: item, symbolicAttribute: 0)
    }

    @ObjCClassMethod("anchorNamed:inItem:symbolicAttribute:")
    static func named(_ cls: ObjCClass, name: String?, item: NSObject?, symbolicAttribute: Int) -> NSLayoutAnchor? {
        guard let name, let item else { return nil }
        let attribute = NamedLayoutAttribute(name: name, receiver: cls, symbolic: symbolicAttribute)
        return makeNamed(cls, item: item, attribute: NamedLayoutAttribute.identifier(for: attribute))
    }

    func constraint(_ relation: Int, _ other: NSLayoutAnchor?, multiplier: CGFloat = 1, constant: CGFloat = 0) -> NSLayoutConstraint {
        NSLayoutConstraint(item: item, attribute: attribute, relation: relation, to: other?.item, attribute: other?.attribute ?? 0,
                           multiplier: multiplier, constant: constant)
    }

    @ObjCMethod("item") func anchorItem() -> NSObject? { item }
    @ObjCMethod("name") final func anchorName() -> String? { NamedLayoutAttribute.at(attribute)?.name }
    @ObjCMethod("constraintEqualToAnchor:") func equal(to other: NSLayoutAnchor?) -> NSLayoutConstraint { constraint(0, other) }
    @ObjCMethod("constraintEqualToAnchor:constant:")
    func equal(to other: NSLayoutAnchor?, constant: CGFloat) -> NSLayoutConstraint { constraint(0, other, constant: constant) }
    @ObjCMethod("constraintGreaterThanOrEqualToAnchor:") func greater(than other: NSLayoutAnchor?) -> NSLayoutConstraint { constraint(1, other) }
    @ObjCMethod("constraintGreaterThanOrEqualToAnchor:constant:")
    func greater(than other: NSLayoutAnchor?, constant: CGFloat) -> NSLayoutConstraint { constraint(1, other, constant: constant) }
    @ObjCMethod("constraintLessThanOrEqualToAnchor:") func less(than other: NSLayoutAnchor?) -> NSLayoutConstraint { constraint(-1, other) }
    @ObjCMethod("constraintLessThanOrEqualToAnchor:constant:")
    func less(than other: NSLayoutAnchor?, constant: CGFloat) -> NSLayoutConstraint { constraint(-1, other, constant: constant) }
    @ObjCMethod("constraintEqualToConstant:") func equal(toConstant constant: CGFloat) -> NSLayoutConstraint { constraint(0, nil, constant: constant) }
    @ObjCMethod("constraintGreaterThanOrEqualToConstant:")
    func greater(thanConstant constant: CGFloat) -> NSLayoutConstraint { constraint(1, nil, constant: constant) }
    @ObjCMethod("constraintLessThanOrEqualToConstant:")
    func less(thanConstant constant: CGFloat) -> NSLayoutConstraint { constraint(-1, nil, constant: constant) }
    @ObjCMethod("constraintEqualToAnchor:multiplier:")
    func equal(to other: NSLayoutAnchor?, multiplier: CGFloat) -> NSLayoutConstraint { constraint(0, other, multiplier: multiplier) }
    @ObjCMethod("constraintEqualToAnchor:multiplier:constant:")
    func equal(to other: NSLayoutAnchor?, multiplier: CGFloat, constant: CGFloat) -> NSLayoutConstraint {
        constraint(0, other, multiplier: multiplier, constant: constant)
    }
}

/// The standard spacing between sibling views, in points, which the
/// system spacing constraints multiply.
private let systemSpacing: CGFloat = 8

@ObjCClass("NSLayoutXAxisAnchor")
open class NSLayoutXAxisAnchor: NSLayoutAnchor {
    @ObjCMethod("constraintEqualToSystemSpacingAfterAnchor:multiplier:")
    func equal(toSystemSpacingAfter other: NSLayoutAnchor?, multiplier: CGFloat) -> NSLayoutConstraint {
        constraint(0, other, constant: systemSpacing * multiplier)
    }
    @ObjCMethod("constraintGreaterThanOrEqualToSystemSpacingAfterAnchor:multiplier:")
    func greater(thanSystemSpacingAfter other: NSLayoutAnchor?, multiplier: CGFloat) -> NSLayoutConstraint {
        constraint(1, other, constant: systemSpacing * multiplier)
    }
    @ObjCMethod("constraintLessThanOrEqualToSystemSpacingAfterAnchor:multiplier:")
    func less(thanSystemSpacingAfter other: NSLayoutAnchor?, multiplier: CGFloat) -> NSLayoutConstraint {
        constraint(-1, other, constant: systemSpacing * multiplier)
    }
}

@ObjCClass("NSLayoutYAxisAnchor")
open class NSLayoutYAxisAnchor: NSLayoutAnchor {
    @ObjCMethod("constraintEqualToSystemSpacingBelowAnchor:multiplier:")
    func equal(toSystemSpacingBelow other: NSLayoutAnchor?, multiplier: CGFloat) -> NSLayoutConstraint {
        constraint(0, other, constant: systemSpacing * multiplier)
    }
    @ObjCMethod("constraintGreaterThanOrEqualToSystemSpacingBelowAnchor:multiplier:")
    func greater(thanSystemSpacingBelow other: NSLayoutAnchor?, multiplier: CGFloat) -> NSLayoutConstraint {
        constraint(1, other, constant: systemSpacing * multiplier)
    }
    @ObjCMethod("constraintLessThanOrEqualToSystemSpacingBelowAnchor:multiplier:")
    func less(thanSystemSpacingBelow other: NSLayoutAnchor?, multiplier: CGFloat) -> NSLayoutConstraint {
        constraint(-1, other, constant: systemSpacing * multiplier)
    }
}

@ObjCClass("NSLayoutDimension")
open class NSLayoutDimension: NSLayoutAnchor {
    @ObjCMethod("anchorBySubtractingDimension:")
    final func subtracting(_ other: NSLayoutDimension?) -> NSLayoutAnchor? {
        guard let other else { return nil }
        return Self.make(NSMutableArray.of([self, other]), Self.dimensionDifference)
    }
}

/// Lays out a window's view tree with the constraints of every view in it:
/// Cassowary solves over the frames of the views, in which views that
/// translate their autoresizing masks keep their frames, views placed by
/// constraints prefer their current frames weakly, and intrinsic sizes
/// count at each view's hugging and compression resistance priorities.
///
/// The tree is solved in parts: a view whose frame its superview sets (it
/// translates its mask, or nothing constrains it) and that no constraint
/// links across, from inside it to outside, heads a part solved on its own
/// with its size fixed, as each of a table's rows is. A part is solved
/// again only once something in it changed (a view needs layout or moved),
/// so a new row lays out only itself.
enum Layout {
    /// Counts changes; each view keeps the count at its last one.
    nonisolated(unsafe) static var stamp = 0
    nonisolated(unsafe) private static var solving = false
    nonisolated(unsafe) private static var placingFrames = false

    /// `view` changed in a way its part's layout depends on.
    static func changed(_ view: NSView) {
        stamp &+= 1
        view.layoutStamp = stamp
    }

    /// What a part's solve needs: the parts inside it it doesn't descend
    /// into, its constraints, and the views any constraint mentions.
    private struct Part {
        var leaves: Set<UnsafeMutableRawPointer> = []
        var constraints: [NSLayoutConstraint] = []
        var constrained: Set<UnsafeMutableRawPointer> = []
    }

    /// A view's frame in the tree's top view's coordinates, y downwards.
    private final class Box {
        let view: NSView
        let parent: Box?
        let rect: CGRect
        let left: LayoutVariable, top: LayoutVariable, width: LayoutVariable, height: LayoutVariable

        init(_ view: NSView, parent: Box?, rect: CGRect) {
            (self.view, self.parent, self.rect) = (view, parent, rect)
            (left, top, width, height) = (LayoutVariable(), LayoutVariable(), LayoutVariable(), LayoutVariable())
        }

        var l: LayoutExpression { LayoutExpression(left) }
        var t: LayoutExpression { LayoutExpression(top) }
        var w: LayoutExpression { LayoutExpression(width) }
        var h: LayoutExpression { LayoutExpression(height) }

        /// An attribute: NSLayoutAttribute's left 1, right 2, top 3, bottom
        /// 4, leading 5, trailing 6, width 7, height 8, center x 9, center y
        /// 10, last baseline 11, first baseline 12, margins 13 to 20.
        func attribute(_ attribute: Int) -> LayoutExpression? {
            switch attribute {
            case 1, 5: return l
            case 2, 6: return l + w
            case 3: return t
            case 4: return t + h
            // The baselines the view gives (text's, where it has some; its
            // top and bottom where it has none).
            case 12: return t + LayoutScalar(CGFloat(Send.double(view.objcObject, "firstBaselineOffsetFromTop")))
            case 11: return t + h + -LayoutScalar(CGFloat(Send.double(view.objcObject, "baselineOffsetFromBottom")))
            case 7: return w
            case 8: return h
            case 9: return l + w * 0.5
            case 10: return t + h * 0.5
            case 13, 17: return l + 8
            case 14, 18: return l + w + -8
            case 15: return t + 8
            case 16: return t + h + -8
            case 19: return l + w * 0.5
            case 20: return t + h * 0.5
            default: return nil
            }
        }
    }

    /// The tree's boxes, top first, each after its parent.
    private static func boxes(_ top: NSView, origin: CGRect, leaves: Set<UnsafeMutableRawPointer>) -> [Box] {
        var boxes: [Box] = []
        func visit(_ view: NSView, _ parent: Box?, _ rect: CGRect) {
            let box = Box(view, parent: parent, rect: rect)
            boxes.append(box)
            if parent != nil, leaves.contains(view.objcObject) { return }
            let flipped = view.flipped
            for subview in view.subviews {
                let frame = subview.frame
                let x = rect.minX + frame.minX - view.boundsOrigin.x
                let down = flipped ? frame.minY - view.boundsOrigin.y : view.frame.height - frame.maxY + view.boundsOrigin.y
                visit(subview, box, CGRect(x: x, y: rect.minY + down, width: frame.width, height: frame.height))
            }
        }
        visit(top, nil, origin)
        return boxes
    }

    /// Whether a split view or a stack view places the view, as one of its
    /// panes or arranged views: it keeps the frame its superview gives it,
    /// whatever constraints its own content has.
    private static func arrangedByContainer(_ view: NSView) -> Bool {
        if let split = view.superview as? NSSplitView { return split.panes.contains { $0 === view } }
        if let stack = view.superview as? NSStackView { return stack.views.contains { $0 === view } }
        if view.superview is SplitViewAccessoryPane { return true }
        return false
    }

    /// Solves the tree under `top`: with its size fixed, for fitting as
    /// small as its constraints allow, or, staying put, at its size unless
    /// required constraints need another, as a window's size holds.
    private static func solve(_ top: NSView, fitting: Bool, stayingPut: Bool = false, part given: Part? = nil) -> [Box]? {
        // Window sizing is a separate pass. Keep its lower-priority
        // preferences in a weaker tier so several rows hugging their
        // contents together cannot outweigh the window's stay-put size.
        func weight(_ priority: Float) -> Double {
            let strength = LayoutSolver.strength(priority)
            return stayingPut && priority < windowSizeStayPut ? strength / 1000 : strength
        }

        let boxes = boxes(top, origin: CGRect(origin: .zero, size: top.frame.size), leaves: given?.leaves ?? [])
        guard boxes.dropFirst().contains(where: { !$0.view.translatesAutoresizingMask }) || fitting else { return nil }
        var byView: [UnsafeMutableRawPointer: Box] = [:]
        for box in boxes { byView[box.view.objcObject] = box }
        let solver = LayoutSolver()
        var refused = 0
        func add(_ expression: LayoutExpression, _ relation: LayoutSolver.Relation, _ strength: Double) {
            if !solver.add(expression, relation, strength: strength) { refused += 1 }
        }
        let root = boxes[0]
        add(root.l, .equal, LayoutSolver.required)
        add(root.t, .equal, LayoutSolver.required)
        if fitting {
            add(root.w, .greaterOrEqual, LayoutSolver.required)
            add(root.h, .greaterOrEqual, LayoutSolver.required)
            add(root.w, .equal, weight(50))
            add(root.h, .equal, weight(50))
        } else if stayingPut {
            add(root.w, .greaterOrEqual, LayoutSolver.required)
            add(root.h, .greaterOrEqual, LayoutSolver.required)
            add(root.w + -LayoutScalar(root.rect.width), .equal, weight(windowSizeStayPut))
            add(root.h + -LayoutScalar(root.rect.height), .equal, weight(windowSizeStayPut))
        } else {
            add(root.w + -LayoutScalar(root.rect.width), .equal, LayoutSolver.required)
            add(root.h + -LayoutScalar(root.rect.height), .equal, LayoutSolver.required)
        }
        // The views constraints mention (a layout guide stands for its
        // owning view). AppKit's engine leaves the others alone: a view with
        // no constraints keeps the frame its code sets even when it doesn't
        // translate its autoresizing mask, as NetNewsWire's timeline cells do.
        let part = given ?? {
            var part = Part()
            for box in boxes {
                part.constraints += box.view.constraints
                for constraint in box.view.constraints {
                    for (item, _) in constraint.referencedItems {
                        part.constrained.insert(item.objcObject)
                        if !item.is(NSView.self), item.responds(to: "owningView"), let owner = Send.object(item.objcObject, "owningView") {
                            part.constrained.insert(owner)
                        }
                    }
                }
            }
            return part
        }()
        let constrained = part.constrained
        // Frames that autoresizing places stay, relative to the superview.
        for box in boxes.dropFirst() {
            guard let parent = box.parent else { continue }
            let view = box.view
            if view.translatesAutoresizingMask || !constrained.contains(view.objcObject) || arrangedByContainer(view) {
                // The autoresizing mask as constraints: as the superview's
                // size changes from what it is, the change is shared among
                // the flexible parts (margins and size) by their sizes, as
                // -resizeWithOldSuperviewSize: shares it.
                let mask = view.translatesAutoresizingMask ? view.autoresizingMask : 0
                let flipped = parent.view.flipped
                func axis(_ low: LayoutExpression, _ size: LayoutExpression, _ parentLow: LayoutExpression, _ parentSize: LayoutExpression,
                          offset: CGFloat, length: CGFloat, parentLength: CGFloat, flexible: (low: Bool, size: Bool, high: Bool)) {
                    let parts = [(flexible.low, offset), (flexible.size, length), (flexible.high, parentLength - offset - length)]
                    let count = parts.filter { $0.0 }.count
                    let total = parts.filter { $0.0 }.reduce(0) { $0 + max(0, $1.1) }
                    func share(_ index: Int) -> CGFloat {
                        guard parts[index].0 else { return 0 }
                        return total > 0 ? max(0, parts[index].1) / total : 1 / CGFloat(count)
                    }
                    let delta = parentSize + -LayoutScalar(parentLength)
                    add(low - parentLow - delta * LayoutScalar(share(0)) + -LayoutScalar(offset), .equal, LayoutSolver.required)
                    add(size - delta * LayoutScalar(share(1)) + -LayoutScalar(length), .equal, LayoutSolver.required)
                }
                axis(box.l, box.w, parent.l, parent.w, offset: box.rect.minX - parent.rect.minX, length: box.rect.width,
                     parentLength: parent.rect.width, flexible: (mask & 1 != 0, mask & 2 != 0, mask & 4 != 0))
                // y is downwards: the top margin is a flipped superview's
                // minimum y margin, an unflipped one's maximum.
                axis(box.t, box.h, parent.t, parent.h, offset: box.rect.minY - parent.rect.minY, length: box.rect.height,
                     parentLength: parent.rect.height,
                     flexible: (mask & (flipped ? 8 : 32) != 0, mask & 16 != 0, mask & (flipped ? 32 : 8) != 0))
                // A grid filling a constrained wrapper through its mask still
                // needs room for its cells. Only flexible axes can grow with
                // the wrapper. Leave fixed frame dimensions alone.
                if view is NSGridView, mask & 18 != 0, !view.hidden, constrained.contains(parent.view.objcObject) {
                    let size = Send.size(view.objcObject, "intrinsicContentSize")
                    if mask & 2 != 0, size.width >= 0 {
                        add(box.w + -LayoutScalar(size.width), .greaterOrEqual, weight(view.compressionResistance[0]))
                    }
                    if mask & 16 != 0, size.height >= 0 {
                        add(box.h + -LayoutScalar(size.height), .greaterOrEqual, weight(view.compressionResistance[1]))
                    }
                }
                continue
            }
            add(box.w, .greaterOrEqual, LayoutSolver.required)
            add(box.h, .greaterOrEqual, LayoutSolver.required)
            // A child controller can request a size after measuring its
            // content. Required constraints still take precedence.
            if let preferred = view.owningController?.preferredContentSize {
                if preferred.width > 0, preferred.width.isFinite {
                    add(box.w + -LayoutScalar(preferred.width), .equal, weight(750))
                }
                if preferred.height > 0, preferred.height.isFinite {
                    add(box.h + -LayoutScalar(preferred.height), .equal, weight(750))
                }
            }
            // The stack lays out its own children. Its fitting size supplies
            // the arranged views' preferred dimensions to the outer solver.
            let intrinsic: CGSize
            if let stack = view as? NSStackView, !stack.views.isEmpty {
                intrinsic = Send.size(view.objcObject, "fittingSize")
            } else {
                intrinsic = Send.size(view.objcObject, "intrinsicContentSize")
            }
            if Trace.enabled { Trace.log("layout: \(view.describedByObject() ?? "?") intrinsic \(intrinsic.width)×\(intrinsic.height)") }
            if intrinsic.width >= 0, view.isHorizontalContentSizeConstraintActive() {
                add(box.w + -LayoutScalar(intrinsic.width), .greaterOrEqual, weight(view.compressionResistance[0]))
                add(box.w + -LayoutScalar(intrinsic.width), .lessOrEqual, weight(view.hugging[0]))
            }
            if intrinsic.height >= 0, view.isVerticalContentSizeConstraintActive() {
                add(box.h + -LayoutScalar(intrinsic.height), .greaterOrEqual, weight(view.compressionResistance[1]))
                add(box.h + -LayoutScalar(intrinsic.height), .lessOrEqual, weight(view.hugging[1]))
            }
        }
        // The views' constraints.
        do {
            var namedVariables: [UnsafeMutableRawPointer: [Int: LayoutVariable]] = [:]
            for constraint in part.constraints {
                func expression(_ item: NSObject?, _ attribute: Int) -> LayoutExpression? {
                    guard let item else { return attribute == 0 ? LayoutExpression() : nil }
                    if let (first, second) = NSLayoutAnchor.differenceOperands(item, attribute) {
                        guard let minuend = expression(first.item, first.attribute),
                              let subtrahend = expression(second.item, second.attribute) else { return nil }
                        return minuend - subtrahend
                    }
                    var target = byView[item.objcObject]
                    // A layout guide stands for its owning view.
                    if target == nil, !item.is(NSView.self), item.responds(to: "owningView"),
                       let owner = Send.object(item.objcObject, "owningView") { target = byView[owner] }
                    if target != nil, NamedLayoutAttribute.at(attribute) != nil {
                        if let variable = namedVariables[item.objcObject]?[attribute] { return LayoutExpression(variable) }
                        let variable = LayoutVariable()
                        namedVariables[item.objcObject, default: [:]][attribute] = variable
                        return LayoutExpression(variable)
                    }
                    return target?.attribute(attribute)
                }
                guard let first = expression(constraint.firstItem, constraint.firstAttribute) else { continue }
                guard let second = constraint.secondItem == nil ? LayoutExpression()
                        : expression(constraint.secondItem, constraint.secondAttribute) else { continue }
                let relation: LayoutSolver.Relation = constraint.relation < 0 ? .lessOrEqual : constraint.relation > 0 ? .greaterOrEqual : .equal
                if Trace.enabled {
                    Trace.log("layout: \(constraint.firstItem?.describedByObject() ?? "nil").\(constraint.firstAttribute) \(constraint.relation) "
                              + "\(constraint.secondItem?.describedByObject() ?? "nil").\(constraint.secondAttribute) × \(constraint.multiplier) + \(constraint.constant) @\(constraint.priority)")
                }
                add(first - (second * LayoutScalar(constraint.multiplier) + LayoutScalar(constraint.constant)), relation, weight(constraint.priority))
            }
        }
        // Where nothing else decides, frames stay as they are.
        for box in boxes.dropFirst() where !box.view.translatesAutoresizingMask {
            add(box.l + -LayoutScalar(box.rect.minX), .equal, 1)
            add(box.t + -LayoutScalar(box.rect.minY), .equal, 1)
            add(box.w + -LayoutScalar(box.rect.width), .equal, 1)
            add(box.h + -LayoutScalar(box.rect.height), .equal, 1)
        }
        if refused > 0 { Trace.log("layout: \(refused) constraints of \(top.describedByObject() ?? "a view") can't be satisfied") }
        solver.updateVariables()
        return boxes
    }

    /// Lays out the tree `view` is in: the parts of it that changed.
    static func apply(_ view: NSView) {
        guard !solving else { return }
        var top = view
        while let superview = top.superview { top = superview }
        guard top.layoutSolvedStamp != stamp || stamp == 0 else { return }
        solving = true
        defer { solving = false }

        // The views in order, each after its superview, with where its
        // subviews end.
        var views: [NSView] = [], parents: [Int] = [], ends: [Int] = []
        var indexes: [UnsafeMutableRawPointer: Int] = [:]
        func visit(_ view: NSView, _ parent: Int) {
            let index = views.count
            views.append(view)
            parents.append(parent)
            ends.append(0)
            indexes[view.objcObject] = index
            for subview in view.subviews { visit(subview, index) }
            ends[index] = views.count
        }
        visit(top, -1)
        let count = views.count

        // The constraints, with the views they mention; a view a
        // constraint links across can't head a part.
        var crossed = [Bool](repeating: false, count: count)
        var constrained: Set<UnsafeMutableRawPointer> = []
        var links: [(constraint: NSLayoutConstraint, common: Int)] = []
        for view in views {
            for constraint in view.constraints {
                var items: [Int] = []
                for (item, attribute) in constraint.referencedItems {
                    var object = item.objcObject
                    constrained.insert(object)
                    if indexes[object] == nil, !item.is(NSView.self), item.responds(to: "owningView"), let owner = Send.object(object, "owningView") {
                        constrained.insert(owner)
                        object = owner
                    }
                    if let index = indexes[object] {
                        items.append(index)
                        // A named variable can connect constraints on both
                        // sides of the item that owns it.
                        if NamedLayoutAttribute.at(attribute) != nil { crossed[index] = true }
                    }
                }
                guard let low = items.min(), let high = items.max() else { continue }
                var common = low
                for item in items {
                    var index = item
                    while index >= 0, !(index <= low && ends[index] > high) {
                        crossed[index] = true
                        index = parents[index]
                    }
                    common = index
                }
                links.append((constraint, max(common, 0)))
            }
        }

        // The parts: the top view's, and those of views placed by their
        // superviews that no constraint crosses; each view in its part.
        var heads = [Bool](repeating: false, count: count)
        heads[0] = true
        for index in 1..<count where !crossed[index] && ends[index] - index > 1 {
            let view = views[index]
            if view.translatesAutoresizingMask || !constrained.contains(view.objcObject) || arrangedByContainer(view) { heads[index] = true }
        }
        var partOf = [Int](repeating: 0, count: count)
        var members: [Int: [Int]] = [:]
        var parts: [Int: Part] = [:]
        for index in 0..<count {
            partOf[index] = heads[index] ? index : partOf[parents[index]]
            members[partOf[index], default: []].append(index)
            if heads[index] {
                parts[index] = Part(constrained: constrained)
                if index > 0 { parts[partOf[parents[index]]]?.leaves.insert(views[index].objcObject) }
            }
        }
        for link in links {
            let part = heads[link.common] ? link.common : partOf[link.common]
            parts[part]?.constraints.append(link.constraint)
        }

        // Outer parts first: their solves place the views heading inner ones.
        for head in 0..<count where heads[head] {
            let view = views[head]
            let changed = members[head]?.contains { views[$0].layoutStamp > view.layoutSolvedStamp } ?? false
            guard changed || view.layoutSolvedStamp == 0, let part = parts[head] else { continue }
            if let boxes = solve(view, fitting: false, part: part) {
                placingFrames = true
                defer { placingFrames = false }
                for box in boxes.dropFirst() where !box.view.translatesAutoresizingMask {
                    guard let parent = box.parent else { continue }
                    let superview = parent.view
                    let x = box.left.value - parent.left.value + superview.boundsOrigin.x
                    let down = box.top.value - parent.top.value
                    let height = box.height.value
                    let y = superview.flipped ? down + superview.boundsOrigin.y : parent.height.value - down - height + superview.boundsOrigin.y
                    let frame = CGRect(x: x.rounded(), y: y.rounded(), width: max(0, box.width.value.rounded()), height: max(0, height.rounded()))
                    if frame != box.view.frame { Send.void(box.view.objcObject, "setFrame:", rect: frame) }
                }
            }
            view.layoutSolvedStamp = max(stamp, 1)
        }
        top.layoutSolvedStamp = stamp
    }

    /// NSLayoutPriorityWindowSizeStayPut: how strongly a window keeps its
    /// size against its content's constraints.
    static let windowSizeStayPut: Float = 500

    /// The size a window's root view takes from its subviews' constraints:
    /// its own, unless constraints required of it need another. Nil when
    /// that's the size it has, or no constraints place its subviews.
    static func sizeFromConstraints(_ view: NSView) -> CGSize? {
        // The views placed can be the content view's, in a window that shows
        // the menu bar over it: solve looks for them all the way down.
        guard !solving else { return nil }
        solving = true
        defer { solving = false }
        guard let boxes = solve(view, fitting: false, stayingPut: true) else { return nil }
        let size = CGSize(width: boxes[0].width.value.rounded(), height: boxes[0].height.value.rounded())
        return size == view.frame.size ? nil : size
    }

    /// The size a view needs: its intrinsic size, or the smallest its
    /// subviews' constraints allow.
    static func fittingSize(_ view: NSView) -> CGSize {
        let intrinsic = Send.size(view.objcObject, "intrinsicContentSize")
        if intrinsic.width > 0, intrinsic.height > 0,
           view.isHorizontalContentSizeConstraintActive(), view.isVerticalContentSizeConstraintActive() { return intrinsic }
        // Once the solver has finished, setFrame: callbacks can measure a
        // row template. Keep recursive fitting disabled inside that solve.
        guard !solving || placingFrames,
              view.subviews.contains(where: { !$0.translatesAutoresizingMask }) else { return view.frame.size }
        let wasSolving = solving, wasPlacing = placingFrames
        solving = true
        placingFrames = false
        defer {
            solving = wasSolving
            placingFrames = wasPlacing
        }
        guard let boxes = solve(view, fitting: true) else { return view.frame.size }
        return CGSize(width: boxes[0].width.value.rounded(.up), height: boxes[0].height.value.rounded(.up))
    }
}

extension Send {
    static func size(_ receiver: Object, _ selector: String) -> CGSize {
        typealias F = @convention(c) (Object, Selector) -> CGSize
        return unsafeBitCast(ObjCRuntime.msgSend(returning: CGSize.self), to: F.self)(receiver, ObjCRuntime.selector(selector))
    }
}

import AppKit
import Foundation

// Auto Layout. The frames below were read back from the system's own AppKit
// with the same constraints (macOS 27.0.1); the rest follows the documentation.

private final class Intrinsic: NSView {
    override var intrinsicContentSize: NSSize { NSSize(width: 60, height: 20) }
}

private func pinned() -> (root: NSView, make: () -> NSView) {
    let root = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
    return (root, { let view = NSView(); view.translatesAutoresizingMaskIntoConstraints = false; root.addSubview(view); return view })
}

func runLayoutTests() {
    // Visual format and anchors.
    let (root, make) = pinned()
    let a = make(), b = make(), c = make()
    NSLayoutConstraint.activate(NSLayoutConstraint.constraints(withVisualFormat: "H:|-10-[a(100)]-[b]-20-|", options: [], metrics: nil, views: ["a": a, "b": b]))
    NSLayoutConstraint.activate(NSLayoutConstraint.constraints(withVisualFormat: "V:|-[a(50)]", options: [], metrics: nil, views: ["a": a]))
    NSLayoutConstraint.activate([b.topAnchor.constraint(equalTo: a.topAnchor), b.heightAnchor.constraint(equalTo: a.heightAnchor, multiplier: 2, constant: 1)])
    NSLayoutConstraint.activate([c.centerXAnchor.constraint(equalTo: root.centerXAnchor), c.centerYAnchor.constraint(equalTo: root.centerYAnchor),
                                 c.widthAnchor.constraint(equalToConstant: 50), c.heightAnchor.constraint(equalToConstant: 30)])
    check(root.needsLayout, "adding constraints marks the tree for layout")
    root.layoutSubtreeIfNeeded()
    check(a.frame == NSRect(x: 10, y: 230, width: 100, height: 50), "visual format places a from the top left (y up)")
    check(b.frame == NSRect(x: 118, y: 179, width: 262, height: 101), "b follows a by the standard 8, its right edge 20 in, 2 a's height plus 1")
    check(c.frame == NSRect(x: 175, y: 135, width: 50, height: 30), "centered view")
    check(!root.needsLayout, "layout clears the mark")
    check(root.constraints.count == 8 && a.constraints.count == 2, "constraints are held by the nearest view that holds all their items")
    check(a.leadingAnchor === a.leadingAnchor, "a view's anchors are the same objects")

    // Defaults.
    let plain = NSView()
    check(plain.intrinsicContentSize == NSSize(width: -1, height: -1), "no intrinsic size by default")
    check(plain.contentHuggingPriority(for: .horizontal).rawValue == 250 && plain.contentHuggingPriority(for: .vertical).rawValue == 250, "hugging 250")
    check(plain.contentCompressionResistancePriority(for: .horizontal).rawValue == 750 && plain.contentCompressionResistancePriority(for: .vertical).rawValue == 750, "compression resistance 750")
    check(plain.fittingSize == .zero, "a view with nothing in it fits zero")
    plain.setContentHuggingPriority(NSLayoutConstraint.Priority(300), for: .vertical)
    check(plain.contentHuggingPriority(for: .vertical).rawValue == 300 && plain.contentHuggingPriority(for: .horizontal).rawValue == 250, "priorities are set per orientation")

    // The fitting size of a view whose content is constrained.
    let box = NSView(); let inner = NSView(); box.addSubview(inner); inner.translatesAutoresizingMaskIntoConstraints = false
    NSLayoutConstraint.activate(NSLayoutConstraint.constraints(withVisualFormat: "H:|-5-[f(40)]-7-|", options: [], metrics: nil, views: ["f": inner])
                                + NSLayoutConstraint.constraints(withVisualFormat: "V:|-[f(20)]-|", options: [], metrics: nil, views: ["f": inner]))
    check(box.fittingSize == NSSize(width: 52, height: 60), "the fitting size adds the margins to the content")

    // A constraint's parts.
    let g = NSLayoutConstraint(item: a, attribute: .width, relatedBy: .lessThanOrEqual, toItem: nil, attribute: .notAnAttribute, multiplier: 1, constant: 5)
    check(g.priority.rawValue == 1000 && !g.isActive && g.firstAttribute == .width && g.secondAttribute == .notAnAttribute, "a constraint starts inactive and required")
    check(g.relation == .lessThanOrEqual && g.firstItem === a && g.secondItem == nil && g.constant == 5 && g.multiplier == 1, "with its parts")
    g.isActive = true
    check(g.isActive && a.constraints.contains { $0 === g }, "activating adds it to the view that holds it")
    g.isActive = false
    check(!a.constraints.contains { $0 === g }, "and deactivating takes it out")
    let wide = b.widthAnchor.constraint(equalTo: a.widthAnchor, multiplier: 0.5)
    check(wide.multiplier == 0.5 && wide.firstAnchor === wide.firstAnchor && wide.secondAnchor != nil, "an anchor constraint keeps its multiplier and anchors")
    check(NSLayoutConstraint.constraints(withVisualFormat: "H:|-[a(>=20,<=40)]", options: [], metrics: nil, views: ["a": a]).map { [$0.firstAttribute.rawValue, $0.relation.rawValue, Int($0.constant)] }
          == [[5, 0, 20], [7, 1, 20], [7, -1, 40]], "visual format predicates become one constraint each")
    check(NSLayoutConstraint.constraints(withVisualFormat: "H:[a(w)]", options: [], metrics: ["w": 33], views: ["a": a]).first?.constant == 33, "metrics give the numbers")
    let aligned = NSLayoutConstraint.constraints(withVisualFormat: "H:[a]-[b]", options: .alignAllTop, metrics: nil, views: ["a": a, "b": b])
    check(aligned.count == 2 && aligned[1].firstAttribute == .top, "alignment options add a constraint between the views")

    // Intrinsic size, hugging and priorities.
    let r = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: 100))
    let i = Intrinsic(); i.translatesAutoresizingMaskIntoConstraints = false; r.addSubview(i)
    NSLayoutConstraint.activate([i.leadingAnchor.constraint(equalTo: r.leadingAnchor), i.topAnchor.constraint(equalTo: r.topAnchor)])
    r.layoutSubtreeIfNeeded()
    check(i.frame == NSRect(x: 0, y: 80, width: 60, height: 20), "a view takes its intrinsic size")
    let trailing = i.trailingAnchor.constraint(equalTo: r.trailingAnchor); trailing.isActive = true
    r.layoutSubtreeIfNeeded()
    check(i.frame.width == 300, "a required constraint beats hugging")
    trailing.priority = NSLayoutConstraint.Priority(100)
    r.layoutSubtreeIfNeeded()
    check(i.frame.width == 60, "a weaker one than the hugging priority does not")

    let p = NSView(frame: NSRect(x: 0, y: 0, width: 100, height: 100)); let q = NSView(); q.translatesAutoresizingMaskIntoConstraints = false; p.addSubview(q)
    let w1 = q.widthAnchor.constraint(equalToConstant: 30); w1.priority = NSLayoutConstraint.Priority(900)
    let w2 = q.widthAnchor.constraint(equalToConstant: 60); w2.priority = NSLayoutConstraint.Priority(800)
    NSLayoutConstraint.activate([w1, w2, q.leadingAnchor.constraint(equalTo: p.leadingAnchor)])
    p.layoutSubtreeIfNeeded()
    check(q.frame == NSRect(x: 0, y: 0, width: 30, height: 0), "of two conflicting constraints the higher priority wins")
    w1.constant = 40
    check(p.needsLayout, "changing a constant marks for layout")
    p.layoutSubtreeIfNeeded()
    check(q.frame.width == 40, "and the new constant is used")

    // Layout guides.
    let guide = NSLayoutGuide()
    let follower = NSView(); follower.translatesAutoresizingMaskIntoConstraints = false; p.addSubview(follower)
    p.addLayoutGuide(guide)
    check(guide.owningView === p && p.layoutGuides.count == 1 && guide.frame == .zero, "a guide belongs to its view and starts empty")
    NSLayoutConstraint.activate([guide.leadingAnchor.constraint(equalTo: p.leadingAnchor, constant: 10), guide.widthAnchor.constraint(equalToConstant: 20),
                                 guide.topAnchor.constraint(equalTo: p.topAnchor, constant: 5), guide.heightAnchor.constraint(equalToConstant: 15),
                                 follower.leadingAnchor.constraint(equalTo: guide.trailingAnchor)])
    p.layoutSubtreeIfNeeded()
    check(guide.frame == NSRect(x: 10, y: 80, width: 20, height: 15), "a guide is laid out by constraints")
    check(follower.frame.minX == 30, "and a view can follow it")
    p.removeLayoutGuide(guide)
    check(guide.owningView == nil && p.layoutGuides.isEmpty, "a removed guide has no owner")

    // A difference of anchors.
    let m = NSView(frame: NSRect(x: 0, y: 0, width: 100, height: 100)); let n = NSView(); n.translatesAutoresizingMaskIntoConstraints = false; m.addSubview(n)
    let span = n.leadingAnchor.anchorWithOffset(to: n.trailingAnchor)
    NSLayoutConstraint.activate([n.leadingAnchor.constraint(equalTo: m.leadingAnchor, constant: 10), n.trailingAnchor.constraint(equalTo: m.trailingAnchor, constant: -10),
                                 n.topAnchor.constraint(equalTo: m.topAnchor), n.heightAnchor.constraint(equalToConstant: 10),
                                 span.constraint(equalToConstant: 80)])
    m.layoutSubtreeIfNeeded()
    check(n.frame == NSRect(x: 10, y: 90, width: 80, height: 10), "a dimension made from two anchors is constrained like any other")

    // Views the constraints leave alone keep their frames, and a constrained
    // view follows its superview's size.
    let mixed = NSView(frame: NSRect(x: 0, y: 0, width: 200, height: 200))
    let free = NSView(frame: NSRect(x: 5, y: 6, width: 7, height: 8)); mixed.addSubview(free)
    let held = NSView(); held.translatesAutoresizingMaskIntoConstraints = false; mixed.addSubview(held)
    NSLayoutConstraint.activate([held.leadingAnchor.constraint(equalTo: mixed.leadingAnchor), held.trailingAnchor.constraint(equalTo: mixed.trailingAnchor),
                                 held.heightAnchor.constraint(equalToConstant: 10), held.bottomAnchor.constraint(equalTo: mixed.bottomAnchor)])
    mixed.layoutSubtreeIfNeeded()
    check(free.frame == NSRect(x: 5, y: 6, width: 7, height: 8) && held.frame == NSRect(x: 0, y: 0, width: 200, height: 10), "a view with the mask keeps its frame")
    mixed.setFrameSize(NSSize(width: 300, height: 200))
    check(mixed.needsLayout, "resizing a view that holds constraints marks it")
    mixed.layoutSubtreeIfNeeded()
    check(held.frame.width == 300, "constrained views follow")
    check(held.constraintsAffectingLayout(for: .horizontal).count == 2 && held.constraintsAffectingLayout(for: .vertical).count == 2, "constraints affecting layout by direction")

    // Alignment rectangles.
    check(plain.alignmentRect(forFrame: NSRect(x: 1, y: 2, width: 3, height: 4)) == NSRect(x: 1, y: 2, width: 3, height: 4)
          && plain.frame(forAlignmentRect: NSRect(x: 1, y: 2, width: 3, height: 4)) == NSRect(x: 1, y: 2, width: 3, height: 4), "no insets by default")
}

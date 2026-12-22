import AppKitPrivate
import CPerryGeometry
import PerryObjCInterop

// Auto Layout's visual format language, which
// +constraintsWithVisualFormat:options:metrics:views: reads. AppKitPrivate
// parses the format into constraints that name their views; this maps the
// names to the caller's views and makes the NSLayoutConstraints.

extension NSLayoutConstraint {
    static func visualFormatConstraints(_ format: String, options: UInt, metrics: NSObject?, views: NSObject?) -> [NSLayoutConstraint] {
        let viewTable = Nibs.strings(views)
        let metricTable = Nibs.strings(metrics).mapValues { NSNumber($0.objcObject).doubleValue() }
        let made: [VisualFormatConstraint]
        do {
            made = try AppKitPrivate.VisualFormat.constraints(format, alignment: options, metrics: metricTable,
                                                              known: { viewTable[$0] != nil })
        } catch let error as VisualFormatError {
            appKitWarning("layout: \(error.message)")
            return []
        } catch {
            return []
        }
        // "|" stands for the superview of the views the format names; all
        // of them share it, so the first one found answers.
        let named = made.lazy.flatMap { [$0.first, $0.second] }.compactMap { item -> NSObject? in
            if case .view(let name) = item { return viewTable[name] }
            return nil
        }
        let superview = named.first.flatMap { $0.as(NSView.self)?.superview }
        func object(_ item: VisualFormatItem?) -> NSObject? {
            switch item {
            case .superview: superview
            case .view(let name): viewTable[name]
            case nil: nil
            }
        }
        return made.map { abstract in
            let constraint = NSLayoutConstraint(item: object(abstract.first), attribute: abstract.firstAttribute,
                                                relation: abstract.relation, to: object(abstract.second),
                                                attribute: abstract.secondAttribute, multiplier: 1,
                                                constant: CGFloat(abstract.constant))
            constraint.priority = abstract.priority
            return constraint
        }
    }
}

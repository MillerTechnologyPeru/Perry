import CPerryCoreGraphics
import CPerryGeometry
import PerryObjCInterop
import Silica

// The path geometry is shared with the standalone CoreGraphics framework.

private func combine(_ path: Ref?, _ mask: Ref?,
                     _ operation: (Silica.Path, Silica.Path) -> Silica.Path) -> Ref? {
    guard let first = Paths.state(path)?.storage.path, let second = Paths.state(mask)?.storage.path else { return nil }
    return Paths.make(path: operation(first, second))
}

private func fillRule(_ evenOdd: Bool) -> Silica.FillRule { evenOdd ? .evenOdd : .winding }

@DarwinC("_CGPathCreateCopyByFlattening")
public func CGPathCreateCopyByFlattening(_ path: Ref?, _ threshold: CGFloat) -> Ref? {
    guard let path = Paths.state(path)?.storage.path else { return nil }
    return Paths.make(path: path.flattened(threshold: Double(threshold)))
}

@c(_CGPathCreateCopyByNormalizing)
public func CGPathCreateCopyByNormalizing(_ path: Ref?, _ evenOdd: Bool) -> Ref? {
    Paths.state(path).map { Paths.make(path: $0.storage.path.normalized(using: fillRule(evenOdd))) }
}

@c(_CGPathCreateCopyByUnioningPath)
public func CGPathCreateCopyByUnioningPath(_ path: Ref?, _ mask: Ref?, _ evenOdd: Bool) -> Ref? {
    combine(path, mask) { $0.union($1, using: fillRule(evenOdd)) }
}

@c(_CGPathCreateCopyByIntersectingPath)
public func CGPathCreateCopyByIntersectingPath(_ path: Ref?, _ mask: Ref?, _ evenOdd: Bool) -> Ref? {
    combine(path, mask) { $0.intersection($1, using: fillRule(evenOdd)) }
}

@c(_CGPathCreateCopyBySubtractingPath)
public func CGPathCreateCopyBySubtractingPath(_ path: Ref?, _ mask: Ref?, _ evenOdd: Bool) -> Ref? {
    combine(path, mask) { $0.subtracting($1, using: fillRule(evenOdd)) }
}

@c(_CGPathCreateCopyBySymmetricDifferenceOfPath)
public func CGPathCreateCopyBySymmetricDifferenceOfPath(_ path: Ref?, _ mask: Ref?, _ evenOdd: Bool) -> Ref? {
    combine(path, mask) { $0.symmetricDifference($1, using: fillRule(evenOdd)) }
}

@c(_CGPathCreateCopyOfLineByIntersectingPath)
public func CGPathCreateCopyOfLineByIntersectingPath(_ path: Ref?, _ mask: Ref?, _ evenOdd: Bool) -> Ref? {
    combine(path, mask) { $0.lineIntersection($1, using: fillRule(evenOdd)) }
}

@c(_CGPathCreateCopyOfLineBySubtractingPath)
public func CGPathCreateCopyOfLineBySubtractingPath(_ path: Ref?, _ mask: Ref?, _ evenOdd: Bool) -> Ref? {
    combine(path, mask) { $0.lineSubtraction($1, using: fillRule(evenOdd)) }
}

@c(_CGPathCreateSeparateComponents)
public func CGPathCreateSeparateComponents(_ path: Ref?, _ evenOdd: Bool) -> Ref? {
    guard let path = Paths.state(path)?.storage.path else { return nil }
    let components = path.componentsSeparated(using: fillRule(evenOdd)).map {
        NSObject(objCOwned: Paths.make(path: $0))
    }
    return NSMutableArray.of(components).objCOwnedReturnValue()
}

@c(_CGPathIntersectsPath)
public func CGPathIntersectsPath(_ path1: Ref?, _ path2: Ref?, _ evenOdd: Bool) -> Bool {
    guard let first = Paths.state(path1)?.storage.path, let second = Paths.state(path2)?.storage.path else { return false }
    return first.intersects(second, using: fillRule(evenOdd))
}

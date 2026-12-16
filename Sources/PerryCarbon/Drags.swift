// The Drag Manager. Only what says whether a click becomes a drag.

import CPerryCarbon

/// How far the mouse goes before it is a drag, in pixels.
private let dragDistance = 3

/// Boolean WaitMouseMoved(Point): waits until the mouse, pressed at the given
/// global point, goes away from it or is let go. The release stays in the
/// queue for the program.
@c(_WaitMouseMoved)
public func WaitMouseMoved(_ initial: Point) -> UInt8 {
    let dontConsumeMouseUp: UInt32 = 1, mouseUp: UInt16 = 2
    // In global coordinates.
    let port = CGrafPtr(bitPattern: -1)
    while carbon_StillDown() != 0 {
        var place = Point(), result: UInt16 = 0
        guard carbon_TrackMouseLocationWithOptions(port, dontConsumeMouseUp, 0.1, &place, nil, &result) == 0, result != mouseUp else { return 0 }
        if abs(Int(place.h) - Int(initial.h)) > dragDistance || abs(Int(place.v) - Int(initial.v)) > dragDistance { return 1 }
    }
    return 0
}

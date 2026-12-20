import PerryObjCInterop

/// CoreRoutine's learned places are unavailable on this host. Complete
/// queries with an empty collection so callers can continue with ordinary
/// location data when there is no learned home or work location.
@ObjCClass("RTRoutineManager")
final class RTRoutineManager: NSObject {
    nonisolated(unsafe) private static let shared = RTRoutineManager()

    @ObjCClassMethod("defaultManager")
    static func defaultManager() -> RTRoutineManager { shared }

    @ObjCClassMethod("sharedManager")
    static func sharedManager() -> RTRoutineManager { shared }

    @ObjCMethod("fetchLocationsOfInterestOfType:withHandler:")
    func fetchLocations(ofType type: Int, handler: ObjCBlock?) {
        guard let handler else { return }
        Dispatch.onMain {
            typealias Invoke = @convention(c) (UnsafeMutableRawPointer, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> Void
            let locations = NSMutableArray.empty()
            handler.function(as: Invoke.self)(handler.object, locations.objcObject, nil)
        }
    }
}

// These types also occur in clients' generic collection metadata, even
// when the learned-location service returns an empty collection.
@ObjCClass("RTLocationOfInterest")
final class RTLocationOfInterest: NSObject {}

@ObjCClass("RTLocationOfInterestVisit")
final class RTLocationOfInterestVisit: NSObject {}

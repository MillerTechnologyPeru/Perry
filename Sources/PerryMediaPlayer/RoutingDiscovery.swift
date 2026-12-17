import PerryObjCInterop
import Synchronization

@ObjCWrapper("NSArray")
private class RoutingDiscoveryArray: NSObject {
    @ObjCClassMethod("array") static func empty() -> RoutingDiscoveryArray
}

@ObjCClass("MRAVEndpoint")
open class RoutingEndpoint: NSObject {
    @ObjCMethod("isLocalEndpoint") func isLocalEndpoint() -> Bool { false }
    @ObjCMethod("canModifyGroupMembership") func canModifyGroupMembership() -> Bool { false }
    @ObjCMethod("groupLeader") func groupLeader() -> NSObject? { nil }
    @ObjCMethod("personalOutputDevices") func personalOutputDevices() -> NSObject { RoutingDiscoveryArray.empty() }
    @ObjCMethod("outputDevices") func outputDevices() -> NSObject { RoutingDiscoveryArray.empty() }
}

/// MediaRemote's representation of the system output handled by Core Audio.
@ObjCClass("MRAVLocalEndpoint")
final class LocalRoutingEndpoint: RoutingEndpoint {
    nonisolated(unsafe) static let shared = LocalRoutingEndpoint()

    @ObjCClassMethod("sharedLocalEndpoint")
    static func sharedLocalEndpoint() -> LocalRoutingEndpoint { shared }

    @ObjCClassMethod("sharedLocalEndpointForRoutingContextWithUID:")
    static func sharedLocalEndpoint(forRoutingContext uid: String?) -> LocalRoutingEndpoint { shared }

    @ObjCMethod("isLocalEndpoint") override func isLocalEndpoint() -> Bool { true }
    @ObjCMethod("localizedName") func localizedName() -> String { "System Output" }
}

@c(_MRAVEndpointGetLocalEndpoint)
public func MRAVEndpointGetLocalEndpoint(_ routingContext: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    LocalRoutingEndpoint.shared.objcObject
}

// MediaRemote discovers remote playback endpoints. Perry's local output is
// managed by Core Audio and is outside this discovery session. With no remote
// discovery backend, the session has an empty route list that never changes.
@ObjCClass("MRAVRoutingDiscoverySessionWrapper")
final class RoutingDiscoverySession: NSObject {
    struct Registration: @unchecked Sendable {
        let token: NSObject
        let callback: ObjCBlock
    }

    var endpointFeatures: UInt32 = 0
    let mode = Mutex<UInt32>(0)
    let registrations = Mutex<[UInt: Registration]>([:])
}

private func discoverySession(_ pointer: UnsafeMutableRawPointer?) -> RoutingDiscoverySession? {
    pointer.flatMap { NSObject($0).as(RoutingDiscoverySession.self) }
}

@c(_MRActiveEndpointTypeForCurrentApplication)
public func MRActiveEndpointTypeForCurrentApplication() -> UInt {
    0 // UserSelected
}

enum RoutingCallbacks {
    typealias Work = @convention(c) (UnsafeMutableRawPointer?) -> Void
    typealias Dispatch = @convention(c) (UnsafeMutableRawPointer, UnsafeMutableRawPointer?, Work) -> Void

    nonisolated(unsafe) static var dispatch: Dispatch?
    nonisolated(unsafe) static var mainQueue: UnsafeMutableRawPointer?

    static let finish: Work = { context in
        guard let context else { return }
        let block = Unmanaged<ObjCBlock>.fromOpaque(context).takeRetainedValue()
        typealias Completion = @convention(c) (UnsafeMutableRawPointer, UnsafeMutableRawPointer?) -> Void
        ObjCRuntime.autoreleasepool {
            block.function(as: Completion.self)(block.object, nil)
        }
    }
}

@c(_MRAVEndpointResolveActiveSystemEndpointWithType)
public func MRAVEndpointResolveActiveSystemEndpointWithType(
    _ type: UInt, _ timeout: Double, _ queue: UnsafeMutableRawPointer?, _ completion: UnsafeMutableRawPointer?
) {
    guard let completion else { return }
    // Local playback uses Core Audio. There is no active MediaRemote endpoint.
    let context = Unmanaged.passRetained(ObjCBlock(objCArgument: completion)).toOpaque()
    if let dispatch = RoutingCallbacks.dispatch, let queue = queue ?? RoutingCallbacks.mainQueue {
        dispatch(queue, context, RoutingCallbacks.finish)
    } else {
        RoutingCallbacks.finish(context)
    }
}

@c(_MRAVRoutingDiscoverySessionCreate)
public func MRAVRoutingDiscoverySessionCreate(_ endpointFeatures: UInt32) -> UnsafeMutableRawPointer? {
    let session = RoutingDiscoverySession()
    session.endpointFeatures = endpointFeatures
    return session.objCOwnedReturnValue()
}

@c(_MRAVRoutingDiscoverySessionGetEndpointFeatures)
public func MRAVRoutingDiscoverySessionGetEndpointFeatures(_ session: UnsafeMutableRawPointer?) -> UInt32 {
    discoverySession(session)?.endpointFeatures ?? 0
}

@c(_MRAVRoutingDiscoverySessionGetDiscoveryMode)
public func MRAVRoutingDiscoverySessionGetDiscoveryMode(_ session: UnsafeMutableRawPointer?) -> UInt32 {
    discoverySession(session)?.mode.withLock { $0 } ?? 0
}

@c(_MRAVRoutingDiscoverySessionSetDiscoveryMode)
public func MRAVRoutingDiscoverySessionSetDiscoveryMode(_ session: UnsafeMutableRawPointer?, _ mode: UInt32) {
    discoverySession(session)?.mode.withLock { $0 = mode }
}

@c(_MRAVRoutingDiscoverySessionCopyAvailableEndpoints)
public func MRAVRoutingDiscoverySessionCopyAvailableEndpoints(_ session: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    guard discoverySession(session) != nil else { return nil }
    return RoutingDiscoveryArray.empty().objCOwnedReturnValue()
}

@c(_MRAVRoutingDiscoverySessionCopyAvailableOutputDevices)
public func MRAVRoutingDiscoverySessionCopyAvailableOutputDevices(_ session: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    MRAVRoutingDiscoverySessionCopyAvailableEndpoints(session)
}

@c(_MRAVRoutingDiscoverySessionAddEndpointsChangedCallback)
public func MRAVRoutingDiscoverySessionAddEndpointsChangedCallback(
    _ session: UnsafeMutableRawPointer?, _ callback: UnsafeMutableRawPointer?
) -> UnsafeMutableRawPointer? {
    guard let state = discoverySession(session), let callback else { return nil }
    let token = NSObject()
    let key = UInt(bitPattern: token.objcObject)
    let registration = RoutingDiscoverySession.Registration(token: token, callback: ObjCBlock(objCArgument: callback))
    state.registrations.withLock { $0[key] = registration }
    return token.objCOwnedReturnValue()
}

@c(_MRAVRoutingDiscoverySessionRemoveEndpointsChangedCallback)
public func MRAVRoutingDiscoverySessionRemoveEndpointsChangedCallback(
    _ session: UnsafeMutableRawPointer?, _ token: UnsafeMutableRawPointer?
) {
    guard let state = discoverySession(session), let token else { return }
    let key = UInt(bitPattern: token)
    let removed = state.registrations.withLock { $0.removeValue(forKey: key) }
    withExtendedLifetime(removed) {}
}

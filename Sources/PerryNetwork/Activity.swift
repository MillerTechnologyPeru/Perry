import PerryObjCInterop

// Network activities record the lifecycle of a request independently of its
// connection. Perry keeps the activity and its completion locally.
final class ActivityState: NWState, @unchecked Sendable {
    let domain: UInt32
    let label: UInt32
    let lock = Lock()
    var activated = false
    var completion: (reason: Int32, errorDomain: Int32, errorCode: Int32)?
    var parent: UnsafeMutableRawPointer?

    init(domain: UInt32, label: UInt32) {
        self.domain = domain
        self.label = label
    }

    override func objectDeallocated() {
        if let parent { ObjCRuntime.release(parent) }
    }
}

@ObjCClass("OS_nw_activity")
open class NWActivityObject: NWObject {}

@c(_nw_activity_create)
public func nw_activity_create(_ domain: UInt32, _ label: UInt32) -> UnsafeMutableRawPointer? {
    NWObjects.make(NWActivityObject.objCClass, ActivityState(domain: domain, label: label))
}

@c(_nw_activity_activate)
public func nw_activity_activate(_ activity: UnsafeMutableRawPointer?) {
    guard let state = NWObjects.state(activity, ActivityState.self) else { return }
    state.lock.withLock {
        if state.completion == nil { state.activated = true }
    }
}

@c(_nw_activity_is_activated)
public func nw_activity_is_activated(_ activity: UnsafeMutableRawPointer?) -> Bool {
    guard let state = NWObjects.state(activity, ActivityState.self) else { return false }
    return state.lock.withLock { state.activated }
}

@c(_nw_activity_is_complete)
public func nw_activity_is_complete(_ activity: UnsafeMutableRawPointer?) -> Bool {
    guard let state = NWObjects.state(activity, ActivityState.self) else { return false }
    return state.lock.withLock { state.completion != nil }
}

@c(_nw_activity_complete_with_reason)
public func nw_activity_complete_with_reason(_ activity: UnsafeMutableRawPointer?, _ reason: Int32) {
    nw_activity_complete_with_reason_and_underlying_error(activity, reason, 0, 0)
}

@c(_nw_activity_complete_with_reason_and_underlying_error)
public func nw_activity_complete_with_reason_and_underlying_error(_ activity: UnsafeMutableRawPointer?, _ reason: Int32,
                                                                  _ domain: Int32, _ code: Int32) {
    guard let state = NWObjects.state(activity, ActivityState.self) else { return }
    state.lock.withLock {
        if state.completion == nil { state.completion = (reason, domain, code) }
    }
}

@c(_nw_activity_set_parent_activity)
public func nw_activity_set_parent_activity(_ activity: UnsafeMutableRawPointer?, _ parent: UnsafeMutableRawPointer?) {
    guard activity != parent, let state = NWObjects.state(activity, ActivityState.self) else { return }
    let previous = state.lock.withLock {
        let previous = state.parent
        state.parent = ObjCRuntime.retain(parent)
        return previous
    }
    if let previous { ObjCRuntime.release(previous) }
}

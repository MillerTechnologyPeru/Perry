import GraphiteEvents

// CPerryCarbon owns the event loop and dispatches the guest UPPs. Graphite
// determines which notification is due and when to wake the loop again.
@c(perry_idle_create)
func idleCreate(_ now: Double, _ delay: Double, _ interval: Double) -> UnsafeMutableRawPointer {
    let state = UnsafeMutablePointer<IdleTimer>.allocate(capacity: 1)
    state.initialize(to: IdleTimer(now: now, delay: delay, interval: interval))
    return UnsafeMutableRawPointer(state)
}

@c(perry_idle_update)
func idleUpdate(_ pointer: UnsafeMutableRawPointer, _ now: Double, _ input: Bool,
                _ deadline: UnsafeMutablePointer<Double>) -> UInt16 {
    let state = pointer.assumingMemoryBound(to: IdleTimer.self)
    let message = input ? state.pointee.input(at: now) : state.pointee.fire(at: now)
    deadline.pointee = state.pointee.deadline
    return message?.rawValue ?? 0
}

@c(perry_idle_reschedule)
func idleReschedule(_ pointer: UnsafeMutableRawPointer, _ deadline: Double) {
    pointer.assumingMemoryBound(to: IdleTimer.self).pointee.reschedule(at: deadline)
}

@c(perry_idle_destroy)
func idleDestroy(_ pointer: UnsafeMutableRawPointer) {
    let state = pointer.assumingMemoryBound(to: IdleTimer.self)
    state.deinitialize(count: 1)
    state.deallocate()
}

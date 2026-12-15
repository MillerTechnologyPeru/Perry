import GraphiteCore
import Synchronization

// Perry currently exposes a fixed display. Installation and removal are
// notifications too, even if the display configuration never changes.
private let displayNotifications = Mutex(DisplayNotifications())

private func notify(_ listener: DisplayNotifications.Listener, _ message: DisplayNotifications.Message) {
    typealias Procedure = @convention(c) (UnsafeMutableRawPointer?, Int16, UnsafeMutableRawPointer?) -> Void
    let procedure = unsafeBitCast(listener.procedure, to: Procedure.self)
    procedure(UnsafeMutableRawPointer(bitPattern: listener.userData), message.rawValue, nil)
}

@c(_DMRegisterExtendedNotifyProc)
public func DMRegisterExtendedNotifyProc(_ procedure: UnsafeRawPointer?, _ data: UnsafeMutableRawPointer?,
                                          _ flags: UInt16, _ process: UnsafeRawPointer?) -> Int16 {
    let listener = displayNotifications.withLock {
        $0.register(procedure: UInt(bitPattern: procedure), userData: UInt(bitPattern: data), flags: flags)
    }
    guard let listener else { return -50 }
    notify(listener, .installed)
    return 0
}

@c(_DMRemoveExtendedNotifyProc)
public func DMRemoveExtendedNotifyProc(_ procedure: UnsafeRawPointer?, _ data: UnsafeMutableRawPointer?,
                                        _ process: UnsafeRawPointer?, _ flags: UInt16) -> Int16 {
    let listener = displayNotifications.withLock {
        $0.remove(procedure: UInt(bitPattern: procedure), userData: UInt(bitPattern: data))
    }
    guard let listener else { return -50 }
    notify(listener, .removed)
    return 0
}

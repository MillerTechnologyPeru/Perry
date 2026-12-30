import PerryInterface
import PerryObjCInterop

@ObjCConstants
enum EventConstants {
    static let EKEventStoreChangedNotification = "EKEventStoreChangedNotification"
}

func providerWillStart(_ info: perry_startup_info) -> Bool {
    guard info.version >= 2, let lookup = info.lookup_symbol,
          ObjCRuntime.load({ lookup("/usr/lib/libobjc.A.dylib", $0) }),
          let async = lookup("/usr/lib/libSystem.B.dylib", "_dispatch_async_f"),
          let global = lookup("/usr/lib/libSystem.B.dylib", "_dispatch_get_global_queue") else { return false }
    EventQueue.async = unsafeBitCast(async, to: EventQueue.Async.self)
    EventQueue.queue = unsafeBitCast(global, to: EventQueue.Global.self)(0, 0)
    return EventQueue.queue != nil
}

private enum EventQueue {
    typealias Pointer = UnsafeMutableRawPointer?
    typealias Global = @convention(c) (Int, UInt) -> Pointer
    typealias Async = @convention(c) (Pointer, Pointer, @convention(c) (Pointer) -> Void) -> Void
    nonisolated(unsafe) static var async: Async!
    nonisolated(unsafe) static var queue: Pointer = nil

    static func decline(_ completion: ObjCBlock?) {
        guard let completion else { return }
        async(queue, Unmanaged.passRetained(completion).toOpaque()) { context in
            guard let context else { return }
            ObjCRuntime.autoreleasepool {
                let block = Unmanaged<ObjCBlock>.fromOpaque(context).takeRetainedValue()
                typealias Reply = @convention(c) (Pointer, Bool, Pointer) -> Void
                block.function(as: Reply.self)(block.object, false, nil)
            }
        }
    }
}

// Without a calendar backend, access is restricted by the system. A request
// cannot change that status, even for write-only access.
@ObjCClass("EKEventStore")
open class EKEventStore: NSObject {
    @ObjCClassMethod("authorizationStatusForEntityType:")
    static func status(_ entity: UInt) -> Int { 1 } // EKAuthorizationStatusRestricted

    @ObjCMethod("requestAccessToEntityType:completion:")
    func request(_ entity: UInt, _ completion: ObjCBlock?) { EventQueue.decline(completion) }

    @ObjCMethod("requestFullAccessToEventsWithCompletion:")
    func events(_ completion: ObjCBlock?) { EventQueue.decline(completion) }

    @ObjCMethod("requestWriteOnlyAccessToEventsWithCompletion:")
    func writeOnly(_ completion: ObjCBlock?) { EventQueue.decline(completion) }

    @ObjCMethod("requestFullAccessToRemindersWithCompletion:")
    func reminders(_ completion: ObjCBlock?) { EventQueue.decline(completion) }

    // Clients can query the store before their authorization callback runs.
    @ObjCMethod("predicateForEventsWithStartDate:endDate:calendars:")
    func predicate(_ start: NSObject, _ end: NSObject, _ calendars: NSObject?) -> NSPredicate {
        NSPredicate.make(value: false)
    }

    @ObjCMethod("eventsMatchingPredicate:")
    func eventsMatching(_ predicate: NSObject) -> NSArray { NSArray.empty() }

    @ObjCMethod("calendarsForEntityType:")
    func calendars(_ entity: UInt) -> NSArray { NSArray.empty() }

    @ObjCMethod("defaultCalendarForNewEvents")
    func defaultCalendar() -> NSObject? { nil }

    @ObjCMethod("reset")
    func reset() {}

    @ObjCMethod("refreshSourcesIfNecessary")
    func refresh() {}
}

@ObjCWrapper("NSPredicate")
class NSPredicate: NSObject {
    @ObjCClassMethod("predicateWithValue:") static func make(value: Bool) -> NSPredicate
}

@ObjCWrapper("NSArray")
class NSArray: NSObject {
    @ObjCClassMethod("array") static func empty() -> NSArray
}

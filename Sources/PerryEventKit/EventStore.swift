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
    guard let get = lookup("/usr/lib/libobjc.A.dylib", "_objc_getAssociatedObject"),
          let set = lookup("/usr/lib/libobjc.A.dylib", "_objc_setAssociatedObject") else { return false }
    QueryDates.get = unsafeBitCast(get, to: QueryDates.Get.self)
    QueryDates.set = unsafeBitCast(set, to: QueryDates.Set.self)
    EventQueue.async = unsafeBitCast(async, to: EventQueue.Async.self)
    EventQueue.queue = unsafeBitCast(global, to: EventQueue.Global.self)(0, 0)
    _ = EKEventStore.snapshot
    return EventQueue.queue != nil
}

private final class ReplyContext {
    let block: ObjCBlock
    let granted: Bool
    init(_ block: ObjCBlock, _ granted: Bool) { self.block = block; self.granted = granted }
}

private enum EventQueue {
    typealias Pointer = UnsafeMutableRawPointer?
    typealias Global = @convention(c) (Int, UInt) -> Pointer
    typealias Async = @convention(c) (Pointer, Pointer, @convention(c) (Pointer) -> Void) -> Void
    nonisolated(unsafe) static var async: Async!
    nonisolated(unsafe) static var queue: Pointer = nil

    static func reply(_ completion: ObjCBlock?, granted: Bool) {
        guard let completion else { return }
        async(queue, Unmanaged.passRetained(ReplyContext(completion, granted)).toOpaque()) { context in
            guard let context else { return }
            ObjCRuntime.autoreleasepool {
                let reply = Unmanaged<ReplyContext>.fromOpaque(context).takeRetainedValue()
                let block = reply.block
                typealias Reply = @convention(c) (Pointer, Bool, Pointer) -> Void
                block.function(as: Reply.self)(block.object, reply.granted, nil)
            }
        }
    }
}

// Attach the requested dates to the predicate so overlapping queries can
// be evaluated in any order without mutable state on the store.
private enum QueryDates {
    typealias Pointer = UnsafeMutableRawPointer
    typealias Get = @convention(c) (Pointer, Pointer) -> Pointer?
    typealias Set = @convention(c) (Pointer, Pointer, Pointer, UInt) -> Void
    nonisolated(unsafe) static var get: Get!
    nonisolated(unsafe) static var set: Set!
    nonisolated(unsafe) static let startKey = Pointer.allocate(byteCount: 1, alignment: 1)
    nonisolated(unsafe) static let endKey = Pointer.allocate(byteCount: 1, alignment: 1)
}

// Read access applies only to an explicitly supplied local snapshot. Its
// calendar is read-only, and no reminders or system accounts are exposed.
@ObjCClass("EKEventStore")
open class EKEventStore: NSObject {
    static let snapshot = ICalendar.load()

    @ObjCClassMethod("authorizationStatusForEntityType:")
    static func status(_ entity: UInt) -> Int { entity == 0 && snapshot != nil ? 3 : 1 }

    @ObjCMethod("requestAccessToEntityType:completion:")
    func request(_ entity: UInt, _ completion: ObjCBlock?) { EventQueue.reply(completion, granted: Self.status(entity) == 3) }

    @ObjCMethod("requestFullAccessToEventsWithCompletion:")
    func events(_ completion: ObjCBlock?) { EventQueue.reply(completion, granted: Self.snapshot != nil) }

    @ObjCMethod("requestWriteOnlyAccessToEventsWithCompletion:")
    func writeOnly(_ completion: ObjCBlock?) { EventQueue.reply(completion, granted: false) }

    @ObjCMethod("requestFullAccessToRemindersWithCompletion:")
    func reminders(_ completion: ObjCBlock?) { EventQueue.reply(completion, granted: false) }

    // Clients can query the store before their authorization callback runs.
    @ObjCMethod("predicateForEventsWithStartDate:endDate:calendars:")
    func predicate(_ start: NSDate, _ end: NSDate, _ calendars: NSArray?) -> NSPredicate {
        guard Self.snapshot != nil, start.interval() < end.interval(),
              calendars?.contains(EKCalendar.local) ?? true else { return NSPredicate.make(value: false) }
        let arguments = NSMutableArray.make()
        arguments.add(end)
        arguments.add(start)
        let predicate = NSPredicate.format("startDate < %@ AND endDate > %@", arguments)
        QueryDates.set(predicate.objcObject, QueryDates.startKey, start.objcObject, 1)
        QueryDates.set(predicate.objcObject, QueryDates.endKey, end.objcObject, 1)
        return predicate
    }

    @ObjCMethod("eventsMatchingPredicate:")
    func eventsMatching(_ predicate: NSPredicate) -> NSArray {
        guard let snapshot = Self.snapshot else { return NSArray.empty() }
        let results = NSMutableArray.make()
        let records: [ICalendar.Event]
        if let start = QueryDates.get(predicate.objcObject, QueryDates.startKey),
           let end = QueryDates.get(predicate.objcObject, QueryDates.endKey) {
            records = snapshot.events(from: NSDate(start).interval(), to: NSDate(end).interval())
        } else {
            // Arbitrary predicates have no safe expansion range.
            records = snapshot.events
        }
        for record in records {
            let event = EKEvent()
            event.record = record
            if predicate.matches(event) { results.add(event) }
        }
        return results
    }

    @ObjCMethod("calendarsForEntityType:")
    func calendars(_ entity: UInt) -> NSArray {
        guard Self.status(entity) == 3 else { return NSArray.empty() }
        let result = NSMutableArray.make()
        result.add(EKCalendar.local)
        return result
    }

    @ObjCMethod("calendarWithIdentifier:")
    func calendar(_ id: String) -> EKCalendar? {
        Self.snapshot != nil && id == EKCalendar.local.identifier() ? EKCalendar.local : nil
    }

    @ObjCMethod("defaultCalendarForNewEvents")
    func defaultCalendar() -> NSObject? { nil }

    @ObjCMethod("reset")
    func reset() {}

    @ObjCMethod("refreshSourcesIfNecessary")
    func refresh() {}
}

@ObjCWrapper("NSPredicate")
class NSPredicate: NSObject {
    @ObjCClassMethod("predicateWithFormat:argumentArray:") static func format(_ format: String, _ arguments: NSArray) -> NSPredicate
    @ObjCMethod("evaluateWithObject:") func matches(_ object: NSObject) -> Bool
    @ObjCClassMethod("predicateWithValue:") static func make(value: Bool) -> NSPredicate
}

@ObjCWrapper("NSArray")
class NSArray: NSObject {
    @ObjCMethod("containsObject:") func contains(_ object: NSObject) -> Bool
    @ObjCClassMethod("array") static func empty() -> NSArray
}

@ObjCWrapper("NSMutableArray")
class NSMutableArray: NSArray {
    @ObjCClassMethod("array") static func make() -> NSMutableArray
    @ObjCMethod("addObject:") func add(_ object: NSObject)
}

@ObjCWrapper("NSDate")
class NSDate: NSObject {
    @ObjCMethod("timeIntervalSince1970") func interval() -> Double
    @ObjCClassMethod("dateWithTimeIntervalSince1970:") static func date(_ seconds: Double) -> NSDate
}

@ObjCWrapper("NSColor")
class NSColor: NSObject {
    @ObjCClassMethod("systemBlueColor") static func blue() -> NSColor
}

@ObjCClass("EKSource")
open class EKSource: NSObject {
    @ObjCMethod("init") public required override init() { super.init() }
    @ObjCMethod("title") func title() -> String { "On My Computer" }
    @ObjCMethod("sourceIdentifier") func identifier() -> String { "perry.local" }
    @ObjCMethod("sourceType") func type() -> Int { 0 }
}

@ObjCClass("EKCalendar")
open class EKCalendar: NSObject {
    nonisolated(unsafe) static let local = EKCalendar()
    private let origin = EKSource()

    @ObjCMethod("init") public required override init() { super.init() }
    @ObjCMethod("title") func title() -> String { "Imported Calendar" }
    @ObjCMethod("calendarIdentifier") func identifier() -> String { "perry.local.ics" }
    @ObjCMethod("source") func source() -> EKSource { origin }
    @ObjCMethod("color") func color() -> NSColor { NSColor.blue() }
    @ObjCMethod("type") func type() -> Int { 0 }
    @ObjCMethod("allowedEntityTypes") func types() -> UInt { 1 }
    @ObjCMethod("allowsContentModifications") func writable() -> Bool { false }
    @ObjCMethod("isImmutable") func immutable() -> Bool { true }
    @ObjCMethod("isSubscribed") func subscribed() -> Bool { false }
}

@ObjCClass("EKRecurrenceEnd")
open class EKRecurrenceEnd: NSObject {
    var count = 0
    var until: Double?

    @ObjCMethod("init") public required override init() { super.init() }
    @ObjCMethod("occurrenceCount") func occurrenceCount() -> Int { count }
    @ObjCMethod("endDate") func endDate() -> NSDate? { until.map { NSDate.date($0) } }
}

@ObjCClass("EKRecurrenceDayOfWeek")
open class EKRecurrenceDayOfWeek: NSObject {
    var weekday = 1

    @ObjCMethod("init") public required override init() { super.init() }
    @ObjCMethod("dayOfTheWeek") func dayOfTheWeek() -> Int { weekday }
    @ObjCMethod("weekNumber") func weekNumber() -> Int { 0 }
}

@ObjCClass("EKRecurrenceRule")
open class EKRecurrenceRule: NSObject {
    var rule: ICalendar.Rule?

    @ObjCMethod("init") public required override init() { super.init() }
    @ObjCMethod("frequency") func frequency() -> Int { rule?.frequency.rawValue ?? 0 }
    @ObjCMethod("interval") func interval() -> Int { rule?.interval ?? 1 }
    @ObjCMethod("recurrenceEnd") func recurrenceEnd() -> EKRecurrenceEnd? {
        guard let rule, !rule.isOpen else { return nil }
        let end = EKRecurrenceEnd()
        end.count = rule.count
        end.until = rule.until?.timeIntervalSince1970
        return end
    }
    @ObjCMethod("firstDayOfTheWeek") func firstDayOfTheWeek() -> Int {
        guard let rule, rule.frequency == .weekly, rule.interval > 1 else { return 0 }
        return rule.weekStart
    }
    @ObjCMethod("daysOfTheWeek") func daysOfTheWeek() -> NSArray? {
        guard let rule, !rule.weekdays.isEmpty else { return nil }
        let days = NSMutableArray.make()
        for weekday in rule.weekdays {
            let day = EKRecurrenceDayOfWeek()
            day.weekday = weekday
            days.add(day)
        }
        return days
    }
    @ObjCMethod("daysOfTheMonth") func daysOfTheMonth() -> NSArray? { nil }
    @ObjCMethod("monthsOfTheYear") func monthsOfTheYear() -> NSArray? { nil }
    @ObjCMethod("weeksOfTheYear") func weeksOfTheYear() -> NSArray? { nil }
    @ObjCMethod("daysOfTheYear") func daysOfTheYear() -> NSArray? { nil }
    @ObjCMethod("setPositions") func setPositions() -> NSArray? { nil }
}

@ObjCClass("EKEvent")
open class EKEvent: NSObject {
    var record: ICalendar.Event?

    @ObjCMethod("init") public required override init() { super.init() }
    @ObjCMethod("calendar") func calendar() -> EKCalendar { EKCalendar.local }
    @ObjCMethod("eventIdentifier") func identifier() -> String? { record?.id }
    @ObjCMethod("calendarItemIdentifier") func itemID() -> String? { record?.id }
    @ObjCMethod("title") func title() -> String? { record?.title }
    @ObjCMethod("location") func location() -> String? { record?.location }
    @ObjCMethod("notes") func notes() -> String? { record?.notes }
    @ObjCMethod("hasNotes") func hasNotes() -> Bool { record?.notes != nil }
    @ObjCMethod("startDate") func start() -> NSDate? { record.map { NSDate.date($0.start) } }
    @ObjCMethod("endDate") func end() -> NSDate? { record.map { NSDate.date($0.end) } }
    @ObjCMethod("isDetached") func isDetached() -> Bool { record?.originalStart != nil }
    @ObjCMethod("occurrenceDate") func occurrenceDate() -> NSDate? {
        record.map { NSDate.date($0.originalStart ?? $0.start) }
    }
    @ObjCMethod("isAllDay") func allDay() -> Bool { record?.allDay ?? false }
    @ObjCMethod("hasAttendees") func hasAttendees() -> Bool { false }
    @ObjCMethod("participationStatus") func participation() -> Int { 0 }
    @ObjCMethod("hasAlarms") func hasAlarms() -> Bool { false }
    @ObjCMethod("hasRecurrenceRules") func repeats() -> Bool { record?.rule != nil }
    @ObjCMethod("recurrenceRules") func recurrenceRules() -> NSArray? {
        guard let rule = record?.rule else { return nil }
        let result = NSMutableArray.make()
        let item = EKRecurrenceRule()
        item.rule = rule
        result.add(item)
        return result
    }
    @ObjCMethod("URL") func url() -> NSObject? { nil }
    @ObjCMethod("status") func status() -> Int { 0 }
}

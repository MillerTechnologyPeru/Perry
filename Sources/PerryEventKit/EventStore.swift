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
    _ = LocalCalendar.shared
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

// Only explicit local sources are exposed, never system accounts or reminders.
@ObjCClass("EKEventStore")
open class EKEventStore: NSObject {
    static let snapshot = ICalendar.load()
    static var available: Bool { snapshot != nil || LocalCalendar.shared != nil }

    @ObjCClassMethod("authorizationStatusForEntityType:")
    static func status(_ entity: UInt) -> Int { entity == 0 && available ? 3 : 1 }

    @ObjCMethod("requestAccessToEntityType:completion:")
    func request(_ entity: UInt, _ completion: ObjCBlock?) { EventQueue.reply(completion, granted: Self.status(entity) == 3) }

    @ObjCMethod("requestFullAccessToEventsWithCompletion:")
    func events(_ completion: ObjCBlock?) { EventQueue.reply(completion, granted: Self.available) }

    @ObjCMethod("requestWriteOnlyAccessToEventsWithCompletion:")
    func writeOnly(_ completion: ObjCBlock?) { EventQueue.reply(completion, granted: LocalCalendar.shared != nil) }

    @ObjCMethod("requestFullAccessToRemindersWithCompletion:")
    func reminders(_ completion: ObjCBlock?) { EventQueue.reply(completion, granted: false) }

    // Clients can query the store before their authorization callback runs.
    @ObjCMethod("predicateForEventsWithStartDate:endDate:calendars:")
    func predicate(_ start: NSDate, _ end: NSDate, _ calendars: NSArray?) -> NSPredicate {
        guard Self.available, start.interval() < end.interval(),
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
        let results = NSMutableArray.make()
        if let local = LocalCalendar.shared {
            let lower = QueryDates.get(predicate.objcObject, QueryDates.startKey).map { NSDate($0).interval() }
            let upper = QueryDates.get(predicate.objcObject, QueryDates.endKey).map { NSDate($0).interval() }
            for item in local.events(from: lower, to: upper).sorted(by: { ($0.start ?? 0) < ($1.start ?? 0) }) {
                let event = EKEvent()
                event.owner = self
                event.item = item
                event.relativeAlarms = (item.alarmOffsets ?? []).map(EKAlarm.relative)
                event.originalStart = item.start
                event.saved = true
                event.selectedCalendar = EKCalendar.local
                if predicate.matches(event) { results.add(event) }
            }
            return results
        }
        guard let snapshot = Self.snapshot else { return results }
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
        Self.available && id == EKCalendar.local.identifier() ? EKCalendar.local : nil
    }

    @ObjCMethod("defaultCalendarForNewEvents")
    func defaultCalendar() -> EKCalendar? { LocalCalendar.shared == nil ? nil : EKCalendar.local }

    @ObjCMethod("saveEvent:span:error:")
    func save(_ event: EKEvent, span: Int, error: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Bool {
        save(event, span: span, commit: true, error: error)
    }

    @ObjCMethod("removeEvent:span:error:")
    func remove(_ event: EKEvent, span: Int, error: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Bool {
        remove(event, span: span, commit: true, error: error)
    }

    @ObjCMethod("saveEvent:span:commit:error:")
    func save(_ event: EKEvent, span: Int, commit: Bool, error: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Bool {
        persist(event, remove: false, span: span, commit: commit, error: error)
    }

    @ObjCMethod("removeEvent:span:commit:error:")
    func remove(_ event: EKEvent, span: Int, commit: Bool, error: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Bool {
        persist(event, remove: true, span: span, commit: commit, error: error)
    }

    private func persist(_ event: EKEvent, remove: Bool, span: Int, commit: Bool,
                         error: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Bool {
        guard commit, span == 0 || (remove && span == 1), !event.invalidRecurrence, let local = LocalCalendar.shared,
              event.owner?.objcObject == objcObject, event.selectedCalendar?.objcObject == EKCalendar.local.objcObject,
              var item = event.item else {
            error?.pointee = NSError.make(domain: "EKErrorDomain", code: 1, userInfo: nil).objCReturnValue()
            return false
        }
        // An unsaved time change must not redirect a removal to a different day.
        if remove { item.start = event.originalStart }
        if !remove {
            item.alarmOffsets = event.relativeAlarms.isEmpty ? nil : event.relativeAlarms.map(\.offset)
        }
        guard remove || item.normalizeAllDayDates(),
              local.store(item, existing: event.saved, remove: remove, future: span == 1) else {
            error?.pointee = NSError.make(domain: "EKErrorDomain", code: 1, userInfo: nil).objCReturnValue()
            return false
        }
        if !remove { event.item = item }
        event.originalStart = item.start
        event.saved = !remove
        if remove { event.owner = nil }
        NSNotificationCenter.defaultCenter().post("EKEventStoreChangedNotification", object: self)
        return true
    }

    @ObjCMethod("reset")
    func reset() {}

    @ObjCMethod("refreshSourcesIfNecessary")
    func refresh() {}
}

@ObjCWrapper("NSNotificationCenter")
class NSNotificationCenter: NSObject {
    @ObjCClassMethod("defaultCenter") static func defaultCenter() -> NSNotificationCenter
    @ObjCMethod("postNotificationName:object:") func post(_ name: String, object: NSObject?)
}

@ObjCWrapper("NSError")
class NSError: NSObject {
    @ObjCClassMethod("errorWithDomain:code:userInfo:") static func make(domain: String, code: Int, userInfo: NSObject?) -> NSError
}

@ObjCWrapper("NSURL")
class NSURL: NSObject {
    @ObjCClassMethod("URLWithString:") static func make(string: String) -> NSURL?
    @ObjCMethod("absoluteString") func absoluteString() -> String?
}

@ObjCWrapper("NSTimeZone")
class NSTimeZone: NSObject {
    @ObjCClassMethod("timeZoneWithName:") static func named(_ name: String) -> NSTimeZone?
    @ObjCMethod("name") func name() -> String?
}

@ObjCWrapper("NSPredicate")
class NSPredicate: NSObject {
    @ObjCClassMethod("predicateWithFormat:argumentArray:") static func format(_ format: String, _ arguments: NSArray) -> NSPredicate
    @ObjCMethod("evaluateWithObject:") func matches(_ object: NSObject) -> Bool
    @ObjCClassMethod("predicateWithValue:") static func make(value: Bool) -> NSPredicate
}

@ObjCWrapper("NSNumber")
class NSNumber: NSObject {
    @ObjCClassMethod("numberWithInteger:") static func make(integer: Int) -> NSNumber
}

@ObjCWrapper("NSArray")
class NSArray: NSObject {
    @ObjCMethod("count") func count() -> UInt
    @ObjCMethod("firstObject") func first() -> NSObject?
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
    @ObjCMethod("title") func title() -> String { writable() ? "Local Calendar" : "Imported Calendar" }
    @ObjCMethod("calendarIdentifier") func identifier() -> String { writable() ? "perry.local.events" : "perry.local.ics" }
    @ObjCMethod("source") func source() -> EKSource { origin }
    @ObjCMethod("color") func color() -> NSColor { NSColor.blue() }
    @ObjCMethod("type") func type() -> Int { 0 }
    @ObjCMethod("allowedEntityTypes") func types() -> UInt { 1 }
    @ObjCMethod("allowsContentModifications") func writable() -> Bool { LocalCalendar.shared != nil }
    @ObjCMethod("isImmutable") func immutable() -> Bool { !writable() }
    @ObjCMethod("isSubscribed") func subscribed() -> Bool { false }
}

@ObjCClass("EKRecurrenceEnd")
open class EKRecurrenceEnd: NSObject {
    var count = 0
    var until: Double?

    @ObjCMethod("init") public required override init() { super.init() }
    @ObjCClassMethod("recurrenceEndWithEndDate:")
    static func ending(_ date: NSDate) -> EKRecurrenceEnd {
        let end = EKRecurrenceEnd()
        end.until = date.interval()
        return end
    }
    @ObjCClassMethod("recurrenceEndWithOccurrenceCount:")
    static func endingAfter(_ count: Int) -> EKRecurrenceEnd {
        let end = EKRecurrenceEnd()
        end.count = count > 0 ? count : -1
        return end
    }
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
    @ObjCMethod("initRecurrenceWithFrequency:interval:end:")
    public required init(frequency: Int, interval: Int, end: EKRecurrenceEnd?) {
        super.init()
        rule = ICalendar.Rule.local(frequency: frequency, interval: interval,
                                    count: end?.count ?? 0, until: end?.until)
    }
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
    @ObjCMethod("daysOfTheMonth") func daysOfTheMonth() -> NSArray? {
        guard let day = rule?.monthDay else { return nil }
        let days = NSMutableArray.make()
        days.add(NSNumber.make(integer: day))
        return days
    }
    @ObjCMethod("monthsOfTheYear") func monthsOfTheYear() -> NSArray? { nil }
    @ObjCMethod("weeksOfTheYear") func weeksOfTheYear() -> NSArray? { nil }
    @ObjCMethod("daysOfTheYear") func daysOfTheYear() -> NSArray? { nil }
    @ObjCMethod("setPositions") func setPositions() -> NSArray? { nil }
}

// Relative alarms are stored as offsets from each occurrence.
@ObjCClass("EKAlarm")
open class EKAlarm: NSObject {
    var offset = 0.0

    @ObjCMethod("init") public required override init() { super.init() }

    @ObjCClassMethod("alarmWithRelativeOffset:")
    static func relative(_ seconds: Double) -> EKAlarm {
        let alarm = EKAlarm()
        alarm.offset = seconds
        return alarm
    }

    @ObjCMethod("relativeOffset") func relativeOffset() -> Double { offset }
    @ObjCMethod("setRelativeOffset:") func setRelativeOffset(_ seconds: Double) { offset = seconds }
    @ObjCMethod("absoluteDate") func absoluteDate() -> NSDate? { nil }
}

@ObjCClass("EKEvent")
open class EKEvent: NSObject {
    var record: ICalendar.Event?
    var item: LocalCalendar.Item?
    var owner: EKEventStore?
    var selectedCalendar: EKCalendar?
    var saved = false
    var originalStart: Double?

    @ObjCClassMethod("eventWithEventStore:")
    static func newEvent(_ store: EKEventStore) -> EKEvent {
        let event = EKEvent()
        event.owner = store
        event.item = LocalCalendar.Item()
        return event
    }

    @ObjCMethod("setCalendar:") func setCalendar(_ value: EKCalendar?) { selectedCalendar = value }
    @ObjCMethod("setTitle:") func setTitle(_ value: String?) { item?.title = value ?? "" }
    @ObjCMethod("setLocation:") func setLocation(_ value: String?) { item?.location = value }
    @ObjCMethod("setNotes:") func setNotes(_ value: String?) { item?.notes = value }
    @ObjCMethod("setStartDate:") func setStart(_ value: NSDate?) { item?.start = value?.interval() }
    @ObjCMethod("setEndDate:") func setEnd(_ value: NSDate?) { item?.end = value?.interval() }
    @ObjCMethod("setAllDay:") func setAllDay(_ value: Bool) { item?.allDay = value }
    @ObjCMethod("setTimeZone:") func setTimeZone(_ value: NSTimeZone?) { item?.zone = value?.name() }
    @ObjCMethod("timeZone") func timeZone() -> NSTimeZone? { item?.zone.flatMap { NSTimeZone.named($0) } }
    @ObjCMethod("setURL:") func setURL(_ value: NSURL?) { item?.url = value?.absoluteString() }
    var relativeAlarms: [EKAlarm] = []

    @ObjCMethod("alarms") func alarms() -> NSArray? {
        guard !relativeAlarms.isEmpty else { return nil }
        let result = NSMutableArray.make()
        for alarm in relativeAlarms { result.add(alarm) }
        return result
    }

    @ObjCMethod("addAlarm:") func addAlarm(_ alarm: EKAlarm) {
        guard item != nil else { return }
        relativeAlarms.append(alarm)
    }

    @ObjCMethod("removeAlarm:") func removeAlarm(_ alarm: EKAlarm) {
        if let index = relativeAlarms.firstIndex(where: { $0.objcObject == alarm.objcObject }) {
            relativeAlarms.remove(at: index)
        }
    }

    @ObjCMethod("init") public required override init() { super.init() }
    @ObjCMethod("calendar") func calendar() -> EKCalendar? { record != nil ? EKCalendar.local : selectedCalendar }
    @ObjCMethod("eventIdentifier") func identifier() -> String? { saved ? item?.id : record?.id }
    @ObjCMethod("calendarItemIdentifier") func itemID() -> String? { identifier() }
    @ObjCMethod("title") func title() -> String? { item?.title ?? record?.title }
    @ObjCMethod("location") func location() -> String? { item?.location ?? record?.location }
    @ObjCMethod("notes") func notes() -> String? { item?.notes ?? record?.notes }
    @ObjCMethod("hasNotes") func hasNotes() -> Bool { (item?.notes ?? record?.notes) != nil }
    @ObjCMethod("startDate") func start() -> NSDate? { (item?.start ?? record?.start).map { NSDate.date($0) } }
    @ObjCMethod("endDate") func end() -> NSDate? { (item?.end ?? record?.end).map { NSDate.date($0) } }
    @ObjCMethod("isDetached") func isDetached() -> Bool { record?.originalStart != nil }
    @ObjCMethod("occurrenceDate") func occurrenceDate() -> NSDate? {
        (record?.originalStart ?? originalStart ?? item?.start ?? record?.start).map { NSDate.date($0) }
    }
    @ObjCMethod("isAllDay") func allDay() -> Bool { item?.allDay ?? record?.allDay ?? false }
    @ObjCMethod("hasAttendees") func hasAttendees() -> Bool { false }
    @ObjCMethod("participationStatus") func participation() -> Int { 0 }
    @ObjCMethod("hasAlarms") func hasAlarms() -> Bool { !relativeAlarms.isEmpty }
    var invalidRecurrence = false
    @ObjCMethod("setRecurrenceRules:")
    func setRules(_ rules: NSArray?) {
        let count = rules?.count() ?? 0
        let rule = rules?.first()?.as(EKRecurrenceRule.self)?.rule
        invalidRecurrence = count > 1 || (count == 1 && rule == nil)
        item?.rule = rule
    }
    @ObjCMethod("hasRecurrenceRules") func repeats() -> Bool { item?.rule != nil || record?.rule != nil }
    @ObjCMethod("recurrenceRules") func recurrenceRules() -> NSArray? {
        guard let rule = item?.rule ?? record?.rule else { return nil }
        let result = NSMutableArray.make()
        let item = EKRecurrenceRule()
        item.rule = rule
        result.add(item)
        return result
    }
    @ObjCMethod("URL") func url() -> NSURL? { item?.url.flatMap { NSURL.make(string: $0) } }
    @ObjCMethod("status") func status() -> Int { 0 }
}

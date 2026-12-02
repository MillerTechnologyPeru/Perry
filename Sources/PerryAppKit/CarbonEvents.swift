import CPerryGeometry
import Glibc
import GraphiteCore
import GraphiteEvents
import PerryObjCInterop

// Mac apps' alone: armv7 runs only iOS apps, so it has none of this.
#if !arch(arm)
// What Cocoa apps call of Carbon's Event Manager (which the loader maps to
// AppKit): its clock, which is NSEvent's, and the event targets and
// handlers they install, over Graphite's: a handler is called for the events
// a program sends to its target, and for the events it posts to a queue.
// AppKit's own events come to the app as NSEvents.

/// EventTime GetCurrentEventTime(void): seconds since boot, as an NSEvent's
/// timestamp is.
@c(_GetCurrentEventTime) public func GetCurrentEventTime() -> Double { Clock.now }

/// A token that stands for an event loop, event target or queue: one byte
/// of memory that is its own, which the program keeps and compares.
private func makeToken() -> UnsafeMutableRawPointer { UnsafeMutableRawPointer.allocate(byteCount: 1, alignment: 1) }

/// The event targets by token, and the queues: Graphite's, with the
/// application's, the dispatcher's and the monitor's targets, the main
/// thread's queue, and the queues of other threads made when asked for.
private final class CarbonObjects: @unchecked Sendable {
    private let mutex: UnsafeMutablePointer<pthread_mutex_t> = {
        let mutex = UnsafeMutablePointer<pthread_mutex_t>.allocate(capacity: 1)
        pthread_mutex_init(mutex, nil)
        return mutex
    }()

    func locked<Result>(_ body: () -> Result) -> Result {
        pthread_mutex_lock(mutex)
        defer { pthread_mutex_unlock(mutex) }
        return body()
    }

    let loop = makeToken()
    let application = makeToken(), dispatcher = makeToken(), monitor = makeToken()
    var targets: [UnsafeMutableRawPointer: EventTarget] = [:]
    var queues: [UnsafeMutableRawPointer: EventQueue] = [:]
    var queueTokens: [pthread_t: UnsafeMutableRawPointer] = [:]
    let mainQueue = makeToken()
    var handlers: [UnsafeMutableRawPointer: (target: EventTarget, id: UInt64)] = [:]
    var hotKeys: [UnsafeMutableRawPointer: (keyCode: UInt32, modifiers: UInt32)] = [:]
    let registry = HotKeyRegistry()

    init() {
        for token in [application, dispatcher, monitor] { targets[token] = EventTarget() }
        queues[mainQueue] = EventQueue()
    }
}

private let carbon = CarbonObjects()

@c(_GetMainEventLoop) public func GetMainEventLoop() -> UnsafeMutableRawPointer? { carbon.loop }
@c(_GetCurrentEventLoop) public func GetCurrentEventLoop() -> UnsafeMutableRawPointer? { carbon.loop }
@c(_GetApplicationEventTarget) public func GetApplicationEventTarget() -> UnsafeMutableRawPointer? { carbon.application }
@c(_GetEventDispatcherTarget) public func GetEventDispatcherTarget() -> UnsafeMutableRawPointer? { carbon.dispatcher }
@c(_GetEventMonitorTarget) public func GetEventMonitorTarget() -> UnsafeMutableRawPointer? { carbon.monitor }

/// EventQueueRef GetMainEventQueue(void).
@c(_GetMainEventQueue) public func GetMainEventQueue() -> UnsafeMutableRawPointer? { carbon.mainQueue }

/// EventQueueRef GetCurrentEventQueue(void): the main thread's is the main
/// queue; another thread has a queue of its own from when it asks.
@c(_GetCurrentEventQueue)
public func GetCurrentEventQueue() -> UnsafeMutableRawPointer? {
    if Dispatch.isMainThread { return carbon.mainQueue }
    let thread = pthread_self()
    return carbon.locked { () -> UnsafeMutableRawPointer in
        if let token = carbon.queueTokens[thread] { return token }
        let token = makeToken()
        carbon.queueTokens[thread] = token
        carbon.queues[token] = EventQueue()
        return token
    }
}

/// OSStatus PostEventToQueue(EventQueueRef, EventRef, EventPriority): the
/// event goes in at the priority (kEventPriorityLow 0, Standard 1, High 2);
/// paramErr for no queue or event.
@c(_PostEventToQueue)
public func PostEventToQueue(_ queue: UnsafeMutableRawPointer?, _ event: UnsafeMutableRawPointer?, _ priority: Int16) -> Int32 {
    guard let queue, let queue = carbon.locked({ carbon.queues[queue] }), let event = carbonEvent(event) else { return -50 }
    queue.post(event, priority: EventPriority(rawValue: Int(priority)) ?? .standard)
    return 0
}

/// OSStatus HIGetMousePosition(HICoordinateSpace, void *object, HIPoint *):
/// where the mouse is, in global coordinates (the origin at the top left of
/// the main screen) whatever space is asked for: with one screen at one
/// pixel per point, they are the screen's pixels too.
@c(_HIGetMousePosition)
public func HIGetMousePosition(_ space: UInt32, _ object: UnsafeMutableRawPointer?, _ point: UnsafeMutablePointer<CGPoint>?) -> Int32 {
    let location = NSEvent.mouseLocation()
    point?.pointee = CGPoint(x: location.x, y: Screens.height - location.y)
    return 0
}

/// What a handler is called with to call the next: the rest of the chain.
private final class NextHandler {
    let call: (inout CarbonEvent) -> EventHandlingResult
    init(_ call: @escaping (inout CarbonEvent) -> EventHandlingResult) { self.call = call }
}

/// OSStatus's as a handler's result, and back.
private func result(_ status: Int32) -> EventHandlingResult { status == 0 ? .handled : status == eventNotHandled ? .notHandled : .error(status) }
private func status(_ result: EventHandlingResult) -> Int32 {
    switch result {
    case .handled: return 0
    case .notHandled: return eventNotHandled
    case .error(let status): return status
    }
}

/// The events being sent, innermost last: what a handler is given, which is
/// the EventRef the program sent.
nonisolated(unsafe) private var sending: [CarbonEventObject] = []

private typealias HandlerProcedure = @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> Int32

/// OSStatus InstallEventHandler(EventTargetRef, EventHandlerUPP, ItemCount,
/// const EventTypeSpec *, void *userData, EventHandlerRef *). The newest
/// handler is called first.
@c(_InstallEventHandler)
public func InstallEventHandler(_ target: UnsafeMutableRawPointer?, _ handler: UnsafeMutableRawPointer?, _ count: Int,
                                _ types: UnsafePointer<UInt32>?, _ userData: UnsafeMutableRawPointer?,
                                _ reference: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard let target, let handler, let eventTarget = carbon.locked({ carbon.targets[target] }) else { return -50 }
    let procedure = unsafeBitCast(handler, to: HandlerProcedure.self)
    let id = eventTarget.install(types: eventTypes(count, types)) { event, next in
        // The handler is given the event sent, which it may change.
        guard let current = sending.last else { return .notHandled }
        current.event = event
        defer { event = current.event }
        return withoutActuallyEscaping(next) { next in
            let call = Unmanaged.passRetained(NextHandler(next))
            defer { call.release() }
            return result(procedure(call.toOpaque(), current.objcObject, userData))
        }
    }
    let key = makeToken()
    carbon.locked { carbon.handlers[key] = (eventTarget, id) }
    reference?.pointee = key
    return 0
}

/// The class and kind pairs of an array of EventTypeSpecs.
private func eventTypes(_ count: Int, _ types: UnsafePointer<UInt32>?) -> Set<CarbonEventType> {
    Set((0..<max(count, 0)).map { index in
        CarbonEventType(eventClass: FourCharCode(rawValue: types?[index * 2] ?? 0), kind: types?[index * 2 + 1] ?? 0)
    })
}

/// OSStatus RemoveEventHandler(EventHandlerRef): paramErr for one not
/// installed or already removed.
@c(_RemoveEventHandler)
public func RemoveEventHandler(_ reference: UnsafeMutableRawPointer?) -> Int32 {
    guard let reference, let handler = carbon.locked({ carbon.handlers.removeValue(forKey: reference) }) else { return -50 }
    handler.target.remove(handler.id)
    return 0
}

private func installed(_ reference: UnsafeMutableRawPointer?) -> (target: EventTarget, id: UInt64)? {
    guard let reference else { return nil }
    return carbon.locked { carbon.handlers[reference] }
}

/// OSStatus AddEventTypesToHandler(EventHandlerRef, ItemCount, const
/// EventTypeSpec *).
@c(_AddEventTypesToHandler)
public func AddEventTypesToHandler(_ reference: UnsafeMutableRawPointer?, _ count: Int, _ types: UnsafePointer<UInt32>?) -> Int32 {
    guard let handler = installed(reference) else { return -50 }
    return handler.target.addTypes(eventTypes(count, types), to: handler.id) ? 0 : -50
}

/// OSStatus RemoveEventTypesFromHandler(EventHandlerRef, ItemCount, const
/// EventTypeSpec *).
@c(_RemoveEventTypesFromHandler)
public func RemoveEventTypesFromHandler(_ reference: UnsafeMutableRawPointer?, _ count: Int, _ types: UnsafePointer<UInt32>?) -> Int32 {
    guard let handler = installed(reference) else { return -50 }
    return handler.target.removeTypes(eventTypes(count, types), from: handler.id) ? 0 : -50
}

/// OSStatus CallNextEventHandler(EventHandlerCallRef, EventRef): the next
/// handler that handles the event, eventNotHandledErr if there is none.
@c(_CallNextEventHandler)
public func CallNextEventHandler(_ call: UnsafeMutableRawPointer?, _ event: UnsafeMutableRawPointer?) -> Int32 {
    guard let call, let event, let made = NSObject(event).as(CarbonEventObject.self) else { return -50 }
    let next = Unmanaged<NextHandler>.fromOpaque(call).takeUnretainedValue()
    var copy = made.event
    let outcome = next.call(&copy)
    made.event = copy
    return status(outcome)
}

/// OSStatus RegisterEventHotKey(UInt32 keyCode, UInt32 modifiers,
/// EventHotKeyID (signature and id, packed in a word), EventTargetRef,
/// OptionBits, EventHotKeyRef *): kept; there is no keyboard to grab keys
/// from, so none is pressed. eventHotKeyExistsErr if the combination is taken.
@c(_RegisterEventHotKey)
public func RegisterEventHotKey(_ keyCode: UInt32, _ modifiers: UInt32, _ identifier: UInt64, _ target: UnsafeMutableRawPointer?, _ options: UInt32,
                                _ reference: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard let target, let eventTarget = carbon.locked({ carbon.targets[target] }), let reference else { return -50 }
    let id = HotKeyID(signature: FourCharCode(rawValue: UInt32(truncatingIfNeeded: identifier)), id: UInt32(truncatingIfNeeded: identifier >> 32))
    guard carbon.registry.register(keyCode: keyCode, modifiers: modifiers, id: id, target: eventTarget) else { return -9878 }
    let key = makeToken()
    carbon.locked { carbon.hotKeys[key] = (keyCode, modifiers) }
    reference.pointee = key
    return 0
}

/// OSStatus UnregisterEventHotKey(EventHotKeyRef): paramErr if it isn't
/// registered.
@c(_UnregisterEventHotKey)
public func UnregisterEventHotKey(_ reference: UnsafeMutableRawPointer?) -> Int32 {
    guard let reference, let hotKey = carbon.locked({ carbon.hotKeys.removeValue(forKey: reference) }) else { return -50 }
    return carbon.registry.unregister(keyCode: hotKey.keyCode, modifiers: hotKey.modifiers) ? 0 : -50
}

// MARK: - Receiving events

// An EventRef here is the NSEvent it stands for: Cocoa's events are
// Carbon's underneath on a Mac, and a Cocoa app that pumps them with
// ReceiveNextEvent and SendEventToEventTarget has them go to NSApp.

/// OSStatus ReceiveNextEvent(ItemCount, const EventTypeSpec *, EventTimeout,
/// Boolean pull, EventRef *): the next event, waiting for one up to the
/// timeout (kEventDurationForever, -1, for ever) while timers and the main
/// queue run, as the run loop does on a Mac; eventLoopTimedOutErr if none
/// came. A pulled event is the caller's to release.
@DarwinC("_ReceiveNextEvent")
public func ReceiveNextEvent(_ count: Int, _ types: UnsafeRawPointer?, _ timeout: Double, _ pull: UInt8,
                             _ event: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    event?.pointee = nil
    // Events posted to the thread's queue come before AppKit's.
    let wanted = eventTypes(count, types?.assumingMemoryBound(to: UInt32.self))
    if let token = GetCurrentEventQueue(), let queue = carbon.locked({ carbon.queues[token] }),
       let posted = queue.receive(matching: wanted, remove: pull != 0) {
        let object = CarbonEventObject(posted)
        event?.pointee = pull != 0 ? object.owned : ObjCRuntime.autorelease(object.owned)
        return 0
    }
    guard let app = App.shared else {
        RunLoop.run(for: max(timeout, 0))
        return -9875                                    // eventLoopTimedOutErr
    }
    let deadline = timeout < 0 ? NSDate.distantFuture() : NSDate.make(timeIntervalSinceReferenceDate: Clock.absolute + timeout)
    guard let next = app.nextEvent(matching: UInt.max, until: deadline, inMode: nil, dequeue: pull != 0) else { return -9875 }
    event?.pointee = pull != 0 ? ObjCRuntime.retain(next.objcObject) : next.objcObject
    return 0
}

/// OSStatus SendEventToEventTarget(EventRef, EventTargetRef): through the
/// target's handlers, the newest first, as far as one handles it. An event
/// from AppKit that none does goes to NSApp, which sends it on to the window
/// it is for; another is eventNotHandledErr.
@c(_SendEventToEventTarget)
public func SendEventToEventTarget(_ event: UnsafeMutableRawPointer?, _ target: UnsafeMutableRawPointer?) -> Int32 {
    guard let event, let value = carbonEvent(event) else { return eventNotHandled }
    var outcome = EventHandlingResult.notHandled
    if let target, let eventTarget = carbon.locked({ carbon.targets[target] }) {
        let object = NSObject(event).as(CarbonEventObject.self) ?? CarbonEventObject(value)
        sending.append(object)
        defer { sending.removeLast() }
        var copy = object.event
        outcome = eventTarget.send(&copy)
        object.event = copy
        if outcome != .notHandled { return status(outcome) }
    }
    guard NSObject(event).as(NSEvent.self) != nil, let app = App.shared else { return status(outcome) }
    app.sendEvent(NSObject(event))
    return 0
}

/// OSStatus SendEventToEventTargetWithOptions(EventRef, EventTargetRef,
/// OptionBits): the options (to send to all handlers, or to the target alone)
/// make no difference to what is sent.
@c(_SendEventToEventTargetWithOptions)
public func SendEventToEventTargetWithOptions(_ event: UnsafeMutableRawPointer?, _ target: UnsafeMutableRawPointer?, _ options: UInt32) -> Int32 {
    SendEventToEventTarget(event, target)
}

/// OSStatus RunCurrentEventLoop(EventTimeout): events and the run loop's
/// sources handled for that long; eventLoopTimedOutErr when it passes.
@DarwinC("_RunCurrentEventLoop")
public func RunCurrentEventLoop(_ timeout: Double) -> Int32 {
    let end = Clock.now + max(timeout, 0)
    repeat {
        var event: UnsafeMutableRawPointer?
        let wait = timeout < 0 ? 1.0 : max(end - Clock.now, 0)
        if ReceiveNextEvent(0, nil, wait, 1, &event) == 0, let event {
            _ = SendEventToEventTarget(event, nil)
            ObjCRuntime.release(event)
        }
    } while timeout < 0 || Clock.now < end
    return -9875
}

@c(_RetainEvent) public func RetainEvent(_ event: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? { ObjCRuntime.retain(event) }
@c(_ReleaseEvent) public func ReleaseEvent(_ event: UnsafeMutableRawPointer?) { ObjCRuntime.release(event) }

/// OSStatus SetSystemUIMode(SystemUIMode, SystemUIOptions): the menu bar
/// and Dock are hidden by a window's being full screen here.
@c(_SetSystemUIMode) public func SetSystemUIMode(_ mode: UInt32, _ options: UInt32) -> Int32 { 0 }
#endif

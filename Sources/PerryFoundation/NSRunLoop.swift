import CPerryFoundation
import Glibc
import PerryObjCInterop

/// A thread's run loop. Perry's run loops have timers and, on the main
/// thread, the main dispatch queue. Timers run in the modes that scheduled them. The
/// main run loop behaves as if it had an input source, as it always does in
/// a Darwin app: it waits for work instead of finishing when it has no
/// timers. A run loop sleeps in poll(), woken through an eventfd and, on
/// the main thread, by the main queue's port.
///
/// Like CFRunLoop, a run returns when it is stopped, when its time limit
/// passes, or when it has nothing left to run ("finished").
final class RunLoopState {
    enum Result: Int32 {
        case finished = 1, stopped = 2, timedOut = 3, handledSource = 4
    }

    /// The NSRunLoop object, which also serves as the CFRunLoopRef.
    private(set) var object: id!
    private var timers: [id] = []
    private var timerModes: [id: Set<String>] = [:]
    /// Observers added, retained, and blocks to perform, copied.
    private var observers: [id] = []
    private var blocks: [id] = []
    /// Work from Foundation itself for the next pass, such as a socket's
    /// callback.
    private var work: [() -> Void] = []
    /// Ports added, which keep the loop running as input sources do.
    var ports = 0
    private var stopRequested = false
    /// Whether the loop is asleep waiting for something to happen.
    private var waiting = false
    /// Modes CFRunLoopAddCommonMode added, beyond the default mode.
    private var addedModes: [String] = []
    private var runningMode = RunLoopModes.kCFRunLoopDefaultMode
    /// Foundation's own work at points of each pass, NSNotificationQueue's:
    /// called with each activity the observers are, and with beforeWaiting
    /// before each timer that fires, as Darwin's loop sleeps (and wakes at
    /// once) to fire it. After the observers; on the loop's thread.
    private var passHook: ((UInt) -> Void)?
    private let mutex = UnsafeMutablePointer<pthread_mutex_t>.allocate(capacity: 1)
    private let wakeFile = eventfd(0, Int32(EFD_CLOEXEC | EFD_NONBLOCK))

    let isMain: Bool

    /// Whether this run loop drains the main dispatch queue.
    var servesMainQueue: Bool { isMain && MainDispatchQueue.port >= 0 }

    init(isMain: Bool = false) {
        self.isMain = isMain
        pthread_mutex_init(mutex, nil)
        let object = Storage.allocate(UnsafeMutableRawPointer(RunLoops.runLoopClass))!
        Storage.set(object, self)
        self.object = object
    }

    /// An input source added or removed: one of another library's, such as
    /// an audio queue's on the run loop its app names.
    func addSource() {
        locked { ports += 1 }
        wakeUp()
    }
    func removeSource() {
        locked { ports = max(0, ports - 1) }
        wakeUp()
    }

    /// Whether the loop is asleep, waiting for a source, timer or wake-up.
    var isWaiting: Bool { locked { waiting } }

    /// Records a common mode; the default mode is one from the start.
    func addCommonMode(_ name: String) {
        guard name != RunLoopModes.kCFRunLoopDefaultMode, name != RunLoopModes.kCFRunLoopCommonModes else { return }
        locked { () -> Void in
            if !addedModes.contains(name) { addedModes.append(name) }
        }
    }

    /// The common modes added, beyond the default mode, in order.
    var commonModes: [String] { locked { addedModes } }

    private func locked<T>(_ body: () -> T) -> T {
        pthread_mutex_lock(mutex)
        defer { pthread_mutex_unlock(mutex) }
        return body()
    }

    /// Retains a timer once even when it is scheduled in several modes.
    func add(_ timer: id, modes: [String] = [RunLoopModes.kCFRunLoopDefaultMode]) {
        guard let storage = Timers.storage(timer), storage.isValid, !modes.isEmpty else { return }
        _ = ObjC.retain(timer)
        let added = locked {
            if let current = timerModes[timer] {
                timerModes[timer] = current.union(modes)
                return false
            }
            timers.append(timer)
            timerModes[timer] = Set(modes)
            if !storage.runLoops.contains(where: { $0 === self }) { storage.runLoops.append(self) }
            return true
        }
        if !added { ObjC.release(timer) }
        wakeUp()
    }

    /// Returns true when the run loop no longer owns this timer.
    @discardableResult
    func remove(_ timer: id, mode: String? = nil) -> Bool {
        let removed = locked {
            guard let index = timers.firstIndex(of: timer) else { return false }
            if let mode, let remaining = timerModes[timer]?.subtracting([mode]), !remaining.isEmpty {
                timerModes[timer] = remaining
                return false
            }
            timers.remove(at: index)
            timerModes[timer] = nil
            return true
        }
        if removed { ObjC.release(timer) }
        return removed
    }

    private func matchesMode(_ timer: id, _ mode: String) -> Bool {
        guard let modes = timerModes[timer] else { return false }
        return modes.contains(mode) || (modes.contains(RunLoopModes.kCFRunLoopCommonModes)
            && (mode == RunLoopModes.kCFRunLoopDefaultMode || addedModes.contains(mode)))
    }

    func contains(_ timer: id, mode: String) -> Bool { locked { matchesMode(timer, mode) } }
    var mode: String { locked { runningMode } }

    func add(observer: id) {
        // Retained first, as a timer is.
        _ = ObjC.retain(observer)
        let added = locked {
            guard !observers.contains(observer) else { return false }
            observers.append(observer)
            return true
        }
        if !added { ObjC.release(observer) }
    }

    func remove(observer: id) {
        let removed = locked {
            guard let index = observers.firstIndex(of: observer) else { return false }
            observers.remove(at: index)
            return true
        }
        if removed { ObjC.release(observer) }
    }

    func contains(observer: id) -> Bool { locked { observers.contains(observer) } }

    /// Runs a block on the loop's next pass. Safe from any thread.
    func perform(_ block: id) {
        guard let copied = ObjC.retainBlock(block) else { return }
        locked { blocks.append(copied) }
        wakeUp()
    }

    /// Runs Foundation's own work on the loop's next pass. Safe from any thread.
    func perform(work body: @escaping () -> Void) {
        locked { work.append(body) }
        wakeUp()
    }

    /// Sets Foundation's pass hook, which lasts as long as the loop.
    func setPassHook(_ hook: @escaping (UInt) -> Void) { locked { passHook = hook } }

    private func runPassHook(_ activity: UInt) {
        guard let hook = locked({ passHook }) else { return }
        ObjC.autoreleasepool { hook(activity) }
    }

    /// Calls the observers of `activity`, in their order; an observer that
    /// does not repeat is removed after its first call.
    private func notify(_ activity: UInt) {
        notifyObservers(activity)
        runPassHook(activity)
    }

    private func notifyObservers(_ activity: UInt) {
        let observing = locked { observers.filter { RunLoopObservers.activities($0) & activity != 0 } }
            .sorted { RunLoopObservers.order($0) < RunLoopObservers.order($1) }
        for observer in observing {
            _ = ObjC.retain(observer)
            ObjC.autoreleasepool { RunLoopObservers.call(observer, activity) }
            if !RunLoopObservers.repeats(observer) { remove(observer: observer) }
            ObjC.release(observer)
        }
    }

    /// Runs the blocks performed so far; whether there were any.
    private func runBlocks() -> Bool {
        // Each is taken from the list as its turn comes, so one that runs
        // the loop again (waiting on a task, say) finds the rest still
        // there: a task's end queued behind it would otherwise wait for it
        // to return, and it for the task's end. Only those performed so
        // far run in this pass.
        var (blockCount, workCount) = locked { (blocks.count, work.count) }
        let any = blockCount > 0 || workCount > 0
        while blockCount > 0 {
            blockCount -= 1
            guard let block = locked({ blocks.isEmpty ? nil : blocks.removeFirst() }) else { break }
            ObjC.autoreleasepool { Blocks.invoke(block, as: (@convention(c) (id) -> Void).self)(block) }
            ObjC.release(block)
        }
        while workCount > 0 {
            workCount -= 1
            guard let body = locked({ work.isEmpty ? nil : work.removeFirst() }) else { break }
            ObjC.autoreleasepool { body() }
        }
        return any
    }

    func snapshotTimers(in mode: String? = nil) -> [id] {
        locked { mode.map { mode in timers.filter { matchesMode($0, mode) } } ?? timers }
    }

    func stop() {
        locked { stopRequested = true }
        wakeUp()
    }

    func wakeUp() {
        _ = eventfd_write(wakeFile, 1)
    }

    /// Runs timers until `limit` (absolute time), a stop, or no timers.
    /// With `waitWhenEmpty`, running out of timers waits for `limit` instead,
    /// as a Darwin run loop with an input source does; without it given,
    /// the main loop and one with an input source wait.
    func run(until limit: Double, mode: String = RunLoopModes.kCFRunLoopDefaultMode,
             returnAfterSourceHandled: Bool = false, waitWhenEmpty: Bool? = nil) -> Result {
        let previousMode = locked {
            let previous = runningMode
            runningMode = mode
            return previous
        }
        defer { locked { runningMode = previousMode } }
        notify(RunLoopActivity.entry)
        let result = runPasses(until: limit, mode: mode, returnAfterSourceHandled: returnAfterSourceHandled, waitWhenEmpty: waitWhenEmpty)
        notify(RunLoopActivity.exit)
        return result
    }

    private func runPasses(until limit: Double, mode: String, returnAfterSourceHandled: Bool, waitWhenEmpty: Bool?) -> Result {
        // Darwin's loop sleeps on each pass, waking at once for a timer or
        // the main queue's work already there, and tells its observers
        // beforeWaiting and afterWaiting about it; apps hang work on those,
        // such as handing a cooperative thread its turn. A run with no time
        // to wait only polls, and tells them nothing.
        let polling = limit <= absoluteTimeNow()
        // As Darwin's: the main queue's work is taken without that sleep
        // only when the pass before took none, so the first pass of a run
        // sleeps, and so does every pass while the queue keeps having work.
        var drainedLastPass = true
        // Timers due together fire after one wake-up.
        var firedLastPass = false
        var firstPass = true
        var registrationDeadline: Double?
        while true {
            let handled = runBlocks()
            // A worker can announce its loop in the initial block and let
            // another thread install the first source. Allow one bounded
            // handoff on an unbounded run, never on a poll or timed run.
            if firstPass && handled && !limit.isFinite && !isMain && waitWhenEmpty == nil {
                registrationDeadline = absoluteTimeNow() + 0.1
            }
            firstPass = false
            if handled, returnAfterSourceHandled {
                // A block may enqueue another block on every pass. AppKit
                // polls with returnAfterSourceHandled, so give the main
                // queue a turn before returning, just as we do for timers.
                if servesMainQueue, MainDispatchQueue.isReady() {
                    MainDispatchQueue.drain()
                }
                fireDueTimers(in: mode)
                return .handledSource
            }
            notify(RunLoopActivity.beforeTimers)
            if servesMainQueue, MainDispatchQueue.isReady() {
                if !polling, drainedLastPass { sleepAndWake() }
                drainedLastPass = true
                firedLastPass = false
                MainDispatchQueue.drain()
                if returnAfterSourceHandled {
                    // Timers come due while the main queue keeps it busy too,
                    // as on Darwin, where each wake-up fires the timers due.
                    fireDueTimers(in: mode)
                    return .handledSource
                }
            } else {
                drainedLastPass = false
            }
            // A timer invalidated without the run loop hearing of it would
            // otherwise come due forever. It is released with the mutex
            // unlocked: the last release runs its context's release
            // callback, the app's code.
            var invalid: [id] = []
            let next: (timer: id?, fire: Double)? = locked {
                if stopRequested {
                    stopRequested = false
                    return nil
                }
                let split = timers.split { !Timers.isValid($0) }
                if !split.removed.isEmpty {
                    timers = split.kept
                    invalid = split.removed
                    for timer in invalid { timerModes[timer] = nil }
                }
                // Retained while the loop looks at it: another thread may
                // invalidate it, taking it from the loop.
                let due = timers.lazy.filter { self.matchesMode($0, mode) }.min { Timers.fireDate($0) < Timers.fireDate($1) }
                if let due { _ = ObjC.retain(due) }
                return (due, due.map(Timers.fireDate) ?? .infinity)
            }
            invalid.forEach { ObjC.release($0) }
            guard let next else { return .stopped }
            let now = absoluteTimeNow()
            guard let timer = next.timer else {
                // With no timers, a loop with an input source (and the
                // main one) waits for it, as Darwin's does; one with
                // nothing to wait for is finished. One that waited its
                // time out has timed out, as on Darwin.
                guard waitWhenEmpty ?? (isMain || locked { ports > 0 }) else {
                    guard let deadline = registrationDeadline, now < deadline else { return .finished }
                    wait(until: deadline)
                    continue
                }
                registrationDeadline = nil
                if now >= limit { return .timedOut }
                wait(until: limit)
                firedLastPass = false
                continue
            }

            if next.fire <= now {
                if polling || firedLastPass {
                    runPassHook(RunLoopActivity.beforeWaiting)
                } else {
                    sleepAndWake()
                }
                firedLastPass = true
                ObjC.autoreleasepool { Timers.fire(timer, from: self) }
                ObjC.release(timer)
                if returnAfterSourceHandled { return .handledSource }
                continue
            }
            ObjC.release(timer)
            if now >= limit { return .timedOut }
            wait(until: min(next.fire, limit))
            firedLastPass = false
        }
    }

    /// A pass that has work already there: Darwin's loop sleeps all the
    /// same, and wakes at once, so its observers hear beforeWaiting and
    /// afterWaiting.
    private func sleepAndWake() {
        notify(RunLoopActivity.beforeWaiting)
        notify(RunLoopActivity.afterWaiting)
    }

    /// When the next timer fires, after firing those due now: nil when the
    /// loop has no timers and nothing to wait for, the distant future when
    /// it has no timers but waits (the main loop, one with an input source).
    func limitDate(in mode: String) -> Double? {
        fireDueTimers(in: mode)
        if let next = snapshotTimers(in: mode).filter({ Timers.isValid($0) }).map(Timers.fireDate).min() { return next }
        return isMain || locked({ ports > 0 }) ? Dates.distantFuture : nil
    }

    /// Fires the timers due now, earliest first, each once.
    private func fireDueTimers(in mode: String) {
        let now = absoluteTimeNow()
        let due: [id] = locked {
            timers.filter { matchesMode($0, mode) && Timers.isValid($0) && Timers.fireDate($0) <= now }
                .sorted { Timers.fireDate($0) < Timers.fireDate($1) }
                .map { timer -> id in _ = ObjC.retain(timer); return timer }
        }
        for timer in due {
            if Timers.isValid(timer), Timers.fireDate(timer) <= now {
                ObjC.autoreleasepool { Timers.fire(timer, from: self) }
            }
            ObjC.release(timer)
        }
    }

    /// Sleeps until `deadline`, a wake-up or, on the main thread, work for
    /// the main queue.
    private func wait(until deadline: Double) {
        if locked({ stopRequested || !blocks.isEmpty || !work.isEmpty }) { return }
        notify(RunLoopActivity.beforeWaiting)
        defer { notify(RunLoopActivity.afterWaiting) }
        let remaining = deadline - absoluteTimeNow()
        // Milliseconds, rounded up so a timer is never woken for early.
        let timeout = remaining.isFinite ? Int32(min(max(ceil(remaining * 1000), 0), Double(Int32.max))) : -1
        var files = [pollfd(fd: wakeFile, events: Int16(POLLIN), revents: 0)]
        if servesMainQueue { files.append(pollfd(fd: MainDispatchQueue.port, events: Int16(POLLIN), revents: 0)) }
        locked { waiting = true }
        _ = poll(&files, nfds_t(files.count), timeout)
        locked { waiting = false }
        var value: eventfd_t = 0
        _ = eventfd_read(wakeFile, &value)
    }
}

/// The main dispatch queue, drained by the main run loop through the
/// hooks libdispatch gives CoreFoundation's run loop. Its port is a file
/// descriptor that becomes readable when the queue has work.
enum MainDispatchQueue {
    typealias Callback = @convention(c) (UnsafeMutableRawPointer?) -> Void
    nonisolated(unsafe) static var port: Int32 = -1
    nonisolated(unsafe) static var callback: Callback?

    /// Binds libdispatch's hooks, which libSystem re-exports.
    static func load(_ lookup: (String) -> UnsafeMutableRawPointer?) {
        typealias GetPort = @convention(c) () -> Int32
        guard let getPort = lookup("__dispatch_get_main_queue_port_4CF"),
              let callback = lookup("__dispatch_main_queue_callback_4CF") else { return }
        self.callback = unsafeBitCast(callback, to: Callback.self)
        port = unsafeBitCast(getPort, to: GetPort.self)()
    }

    static func isReady() -> Bool {
        var file = pollfd(fd: port, events: Int16(POLLIN), revents: 0)
        return poll(&file, 1, 0) > 0
    }

    static func drain() {
        callback?(nil)
    }
}

enum RunLoops {
    nonisolated(unsafe) static var runLoopClass: Class!
    nonisolated(unsafe) static var mainThread: pthread_t?

    static let key: pthread_key_t = {
        var key = pthread_key_t()
        pthread_key_create(&key, nil)
        return key
    }()

    /// The run loop of the thread that started the program.
    /// Made once, whichever thread asks first: a thread waiting on a task
    /// performs onto it, possibly before the main thread has run it, and
    /// two loops would leave that work on one nothing runs.
    nonisolated(unsafe) static let mainLoop = RunLoopState(isMain: true)

    static var current: RunLoopState {
        if let mainThread, pthread_equal(mainThread, pthread_self()) != 0 {
            return mainLoop
        }
        if let pointer = pthread_getspecific(key) {
            return Unmanaged<RunLoopState>.fromOpaque(pointer).takeUnretainedValue()
        }
        // One a perform onto this thread made, or a new one.
        let storage = Threads.storage(Threads.current)
        let created = storage?.runLoop ?? RunLoopState()
        storage?.runLoop = created
        pthread_setspecific(key, Unmanaged.passRetained(created).toOpaque())
        return created
    }

    static func state(_ object: id?) -> RunLoopState? {
        Storage.get(object, as: RunLoopState.self)
    }

}

/// Run loop mode names. NSRunLoop's and CFRunLoop's are the same objects.
@ObjCConstants
enum RunLoopModes {
    static let NSDefaultRunLoopMode = "kCFRunLoopDefaultMode"
    static let NSRunLoopCommonModes = "kCFRunLoopCommonModes"
    static let kCFRunLoopDefaultMode = NSDefaultRunLoopMode
    static let kCFRunLoopCommonModes = NSRunLoopCommonModes

    static func name(_ mode: id?) -> String { Strings.value(of: mode) ?? kCFRunLoopDefaultMode }

    static func names(_ modes: id?, fallback: String = kCFRunLoopDefaultMode) -> [String] {
        guard let modes else { return [fallback] }
        return Arrays.elements(modes).compactMap { Strings.value(of: $0) }
    }
}

/// NSRunLoop.
@ObjCClass("NSRunLoop")
public final class NSRunLoop: NSObject {
    /// Set-up after the class is defined.
    override public class func didDefineObjCClass(_ cls: ObjCClass) {
        RunLoops.runLoopClass = cls.storage
    }

    private var state: RunLoopState? { RunLoops.state(objcObject) }

    @ObjCClassMethod("currentRunLoop")
    static func current() -> UnsafeMutableRawPointer? { RunLoops.current.object }

    @ObjCClassMethod("mainRunLoop")
    static func main() -> UnsafeMutableRawPointer? { RunLoops.mainLoop.object }

    // Run loops live as long as their thread.
    @ObjCMethod("retain") func retain() -> UnsafeMutableRawPointer { objcObject }
    @ObjCMethod("release", types: "Vv16@0:8") func release() {}
    @ObjCMethod("autorelease") func autorelease() -> UnsafeMutableRawPointer { objcObject }

    @ObjCMethod("_cfTypeID") func cfTypeID() -> UInt { CFTypeIDs.runLoop }

    @ObjCMethod("getCFRunLoop")
    func cfRunLoop() -> UnsafeMutableRawPointer { objcObject }

    @ObjCMethod("currentMode")
    func currentMode() -> UnsafeMutableRawPointer? { state.map { Strings.autoreleased($0.mode) } }

    /// The timer records the run loop, so invalidating it takes it out.
    @ObjCMethod("addTimer:forMode:")
    func add(_ timer: ObjCObject, forMode mode: ObjCObject?) {
        if let state, Timers.isValid(timer.id) { state.add(timer.id, modes: [RunLoopModes.name(mode?.id)]) }
    }

    /// Sends the selector to the target on the loop's next pass, as a
    /// perform request. The requested order is currently ignored.
    @ObjCMethod("performSelector:target:argument:order:modes:")
    func perform(_ selector: ObjCSelector, target: ObjCObject?, argument: ObjCObject?, order: UInt, modes: ObjCObject?) {
        guard let state, let target else { return }
        let request = Timers.make(TimerStorage(fireDate: absoluteTimeNow(), interval: 0, repeats: false, target: target.id,
                                               selector: selector.pointer.assumingMemoryBound(to: CChar.self), userInfo: nil, block: nil,
                                               argument: argument?.id, isPerformRequest: true))
        state.add(request, modes: RunLoopModes.names(modes?.id))
        ObjC.release(request)
    }

    @ObjCMethod("cancelPerformSelector:target:argument:")
    func cancelPerform(_ selector: ObjCSelector?, target: ObjCObject?, argument: ObjCObject?) {
        state?.cancelPerformRequests {
            $0.target == target?.id && UnsafeRawPointer($0.selector) == selector?.pointer && $0.argument == argument?.id
        }
    }

    @ObjCMethod("cancelPerformSelectorsWithTarget:")
    func cancelPerforms(target: ObjCObject?) {
        state?.cancelPerformRequests { $0.target == target?.id }
    }

    /// Runs a block on the loop's next pass; the loop runs one mode here.
    @ObjCMethod("performBlock:")
    func perform(block: ObjCObject?) {
        if let block { state?.perform(block.id) }
    }

    @ObjCMethod("performInModes:block:")
    func perform(inModes modes: ObjCObject?, block: ObjCObject?) {
        if let block { state?.perform(block.id) }
    }

    /// Runs until nothing is left to run. Stopping does not end -run.
    @ObjCMethod("run")
    func run() {
        guard let state else { return }
        while state.run(until: .infinity) != .finished {}
    }

    /// Runs until `date`. Apps' run loops always have input sources on
    /// Darwin, so this lasts until `date` even when no timers remain.
    @ObjCMethod("runUntilDate:")
    func run(until date: NSDate) {
        guard let state else { return }
        let limit = date.date.timeIntervalSinceReferenceDate
        while true {
            let result = state.run(until: limit, waitWhenEmpty: true)
            if result == .finished || result == .timedOut { return }
        }
    }

    /// Timers are not input sources, so a run with only timers lasts until
    /// `date`, as on Darwin. NO when there is nothing to run. A nil date is
    /// one past: a single pass, without waiting.
    @ObjCMethod("runMode:beforeDate:")
    func run(mode: ObjCObject?, before date: NSDate?) -> Bool {
        let name = RunLoopModes.name(mode?.id)
        guard let state, !state.snapshotTimers(in: name).isEmpty || state.servesMainQueue || state.ports > 0 else { return false }
        let limit = date?.date.timeIntervalSinceReferenceDate ?? -.infinity
        let result = state.run(until: limit, mode: name, waitWhenEmpty: state.ports > 0)
        return result != .finished
    }

    /// One pass for input in the specified mode, until `date`.
    @ObjCMethod("acceptInputForMode:beforeDate:")
    func acceptInput(forMode mode: ObjCObject?, before date: NSDate?) { _ = run(mode: mode, before: date) }

    /// Fires the timers due, then answers when the next one fires: nil for a
    /// loop with nothing to run, the distant future for one with no timers
    /// that waits all the same (the main loop, one with a port).
    @ObjCMethod("limitDateForMode:")
    func limitDate(forMode mode: ObjCObject?) -> UnsafeMutableRawPointer? {
        state?.limitDate(in: RunLoopModes.name(mode?.id)).flatMap { Dates.autoreleased($0) }
    }

    /// A Distributed Objects server's set-up, which has nothing to do here.
    @ObjCMethod("configureAsServer") func configureAsServer() {}

    /// No messages arrive on ports, but one keeps the loop running.
    @ObjCMethod("addPort:forMode:") func add(port: ObjCObject?, forMode mode: ObjCObject?) { state?.ports += 1 }
    @ObjCMethod("removePort:forMode:")
    func remove(port: ObjCObject?, forMode mode: ObjCObject?) { if let state, state.ports > 0 { state.ports -= 1 } }
}

// MARK: - CFRunLoop

@c(_CFRunLoopGetCurrent)
public func CFRunLoopGetCurrent() -> UnsafeMutableRawPointer? {
    RunLoops.current.object
}

@c(_CFRunLoopGetMain)
public func CFRunLoopGetMain() -> UnsafeMutableRawPointer? {
    RunLoops.mainLoop.object
}

/// Runs the current thread's run loop until it is stopped or finished.
@c(_CFRunLoopRun)
public func CFRunLoopRun() {
    let state = RunLoops.current
    while true {
        let result = state.run(until: .infinity)
        if result == .stopped || result == .finished { return }
    }
}

@DarwinC("_CFRunLoopRunInMode")
public func CFRunLoopRunInMode(_ mode: UnsafeMutableRawPointer?, _ seconds: Double,
                               _ returnAfterSourceHandled: Bool) -> Int32 {
    // A loop with an input source waits for it, as on Darwin.
    let state = RunLoops.current
    return state.run(until: absoluteTimeNow() + seconds, mode: RunLoopModes.name(mode), returnAfterSourceHandled: returnAfterSourceHandled,
                     waitWhenEmpty: state.ports > 0 ? true : nil).rawValue
}

/// Perry's own: another library's input source on a run loop, which keeps
/// it waiting rather than finished when it has nothing else. Audio queues
/// add one to the run loop their app names for callbacks.
@c(_perry_CFRunLoopAddInputSource)
public func perry_CFRunLoopAddInputSource(_ runLoop: UnsafeMutableRawPointer?) {
    RunLoops.state(runLoop)?.addSource()
}

@c(_perry_CFRunLoopRemoveInputSource)
public func perry_CFRunLoopRemoveInputSource(_ runLoop: UnsafeMutableRawPointer?) {
    RunLoops.state(runLoop)?.removeSource()
}

/// An NSTimer is a CFRunLoopTimer.
@c(_CFRunLoopAddTimer)
public func CFRunLoopAddTimer(_ runLoop: UnsafeMutableRawPointer?, _ timer: UnsafeMutableRawPointer?,
                              _ mode: UnsafeMutableRawPointer?) {
    guard let state = RunLoops.state(runLoop), let timer else { return }
    state.add(timer, modes: [RunLoopModes.name(mode)])
}

/// When the mode's next timer fires, or zero when it has none.
@DarwinC("_CFRunLoopGetNextTimerFireDate")
public func CFRunLoopGetNextTimerFireDate(_ runLoop: UnsafeMutableRawPointer?, _ mode: UnsafeMutableRawPointer?) -> Double {
    guard let state = RunLoops.state(runLoop) else { return 0 }
    return state.snapshotTimers(in: RunLoopModes.name(mode)).filter { Timers.isValid($0) }.map(Timers.fireDate).min() ?? 0
}

@c(_CFRunLoopRemoveTimer)
public func CFRunLoopRemoveTimer(_ runLoop: UnsafeMutableRawPointer?, _ timer: UnsafeMutableRawPointer?,
                                 _ mode: UnsafeMutableRawPointer?) {
    guard let state = RunLoops.state(runLoop), let timer else { return }
    if state.remove(timer, mode: RunLoopModes.name(mode)) {
        Timers.storage(timer)?.runLoops.removeAll { $0 === state }
    }
}

// MARK: - CFRunLoopTimer

/// A CFRunLoopTimer is an NSTimer, toll-free bridged: one that repeats when
/// its interval is positive. The context is { version, info, retain,
/// release, copyDescription }; the timer keeps info until it goes away.
@DarwinC("_CFRunLoopTimerCreate")
public func CFRunLoopTimerCreate(_ allocator: UnsafeMutableRawPointer?, _ fireDate: Double, _ interval: Double,
                                 _ flags: UInt, _ order: Int,
                                 _ callout: (@convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> Void)?,
                                 _ context: UnsafeRawPointer?) -> UnsafeMutableRawPointer? {
    typealias Retain = @convention(c) (UnsafeRawPointer?) -> UnsafeRawPointer?
    let storage = TimerStorage(fireDate: fireDate, interval: interval > 0 ? Timers.clamp(interval) : 0,
                               repeats: interval > 0, target: nil, selector: nil, userInfo: nil, block: nil)
    var info = context?.load(fromByteOffset: DarwinLayout.contextInfo, as: UnsafeMutableRawPointer?.self)
    if let retain = context?.load(fromByteOffset: DarwinLayout.contextRetain, as: Retain?.self) {
        info = UnsafeMutableRawPointer(mutating: retain(info))
    }
    storage.callout = callout
    storage.info = info
    storage.releaseInfo = context?.load(fromByteOffset: DarwinLayout.contextRelease, as: TimerStorage.Release?.self)
    storage.retainInfo = context?.load(fromByteOffset: DarwinLayout.contextRetain, as: UnsafeRawPointer?.self)
    storage.copyDescription = context?.load(fromByteOffset: DarwinLayout.contextRelease + MemoryLayout<UnsafeRawPointer>.size,
                                            as: UnsafeRawPointer?.self)
    RunLoopTimerExtras.set(order: order, of: storage)
    return Timers.make(storage)
}

/// void CFRunLoopTimerGetContext(timer, CFRunLoopTimerContext *): the
/// context the timer was made with, version 0; all zero for a timer made
/// without one.
@c(_CFRunLoopTimerGetContext)
public func CFRunLoopTimerGetContext(_ timer: UnsafeMutableRawPointer?, _ context: UnsafeMutableRawPointer?) {
    guard let context else { return }
    let word = MemoryLayout<UnsafeRawPointer>.size
    context.initializeMemory(as: UInt8.self, repeating: 0, count: word * 5)
    guard let storage = Timers.storage(timer) else { return }
    context.storeBytes(of: storage.info, toByteOffset: DarwinLayout.contextInfo, as: UnsafeMutableRawPointer?.self)
    context.storeBytes(of: storage.retainInfo, toByteOffset: DarwinLayout.contextRetain, as: UnsafeRawPointer?.self)
    context.storeBytes(of: storage.releaseInfo.map { unsafeBitCast($0, to: UnsafeRawPointer.self) },
                       toByteOffset: DarwinLayout.contextRelease, as: UnsafeRawPointer?.self)
    context.storeBytes(of: storage.copyDescription, toByteOffset: DarwinLayout.contextRelease + word, as: UnsafeRawPointer?.self)
}

/// The block is called with the timer.
@DarwinC("_CFRunLoopTimerCreateWithHandler")
public func CFRunLoopTimerCreateWithHandler(_ allocator: UnsafeMutableRawPointer?, _ fireDate: Double, _ interval: Double,
                                            _ flags: UInt, _ order: Int,
                                            _ block: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    let storage = TimerStorage(fireDate: fireDate, interval: interval > 0 ? Timers.clamp(interval) : 0,
                               repeats: interval > 0, target: nil, selector: nil, userInfo: nil, block: block)
    RunLoopTimerExtras.set(order: order, of: storage)
    return Timers.make(storage)
}

@DarwinC("_CFRunLoopTimerSetNextFireDate")
public func CFRunLoopTimerSetNextFireDate(_ timer: UnsafeMutableRawPointer?, _ fireDate: Double) {
    guard let storage = Timers.storage(timer), storage.isValid else { return }
    storage.fireDate = fireDate
    storage.runLoops.forEach { $0.wakeUp() }
}

@DarwinC("_CFRunLoopTimerGetNextFireDate")
public func CFRunLoopTimerGetNextFireDate(_ timer: UnsafeMutableRawPointer?) -> Double {
    Timers.storage(timer)?.fireDate ?? 0
}

@DarwinC("_CFRunLoopTimerGetInterval")
public func CFRunLoopTimerGetInterval(_ timer: UnsafeMutableRawPointer?) -> Double {
    guard let storage = Timers.storage(timer), storage.repeats else { return 0 }
    return storage.interval
}

@c(_CFRunLoopTimerDoesRepeat)
public func CFRunLoopTimerDoesRepeat(_ timer: UnsafeMutableRawPointer?) -> Bool {
    Timers.storage(timer)?.repeats ?? false
}

@c(_CFRunLoopTimerIsValid)
public func CFRunLoopTimerIsValid(_ timer: UnsafeMutableRawPointer?) -> Bool {
    guard let timer else { return false }
    return Timers.isValid(timer)
}

@c(_CFRunLoopTimerInvalidate)
public func CFRunLoopTimerInvalidate(_ timer: UnsafeMutableRawPointer?) {
    guard let timer else { return }
    Timers.invalidate(timer)
}

@c(_CFRunLoopContainsTimer)
public func CFRunLoopContainsTimer(_ runLoop: UnsafeMutableRawPointer?, _ timer: UnsafeMutableRawPointer?,
                                   _ mode: UnsafeMutableRawPointer?) -> Bool {
    guard let state = RunLoops.state(runLoop), let timer, let storage = Timers.storage(timer) else { return false }
    return storage.isValid && state.contains(timer, mode: RunLoopModes.name(mode))
}

/// The mode the run loop is running in, +1.
@c(_CFRunLoopCopyCurrentMode)
public func CFRunLoopCopyCurrentMode(_ loop: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    RunLoops.state(loop).map { Strings.make($0.mode) }
}

/// The modes the run loop has, +1: the default mode, then the common modes
/// CFRunLoopAddCommonMode added.
@c(_CFRunLoopCopyAllModes)
public func CFRunLoopCopyAllModes(_ loop: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    let added = (RunLoops.state(loop)?.commonModes ?? []).map(Strings.make)
    defer { added.forEach { ObjC.release($0) } }
    return Arrays.make([RunLoopModes.NSDefaultRunLoopModeObject] + added)
}

@c(_CFRunLoopStop)
public func CFRunLoopStop(_ runLoop: UnsafeMutableRawPointer?) {
    RunLoops.state(runLoop)?.stop()
}

@c(_CFRunLoopWakeUp)
public func CFRunLoopWakeUp(_ runLoop: UnsafeMutableRawPointer?) {
    RunLoops.state(runLoop)?.wakeUp()
}

// MARK: - Observers and blocks

/// CFRunLoopActivity.
enum RunLoopActivity {
    static let entry: UInt = 1 << 0
    static let beforeTimers: UInt = 1 << 1
    static let beforeSources: UInt = 1 << 2
    static let beforeWaiting: UInt = 1 << 5
    static let afterWaiting: UInt = 1 << 6
    static let exit: UInt = 1 << 7
}

/// A CFRunLoopObserver: the activities it watches, and a block or a
/// callout with its context's info.
final class RunLoopObserverStorage {
    typealias Callout = @convention(c) (id?, UInt, UnsafeMutableRawPointer?) -> Void
    typealias Release = @convention(c) (UnsafeRawPointer?) -> Void

    let activities: UInt
    let repeats: Bool
    let order: Int
    let block: id?
    let callout: Callout?
    let info: UnsafeMutableRawPointer?
    let release: Release?
    /// The context's retain and copyDescription callbacks, given back by
    /// CFRunLoopObserverGetContext.
    var retainInfo: UnsafeRawPointer?
    var copyDescription: UnsafeRawPointer?
    var valid = true

    init(activities: UInt, repeats: Bool, order: Int, block: id?, callout: Callout?, info: UnsafeMutableRawPointer?,
         release: Release?) {
        (self.activities, self.repeats, self.order) = (activities, repeats, order)
        (self.block, self.callout, self.info, self.release) = (block.flatMap(ObjC.retainBlock), callout, info, release)
    }

    deinit {
        if let block { ObjC.release(block) }
        release?(info)
    }
}

enum RunLoopObservers {
    nonisolated(unsafe) static var observerClass: Class!

    static func storage(_ observer: id?) -> RunLoopObserverStorage? { Storage.get(observer, as: RunLoopObserverStorage.self) }
    static func activities(_ observer: id) -> UInt { storage(observer).map { $0.valid ? $0.activities : 0 } ?? 0 }
    static func order(_ observer: id) -> Int { storage(observer)?.order ?? 0 }
    static func repeats(_ observer: id) -> Bool { storage(observer)?.repeats ?? false }

    /// PERRY_RUNLOOP_TRACE: observers created, added and called.
    static let tracing = getenv("PERRY_RUNLOOP_TRACE") != nil
    nonisolated(unsafe) static var calls: [UInt: Int] = [:]

    static func trace(_ text: String) {
        _ = (text + "\n").withCString { Glibc.write(2, $0, strlen($0)) }
    }

    static func call(_ observer: id, _ activity: UInt) {
        guard let storage = storage(observer), storage.valid else { return }
        if tracing {
            let key = UInt(bitPattern: observer)
            let count = (calls[key] ?? 0) + 1
            calls[key] = count
            if count <= 3 || count % 1000 == 0 {
                let target = storage.callout.map { String(UInt(bitPattern: unsafeBitCast($0, to: UnsafeRawPointer.self)), radix: 16) } ?? "block"
                trace("perry: runloop observer \(String(key, radix: 16)) activity \(activity) order \(storage.order) call #\(count) callout \(target)")
            }
        }
        if let block = storage.block {
            Blocks.invoke(block, as: (@convention(c) (id, id?, UInt) -> Void).self)(block, observer, activity)
        } else {
            storage.callout?(observer, activity, storage.info)
        }
    }

    static func make(_ storage: RunLoopObserverStorage) -> id? {
        guard let object = Storage.allocate(UnsafeMutableRawPointer(observerClass)) else { return nil }
        Storage.set(object, storage)
        return object
    }
}

@ObjCClass("__NSCFRunLoopObserver")
final class NSCFRunLoopObserver: NSObject {
    override class func didDefineObjCClass(_ cls: ObjCClass) {
        NSObject.registerObjCCategoryStorageAllocated(cls)
        RunLoopObservers.observerClass = cls.storage
    }

    @ObjCMethod("_cfTypeID") func cfTypeID() -> UInt { CFRunLoopObserverGetTypeID() }

    @ObjCMethod("dealloc")
    func dealloc() {
        Storage.set(objcObject, nil)
        ObjC.superDealloc(objcObject, from: RunLoopObservers.observerClass)
    }
}

@c(_CFRunLoopObserverCreateWithHandler)
public func CFRunLoopObserverCreateWithHandler(_ allocator: UnsafeMutableRawPointer?, _ activities: UInt, _ repeats: Bool,
                                               _ order: Int, _ block: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    RunLoopObservers.make(RunLoopObserverStorage(activities: activities, repeats: repeats, order: order, block: block,
                                                 callout: nil, info: nil, release: nil))
}

/// The context is { version, info, retain, release, copyDescription }.
@c(_CFRunLoopObserverCreate)
public func CFRunLoopObserverCreate(_ allocator: UnsafeMutableRawPointer?, _ activities: UInt, _ repeats: Bool, _ order: Int,
                                    _ callout: (@convention(c) (UnsafeMutableRawPointer?, UInt, UnsafeMutableRawPointer?) -> Void)?,
                                    _ context: UnsafeRawPointer?) -> UnsafeMutableRawPointer? {
    typealias Retain = @convention(c) (UnsafeRawPointer?) -> UnsafeRawPointer?
    var info = context?.load(fromByteOffset: DarwinLayout.contextInfo, as: UnsafeMutableRawPointer?.self)
    if let retain = context?.load(fromByteOffset: DarwinLayout.contextRetain, as: Retain?.self) {
        info = UnsafeMutableRawPointer(mutating: retain(info))
    }
    let release = context?.load(fromByteOffset: DarwinLayout.contextRelease, as: RunLoopObserverStorage.Release?.self)
    let storage = RunLoopObserverStorage(activities: activities, repeats: repeats, order: order, block: nil,
                                         callout: callout, info: info, release: release)
    storage.retainInfo = context?.load(fromByteOffset: DarwinLayout.contextRetain, as: UnsafeRawPointer?.self)
    storage.copyDescription = context?.load(fromByteOffset: DarwinLayout.contextRelease + DarwinLayout.word,
                                            as: UnsafeRawPointer?.self)
    return RunLoopObservers.make(storage)
}

/// Every mode is the same run loop here.
@c(_CFRunLoopAddObserver)
public func CFRunLoopAddObserver(_ runLoop: UnsafeMutableRawPointer?, _ observer: UnsafeMutableRawPointer?,
                                 _ mode: UnsafeMutableRawPointer?) {
    guard let observer else { return }
    if RunLoopObservers.tracing {
        let storage = RunLoopObservers.storage(observer)
        RunLoopObservers.trace("perry: runloop add observer \(UInt(bitPattern: observer)) activities \(storage?.activities ?? 0) order \(storage?.order ?? 0) on \(runLoop == RunLoops.mainLoop.object ? "main" : "other")")
    }
    RunLoops.state(runLoop)?.add(observer: observer)
}

@c(_CFRunLoopRemoveObserver)
public func CFRunLoopRemoveObserver(_ runLoop: UnsafeMutableRawPointer?, _ observer: UnsafeMutableRawPointer?,
                                    _ mode: UnsafeMutableRawPointer?) {
    guard let observer else { return }
    RunLoops.state(runLoop)?.remove(observer: observer)
}

@c(_CFRunLoopContainsObserver)
public func CFRunLoopContainsObserver(_ runLoop: UnsafeMutableRawPointer?, _ observer: UnsafeMutableRawPointer?,
                                      _ mode: UnsafeMutableRawPointer?) -> Bool {
    guard let observer else { return false }
    return RunLoops.state(runLoop)?.contains(observer: observer) ?? false
}

@c(_CFRunLoopObserverInvalidate)
public func CFRunLoopObserverInvalidate(_ observer: UnsafeMutableRawPointer?) {
    RunLoopObservers.storage(observer)?.valid = false
}

@c(_CFRunLoopObserverIsValid)
public func CFRunLoopObserverIsValid(_ observer: UnsafeMutableRawPointer?) -> Bool {
    RunLoopObservers.storage(observer)?.valid ?? false
}

@c(_CFRunLoopObserverGetActivities)
public func CFRunLoopObserverGetActivities(_ observer: UnsafeMutableRawPointer?) -> UInt {
    RunLoopObservers.storage(observer)?.activities ?? 0
}

/// Perry's C providers can enqueue a function on a Foundation run loop.
/// The caller owns the context until the function has run.
@c(_perry_CFRunLoopPerformFunction)
public func perry_CFRunLoopPerformFunction(_ runLoop: UnsafeMutableRawPointer?,
                                           _ function: (@convention(c) (UnsafeMutableRawPointer?) -> Void)?,
                                           _ context: UnsafeMutableRawPointer?) -> UInt8 {
    guard let state = RunLoops.state(runLoop), let function else { return 0 }
    let address = UInt(bitPattern: context)
    state.perform(work: { function(UnsafeMutableRawPointer(bitPattern: address)) })
    return 1
}

@c(_CFRunLoopPerformBlock)
public func CFRunLoopPerformBlock(_ runLoop: UnsafeMutableRawPointer?, _ mode: UnsafeMutableRawPointer?,
                                  _ block: UnsafeMutableRawPointer?) {
    guard let block else { return }
    RunLoops.state(runLoop)?.perform(block)
}

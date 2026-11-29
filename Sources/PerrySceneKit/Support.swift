import CPerryGeometry
import Glibc
import PerryObjCInterop

// libdispatch, the views' frame clock, and messages to a view's superclass,
// which is UIKit's or AppKit's.

/// libdispatch's main queue, which the views' frames run on.
enum Dispatch {
    typealias Function = @convention(c) (UnsafeMutableRawPointer?) -> Void
    typealias After = @convention(c) (UInt64.ObjCType, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, Function) -> Void
    typealias Time = @convention(c) (UInt64.ObjCType, Int64.ObjCType) -> UInt64
    nonisolated(unsafe) static var after: After?
    nonisolated(unsafe) static var time: Time?
    nonisolated(unsafe) static var main: UnsafeMutableRawPointer?

    static func load(_ lookup: (String) -> UnsafeMutableRawPointer?) -> Bool {
        guard let after = lookup("perry_native_dispatch_after_f"), let time = lookup("perry_native_dispatch_time"),
              let main = lookup("__dispatch_main_q") else { return false }
        self.after = unsafeBitCast(after, to: After.self)
        self.time = unsafeBitCast(time, to: Time.self)
        self.main = main
        return true
    }
}

/// Callbacks at a frame rate, while there are any: each subscriber on a
/// schedule of its own that advances by its interval, so a frame that
/// takes a while does not push the next ones back; the clock sleeps until
/// the soonest one is due. One that falls a whole interval behind starts
/// again from now. As UIKit's frame clock, on the main queue, with or
/// without a display.
enum Frames {
    final class Subscriber {
        let interval: Double
        var next: Double
        let tick: (Double) -> Void

        init(interval: Double, next: Double, tick: @escaping (Double) -> Void) {
            self.interval = interval
            self.next = next
            self.tick = tick
        }
    }

    nonisolated(unsafe) private static var subscribers: [ObjectIdentifier: Subscriber] = [:]
    nonisolated(unsafe) private static var running = false
    /// Early by this much is on time: dispatch wakes a little late or
    /// early, and a tick a hair early is better than one a frame late.
    private static let slack = 0.001

    static func add(_ owner: AnyObject, framesPerSecond: Int, _ tick: @escaping (Double) -> Void) {
        subscribers[ObjectIdentifier(owner)] = Subscriber(interval: 1 / Double(max(framesPerSecond, 1)), next: SKSupport.now(), tick: tick)
        guard !running else { return }
        running = true
        schedule(after: 0)
    }

    static func remove(_ owner: AnyObject) { subscribers[ObjectIdentifier(owner)] = nil }

    private static func schedule(after seconds: Double) {
        guard let after = Dispatch.after, let time = Dispatch.time, let main = Dispatch.main else { return }
        after(time(UInt64(0).objCArgument(), Int64(max(seconds, 0) * 1_000_000_000).objCArgument()).objCArgument(), main, nil) { _ in
            Frames.step()
        }
    }

    private static func step() {
        guard !subscribers.isEmpty else {
            running = false
            return
        }
        for subscriber in Array(subscribers.values) {
            let now = SKSupport.now()
            guard now >= subscriber.next - slack else { continue }
            subscriber.next += subscriber.interval
            if now - subscriber.next > subscriber.interval { subscriber.next = now + subscriber.interval }
            ObjCRuntime.autoreleasepool { subscriber.tick(now) }
        }
        guard let soonest = subscribers.values.map(\.next).min() else {
            running = false
            return
        }
        schedule(after: soonest - SKSupport.now())
    }
}

/// Messages to the superclass's implementation from a method defined on
/// `cls`, for the views, whose superclass is UIKit's or AppKit's.
enum Super {
    static func initialize(_ object: UnsafeMutableRawPointer, frame: CGRect, definedOn cls: ObjCClass) {
        var superInfo = (object, cls.pointer)
        typealias Send = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer?, CGRect.ObjCType) -> UnsafeMutableRawPointer?
        _ = withUnsafeMutablePointer(to: &superInfo) {
            unsafeBitCast(ObjCRuntime.msgSendSuper2, to: Send.self)(UnsafeMutableRawPointer($0), ObjCRuntime.selector("initWithFrame:"), frame.objCArgument())
        }
    }

    static func initialize(_ object: UnsafeMutableRawPointer, coder: NSObject, definedOn cls: ObjCClass) {
        var superInfo = (object, cls.pointer)
        typealias Send = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer?, UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer?
        _ = withUnsafeMutablePointer(to: &superInfo) {
            unsafeBitCast(ObjCRuntime.msgSendSuper2, to: Send.self)(UnsafeMutableRawPointer($0), ObjCRuntime.selector("initWithCoder:"),
                                                                    coder.objcObject)
        }
    }

    /// A message with one object argument and no result, such as
    /// -mouseDown:, passed on when the view doesn't take it.
    static func send(_ object: UnsafeMutableRawPointer, _ selector: String, _ argument: NSObject?, definedOn cls: ObjCClass) {
        var superInfo = (object, cls.pointer)
        typealias Send = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer?, UnsafeMutableRawPointer?) -> Void
        withUnsafeMutablePointer(to: &superInfo) {
            unsafeBitCast(ObjCRuntime.msgSendSuper2, to: Send.self)(UnsafeMutableRawPointer($0), ObjCRuntime.selector(selector), argument?.objcObject)
        }
    }
}

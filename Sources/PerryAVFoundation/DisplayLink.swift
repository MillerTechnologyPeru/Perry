import CPerryMedia
import Glibc
import PerryObjCInterop

// CoreVideo's display links, as Mac programs pace their drawing by a
// display's refresh: SDL's OpenGL windows wait for a link's callback before
// each swap. There is no display to follow here: a link is a thread of its
// own that calls its callback 60 times a second while it runs, with the
// times of the refresh it stands for.

/// CVReturn (*CVDisplayLinkOutputCallback)(CVDisplayLinkRef, const
/// CVTimeStamp *now, const CVTimeStamp *outputTime, CVOptionFlags flagsIn,
/// CVOptionFlags *flagsOut, void *context).
public typealias CVDisplayLinkOutputCallback = @convention(c) (
    UnsafeMutableRawPointer?, UnsafePointer<CVTimeStamp>?, UnsafePointer<CVTimeStamp>?, UInt64,
    UnsafeMutablePointer<UInt64>?, UnsafeMutableRawPointer?
) -> Int32

/// Swift imports CVDisplayLinkRef as an object. Its Objective-C and
/// CoreVideo references must share one lifetime, independent of the worker.
@ObjCClass("_PerryCVDisplayLink")
public final class DisplayLinkObject: NSObject {
    @ObjCMethod("dealloc")
    func dealloc() {
        _ = DisplayLink.link(objcObject)?.stop()
        DisplayLink.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: DisplayLinkObject.objCClass.pointer)
    }
}

final class DisplayLink: @unchecked Sendable {
    /// Refreshes a second, and the period's time scale.
    static let rate: Int64 = 60
    static let timeScale: Int32 = 1_000_000_000
    static var period: Int64 { Int64(timeScale) / rate }

    let lock = Lock()
    /// Held while the callback runs: stopping waits for it, as programs let
    /// go of what the callback uses right after they stop a link.
    let calling = Lock()
    // Both APIs install a single output. Snapshot it before invoking it so
    // a handler can replace itself without dropping its captured objects.
    typealias Output = (UnsafeMutableRawPointer, UnsafePointer<CVTimeStamp>, UnsafePointer<CVTimeStamp>,
                        UnsafeMutablePointer<UInt64>) -> Void
    private var output: Output?

    func setOutput(_ replacement: Output?) {
        var previous = replacement
        lock.withLock { swap(&output, &previous) }
    }
    var display: UInt32 = 0
    var running = false
    /// Counts starts, so a thread a stop has ended does not carry on for
    /// the start after it.
    var generation = 0
    static let states = StateTable<DisplayLink>()
    static func link(_ pointer: UnsafeMutableRawPointer?) -> DisplayLink? { states[pointer] }

    // Unretained. The object's dealloc drains an in-flight callback.
    let reference: UnsafeMutableRawPointer
    init(reference: UnsafeMutableRawPointer) { self.reference = reference }

    static func now() -> Int64 {
        var time = timespec()
        clock_gettime(CLOCK_MONOTONIC, &time)
        return Int64(time.tv_sec) * 1_000_000_000 + Int64(time.tv_nsec)
    }

    /// Nanoseconds as mach_absolute_time counts them: nanoseconds on x86,
    /// the 24 MHz of Apple's timers elsewhere (a timebase of 125/3).
    static func hostTicks(_ nanoseconds: Int64) -> UInt64 {
        #if arch(x86_64) || arch(i386)
        return UInt64(nanoseconds)
        #else
        return UInt64(nanoseconds / 125 * 3 + nanoseconds % 125 * 3 / 125)
        #endif
    }

    static func stamp(at time: Int64) -> CVTimeStamp {
        var stamp = CVTimeStamp()
        stamp.videoTimeScale = timeScale
        stamp.videoTime = time
        stamp.hostTime = hostTicks(time)
        stamp.rateScalar = 1
        stamp.videoRefreshPeriod = period
        // CVBase.h reserves bit 2 for SMPTE time, which we leave empty.
        let videoTimeValid: UInt64 = 1 << 0
        let hostTimeValid: UInt64 = 1 << 1
        let refreshPeriodValid: UInt64 = 1 << 3
        let rateScalarValid: UInt64 = 1 << 4
        stamp.flags = videoTimeValid | hostTimeValid | refreshPeriodValid | rateScalarValid
        return stamp
    }

    func start() -> Bool {
        let generation: Int? = lock.withLock {
            guard !running else { return nil }
            running = true
            self.generation += 1
            return self.generation
        }
        guard let generation else { return false }
        Background.run { self.run(generation) }
        return true
    }

    func stop() -> Bool {
        let stopped: Bool = lock.withLock {
            guard running else { return false }
            running = false
            return true
        }
        // A recursive lock: the callback itself may stop its link.
        if stopped { calling.withLock {} }
        return stopped
    }

    private func run(_ generation: Int) {
        var next = DisplayLink.now()
        while true {
            let carryOn: Bool = calling.withLock {
                let (active, callback) = lock.withLock { (running && self.generation == generation, output) }
                guard active else { return false }
                if let callback {
                    var now = DisplayLink.stamp(at: DisplayLink.now())
                    var output = DisplayLink.stamp(at: next + DisplayLink.period)
                    var flags: UInt64 = 0
                    callback(reference, &now, &output, &flags)
                }
                return true
            }
            guard carryOn else { return }
            next += DisplayLink.period
            let wait = next - DisplayLink.now()
            if wait > 0 {
                var time = timespec(tv_sec: Int(wait / 1_000_000_000), tv_nsec: Int(wait % 1_000_000_000))
                nanosleep(&time, nil)
            } else if wait < -DisplayLink.period * 4 {
                next = DisplayLink.now()        // far behind: start again from now
            }
        }
    }
}

@c(_CVGetCurrentHostTime)
public func CVGetCurrentHostTime() -> UInt64 {
    UInt64(DisplayLink.now())
}

@c(_CVGetHostClockFrequency)
public func CVGetHostClockFrequency() -> Double {
    Double(DisplayLink.timeScale)
}

@c(_CVGetHostClockMinimumTimeDelta)
public func CVGetHostClockMinimumTimeDelta() -> UInt32 {
    var resolution = timespec()
    guard clock_getres(CLOCK_MONOTONIC, &resolution) == 0 else { return 1 }
    let ticks = Int64(resolution.tv_sec) * Int64(DisplayLink.timeScale) + Int64(resolution.tv_nsec)
    return UInt32(clamping: ticks)
}

private let kCVReturnSuccess: Int32 = 0
private let kCVReturnInvalidArgument: Int32 = -6661
private let kCVReturnDisplayLinkAlreadyRunning: Int32 = -6671
private let kCVReturnDisplayLinkNotRunning: Int32 = -6672

private func makeDisplayLink(_ display: UInt32, _ out: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard let out else { return kCVReturnInvalidArgument }
    let object = NSObject(DisplayLinkObject.objCClass.pointer).newInstance()
    let link = DisplayLink(reference: object.objcObject)
    link.display = display
    DisplayLink.states.set(object.objcObject, link)
    out.pointee = ObjCRuntime.retain(object.objcObject)
    return kCVReturnSuccess
}

/// CVReturn CVDisplayLinkCreateWithActiveCGDisplays(CVDisplayLinkRef *).
@c(_CVDisplayLinkCreateWithActiveCGDisplays)
public func CVDisplayLinkCreateWithActiveCGDisplays(_ out: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    makeDisplayLink(0, out)
}

/// CVReturn CVDisplayLinkCreateWithCGDisplay(CGDirectDisplayID, CVDisplayLinkRef *).
@c(_CVDisplayLinkCreateWithCGDisplay)
public func CVDisplayLinkCreateWithCGDisplay(_ display: UInt32, _ out: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    makeDisplayLink(display, out)
}

@c(_CVDisplayLinkRetain)
public func CVDisplayLinkRetain(_ link: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    ObjCRuntime.retain(link)
}

@c(_CVDisplayLinkRelease)
public func CVDisplayLinkRelease(_ link: UnsafeMutableRawPointer?) {
    ObjCRuntime.release(link)
}

/// CVReturn CVDisplayLinkSetOutputCallback(CVDisplayLinkRef,
/// CVDisplayLinkOutputCallback, void *userInfo).
@c(_CVDisplayLinkSetOutputCallback)
public func CVDisplayLinkSetOutputCallback(_ link: UnsafeMutableRawPointer?, _ callback: CVDisplayLinkOutputCallback?,
                                           _ context: UnsafeMutableRawPointer?) -> Int32 {
    guard let link = DisplayLink.link(link) else { return kCVReturnInvalidArgument }
    link.setOutput(callback.map { function in
        { reference, now, output, flags in
            _ = function(reference, now, output, 0, flags, context)
        }
    })
    return kCVReturnSuccess
}

@c(_CVDisplayLinkSetOutputHandler)
public func CVDisplayLinkSetOutputHandler(_ link: UnsafeMutableRawPointer?, _ handler: UnsafeMutableRawPointer?) -> Int32 {
    guard let link = DisplayLink.link(link), let handler else { return kCVReturnInvalidArgument }
    typealias Invoke = @convention(c) (UnsafeMutableRawPointer, UnsafeMutableRawPointer, UnsafePointer<CVTimeStamp>,
                                       UnsafePointer<CVTimeStamp>, UInt64, UnsafeMutablePointer<UInt64>) -> Int32
    let block = ObjCBlock(objCArgument: handler)
    link.setOutput { reference, now, output, flags in
        _ = block.function(as: Invoke.self)(block.object, reference, now, output, 0, flags)
    }
    return kCVReturnSuccess
}

@c(_CVDisplayLinkStart)
public func CVDisplayLinkStart(_ link: UnsafeMutableRawPointer?) -> Int32 {
    guard let link = DisplayLink.link(link) else { return kCVReturnInvalidArgument }
    return link.start() ? kCVReturnSuccess : kCVReturnDisplayLinkAlreadyRunning
}

@c(_CVDisplayLinkStop)
public func CVDisplayLinkStop(_ link: UnsafeMutableRawPointer?) -> Int32 {
    guard let link = DisplayLink.link(link) else { return kCVReturnInvalidArgument }
    return link.stop() ? kCVReturnSuccess : kCVReturnDisplayLinkNotRunning
}

@c(_CVDisplayLinkIsRunning)
public func CVDisplayLinkIsRunning(_ link: UnsafeMutableRawPointer?) -> UInt8 {
    guard let link = DisplayLink.link(link) else { return 0 }
    return link.lock.withLock { link.running } ? 1 : 0
}

@c(_CVDisplayLinkSetCurrentCGDisplay)
public func CVDisplayLinkSetCurrentCGDisplay(_ link: UnsafeMutableRawPointer?, _ display: UInt32) -> Int32 {
    guard let link = DisplayLink.link(link) else { return kCVReturnInvalidArgument }
    link.lock.withLock { link.display = display }
    return kCVReturnSuccess
}

/// CVReturn CVDisplayLinkSetCurrentCGDisplayFromOpenGLContext(CVDisplayLinkRef,
/// CGLContextObj, CGLPixelFormatObj): every context is on the one display.
@c(_CVDisplayLinkSetCurrentCGDisplayFromOpenGLContext)
public func CVDisplayLinkSetCurrentCGDisplayFromOpenGLContext(_ link: UnsafeMutableRawPointer?, _ context: UnsafeMutableRawPointer?,
                                                              _ format: UnsafeMutableRawPointer?) -> Int32 {
    DisplayLink.link(link) == nil ? kCVReturnInvalidArgument : kCVReturnSuccess
}

@c(_CVDisplayLinkGetCurrentCGDisplay)
public func CVDisplayLinkGetCurrentCGDisplay(_ link: UnsafeMutableRawPointer?) -> UInt32 {
    guard let link = DisplayLink.link(link) else { return 0 }
    return link.lock.withLock { link.display }
}

/// CVReturn CVDisplayLinkGetCurrentTime(CVDisplayLinkRef, CVTimeStamp *):
/// the time now, while the link runs.
@c(_CVDisplayLinkGetCurrentTime)
public func CVDisplayLinkGetCurrentTime(_ link: UnsafeMutableRawPointer?, _ out: UnsafeMutablePointer<CVTimeStamp>?) -> Int32 {
    guard let link = DisplayLink.link(link), let out else { return kCVReturnInvalidArgument }
    guard link.lock.withLock({ link.running }) else { return kCVReturnDisplayLinkNotRunning }
    out.pointee = DisplayLink.stamp(at: DisplayLink.now())
    return kCVReturnSuccess
}

/// CVTime CVDisplayLinkGetNominalOutputVideoRefreshPeriod(CVDisplayLinkRef).
@c(_CVDisplayLinkGetNominalOutputVideoRefreshPeriod)
public func CVDisplayLinkGetNominalOutputVideoRefreshPeriod(_ link: UnsafeMutableRawPointer?) -> CVTime {
    guard link != nil else { return CVTime(timeValue: 0, timeScale: 0, flags: 1) }    // kCVTimeIsIndefinite
    return CVTime(timeValue: 1, timeScale: Int32(DisplayLink.rate), flags: 0)
}

/// double CVDisplayLinkGetActualOutputVideoRefreshPeriod(CVDisplayLinkRef), in seconds.
@c(_CVDisplayLinkGetActualOutputVideoRefreshPeriod)
public func CVDisplayLinkGetActualOutputVideoRefreshPeriod(_ link: UnsafeMutableRawPointer?) -> Double {
    link == nil ? 0 : 1 / Double(DisplayLink.rate)
}

/// CVTime CVDisplayLinkGetOutputVideoLatency(CVDisplayLinkRef): none.
@c(_CVDisplayLinkGetOutputVideoLatency)
public func CVDisplayLinkGetOutputVideoLatency(_ link: UnsafeMutableRawPointer?) -> CVTime {
    CVTime(timeValue: 0, timeScale: DisplayLink.timeScale, flags: 0)
}

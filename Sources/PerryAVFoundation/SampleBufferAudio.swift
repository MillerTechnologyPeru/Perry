import CPerryMedia
import Glibc
import PerryObjCInterop

// AVSampleBufferAudioRenderer and AVSampleBufferRenderSynchronizer: audio
// an app decodes itself (Radiola, through its own FFmpeg) enqueued as
// sample buffers of linear PCM and played once a synchronizer's rate is
// set. Each renderer's samples, as interleaved floats at its volume, go on
// a thread of its own to a GStreamer appsrc, paced by the clock (and by the
// source's small room, where the sink is slower); the samples play one
// after another, whatever their times. The synchronizer's time runs with the host clock from where
// its rate was set, but not past the end of what its renderers have handed
// the sink, so that a renderer that ran dry shows it. Without GStreamer the
// samples are taken as they would sound and nothing is heard.
// PERRY_AUDIO_DUMP=<file> writes what each renderer plays there, as
// interleaved floats.

// MARK: - The host clock

/// CMClock's host time clock: the monotonic clock, in nanoseconds, as
/// CVGetCurrentHostTime and mach_absolute_time give it.
@ObjCClass("__PerryCMClock")
open class HostTimeClock: NSObject {
    /// The one clock, kept for good.
    nonisolated(unsafe) static let shared = NSObject(objCClass.pointer).newInstance().unsafeCast(to: HostTimeClock.self)

    static func nanoseconds() -> Int64 {
        var time = timespec()
        clock_gettime(CLOCK_MONOTONIC, &time)
        return Int64(time.tv_sec) * 1_000_000_000 + Int64(time.tv_nsec)
    }

    static func now() -> CMTime { CMTime(value: nanoseconds(), timescale: 1_000_000_000, flags: CMTime.valid, epoch: 0) }
}

@c(_CMClockGetHostTimeClock) public func CMClockGetHostTimeClock() -> UnsafeMutableRawPointer? { HostTimeClock.shared.objcObject }

/// Any clock's time is the host's: the host time clock is the only one.
@c(_CMClockGetTime) public func CMClockGetTime(_ clock: UnsafeMutableRawPointer?) -> CMTime { HostTimeClock.now() }

// MARK: - The output

/// One renderer's samples and the thread playing them.
final class SampleBufferAudioOutput: @unchecked Sendable {
    let lock = Lock()
    /// Interleaved floats, and where each chunk starts in media time.
    private var chunks: [(time: Double, samples: [Float])] = []
    private var queuedFrames = 0
    /// The format of the first samples: the pipeline's.
    private(set) var rate = 0.0
    private(set) var channels = 0
    var volume: Float = 1
    var muted = false
    /// Where in media time what has gone to the sink ends.
    private(set) var pushedEnd: Double?
    /// The synchronizer's: whether to play, and from what host time.
    var playing = false
    var startHost: Int64 = 0
    private var running = false
    private var stopped = false
    private var warned = false

    /// Seconds of samples waiting.
    var queued: Double { lock.withLock { rate > 0 ? Double(queuedFrames) / rate : 0 } }

    /// The samples of a sample buffer of linear PCM, as interleaved floats.
    func enqueue(_ buffer: UnsafeMutableRawPointer?) {
        guard let state = SampleBuffer.states[buffer],
              let stream = CMAudioFormatDescriptionGetStreamBasicDescription(state.format) else { return }
        let sampleRate = stream.load(as: Double.self)
        let id = stream.load(fromByteOffset: 8, as: UInt32.self)
        let flags = stream.load(fromByteOffset: 12, as: UInt32.self)
        let frameBytes = Int(stream.load(fromByteOffset: 24, as: UInt32.self))
        let count = Int(stream.load(fromByteOffset: 28, as: UInt32.self))
        let bits = Int(stream.load(fromByteOffset: 32, as: UInt32.self))
        // Linear PCM, little-endian: float 1, big-endian 2, signed 4,
        // non-interleaved 32.
        guard id == 0x6C70_636D, flags & 2 == 0, sampleRate > 0, count > 0, frameBytes > 0,
              flags & 1 != 0 ? bits == 32 || bits == 64 : flags & 4 != 0 && (bits == 16 || bits == 32) else {
            if !warned {
                warned = true
                GStreamer.log("an audio renderer was given audio it can't play (format \(id), flags \(flags), \(bits) bits); it plays nothing")
            }
            return
        }
        var bytes: [UInt8]
        if let data = state.dataBuffer {
            bytes = [UInt8](repeating: 0, count: CMBlockBufferGetDataLength(data))
            let length = bytes.count
            _ = bytes.withUnsafeMutableBytes { CMBlockBufferCopyDataBytes(data, 0, length, $0.baseAddress) }
        } else {
            bytes = state.data
        }
        let sampleBytes = bits / 8
        let separate = flags & 32 != 0
        // Non-interleaved: each channel's frames one after another.
        let frames = separate ? bytes.count / (frameBytes * count) : bytes.count / frameBytes
        guard frames > 0 else { return }
        var samples = [Float](repeating: 0, count: frames * count)
        bytes.withUnsafeBytes { raw in
            for frame in 0..<frames {
                for channel in 0..<count {
                    let offset = separate ? (channel * frames + frame) * sampleBytes : frame * frameBytes + channel * sampleBytes
                    let value: Float
                    if flags & 1 != 0 {
                        value = bits == 32 ? raw.loadUnaligned(fromByteOffset: offset, as: Float.self)
                            : Float(raw.loadUnaligned(fromByteOffset: offset, as: Double.self))
                    } else if bits == 16 {
                        value = Float(raw.loadUnaligned(fromByteOffset: offset, as: Int16.self)) / 32768
                    } else {
                        value = Float(raw.loadUnaligned(fromByteOffset: offset, as: Int32.self)) / 2_147_483_648
                    }
                    samples[frame * count + channel] = value
                }
            }
        }
        let time = state.timings.first.map { $0.presentationTimeStamp.flags & CMTime.valid != 0 ? $0.presentationTimeStamp.seconds : 0 } ?? 0
        let start = lock.withLock { () -> Bool in
            if rate == 0 { (rate, channels) = (sampleRate, count) }
            // The pipeline is made for the first format: samples of another
            // rate or channel count can't join them.
            guard sampleRate == rate, count == channels else { return false }
            chunks.append((time, samples))
            queuedFrames += frames
            defer { running = true }
            return !running
        }
        if start { Background.run { [self] in run() } }
    }

    /// Drops the samples waiting, and forgets what has played.
    func flush() {
        lock.withLock {
            chunks.removeAll()
            queuedFrames = 0
            pushedEnd = nil
        }
    }

    /// Ends the thread, once the renderer goes.
    func stop() { lock.withLock { stopped = true } }

    /// The thread: the pipeline, then each chunk as the synchronizer plays.
    private func run() {
        let (rate, channels) = lock.withLock { (self.rate, self.channels) }
        let gst = GStreamer.shared
        var pipeline: GStreamer.Pointer?
        var source: GStreamer.Pointer?
        if let gst, gst.bufferNewAllocate != nil, gst.bufferFill != nil, gst.appSrcPushBuffer != nil {
            // A fiftieth of a second of room, as Perry's audio units have.
            let room = Int(rate) * channels * 4 / 50
            let description = "appsrc name=src block=true max-bytes=\(room) "
                + "caps=\"audio/x-raw,format=F32LE,layout=interleaved,rate=(int)\(Int(rate)),channels=(int)\(channels)\" ! "
                + "audioconvert ! audioresample ! autoaudiosink sync=false"
            pipeline = description.withCString { gst.parseLaunch($0, nil) }
            source = pipeline.flatMap { gst.binGetByName($0, "src") }
            if pipeline == nil || source == nil { GStreamer.log("an audio renderer can't make its pipeline; it plays nothing") }
        }
        let dump = getenv("PERRY_AUDIO_DUMP").flatMap { fopen($0, "ab") }
        var sounding = false
        // The pace: no more than a tenth of a second ahead of the samples'
        // time since sound began, whatever the sink takes (one with no
        // device takes everything at once). Begun again after a pause or
        // once the samples ran dry.
        var paceStart: Int64 = 0
        var pacedFrames = 0
        while true {
            let (stopped, playing, startHost) = lock.withLock { (self.stopped, self.playing, self.startHost) }
            if stopped { break }
            let shouldSound = playing && HostTimeClock.nanoseconds() >= startHost
            if let gst, let pipeline, shouldSound != sounding {
                _ = gst.setState(pipeline, shouldSound ? GStreamer.statePlaying : GStreamer.statePaused)
            }
            if !shouldSound { paceStart = 0 }
            sounding = shouldSound
            let chunk: (time: Double, samples: [Float])? = shouldSound ? lock.withLock {
                guard !chunks.isEmpty else { return nil }
                let chunk = chunks.removeFirst()
                queuedFrames -= chunk.samples.count / max(1, channels)
                return chunk
            } : nil
            guard var chunk else {
                usleep(5000)
                continue
            }
            let gain = lock.withLock { muted ? 0 : max(0, volume) }
            if gain != 1 { for index in chunk.samples.indices { chunk.samples[index] *= gain } }
            let frames = chunk.samples.count / max(1, channels)
            let now = HostTimeClock.nanoseconds()
            if paceStart == 0 || Double(now - paceStart) / 1e9 > Double(pacedFrames) / rate + 0.2 {
                (paceStart, pacedFrames) = (now, 0)
            }
            let ahead = Double(pacedFrames) / rate - Double(now - paceStart) / 1e9 - 0.1
            if ahead > 0 { usleep(useconds_t(ahead * 1_000_000)) }
            pacedFrames += frames
            let end = chunk.time + Double(frames) / rate
            lock.withLock { pushedEnd = end }
            if let dump { _ = chunk.samples.withUnsafeBytes { fwrite($0.baseAddress, 1, $0.count, dump) } }
            if let gst, let source, let allocate = gst.bufferNewAllocate, let fill = gst.bufferFill, let push = gst.appSrcPushBuffer,
               let buffer = allocate(nil, chunk.samples.count * 4, nil) {
                _ = chunk.samples.withUnsafeBytes { fill(buffer, 0, $0.baseAddress!, $0.count) }
                // Blocks while the source is full: the sink's pace, where
                // it is slower than the clock.
                _ = push(source, buffer)
            }
        }
        if let dump { fclose(dump) }
        if let gst, let pipeline {
            _ = gst.setState(pipeline, GStreamer.stateNull)
            if let source { gst.objectUnref(source) }
            gst.objectUnref(pipeline)
        }
    }
}

// MARK: - AVSampleBufferAudioRenderer

@ObjCClass("AVSampleBufferAudioRenderer")
open class AVSampleBufferAudioRenderer: NSObject {
    static let states = StateTable<SampleBufferAudioOutput>()
    var output: SampleBufferAudioOutput {
        if let state = AVSampleBufferAudioRenderer.states[objcObject] { return state }
        let state = SampleBufferAudioOutput()
        AVSampleBufferAudioRenderer.states.set(objcObject, state)
        return state
    }
    /// Whether a block asked for data, and has yet to be told to stop.
    static let requesting = StateTable<RequestState>()
    final class RequestState { var active = true }

    @ObjCMethod("dealloc")
    func dealloc() {
        AVSampleBufferAudioRenderer.states[objcObject]?.stop()
        AVSampleBufferAudioRenderer.states.remove(objcObject)
        AVSampleBufferAudioRenderer.requesting.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: AVSampleBufferAudioRenderer.objCClass.pointer)
    }

    @ObjCMethod("enqueueSampleBuffer:") func enqueue(_ buffer: UnsafeMutableRawPointer?) { output.enqueue(buffer) }

    /// Ready while less than two seconds wait.
    @ObjCMethod("isReadyForMoreMediaData") func isReadyForMoreMediaData() -> Bool { output.queued < 2 }
    @ObjCMethod("hasSufficientMediaDataForReliablePlaybackStart")
    func hasSufficientMediaDataForReliablePlaybackStart() -> Bool { output.queued >= 0.25 }

    /// The block, on the queue, whenever the renderer is ready, until told
    /// to stop.
    @ObjCMethod("requestMediaDataWhenReadyOnQueue:usingBlock:")
    func requestMediaDataWhenReady(onQueue queue: UnsafeMutableRawPointer?, using block: ObjCBlock?) {
        guard let block, let queue else { return }
        let request = RequestState()
        AVSampleBufferAudioRenderer.requesting.set(objcObject, request)
        let output = self.output
        Background.run {
            while request.active {
                guard output.queued < 2 else {
                    usleep(10000)
                    continue
                }
                // Waits for the block to finish before asking again.
                let done = UnsafeMutablePointer<sem_t>.allocate(capacity: 1)
                sem_init(done, 0, 0)
                Writers.run(on: queue) {
                    if request.active {
                        typealias Invoke = @convention(c) (UnsafeMutableRawPointer) -> Void
                        block.function(as: Invoke.self)(block.object)
                    }
                    sem_post(done)
                }
                sem_wait(done)
                sem_destroy(done)
                done.deallocate()
                usleep(1000)
            }
        }
    }

    @ObjCMethod("stopRequestingMediaData")
    func stopRequestingMediaData() {
        AVSampleBufferAudioRenderer.requesting[objcObject]?.active = false
        AVSampleBufferAudioRenderer.requesting.remove(objcObject)
    }

    @ObjCMethod("flush") func flush() { output.flush() }
    @ObjCMethod("flushFromSourceTime:completionHandler:")
    func flush(fromSourceTime time: CMTime, completionHandler: ObjCBlock?) {
        output.flush()
        if let completionHandler {
            typealias Invoke = @convention(c) (UnsafeMutableRawPointer, Bool) -> Void
            completionHandler.function(as: Invoke.self)(completionHandler.object, true)
        }
    }

    /// AVQueuedSampleBufferRenderingStatus: unknown 0, rendering 1.
    @ObjCMethod("status") func status() -> Int { output.rate > 0 ? 1 : 0 }
    @ObjCMethod("error") func error() -> NSObject? { nil }
    @ObjCMethod("volume") func volume() -> Float { output.lock.withLock { output.volume } }
    @ObjCMethod("setVolume:") func setVolume(_ volume: Float) { output.lock.withLock { output.volume = volume } }
    @ObjCMethod("isMuted") func isMuted() -> Bool { output.lock.withLock { output.muted } }
    @ObjCMethod("setMuted:") func setMuted(_ muted: Bool) { output.lock.withLock { output.muted = muted } }
    /// The system's output, whatever device is named.
    @ObjCMethod("audioOutputDeviceUniqueID") func audioOutputDeviceUniqueID() -> NSObject? { nil }
    @ObjCMethod("setAudioOutputDeviceUniqueID:") func setAudioOutputDeviceUniqueID(_ id: NSObject?) {}
    @ObjCMethod("audioTimePitchAlgorithm") func audioTimePitchAlgorithm() -> NSObject? { nil }
    @ObjCMethod("setAudioTimePitchAlgorithm:") func setAudioTimePitchAlgorithm(_ algorithm: NSObject?) {}
    @ObjCMethod("allowedAudioSpatializationFormats") func allowedAudioSpatializationFormats() -> UInt { 0 }
    @ObjCMethod("setAllowedAudioSpatializationFormats:") func setAllowedAudioSpatializationFormats(_ formats: UInt) {}
}

// MARK: - AVSampleBufferRenderSynchronizer

final class SynchronizerState {
    var renderers: [UnsafeMutableRawPointer] = []
    var rate: Float = 0
    /// The media time at the host time where the rate was last set.
    var anchorTime = 0.0
    var anchorHost: Int64 = 0
    var delaysRateChange = true

    deinit { for renderer in renderers { ObjCRuntime.release(renderer) } }

    var outputs: [SampleBufferAudioOutput] { renderers.compactMap { AVSampleBufferAudioRenderer.states[$0] } }

    /// The host clock's time from the anchor, but not past what the
    /// renderers have handed their sinks.
    var current: Double {
        guard rate != 0 else { return anchorTime }
        let elapsed = Double(max(0, HostTimeClock.nanoseconds() - anchorHost)) / 1e9
        var time = anchorTime + elapsed * Double(rate)
        let ends = outputs.compactMap { output in output.lock.withLock { output.pushedEnd } }
        if !outputs.isEmpty { time = min(time, max(anchorTime, ends.max() ?? anchorTime)) }
        return time
    }

    func set(rate: Float, time: Double, host: Int64) {
        (self.rate, anchorTime, anchorHost) = (rate, time, host)
        for output in outputs {
            output.lock.withLock {
                output.playing = rate > 0
                output.startHost = host
            }
        }
    }
}

@ObjCClass("AVSampleBufferRenderSynchronizer")
open class AVSampleBufferRenderSynchronizer: NSObject {
    static let states = StateTable<SynchronizerState>()
    var synchronizer: SynchronizerState {
        if let state = AVSampleBufferRenderSynchronizer.states[objcObject] { return state }
        let state = SynchronizerState()
        AVSampleBufferRenderSynchronizer.states.set(objcObject, state)
        return state
    }

    @ObjCMethod("dealloc")
    func dealloc() {
        AVSampleBufferRenderSynchronizer.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: AVSampleBufferRenderSynchronizer.objCClass.pointer)
    }

    @ObjCMethod("addRenderer:")
    func addRenderer(_ renderer: NSObject?) {
        guard let renderer else { return }
        let state = synchronizer
        guard !state.renderers.contains(renderer.objcObject) else { return }
        if let retained = ObjCRuntime.retain(renderer.objcObject) { state.renderers.append(retained) }
        if let output = AVSampleBufferAudioRenderer.states[renderer.objcObject] ?? renderer.as(AVSampleBufferAudioRenderer.self)?.output {
            output.lock.withLock {
                output.playing = state.rate > 0
                output.startHost = state.anchorHost
            }
        }
    }

    @ObjCMethod("removeRenderer:atTime:completionHandler:")
    func removeRenderer(_ renderer: NSObject?, at time: CMTime, completionHandler: ObjCBlock?) {
        let state = synchronizer
        if let renderer, let index = state.renderers.firstIndex(of: renderer.objcObject) {
            AVSampleBufferAudioRenderer.states[renderer.objcObject]?.lock.withLock {
                AVSampleBufferAudioRenderer.states[renderer.objcObject]?.playing = false
            }
            ObjCRuntime.release(state.renderers.remove(at: index))
        }
        if let completionHandler {
            typealias Invoke = @convention(c) (UnsafeMutableRawPointer, Bool) -> Void
            completionHandler.function(as: Invoke.self)(completionHandler.object, true)
        }
    }

    @ObjCMethod("renderers")
    func renderers() -> NSObject {
        Arrays.of(synchronizer.renderers.map { (pointer: UnsafeMutableRawPointer) -> NSObject in NSObject(pointer) })
    }

    @ObjCMethod("rate") func rate() -> Float { synchronizer.rate }
    /// From the time now.
    @ObjCMethod("setRate:")
    func setRate(_ rate: Float) {
        let state = synchronizer
        state.set(rate: rate, time: state.current, host: HostTimeClock.nanoseconds())
    }
    @ObjCMethod("setRate:time:")
    func setRate(_ rate: Float, time: CMTime) {
        synchronizer.set(rate: rate, time: time.seconds, host: HostTimeClock.nanoseconds())
    }
    /// The rate from `time` at the host time `host`: the renderers start
    /// to sound then.
    @ObjCMethod("setRate:time:atHostTime:")
    func setRate(_ rate: Float, time: CMTime, atHostTime host: CMTime) {
        let nanoseconds = host.flags & CMTime.valid != 0 ? Int64(host.seconds * 1e9) : HostTimeClock.nanoseconds()
        synchronizer.set(rate: rate, time: time.seconds, host: nanoseconds)
    }
    @ObjCMethod("currentTime") func currentTime() -> CMTime { CMTime(seconds: synchronizer.current, timescale: 1_000_000_000) }
    @ObjCMethod("timebase") func timebase() -> NSObject? { nil }
    @ObjCMethod("delaysRateChangeUntilHasSufficientMediaData")
    func delaysRateChangeUntilHasSufficientMediaData() -> Bool { synchronizer.delaysRateChange }
    @ObjCMethod("setDelaysRateChangeUntilHasSufficientMediaData:")
    func setDelaysRateChangeUntilHasSufficientMediaData(_ delays: Bool) { synchronizer.delaysRateChange = delays }

    /// Observers are kept by nobody: their blocks aren't called, and each
    /// is the same token.
    nonisolated(unsafe) static let observerToken = NSObject(ObjCClass(named: "NSObject").pointer).newInstance()
    @ObjCMethod("addPeriodicTimeObserverForInterval:queue:usingBlock:")
    func addPeriodicTimeObserver(forInterval interval: CMTime, queue: UnsafeMutableRawPointer?, using block: ObjCBlock?) -> NSObject {
        AVSampleBufferRenderSynchronizer.observerToken
    }
    @ObjCMethod("addBoundaryTimeObserverForTimes:queue:usingBlock:")
    func addBoundaryTimeObserver(forTimes times: NSObject?, queue: UnsafeMutableRawPointer?, using block: ObjCBlock?) -> NSObject {
        AVSampleBufferRenderSynchronizer.observerToken
    }
    @ObjCMethod("removeTimeObserver:") func removeTimeObserver(_ observer: NSObject?) {}
}

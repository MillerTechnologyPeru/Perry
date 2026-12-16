import AudioToolbox
import Foundation

public typealias MediaQueueOutputProc = @convention(c) @Sendable (
    UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?
) -> Void
public typealias MediaQueueListenerProc = @convention(c) @Sendable (
    UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, UInt32
) -> Void
public typealias MediaQueueReleaseProc = @convention(c) @Sendable (UnsafeMutableRawPointer?) -> Void

// Media retains the output closure until the queue has drained, including
// when disposal is asynchronous. The closure keeps this context alive.
private final class QueueContext: @unchecked Sendable {
    let callback: MediaQueueOutputProc
    let user: UnsafeMutableRawPointer?
    let context: UnsafeMutableRawPointer
    var release: MediaQueueReleaseProc?
    var native: AudioQueueRef?
    let lock = NSLock()
    var listeners: [QueueListener] = []

    init(_ callback: @escaping MediaQueueOutputProc, _ user: UnsafeMutableRawPointer?, _ context: UnsafeMutableRawPointer) {
        self.callback = callback
        self.user = user
        self.context = context
    }

    deinit { release?(context) }
}

private final class QueueListener: @unchecked Sendable {
    let id: UInt32
    let callback: MediaQueueListenerProc
    let user: UnsafeMutableRawPointer?

    init(_ id: UInt32, _ callback: @escaping MediaQueueListenerProc, _ user: UnsafeMutableRawPointer?) {
        self.id = id
        self.callback = callback
        self.user = user
    }
}

private func queueContext(_ handle: UnsafeMutableRawPointer) -> QueueContext {
    Unmanaged<QueueContext>.fromOpaque(handle).takeUnretainedValue()
}

@_cdecl("perry_media_queue_new")
public func mediaQueueNew(_ format: UnsafeRawPointer?, _ callback: MediaQueueOutputProc?, _ user: UnsafeMutableRawPointer?,
                          _ context: UnsafeMutableRawPointer?, _ release: MediaQueueReleaseProc?,
                          _ result: UnsafeMutableRawPointer?) -> Int32 {
    guard let result else { return kAudio_ParamError }
    let out = result.assumingMemoryBound(to: UnsafeMutableRawPointer?.self)
    out.pointee = nil
    guard let format, let callback, let context, let release else { return kAudio_ParamError }
    let box = QueueContext(callback, user, context)
    var native: AudioQueueRef?
    let status = AudioToolbox.AudioQueueNewOutput(format.assumingMemoryBound(to: AudioStreamBasicDescription.self),
        { [box] _, _, buffer in box.callback(box.user, box.context, UnsafeMutableRawPointer(buffer)) },
        nil, nil, nil, 0, &native)
    guard status == 0, let native else { return status }
    box.native = native
    box.release = release
    out.pointee = Unmanaged.passRetained(box).toOpaque()
    return 0
}

@_cdecl("perry_media_queue_dispose")
public func mediaQueueDispose(_ handle: UnsafeMutableRawPointer?, _ immediate: UInt8) -> Int32 {
    guard let handle else { return kAudio_ParamError }
    let box = queueContext(handle)
    guard let native = box.native else { return kAudio_ParamError }
    let status = AudioToolbox.AudioQueueDispose(native, immediate != 0)
    if status == 0 {
        box.lock.withLock { box.listeners.removeAll() }
        Unmanaged<QueueContext>.fromOpaque(handle).release()
    }
    return status
}

@_cdecl("perry_media_queue_allocate")
public func mediaQueueAllocate(_ handle: UnsafeMutableRawPointer?, _ capacity: UInt32, _ descriptions: UInt32,
                               _ result: UnsafeMutableRawPointer?) -> Int32 {
    guard let handle, let native = queueContext(handle).native, let result else { return kAudio_ParamError }
    return AudioToolbox.AudioQueueAllocateBufferWithPacketDescriptions(
        native, capacity, descriptions, result.assumingMemoryBound(to: AudioQueueBufferRef?.self))
}

@_cdecl("perry_media_queue_free")
public func mediaQueueFree(_ handle: UnsafeMutableRawPointer?, _ buffer: UnsafeMutableRawPointer?) -> Int32 {
    guard let handle, let native = queueContext(handle).native, let buffer else { return kAudio_ParamError }
    return AudioToolbox.AudioQueueFreeBuffer(native, buffer.assumingMemoryBound(to: AudioQueueBuffer.self))
}

@_cdecl("perry_media_queue_enqueue")
public func mediaQueueEnqueue(_ handle: UnsafeMutableRawPointer?, _ buffer: UnsafeMutableRawPointer?,
                              _ count: UInt32, _ descriptions: UnsafeRawPointer?) -> Int32 {
    guard let handle, let native = queueContext(handle).native, let buffer else { return kAudio_ParamError }
    return AudioToolbox.AudioQueueEnqueueBuffer(native, buffer.assumingMemoryBound(to: AudioQueueBuffer.self), count,
        descriptions?.assumingMemoryBound(to: AudioStreamPacketDescription.self))
}

@_cdecl("perry_media_queue_enqueue_parameters")
public func mediaQueueEnqueueParameters(_ handle: UnsafeMutableRawPointer?, _ buffer: UnsafeMutableRawPointer?,
                                        _ count: UInt32, _ descriptions: UnsafeRawPointer?, _ start: UInt32, _ end: UInt32,
                                        _ parameters: UInt32, _ values: UnsafeRawPointer?, _ time: UnsafeRawPointer?,
                                        _ actual: UnsafeMutableRawPointer?) -> Int32 {
    guard let handle, let native = queueContext(handle).native, let buffer else { return kAudio_ParamError }
    return AudioToolbox.AudioQueueEnqueueBufferWithParameters(native, buffer.assumingMemoryBound(to: AudioQueueBuffer.self),
        count, descriptions?.assumingMemoryBound(to: AudioStreamPacketDescription.self), start, end, parameters,
        values?.assumingMemoryBound(to: AudioQueueParameterEvent.self), time?.assumingMemoryBound(to: AudioTimeStamp.self),
        actual?.assumingMemoryBound(to: AudioTimeStamp.self))
}

@_cdecl("perry_media_queue_start")
public func mediaQueueStart(_ handle: UnsafeMutableRawPointer?, _ time: UnsafeRawPointer?) -> Int32 {
    guard let handle, let native = queueContext(handle).native else { return kAudio_ParamError }
    return AudioToolbox.AudioQueueStart(native, time?.assumingMemoryBound(to: AudioTimeStamp.self))
}

@_cdecl("perry_media_queue_prime")
public func mediaQueuePrime(_ handle: UnsafeMutableRawPointer?, _ frames: UInt32, _ prepared: UnsafeMutablePointer<UInt32>?) -> Int32 {
    guard let handle, let native = queueContext(handle).native else { return kAudio_ParamError }
    return AudioToolbox.AudioQueuePrime(native, frames, prepared)
}

@_cdecl("perry_media_queue_pause")
public func mediaQueuePause(_ handle: UnsafeMutableRawPointer?) -> Int32 {
    guard let handle, let native = queueContext(handle).native else { return kAudio_ParamError }
    return AudioToolbox.AudioQueuePause(native)
}

@_cdecl("perry_media_queue_flush")
public func mediaQueueFlush(_ handle: UnsafeMutableRawPointer?) -> Int32 {
    guard let handle, let native = queueContext(handle).native else { return kAudio_ParamError }
    return AudioToolbox.AudioQueueFlush(native)
}

@_cdecl("perry_media_queue_stop")
public func mediaQueueStop(_ handle: UnsafeMutableRawPointer?, _ immediate: UInt8) -> Int32 {
    guard let handle, let native = queueContext(handle).native else { return kAudio_ParamError }
    return AudioToolbox.AudioQueueStop(native, immediate != 0)
}

@_cdecl("perry_media_queue_reset")
public func mediaQueueReset(_ handle: UnsafeMutableRawPointer?) -> Int32 {
    guard let handle, let native = queueContext(handle).native else { return kAudio_ParamError }
    return AudioToolbox.AudioQueueReset(native)
}

@_cdecl("perry_media_queue_time")
public func mediaQueueTime(_ handle: UnsafeMutableRawPointer?, _ timeline: UnsafeMutableRawPointer?,
                           _ time: UnsafeMutableRawPointer?, _ discontinuity: UnsafeMutablePointer<UInt8>?) -> Int32 {
    guard let handle, let native = queueContext(handle).native else { return kAudio_ParamError }
    var flag: DarwinBoolean = false
    let status = AudioToolbox.AudioQueueGetCurrentTime(native, timeline.map(OpaquePointer.init),
        time?.assumingMemoryBound(to: AudioTimeStamp.self), &flag)
    if status == 0 { discontinuity?.pointee = flag.boolValue ? 1 : 0 }
    return status
}

@_cdecl("perry_media_queue_get_property")
public func mediaQueueGetProperty(_ handle: UnsafeMutableRawPointer?, _ id: UInt32, _ value: UnsafeMutableRawPointer?,
                                  _ size: UnsafeMutablePointer<UInt32>?) -> Int32 {
    guard let handle, let native = queueContext(handle).native, let value, let size else { return kAudio_ParamError }
    return AudioToolbox.AudioQueueGetProperty(native, id, value, size)
}

@_cdecl("perry_media_queue_property_size")
public func mediaQueuePropertySize(_ handle: UnsafeMutableRawPointer?, _ id: UInt32, _ size: UnsafeMutablePointer<UInt32>?) -> Int32 {
    guard let handle, let native = queueContext(handle).native, let size else { return kAudio_ParamError }
    return AudioToolbox.AudioQueueGetPropertySize(native, id, size)
}

@_cdecl("perry_media_queue_set_property")
public func mediaQueueSetProperty(_ handle: UnsafeMutableRawPointer?, _ id: UInt32, _ value: UnsafeRawPointer?, _ size: UInt32) -> Int32 {
    guard let handle, let native = queueContext(handle).native, let value else { return kAudio_ParamError }
    return AudioToolbox.AudioQueueSetProperty(native, id, value, size)
}

@_cdecl("perry_media_queue_get_parameter")
public func mediaQueueGetParameter(_ handle: UnsafeMutableRawPointer?, _ id: UInt32, _ value: UnsafeMutablePointer<Float>?) -> Int32 {
    guard let handle, let native = queueContext(handle).native, let value else { return kAudio_ParamError }
    return AudioToolbox.AudioQueueGetParameter(native, id, value)
}

@_cdecl("perry_media_queue_set_parameter")
public func mediaQueueSetParameter(_ handle: UnsafeMutableRawPointer?, _ id: UInt32, _ value: Float) -> Int32 {
    guard let handle, let native = queueContext(handle).native else { return kAudio_ParamError }
    return AudioToolbox.AudioQueueSetParameter(native, id, value)
}

@_cdecl("perry_media_queue_listener")
public func mediaQueueListener(_ handle: UnsafeMutableRawPointer?, _ id: UInt32, _ proc: MediaQueueListenerProc?,
                               _ user: UnsafeMutableRawPointer?, _ add: UInt8) -> Int32 {
    guard let handle, let proc else { return kAudio_ParamError }
    let box = queueContext(handle)
    guard let native = box.native else { return kAudio_ParamError }
    if add != 0 {
        let listener = QueueListener(id, proc, user)
        let token = Unmanaged.passUnretained(listener).toOpaque()
        let status = AudioToolbox.AudioQueueAddPropertyListener(native, id, { [box, listener] _, _, property in
            listener.callback(listener.user, box.context, property)
        }, token)
        if status == 0 { box.lock.withLock { box.listeners.append(listener) } }
        return status
    }
    let address = unsafeBitCast(proc, to: UInt.self)
    let listener = box.lock.withLock {
        box.listeners.first { $0.id == id && $0.user == user && unsafeBitCast($0.callback, to: UInt.self) == address }
    }
    guard let listener else { return 0 }
    let token = Unmanaged.passUnretained(listener).toOpaque()
    let status = AudioToolbox.AudioQueueRemovePropertyListener(native, id, { _, _, _ in }, token)
    if status == 0 { box.lock.withLock { box.listeners.removeAll { $0 === listener } } }
    return status
}

@_cdecl("perry_media_queue_timeline")
public func mediaQueueTimeline(_ handle: UnsafeMutableRawPointer?, _ timeline: UnsafeMutableRawPointer?, _ create: UInt8) -> Int32 {
    guard let handle, let native = queueContext(handle).native, let timeline else { return kAudio_ParamError }
    if create != 0 {
        return AudioToolbox.AudioQueueCreateTimeline(native, timeline.assumingMemoryBound(to: AudioQueueTimelineRef?.self))
    }
    return AudioToolbox.AudioQueueDisposeTimeline(native, OpaquePointer(timeline))
}

@_cdecl("perry_media_queue_offline_format")
public func mediaQueueOfflineFormat(_ handle: UnsafeMutableRawPointer?, _ format: UnsafeRawPointer?, _ layout: UnsafeRawPointer?) -> Int32 {
    guard let handle, let native = queueContext(handle).native else { return kAudio_ParamError }
    return AudioToolbox.AudioQueueSetOfflineRenderFormat(native, format?.assumingMemoryBound(to: AudioStreamBasicDescription.self),
        layout?.assumingMemoryBound(to: AudioChannelLayout.self))
}

@_cdecl("perry_media_queue_offline_render")
public func mediaQueueOfflineRender(_ handle: UnsafeMutableRawPointer?, _ time: UnsafeRawPointer?,
                                    _ buffer: UnsafeMutableRawPointer?, _ frames: UInt32) -> Int32 {
    guard let handle, let native = queueContext(handle).native, let time, let buffer else { return kAudio_ParamError }
    return AudioToolbox.AudioQueueOfflineRender(native, time.assumingMemoryBound(to: AudioTimeStamp.self),
        buffer.assumingMemoryBound(to: AudioQueueBuffer.self), frames)
}

@_cdecl("perry_media_queue_device_time")
public func mediaQueueDeviceTime(_ handle: UnsafeMutableRawPointer, _ operation: UInt32, _ input: UnsafeRawPointer?,
                                 _ output: UnsafeMutableRawPointer, _ flags: UInt32) -> Int32 {
    guard let queue = queueContext(handle).native else { return kAudio_ParamError }
    let result = output.assumingMemoryBound(to: AudioTimeStamp.self)
    switch operation {
    case 0: return AudioQueueDeviceGetCurrentTime(queue, result)
    case 1:
        guard let input else { return kAudio_ParamError }
        return AudioQueueDeviceTranslateTime(queue, input.assumingMemoryBound(to: AudioTimeStamp.self), result)
    case 2: return AudioQueueDeviceGetNearestStartTime(queue, result, flags)
    default: return kAudio_ParamError
    }
}

public typealias MediaTapProc = @convention(c) @Sendable (
    UnsafeMutableRawPointer?, OpaquePointer, UInt32, UnsafeMutableRawPointer, UnsafeMutableRawPointer,
    UnsafeMutablePointer<UInt32>, UnsafeMutableRawPointer
) -> Void

@_cdecl("perry_media_queue_tap")
public func mediaQueueTap(_ handle: UnsafeMutableRawPointer, _ proc: @escaping MediaTapProc, _ user: UnsafeMutableRawPointer?,
                          _ flags: UInt32, _ maximum: UnsafeMutablePointer<UInt32>, _ format: UnsafeMutableRawPointer,
                          _ result: UnsafeMutablePointer<OpaquePointer?>) -> Int32 {
    guard let queue = queueContext(handle).native else { return kAudio_ParamError }
    let address = UInt(bitPattern: user)
    return AudioQueueProcessingTapNew(queue, { _, tap, frames, time, actions, produced, buffers in
        proc(UnsafeMutableRawPointer(bitPattern: address), tap, frames, time, actions, produced, buffers)
    }, user, .init(rawValue: flags), maximum, format.assumingMemoryBound(to: AudioStreamBasicDescription.self), result)
}

@_cdecl("_AudioQueueProcessingTapDispose")
public func mediaTapDispose(_ tap: OpaquePointer?) -> Int32 {
    guard let tap else { return kAudio_ParamError }
    return AudioQueueProcessingTapDispose(tap)
}

@_cdecl("_AudioQueueProcessingTapGetQueueTime")
public func mediaTapTime(_ tap: OpaquePointer?, _ time: UnsafeMutablePointer<Double>?, _ count: UnsafeMutablePointer<UInt32>?) -> Int32 {
    guard let tap, let time, let count else { return kAudio_ParamError }
    return AudioQueueProcessingTapGetQueueTime(tap, time, count)
}

@_cdecl("_AudioQueueProcessingTapGetSourceAudio")
public func mediaTapSource(_ tap: OpaquePointer?, _ frames: UInt32, _ time: UnsafeMutableRawPointer?,
                           _ flags: UnsafeMutableRawPointer?, _ count: UnsafeMutablePointer<UInt32>?,
                           _ buffers: UnsafeMutableRawPointer?) -> Int32 {
    guard let tap, let time, let flags, let count, let buffers else { return kAudio_ParamError }
    return AudioQueueProcessingTapGetSourceAudio(tap, frames, time.assumingMemoryBound(to: AudioTimeStamp.self),
        flags.assumingMemoryBound(to: AudioQueueProcessingTapFlags.self), count, buffers.assumingMemoryBound(to: AudioBufferList.self))
}

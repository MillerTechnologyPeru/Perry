@_spi(CAudioComponent) import AudioToolbox
import Foundation

public typealias ListenerSubmit = @convention(c) @Sendable (
    UnsafeMutableRawPointer, @convention(c) (UnsafeMutableRawPointer) -> Void, UnsafeMutableRawPointer
) -> Void
public typealias ListenerInvoke = @convention(c) (
    UnsafeMutableRawPointer, UnsafeMutableRawPointer?, UInt32, UInt, UInt32, UInt32, UInt32, UInt64, Float
) -> Void
public typealias ListenerRelease = @convention(c) (UnsafeMutableRawPointer) -> Void

private final class Delivery {
    let run: @Sendable () -> Void
    init(_ run: @escaping @Sendable () -> Void) { self.run = run }
}

private final class ListenerTarget: @unchecked Sendable {
    let context: UnsafeMutableRawPointer
    let submit: ListenerSubmit
    let invoke: ListenerInvoke
    let release: ListenerRelease
    var listener: AUEventListenerRef?
    let lock = NSLock()
    var handles: [AudioUnit: UInt] = [:]

    init(_ context: UnsafeMutableRawPointer, _ submit: @escaping ListenerSubmit,
         _ invoke: @escaping ListenerInvoke, _ release: @escaping ListenerRelease) {
        self.context = context
        self.submit = submit
        self.invoke = invoke
        self.release = release
    }

    deinit { release(context) }

    func enqueue(_ run: @escaping @Sendable () -> Void) {
        submit(context, { Unmanaged<Delivery>.fromOpaque($0).takeRetainedValue().run() },
               Unmanaged.passRetained(Delivery(run)).toOpaque())
    }

    func deliver(_ object: UnsafeMutableRawPointer?, _ event: UnsafePointer<AudioUnitEvent>, _ time: UInt64, _ value: Float) {
        let argument = event.pointee.mArgument
        let fields: (AudioUnit, UInt32, UInt32, UInt32)
        if event.pointee.mEventType == .propertyChange {
            let p = argument.mProperty
            fields = (p.mAudioUnit, p.mPropertyID, p.mScope, p.mElement)
        } else {
            let p = argument.mParameter
            fields = (p.mAudioUnit, p.mParameterID, p.mScope, p.mElement)
        }
        guard let handle = lock.withLock({ handles[fields.0] }) else { return }
        invoke(context, object, event.pointee.mEventType.rawValue, handle, fields.1, fields.2, fields.3, time, value)
    }
}

@_cdecl("perry_media_listener_create")
public func mediaListenerCreate(_ context: UnsafeMutableRawPointer, _ interval: Float, _ granularity: Float,
                                _ submit: @escaping ListenerSubmit, _ invoke: @escaping ListenerInvoke,
                                _ release: @escaping ListenerRelease, _ result: UnsafeMutablePointer<UnsafeMutableRawPointer?>) -> Int32 {
    let target = ListenerTarget(context, submit, invoke, release)
    var listener: AUEventListenerRef?
    let status = AUEventListenerCreateWithScheduler(&listener, interval, granularity, { [weak target] delay, work in
        if delay == 0 {
            target?.enqueue(work)
        } else {
            DispatchQueue.global().asyncAfter(deadline: .now() + delay) { [weak target] in target?.enqueue(work) }
        }
    }, { [weak target] object, event, time, value in
        target?.deliver(object, event, time, value)
    })
    guard status == noErr, let listener else { return status }
    target.listener = listener
    result.pointee = Unmanaged.passRetained(target).toOpaque()
    return noErr
}

@_cdecl("_AUListenerDispose")
public func mediaListenerDispose(_ handle: UnsafeMutableRawPointer?) -> Int32 {
    guard let handle else { return kAudio_ParamError }
    let target = Unmanaged<ListenerTarget>.fromOpaque(handle).takeRetainedValue()
    guard let ref = target.listener else { return kAudio_ParamError }
    return AudioToolbox.AUListenerDispose(ref)
}

@_cdecl("perry_media_listener_event")
public func mediaListenerEvent(_ operation: UInt32, _ handle: UnsafeMutableRawPointer?, _ object: UnsafeMutableRawPointer?,
                               _ type: UInt32, _ context: UnsafeMutableRawPointer, _ id: UInt32, _ scope: UInt32,
                               _ element: UInt32, _ value: Float, _ offset: UInt32) -> Int32 {
    let target = handle.map { Unmanaged<ListenerTarget>.fromOpaque($0).takeUnretainedValue() }
    let (unit, guest) = listenerUnit(context)
    guard let kind = AudioUnitEventType(rawValue: type) else { return kAudio_ParamError }
    var parameter = AudioUnitParameter(mAudioUnit: unit, mParameterID: id, mScope: scope, mElement: element)
    var event = AudioUnitEvent(mEventType: kind, mArgument: .init(mParameter: parameter))
    if kind == .propertyChange {
        event.mArgument.mProperty = AudioUnitProperty(mAudioUnit: unit, mPropertyID: id, mScope: scope, mElement: element)
    }
    switch operation {
    case 0:
        guard let target, let ref = target.listener else { return kAudio_ParamError }
        target.lock.withLock { target.handles[unit] = guest }
        return AUEventListenerAddEventType(ref, object, &event)
    case 1:
        guard let ref = target?.listener else { return kAudio_ParamError }
        return AUEventListenerRemoveEventType(ref, object, &event)
    case 2:
        return AUEventListenerNotify(target?.listener, object, &event)
    case 3:
        return AUParameterSet(target?.listener, object, &parameter, value, offset)
    default:
        return kAudio_ParamError
    }
}

@_cdecl("perry_media_parameter_value")
public func mediaParameterValue(_ context: UnsafeMutableRawPointer, _ id: UInt32, _ scope: UInt32, _ element: UInt32,
                                _ value: Float, _ linear: UInt8) -> Float {
    var parameter = AudioUnitParameter(mAudioUnit: listenerUnit(context).0, mParameterID: id, mScope: scope, mElement: element)
    return linear != 0 ? AUParameterValueToLinear(value, &parameter) : AUParameterValueFromLinear(value, &parameter)
}

@_cdecl("perry_media_parameter_format")
public func mediaParameterFormat(_ context: UnsafeMutableRawPointer, _ id: UInt32, _ scope: UInt32, _ element: UInt32,
                                 _ value: Double, _ text: UnsafeMutablePointer<CChar>, _ digits: UInt32) {
    var parameter = AudioUnitParameter(mAudioUnit: listenerUnit(context).0, mParameterID: id, mScope: scope, mElement: element)
    AUParameterFormatValue(value, &parameter, text, digits)
}

@_spi(CAudioComponent) import AudioToolbox
import Foundation

public typealias UnitRenderProc = @convention(c) @Sendable (
    UnsafeMutableRawPointer?, UnsafeMutablePointer<UInt32>?, UnsafeRawPointer?, UInt32, UInt32, UnsafeMutableRawPointer?
) -> Int32
public typealias UnitListenerProc = @convention(c) @Sendable (
    UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, UInt32, UInt32, UInt32
) -> Void

private final class UnitHook: @unchecked Sendable {
    let id: UInt32
    let address: UInt
    let user: UInt
    init(_ id: UInt32, _ address: UInt, _ user: UInt) {
        self.id = id
        self.address = address
        self.user = user
    }
    var token: UnsafeMutableRawPointer { Unmanaged.passUnretained(self).toOpaque() }
}

private final class UnitContext: @unchecked Sendable {
    let native: AudioUnit
    let publicHandle: UInt
    let lock = NSRecursiveLock()
    var listeners: [UnitHook] = []
    var notifications: [UnitHook] = []
    init(_ native: AudioUnit, _ handle: UnsafeMutableRawPointer) {
        self.native = native
        self.publicHandle = UInt(bitPattern: handle)
    }
}

private func unitContext(_ handle: UnsafeMutableRawPointer) -> UnitContext {
    Unmanaged<UnitContext>.fromOpaque(handle).takeUnretainedValue()
}

private func renderProc(_ proc: UnitRenderProc, _ user: UnsafeMutableRawPointer?) -> AURenderCallback {
    let address = UInt(bitPattern: user)
    return { _, flags, time, bus, frames, data in
        proc(UnsafeMutableRawPointer(bitPattern: address), UnsafeMutableRawPointer(flags).assumingMemoryBound(to: UInt32.self),
             UnsafeRawPointer(time), bus, frames, data.map(UnsafeMutableRawPointer.init))
    }
}

@_cdecl("perry_media_unit_new")
public func mediaUnitNew(_ description: UnsafeRawPointer?, _ publicHandle: UnsafeMutableRawPointer?,
                         _ result: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard let result else { return kAudio_ParamError }
    result.pointee = nil
    guard let description, let publicHandle,
          let component = AudioToolbox.AudioComponentFindNext(nil, description.assumingMemoryBound(to: AudioComponentDescription.self))
    else { return kAudio_ParamError }
    return makeUnit(component, publicHandle, result)
}

private func makeUnit(_ component: AudioComponent, _ publicHandle: UnsafeMutableRawPointer,
                      _ result: UnsafeMutablePointer<UnsafeMutableRawPointer?>) -> Int32 {
    var native: AudioUnit?
    let status = AudioToolbox.AudioComponentInstanceNew(component, &native)
    guard status == 0, let native else { return status }
    result.pointee = Unmanaged.passRetained(UnitContext(native, publicHandle)).toOpaque()
    return 0
}

@_cdecl("perry_media_unit_dispose")
public func mediaUnitDispose(_ handle: UnsafeMutableRawPointer?) -> Int32 {
    guard let handle else { return kAudio_ParamError }
    let box = unitContext(handle)
    let status = AudioToolbox.AudioComponentInstanceDispose(box.native)
    Unmanaged<UnitContext>.fromOpaque(handle).release()
    return status
}

// Operations without callback ownership. The C wrapper supplies the public
// handle and translates connection properties into render callbacks.
@_cdecl("perry_media_unit_call")
public func mediaUnitCall(_ handle: UnsafeMutableRawPointer?, _ operation: UInt32, _ a: UInt32, _ b: UInt32, _ c: UInt32,
                          _ data: UnsafeMutableRawPointer?, _ extra: UnsafeMutableRawPointer?) -> Int32 {
    guard let handle else { return kAudio_ParamError }
    let native = unitContext(handle).native
    switch operation {
    case 0: return AudioToolbox.AudioUnitInitialize(native)
    case 1: return AudioToolbox.AudioUnitUninitialize(native)
    case 2: return AudioToolbox.AudioUnitReset(native, a, b)
    case 3: return AudioToolbox.AudioOutputUnitStart(native)
    case 4: return AudioToolbox.AudioOutputUnitStop(native)
    case 5:
        guard let data, let extra else { return kAudio_ParamError }
        return AudioToolbox.AudioUnitGetProperty(native, a, b, c, data, extra.assumingMemoryBound(to: UInt32.self))
    case 6:
        var size: UInt32 = 0
        var writable: DarwinBoolean = false
        let status = AudioToolbox.AudioUnitGetPropertyInfo(native, a, b, c, &size, &writable)
        if status == 0 {
            data?.assumingMemoryBound(to: UInt32.self).pointee = size
            extra?.assumingMemoryBound(to: UInt8.self).pointee = writable.boolValue ? 1 : 0
        }
        return status
    case 7:
        let size = extra?.assumingMemoryBound(to: UInt32.self).pointee ?? 0
        return AudioToolbox.AudioUnitSetProperty(native, a, b, c, data.map(UnsafeRawPointer.init), size)
    case 8:
        guard let data else { return kAudio_ParamError }
        return AudioToolbox.AudioUnitGetParameter(native, a, b, c, data.assumingMemoryBound(to: Float.self))
    case 9:
        guard let data else { return kAudio_ParamError }
        let offset = extra?.assumingMemoryBound(to: UInt32.self).pointee ?? 0
        return AudioToolbox.AudioUnitSetParameter(native, a, b, c, data.assumingMemoryBound(to: Float.self).pointee, offset)
    default: return kAudio_ParamError
    }
}

@_cdecl("perry_media_unit_callback")
public func mediaUnitCallback(_ handle: UnsafeMutableRawPointer?, _ element: UInt32, _ proc: UnitRenderProc?, _ user: UnsafeMutableRawPointer?) -> Int32 {
    guard let handle else { return kAudio_ParamError }
    let native = unitContext(handle).native
    var callback = AURenderCallbackStruct(inputProc: proc.map { renderProc($0, user) }, inputProcRefCon: user)
    let size = UInt32(MemoryLayout<AURenderCallbackStruct>.size)
    return AudioToolbox.AudioUnitSetProperty(native, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input, element, &callback, size)
}

@_cdecl("perry_media_unit_render")
public func mediaUnitRender(_ handle: UnsafeMutableRawPointer?, _ flags: UnsafeMutablePointer<UInt32>?, _ time: UnsafeRawPointer?,
                            _ bus: UInt32, _ frames: UInt32, _ data: UnsafeMutableRawPointer?) -> Int32 {
    guard let handle, let time, let data else { return kAudio_ParamError }
    var nativeFlags = AudioUnitRenderActionFlags(rawValue: flags?.pointee ?? 0)
    let status = AudioToolbox.AudioUnitRender(unitContext(handle).native, &nativeFlags,
        time.assumingMemoryBound(to: AudioTimeStamp.self), bus, frames, data.assumingMemoryBound(to: AudioBufferList.self))
    flags?.pointee = nativeFlags.rawValue
    return status
}

@_cdecl("perry_media_unit_hook")
public func mediaUnitHook(_ handle: UnsafeMutableRawPointer?, _ kind: UInt32, _ id: UInt32, _ proc: UnsafeMutableRawPointer?,
                          _ user: UnsafeMutableRawPointer?, _ add: UInt8) -> Int32 {
    guard let handle, let proc else { return kAudio_ParamError }
    let box = unitContext(handle)
    return box.lock.withLock {
        let address = UInt(bitPattern: proc), userAddress = UInt(bitPattern: user)
        if add != 0 {
            let hook = UnitHook(id, address, userAddress)
            let status: Int32
            if kind == 0 {
                let callback = unsafeBitCast(proc, to: UnitListenerProc.self)
                let publicHandle = box.publicHandle
                status = AudioToolbox.AudioUnitAddPropertyListener(box.native, id, { _, _, property, scope, element in
                    callback(UnsafeMutableRawPointer(bitPattern: userAddress), UnsafeMutableRawPointer(bitPattern: publicHandle),
                             property, scope, element)
                }, hook.token)
            } else {
                let callback = unsafeBitCast(proc, to: UnitRenderProc.self)
                status = AudioToolbox.AudioUnitAddRenderNotify(box.native, renderProc(callback, user), hook.token)
            }
            if status == 0 {
                if kind == 0 { box.listeners.append(hook) } else { box.notifications.append(hook) }
            }
            return status
        }
        let hooks = kind == 0 ? box.listeners : box.notifications
        guard let hook = hooks.first(where: { $0.id == id && $0.address == address && $0.user == userAddress }) else { return 0 }
        let status: Int32
        if kind == 0 {
            status = AudioToolbox.AudioUnitRemovePropertyListenerWithUserData(box.native, id, { _, _, _, _, _ in }, hook.token)
        } else {
            status = AudioToolbox.AudioUnitRemoveRenderNotify(box.native, { _, _, _, _, _, _ in 0 }, hook.token)
        }
        if status == 0 {
            if kind == 0 { box.listeners.removeAll { $0 === hook } } else { box.notifications.removeAll { $0 === hook } }
        }
        return status
    }
}

@_cdecl("perry_media_unit_remove_listeners")
public func mediaUnitRemoveListeners(_ handle: UnsafeMutableRawPointer?, _ id: UInt32, _ proc: UnsafeMutableRawPointer?) -> Int32 {
    guard let handle, let proc else { return kAudio_ParamError }
    let box = unitContext(handle)
    return box.lock.withLock {
        let hooks = box.listeners.filter { $0.id == id && $0.address == UInt(bitPattern: proc) }
        for hook in hooks {
            let status = mediaUnitHook(handle, 0, id, proc, UnsafeMutableRawPointer(bitPattern: hook.user), 0)
            if status != 0 { return status }
        }
        return 0
    }
}

// The C factory owns its table and trailing storage. Swift owns only the
// adapter. A factory may synchronously instantiate another component in Open.
private let openingKey = "PerryAudioToolbox.openingUnit"
public typealias UnitFactory = @convention(c) @Sendable (UnsafeRawPointer) -> UnsafeMutableRawPointer?
private typealias UnitOpen = @convention(c) @Sendable (UnsafeMutableRawPointer, UnsafeMutableRawPointer) -> Int32
private typealias UnitClose = @convention(c) @Sendable (UnsafeMutableRawPointer) -> Int32
private typealias UnitLookup = @convention(c) @Sendable (Int16) -> OpaquePointer?

@_cdecl("perry_media_register")
public func mediaRegister(_ desc: UnsafeRawPointer, _ name: UnsafePointer<CChar>, _ version: UInt32,
                          _ factory: @escaping UnitFactory) -> OpaquePointer {
    AudioComponentRegister(desc.assumingMemoryBound(to: AudioComponentDescription.self),
                           String(cString: name) as NSString as CFString, version) { description in
        guard let table = factory(description) else { return nil }
        let words = table.assumingMemoryBound(to: UnsafeRawPointer?.self)
        guard let a = words[0], let b = words[1], let c = words[2] else { return nil }
        let open = unsafeBitCast(a, to: UnitOpen.self)
        let close = unsafeBitCast(b, to: UnitClose.self)
        let lookup = unsafeBitCast(c, to: UnitLookup.self)
        let address = UInt(bitPattern: table)
        let adapter = UnsafeMutablePointer<AudioComponentPlugInInterface>.allocate(capacity: 1)
        let release: @Sendable (UnsafeMutableRawPointer) -> Void = { pointer in
            let wrapper = pointer.assumingMemoryBound(to: AudioComponentPlugInInterface.self)
            wrapper.deinitialize(count: 1)
            wrapper.deallocate()
        }
        adapter.initialize(to: AudioComponentPlugInInterface(Open: { pointer, instance in
            let handle = (Thread.current.threadDictionary[openingKey] as? NSNumber)?.uintValue
            let status = open(UnsafeMutableRawPointer(bitPattern: address)!,
                              handle.flatMap(UnsafeMutableRawPointer.init(bitPattern:)) ?? UnsafeMutableRawPointer(instance))
            if status != 0 { release(pointer) }
            return status
        }, Close: { pointer in
            defer { release(pointer) }
            return close(UnsafeMutableRawPointer(bitPattern: address)!)
        }, Lookup: { lookup($0) }, reserved: nil))
        adapter.pointee.methodContext = table
        return adapter
    }
}

@_cdecl("perry_media_registered_new")
public func mediaRegisteredNew(_ component: OpaquePointer, _ publicHandle: UnsafeMutableRawPointer,
                               _ result: UnsafeMutablePointer<UnsafeMutableRawPointer?>) -> Int32 {
    let dictionary = Thread.current.threadDictionary
    let previous = dictionary[openingKey]
    dictionary[openingKey] = NSNumber(value: UInt(bitPattern: publicHandle))
    defer { dictionary[openingKey] = previous }
    return makeUnit(component, publicHandle, result)
}

@_cdecl("perry_media_schedule")
public func mediaSchedule(_ handle: UnsafeMutableRawPointer, _ events: UnsafeRawPointer, _ count: UInt32) -> Int32 {
    AudioUnitScheduleParameters(unitContext(handle).native, events.assumingMemoryBound(to: AudioUnitParameterEvent.self), count)
}

@_cdecl("perry_media_process")
public func mediaProcess(_ handle: UnsafeMutableRawPointer, _ flags: UnsafeMutablePointer<UInt32>?, _ time: UnsafeRawPointer,
                         _ frames: UInt32, _ inputCount: UInt32, _ inputs: UnsafeMutableRawPointer?,
                         _ outputCount: UInt32, _ outputs: UnsafeMutableRawPointer) -> Int32 {
    let native = unitContext(handle).native
    let timestamp = time.assumingMemoryBound(to: AudioTimeStamp.self)
    let actions = flags.map { UnsafeMutableRawPointer($0).assumingMemoryBound(to: AudioUnitRenderActionFlags.self) }
    guard let inputs else {
        return AudioUnitProcess(native, actions, timestamp, frames, outputs.assumingMemoryBound(to: AudioBufferList.self))
    }
    return AudioUnitProcessMultiple(native, actions, timestamp, frames, inputCount,
        inputs.assumingMemoryBound(to: UnsafePointer<AudioBufferList>.self), outputCount,
        outputs.assumingMemoryBound(to: UnsafeMutablePointer<AudioBufferList>.self))
}

@_cdecl("perry_media_unit_can_do")
public func mediaUnitCanDo(_ handle: UnsafeMutableRawPointer, _ selector: Int16) -> UInt8 {
    AudioComponentInstanceCanDo(unitContext(handle).native, selector) ? 1 : 0
}

// MARK: - AudioCodec
@_cdecl("perry_media_AudioCodecAppendInputBufferList")
public func mediaAudioCodecAppendInputBufferList(
    _ inCodec: UnsafeMutableRawPointer?,
    _ inBufferList: UnsafeRawPointer?,
    _ ioNumberPackets: UnsafeMutablePointer<UInt32>?,
    _ inPacketDescription: UnsafeRawPointer?,
    _ outBytesConsumed: UnsafeMutablePointer<UInt32>?
) -> Int32 {
    guard let inCodec, let inBufferList, let ioNumberPackets, let outBytesConsumed else { return kAudio_ParamError }
    return AudioToolbox.AudioCodecAppendInputBufferList(unitContext(inCodec).native, inBufferList.assumingMemoryBound(to: AudioBufferList.self), ioNumberPackets, inPacketDescription?.assumingMemoryBound(to: AudioStreamPacketDescription.self), outBytesConsumed)
}

@_cdecl("perry_media_AudioCodecAppendInputData")
public func mediaAudioCodecAppendInputData(
    _ inCodec: UnsafeMutableRawPointer?,
    _ inInputData: UnsafeRawPointer?,
    _ ioInputDataByteSize: UnsafeMutablePointer<UInt32>?,
    _ ioNumberPackets: UnsafeMutablePointer<UInt32>?,
    _ inPacketDescription: UnsafeRawPointer?
) -> Int32 {
    guard let inCodec, let inInputData, let ioInputDataByteSize, let ioNumberPackets else { return kAudio_ParamError }
    return AudioToolbox.AudioCodecAppendInputData(unitContext(inCodec).native, inInputData, ioInputDataByteSize, ioNumberPackets, inPacketDescription?.assumingMemoryBound(to: AudioStreamPacketDescription.self))
}

@_cdecl("perry_media_AudioCodecGetProperty")
public func mediaAudioCodecGetProperty(
    _ inCodec: UnsafeMutableRawPointer?,
    _ inPropertyID: UInt32,
    _ ioPropertyDataSize: UnsafeMutablePointer<UInt32>?,
    _ outPropertyData: UnsafeMutableRawPointer?
) -> Int32 {
    guard let inCodec, let ioPropertyDataSize, let outPropertyData else { return kAudio_ParamError }
    return AudioToolbox.AudioCodecGetProperty(unitContext(inCodec).native, inPropertyID, ioPropertyDataSize, outPropertyData)
}

@_cdecl("perry_media_AudioCodecGetPropertyInfo")
public func mediaAudioCodecGetPropertyInfo(
    _ inCodec: UnsafeMutableRawPointer?,
    _ inPropertyID: UInt32,
    _ outSize: UnsafeMutablePointer<UInt32>?,
    _ outWritable: UnsafeMutableRawPointer?
) -> Int32 {
    guard let inCodec else { return kAudio_ParamError }
    return AudioToolbox.AudioCodecGetPropertyInfo(unitContext(inCodec).native, inPropertyID, outSize, outWritable?.assumingMemoryBound(to: DarwinBoolean.self))
}

@_cdecl("perry_media_AudioCodecInitialize")
public func mediaAudioCodecInitialize(
    _ inCodec: UnsafeMutableRawPointer?,
    _ inInputFormat: UnsafeRawPointer?,
    _ inOutputFormat: UnsafeRawPointer?,
    _ inMagicCookie: UnsafeRawPointer?,
    _ inMagicCookieByteSize: UInt32
) -> Int32 {
    guard let inCodec else { return kAudio_ParamError }
    return AudioToolbox.AudioCodecInitialize(unitContext(inCodec).native, inInputFormat?.assumingMemoryBound(to: AudioStreamBasicDescription.self), inOutputFormat?.assumingMemoryBound(to: AudioStreamBasicDescription.self), inMagicCookie, inMagicCookieByteSize)
}

@_cdecl("perry_media_AudioCodecProduceOutputBufferList")
public func mediaAudioCodecProduceOutputBufferList(
    _ inCodec: UnsafeMutableRawPointer?,
    _ ioBufferList: UnsafeMutableRawPointer?,
    _ ioNumberPackets: UnsafeMutablePointer<UInt32>?,
    _ outPacketDescription: UnsafeMutableRawPointer?,
    _ outStatus: UnsafeMutablePointer<UInt32>?
) -> Int32 {
    guard let inCodec, let ioBufferList, let ioNumberPackets, let outStatus else { return kAudio_ParamError }
    return AudioToolbox.AudioCodecProduceOutputBufferList(unitContext(inCodec).native, ioBufferList.assumingMemoryBound(to: AudioBufferList.self), ioNumberPackets, outPacketDescription?.assumingMemoryBound(to: AudioStreamPacketDescription.self), outStatus)
}

@_cdecl("perry_media_AudioCodecProduceOutputPackets")
public func mediaAudioCodecProduceOutputPackets(
    _ inCodec: UnsafeMutableRawPointer?,
    _ outOutputData: UnsafeMutableRawPointer?,
    _ ioOutputDataByteSize: UnsafeMutablePointer<UInt32>?,
    _ ioNumberPackets: UnsafeMutablePointer<UInt32>?,
    _ outPacketDescription: UnsafeMutableRawPointer?,
    _ outStatus: UnsafeMutablePointer<UInt32>?
) -> Int32 {
    guard let inCodec, let outOutputData, let ioOutputDataByteSize, let ioNumberPackets, let outStatus else { return kAudio_ParamError }
    return AudioToolbox.AudioCodecProduceOutputPackets(unitContext(inCodec).native, outOutputData, ioOutputDataByteSize, ioNumberPackets, outPacketDescription?.assumingMemoryBound(to: AudioStreamPacketDescription.self), outStatus)
}

@_cdecl("perry_media_AudioCodecReset")
public func mediaAudioCodecReset(_ inCodec: UnsafeMutableRawPointer?) -> Int32 {
    guard let inCodec else { return kAudio_ParamError }
    return AudioToolbox.AudioCodecReset(unitContext(inCodec).native)
}

@_cdecl("perry_media_AudioCodecSetProperty")
public func mediaAudioCodecSetProperty(
    _ inCodec: UnsafeMutableRawPointer?,
    _ inPropertyID: UInt32,
    _ inPropertyDataSize: UInt32,
    _ inPropertyData: UnsafeRawPointer?
) -> Int32 {
    guard let inCodec, let inPropertyData else { return kAudio_ParamError }
    return AudioToolbox.AudioCodecSetProperty(unitContext(inCodec).native, inPropertyID, inPropertyDataSize, inPropertyData)
}

@_cdecl("perry_media_AudioCodecUninitialize")
public func mediaAudioCodecUninitialize(_ inCodec: UnsafeMutableRawPointer?) -> Int32 {
    guard let inCodec else { return kAudio_ParamError }
    return AudioToolbox.AudioCodecUninitialize(unitContext(inCodec).native)
}

// MARK: - MusicDevice
@_cdecl("perry_media_MusicDeviceMIDIEvent")
public func mediaMusicDeviceMIDIEvent(
    _ inUnit: UnsafeMutableRawPointer?,
    _ inStatus: UInt32,
    _ inData1: UInt32,
    _ inData2: UInt32,
    _ inOffsetSampleFrame: UInt32
) -> Int32 {
    guard let inUnit else { return kAudio_ParamError }
    return AudioToolbox.MusicDeviceMIDIEvent(unitContext(inUnit).native, inStatus, inData1, inData2, inOffsetSampleFrame)
}

@_cdecl("perry_media_MusicDeviceMIDIEventList")
public func mediaMusicDeviceMIDIEventList(
    _ inUnit: UnsafeMutableRawPointer?,
    _ inOffsetSampleFrame: UInt32,
    _ evtList: UnsafeRawPointer?
) -> Int32 {
    guard let inUnit, let evtList else { return kAudio_ParamError }
    return AudioToolbox.MusicDeviceMIDIEventList(unitContext(inUnit).native, inOffsetSampleFrame, evtList.assumingMemoryBound(to: MIDIEventList.self))
}

@_cdecl("perry_media_MusicDeviceSysEx")
public func mediaMusicDeviceSysEx(
    _ inUnit: UnsafeMutableRawPointer?,
    _ inData: UnsafePointer<UInt8>?,
    _ inLength: UInt32
) -> Int32 {
    guard let inUnit, let inData else { return kAudio_ParamError }
    return AudioToolbox.MusicDeviceSysEx(unitContext(inUnit).native, inData, inLength)
}

@_cdecl("perry_media_MusicDeviceStartNote")
public func mediaMusicDeviceStartNote(
    _ inUnit: UnsafeMutableRawPointer?,
    _ inInstrument: UInt32,
    _ inGroupID: UInt32,
    _ outNoteInstanceID: UnsafeMutablePointer<UInt32>?,
    _ inOffsetSampleFrame: UInt32,
    _ inParams: UnsafeRawPointer?
) -> Int32 {
    guard let inUnit, let outNoteInstanceID, let inParams else { return kAudio_ParamError }
    return AudioToolbox.MusicDeviceStartNote(unitContext(inUnit).native, inInstrument, inGroupID, outNoteInstanceID, inOffsetSampleFrame, inParams.assumingMemoryBound(to: MusicDeviceNoteParams.self))
}

@_cdecl("perry_media_MusicDeviceStopNote")
public func mediaMusicDeviceStopNote(
    _ inUnit: UnsafeMutableRawPointer?,
    _ inGroupID: UInt32,
    _ inNoteInstanceID: UInt32,
    _ inOffsetSampleFrame: UInt32
) -> Int32 {
    guard let inUnit else { return kAudio_ParamError }
    return AudioToolbox.MusicDeviceStopNote(unitContext(inUnit).native, inGroupID, inNoteInstanceID, inOffsetSampleFrame)
}

// The guest embeds the public unit in parameter and property events.
func listenerUnit(_ context: UnsafeMutableRawPointer) -> (AudioUnit, UInt) {
    let box = unitContext(context)
    return (box.native, box.publicHandle)
}

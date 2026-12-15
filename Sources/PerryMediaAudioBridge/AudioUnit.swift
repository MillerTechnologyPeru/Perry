import AudioToolbox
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
    if status == 0 { Unmanaged<UnitContext>.fromOpaque(handle).release() }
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
        guard let data, let extra else { return kAudio_ParamError }
        return AudioToolbox.AudioUnitGetParameter(native, a, b, c, data.assumingMemoryBound(to: Float.self))
    case 9:
        guard let data else { return kAudio_ParamError }
        let offset = extra?.assumingMemoryBound(to: UInt32.self).pointee ?? 0
        return AudioToolbox.AudioUnitSetParameter(native, a, b, c, data.assumingMemoryBound(to: Float.self).pointee, offset)
    default: return kAudio_ParamError
    }
}

@_cdecl("perry_media_unit_callback")
public func mediaUnitCallback(_ handle: UnsafeMutableRawPointer?, _ proc: UnitRenderProc?, _ user: UnsafeMutableRawPointer?) -> Int32 {
    guard let handle else { return kAudio_ParamError }
    let native = unitContext(handle).native
    var callback = AURenderCallbackStruct(inputProc: proc.map { renderProc($0, user) }, inputProcRefCon: user)
    var size = UInt32(MemoryLayout<AURenderCallbackStruct>.size)
    return AudioToolbox.AudioUnitSetProperty(native, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input, 0, &callback, size)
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

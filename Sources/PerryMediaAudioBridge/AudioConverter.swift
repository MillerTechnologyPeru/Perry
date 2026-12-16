import AudioToolbox

// The callback crosses the C boundary only during FillComplexBuffer. Media
// receives a Swift closure that forwards the original user data and buffers.
public typealias MediaAudioInputProc = @convention(c) @Sendable (
    UnsafeMutableRawPointer?, UnsafeMutablePointer<UInt32>?, UnsafeMutableRawPointer?,
    UnsafeMutableRawPointer?, UnsafeMutableRawPointer?
) -> Int32

@_cdecl("perry_media_audio_converter_new")
public func mediaAudioConverterNew(
    _ source: UnsafeRawPointer?, _ destination: UnsafeRawPointer?, _ result: UnsafeMutableRawPointer?
) -> Int32 {
    guard let result else { return kAudio_ParamError }
    let output = result.assumingMemoryBound(to: AudioConverterRef?.self)
    output.pointee = nil
    guard let source, let destination else { return kAudio_ParamError }
    return AudioToolbox.AudioConverterNew(source.assumingMemoryBound(to: AudioStreamBasicDescription.self),
                                          destination.assumingMemoryBound(to: AudioStreamBasicDescription.self), output)
}

@_cdecl("perry_media_audio_converter_dispose")
public func mediaAudioConverterDispose(_ handle: UnsafeMutableRawPointer?) -> Int32 {
    guard let handle else { return kAudio_ParamError }
    return AudioToolbox.AudioConverterDispose(OpaquePointer(handle))
}

@_cdecl("perry_media_audio_converter_reset")
public func mediaAudioConverterReset(_ handle: UnsafeMutableRawPointer?) -> Int32 {
    guard let handle else { return kAudio_ParamError }
    return AudioToolbox.AudioConverterReset(OpaquePointer(handle))
}

@_cdecl("perry_media_audio_converter_convert_buffer")
public func mediaAudioConverterConvertBuffer(
    _ handle: UnsafeMutableRawPointer?, _ size: UInt32, _ input: UnsafeRawPointer?,
    _ outputSize: UnsafeMutablePointer<UInt32>?, _ output: UnsafeMutableRawPointer?
) -> Int32 {
    guard let handle, let input, let outputSize, let output else { return kAudio_ParamError }
    return AudioToolbox.AudioConverterConvertBuffer(OpaquePointer(handle), size, input, outputSize, output)
}

@_cdecl("perry_media_audio_converter_convert_complex_buffer")
public func mediaAudioConverterConvertComplexBuffer(
    _ handle: UnsafeMutableRawPointer?, _ frames: UInt32, _ input: UnsafeRawPointer?, _ output: UnsafeMutableRawPointer?
) -> Int32 {
    guard let handle, let input, let output else { return kAudio_ParamError }
    return AudioToolbox.AudioConverterConvertComplexBuffer(
        OpaquePointer(handle), frames, input.assumingMemoryBound(to: AudioBufferList.self),
        output.assumingMemoryBound(to: AudioBufferList.self))
}

@_cdecl("perry_media_audio_converter_fill_complex_buffer")
public func mediaAudioConverterFillComplexBuffer(
    _ handle: UnsafeMutableRawPointer?, _ inputProc: MediaAudioInputProc?, _ user: UnsafeMutableRawPointer?,
    _ packets: UnsafeMutablePointer<UInt32>?, _ output: UnsafeMutableRawPointer?, _ descriptions: UnsafeMutableRawPointer?
) -> Int32 {
    guard let handle, let inputProc, let packets, let output else { return kAudio_ParamError }
    return AudioToolbox.AudioConverterFillComplexBuffer(
        OpaquePointer(handle), { converter, count, data, packetDescriptions, userData in
            inputProc(UnsafeMutableRawPointer(converter), count, UnsafeMutableRawPointer(data),
                      packetDescriptions.map(UnsafeMutableRawPointer.init), userData)
        }, user, packets, output.assumingMemoryBound(to: AudioBufferList.self),
        descriptions?.assumingMemoryBound(to: AudioStreamPacketDescription.self))
}

@_cdecl("perry_media_audio_converter_get_property_info")
public func mediaAudioConverterGetPropertyInfo(
    _ handle: UnsafeMutableRawPointer?, _ property: UInt32, _ size: UnsafeMutablePointer<UInt32>?,
    _ writable: UnsafeMutablePointer<UInt8>?
) -> Int32 {
    guard let handle else { return kAudio_ParamError }
    var canWrite: DarwinBoolean = false
    let status = AudioToolbox.AudioConverterGetPropertyInfo(OpaquePointer(handle), property, size, &canWrite)
    if status == 0 { writable?.pointee = canWrite.boolValue ? 1 : 0 }
    return status
}

@_cdecl("perry_media_audio_converter_get_property")
public func mediaAudioConverterGetProperty(
    _ handle: UnsafeMutableRawPointer?, _ property: UInt32, _ size: UnsafeMutablePointer<UInt32>?,
    _ value: UnsafeMutableRawPointer?
) -> Int32 {
    guard let handle, let size, let value else { return kAudio_ParamError }
    return AudioToolbox.AudioConverterGetProperty(OpaquePointer(handle), property, size, value)
}

@_cdecl("perry_media_audio_converter_set_property")
public func mediaAudioConverterSetProperty(
    _ handle: UnsafeMutableRawPointer?, _ property: UInt32, _ size: UInt32, _ value: UnsafeRawPointer?
) -> Int32 {
    guard let handle, let value else { return kAudio_ParamError }
    return AudioToolbox.AudioConverterSetProperty(OpaquePointer(handle), property, size, value)
}

@_cdecl("_AudioConverterNewSpecific")
public func mediaAudioConverterNewSpecific(
    _ source: UnsafeRawPointer?, _ destination: UnsafeRawPointer?, _ count: UInt32,
    _ classes: UnsafeRawPointer?, _ result: UnsafeMutablePointer<OpaquePointer?>?
) -> Int32 {
    guard let result else { return kAudio_ParamError }
    result.pointee = nil
    guard let source, let destination, let classes else { return kAudio_ParamError }
    return AudioToolbox.AudioConverterNewSpecific(
        source.assumingMemoryBound(to: AudioStreamBasicDescription.self),
        destination.assumingMemoryBound(to: AudioStreamBasicDescription.self), count,
        classes.assumingMemoryBound(to: AudioClassDescription.self), result)
}

@_cdecl("_AudioConverterNewWithOptions")
public func mediaAudioConverterNewWithOptions(
    _ source: UnsafeRawPointer?, _ destination: UnsafeRawPointer?, _ options: UInt32,
    _ result: UnsafeMutablePointer<OpaquePointer?>?
) -> Int32 {
    guard let result else { return kAudio_ParamError }
    result.pointee = nil
    guard let source, let destination else { return kAudio_ParamError }
    return AudioToolbox.AudioConverterNewWithOptions(
        source.assumingMemoryBound(to: AudioStreamBasicDescription.self),
        destination.assumingMemoryBound(to: AudioStreamBasicDescription.self),
        AudioConverterOptions(rawValue: options), result)
}

public typealias MediaByteInput = @convention(c) @Sendable (
    OpaquePointer, UnsafeMutablePointer<UInt32>, UnsafeMutablePointer<UnsafeMutableRawPointer?>, UnsafeMutableRawPointer?
) -> Int32

@_cdecl("_AudioConverterFillBuffer")
public func mediaAudioConverterFillBuffer(
    _ handle: OpaquePointer?, _ proc: MediaByteInput?, _ user: UnsafeMutableRawPointer?,
    _ bytes: UnsafeMutablePointer<UInt32>?, _ output: UnsafeMutableRawPointer?
) -> Int32 {
    guard let handle, let proc, let bytes, let output else { return kAudio_ParamError }
    return AudioToolbox.AudioConverterFillBuffer(handle, { converter, count, buffer, context in
        var data: UnsafeMutableRawPointer?
        let status = proc(converter, count, &data, context)
        guard status == noErr, count.pointee > 0 else { return status }
        guard let data else { return kAudio_ParamError }
        buffer.pointee = data
        return noErr
    }, user, bytes, output)
}

@_cdecl("_AudioConverterFillComplexBufferRealtimeSafe")
public func mediaAudioConverterFillRealtime(
    _ handle: OpaquePointer?, _ proc: MediaAudioInputProc?, _ user: UnsafeMutableRawPointer?,
    _ packets: UnsafeMutablePointer<UInt32>?, _ output: UnsafeMutableRawPointer?, _ descriptions: UnsafeMutableRawPointer?
) -> Int32 {
    guard let handle, let proc, let packets, let output else { return kAudio_ParamError }
    return AudioToolbox.AudioConverterFillComplexBufferRealtimeSafe(
        handle, { converter, count, data, info, context in
            proc(UnsafeMutableRawPointer(converter), count, UnsafeMutableRawPointer(data),
                 info.map(UnsafeMutableRawPointer.init), context)
        }, user, packets, output.assumingMemoryBound(to: AudioBufferList.self),
        descriptions?.assumingMemoryBound(to: AudioStreamPacketDescription.self))
}

@_cdecl("_AudioConverterFillComplexBufferWithPacketDependencies")
public func mediaAudioConverterFillDependencies(
    _ handle: OpaquePointer?, _ proc: MediaAudioInputProc?, _ user: UnsafeMutableRawPointer?,
    _ packets: UnsafeMutablePointer<UInt32>?, _ output: UnsafeMutableRawPointer?,
    _ descriptions: UnsafeMutableRawPointer?, _ dependencies: UnsafeMutableRawPointer?
) -> Int32 {
    guard let handle, let proc, let packets, let output, let dependencies else { return kAudio_ParamError }
    return AudioToolbox.AudioConverterFillComplexBufferWithPacketDependencies(
        handle, { converter, count, data, info, context in
            proc(UnsafeMutableRawPointer(converter), count, UnsafeMutableRawPointer(data),
                 info.map(UnsafeMutableRawPointer.init), context)
        }, user, packets, output.assumingMemoryBound(to: AudioBufferList.self),
        descriptions?.assumingMemoryBound(to: AudioStreamPacketDescription.self),
        dependencies.assumingMemoryBound(to: AudioStreamPacketDependencyDescription.self))
}

public typealias MediaPrepareCompletion = @convention(c) @Sendable (UnsafeMutableRawPointer?, Int32) -> Void

@_cdecl("perry_media_converter_prepare")
public func mediaConverterPrepare(_ flags: UInt32, _ reserved: UnsafeMutableRawPointer?,
                                  _ context: UnsafeMutableRawPointer?, _ completion: MediaPrepareCompletion?) {
    guard let completion else {
        AudioToolbox.AudioConverterPrepare(flags, reserved, nil)
        return
    }
    let address = UInt(bitPattern: context)
    AudioToolbox.AudioConverterPrepare(flags, reserved) { status in
        completion(UnsafeMutableRawPointer(bitPattern: address), status)
    }
}

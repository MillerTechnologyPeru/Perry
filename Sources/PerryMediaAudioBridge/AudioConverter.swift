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

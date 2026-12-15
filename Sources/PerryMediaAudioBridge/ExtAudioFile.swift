import AudioToolbox

@_cdecl("perry_media_ext_audio_file_wrap")
public func mediaExtAudioFileWrap(_ file: UnsafeMutableRawPointer?, _ writing: UInt8,
                                  _ result: UnsafeMutableRawPointer?) -> Int32 {
    guard let result else { return kAudio_ParamError }
    let output = result.assumingMemoryBound(to: ExtAudioFileRef?.self)
    output.pointee = nil
    guard let file else { return kAudio_ParamError }
    return AudioToolbox.ExtAudioFileWrapAudioFileID(OpaquePointer(file), writing != 0, output)
}

@_cdecl("perry_media_ext_audio_file_dispose")
public func mediaExtAudioFileDispose(_ file: UnsafeMutableRawPointer?) -> Int32 {
    guard let file else { return kAudio_ParamError }
    return AudioToolbox.ExtAudioFileDispose(OpaquePointer(file))
}

@_cdecl("perry_media_ext_audio_file_read")
public func mediaExtAudioFileRead(_ file: UnsafeMutableRawPointer?, _ frames: UnsafeMutablePointer<UInt32>?,
                                  _ data: UnsafeMutableRawPointer?) -> Int32 {
    guard let file, let frames, let data else { return kAudio_ParamError }
    return AudioToolbox.ExtAudioFileRead(OpaquePointer(file), frames, data.assumingMemoryBound(to: AudioBufferList.self))
}

@_cdecl("perry_media_ext_audio_file_write")
public func mediaExtAudioFileWrite(_ file: UnsafeMutableRawPointer?, _ frames: UInt32,
                                   _ data: UnsafeRawPointer?, _ async: UInt8) -> Int32 {
    guard let file, let data else { return kAudio_ParamError }
    let buffers = data.assumingMemoryBound(to: AudioBufferList.self)
    if async != 0 { return AudioToolbox.ExtAudioFileWriteAsync(OpaquePointer(file), frames, buffers) }
    return AudioToolbox.ExtAudioFileWrite(OpaquePointer(file), frames, buffers)
}

@_cdecl("perry_media_ext_audio_file_seek")
public func mediaExtAudioFileSeek(_ file: UnsafeMutableRawPointer?, _ frame: Int64) -> Int32 {
    guard let file else { return kAudio_ParamError }
    return AudioToolbox.ExtAudioFileSeek(OpaquePointer(file), frame)
}

@_cdecl("perry_media_ext_audio_file_tell")
public func mediaExtAudioFileTell(_ file: UnsafeMutableRawPointer?, _ frame: UnsafeMutablePointer<Int64>?) -> Int32 {
    guard let file, let frame else { return kAudio_ParamError }
    return AudioToolbox.ExtAudioFileTell(OpaquePointer(file), frame)
}

@_cdecl("perry_media_ext_audio_file_get_property_info")
public func mediaExtAudioFileGetPropertyInfo(_ file: UnsafeMutableRawPointer?, _ property: UInt32,
                                            _ size: UnsafeMutablePointer<UInt32>?,
                                            _ writable: UnsafeMutablePointer<UInt8>?) -> Int32 {
    guard let file else { return kAudio_ParamError }
    var flag: DarwinBoolean = false
    let status = AudioToolbox.ExtAudioFileGetPropertyInfo(OpaquePointer(file), property, size, &flag)
    if status == 0 { writable?.pointee = flag.boolValue ? 1 : 0 }
    return status
}

@_cdecl("perry_media_ext_audio_file_get_property")
public func mediaExtAudioFileGetProperty(_ file: UnsafeMutableRawPointer?, _ property: UInt32,
                                        _ size: UnsafeMutablePointer<UInt32>?, _ value: UnsafeMutableRawPointer?) -> Int32 {
    guard let file, let size, let value else { return kAudio_ParamError }
    return AudioToolbox.ExtAudioFileGetProperty(OpaquePointer(file), property, size, value)
}

@_cdecl("perry_media_ext_audio_file_set_property")
public func mediaExtAudioFileSetProperty(_ file: UnsafeMutableRawPointer?, _ property: UInt32,
                                        _ size: UInt32, _ value: UnsafeRawPointer?) -> Int32 {
    guard let file, let value else { return kAudio_ParamError }
    return AudioToolbox.ExtAudioFileSetProperty(OpaquePointer(file), property, size, value)
}

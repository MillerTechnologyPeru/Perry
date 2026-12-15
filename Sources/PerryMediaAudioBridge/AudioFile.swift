import AudioToolbox
import Foundation

// Perry converts the caller's CFURL to a filesystem path before crossing
// into Swift. Media owns the returned file until AudioFileClose.
@_cdecl("perry_media_audio_file_open")
public func mediaAudioFileOpen(
    _ path: UnsafePointer<CChar>?, _ permissions: Int8, _ hint: UInt32, _ result: UnsafeMutableRawPointer?
) -> Int32 {
    guard let result else { return kAudio_ParamError }
    let output = result.assumingMemoryBound(to: AudioFileID?.self)
    output.pointee = nil
    guard let path, let permissions = AudioFilePermissions(rawValue: permissions) else { return kAudio_ParamError }
    let url = URL(fileURLWithPath: String(cString: path)) as NSURL
    return AudioToolbox.AudioFileOpenURL(url, permissions, hint, output)
}

@_cdecl("perry_media_audio_file_create")
public func mediaAudioFileCreate(
    _ path: UnsafePointer<CChar>?, _ type: UInt32, _ format: UnsafeRawPointer?,
    _ flags: UInt32, _ result: UnsafeMutableRawPointer?
) -> Int32 {
    guard let result else { return kAudio_ParamError }
    let output = result.assumingMemoryBound(to: AudioFileID?.self)
    output.pointee = nil
    guard let path, let format else { return kAudio_ParamError }
    let url = URL(fileURLWithPath: String(cString: path)) as NSURL
    return AudioToolbox.AudioFileCreateWithURL(url, type, format.assumingMemoryBound(to: AudioStreamBasicDescription.self),
                                               AudioFileFlags(rawValue: flags), output)
}

@_cdecl("perry_media_audio_file_close")
public func mediaAudioFileClose(_ file: UnsafeMutableRawPointer?) -> Int32 {
    guard let file else { return kAudioFileNotOpenError }
    return AudioToolbox.AudioFileClose(OpaquePointer(file))
}

@_cdecl("perry_media_audio_file_get_property_info")
public func mediaAudioFileGetPropertyInfo(
    _ file: UnsafeMutableRawPointer?, _ property: UInt32, _ size: UnsafeMutablePointer<UInt32>?,
    _ writable: UnsafeMutablePointer<UInt32>?
) -> Int32 {
    guard let file else { return kAudioFileNotOpenError }
    return AudioToolbox.AudioFileGetPropertyInfo(OpaquePointer(file), property, size, writable)
}

@_cdecl("perry_media_audio_file_get_property")
public func mediaAudioFileGetProperty(
    _ file: UnsafeMutableRawPointer?, _ property: UInt32, _ size: UnsafeMutablePointer<UInt32>?,
    _ value: UnsafeMutableRawPointer?
) -> Int32 {
    guard let file else { return kAudioFileNotOpenError }
    guard let size, let value else { return kAudio_ParamError }
    return AudioToolbox.AudioFileGetProperty(OpaquePointer(file), property, size, value)
}

@_cdecl("perry_media_audio_file_set_property")
public func mediaAudioFileSetProperty(
    _ file: UnsafeMutableRawPointer?, _ property: UInt32, _ size: UInt32, _ value: UnsafeRawPointer?
) -> Int32 {
    guard let file else { return kAudioFileNotOpenError }
    guard let value else { return kAudio_ParamError }
    return AudioToolbox.AudioFileSetProperty(OpaquePointer(file), property, size, value)
}

@_cdecl("perry_media_audio_file_read_packets")
public func mediaAudioFileReadPackets(
    _ file: UnsafeMutableRawPointer?, _ cache: UInt8, _ bytes: UnsafeMutablePointer<UInt32>?,
    _ descriptions: UnsafeMutableRawPointer?, _ start: Int64, _ packets: UnsafeMutablePointer<UInt32>?,
    _ buffer: UnsafeMutableRawPointer?, _ hasCapacity: UInt8
) -> Int32 {
    guard let file else { return kAudioFileNotOpenError }
    guard let packets, hasCapacity == 0 || bytes != nil else { return kAudio_ParamError }
    let requested = packets.pointee
    var capacity = hasCapacity == 0 ? UInt32.max : bytes!.pointee
    let status = AudioToolbox.AudioFileReadPacketData(
        OpaquePointer(file), cache != 0, &capacity, descriptions?.assumingMemoryBound(to: AudioStreamPacketDescription.self),
        start, packets, buffer)
    if status == 0 {
        bytes?.pointee = capacity
        if hasCapacity != 0, requested > 0, packets.pointee == 0 { return kAudioFileEndOfFileError }
    }
    return status
}

@_cdecl("perry_media_audio_file_read_bytes")
public func mediaAudioFileReadBytes(
    _ file: UnsafeMutableRawPointer?, _ cache: UInt8, _ start: Int64,
    _ bytes: UnsafeMutablePointer<UInt32>?, _ buffer: UnsafeMutableRawPointer?
) -> Int32 {
    guard let file else { return kAudioFileNotOpenError }
    guard let bytes, let buffer else { return kAudio_ParamError }
    return AudioToolbox.AudioFileReadBytes(OpaquePointer(file), cache != 0, start, bytes, buffer)
}

@_cdecl("perry_media_audio_file_write_packets")
public func mediaAudioFileWritePackets(
    _ file: UnsafeMutableRawPointer?, _ cache: UInt8, _ bytes: UInt32, _ descriptions: UnsafeRawPointer?,
    _ start: Int64, _ packets: UnsafeMutablePointer<UInt32>?, _ buffer: UnsafeRawPointer?
) -> Int32 {
    guard let file else { return kAudioFileNotOpenError }
    guard let packets, let buffer else { return kAudio_ParamError }
    return AudioToolbox.AudioFileWritePackets(
        OpaquePointer(file), cache != 0, bytes, descriptions?.assumingMemoryBound(to: AudioStreamPacketDescription.self), start, packets, buffer)
}

@_cdecl("perry_media_audio_file_write_bytes")
public func mediaAudioFileWriteBytes(
    _ file: UnsafeMutableRawPointer?, _ cache: UInt8, _ start: Int64,
    _ bytes: UnsafeMutablePointer<UInt32>?, _ buffer: UnsafeRawPointer?
) -> Int32 {
    guard let file else { return kAudioFileNotOpenError }
    guard let bytes, let buffer else { return kAudio_ParamError }
    return AudioToolbox.AudioFileWriteBytes(OpaquePointer(file), cache != 0, start, bytes, buffer)
}

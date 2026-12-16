import AudioToolbox
import Foundation

public typealias StreamPropertyProc = @convention(c) @Sendable (
    UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, UInt32, UnsafeMutablePointer<UInt32>?
) -> Void
public typealias StreamPacketsProc = @convention(c) @Sendable (
    UnsafeMutableRawPointer?, UInt32, UInt32, UnsafeRawPointer?, UnsafeMutableRawPointer?
) -> Void

private final class StreamContext: @unchecked Sendable {
    let user: UnsafeMutableRawPointer?
    let property: StreamPropertyProc
    let packets: StreamPacketsProc
    var native: AudioFileStreamID?

    init(_ user: UnsafeMutableRawPointer?, _ property: @escaping StreamPropertyProc, _ packets: @escaping StreamPacketsProc) {
        self.user = user
        self.property = property
        self.packets = packets
    }

    var reference: UnsafeMutableRawPointer { Unmanaged.passUnretained(self).toOpaque() }
}

private func streamContext(_ handle: UnsafeMutableRawPointer) -> StreamContext {
    Unmanaged<StreamContext>.fromOpaque(handle).takeUnretainedValue()
}

@_cdecl("perry_media_stream_open")
public func mediaStreamOpen(_ user: UnsafeMutableRawPointer?, _ property: StreamPropertyProc?, _ packets: StreamPacketsProc?,
                            _ hint: UInt32, _ result: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard let result else { return kAudio_ParamError }
    result.pointee = nil
    guard let property, let packets else { return kAudio_ParamError }
    let box = StreamContext(user, property, packets)
    var native: AudioFileStreamID?
    let status = AudioToolbox.AudioFileStreamOpen(user, { [weak box] _, _, id, flags in
        guard let box, box.native != nil else { return }
        var raw = flags.pointee.rawValue
        box.property(box.user, box.reference, id, &raw)
        flags.pointee = AudioFileStreamPropertyFlags(rawValue: raw)
    }, { [weak box] _, size, count, data, descriptions in
        guard let box, box.native != nil else { return }
        box.packets(box.user, size, count, data, descriptions.map(UnsafeMutableRawPointer.init))
    }, hint, &native)
    guard status == 0, let native else { return status }
    box.native = native
    result.pointee = Unmanaged.passRetained(box).toOpaque()
    return 0
}

@_cdecl("perry_media_stream_parse")
public func mediaStreamParse(_ handle: UnsafeMutableRawPointer?, _ size: UInt32, _ data: UnsafeRawPointer?, _ flags: UInt32) -> Int32 {
    guard let handle else { return kAudio_ParamError }
    let box = streamContext(handle)
    guard let native = box.native, data != nil || size == 0 else { return kAudio_ParamError }
    return withExtendedLifetime(box) {
        AudioToolbox.AudioFileStreamParseBytes(native, size, data, AudioFileStreamParseFlags(rawValue: flags))
    }
}

@_cdecl("perry_media_stream_seek")
public func mediaStreamSeek(_ handle: UnsafeMutableRawPointer?, _ packet: Int64, _ offset: UnsafeMutablePointer<Int64>?,
                            _ flags: UnsafeMutablePointer<UInt32>?) -> Int32 {
    guard let handle, let native = streamContext(handle).native, let offset, let flags else { return kAudio_ParamError }
    var nativeFlags = AudioFileStreamSeekFlags(rawValue: flags.pointee)
    let status = AudioToolbox.AudioFileStreamSeek(native, packet, offset, &nativeFlags)
    flags.pointee = nativeFlags.rawValue
    return status
}

@_cdecl("perry_media_stream_info")
public func mediaStreamInfo(_ handle: UnsafeMutableRawPointer?, _ id: UInt32, _ size: UnsafeMutablePointer<UInt32>?,
                            _ writable: UnsafeMutablePointer<UInt8>?) -> Int32 {
    guard let handle, let native = streamContext(handle).native else { return kAudio_ParamError }
    var flag: DarwinBoolean = false
    let status = AudioToolbox.AudioFileStreamGetPropertyInfo(native, id, size, &flag)
    writable?.pointee = flag.boolValue ? 1 : 0
    return status
}

@_cdecl("perry_media_stream_get")
public func mediaStreamGet(_ handle: UnsafeMutableRawPointer?, _ id: UInt32, _ size: UnsafeMutablePointer<UInt32>?,
                           _ data: UnsafeMutableRawPointer?) -> Int32 {
    guard let handle, let native = streamContext(handle).native, let size, let data else { return kAudio_ParamError }
    return AudioToolbox.AudioFileStreamGetProperty(native, id, size, data)
}

@_cdecl("perry_media_stream_set")
public func mediaStreamSet(_ handle: UnsafeMutableRawPointer?, _ id: UInt32, _ size: UInt32, _ data: UnsafeRawPointer?) -> Int32 {
    guard let handle, let native = streamContext(handle).native, let data else { return kAudio_ParamError }
    return AudioToolbox.AudioFileStreamSetProperty(native, id, size, data)
}

@_cdecl("perry_media_stream_close")
public func mediaStreamClose(_ handle: UnsafeMutableRawPointer?) -> Int32 {
    guard let handle else { return kAudio_ParamError }
    let box = streamContext(handle)
    guard let native = box.native else { return kAudio_ParamError }
    box.native = nil
    let status = AudioToolbox.AudioFileStreamClose(native)
    Unmanaged<StreamContext>.fromOpaque(handle).release()
    return status
}

@_spi(MIDIHost) import AudioToolbox
import Foundation

public typealias GuestMusicOutput = @convention(c) @Sendable (
    UInt, UInt32, Int32, UnsafePointer<UInt8>, UInt32
) -> Void

@_cdecl("perry_media_new_sequence")
public func mediaNewMusicSequence(_ outSequence: UnsafeMutablePointer<OpaquePointer?>?,
                                  _ output: @escaping GuestMusicOutput) -> Int32 {
    guard let outSequence else { return kAudio_ParamError }
    let status = AudioToolbox.NewMusicSequence(outSequence)
    guard status == noErr, let sequence = outSequence.pointee else { return status }
    let address = UInt(bitPattern: sequence)
    AudioToolbox.MusicSequenceSetHostOutput(sequence) { endpoint, node, bytes in
        bytes.withUnsafeBufferPointer { buffer in
            guard let first = buffer.baseAddress, !buffer.isEmpty else { return }
            output(address, endpoint ?? 0, node ?? -1, first, UInt32(buffer.count))
        }
    }
    return noErr
}

@_cdecl("perry_media_dispose_sequence")
public func mediaDisposeMusicSequence(_ inSequence: OpaquePointer?) -> Int32 {
    guard let inSequence else { return kAudio_ParamError }
    return AudioToolbox.DisposeMusicSequence(inSequence)
}

@_cdecl("_MusicSequenceNewTrack")
public func mediaMusicSequenceNewTrack(_ inSequence: OpaquePointer?, _ outTrack: UnsafeMutablePointer<OpaquePointer?>?) -> Int32 {
    guard let inSequence, let outTrack else { return kAudio_ParamError }
    return AudioToolbox.MusicSequenceNewTrack(inSequence, outTrack)
}

@_cdecl("_MusicSequenceDisposeTrack")
public func mediaMusicSequenceDisposeTrack(_ inSequence: OpaquePointer?, _ inTrack: OpaquePointer?) -> Int32 {
    guard let inSequence, let inTrack else { return kAudio_ParamError }
    return AudioToolbox.MusicSequenceDisposeTrack(inSequence, inTrack)
}

@_cdecl("_MusicSequenceGetTrackCount")
public func mediaMusicSequenceGetTrackCount(
    _ inSequence: OpaquePointer?,
    _ outNumberOfTracks: UnsafeMutablePointer<UInt32>?
) -> Int32 {
    guard let inSequence, let outNumberOfTracks else { return kAudio_ParamError }
    return AudioToolbox.MusicSequenceGetTrackCount(inSequence, outNumberOfTracks)
}

@_cdecl("_MusicSequenceGetIndTrack")
public func mediaMusicSequenceGetIndTrack(
    _ inSequence: OpaquePointer?,
    _ inTrackIndex: UInt32,
    _ outTrack: UnsafeMutablePointer<OpaquePointer?>?
) -> Int32 {
    guard let inSequence, let outTrack else { return kAudio_ParamError }
    return AudioToolbox.MusicSequenceGetIndTrack(inSequence, inTrackIndex, outTrack)
}

@_cdecl("_MusicSequenceGetTrackIndex")
public func mediaMusicSequenceGetTrackIndex(
    _ inSequence: OpaquePointer?,
    _ inTrack: OpaquePointer?,
    _ outTrackIndex: UnsafeMutablePointer<UInt32>?
) -> Int32 {
    guard let inSequence, let inTrack, let outTrackIndex else { return kAudio_ParamError }
    return AudioToolbox.MusicSequenceGetTrackIndex(inSequence, inTrack, outTrackIndex)
}

@_cdecl("_MusicSequenceGetTempoTrack")
public func mediaMusicSequenceGetTempoTrack(
    _ inSequence: OpaquePointer?,
    _ outTrack: UnsafeMutablePointer<OpaquePointer?>?
) -> Int32 {
    guard let inSequence, let outTrack else { return kAudio_ParamError }
    return AudioToolbox.MusicSequenceGetTempoTrack(inSequence, outTrack)
}

@_cdecl("_MusicSequenceSetMIDIEndpoint")
public func mediaMusicSequenceSetMIDIEndpoint(_ inSequence: OpaquePointer?, _ inEndpoint: UInt32) -> Int32 {
    guard let inSequence else { return kAudio_ParamError }
    return AudioToolbox.MusicSequenceSetMIDIEndpoint(inSequence, inEndpoint)
}

@_cdecl("_MusicSequenceSetSequenceType")
public func mediaMusicSequenceSetSequenceType(_ inSequence: OpaquePointer?, _ inType: UInt32) -> Int32 {
    guard let inSequence, let type = MusicSequenceType(rawValue: inType) else { return kAudio_ParamError }
    return AudioToolbox.MusicSequenceSetSequenceType(inSequence, type)
}

@_cdecl("_MusicSequenceGetSequenceType")
public func mediaMusicSequenceGetSequenceType(_ inSequence: OpaquePointer?, _ outType: UnsafeMutablePointer<UInt32>?) -> Int32 {
    guard let inSequence, let outType else { return kAudio_ParamError }
    var type = MusicSequenceType.beats
    let status = AudioToolbox.MusicSequenceGetSequenceType(inSequence, &type)
    if status == 0 { outType.pointee = type.rawValue }
    return status
}

@_cdecl("_MusicSequenceReverse")
public func mediaMusicSequenceReverse(_ inSequence: OpaquePointer?) -> Int32 {
    guard let inSequence else { return kAudio_ParamError }
    return AudioToolbox.MusicSequenceReverse(inSequence)
}

@_cdecl("perry_media_MusicSequenceGetSecondsForBeats")
public func mediaMusicSequenceGetSecondsForBeats(
    _ inSequence: OpaquePointer?,
    _ inBeats: Double,
    _ outSeconds: UnsafeMutablePointer<Double>?
) -> Int32 {
    guard let inSequence, let outSeconds else { return kAudio_ParamError }
    return AudioToolbox.MusicSequenceGetSecondsForBeats(inSequence, inBeats, outSeconds)
}

@_cdecl("perry_media_MusicSequenceGetBeatsForSeconds")
public func mediaMusicSequenceGetBeatsForSeconds(
    _ inSequence: OpaquePointer?,
    _ inSeconds: Double,
    _ outBeats: UnsafeMutablePointer<Double>?
) -> Int32 {
    guard let inSequence, let outBeats else { return kAudio_ParamError }
    return AudioToolbox.MusicSequenceGetBeatsForSeconds(inSequence, inSeconds, outBeats)
}

@_cdecl("perry_media_MusicSequenceBeatsToBarBeatTime")
public func mediaMusicSequenceBeatsToBarBeatTime(
    _ inSequence: OpaquePointer?,
    _ inBeats: Double,
    _ inSubbeatDivisor: UInt32,
    _ outBarBeatTime: UnsafeMutableRawPointer?
) -> Int32 {
    guard let inSequence, let outBarBeatTime else { return kAudio_ParamError }
    return AudioToolbox.MusicSequenceBeatsToBarBeatTime(inSequence, inBeats, inSubbeatDivisor, outBarBeatTime.assumingMemoryBound(to: CABarBeatTime.self))
}

@_cdecl("_MusicSequenceBarBeatTimeToBeats")
public func mediaMusicSequenceBarBeatTimeToBeats(
    _ inSequence: OpaquePointer?,
    _ inBarBeatTime: UnsafeRawPointer?,
    _ outBeats: UnsafeMutablePointer<Double>?
) -> Int32 {
    guard let inSequence, let inBarBeatTime, let outBeats else { return kAudio_ParamError }
    return AudioToolbox.MusicSequenceBarBeatTimeToBeats(inSequence, inBarBeatTime.assumingMemoryBound(to: CABarBeatTime.self), outBeats)
}

@_cdecl("perry_sequence_file")
public func mediaSequenceFile(_ sequence: OpaquePointer?, _ path: UnsafePointer<CChar>, _ type: UInt32,
                              _ flags: UInt32, _ resolution: Int16, _ write: UInt8) -> Int32 {
    guard let sequence, let kind = MusicSequenceFileTypeID(rawValue: type) else { return kAudio_ParamError }
    let url = URL(fileURLWithPath: String(cString: path)) as NSURL
    if write != 0 { return MusicSequenceFileCreate(sequence, url, kind, .init(rawValue: flags), resolution) }
    return MusicSequenceFileLoad(sequence, url, kind, .init(rawValue: flags))
}

@_cdecl("perry_sequence_load_data")
public func mediaSequenceLoadData(_ sequence: OpaquePointer?, _ bytes: UnsafeRawPointer?, _ length: Int,
                                  _ type: UInt32, _ flags: UInt32) -> Int32 {
    guard let sequence, let bytes, length > 0, let kind = MusicSequenceFileTypeID(rawValue: type) else { return kAudio_ParamError }
    return MusicSequenceFileLoadData(sequence, NSData(bytes: bytes, length: length), kind, .init(rawValue: flags))
}

public typealias GuestDataCreate = @convention(c) (UnsafeRawPointer?, UnsafeRawPointer?, Int) -> UnsafeMutableRawPointer?

@_cdecl("perry_sequence_create_data")
public func mediaSequenceCreateData(_ sequence: OpaquePointer?, _ type: UInt32, _ flags: UInt32, _ resolution: Int16,
                                    _ create: GuestDataCreate, _ result: UnsafeMutablePointer<UnsafeMutableRawPointer?>) -> Int32 {
    guard let sequence, let kind = MusicSequenceFileTypeID(rawValue: type) else { return kAudio_ParamError }
    var output: Unmanaged<NSData>?
    let status = MusicSequenceFileCreateData(sequence, kind, .init(rawValue: flags), resolution, &output)
    guard status == 0, let data = output?.takeRetainedValue() else { return status }
    result.pointee = create(nil, data.bytes, data.length)
    return result.pointee == nil ? -108 : 0
}

public typealias GuestMusicCallback = @convention(c) @Sendable (
    UnsafeMutableRawPointer?, OpaquePointer, OpaquePointer, Double, UnsafeRawPointer, Double, Double
) -> Void

@_cdecl("_MusicSequenceSetUserCallback")
public func mediaSequenceCallback(_ sequence: OpaquePointer?, _ callback: GuestMusicCallback?, _ user: UnsafeMutableRawPointer?) -> Int32 {
    guard let sequence else { return kAudio_ParamError }
    guard let callback else { return MusicSequenceSetUserCallback(sequence, nil, nil) }
    return MusicSequenceSetUserCallback(sequence, { context, sequence, track, time, event, start, end in
        callback(context, sequence, track, time, event, start, end)
    }, user)
}

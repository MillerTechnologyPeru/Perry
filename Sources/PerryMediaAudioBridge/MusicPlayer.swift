import AudioToolbox

@_cdecl("_NewMusicPlayer")
public func mediaNewMusicPlayer(_ outPlayer: UnsafeMutablePointer<OpaquePointer?>?) -> Int32 {
    guard let outPlayer else { return kAudio_ParamError }
    return AudioToolbox.NewMusicPlayer(outPlayer)
}

@_cdecl("_DisposeMusicPlayer")
public func mediaDisposeMusicPlayer(_ inPlayer: OpaquePointer?) -> Int32 {
    guard let inPlayer else { return kAudio_ParamError }
    return AudioToolbox.DisposeMusicPlayer(inPlayer)
}

@_cdecl("_MusicPlayerSetSequence")
public func mediaMusicPlayerSetSequence(_ inPlayer: OpaquePointer?, _ inSequence: OpaquePointer?) -> Int32 {
    guard let inPlayer else { return kAudio_ParamError }
    return AudioToolbox.MusicPlayerSetSequence(inPlayer, inSequence)
}

@_cdecl("_MusicPlayerGetSequence")
public func mediaMusicPlayerGetSequence(
    _ inPlayer: OpaquePointer?,
    _ outSequence: UnsafeMutablePointer<OpaquePointer?>?
) -> Int32 {
    guard let inPlayer, let outSequence else { return kAudio_ParamError }
    return AudioToolbox.MusicPlayerGetSequence(inPlayer, outSequence)
}

@_cdecl("perry_media_MusicPlayerSetTime")
public func mediaMusicPlayerSetTime(_ inPlayer: OpaquePointer?, _ inTime: Double) -> Int32 {
    guard let inPlayer else { return kAudio_ParamError }
    return AudioToolbox.MusicPlayerSetTime(inPlayer, inTime)
}

@_cdecl("_MusicPlayerGetTime")
public func mediaMusicPlayerGetTime(_ inPlayer: OpaquePointer?, _ outTime: UnsafeMutablePointer<Double>?) -> Int32 {
    guard let inPlayer, let outTime else { return kAudio_ParamError }
    return AudioToolbox.MusicPlayerGetTime(inPlayer, outTime)
}

@_cdecl("perry_media_MusicPlayerGetHostTimeForBeats")
public func mediaMusicPlayerGetHostTimeForBeats(
    _ inPlayer: OpaquePointer?,
    _ inBeats: Double,
    _ outHostTime: UnsafeMutablePointer<UInt64>?
) -> Int32 {
    guard let inPlayer, let outHostTime else { return kAudio_ParamError }
    return AudioToolbox.MusicPlayerGetHostTimeForBeats(inPlayer, inBeats, outHostTime)
}

@_cdecl("_MusicPlayerGetBeatsForHostTime")
public func mediaMusicPlayerGetBeatsForHostTime(
    _ inPlayer: OpaquePointer?,
    _ inHostTime: UInt64,
    _ outBeats: UnsafeMutablePointer<Double>?
) -> Int32 {
    guard let inPlayer, let outBeats else { return kAudio_ParamError }
    return AudioToolbox.MusicPlayerGetBeatsForHostTime(inPlayer, inHostTime, outBeats)
}

@_cdecl("_MusicPlayerPreroll")
public func mediaMusicPlayerPreroll(_ inPlayer: OpaquePointer?) -> Int32 {
    guard let inPlayer else { return kAudio_ParamError }
    return AudioToolbox.MusicPlayerPreroll(inPlayer)
}

@_cdecl("_MusicPlayerStart")
public func mediaMusicPlayerStart(_ inPlayer: OpaquePointer?) -> Int32 {
    guard let inPlayer else { return kAudio_ParamError }
    return AudioToolbox.MusicPlayerStart(inPlayer)
}

@_cdecl("_MusicPlayerStop")
public func mediaMusicPlayerStop(_ inPlayer: OpaquePointer?) -> Int32 {
    guard let inPlayer else { return kAudio_ParamError }
    return AudioToolbox.MusicPlayerStop(inPlayer)
}

@_cdecl("_MusicPlayerIsPlaying")
public func mediaMusicPlayerIsPlaying(_ inPlayer: OpaquePointer?, _ outIsPlaying: UnsafeMutableRawPointer?) -> Int32 {
    guard let inPlayer, let outIsPlaying else { return kAudio_ParamError }
    return AudioToolbox.MusicPlayerIsPlaying(inPlayer, outIsPlaying.assumingMemoryBound(to: DarwinBoolean.self))
}

@_cdecl("perry_media_MusicPlayerSetPlayRateScalar")
public func mediaMusicPlayerSetPlayRateScalar(_ inPlayer: OpaquePointer?, _ inScaleRate: Double) -> Int32 {
    guard let inPlayer else { return kAudio_ParamError }
    return AudioToolbox.MusicPlayerSetPlayRateScalar(inPlayer, inScaleRate)
}

@_cdecl("_MusicPlayerGetPlayRateScalar")
public func mediaMusicPlayerGetPlayRateScalar(
    _ inPlayer: OpaquePointer?,
    _ outScaleRate: UnsafeMutablePointer<Double>?
) -> Int32 {
    guard let inPlayer, let outScaleRate else { return kAudio_ParamError }
    return AudioToolbox.MusicPlayerGetPlayRateScalar(inPlayer, outScaleRate)
}

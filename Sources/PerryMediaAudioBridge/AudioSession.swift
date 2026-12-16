import AudioToolbox

// Preserve Perry's earlier input-availability spelling alongside the SDK ID.
private func sessionProperty(_ id: UInt32) -> UInt32 {
    id == 0x6961_7661 ? UInt32(kAudioSessionProperty_AudioInputAvailable) : id
}

@_cdecl("_AudioSessionInitialize")
public func mediaSessionInitialize(_ loop: UnsafeRawPointer?, _ mode: UnsafeRawPointer?,
                                   _ interruption: UnsafeRawPointer?, _ user: UnsafeMutableRawPointer?) -> Int32 {
    // Guest run loops and blocks are not native Foundation objects.
    AudioToolbox.AudioSessionInitialize(nil, nil, nil, user)
}

@_cdecl("_AudioSessionSetActive")
public func mediaSessionActive(_ active: UInt8) -> Int32 {
    AudioToolbox.AudioSessionSetActive(active != 0)
}

@_cdecl("_AudioSessionSetActiveWithFlags")
public func mediaSessionActiveFlags(_ active: UInt8, _ flags: UInt32) -> Int32 {
    AudioToolbox.AudioSessionSetActiveWithFlags(active != 0, flags)
}

@_cdecl("_AudioSessionGetPropertySize")
public func mediaSessionSize(_ id: UInt32, _ size: UnsafeMutablePointer<UInt32>?) -> Int32 {
    guard let size else { return kAudio_ParamError }
    return AudioToolbox.AudioSessionGetPropertySize(sessionProperty(id), size)
}

@_cdecl("perry_media_session_get")
public func mediaSessionGet(_ id: UInt32, _ size: UnsafeMutablePointer<UInt32>?, _ value: UnsafeMutableRawPointer?) -> Int32 {
    guard let size, let value, id != kAudioSessionProperty_AudioRoute else { return kAudio_ParamError }
    return AudioToolbox.AudioSessionGetProperty(sessionProperty(id), size, value)
}

@_cdecl("_AudioSessionSetProperty")
public func mediaSessionSet(_ id: UInt32, _ size: UInt32, _ value: UnsafeRawPointer?) -> Int32 {
    guard let value else { return kAudio_ParamError }
    return AudioToolbox.AudioSessionSetProperty(sessionProperty(id), size, value)
}

@_cdecl("_AudioSessionAddPropertyListener")
public func mediaSessionAdd(_ id: UInt32, _ callback: AudioSessionPropertyListener?, _ user: UnsafeMutableRawPointer?) -> Int32 {
    guard let callback else { return kAudio_ParamError }
    return AudioToolbox.AudioSessionAddPropertyListener(sessionProperty(id), callback, user)
}

@_cdecl("_AudioSessionRemovePropertyListener")
public func mediaSessionRemove(_ id: UInt32) -> Int32 {
    AudioToolbox.AudioSessionRemovePropertyListener(sessionProperty(id))
}

@_cdecl("_AudioSessionRemovePropertyListenerWithUserData")
public func mediaSessionRemoveMatching(_ id: UInt32, _ callback: AudioSessionPropertyListener?, _ user: UnsafeMutableRawPointer?) -> Int32 {
    guard let callback else { return kAudio_ParamError }
    return AudioToolbox.AudioSessionRemovePropertyListenerWithUserData(sessionProperty(id), callback, user)
}

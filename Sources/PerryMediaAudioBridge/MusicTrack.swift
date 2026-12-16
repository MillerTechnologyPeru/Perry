import AudioToolbox

@_cdecl("_MusicTrackGetSequence")
public func mediaMusicTrackGetSequence(_ inTrack: OpaquePointer?, _ outSequence: UnsafeMutablePointer<OpaquePointer?>?) -> Int32 {
    guard let inTrack, let outSequence else { return kAudio_ParamError }
    return AudioToolbox.MusicTrackGetSequence(inTrack, outSequence)
}

@_cdecl("_MusicTrackSetDestNode")
public func mediaMusicTrackSetDestNode(_ inTrack: OpaquePointer?, _ inNode: Int32) -> Int32 {
    guard let inTrack else { return kAudio_ParamError }
    return AudioToolbox.MusicTrackSetDestNode(inTrack, inNode)
}

@_cdecl("_MusicTrackSetDestMIDIEndpoint")
public func mediaMusicTrackSetDestMIDIEndpoint(_ inTrack: OpaquePointer?, _ inEndpoint: UInt32) -> Int32 {
    guard let inTrack else { return kAudio_ParamError }
    return AudioToolbox.MusicTrackSetDestMIDIEndpoint(inTrack, inEndpoint)
}

@_cdecl("_MusicTrackGetDestNode")
public func mediaMusicTrackGetDestNode(_ inTrack: OpaquePointer?, _ outNode: UnsafeMutablePointer<Int32>?) -> Int32 {
    guard let inTrack, let outNode else { return kAudio_ParamError }
    return AudioToolbox.MusicTrackGetDestNode(inTrack, outNode)
}

@_cdecl("_MusicTrackGetDestMIDIEndpoint")
public func mediaMusicTrackGetDestMIDIEndpoint(_ inTrack: OpaquePointer?, _ outEndpoint: UnsafeMutablePointer<UInt32>?) -> Int32 {
    guard let inTrack, let outEndpoint else { return kAudio_ParamError }
    return AudioToolbox.MusicTrackGetDestMIDIEndpoint(inTrack, outEndpoint)
}

@_cdecl("_MusicTrackSetProperty")
public func mediaMusicTrackSetProperty(
    _ inTrack: OpaquePointer?,
    _ inPropertyID: UInt32,
    _ inData: UnsafeMutableRawPointer?,
    _ inLength: UInt32
) -> Int32 {
    guard let inTrack, let inData else { return kAudio_ParamError }
    return AudioToolbox.MusicTrackSetProperty(inTrack, inPropertyID, inData, inLength)
}

@_cdecl("_MusicTrackGetProperty")
public func mediaMusicTrackGetProperty(
    _ inTrack: OpaquePointer?,
    _ inPropertyID: UInt32,
    _ outData: UnsafeMutableRawPointer?,
    _ ioLength: UnsafeMutablePointer<UInt32>?
) -> Int32 {
    guard let inTrack, let outData, let ioLength else { return kAudio_ParamError }
    return AudioToolbox.MusicTrackGetProperty(inTrack, inPropertyID, outData, ioLength)
}

@_cdecl("perry_media_MusicTrackMoveEvents")
public func mediaMusicTrackMoveEvents(
    _ inTrack: OpaquePointer?,
    _ inStartTime: Double,
    _ inEndTime: Double,
    _ inMoveTime: Double
) -> Int32 {
    guard let inTrack else { return kAudio_ParamError }
    return AudioToolbox.MusicTrackMoveEvents(inTrack, inStartTime, inEndTime, inMoveTime)
}

@_cdecl("perry_media_MusicTrackClear")
public func mediaMusicTrackClear(_ inTrack: OpaquePointer?, _ inStartTime: Double, _ inEndTime: Double) -> Int32 {
    guard let inTrack else { return kAudio_ParamError }
    return AudioToolbox.MusicTrackClear(inTrack, inStartTime, inEndTime)
}

@_cdecl("perry_media_MusicTrackCut")
public func mediaMusicTrackCut(_ inTrack: OpaquePointer?, _ inStartTime: Double, _ inEndTime: Double) -> Int32 {
    guard let inTrack else { return kAudio_ParamError }
    return AudioToolbox.MusicTrackCut(inTrack, inStartTime, inEndTime)
}

@_cdecl("perry_media_MusicTrackCopyInsert")
public func mediaMusicTrackCopyInsert(
    _ inSourceTrack: OpaquePointer?,
    _ inSourceStartTime: Double,
    _ inSourceEndTime: Double,
    _ inDestTrack: OpaquePointer?,
    _ inDestInsertTime: Double
) -> Int32 {
    guard let inSourceTrack, let inDestTrack else { return kAudio_ParamError }
    return AudioToolbox.MusicTrackCopyInsert(inSourceTrack, inSourceStartTime, inSourceEndTime, inDestTrack, inDestInsertTime)
}

@_cdecl("perry_media_MusicTrackMerge")
public func mediaMusicTrackMerge(
    _ inSourceTrack: OpaquePointer?,
    _ inSourceStartTime: Double,
    _ inSourceEndTime: Double,
    _ inDestTrack: OpaquePointer?,
    _ inDestInsertTime: Double
) -> Int32 {
    guard let inSourceTrack, let inDestTrack else { return kAudio_ParamError }
    return AudioToolbox.MusicTrackMerge(inSourceTrack, inSourceStartTime, inSourceEndTime, inDestTrack, inDestInsertTime)
}

@_cdecl("perry_media_MusicTrackNewMIDINoteEvent")
public func mediaMusicTrackNewMIDINoteEvent(
    _ inTrack: OpaquePointer?,
    _ inTimeStamp: Double,
    _ inMessage: UnsafeRawPointer?
) -> Int32 {
    guard let inTrack, let inMessage else { return kAudio_ParamError }
    return AudioToolbox.MusicTrackNewMIDINoteEvent(inTrack, inTimeStamp, inMessage.assumingMemoryBound(to: MIDINoteMessage.self))
}

@_cdecl("perry_media_MusicTrackNewMIDIChannelEvent")
public func mediaMusicTrackNewMIDIChannelEvent(
    _ inTrack: OpaquePointer?,
    _ inTimeStamp: Double,
    _ inMessage: UnsafeRawPointer?
) -> Int32 {
    guard let inTrack, let inMessage else { return kAudio_ParamError }
    return AudioToolbox.MusicTrackNewMIDIChannelEvent(inTrack, inTimeStamp, inMessage.assumingMemoryBound(to: MIDIChannelMessage.self))
}

@_cdecl("perry_media_MusicTrackNewMIDIRawDataEvent")
public func mediaMusicTrackNewMIDIRawDataEvent(
    _ inTrack: OpaquePointer?,
    _ inTimeStamp: Double,
    _ inRawData: UnsafeRawPointer?
) -> Int32 {
    guard let inTrack, let inRawData else { return kAudio_ParamError }
    return AudioToolbox.MusicTrackNewMIDIRawDataEvent(inTrack, inTimeStamp, inRawData.assumingMemoryBound(to: MIDIRawData.self))
}

@_cdecl("perry_media_MusicTrackNewExtendedNoteEvent")
public func mediaMusicTrackNewExtendedNoteEvent(
    _ inTrack: OpaquePointer?,
    _ inTimeStamp: Double,
    _ inInfo: UnsafeRawPointer?
) -> Int32 {
    guard let inTrack, let inInfo else { return kAudio_ParamError }
    return AudioToolbox.MusicTrackNewExtendedNoteEvent(inTrack, inTimeStamp, inInfo.assumingMemoryBound(to: ExtendedNoteOnEvent.self))
}

@_cdecl("perry_media_MusicTrackNewParameterEvent")
public func mediaMusicTrackNewParameterEvent(
    _ inTrack: OpaquePointer?,
    _ inTimeStamp: Double,
    _ inInfo: UnsafeRawPointer?
) -> Int32 {
    guard let inTrack, let inInfo else { return kAudio_ParamError }
    return AudioToolbox.MusicTrackNewParameterEvent(inTrack, inTimeStamp, inInfo.assumingMemoryBound(to: ParameterEvent.self))
}

@_cdecl("perry_media_MusicTrackNewExtendedTempoEvent")
public func mediaMusicTrackNewExtendedTempoEvent(_ inTrack: OpaquePointer?, _ inTimeStamp: Double, _ inBPM: Double) -> Int32 {
    guard let inTrack else { return kAudio_ParamError }
    return AudioToolbox.MusicTrackNewExtendedTempoEvent(inTrack, inTimeStamp, inBPM)
}

@_cdecl("perry_media_MusicTrackNewMetaEvent")
public func mediaMusicTrackNewMetaEvent(
    _ inTrack: OpaquePointer?,
    _ inTimeStamp: Double,
    _ inMetaEvent: UnsafeRawPointer?
) -> Int32 {
    guard let inTrack, let inMetaEvent else { return kAudio_ParamError }
    return AudioToolbox.MusicTrackNewMetaEvent(inTrack, inTimeStamp, inMetaEvent.assumingMemoryBound(to: MIDIMetaEvent.self))
}

@_cdecl("perry_media_MusicTrackNewUserEvent")
public func mediaMusicTrackNewUserEvent(
    _ inTrack: OpaquePointer?,
    _ inTimeStamp: Double,
    _ inUserData: UnsafeRawPointer?
) -> Int32 {
    guard let inTrack, let inUserData else { return kAudio_ParamError }
    return AudioToolbox.MusicTrackNewUserEvent(inTrack, inTimeStamp, inUserData.assumingMemoryBound(to: MusicEventUserData.self))
}

@_cdecl("_NewMusicEventIterator")
public func mediaNewMusicEventIterator(_ inTrack: OpaquePointer?, _ outIterator: UnsafeMutablePointer<OpaquePointer?>?) -> Int32 {
    guard let inTrack, let outIterator else { return kAudio_ParamError }
    return AudioToolbox.NewMusicEventIterator(inTrack, outIterator)
}

@_cdecl("_DisposeMusicEventIterator")
public func mediaDisposeMusicEventIterator(_ inIterator: OpaquePointer?) -> Int32 {
    guard let inIterator else { return kAudio_ParamError }
    return AudioToolbox.DisposeMusicEventIterator(inIterator)
}

@_cdecl("perry_media_MusicEventIteratorSeek")
public func mediaMusicEventIteratorSeek(_ inIterator: OpaquePointer?, _ inTimeStamp: Double) -> Int32 {
    guard let inIterator else { return kAudio_ParamError }
    return AudioToolbox.MusicEventIteratorSeek(inIterator, inTimeStamp)
}

@_cdecl("_MusicEventIteratorNextEvent")
public func mediaMusicEventIteratorNextEvent(_ inIterator: OpaquePointer?) -> Int32 {
    guard let inIterator else { return kAudio_ParamError }
    return AudioToolbox.MusicEventIteratorNextEvent(inIterator)
}

@_cdecl("_MusicEventIteratorPreviousEvent")
public func mediaMusicEventIteratorPreviousEvent(_ inIterator: OpaquePointer?) -> Int32 {
    guard let inIterator else { return kAudio_ParamError }
    return AudioToolbox.MusicEventIteratorPreviousEvent(inIterator)
}

@_cdecl("_MusicEventIteratorGetEventInfo")
public func mediaMusicEventIteratorGetEventInfo(
    _ inIterator: OpaquePointer?,
    _ outTimeStamp: UnsafeMutablePointer<Double>?,
    _ outEventType: UnsafeMutablePointer<UInt32>?,
    _ outEventData: UnsafeMutablePointer<UnsafeRawPointer?>?,
    _ outEventDataSize: UnsafeMutablePointer<UInt32>?
) -> Int32 {
    guard let inIterator, let outTimeStamp, let outEventType, let outEventData, let outEventDataSize else { return kAudio_ParamError }
    return AudioToolbox.MusicEventIteratorGetEventInfo(inIterator, outTimeStamp, outEventType, outEventData, outEventDataSize)
}

@_cdecl("_MusicEventIteratorSetEventInfo")
public func mediaMusicEventIteratorSetEventInfo(
    _ inIterator: OpaquePointer?,
    _ inEventType: UInt32,
    _ inEventData: UnsafeRawPointer?
) -> Int32 {
    guard let inIterator, let inEventData else { return kAudio_ParamError }
    return AudioToolbox.MusicEventIteratorSetEventInfo(inIterator, inEventType, inEventData)
}

@_cdecl("perry_media_MusicEventIteratorSetEventTime")
public func mediaMusicEventIteratorSetEventTime(_ inIterator: OpaquePointer?, _ inTimeStamp: Double) -> Int32 {
    guard let inIterator else { return kAudio_ParamError }
    return AudioToolbox.MusicEventIteratorSetEventTime(inIterator, inTimeStamp)
}

@_cdecl("_MusicEventIteratorDeleteEvent")
public func mediaMusicEventIteratorDeleteEvent(_ inIterator: OpaquePointer?) -> Int32 {
    guard let inIterator else { return kAudio_ParamError }
    return AudioToolbox.MusicEventIteratorDeleteEvent(inIterator)
}

@_cdecl("_MusicEventIteratorHasPreviousEvent")
public func mediaMusicEventIteratorHasPreviousEvent(
    _ inIterator: OpaquePointer?,
    _ outHasPrevEvent: UnsafeMutableRawPointer?
) -> Int32 {
    guard let inIterator, let outHasPrevEvent else { return kAudio_ParamError }
    return AudioToolbox.MusicEventIteratorHasPreviousEvent(inIterator, outHasPrevEvent.assumingMemoryBound(to: DarwinBoolean.self))
}

@_cdecl("_MusicEventIteratorHasNextEvent")
public func mediaMusicEventIteratorHasNextEvent(
    _ inIterator: OpaquePointer?,
    _ outHasNextEvent: UnsafeMutableRawPointer?
) -> Int32 {
    guard let inIterator, let outHasNextEvent else { return kAudio_ParamError }
    return AudioToolbox.MusicEventIteratorHasNextEvent(inIterator, outHasNextEvent.assumingMemoryBound(to: DarwinBoolean.self))
}

@_cdecl("_MusicEventIteratorHasCurrentEvent")
public func mediaMusicEventIteratorHasCurrentEvent(
    _ inIterator: OpaquePointer?,
    _ outHasCurEvent: UnsafeMutableRawPointer?
) -> Int32 {
    guard let inIterator, let outHasCurEvent else { return kAudio_ParamError }
    return AudioToolbox.MusicEventIteratorHasCurrentEvent(inIterator, outHasCurEvent.assumingMemoryBound(to: DarwinBoolean.self))
}

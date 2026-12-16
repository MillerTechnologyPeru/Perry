// Darwin components use Perry handles. Only Media owns the native instance.
// Float arguments also need the Darwin calling convention on armv7.
#include "PerryAudioToolbox.h"

#if defined(PERRY_MEDIA_AUDIO_TOOLBOX)
extern void *perry_unit_native(void *handle);

extern int32_t perry_media_MusicPlayerSetTime(void *inPlayer, double inTime);
DARWIN_FLOAT_ABI int32_t darwin_MusicPlayerSetTime(void *inPlayer, double inTime) DARWIN_SYMBOL(MusicPlayerSetTime);
DARWIN_FLOAT_ABI int32_t darwin_MusicPlayerSetTime(void *inPlayer, double inTime) {
    return perry_media_MusicPlayerSetTime(inPlayer, inTime);
}

extern int32_t perry_media_MusicPlayerGetHostTimeForBeats(void *inPlayer, double inBeats, void *outHostTime);
DARWIN_FLOAT_ABI int32_t darwin_MusicPlayerGetHostTimeForBeats(void *inPlayer, double inBeats, void *outHostTime) DARWIN_SYMBOL(MusicPlayerGetHostTimeForBeats);
DARWIN_FLOAT_ABI int32_t darwin_MusicPlayerGetHostTimeForBeats(void *inPlayer, double inBeats, void *outHostTime) {
    return perry_media_MusicPlayerGetHostTimeForBeats(inPlayer, inBeats, outHostTime);
}

extern int32_t perry_media_MusicPlayerSetPlayRateScalar(void *inPlayer, double inScaleRate);
DARWIN_FLOAT_ABI int32_t darwin_MusicPlayerSetPlayRateScalar(void *inPlayer, double inScaleRate) DARWIN_SYMBOL(MusicPlayerSetPlayRateScalar);
DARWIN_FLOAT_ABI int32_t darwin_MusicPlayerSetPlayRateScalar(void *inPlayer, double inScaleRate) {
    return perry_media_MusicPlayerSetPlayRateScalar(inPlayer, inScaleRate);
}

extern int32_t perry_media_MusicSequenceGetSecondsForBeats(void *inSequence, double inBeats, void *outSeconds);
DARWIN_FLOAT_ABI int32_t darwin_MusicSequenceGetSecondsForBeats(void *inSequence, double inBeats, void *outSeconds) DARWIN_SYMBOL(MusicSequenceGetSecondsForBeats);
DARWIN_FLOAT_ABI int32_t darwin_MusicSequenceGetSecondsForBeats(void *inSequence, double inBeats, void *outSeconds) {
    return perry_media_MusicSequenceGetSecondsForBeats(inSequence, inBeats, outSeconds);
}

extern int32_t perry_media_MusicSequenceGetBeatsForSeconds(void *inSequence, double inSeconds, void *outBeats);
DARWIN_FLOAT_ABI int32_t darwin_MusicSequenceGetBeatsForSeconds(void *inSequence, double inSeconds, void *outBeats) DARWIN_SYMBOL(MusicSequenceGetBeatsForSeconds);
DARWIN_FLOAT_ABI int32_t darwin_MusicSequenceGetBeatsForSeconds(void *inSequence, double inSeconds, void *outBeats) {
    return perry_media_MusicSequenceGetBeatsForSeconds(inSequence, inSeconds, outBeats);
}

extern int32_t perry_media_MusicSequenceBeatsToBarBeatTime(void *inSequence, double inBeats, uint32_t inSubbeatDivisor, void *outBarBeatTime);
DARWIN_FLOAT_ABI int32_t darwin_MusicSequenceBeatsToBarBeatTime(void *inSequence, double inBeats, uint32_t inSubbeatDivisor, void *outBarBeatTime) DARWIN_SYMBOL(MusicSequenceBeatsToBarBeatTime);
DARWIN_FLOAT_ABI int32_t darwin_MusicSequenceBeatsToBarBeatTime(void *inSequence, double inBeats, uint32_t inSubbeatDivisor, void *outBarBeatTime) {
    return perry_media_MusicSequenceBeatsToBarBeatTime(inSequence, inBeats, inSubbeatDivisor, outBarBeatTime);
}

extern int32_t perry_media_MusicTrackMoveEvents(void *inTrack, double inStartTime, double inEndTime, double inMoveTime);
DARWIN_FLOAT_ABI int32_t darwin_MusicTrackMoveEvents(void *inTrack, double inStartTime, double inEndTime, double inMoveTime) DARWIN_SYMBOL(MusicTrackMoveEvents);
DARWIN_FLOAT_ABI int32_t darwin_MusicTrackMoveEvents(void *inTrack, double inStartTime, double inEndTime, double inMoveTime) {
    return perry_media_MusicTrackMoveEvents(inTrack, inStartTime, inEndTime, inMoveTime);
}

extern int32_t perry_media_MusicTrackClear(void *inTrack, double inStartTime, double inEndTime);
DARWIN_FLOAT_ABI int32_t darwin_MusicTrackClear(void *inTrack, double inStartTime, double inEndTime) DARWIN_SYMBOL(MusicTrackClear);
DARWIN_FLOAT_ABI int32_t darwin_MusicTrackClear(void *inTrack, double inStartTime, double inEndTime) {
    return perry_media_MusicTrackClear(inTrack, inStartTime, inEndTime);
}

extern int32_t perry_media_MusicTrackCut(void *inTrack, double inStartTime, double inEndTime);
DARWIN_FLOAT_ABI int32_t darwin_MusicTrackCut(void *inTrack, double inStartTime, double inEndTime) DARWIN_SYMBOL(MusicTrackCut);
DARWIN_FLOAT_ABI int32_t darwin_MusicTrackCut(void *inTrack, double inStartTime, double inEndTime) {
    return perry_media_MusicTrackCut(inTrack, inStartTime, inEndTime);
}

extern int32_t perry_media_MusicTrackCopyInsert(void *inSourceTrack, double inSourceStartTime, double inSourceEndTime, void *inDestTrack, double inDestInsertTime);
DARWIN_FLOAT_ABI int32_t darwin_MusicTrackCopyInsert(void *inSourceTrack, double inSourceStartTime, double inSourceEndTime, void *inDestTrack, double inDestInsertTime) DARWIN_SYMBOL(MusicTrackCopyInsert);
DARWIN_FLOAT_ABI int32_t darwin_MusicTrackCopyInsert(void *inSourceTrack, double inSourceStartTime, double inSourceEndTime, void *inDestTrack, double inDestInsertTime) {
    return perry_media_MusicTrackCopyInsert(inSourceTrack, inSourceStartTime, inSourceEndTime, inDestTrack, inDestInsertTime);
}

extern int32_t perry_media_MusicTrackMerge(void *inSourceTrack, double inSourceStartTime, double inSourceEndTime, void *inDestTrack, double inDestInsertTime);
DARWIN_FLOAT_ABI int32_t darwin_MusicTrackMerge(void *inSourceTrack, double inSourceStartTime, double inSourceEndTime, void *inDestTrack, double inDestInsertTime) DARWIN_SYMBOL(MusicTrackMerge);
DARWIN_FLOAT_ABI int32_t darwin_MusicTrackMerge(void *inSourceTrack, double inSourceStartTime, double inSourceEndTime, void *inDestTrack, double inDestInsertTime) {
    return perry_media_MusicTrackMerge(inSourceTrack, inSourceStartTime, inSourceEndTime, inDestTrack, inDestInsertTime);
}

extern int32_t perry_media_MusicTrackNewMIDINoteEvent(void *inTrack, double inTimeStamp, void *inMessage);
DARWIN_FLOAT_ABI int32_t darwin_MusicTrackNewMIDINoteEvent(void *inTrack, double inTimeStamp, void *inMessage) DARWIN_SYMBOL(MusicTrackNewMIDINoteEvent);
DARWIN_FLOAT_ABI int32_t darwin_MusicTrackNewMIDINoteEvent(void *inTrack, double inTimeStamp, void *inMessage) {
    return perry_media_MusicTrackNewMIDINoteEvent(inTrack, inTimeStamp, inMessage);
}

extern int32_t perry_media_MusicTrackNewMIDIChannelEvent(void *inTrack, double inTimeStamp, void *inMessage);
DARWIN_FLOAT_ABI int32_t darwin_MusicTrackNewMIDIChannelEvent(void *inTrack, double inTimeStamp, void *inMessage) DARWIN_SYMBOL(MusicTrackNewMIDIChannelEvent);
DARWIN_FLOAT_ABI int32_t darwin_MusicTrackNewMIDIChannelEvent(void *inTrack, double inTimeStamp, void *inMessage) {
    return perry_media_MusicTrackNewMIDIChannelEvent(inTrack, inTimeStamp, inMessage);
}

extern int32_t perry_media_MusicTrackNewMIDIRawDataEvent(void *inTrack, double inTimeStamp, void *inRawData);
DARWIN_FLOAT_ABI int32_t darwin_MusicTrackNewMIDIRawDataEvent(void *inTrack, double inTimeStamp, void *inRawData) DARWIN_SYMBOL(MusicTrackNewMIDIRawDataEvent);
DARWIN_FLOAT_ABI int32_t darwin_MusicTrackNewMIDIRawDataEvent(void *inTrack, double inTimeStamp, void *inRawData) {
    return perry_media_MusicTrackNewMIDIRawDataEvent(inTrack, inTimeStamp, inRawData);
}

extern int32_t perry_media_MusicTrackNewExtendedNoteEvent(void *inTrack, double inTimeStamp, void *inInfo);
DARWIN_FLOAT_ABI int32_t darwin_MusicTrackNewExtendedNoteEvent(void *inTrack, double inTimeStamp, void *inInfo) DARWIN_SYMBOL(MusicTrackNewExtendedNoteEvent);
DARWIN_FLOAT_ABI int32_t darwin_MusicTrackNewExtendedNoteEvent(void *inTrack, double inTimeStamp, void *inInfo) {
    return perry_media_MusicTrackNewExtendedNoteEvent(inTrack, inTimeStamp, inInfo);
}

extern int32_t perry_media_MusicTrackNewParameterEvent(void *inTrack, double inTimeStamp, void *inInfo);
DARWIN_FLOAT_ABI int32_t darwin_MusicTrackNewParameterEvent(void *inTrack, double inTimeStamp, void *inInfo) DARWIN_SYMBOL(MusicTrackNewParameterEvent);
DARWIN_FLOAT_ABI int32_t darwin_MusicTrackNewParameterEvent(void *inTrack, double inTimeStamp, void *inInfo) {
    return perry_media_MusicTrackNewParameterEvent(inTrack, inTimeStamp, inInfo);
}

extern int32_t perry_media_MusicTrackNewExtendedTempoEvent(void *inTrack, double inTimeStamp, double inBPM);
DARWIN_FLOAT_ABI int32_t darwin_MusicTrackNewExtendedTempoEvent(void *inTrack, double inTimeStamp, double inBPM) DARWIN_SYMBOL(MusicTrackNewExtendedTempoEvent);
DARWIN_FLOAT_ABI int32_t darwin_MusicTrackNewExtendedTempoEvent(void *inTrack, double inTimeStamp, double inBPM) {
    return perry_media_MusicTrackNewExtendedTempoEvent(inTrack, inTimeStamp, inBPM);
}

extern int32_t perry_media_MusicTrackNewMetaEvent(void *inTrack, double inTimeStamp, void *inMetaEvent);
DARWIN_FLOAT_ABI int32_t darwin_MusicTrackNewMetaEvent(void *inTrack, double inTimeStamp, void *inMetaEvent) DARWIN_SYMBOL(MusicTrackNewMetaEvent);
DARWIN_FLOAT_ABI int32_t darwin_MusicTrackNewMetaEvent(void *inTrack, double inTimeStamp, void *inMetaEvent) {
    return perry_media_MusicTrackNewMetaEvent(inTrack, inTimeStamp, inMetaEvent);
}

extern int32_t perry_media_MusicTrackNewUserEvent(void *inTrack, double inTimeStamp, void *inUserData);
DARWIN_FLOAT_ABI int32_t darwin_MusicTrackNewUserEvent(void *inTrack, double inTimeStamp, void *inUserData) DARWIN_SYMBOL(MusicTrackNewUserEvent);
DARWIN_FLOAT_ABI int32_t darwin_MusicTrackNewUserEvent(void *inTrack, double inTimeStamp, void *inUserData) {
    return perry_media_MusicTrackNewUserEvent(inTrack, inTimeStamp, inUserData);
}

extern int32_t perry_media_MusicEventIteratorSeek(void *inIterator, double inTimeStamp);
DARWIN_FLOAT_ABI int32_t darwin_MusicEventIteratorSeek(void *inIterator, double inTimeStamp) DARWIN_SYMBOL(MusicEventIteratorSeek);
DARWIN_FLOAT_ABI int32_t darwin_MusicEventIteratorSeek(void *inIterator, double inTimeStamp) {
    return perry_media_MusicEventIteratorSeek(inIterator, inTimeStamp);
}

extern int32_t perry_media_MusicEventIteratorSetEventTime(void *inIterator, double inTimeStamp);
DARWIN_FLOAT_ABI int32_t darwin_MusicEventIteratorSetEventTime(void *inIterator, double inTimeStamp) DARWIN_SYMBOL(MusicEventIteratorSetEventTime);
DARWIN_FLOAT_ABI int32_t darwin_MusicEventIteratorSetEventTime(void *inIterator, double inTimeStamp) {
    return perry_media_MusicEventIteratorSetEventTime(inIterator, inTimeStamp);
}

extern int32_t perry_media_AudioCodecAppendInputBufferList(void *inCodec, void *inBufferList, void *ioNumberPackets, void *inPacketDescription, void *outBytesConsumed);
int32_t darwin_AudioCodecAppendInputBufferList(void *inCodec, void *inBufferList, void *ioNumberPackets, void *inPacketDescription, void *outBytesConsumed) DARWIN_SYMBOL(AudioCodecAppendInputBufferList);
int32_t darwin_AudioCodecAppendInputBufferList(void *inCodec, void *inBufferList, void *ioNumberPackets, void *inPacketDescription, void *outBytesConsumed) {
    void *native = perry_unit_native(inCodec);
    if (!native) return inCodec ? -4 : kAudio_ParamError;
    return perry_media_AudioCodecAppendInputBufferList(native, inBufferList, ioNumberPackets, inPacketDescription, outBytesConsumed);
}

extern int32_t perry_media_AudioCodecAppendInputData(void *inCodec, void *inInputData, void *ioInputDataByteSize, void *ioNumberPackets, void *inPacketDescription);
int32_t darwin_AudioCodecAppendInputData(void *inCodec, void *inInputData, void *ioInputDataByteSize, void *ioNumberPackets, void *inPacketDescription) DARWIN_SYMBOL(AudioCodecAppendInputData);
int32_t darwin_AudioCodecAppendInputData(void *inCodec, void *inInputData, void *ioInputDataByteSize, void *ioNumberPackets, void *inPacketDescription) {
    void *native = perry_unit_native(inCodec);
    if (!native) return inCodec ? -4 : kAudio_ParamError;
    return perry_media_AudioCodecAppendInputData(native, inInputData, ioInputDataByteSize, ioNumberPackets, inPacketDescription);
}

extern int32_t perry_media_AudioCodecGetProperty(void *inCodec, uint32_t inPropertyID, void *ioPropertyDataSize, void *outPropertyData);
int32_t darwin_AudioCodecGetProperty(void *inCodec, uint32_t inPropertyID, void *ioPropertyDataSize, void *outPropertyData) DARWIN_SYMBOL(AudioCodecGetProperty);
int32_t darwin_AudioCodecGetProperty(void *inCodec, uint32_t inPropertyID, void *ioPropertyDataSize, void *outPropertyData) {
    void *native = perry_unit_native(inCodec);
    if (!native) return inCodec ? -4 : kAudio_ParamError;
    return perry_media_AudioCodecGetProperty(native, inPropertyID, ioPropertyDataSize, outPropertyData);
}

extern int32_t perry_media_AudioCodecGetPropertyInfo(void *inCodec, uint32_t inPropertyID, void *outSize, void *outWritable);
int32_t darwin_AudioCodecGetPropertyInfo(void *inCodec, uint32_t inPropertyID, void *outSize, void *outWritable) DARWIN_SYMBOL(AudioCodecGetPropertyInfo);
int32_t darwin_AudioCodecGetPropertyInfo(void *inCodec, uint32_t inPropertyID, void *outSize, void *outWritable) {
    void *native = perry_unit_native(inCodec);
    if (!native) return inCodec ? -4 : kAudio_ParamError;
    return perry_media_AudioCodecGetPropertyInfo(native, inPropertyID, outSize, outWritable);
}

extern int32_t perry_media_AudioCodecInitialize(void *inCodec, void *inInputFormat, void *inOutputFormat, void *inMagicCookie, uint32_t inMagicCookieByteSize);
int32_t darwin_AudioCodecInitialize(void *inCodec, void *inInputFormat, void *inOutputFormat, void *inMagicCookie, uint32_t inMagicCookieByteSize) DARWIN_SYMBOL(AudioCodecInitialize);
int32_t darwin_AudioCodecInitialize(void *inCodec, void *inInputFormat, void *inOutputFormat, void *inMagicCookie, uint32_t inMagicCookieByteSize) {
    void *native = perry_unit_native(inCodec);
    if (!native) return inCodec ? -4 : kAudio_ParamError;
    return perry_media_AudioCodecInitialize(native, inInputFormat, inOutputFormat, inMagicCookie, inMagicCookieByteSize);
}

extern int32_t perry_media_AudioCodecProduceOutputBufferList(void *inCodec, void *ioBufferList, void *ioNumberPackets, void *outPacketDescription, void *outStatus);
int32_t darwin_AudioCodecProduceOutputBufferList(void *inCodec, void *ioBufferList, void *ioNumberPackets, void *outPacketDescription, void *outStatus) DARWIN_SYMBOL(AudioCodecProduceOutputBufferList);
int32_t darwin_AudioCodecProduceOutputBufferList(void *inCodec, void *ioBufferList, void *ioNumberPackets, void *outPacketDescription, void *outStatus) {
    void *native = perry_unit_native(inCodec);
    if (!native) return inCodec ? -4 : kAudio_ParamError;
    return perry_media_AudioCodecProduceOutputBufferList(native, ioBufferList, ioNumberPackets, outPacketDescription, outStatus);
}

extern int32_t perry_media_AudioCodecProduceOutputPackets(void *inCodec, void *outOutputData, void *ioOutputDataByteSize, void *ioNumberPackets, void *outPacketDescription, void *outStatus);
int32_t darwin_AudioCodecProduceOutputPackets(void *inCodec, void *outOutputData, void *ioOutputDataByteSize, void *ioNumberPackets, void *outPacketDescription, void *outStatus) DARWIN_SYMBOL(AudioCodecProduceOutputPackets);
int32_t darwin_AudioCodecProduceOutputPackets(void *inCodec, void *outOutputData, void *ioOutputDataByteSize, void *ioNumberPackets, void *outPacketDescription, void *outStatus) {
    void *native = perry_unit_native(inCodec);
    if (!native) return inCodec ? -4 : kAudio_ParamError;
    return perry_media_AudioCodecProduceOutputPackets(native, outOutputData, ioOutputDataByteSize, ioNumberPackets, outPacketDescription, outStatus);
}

extern int32_t perry_media_AudioCodecReset(void *inCodec);
int32_t darwin_AudioCodecReset(void *inCodec) DARWIN_SYMBOL(AudioCodecReset);
int32_t darwin_AudioCodecReset(void *inCodec) {
    void *native = perry_unit_native(inCodec);
    if (!native) return inCodec ? -4 : kAudio_ParamError;
    return perry_media_AudioCodecReset(native);
}

extern int32_t perry_media_AudioCodecSetProperty(void *inCodec, uint32_t inPropertyID, uint32_t inPropertyDataSize, void *inPropertyData);
int32_t darwin_AudioCodecSetProperty(void *inCodec, uint32_t inPropertyID, uint32_t inPropertyDataSize, void *inPropertyData) DARWIN_SYMBOL(AudioCodecSetProperty);
int32_t darwin_AudioCodecSetProperty(void *inCodec, uint32_t inPropertyID, uint32_t inPropertyDataSize, void *inPropertyData) {
    void *native = perry_unit_native(inCodec);
    if (!native) return inCodec ? -4 : kAudio_ParamError;
    return perry_media_AudioCodecSetProperty(native, inPropertyID, inPropertyDataSize, inPropertyData);
}

extern int32_t perry_media_AudioCodecUninitialize(void *inCodec);
int32_t darwin_AudioCodecUninitialize(void *inCodec) DARWIN_SYMBOL(AudioCodecUninitialize);
int32_t darwin_AudioCodecUninitialize(void *inCodec) {
    void *native = perry_unit_native(inCodec);
    if (!native) return inCodec ? -4 : kAudio_ParamError;
    return perry_media_AudioCodecUninitialize(native);
}

extern int32_t perry_media_MusicDeviceMIDIEvent(void *inUnit, uint32_t inStatus, uint32_t inData1, uint32_t inData2, uint32_t inOffsetSampleFrame);
int32_t darwin_MusicDeviceMIDIEvent(void *inUnit, uint32_t inStatus, uint32_t inData1, uint32_t inData2, uint32_t inOffsetSampleFrame) DARWIN_SYMBOL(MusicDeviceMIDIEvent);
int32_t darwin_MusicDeviceMIDIEvent(void *inUnit, uint32_t inStatus, uint32_t inData1, uint32_t inData2, uint32_t inOffsetSampleFrame) {
    void *native = perry_unit_native(inUnit);
    if (!native) return inUnit ? -4 : kAudio_ParamError;
    return perry_media_MusicDeviceMIDIEvent(native, inStatus, inData1, inData2, inOffsetSampleFrame);
}

extern int32_t perry_media_MusicDeviceMIDIEventList(void *inUnit, uint32_t inOffsetSampleFrame, void *evtList);
int32_t darwin_MusicDeviceMIDIEventList(void *inUnit, uint32_t inOffsetSampleFrame, void *evtList) DARWIN_SYMBOL(MusicDeviceMIDIEventList);
int32_t darwin_MusicDeviceMIDIEventList(void *inUnit, uint32_t inOffsetSampleFrame, void *evtList) {
    void *native = perry_unit_native(inUnit);
    if (!native) return inUnit ? -4 : kAudio_ParamError;
    return perry_media_MusicDeviceMIDIEventList(native, inOffsetSampleFrame, evtList);
}

extern int32_t perry_media_MusicDeviceSysEx(void *inUnit, void *inData, uint32_t inLength);
int32_t darwin_MusicDeviceSysEx(void *inUnit, void *inData, uint32_t inLength) DARWIN_SYMBOL(MusicDeviceSysEx);
int32_t darwin_MusicDeviceSysEx(void *inUnit, void *inData, uint32_t inLength) {
    void *native = perry_unit_native(inUnit);
    if (!native) return inUnit ? -4 : kAudio_ParamError;
    return perry_media_MusicDeviceSysEx(native, inData, inLength);
}

extern int32_t perry_media_MusicDeviceStartNote(void *inUnit, uint32_t inInstrument, uint32_t inGroupID, void *outNoteInstanceID, uint32_t inOffsetSampleFrame, void *inParams);
int32_t darwin_MusicDeviceStartNote(void *inUnit, uint32_t inInstrument, uint32_t inGroupID, void *outNoteInstanceID, uint32_t inOffsetSampleFrame, void *inParams) DARWIN_SYMBOL(MusicDeviceStartNote);
int32_t darwin_MusicDeviceStartNote(void *inUnit, uint32_t inInstrument, uint32_t inGroupID, void *outNoteInstanceID, uint32_t inOffsetSampleFrame, void *inParams) {
    void *native = perry_unit_native(inUnit);
    if (!native) return inUnit ? -4 : kAudio_ParamError;
    return perry_media_MusicDeviceStartNote(native, inInstrument, inGroupID, outNoteInstanceID, inOffsetSampleFrame, inParams);
}

extern int32_t perry_media_MusicDeviceStopNote(void *inUnit, uint32_t inGroupID, uint32_t inNoteInstanceID, uint32_t inOffsetSampleFrame);
int32_t darwin_MusicDeviceStopNote(void *inUnit, uint32_t inGroupID, uint32_t inNoteInstanceID, uint32_t inOffsetSampleFrame) DARWIN_SYMBOL(MusicDeviceStopNote);
int32_t darwin_MusicDeviceStopNote(void *inUnit, uint32_t inGroupID, uint32_t inNoteInstanceID, uint32_t inOffsetSampleFrame) {
    void *native = perry_unit_native(inUnit);
    if (!native) return inUnit ? -4 : kAudio_ParamError;
    return perry_media_MusicDeviceStopNote(native, inGroupID, inNoteInstanceID, inOffsetSampleFrame);
}

extern OSStatus perry_sequence_file(void *, const char *, uint32_t, uint32_t, int16_t, uint8_t);
extern OSStatus perry_sequence_load_data(void *, const void *, intptr_t, uint32_t, uint32_t);
typedef void *(*data_create)(const void *, const void *, intptr_t);
extern OSStatus perry_sequence_create_data(void *, uint32_t, uint32_t, int16_t, data_create, void **);
static const char *foundation = "/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation";

OSStatus darwin_MusicSequenceFileLoad(void *, const void *, uint32_t, uint32_t) DARWIN_SYMBOL(MusicSequenceFileLoad);
OSStatus darwin_MusicSequenceFileLoad(void *sequence, const void *url, uint32_t type, uint32_t flags) {
    char path[4096];
    if (!perry_audio_url_path(url, path, sizeof path)) return kAudio_ParamError;
    return perry_sequence_file(sequence, path, type, flags, 0, 0);
}

OSStatus darwin_MusicSequenceFileCreate(void *, const void *, uint32_t, uint32_t, int16_t) DARWIN_SYMBOL(MusicSequenceFileCreate);
OSStatus darwin_MusicSequenceFileCreate(void *sequence, const void *url, uint32_t type, uint32_t flags, int16_t resolution) {
    char path[4096];
    if (!perry_audio_url_path(url, path, sizeof path)) return kAudio_ParamError;
    return perry_sequence_file(sequence, path, type, flags, resolution, 1);
}

OSStatus darwin_MusicSequenceFileLoadData(void *, const void *, uint32_t, uint32_t) DARWIN_SYMBOL(MusicSequenceFileLoadData);
OSStatus darwin_MusicSequenceFileLoadData(void *sequence, const void *data, uint32_t type, uint32_t flags) {
    const void *(*bytes)(const void *) = perry_audio_lookup(foundation, "_CFDataGetBytePtr");
    intptr_t (*length)(const void *) = perry_audio_lookup(foundation, "_CFDataGetLength");
    if (!data || !bytes || !length) return kAudio_ParamError;
    return perry_sequence_load_data(sequence, bytes(data), length(data), type, flags);
}

OSStatus darwin_MusicSequenceFileCreateData(void *, uint32_t, uint32_t, int16_t, void **) DARWIN_SYMBOL(MusicSequenceFileCreateData);
OSStatus darwin_MusicSequenceFileCreateData(void *sequence, uint32_t type, uint32_t flags, int16_t resolution, void **out) {
    data_create create = perry_audio_lookup(foundation, "_CFDataCreate");
    if (!out || !create) return kAudio_ParamError;
    *out = NULL;
    return perry_sequence_create_data(sequence, type, flags, resolution, create, out);
}
#endif

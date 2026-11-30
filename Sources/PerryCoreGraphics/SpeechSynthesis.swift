// Mac apps' alone: armv7 runs only iOS apps, so it has none of this.
#if !arch(arm)
// The Speech Synthesis Manager, which ApplicationServices re-exports. There
// is no synthesizer here: a channel can't be opened (noSynthFound), so the
// channels a program has are none, and nothing is ever being spoken.

private let paramErr: Int16 = -50
private let noSynthFound: Int16 = -240

/// OSErr NewSpeechChannel(VoiceSpec *, SpeechChannel *).
@c(_NewSpeechChannel)
public func NewSpeechChannel(_ voice: UnsafeRawPointer?, _ channel: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int16 {
    guard let channel else { return paramErr }
    channel.pointee = nil
    return noSynthFound
}

/// OSErr DisposeSpeechChannel(SpeechChannel): no channel is one.
@c(_DisposeSpeechChannel)
public func DisposeSpeechChannel(_ channel: UnsafeMutableRawPointer?) -> Int16 { paramErr }

/// OSErr SpeakCFString(SpeechChannel, CFStringRef, CFDictionaryRef).
@c(_SpeakCFString)
public func SpeakCFString(_ channel: UnsafeMutableRawPointer?, _ text: UnsafeMutableRawPointer?, _ options: UnsafeMutableRawPointer?) -> Int32 {
    Int32(paramErr)
}

/// OSErr StopSpeechAt(SpeechChannel, long).
@c(_StopSpeechAt)
public func StopSpeechAt(_ channel: UnsafeMutableRawPointer?, _ whereToStop: Int) -> Int16 { paramErr }

/// SInt16 SpeechBusy(void): how many channels are speaking.
@c(_SpeechBusy)
public func SpeechBusy() -> Int16 { 0 }
#endif

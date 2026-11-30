import PerryObjCInterop

/// NSSpeechSynthesizer: text to speech, with no speech engine here. There
/// are no voices (none is the default), nothing is spoken and starting to
/// speak fails, so callers (Chromium's text-to-speech) report that speech
/// is unavailable; the rate, volume and voice a synthesizer is given are
/// kept for its getters and properties.
@ObjCClass("NSSpeechSynthesizer")
open class NSSpeechSynthesizer: NSObject {
    var voice: String?
    var rate: Float = 175
    var volume: Float = 1
    var delegate: NSObject?

    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCMethod("initWithVoice:")
    public required init(voice: String?) {
        self.voice = voice
        super.init()
    }

    @ObjCClassMethod("availableVoices") static func availableVoices() -> NSObject { NSMutableArray.empty() }
    @ObjCClassMethod("defaultVoice") static func defaultVoice() -> String? { nil }
    @ObjCClassMethod("attributesForVoice:") static func attributes(forVoice voice: String?) -> NSObject { NSMutableDictionary.empty() }
    @ObjCClassMethod("isAnyApplicationSpeaking") static func isAnyApplicationSpeaking() -> Bool { false }

    @ObjCMethod("startSpeakingString:") func startSpeaking(_ text: String?) -> Bool { false }
    @ObjCMethod("startSpeakingString:toURL:") func startSpeaking(_ text: String?, to url: NSObject?) -> Bool { false }
    @ObjCMethod("isSpeaking") func isSpeaking() -> Bool { false }
    @ObjCMethod("stopSpeaking") func stopSpeaking() {}
    @ObjCMethod("stopSpeakingAtBoundary:") func stopSpeaking(at boundary: UInt) {}
    @ObjCMethod("pauseSpeakingAtBoundary:") func pauseSpeaking(at boundary: UInt) {}
    @ObjCMethod("continueSpeaking") func continueSpeaking() {}

    @ObjCMethod("voice") func synthesizerVoice() -> String? { voice }
    /// A voice is taken only if there is one; without voices, only none is.
    @ObjCMethod("setVoice:") func setVoice(_ voice: String?) -> Bool { voice == nil }
    @ObjCMethod("rate") func synthesizerRate() -> Float { rate }
    @ObjCMethod("setRate:") func setRate(_ rate: Float) { self.rate = rate }
    @ObjCMethod("volume") func synthesizerVolume() -> Float { volume }
    @ObjCMethod("setVolume:") func setVolume(_ volume: Float) { self.volume = volume }
    @ObjCMethod("delegate") func synthesizerDelegate() -> NSObject? { delegate }
    @ObjCMethod("setDelegate:") func setDelegate(_ delegate: NSObject?) { self.delegate = delegate }
    @ObjCMethod("usesFeedbackWindow") func usesFeedbackWindow() -> Bool { false }
    @ObjCMethod("setUsesFeedbackWindow:") func setUsesFeedbackWindow(_ value: Bool) {}

    /// The rate ("rate") and volume ("volm") as numbers; other properties
    /// belong to a speech channel, which there isn't.
    @ObjCMethod("objectForProperty:error:")
    func object(forProperty property: String?, error: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> NSObject? {
        switch property {
        case "rate": return NSNumber.make(double: Double(rate))
        case "volm": return NSNumber.make(double: Double(volume))
        default: return nil
        }
    }

    @ObjCMethod("setObject:forProperty:error:")
    func setObject(_ object: NSObject?, forProperty property: String?, error: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Bool {
        guard let value = object?.as(NSNumber.self)?.doubleValue() else { return false }
        switch property {
        case "rate": rate = Float(value)
        case "volm": volume = Float(value)
        default: return false
        }
        return true
    }
}

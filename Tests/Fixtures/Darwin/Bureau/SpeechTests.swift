import AppKit
import Foundation

// Speech synthesis and recognition. The values were read back from the
// system's own AppKit on macOS 27.0.1 with the same calls; speech is made
// at no volume.

private final class SpeechListener: NSObject, NSSpeechSynthesizerDelegate {
    var finishes: [Bool] = []
    func speechSynthesizer(_ sender: NSSpeechSynthesizer, didFinishSpeaking finishedSpeaking: Bool) { finishes.append(finishedSpeaking) }
}

func runSpeechTests() {
    let voices = NSSpeechSynthesizer.availableVoices
    check(!voices.isEmpty && voices.contains(NSSpeechSynthesizer.defaultVoice), "the default voice is one of the voices")
    let attributes = NSSpeechSynthesizer.attributes(forVoice: NSSpeechSynthesizer.defaultVoice)
    check(attributes[NSSpeechSynthesizer.VoiceAttributeKey(rawValue: "VoiceIdentifier")] as? String == NSSpeechSynthesizer.defaultVoice.rawValue,
          "a voice's attributes name it")
    check(attributes[NSSpeechSynthesizer.VoiceAttributeKey(rawValue: "VoiceLanguage")] != nil, "a voice has a language")

    guard let synthesizer = NSSpeechSynthesizer(voice: nil) else { return check(false, "a synthesizer is made") }
    check(synthesizer.voice() == NSSpeechSynthesizer.defaultVoice && synthesizer.rate == 175 && synthesizer.volume == 1, "a synthesizer's defaults")
    check(!synthesizer.usesFeedbackWindow && !synthesizer.isSpeaking, "more defaults")
    check(NSSpeechSynthesizer(voice: NSSpeechSynthesizer.VoiceName(rawValue: "bogus")) != nil, "an unknown voice is accepted")
    check(synthesizer.setVoice(NSSpeechSynthesizer.VoiceName(rawValue: "bogus")) && synthesizer.voice()?.rawValue == "bogus", "an unknown voice is kept")
    check(synthesizer.setVoice(nil) && synthesizer.voice() == NSSpeechSynthesizer.defaultVoice, "nil goes back to the default voice")
    check((try? synthesizer.object(forProperty: NSSpeechSynthesizer.SpeechPropertyKey(rawValue: "rate")) as? NSNumber)?.floatValue == 175, "the rate property")
    check((try? synthesizer.object(forProperty: NSSpeechSynthesizer.SpeechPropertyKey(rawValue: "pbas")) as? NSNumber)?.floatValue == 44, "the pitch base")
    check((try? synthesizer.object(forProperty: NSSpeechSynthesizer.SpeechPropertyKey(rawValue: "char")) as? String) == "NORM", "the character mode")
    check((try? synthesizer.object(forProperty: NSSpeechSynthesizer.SpeechPropertyKey(rawValue: "erro"))) == nil, "an unknown property")
    check(synthesizer.phonemes(from: "hello").isEmpty, "no phonemes are given")
    synthesizer.rate = 300
    check(synthesizer.rate == 300, "the rate is kept")
    synthesizer.rate = 175

    let listener = SpeechListener()
    synthesizer.delegate = listener
    synthesizer.volume = 0
    check(synthesizer.startSpeaking("hello") && synthesizer.isSpeaking, "speaking starts")
    synthesizer.stopSpeaking()
    let stopped = Date().addingTimeInterval(3)
    while (synthesizer.isSpeaking || listener.finishes.isEmpty) && Date() < stopped { RunLoop.current.run(until: Date().addingTimeInterval(0.1)) }
    check(!synthesizer.isSpeaking && listener.finishes == [false], "a stopped synthesizer did not finish: \(listener.finishes)")

    let url = FileManager.default.temporaryDirectory.appendingPathComponent("speech-\(getpid()).aiff")
    check(synthesizer.startSpeaking("hi", to: url), "speaking into a file starts")
    let deadline = Date().addingTimeInterval(10)
    while synthesizer.isSpeaking && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.1)) }
    let header = (try? Data(contentsOf: url))?.prefix(4)
    check(header == Data("FORM".utf8), "the file is AIFF")
    try? FileManager.default.removeItem(at: url)

    let made: NSSpeechRecognizer? = NSSpeechRecognizer()
    guard let recognizer = made else { return check(false, "a recognizer is made") }
    check(recognizer.commands == nil && recognizer.displayedCommandsTitle == nil, "a recognizer has no commands")
    check(recognizer.listensInForegroundOnly && !recognizer.blocksOtherRecognizers, "a recognizer's defaults")
    recognizer.commands = ["Open"]
    recognizer.startListening()
    recognizer.stopListening()
    check(recognizer.commands == ["Open"], "commands are kept")
}

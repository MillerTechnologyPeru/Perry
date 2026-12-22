import Testing
@testable import AppKitPrivate

/// Writes down the patterns it is given.
private final class RecordingHapticSink: HapticFeedbackSink {
    var played: [String] = []
    func perform(pattern: Int, atDrawCompletion: Bool) { played.append("\(pattern) \(atDrawCompletion)") }
}

@Suite("Haptic feedback", .serialized) struct HapticFeedbackTests {
    @Test func silentByDefault() {
        #expect(HapticFeedback.sink is SilentHapticFeedbackSink)
        HapticFeedback.perform(pattern: 0, atDrawCompletion: false)
    }

    @Test func installedSinkPlaysPatterns() {
        let sink = RecordingHapticSink()
        let previous = HapticFeedback.sink
        HapticFeedback.sink = sink
        defer { HapticFeedback.sink = previous }
        HapticFeedback.perform(pattern: 1, atDrawCompletion: false)
        HapticFeedback.perform(pattern: 2, atDrawCompletion: true)
        #expect(sink.played == ["1 false", "2 true"])
    }
}

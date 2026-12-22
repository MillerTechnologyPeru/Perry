import Testing
@testable import AppKitPrivate

// Observed on macOS 27.0.1 with the U.S. layout: key code 0 is the A key.
@Suite("Keyboard layout") struct KeyboardLayoutTests {
    @Test func theAKey() {
        #expect(KeyboardLayout.characters(keyCode: 0, modifiers: []) == "a")
        #expect(KeyboardLayout.characters(keyCode: 0, modifiers: .shift) == "A")
        #expect(KeyboardLayout.characters(keyCode: 0, modifiers: .option) == "å")
        #expect(KeyboardLayout.characters(keyCode: 0, modifiers: .control) == "\u{1}")
        #expect(KeyboardLayout.characters(keyCode: 0, modifiers: .capsLock) == "A")
    }

    @Test func anUnknownKeyGivesNothing() {
        #expect(KeyboardLayout.characters(keyCode: 0x7F, modifiers: []) == nil)
    }
}

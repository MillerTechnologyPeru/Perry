import AppKit

/// A key-down event for the characters, with the flags.
func keyDown(_ characters: String, flags: NSEvent.ModifierFlags, ignoring: String? = nil) -> NSEvent {
    NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil, characters: characters, charactersIgnoringModifiers: ignoring ?? characters, isARepeat: false, keyCode: 1)!
}

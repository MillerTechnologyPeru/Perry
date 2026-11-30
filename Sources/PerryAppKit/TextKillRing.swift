import PerryObjCInterop

// AppKit's kill ring, which text views' Emacs-style deletions (deleteToEndOfLine:,
// ctrl-K) fill and yank: (ctrl-Y) takes back; other text editors (Chromium's)
// call its private functions themselves. As macOS keeps it: one entry,
// which a new sequence empties and the appends or prepends that follow it
// add to; an append or prepend outside one, or of the other kind, or after
// a yank, replaces it. Text editing is the main thread's.
enum TextKillRing {
    enum Mode { case replacing, appending, prepending, fresh }

    nonisolated(unsafe) static var entry: String?
    nonisolated(unsafe) static var mode = Mode.replacing

    static func add(_ text: String, appending: Bool) {
        let current = entry ?? ""
        switch (mode, appending) {
        case (.fresh, true), (.appending, true):
            entry = current + text
            mode = .appending
        case (.fresh, false), (.prepending, false):
            entry = text + current
            mode = .prepending
        default:
            entry = text
            mode = .replacing
        }
    }
}

/// Starts the ring, empty; again, it keeps what it has.
@c(__NSInitializeKillRing)
public func NSInitializeKillRing() {
    if TextKillRing.entry == nil { TextKillRing.entry = "" }
}

@c(__NSAppendToKillRing)
public func NSAppendToKillRing(_ text: UnsafeMutableRawPointer?) {
    TextKillRing.add(text.map { String(objCArgument: $0) } ?? "", appending: true)
}

@c(__NSPrependToKillRing)
public func NSPrependToKillRing(_ text: UnsafeMutableRawPointer?) {
    TextKillRing.add(text.map { String(objCArgument: $0) } ?? "", appending: false)
}

/// The text a yank inserts: the ring's entry, or nil before it was started.
@c(__NSYankFromKillRing)
public func NSYankFromKillRing() -> UnsafeMutableRawPointer? {
    TextKillRing.entry?.objCReturnValue()
}

/// A new entry, empty, which the kills that follow add to.
@c(__NSNewKillRingSequence)
public func NSNewKillRingSequence() {
    TextKillRing.entry = ""
    TextKillRing.mode = .fresh
}

/// A yank has happened: the next kill replaces the entry.
@c(__NSSetKillRingToYankedState)
public func NSSetKillRingToYankedState() {
    TextKillRing.mode = .replacing
}

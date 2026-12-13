import PerryObjCInterop

// _NSNameFromKeyEquivalentString: the name a key equivalent's character goes
// by where it has no glyph of its own (Xcode's key bindings preferences show
// it in their Key column): the function keys' F1 to F35, the editing and
// navigation keys', and the few ASCII control keys', and for any other
// character, itself in capitals.

private let functionKeyNames: [UInt32: String] = [
    0xF700: "Up Arrow", 0xF701: "Down Arrow", 0xF702: "Left Arrow", 0xF703: "Right Arrow",
    0xF727: "Insert", 0xF728: "Forward Delete", 0xF729: "Home", 0xF72A: "Begin", 0xF72B: "End",
    0xF72C: "Page Up", 0xF72D: "Page Down", 0xF72E: "Print Screen", 0xF72F: "Scroll Lock", 0xF730: "Pause",
    0xF731: "System Request", 0xF732: "Break", 0xF733: "Reset", 0xF734: "Stop", 0xF735: "Menu", 0xF736: "User",
    0xF737: "System", 0xF738: "Print", 0xF739: "Clear Line", 0xF73A: "Clear Display", 0xF73B: "Insert Line",
    0xF73C: "Delete Line", 0xF73D: "Insert Character", 0xF73E: "Delete Character", 0xF73F: "Prev", 0xF740: "Next",
    0xF741: "Select", 0xF742: "Execute", 0xF743: "Undo", 0xF744: "Redo", 0xF745: "Find", 0xF746: "Help",
    0xF747: "Mode Switch",
]

private func keyEquivalentName(_ text: String) -> String? {
    let scalars = text.unicodeScalars
    guard scalars.count == 1, let value = scalars.first?.value else { return nil }
    switch value {
    case 0x03: return "Enter"
    case 0x09: return "Tab"
    case 0x0D: return "Return"
    case 0x1B: return "Esc"
    case 0x20: return "Space"
    case 0x7F: return "Delete"
    case 0xF704...0xF726: return "F\(value - 0xF704 + 1)"
    default:
        if let name = functionKeyNames[value] { return name }
        // A key that is a character shows as that character, a letter in
        // capital, as Xcode's key bindings show a command key: Xcode has
        // no name of its own for it and shows nothing when this gives none.
        guard value > 0x20, !(0xF700...0xF8FF).contains(value) else { return nil }
        return text.uppercased()
    }
}

@c(__NSNameFromKeyEquivalentString)
public func NSNameFromKeyEquivalentString(_ string: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    guard let string else { return nil }
    return keyEquivalentName(String(objCArgument: string))?.objCReturnValue()
}

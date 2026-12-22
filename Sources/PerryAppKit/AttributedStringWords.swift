import AppKitPrivate
import CPerryGeometry
import PerryObjCInterop

// AppKit's word boundaries on NSAttributedString, which text views select a
// word by and apps count words with (Bean steps through its text with
// -nextWordFromIndex:forward:). The boundaries are AppKitPrivate's
// TextWords: a word is a run of letters, digits and marks, with an
// apostrophe or right single quote inside it ("don't").

@ObjCCategory("NSAttributedStringWords")
extension NSAttributedString {
    private var units: [UInt16] {
        Send.object(objcObject, "string").map { Array(String(objCArgument: $0).utf16) } ?? []
    }

    @ObjCMethod("nextWordFromIndex:forward:")
    func nextWord(from index: UInt, forward: Bool) -> UInt {
        let units = units
        let start = index > UInt(units.count) ? units.count : Int(index)
        return UInt(forward ? TextWords.nextWord(units, from: start) : TextWords.previousWord(units, from: start))
    }

    @ObjCMethod("doubleClickAtIndex:")
    func doubleClick(at index: UInt) -> NSRange {
        let units = units
        let range = TextWords.wordRange(units, at: index > UInt(units.count) ? units.count : Int(index))
        return NSRange(location: UInt(range.location), length: UInt(range.length))
    }
}

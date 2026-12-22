// AppKit's fonts, text storage, the text system of TextKit 1 and 2, text
// views and editing, text blocks and tables, rich text documents and spell
// checking, built on a Mac with Xcode. Each check prints its name and
// whether it held; the run on Apple's AppKit is the reference.
import AppKit

// The checks' colors are the light appearance's.
NSApplication.shared.appearance = NSAppearance(named: .aqua)
runGroups([
    "runFontDescriptorTests": runFontDescriptorTests,
    "runTextStorageTests": runTextStorageTests,
    "runTextContainerTests": runTextContainerTests,
    "runLayoutManagerTests": runLayoutManagerTests,
    "runTextViewTests": runTextViewTests,
    "runFontManagerTests": runFontManagerTests,
    "runTextBlockTests": runTextBlockTests,
    "runTextEditingTests": runTextEditingTests,
    "runSpellCheckerTests": runSpellCheckerTests,
    "runTextDocumentTests": runTextDocumentTests,
    "runTextKitTests": runTextKitTests,
    "runTextKit2Tests": runTextKit2Tests,
    "runLayoutManagerGlyphTests": runLayoutManagerGlyphTests,
    "runTextKitMoreTests": runTextKitMoreTests,
    "runTypesetterTests": runTypesetterTests,
    "runTextViewCommandTests": runTextViewCommandTests,
    "runFontMoreTests": runFontMoreTests,
    "runSpellCheckerMoreTests": runSpellCheckerMoreTests,
])

import Testing
@testable import AppKitPrivate

// The text system's plain logic: key bindings, font families, list markers
// and spelling. The expected values are those the framework tests pin
// against the system's AppKit.

@Test func keyBindingCommands() {
    #expect(KeyBindings.commands(characters: "\r", modifiers: []) == ["insertNewline:"])
    #expect(KeyBindings.commands(characters: "\u{7F}", modifiers: []) == ["deleteBackward:"])
    #expect(KeyBindings.commands(characters: "\u{F702}", modifiers: [.shift]) == ["moveLeftAndModifySelection:"])
    #expect(KeyBindings.commands(characters: "A", modifiers: [.control]) == ["moveToBeginningOfParagraph:"])
    #expect(KeyBindings.commands(characters: "a", modifiers: []) == [])
    #expect(KeyBindings.commands(characters: "ab", modifiers: []) == [])
}

@Test func keyBindingText() {
    #expect(KeyBindings.text(characters: "a", modifiers: []) == "a")
    #expect(KeyBindings.text(characters: "\u{E5}", modifiers: [.option]) == "\u{E5}")
    #expect(KeyBindings.text(characters: "c", modifiers: [.command]) == nil)
    #expect(KeyBindings.text(characters: "\u{F704}", modifiers: []) == nil)
    #expect(KeyBindings.text(characters: "", modifiers: []) == nil)
}

@Test func fontFamilyTraits() {
    #expect(FontFamilies.family(named: "helvetica")?.name == "Helvetica")
    #expect(FontFamilies.adding(FontFamilies.bold, to: "Helvetica") == "Helvetica-Bold")
    #expect(FontFamilies.adding(FontFamilies.italic, to: "Menlo-Bold") == "Menlo-BoldItalic")
    #expect(FontFamilies.removing(FontFamilies.bold, from: "Menlo-BoldItalic") == "Menlo-Italic")
    #expect((FontFamilies.member(named: "Menlo-Regular")?.traits ?? 0) & FontFamilies.fixedPitch != 0)
    #expect(FontFamilies.family(named: "NoSuchFamily") == nil)
}

@Test func listMarkers() {
    #expect(TextListMarkers.marker(format: "{decimal}.", number: 3) == "3.")
    #expect(TextListMarkers.marker(format: "{lower-alpha}", number: 27) == "a")
    #expect(TextListMarkers.marker(format: "{upper-roman}", number: 1994) == "MCMXCIV")
    #expect(TextListMarkers.marker(format: "{upper-hexadecimal}", number: 30) == "1E")
    #expect(TextListMarkers.marker(format: "{octal}", number: 8) == "10")
    #expect(TextListMarkers.marker(format: "{disc}", number: 9) == "\u{2022}")
    #expect(TextListMarkers.marker(format: "({unknown})", number: 2) == "({unknown})")
    #expect(TextListMarkers.marker(format: "plain", number: 2) == "plain")
    #expect(TextListMarkers.isOrdered("{lower-roman}"))
    #expect(!TextListMarkers.isOrdered("{square}"))
}

@Test func spellingWords() {
    let words = SpellingDictionary.words(in: "don't  stop-it, caf\u{E9} 42 'quoted'")
    #expect(words.map(\.text) == ["don't", "stop-it", "caf\u{E9}", "42", "quoted"])
    #expect(words[2].location == 16 && words[2].length == 4)
    #expect(SpellingDictionary.words(in: "").isEmpty)
    #expect(SpellingDictionary.words(in: "\u{1F600} hi").first?.location == 3)
}

@Test func spellingChecks() {
    let dictionary = SpellingDictionary(words: ["hello", "world", "here", "the", "house", "houses", "household", "wold", "can", "stop", "it", "city"])
    #expect(dictionary.isKnown("Hello") && dictionary.isKnown("HELLO"))
    #expect(dictionary.isKnown("can't") && dictionary.isKnown("stop-it") && dictionary.isKnown("abc123"))
    #expect(dictionary.isKnown("worlds") && dictionary.isKnown("cities") && dictionary.isKnown("x"))
    #expect(!dictionary.isKnown("wrold") && !dictionary.isKnown("stop-wrold"))
    let found = dictionary.firstMisspelled(in: "Hello wrold here", from: 0, wrap: false)
    #expect(found.word == SpellingWord(text: "wrold", location: 6, length: 5) && found.count == 2)
    #expect(dictionary.firstMisspelled(in: "Hello wrold here", from: 6, wrap: false).word == nil)
    #expect(dictionary.firstMisspelled(in: "Hello wrold here", from: 6, wrap: true).count == 3)
    #expect(dictionary.firstMisspelled(in: "Hello wrold", from: 0, wrap: false, ignoring: ["wrold"]).word == nil)
    #expect(dictionary.guesses(for: "wrold") == ["world", "wold"])
    #expect(dictionary.guesses(for: "Teh") == ["The"])
    #expect(dictionary.guesses(for: "") == [])
    #expect(dictionary.completions(for: "Hous") == ["House", "Houses", "Household"])
    var learning = dictionary
    learning.insert("Zzqx")
    #expect(learning.isKnown("zzqx"))
    learning.remove("ZZQX")
    #expect(!learning.isKnown("zzqx"))
}

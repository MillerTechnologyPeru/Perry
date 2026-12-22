import AppKit
import Foundation

// The spell checker, checking against the system word list. Values marked
// QUIRK were read from the system's NSSpellChecker (macOS 27.0.1) through
// its public API.

private func check(_ checker: NSSpellChecker, _ text: String, from start: Int = 0, wrap: Bool = false, tag: Int = 0) -> (NSRange?, Int) {
    var count = 7
    let range = checker.checkSpelling(of: text, startingAt: start, language: nil, wrap: wrap, inSpellDocumentWithTag: tag, wordCount: &count)
    return (range.location == NSNotFound ? nil : range, count)
}

func runSpellCheckerTests() {
    let checker = NSSpellChecker.shared
    check(NSSpellChecker.sharedSpellCheckerExists && NSSpellChecker.shared === checker, "the shared checker is made once")
    check(checker.language() == "en" && checker.availableLanguages.contains("en") && checker.automaticallyIdentifiesLanguages, "QUIRK: English is checked")
    check(!checker.setLanguage("xx-nope") && checker.language() == "en", "QUIRK: an unknown language is refused")
    check(checker.setLanguage("en_GB") && checker.language() == "en_GB" && checker.setLanguage("en"), "QUIRK: an English variant is taken")
    let first = NSSpellChecker.uniqueSpellDocumentTag(), second = NSSpellChecker.uniqueSpellDocumentTag()
    check(first > 0 && second == first + 1, "QUIRK: document tags count up")

    let cases: [(String, Int, Bool, NSRange?, Int)] = [
        ("Hello wrold here", 0, false, NSRange(location: 6, length: 5), 2),
        ("Hello wrold here", 7, false, nil, 1),
        ("Hello wrold here", 7, true, NSRange(location: 6, length: 5), 3),
        ("xqzt is wrold", 6, true, NSRange(location: 8, length: 5), 1),
        ("", 0, false, nil, -1),
        ("HELLO WORLD", 0, false, nil, 2),
        ("don't can't", 0, false, nil, 2),
        ("abc123 here", 0, false, nil, 2),
        ("a b c", 0, false, nil, 3),
        ("the  quick\nbrwn fox", 0, false, NSRange(location: 11, length: 4), 3),
        ("one wrold three", 4, false, nil, 1),
        ("one two three", 3, false, nil, 2),
        ("one two three", 4, true, nil, 3),
        ("one two three four", 8, false, nil, 1),
        ("wrold", 10, true, NSRange(location: 0, length: 5), 1),
    ]
    for (text, start, wrap, range, count) in cases {
        let (found, words) = check(checker, text, from: start, wrap: wrap)
        check(found == range && words == count, "QUIRK: checking \(text.debugDescription) from \(start)\(wrap ? " wrapping" : "")")
    }
    check(checker.checkSpelling(of: "foo wrold", startingAt: 0) == NSRange(location: 4, length: 5), "the short form")
    check(checker.countWords(in: "one two  three, four.", language: nil) == 4 && checker.countWords(in: "", language: nil) == -1 && checker.countWords(in: "don't stop-it", language: nil) == 2, "QUIRK: words are counted")

    checker.ignoreWord("wrold", inSpellDocumentWithTag: first)
    check(check(checker, "Hello wrold here", tag: first).0 == nil && check(checker, "Hello Wrold here", tag: first).0 == nil, "QUIRK: an ignored word is ignored in any case")
    check(check(checker, "Hello wrold here", tag: second).0 == NSRange(location: 6, length: 5), "only in its document")
    check(checker.ignoredWords(inSpellDocumentWithTag: first) == ["wrold"] && checker.ignoredWords(inSpellDocumentWithTag: second) == nil, "QUIRK: the ignored words")
    checker.setIgnoredWords(["foo", "bar"], inSpellDocumentWithTag: second)
    check(checker.ignoredWords(inSpellDocumentWithTag: second) == ["bar", "foo"], "QUIRK: ignored words come back sorted")
    checker.closeSpellDocument(withTag: first)
    check(checker.ignoredWords(inSpellDocumentWithTag: first) == nil && check(checker, "Hello wrold here", tag: first).0 != nil, "QUIRK: closing forgets the ignored words")
    checker.closeSpellDocument(withTag: second)

    let guesses = checker.guesses(forWordRange: NSRange(location: 0, length: 5), in: "wrold", language: nil, inSpellDocumentWithTag: 0) ?? []
    check(guesses.first == "world" && guesses.contains("wold"), "QUIRK: guesses for a misspelled word")
    check((checker.guesses(forWordRange: NSRange(location: 0, length: 3), in: "Teh", language: nil, inSpellDocumentWithTag: 0) ?? []).contains("The"), "QUIRK: guesses keep a capital")
    check(checker.guesses(forWordRange: NSRange(location: 0, length: 0), in: "", language: nil, inSpellDocumentWithTag: 0) == nil, "QUIRK: no guesses for nothing")
    check(checker.correction(forWordRange: NSRange(location: 0, length: 5), in: "wrold", language: "en", inSpellDocumentWithTag: 0) == "world", "QUIRK: the correction")
    check(checker.correction(forWordRange: NSRange(location: 0, length: 5), in: "hello", language: "en", inSpellDocumentWithTag: 0) == nil, "QUIRK: a known word has no correction")
    let completions = checker.completions(forPartialWordRange: NSRange(location: 0, length: 4), in: "hous", language: nil, inSpellDocumentWithTag: 0) ?? []
    check(completions.contains("house") && completions.allSatisfy { $0.lowercased().hasPrefix("hous") }, "QUIRK: completions start with the partial word")

    check(!checker.hasLearnedWord("zzqxw"), "QUIRK: nothing learned")
    checker.learnWord("zzqxw")
    check(checker.hasLearnedWord("zzqxw") && check(checker, "a zzqxw").0 == nil, "a learned word is known")
    checker.unlearnWord("zzqxw")
    check(!checker.hasLearnedWord("zzqxw") && check(checker, "a zzqxw").0 == NSRange(location: 2, length: 5), "an unlearned word is not")
}

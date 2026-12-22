import AppKit

// The spell checker's text checking, requests, quotes and smaller settings.
// The expected values were read from the system's spell checker on
// macOS 27.0.1.

func runSpellCheckerMoreTests() {
    let checker = NSSpellChecker.shared
    var details: NSArray?
    check(checker.checkGrammar(of: "This is a test.", startingAt: 0, language: nil, wrap: false, inSpellDocumentWithTag: 0, details: &details).location == NSNotFound
          && details == nil, "a correct sentence has no grammar problem")

    let spelling = NSTextCheckingResult.CheckingType.spelling.rawValue
    let results = checker.check("Teh cat sat.", range: NSRange(location: 0, length: 12), types: spelling, options: nil,
                                inSpellDocumentWithTag: 0, orthography: nil, wordCount: nil)
    check(results.count == 1 && results.first?.resultType == .spelling && results.first?.range == NSRange(location: 0, length: 3),
          "the misspelled word is found")
    var orthography: NSOrthography?
    var words = 0
    let both = checker.check("Teh cat sat.", range: NSRange(location: 0, length: 12), types: spelling | NSTextCheckingResult.CheckingType.orthography.rawValue,
                             options: nil, inSpellDocumentWithTag: 0, orthography: &orthography, wordCount: &words)
    check(both.first?.resultType == .orthography && both.first?.range == NSRange(location: 0, length: 12) && both.count == 2,
          "the orthography result covers the range and comes first")
    check(orthography != nil, "the orthography is given back")

    let tag = NSSpellChecker.uniqueSpellDocumentTag()
    let done = DispatchSemaphore(value: 0)
    nonisolated(unsafe) var handled: (Int, Int, Bool)?
    let number = checker.requestChecking(of: "Teh cat", range: NSRange(location: 0, length: 7), types: spelling, options: nil, inSpellDocumentWithTag: tag) { sequence, found, _, _ in
        handled = (sequence, found.count, Thread.isMainThread)
        done.signal()
    }
    check(done.wait(timeout: .now() + 5) == .success, "the checking handler is called")
    check(handled?.0 == number && handled?.1 == 1 && handled?.2 == false, "with the request's number and results, off the main thread")
    let candidatesDone = DispatchSemaphore(value: 0)
    nonisolated(unsafe) var candidateNumber = 0
    let next = checker.requestCandidates(forSelectedRange: NSRange(location: 3, length: 0), in: "Teh cat", types: spelling, options: nil, inSpellDocumentWithTag: tag) { sequence, _ in
        candidateNumber = sequence
        candidatesDone.signal()
    }
    check(candidatesDone.wait(timeout: .now() + 5) == .success && candidateNumber == next && next > number, "requests are numbered in turn")

    check(checker.userQuotesArray(forLanguage: "en") == ["\u{201C}", "\u{201D}", "\u{2018}", "\u{2019}"], "the quotes are curly")
    check(checker.accessoryView == nil && checker.substitutionsPanelAccessoryViewController == nil, "the panels have no accessories to begin with")
    check(checker.language(forWordRange: NSRange(location: 0, length: 3), in: "Teh cat", orthography: nil) == nil, "no language is given for a word")
    check(!checker.preventsAutocorrection(before: "x", language: nil), "nothing prevents a correction")
    check(checker.deletesAutospaceBetweenString("a", andString: ".", language: nil) && !checker.deletesAutospaceBetweenString("a", andString: "b", language: nil),
          "an automatic space goes before a period, not before a letter")
    let menuResult = NSTextCheckingResult.spellCheckingResult(range: NSRange(location: 0, length: 3))
    check(checker.menu(for: menuResult, string: "Teh cat sat.", options: nil, atLocation: .zero, in: NSView()) == nil, "a view outside a window gets no menu")

    let guesses = checker.perform(NSSelectorFromString("guessesForWord:"), with: "teh")?.takeUnretainedValue() as? [String]
    check(guesses?.contains("the") == true, "the guesses for a word include the likely one")
    checker.learnWord("zzyzxq")
    checker.perform(NSSelectorFromString("forgetWord:"), with: "zzyzxq")
    check(!checker.hasLearnedWord("zzyzxq"), "a forgotten word is no longer learned")
}

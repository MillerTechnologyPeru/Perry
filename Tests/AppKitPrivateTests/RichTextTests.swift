import Testing
@testable import AppKitPrivate

// Rich Text Format and HTML read into runs and written back, and the word
// and line break positions of text. The word positions are those the
// framework tests pin against the system's AppKit.

@Test func richTextReadsStylesAndTables() {
    let source = "{\\rtf1\\ansi\\ansicpg1252{\\fonttbl\\f0\\fswiss Helvetica;\\f1\\fnil Courier;}{\\colortbl;\\red255\\green0\\blue0;}"
        + "\\f0\\fs24 plain {\\b bold} \\i it\\i0  \\cf1 red\\cf0 \\par\\pard\\qc\\f1 mono \\u8364? \\'e9}"
    let document = RichTextFormat.read(Array(source.utf8))
    #expect(document != nil)
    guard let document else { return }
    #expect(document.text == "plain bold it red\nmono \u{20AC} \u{E9}")
    #expect(document.runs.contains { $0.text == "bold" && $0.style.bold })
    #expect(document.runs.contains { $0.text == "it" && $0.style.italic })
    #expect(document.runs.contains { $0.text == "red" && $0.style.foreground == RichTextColor(red: 1, green: 0, blue: 0) })
    #expect(document.runs.last?.style.fontName == "Courier")
    #expect(document.runs.last?.style.paragraph.alignment == .center)
}

@Test func richTextReadsLinksAndInfo() {
    let source = "{\\rtf1{\\info{\\title The Title}{\\author Someone}}\\paperw12240\\margl1440 {\\field{\\*\\fldinst{HYPERLINK \"https://example.com\"}}{\\fldrslt link}} after}"
    let document = RichTextFormat.read(Array(source.utf8))!
    #expect(document.info["title"] == "The Title" && document.info["author"] == "Someone")
    #expect(document.paperWidth == 612 && document.leftMargin == 72)
    #expect(document.runs.first { $0.text == "link" }?.style.link == "https://example.com")
    #expect(document.runs.last?.style.link == nil)
}

@Test func richTextRoundTrips() {
    var document = RichTextDocument()
    var bold = RichTextStyle(); bold.bold = true; bold.size = 14
    var red = RichTextStyle(); red.foreground = RichTextColor(red: 1, green: 0, blue: 0); red.paragraph.alignment = .right
    var linked = RichTextStyle(); linked.link = "https://example.com"
    document.runs = [RichTextRun(text: "Hello ", style: RichTextStyle()), RichTextRun(text: "bold {x}\n", style: bold),
                     RichTextRun(text: "red \u{263A} caf\u{E9}", style: red), RichTextRun(text: " here", style: linked)]
    document.info["title"] = "T"
    let read = RichTextFormat.read(RichTextFormat.write(document))!
    #expect(read.text == document.text)
    #expect(read.info["title"] == "T")
    #expect(read.runs.contains { $0.text.contains("bold") && $0.style.bold && $0.style.size == 14 })
    #expect(read.runs.contains { $0.text.contains("red") && $0.style.foreground == red.foreground && $0.style.paragraph.alignment == .right })
    #expect(read.runs.contains { $0.text == " here" && $0.style.link == "https://example.com" })
}

@Test func richTextReadsAndWritesAttachments() {
    let source = "{\\rtf1 a{{\\NeXTGraphic pic.png \\width0 \\height0\n}\\'ac}b}"
    let document = RichTextFormat.read(Array(source.utf8))
    #expect(document?.text == "a\u{FFFC}b")
    #expect(document?.runs.first { $0.text == "\u{FFFC}" }?.style.attachment == "pic.png")
    let written = document.flatMap { RichTextFormat.read(RichTextFormat.write($0)) }
    #expect(written?.text == "a\u{FFFC}b")
}

@Test func richTextRefusesOtherData() {
    #expect(RichTextFormat.read(Array("plain text".utf8)) == nil)
}

@Test func htmlReadsElementsAndStyles() {
    let html = "<html><head><title>Doc</title><style>p.p1 {text-align: center} span.s1 {color: #ff0000}</style></head><body>"
        + "<p class=\"p1\">Hello <b>bold</b> <i>it</i></p><p>a<br>b &amp; <a href=\"https://x.org\">link</a> <span class=\"s1\">red</span></p></body></html>"
    let document = HTMLTextFormat.read(html)
    #expect(document.text == "Hello bold it\na\u{2028}b & link red\n")
    #expect(document.info["title"] == "Doc")
    #expect(document.runs.contains { $0.text == "bold" && $0.style.bold })
    #expect(document.runs.first?.style.paragraph.alignment == .center)
    #expect(document.runs.contains { $0.text == "link" && $0.style.link == "https://x.org" })
    #expect(document.runs.contains { $0.text == "red" && $0.style.foreground == RichTextColor(red: 1, green: 0, blue: 0) })
}

@Test func htmlRoundTrips() {
    var document = RichTextDocument()
    var bold = RichTextStyle(); bold.bold = true
    var centered = RichTextStyle(); centered.paragraph.alignment = .center; centered.underline = 1
    document.runs = [RichTextRun(text: "a < b ", style: RichTextStyle()), RichTextRun(text: "bold\n", style: bold), RichTextRun(text: "middle", style: centered)]
    let read = HTMLTextFormat.read(HTMLTextFormat.write(document))
    #expect(read.text == "a < b bold\nmiddle\n")
    #expect(read.runs.contains { $0.text == "bold" && $0.style.bold })
    #expect(read.runs.contains { $0.text == "middle" && $0.style.underline == 1 && $0.style.paragraph.alignment == .center })
}

@Test func wordsAndLineBreaks() {
    let units = Array("Hello, world don't  stop-it.".utf16)
    #expect(TextWords.wordRange(units, at: 3) == (0, 5))
    #expect(TextWords.wordRange(units, at: 5) == (5, 1))
    #expect(TextWords.wordRange(units, at: 18) == (18, 2))
    #expect(TextWords.wordRange(units, at: 16) == (13, 5))
    #expect(TextWords.wordRange(units, at: 23) == (20, 4))
    #expect(TextWords.nextWord(units, from: 0) == 5 && TextWords.nextWord(units, from: 5) == 12 && TextWords.nextWord(units, from: 18) == 24)
    #expect(TextWords.previousWord(units, from: 13) == 7 && TextWords.previousWord(units, from: 16) == 13 && TextWords.previousWord(units, from: 7) == 0)
    let all = (location: 0, length: units.count)
    #expect(TextWords.lineBreak(units, before: 0, within: all) == nil)
    #expect(TextWords.lineBreak(units, before: 3, within: all) == 0)
    #expect(TextWords.lineBreak(units, before: 7, within: all) == 0)
    #expect(TextWords.lineBreak(units, before: 13, within: all) == 7)
    #expect(TextWords.lineBreak(units, before: 19, within: all) == 13)
    #expect(TextWords.lineBreak(units, before: 23, within: all) == 20)
}

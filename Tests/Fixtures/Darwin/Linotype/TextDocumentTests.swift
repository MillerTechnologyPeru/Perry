import AppKit
import Foundation

// Attributed strings read from and written to documents, and the text
// questions the text system asks of them. Values marked QUIRK were read
// from the system's AppKit (macOS 27.0.1) through its public API.

func runTextDocumentTests() {
    let helvetica = NSFontManager.shared.font(withFamily: "Helvetica", traits: [], weight: 5, size: 12)!
    let bold = NSFontManager.shared.font(withFamily: "Helvetica", traits: .boldFontMask, weight: 9, size: 14)!
    let text = NSMutableAttributedString(string: "Hello bold\nred under", attributes: [.font: helvetica])
    text.addAttribute(.font, value: bold, range: NSRange(location: 6, length: 4))
    text.addAttribute(.foregroundColor, value: NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1), range: NSRange(location: 11, length: 3))
    text.addAttribute(.underlineStyle, value: 1, range: NSRange(location: 15, length: 5))
    let centered = NSMutableParagraphStyle()
    centered.alignment = .center
    text.addAttribute(.paragraphStyle, value: centered, range: NSRange(location: 11, length: 9))
    let all = NSRange(location: 0, length: text.length)
    let typeKey = NSAttributedString.DocumentAttributeKey(rawValue: "DocumentType")
    let superscriptKey = NSAttributedString.Key(rawValue: "NSSuperScript")

    // Rich Text Format
    let rtf = text.rtf(from: all, documentAttributes: [:])
    check(rtf.map { String(decoding: $0, as: UTF8.self).hasPrefix("{\\rtf1") } == true, "Rich Text Format starts with its header")
    var attributes: NSDictionary?
    let read = rtf.flatMap { NSAttributedString(rtf: $0, documentAttributes: &attributes) }
    check(read?.string == text.string, "the text comes back from Rich Text Format")
    let readBold = read?.attribute(.font, at: 7, effectiveRange: nil) as? NSFont
    check(readBold?.fontName == "Helvetica-Bold" && readBold?.pointSize == 14, "a bold run comes back bold: \(readBold?.fontName ?? "none")")
    var red: CGFloat = 0
    (read?.attribute(.foregroundColor, at: 12, effectiveRange: nil) as? NSColor)?.usingType(.componentBased)?.getRed(&red, green: nil, blue: nil, alpha: nil)
    check(red > 0.9, "a colored run keeps its color")
    check((read?.attribute(.underlineStyle, at: 16, effectiveRange: nil) as? Int) == 1, "an underlined run keeps its underline")
    check((read?.attribute(.paragraphStyle, at: 12, effectiveRange: nil) as? NSParagraphStyle)?.alignment == .center, "a centered paragraph stays centered")
    check(attributes?["DocumentType"] as? String == "NSRTF" && attributes?["UTI"] as? String == "public.rtf", "the document type is reported")
    check((attributes?["PaperSize"] as? NSValue)?.sizeValue == NSSize(width: 612, height: 792), "QUIRK: a document without paper size reads as US Letter")
    check((attributes?["LeftMargin"] as? NSNumber)?.doubleValue == 90 && (attributes?["TopMargin"] as? NSNumber)?.doubleValue == 72,
          "QUIRK: the margins default to 90 points at the sides and 72 at the top and bottom")
    var bare: NSDictionary?
    _ = NSAttributedString(rtf: Data("{\\rtf1 x}".utf8), documentAttributes: &bare)
    check((bare?["DefaultTabInterval"] as? NSNumber)?.doubleValue == 36 && (bare?["CocoaRTFVersion"] as? NSNumber)?.intValue == 80,
          "QUIRK: a document without settings has 36 point tabs and Cocoa version 80")

    let source = "{\\rtf1 plain {\\b bold} \\i it\\i0 \\u8364? x}"
    let plainRead = NSAttributedString(rtf: Data(source.utf8), documentAttributes: nil)
    check(plainRead?.string == "plain bold it\u{20AC} x", "control words and Unicode escapes are read: \(plainRead?.string ?? "nil")")
    check((plainRead?.attribute(.font, at: 7, effectiveRange: nil) as? NSFont)?.fontName == "Helvetica-Bold", "QUIRK: \\b makes Helvetica bold")
    check((plainRead?.attribute(.font, at: 11, effectiveRange: nil) as? NSFont)?.fontName == "Helvetica-Oblique", "QUIRK: \\i makes Helvetica oblique")
    check(NSAttributedString(rtf: Data("not rtf".utf8), documentAttributes: nil) == nil, "other data is not Rich Text Format")

    // Through the generic methods, with the type in the options
    let data = try? text.data(from: all, documentAttributes: [typeKey: NSAttributedString.DocumentType(rawValue: "NSRTF")])
    let generic = data.flatMap { try? NSAttributedString(data: $0, options: [:], documentAttributes: nil) }
    check(generic?.string == text.string, "the type is found from the data")
    let plain = try? text.data(from: NSRange(location: 0, length: 5), documentAttributes: [typeKey: NSAttributedString.DocumentType(rawValue: "NSPlainText")])
    check(plain == Data("Hello".utf8), "plain text is the characters in UTF-8")
    var plainAttributes: NSDictionary?
    let plainBack = try? NSAttributedString(data: Data("caf\u{E9}".utf8), options: [NSAttributedString.DocumentReadingOptionKey(rawValue: "DocumentType"): NSAttributedString.DocumentType(rawValue: "NSPlainText")], documentAttributes: &plainAttributes)
    check(plainBack?.string == "caf\u{E9}" && (plainAttributes?["CharacterEncoding"] as? NSNumber)?.uintValue == String.Encoding.utf8.rawValue, "plain text reads as UTF-8")
    var failed = false
    do { _ = try text.data(from: all, documentAttributes: [typeKey: NSAttributedString.DocumentType(rawValue: "NoSuchType")]) } catch { failed = true }
    check(failed, "an unknown document type fails")

    // HTML
    let html = try? text.data(from: all, documentAttributes: [typeKey: NSAttributedString.DocumentType(rawValue: "NSHTML")])
    let markup = html.map { String(decoding: $0, as: UTF8.self) } ?? ""
    check(markup.contains("<html>") && markup.contains("<b>bold</b>") && markup.contains("Cocoa HTML Writer"), "HTML has the text and its bold run")
    let fromHTML = NSAttributedString(html: Data("<p>one <b>two</b><br>three &amp; four</p>".utf8), documentAttributes: nil)
    check(fromHTML?.string.hasPrefix("one two") == true && fromHTML?.string.contains("three & four") == true, "HTML is read: \(fromHTML?.string ?? "nil")")
    let twoFont = fromHTML?.attribute(.font, at: 4, effectiveRange: nil) as? NSFont
    check(twoFont.map { NSFontManager.shared.traits(of: $0).contains(.boldFontMask) } == true, "a b element is bold")

    // RTFD with an attachment
    let attachment = NSTextAttachment(fileWrapper: {
        let file = FileWrapper(regularFileWithContents: Data("payload".utf8))
        file.preferredFilename = "note.txt"
        return file
    }())
    let withAttachment = NSMutableAttributedString(string: "see ")
    withAttachment.append(NSAttributedString(attachment: attachment))
    check(withAttachment.containsAttachments(in: NSRange(location: 0, length: withAttachment.length)) && !withAttachment.containsAttachments(in: NSRange(location: 0, length: 3)),
          "attachments are found in their range only")
    check(withAttachment.prefersRTFD(in: NSRange(location: 0, length: withAttachment.length)), "text with an attachment prefers RTFD")
    let wrapper = withAttachment.rtfdFileWrapper(from: NSRange(location: 0, length: withAttachment.length), documentAttributes: [:])
    check(wrapper?.isDirectory == true && wrapper?.fileWrappers?["TXT.rtf"] != nil && wrapper?.fileWrappers?["note.txt"] != nil, "RTFD is a directory with the text and the attachment")
    let back = wrapper.flatMap { NSAttributedString(rtfdFileWrapper: $0, documentAttributes: nil) }
    let backAttachment = back.flatMap { $0.length > 4 ? $0.attribute(.attachment, at: 4, effectiveRange: nil) as? NSTextAttachment : nil }
    check(back?.string == "see \u{FFFC}" && backAttachment?.fileWrapper?.regularFileContents == Data("payload".utf8), "the attachment comes back from RTFD")
    let flat = withAttachment.rtfd(from: NSRange(location: 0, length: withAttachment.length), documentAttributes: [:])
    check(flat.flatMap { NSAttributedString(rtfd: $0, documentAttributes: nil) }?.string == "see \u{FFFC}", "flat RTFD reads back")

    // Reading into a mutable string, and from a file
    let target = NSMutableAttributedString(string: "old")
    var readInto = false
    do {
        try target.read(from: Data("{\\rtf1 new}".utf8), options: [:], documentAttributes: nil)
        readInto = true
    } catch {}
    check(readInto && target.string == "oldnew", "QUIRK: reading adds the text at the end")
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("TextDocumentTests-\(getpid()).rtf")
    try? rtf?.write(to: url)
    check((try? NSAttributedString(url: url, options: [:], documentAttributes: nil))?.string == text.string, "a file is read by its contents")
    try? FileManager.default.removeItem(at: url)

    // Words and line breaks
    let words = NSAttributedString(string: "Hello, world don't  stop-it.")
    check(words.doubleClick(at: 3) == NSRange(location: 0, length: 5) && words.doubleClick(at: 5) == NSRange(location: 5, length: 1),
          "QUIRK: a double click selects the word, or one punctuation character")
    check(words.doubleClick(at: 18) == NSRange(location: 18, length: 2) && words.doubleClick(at: 16) == NSRange(location: 13, length: 5),
          "QUIRK: a run of spaces is one selection, and an apostrophe is part of the word")
    check(words.doubleClick(at: 23) == NSRange(location: 20, length: 4), "QUIRK: a hyphen ends a word")
    check(words.nextWord(from: 0, forward: true) == 5 && words.nextWord(from: 5, forward: true) == 12 && words.nextWord(from: 18, forward: true) == 24,
          "QUIRK: the next word is the end of the word at or after the index")
    check(words.nextWord(from: 13, forward: false) == 7 && words.nextWord(from: 16, forward: false) == 13, "QUIRK: the previous word is the start of the word before")
    let whole = NSRange(location: 0, length: words.length)
    check(words.lineBreak(before: 0, within: whole) == NSNotFound && words.lineBreak(before: 3, within: whole) == 0, "QUIRK: no break before the start")
    check(words.lineBreak(before: 13, within: whole) == 7 && words.lineBreak(before: 19, within: whole) == 13 && words.lineBreak(before: 23, within: whole) == 20,
          "QUIRK: lines break before words, after the spaces")

    // Font and ruler attributes, and range changes
    check(text.fontAttributes(in: NSRange(location: 12, length: 1))[.paragraphStyle] == nil && text.fontAttributes(in: NSRange(location: 12, length: 1))[.font] != nil,
          "font attributes leave out the paragraph style")
    check(Array(text.rulerAttributes(in: NSRange(location: 12, length: 1)).keys) == [.paragraphStyle], "ruler attributes are the paragraph style")
    let scripts = NSMutableAttributedString(string: "x2")
    scripts.superscriptRange(NSRange(location: 1, length: 1))
    scripts.superscriptRange(NSRange(location: 1, length: 1))
    check((scripts.attribute(superscriptKey, at: 1, effectiveRange: nil) as? Int) == 2, "superscripting steps up")
    scripts.subscriptRange(NSRange(location: 1, length: 1))
    check((scripts.attribute(superscriptKey, at: 1, effectiveRange: nil) as? Int) == 1, "subscripting steps down")
    scripts.unscriptRange(NSRange(location: 1, length: 1))
    check(scripts.attribute(superscriptKey, at: 1, effectiveRange: nil) == nil, "unscripting removes the level")
    let traits = NSMutableAttributedString(string: "abc", attributes: [.font: helvetica])
    traits.applyFontTraits(.boldFontMask, range: NSRange(location: 0, length: 2))
    check((traits.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)?.fontName == "Helvetica-Bold" && (traits.attribute(.font, at: 2, effectiveRange: nil) as? NSFont)?.fontName == "Helvetica",
          "font traits apply to the range")
    let aligned = NSMutableAttributedString(string: "one\ntwo")
    aligned.setAlignment(.right, range: NSRange(location: 5, length: 1))
    check((aligned.attribute(.paragraphStyle, at: 5, effectiveRange: nil) as? NSParagraphStyle)?.alignment == .right
          && (aligned.attribute(.paragraphStyle, at: 4, effectiveRange: nil) as? NSParagraphStyle)?.alignment != .right, "QUIRK: alignment applies to the range only")
    let fixing = NSMutableAttributedString(string: "ab\ncd")
    let style = NSMutableParagraphStyle()
    style.alignment = .center
    fixing.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: 1))
    fixing.fixAttributes(in: NSRange(location: 0, length: fixing.length))
    check((fixing.attribute(.paragraphStyle, at: 2, effectiveRange: nil) as? NSParagraphStyle)?.alignment == .center, "fixing spreads a paragraph's first style over it")
    check(NSAttributedString.textTypes.count == 19 && NSAttributedString.textUnfilteredTypes == NSAttributedString.textTypes && NSAttributedString.textTypes.first == "public.plain-text",
          "QUIRK: nineteen readable types, the same unfiltered")

    // Lists
    let list = NSTextList(markerFormat: .decimal, options: 0)
    let listStyle = NSMutableParagraphStyle()
    listStyle.textLists = [list]
    let listed = NSMutableAttributedString(string: "intro\nfirst\nsecond\nthird\nafter")
    listed.addAttribute(.paragraphStyle, value: listStyle, range: NSRange(location: 6, length: 19))
    check(listed.range(of: list, at: 14) == NSRange(location: 6, length: 19), "a list's range is its paragraphs")
    check(listed.itemNumber(in: list, at: 20) == 3, "items count from the list's start")
}

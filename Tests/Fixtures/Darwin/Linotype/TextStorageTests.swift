import AppKit
import Foundation

// Text storage, text containers and layout managers. Values marked QUIRK
// were read from the system's AppKit (macOS 27.0.1) through its public API.

final class StorageDelegate: NSObject, NSTextStorageDelegate {
    var log: [String] = []
    func textStorage(_ t: NSTextStorage, willProcessEditing m: NSTextStorageEditActions, range r: NSRange, changeInLength d: Int) { log.append("will \(m.rawValue) \(r.location),\(r.length) \(d)") }
    func textStorage(_ t: NSTextStorage, didProcessEditing m: NSTextStorageEditActions, range r: NSRange, changeInLength d: Int) { log.append("did \(m.rawValue) \(r.location),\(r.length) \(d)") }
}

final class UnderliningDelegate: NSObject, NSTextStorageDelegate {
    func textStorage(_ t: NSTextStorage, willProcessEditing m: NSTextStorageEditActions, range r: NSRange, changeInLength d: Int) {
        t.addAttribute(.underlineStyle, value: 1, range: r)
    }
}

func runTextStorageTests() {
    let delegate = StorageDelegate()
    let storage = NSTextStorage(string: "Hello world")
    storage.delegate = delegate
    let center = NotificationCenter.default
    let will = center.addObserver(forName: Notification.Name("NSTextStorageWillProcessEditingNotification"), object: storage, queue: nil) { _ in delegate.log.append("N will") }
    let did = center.addObserver(forName: Notification.Name("NSTextStorageDidProcessEditingNotification"), object: storage, queue: nil) { _ in delegate.log.append("N did") }
    defer { center.removeObserver(will); center.removeObserver(did) }

    check(storage.string == "Hello world" && storage.length == 11, "string and length")
    check((storage.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)?.fontName == "Helvetica" && (storage.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)?.pointSize == 12, "QUIRK: characters get Helvetica 12 as their font")
    check(storage.fixesAttributesLazily && storage.layoutManagers.isEmpty, "fixes lazily, no layout managers")

    storage.replaceCharacters(in: NSRange(location: 0, length: 5), with: "Bye")
    check(delegate.log == ["N will", "will 2 0,3 -2", "N did", "did 2 0,3 -2"], "QUIRK: replacing characters reports editedCharacters with the new range; the notification comes before the delegate: \(delegate.log)")
    check(storage.string == "Bye world" && storage.editedMask.rawValue == 0 && storage.editedRange.location == NSNotFound && storage.changeInLength == 0, "nothing is pending afterwards")
    delegate.log = []
    storage.addAttribute(.foregroundColor, value: NSColor.red, range: NSRange(location: 0, length: 3))
    check(delegate.log == ["N will", "will 1 0,3 0", "N did", "did 1 0,3 0"], "attributes are an edit of mask 1: \(delegate.log)")
    delegate.log = []
    storage.beginEditing()
    storage.replaceCharacters(in: NSRange(location: 0, length: 1), with: "X")
    storage.addAttribute(.kern, value: 1, range: NSRange(location: 2, length: 2))
    check(delegate.log.isEmpty && storage.editedMask.rawValue == 3 && storage.editedRange == NSRange(location: 0, length: 4) && storage.changeInLength == 0, "editing is gathered between begin and end")
    storage.endEditing()
    check(delegate.log == ["N will", "will 3 0,4 0", "N did", "did 3 0,4 0"], "one report for the gathered edits: \(delegate.log)")
    delegate.log = []
    storage.append(NSAttributedString(string: "!!"))
    check(delegate.log.last == "did 3 9,2 2" || delegate.log.last == "did 2 9,2 2", "appending is an edit of the end: \(delegate.log)")
    delegate.log = []
    storage.setAttributedString(NSAttributedString(string: "new"))
    check(delegate.log.last == "did 3 0,3 -8", "QUIRK: setAttributedString reports both kinds over the new range: \(delegate.log)")
    delegate.log = []
    storage.edited(.editedAttributes, range: NSRange(location: 0, length: 2), changeInLength: 0)
    check(delegate.log == ["N will", "will 1 0,2 0", "N did", "did 1 0,2 0"], "edited() outside of editing is processed at once")
    delegate.log = []
    storage.mutableString.append("abc")
    check(storage.string == "newabc" && delegate.log.last == "did 2 3,3 3", "the mutable string edits the storage: \(delegate.log)")

    let underlined = UnderliningDelegate()
    storage.delegate = underlined
    storage.replaceCharacters(in: NSRange(location: 0, length: 1), with: "Z")
    check(Set(storage.attributes(at: 0, effectiveRange: nil).keys.map(\.rawValue)) == ["NSFont", "NSUnderline"], "the delegate may change attributes while the edit is processed")

    check(NSTextStorage().string.isEmpty && NSTextStorage.supportsSecureCoding && storage.isKind(of: NSMutableAttributedString.self), "empty, secure, a mutable attributed string")
    let withKern = NSTextStorage(string: "a", attributes: [.kern: 2])
    check(Set(withKern.attributes(at: 0, effectiveRange: nil).keys.map(\.rawValue)) == ["NSFont", "NSKern"], "given attributes keep, and get a font")
    check(type(of: storage.attributedSubstring(from: NSRange(location: 0, length: 2))) != NSTextStorage.self && storage.attributedSubstring(from: NSRange(location: 0, length: 2)).string == "Ze", "a substring is a plain attributed string")

    // Layout managers
    let manager = NSLayoutManager()
    storage.addLayoutManager(manager)
    storage.addLayoutManager(manager)
    check(storage.layoutManagers.count == 1 && manager.textStorage === storage, "adding twice adds once, and gives the manager its text")
    storage.removeLayoutManager(manager)
    check(storage.layoutManagers.isEmpty && manager.textStorage == nil, "removing")
}

func runTextContainerTests() {
    let plain = NSTextContainer()
    check(plain.size == NSSize(width: 10_000_000, height: 10_000_000) && plain.lineFragmentPadding == 5, "QUIRK: a container has no limit and padding 5")
    check(!plain.widthTracksTextView && !plain.heightTracksTextView && plain.lineBreakMode == .byWordWrapping && plain.maximumNumberOfLines == 0 && plain.exclusionPaths.isEmpty, "container defaults")
    check(plain.isSimpleRectangularTextContainer && plain.layoutManager == nil && plain.textView == nil, "simple, no manager, no view")

    let box = NSTextContainer(size: NSSize(width: 50, height: 60))
    check(box.size == NSSize(width: 50, height: 60), "sized")
    var remaining = NSRect.zero
    var rect = box.lineFragmentRect(forProposedRect: NSRect(x: 0, y: 0, width: 100, height: 10), at: 0, writingDirection: .leftToRight, remaining: &remaining)
    check(rect == NSRect(x: 0, y: 0, width: 50, height: 10) && remaining == .zero, "a rectangle is cut to the container")
    rect = box.lineFragmentRect(forProposedRect: NSRect(x: 0, y: 55, width: 100, height: 10), at: 0, writingDirection: .leftToRight, remaining: &remaining)
    check(rect == .zero && remaining == .zero, "one below the container is empty")
    box.exclusionPaths = [NSBezierPath(rect: NSRect(x: 20, y: 0, width: 10, height: 100))]
    check(!box.isSimpleRectangularTextContainer, "an exclusion path makes it not simple")
    rect = box.lineFragmentRect(forProposedRect: NSRect(x: 0, y: 0, width: 50, height: 10), at: 0, writingDirection: .leftToRight, remaining: &remaining)
    check(rect == NSRect(x: 0, y: 0, width: 20, height: 10) && remaining == NSRect(x: 30, y: 0, width: 20, height: 10), "an exclusion splits the line")
    box.lineFragmentPadding = 2
    box.maximumNumberOfLines = 3
    box.widthTracksTextView = true
    check(box.lineFragmentPadding == 2 && box.maximumNumberOfLines == 3 && box.widthTracksTextView, "settings")

    let archive = try? NSKeyedArchiver.archivedData(withRootObject: box, requiringSecureCoding: true)
    var decoded: NSTextContainer?
    if let archive, let reader = try? NSKeyedUnarchiver(forReadingFrom: archive) {
        reader.requiresSecureCoding = true
        reader.setClass(NSTextContainer.self, forClassName: "NSTextContainer")
        decoded = reader.decodeObject(of: NSTextContainer.self, forKey: NSKeyedArchiveRootObjectKey)
    }
    check(decoded?.size == box.size && decoded?.lineFragmentPadding == 2 && decoded?.maximumNumberOfLines == 3 && decoded?.widthTracksTextView == true, "coding round trip")
}

var heldStorages: [NSTextStorage] = []

func runLayoutManagerTests() {
    func layout(_ string: String, font: NSFont, width: CGFloat) -> (NSLayoutManager, NSTextContainer, NSTextStorage) {
        let storage = NSTextStorage(string: string, attributes: [.font: font])
        let manager = NSLayoutManager()
        let container = NSTextContainer(size: NSSize(width: width, height: 10_000))
        manager.addTextContainer(container)
        storage.addLayoutManager(manager)
        heldStorages.append(storage)
        manager.ensureLayout(for: container)
        return (manager, container, storage)
    }
    let system = NSFont.systemFont(ofSize: 13), helvetica = NSFont(name: "Helvetica", size: 12)!, menlo = NSFont(name: "Menlo-Regular", size: 11)!

    let fresh = NSLayoutManager()
    check(fresh.usesFontLeading && !fresh.allowsNonContiguousLayout && fresh.backgroundLayoutEnabled && !fresh.showsInvisibleCharacters && !fresh.showsControlCharacters && !fresh.usesDefaultHyphenation && fresh.textContainers.isEmpty && fresh.textStorage == nil, "layout manager defaults")
    check(fresh.defaultLineHeight(for: system) == 16 && fresh.defaultBaselineOffset(for: system) == 13, "QUIRK: the system font at 13 is 16 high, baseline 13")
    check(fresh.defaultLineHeight(for: helvetica) == 14 && fresh.defaultBaselineOffset(for: helvetica) == 11, "QUIRK: Helvetica 12 is 14 high, baseline 11")
    check(fresh.defaultLineHeight(for: menlo) == 13 && fresh.defaultBaselineOffset(for: menlo) == 10, "QUIRK: Menlo 11 is 13 high, baseline 10")
    check(fresh.defaultLineHeight(for: NSFont.systemFont(ofSize: 24)) == 28 && fresh.defaultBaselineOffset(for: NSFont.systemFont(ofSize: 24)) == 23, "QUIRK: the system font at 24 is 28 high, baseline 23")

    // One line
    var (manager, container, _) = layout("Hello", font: system, width: 200)
    check(manager.numberOfGlyphs == 5 && manager.glyphRange(for: container) == NSRange(location: 0, length: 5), "one glyph for each character")
    var range = NSRange()
    var frame = manager.lineFragmentRect(forGlyphAt: 0, effectiveRange: &range)
    let used = manager.lineFragmentUsedRect(forGlyphAt: 0, effectiveRange: nil)
    check(range == NSRange(location: 0, length: 5) && frame == NSRect(x: 0, y: 0, width: 200, height: 16), "QUIRK: a line's rectangle is as wide as the container: \(frame)")
    check(abs(used.width - 40.951171875) < 0.01 && used.height == 16 && used.minX == 0, "QUIRK: the used rectangle takes the text and both paddings: \(used)")
    check(manager.location(forGlyphAt: 0) == NSPoint(x: 5, y: 13), "QUIRK: the glyph starts at the padding, on the baseline")
    check(manager.extraLineFragmentRect == NSRect(x: 0, y: 16, width: 0, height: 0) && manager.extraLineFragmentTextContainer == nil, "QUIRK: no extra line after text without a line break")
    check(abs(manager.usedRect(for: container).width - used.width) < 0.001 && manager.usedRect(for: container).height == 16, "container used rect")
    let bounds = manager.boundingRect(forGlyphRange: NSRange(location: 0, length: 5), in: container)
    check(bounds.minX == 5 && abs(bounds.width - 30.951171875) < 0.01 && bounds.height == 16, "QUIRK: the glyphs' bounding rectangle: \(bounds)")
    check(manager.textContainer(forGlyphAt: 2, effectiveRange: nil) === container && manager.firstUnlaidCharacterIndex() == 5, "container of a glyph, all laid out")

    // Wrapping
    (manager, container, _) = layout("Hello world foo", font: helvetica, width: 60)
    frame = manager.lineFragmentRect(forGlyphAt: 0, effectiveRange: &range)
    check(range == NSRange(location: 0, length: 6) && frame == NSRect(x: 0, y: 0, width: 60, height: 14), "QUIRK: the first line breaks after the space: \(range) \(frame)")
    frame = manager.lineFragmentRect(forGlyphAt: 8, effectiveRange: &range)
    check(range == NSRange(location: 6, length: 9) && frame == NSRect(x: 0, y: 14, width: 60, height: 14), "second line")
    check(abs(manager.usedRect(for: container).width - 58.69140625) < 0.01 && manager.usedRect(for: container).height == 28, "used rect of two lines")
    let two = manager.boundingRect(forGlyphRange: NSRange(location: 0, length: 15), in: container)
    check(two == NSRect(x: 5, y: 0, width: 50, height: 28), "QUIRK: lines before the last reach the padding of the right edge: \(two)")
    check(manager.glyphRange(forBoundingRect: NSRect(x: 0, y: 15, width: 10, height: 5), in: container) == NSRange(location: 6, length: 9), "glyphs in a rectangle")

    // Line breaks and the extra line
    (manager, container, _) = layout("a\nb\n", font: helvetica, width: 100)
    check(manager.lineFragmentRect(forGlyphAt: 0, effectiveRange: &range) == NSRect(x: 0, y: 0, width: 100, height: 14) && range == NSRange(location: 0, length: 2), "a line holds its line break")
    check(manager.lineFragmentRect(forGlyphAt: 2, effectiveRange: &range) == NSRect(x: 0, y: 14, width: 100, height: 14) && range == NSRange(location: 2, length: 2), "second line")
    check(manager.extraLineFragmentRect == NSRect(x: 0, y: 28, width: 100, height: 14) && manager.extraLineFragmentUsedRect == NSRect(x: 0, y: 28, width: 10, height: 14) && manager.extraLineFragmentTextContainer === container, "QUIRK: text that ends in a line break has an extra line")
    check(abs(manager.usedRect(for: container).width - 16.673828125) < 0.01 && manager.usedRect(for: container).height == 42, "the extra line counts in the used rect")
    check(manager.boundingRect(forGlyphRange: NSRange(location: 0, length: 4), in: container) == NSRect(x: 0, y: 0, width: 95, height: 42), "QUIRK: a range to the end takes in the extra line")

    // Empty
    (manager, container, _) = layout("", font: helvetica, width: 100)
    check(manager.numberOfGlyphs == 0 && manager.extraLineFragmentRect == NSRect(x: 0, y: 0, width: 100, height: 14) && manager.extraLineFragmentUsedRect == NSRect(x: 0, y: 0, width: 10, height: 14), "QUIRK: empty text has one extra line")
    check(manager.usedRect(for: container) == NSRect(x: 0, y: 0, width: 10, height: 14), "its used rect")

    // Other fonts
    (manager, container, _) = layout("Hello", font: menlo, width: 100)
    check(manager.lineFragmentRect(forGlyphAt: 0, effectiveRange: nil).height == 13 && manager.location(forGlyphAt: 0).y == 10 && abs(manager.usedRect(for: container).width - 43.11279296875) < 0.01, "Menlo line")
    (manager, container, _) = layout("Hello", font: NSFont.systemFont(ofSize: 24), width: 100)
    check(manager.lineFragmentRect(forGlyphAt: 0, effectiveRange: nil).height == 28 && manager.location(forGlyphAt: 0).y == 23, "24 point line")

    // Points
    (manager, container, _) = layout("Hello world foo", font: helvetica, width: 60)
    check(manager.glyphIndex(for: NSPoint(x: 6, y: 5), in: container) == 0 && manager.glyphIndex(for: NSPoint(x: 6, y: 20), in: container) == 6, "the glyph at a point")
    check(manager.characterIndex(for: NSPoint(x: 6, y: 20), in: container, fractionOfDistanceBetweenInsertionPoints: nil) == 6 && manager.characterIndex(for: NSPoint(x: 1000, y: 20), in: container, fractionOfDistanceBetweenInsertionPoints: nil) == 15, "the insertion point at a point")
    check(manager.glyphIndex(for: NSPoint(x: 6, y: 5000), in: container) <= 14, "below the text is the last line")

    // Containers fill in order
    let storage = NSTextStorage(string: "aaa\nbbb\nccc", attributes: [.font: helvetica])
    let flow = NSLayoutManager()
    let first = NSTextContainer(size: NSSize(width: 100, height: 30)), second = NSTextContainer(size: NSSize(width: 100, height: 100))
    flow.addTextContainer(first); flow.addTextContainer(second)
    storage.addLayoutManager(flow)
    check(flow.glyphRange(for: first) == NSRange(location: 0, length: 8) && flow.glyphRange(for: second) == NSRange(location: 8, length: 3), "text flows into the next container: \(flow.glyphRange(for: first)) \(flow.glyphRange(for: second))")
    check(flow.textContainer(forGlyphAt: 9, effectiveRange: nil) === second && flow.lineFragmentRect(forGlyphAt: 9, effectiveRange: nil).minY == 0, "the next container starts at the top")
    flow.removeTextContainer(at: 0)
    check(flow.textContainers.count == 1 && first.layoutManager == nil && flow.glyphRange(for: second) == NSRange(location: 0, length: 11), "removing a container")
    storage.replaceCharacters(in: NSRange(location: 0, length: 3), with: "x")
    check(flow.numberOfGlyphs == 9 && flow.glyphRange(for: second) == NSRange(location: 0, length: 9), "editing drops the layout")
}

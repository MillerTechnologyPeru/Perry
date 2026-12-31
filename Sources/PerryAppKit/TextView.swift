import AppKitPrivate
import CPerryGeometry
import PerryCoreTextShared
import PerryObjCInterop

// NSTextView: text in a text storage (an attributed string), laid out in
// its width and drawn from its top; typing adds to the end while it is
// editable and the first responder. Its height follows its text in a
// scroll view. NSTextStorage is an attributed string the text view
// observes. It stores its text in a mutable attributed string. NSTextContainer and
// NSLayoutManager are kept for the apps that set them up.

@ObjCClass("NSTextStorage")
open class NSTextStorage: NSObject {
    var contents: NSObject = NSTextStorage.makeContents(nil)
    /// Not retained.
    var delegateObject: UnsafeMutableRawPointer?
    var layoutManagers: [NSLayoutManager] = []
    var editing = 0

    static func makeContents(_ string: String?) -> NSObject {
        let cls = Classes.named("NSMutableAttributedString")?.pointer
        let allocated = Send.object(cls, "alloc")
        let made = Send.object(allocated, "initWithString:", (string ?? "").objCArgument())
        return NSObject(objcObject: made!, ownership: .adopt)
    }

    @ObjCMethod("init")
    public required override init() { super.init() }

    // PyObjC builds its Python type hierarchy from class_getSuperclass.
    // Foundation supplies the parent class across the provider boundary.
    override public class var objCSuperclassName: String? { "NSMutableAttributedString" }

    @ObjCMethod("initWithString:")
    public required init(string: String?) {
        super.init()
        contents = NSTextStorage.makeContents(string)
    }

    @ObjCMethod("initWithAttributedString:")
    public required init(attributedString: NSObject?) {
        super.init()
        if let attributedString, let copy = Send.object(attributedString.objcObject, "mutableCopy") {
            contents = NSObject(objcObject: copy, ownership: .adopt)
        }
    }

    @ObjCMethod("initWithCoder:")
    public required init(coder: NSObject?) {
        super.init()
        guard let coder else { return }
        let decoded = Coder(coder: coder)
        if let string = decoded.object("NSString") {
            if string.responds(to: "UTF8String") { contents = NSTextStorage.makeContents(string.stringValue) } else if let copy = Send.object(string.objcObject, "mutableCopy") {
                contents = NSObject(objcObject: copy, ownership: .adopt)
            }
        }
        delegateObject = decoded.object("NSDelegate")?.objcObject
    }

    /// Everything else is the attributed string's, unless the storage is a
    /// subclass that forwards messages itself (Xcode's folding storage sends
    /// them to the storage it shows), which then gets them.
    @ObjCMethod("forwardingTargetForSelector:")
    func forwardingTarget(for selector: ObjCSelector?) -> NSObject? {
        if let root = Classes.named("NSObject"), Methods.overrides(objcObject, "forwardInvocation:", of: root.pointer) {
            return nil
        }
        // A category on NSMutableAttributedString can implement its own
        // exporter. Give it a snapshot of the subclass's runs, since
        // contents only reflects the base class's storage.
        if !keepsOwnText, let selector, contents.responds(to: selector.name) {
            guard let copy = mutableCopy(zone: nil) else { return nil }
            return NSObject(objcObject: copy, ownership: .adopt)
        }
        return contents
    }

    // MARK: Subclasses with their own text
    //
    // A subclass that keeps its text itself (Xcode's editor storages)
    // answers the primitives: -string, -length, -attributesAtIndex:
    // effectiveRange:, -replaceCharactersInRange:withString: and
    // -setAttributes:range:. As AppKit's, the other methods are then made of
    // those, sent to the storage; this class's own text is its attributed
    // string, which they go to directly.

    /// Whether the text is this class's attributed string: the subclass
    /// doesn't answer -string itself.
    lazy var keepsOwnText: Bool = {
        guard let base = Classes.named("NSTextStorage") else { return true }
        return !Methods.overrides(objcObject, "string", of: base.pointer)
    }()

    private typealias SendRange = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, NSRange) -> Void
    private typealias SendRangeObject = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, NSRange, UnsafeMutableRawPointer?) -> Void
    private typealias SendObjectRange = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafeMutableRawPointer?, NSRange) -> Void
    private typealias SendObjectObjectRange = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?,
                                                             NSRange) -> Void
    private typealias AttributesAt = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UInt, UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer?
    private typealias Substring = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, NSRange) -> UnsafeMutableRawPointer?

    /// The text, as the storage answers -string.
    var string: String { Send.object(objcObject, "string").map { String(objCArgument: $0) } ?? "" }
    /// The length, as the storage answers -length.
    var textLength: Int { Send.integer(objcObject, "length") }

    /// The attributes at `index` in `object` (an attributed string or this
    /// storage), and the range they run over.
    private static func attributes(of object: UnsafeMutableRawPointer, at index: Int, _ effective: inout NSRange) -> UnsafeMutableRawPointer? {
        unsafeBitCast(ObjCRuntime.msgSend, to: AttributesAt.self)(object, ObjCRuntime.selector("attributesAtIndex:effectiveRange:"), UInt(index),
                                                                   &effective)
    }

    /// Each run of `object`'s attributes over `range`, cut to it.
    private static func runs(of object: UnsafeMutableRawPointer, in range: NSRange) -> [(attributes: UnsafeMutableRawPointer?, range: NSRange)] {
        var result: [(UnsafeMutableRawPointer?, NSRange)] = []
        var location = Int(range.location)
        let end = Int(range.location + range.length)
        while location < end {
            var effective = NSRange(location: 0, length: 0)
            let attributes = attributes(of: object, at: location, &effective)
            let next = min(end, max(location + 1, Int(effective.location + effective.length)))
            result.append((attributes, NSRange(location: UInt(location), length: UInt(next - location))))
            location = next
        }
        return result
    }

    /// Sends a primitive to the storage itself.
    func replaceText(in range: NSRange, with text: String) {
        unsafeBitCast(ObjCRuntime.msgSend, to: SendRangeObject.self)(objcObject, ObjCRuntime.selector("replaceCharactersInRange:withString:"), range,
                                                                     text.objCArgument())
    }
    private func sendSetAttributes(_ attributes: UnsafeMutableRawPointer?, _ range: NSRange) {
        unsafeBitCast(ObjCRuntime.msgSend, to: SendObjectRange.self)(objcObject, ObjCRuntime.selector("setAttributes:range:"), attributes, range)
    }
    /// The storage's own text changed over `range` (in the old text), told
    /// through -edited:range:changeInLength: as AppKit's storage tells it:
    /// between -beginEditing and -endEditing it is kept for -endEditing to
    /// process (a highlighter colouring text in one batch has it drawn).
    private func noteEdit(_ mask: UInt, _ range: NSRange, _ delta: Int = 0) {
        typealias F = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UInt, NSRange, Int) -> Void
        unsafeBitCast(ObjCRuntime.msgSend, to: F.self)(objcObject, ObjCRuntime.selector("edited:range:changeInLength:"), mask, range, delta)
    }
    private static let editedAttributes: UInt = 1, editedCharacters: UInt = 2

    /// A new attributed string (+1) of `range` of the text, made of the
    /// primitives.
    private func copyText(in range: NSRange, mutable: Bool) -> UnsafeMutableRawPointer? {
        let units = Array(string.utf16)
        let lower = min(Int(range.location), units.count), upper = min(Int(range.location + range.length), units.count)
        let text = String(decoding: units[lower..<upper], as: UTF16.self)
        let cls = Classes.named("NSMutableAttributedString")?.pointer
        guard let made = Send.object(Send.object(cls, "alloc"), "initWithString:", text.objCArgument()) else { return nil }
        for run in NSTextStorage.runs(of: objcObject, in: range) {
            let local = NSRange(location: run.range.location - range.location, length: run.range.length)
            unsafeBitCast(ObjCRuntime.msgSend, to: SendObjectRange.self)(made, ObjCRuntime.selector("setAttributes:range:"), run.attributes, local)
        }
        if mutable { return made }
        defer { ObjCRuntime.release(made) }
        return Send.object(made, "copy")
    }

    /// Replaces `range` with an attributed string's characters and
    /// attributes, through the primitives.
    private func replaceText(in range: NSRange, withAttributed value: UnsafeMutableRawPointer?) {
        let text = Send.object(value, "string").map { String(objCArgument: $0) } ?? ""
        Send.void(objcObject, "beginEditing")
        replaceText(in: range, with: text)
        if let value {
            for run in NSTextStorage.runs(of: value, in: NSRange(location: 0, length: UInt(text.utf16.count))) {
                sendSetAttributes(run.attributes, NSRange(location: range.location + run.range.location, length: run.range.length))
            }
        }
        Send.void(objcObject, "endEditing")
    }

    /// Changes each run's attributes over `range`, through the primitives.
    private func changeAttributes(in range: NSRange, _ change: (UnsafeMutableRawPointer) -> Void) {
        Send.void(objcObject, "beginEditing")
        for run in NSTextStorage.runs(of: objcObject, in: range) {
            let empty = { Send.object(Send.object(Classes.named("NSMutableDictionary")?.pointer, "alloc"), "init") }
            guard let copied = run.attributes.flatMap({ Send.object($0, "mutableCopy") }) ?? empty() else { continue }
            change(copied)
            sendSetAttributes(copied, run.range)
            ObjCRuntime.release(copied)
        }
        Send.void(objcObject, "endEditing")
    }

    @ObjCMethod("attributesAtIndex:effectiveRange:")
    func attributes(at index: UInt, effectiveRange: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
        unsafeBitCast(ObjCRuntime.msgSend, to: AttributesAt.self)(contents.objcObject, ObjCRuntime.selector("attributesAtIndex:effectiveRange:"), index,
                                                                   effectiveRange)
    }

    @ObjCMethod("setAttributes:range:")
    func setAttributes(_ attributes: NSObject?, range: NSRange) {
        unsafeBitCast(ObjCRuntime.msgSend, to: SendObjectRange.self)(contents.objcObject, ObjCRuntime.selector("setAttributes:range:"),
                                                                     attributes?.objcObject, range)
        noteEdit(Self.editedAttributes, range)
    }

    @ObjCMethod("attribute:atIndex:effectiveRange:")
    func attribute(_ name: NSObject?, at index: UInt, effectiveRange: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
        typealias F = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafeMutableRawPointer?, UInt, UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer?
        guard !keepsOwnText else {
            return unsafeBitCast(ObjCRuntime.msgSend, to: F.self)(contents.objcObject, ObjCRuntime.selector("attribute:atIndex:effectiveRange:"),
                                                                   name?.objcObject, index, effectiveRange)
        }
        var effective = NSRange(location: 0, length: 0)
        let attributes = NSTextStorage.attributes(of: objcObject, at: Int(index), &effective)
        effectiveRange?.storeBytes(of: effective, as: NSRange.self)
        return Send.object(attributes, "objectForKey:", name?.objcObject)
    }

    @ObjCMethod("attributedSubstringFromRange:")
    func attributedSubstring(from range: NSRange) -> UnsafeMutableRawPointer? {
        guard !keepsOwnText else {
            return unsafeBitCast(ObjCRuntime.msgSend, to: Substring.self)(contents.objcObject, ObjCRuntime.selector("attributedSubstringFromRange:"), range)
        }
        return copyText(in: range, mutable: false).flatMap { ObjCRuntime.autorelease($0) }
    }

    @ObjCMethod("addAttribute:value:range:")
    func addAttribute(_ name: NSObject?, value: NSObject?, range: NSRange) {
        guard !keepsOwnText else {
            unsafeBitCast(ObjCRuntime.msgSend, to: SendObjectObjectRange.self)(contents.objcObject, ObjCRuntime.selector("addAttribute:value:range:"),
                                                                               name?.objcObject, value?.objcObject, range)
            noteEdit(Self.editedAttributes, range)
            return
        }
        guard let name, let value else { return }
        changeAttributes(in: range) { Send.void($0, "setObject:forKey:", value.objcObject, name.objcObject) }
    }

    @ObjCMethod("addAttributes:range:")
    func addAttributes(_ attributes: NSObject?, range: NSRange) {
        guard !keepsOwnText else {
            unsafeBitCast(ObjCRuntime.msgSend, to: SendObjectRange.self)(contents.objcObject, ObjCRuntime.selector("addAttributes:range:"),
                                                                         attributes?.objcObject, range)
            noteEdit(Self.editedAttributes, range)
            return
        }
        guard let attributes else { return }
        changeAttributes(in: range) { Send.void($0, "addEntriesFromDictionary:", attributes.objcObject) }
    }

    @ObjCMethod("removeAttribute:range:")
    func removeAttribute(_ name: NSObject?, range: NSRange) {
        guard !keepsOwnText else {
            unsafeBitCast(ObjCRuntime.msgSend, to: SendObjectRange.self)(contents.objcObject, ObjCRuntime.selector("removeAttribute:range:"),
                                                                         name?.objcObject, range)
            noteEdit(Self.editedAttributes, range)
            return
        }
        guard let name else { return }
        changeAttributes(in: range) { Send.void($0, "removeObjectForKey:", name.objcObject) }
    }

    @ObjCMethod("insertAttributedString:atIndex:")
    func insertAttributedString(_ value: NSObject?, at index: UInt) {
        replaceCharacters(in: NSRange(location: index, length: 0), withAttributedString: value)
    }

    /// Options: NSAttributedStringEnumerationReverse (2).
    @ObjCMethod("enumerateAttributesInRange:options:usingBlock:")
    func enumerateAttributes(in range: NSRange, options: UInt, using block: ObjCBlock?) {
        typealias F = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, NSRange, UInt, UnsafeMutableRawPointer?) -> Void
        guard !keepsOwnText else {
            unsafeBitCast(ObjCRuntime.msgSend, to: F.self)(contents.objcObject, ObjCRuntime.selector("enumerateAttributesInRange:options:usingBlock:"),
                                                           range, options, block?.object)
            return
        }
        guard let block else { return }
        typealias Invoke = @convention(c) (UnsafeMutableRawPointer, UnsafeMutableRawPointer?, NSRange, UnsafeMutablePointer<Bool>) -> Void
        let invoke = block.function(as: Invoke.self)
        var runs = NSTextStorage.runs(of: objcObject, in: range)
        if options & 2 != 0 { runs.reverse() }
        for run in runs {
            var stop = false
            invoke(block.object, run.attributes, run.range, &stop)
            if stop { return }
        }
    }

    @ObjCMethod("enumerateAttribute:inRange:options:usingBlock:")
    func enumerateAttribute(_ name: NSObject?, in range: NSRange, options: UInt, using block: ObjCBlock?) {
        typealias F = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafeMutableRawPointer?, NSRange, UInt, UnsafeMutableRawPointer?) -> Void
        guard !keepsOwnText else {
            unsafeBitCast(ObjCRuntime.msgSend, to: F.self)(contents.objcObject, ObjCRuntime.selector("enumerateAttribute:inRange:options:usingBlock:"),
                                                           name?.objcObject, range, options, block?.object)
            return
        }
        guard let block else { return }
        typealias Invoke = @convention(c) (UnsafeMutableRawPointer, UnsafeMutableRawPointer?, NSRange, UnsafeMutablePointer<Bool>) -> Void
        let invoke = block.function(as: Invoke.self)
        var runs = NSTextStorage.runs(of: objcObject, in: range).map { (value: Send.object($0.attributes, "objectForKey:", name?.objcObject), range: $0.range) }
        if options & 2 != 0 { runs.reverse() }
        for run in runs {
            var stop = false
            invoke(block.object, run.value, run.range, &stop)
            if stop { return }
        }
    }

    // Attribute fixing: the storage's text is shown as its attributes are.
    @ObjCMethod("fixesAttributesLazily") func fixesAttributesLazily() -> Bool { false }
    @ObjCMethod("fixAttributesInRange:") func fixAttributes(in range: NSRange) {}
    @ObjCMethod("fixFontAttributeInRange:") func fixFontAttribute(in range: NSRange) {}
    @ObjCMethod("fixParagraphStyleAttributeInRange:") func fixParagraphStyleAttribute(in range: NSRange) {}
    @ObjCMethod("fixAttachmentAttributeInRange:") func fixAttachmentAttribute(in range: NSRange) {}
    @ObjCMethod("invalidateAttributesInRange:") func invalidateAttributes(in range: NSRange) {}
    /// A storage that fixes its attributes lazily fixes them now, before
    /// they're read (Xcode's colours its syntax so).
    @ObjCMethod("ensureAttributesAreFixedInRange:")
    func ensureAttributesAreFixed(in range: NSRange) {
        // Not again while they are being fixed: a storage's own
        // -fixAttributesInRange: reads attributes, which asks for this
        // (Xcode's PBXTextStorage does, fixing its wrapped lines' indents).
        // Nor for no text: there is nothing to fix, and a storage's fixing
        // may read the attributes at the range's start.
        guard !ensuringAttributes, range.length > 0, textLength > 0, Send.bool(objcObject, "fixesAttributesLazily") else { return }
        ensuringAttributes = true
        defer { ensuringAttributes = false }
        typealias Fix = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, NSRange) -> Void
        unsafeBitCast(ObjCRuntime.msgSend, to: Fix.self)(objcObject, ObjCRuntime.selector("fixAttributesInRange:"), range)
    }

    /// Whether -ensureAttributesAreFixedInRange: is fixing them now.
    var ensuringAttributes = false

    /// Whether the attributes are being fixed, during which reading them
    /// doesn't fix them again.
    var fixingAttributes = false

    /// Has the attributes of all the text fixed, as the storage (or a
    /// subclass) does it.
    func fixAllAttributes() {
        guard !fixingAttributes else { return }
        fixingAttributes = true
        defer { fixingAttributes = false }
        typealias Ensure = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, NSRange) -> Void
        unsafeBitCast(ObjCRuntime.msgSend, to: Ensure.self)(objcObject, ObjCRuntime.selector("ensureAttributesAreFixedInRange:"),
                                                             NSRange(location: 0, length: UInt(max(0, textLength))))
    }

    /// The text changed: its layout managers' text views show it again.
    func edited() {
        guard editing == 0 else { return }
        if Send.responds(delegateObject, "textStorageDidProcessEditing:") {
            Send.void(delegateObject, "textStorageDidProcessEditing:", NSNotification.make(name: "NSTextStorageDidProcessEditingNotification", object: self).objcObject)
        }
        for manager in layoutManagers { manager.textChanged() }
    }

    @ObjCMethod("string") func storageString() -> String { Send.object(contents.objcObject, "string").map { String(objCArgument: $0) } ?? "" }
    /// Read word boundaries from the live string, including subclasses
    /// that keep their text outside the backing attributed string.
    @ObjCMethod("nextWordFromIndex:forward:")
    func nextWord(from index: UInt, forward: Bool) -> UInt {
        let units = Array(string.utf16)
        let start = index > UInt(units.count) ? units.count : Int(index)
        return UInt(forward ? TextWords.nextWord(units, from: start) : TextWords.previousWord(units, from: start))
    }

    @ObjCMethod("doubleClickAtIndex:")
    func doubleClick(at index: UInt) -> NSRange {
        let units = Array(string.utf16)
        let range = TextWords.wordRange(units, at: index > UInt(units.count) ? units.count : Int(index))
        return NSRange(location: UInt(range.location), length: UInt(range.length))
    }

    /// The text's length: a subclass that keeps its own text (overrides
    /// -string, as Bean's word-counting storage does) has its string's, as
    /// NSAttributedString's -length is; Perry's own, the contents'.
    @ObjCMethod("length")
    func length() -> UInt {
        guard keepsOwnText else { return UInt(Send.integer(Send.object(objcObject, "string"), "length")) }
        return UInt(Send.integer(contents.objcObject, "length"))
    }
    @ObjCMethod("mutableString") func mutableString() -> NSObject? { Send.object(contents.objcObject, "mutableString").map(NSObject.init) }
    @ObjCMethod("delegate") func storageDelegate() -> NSObject? { delegateObject.map(NSObject.init) }
    @ObjCMethod("setDelegate:") func setDelegate(_ value: NSObject?) { delegateObject = value?.objcObject }
    @ObjCMethod("layoutManagers") func storageLayoutManagers() -> NSObject { NSMutableArray.of(layoutManagers) }
    /// The layout manager lays out this storage's text, no longer its
    /// previous storage's, and its text views show it.
    @ObjCMethod("addLayoutManager:")
    func addLayoutManager(_ manager: NSLayoutManager?) {
        guard let manager else { return }
        if let previous = manager.textStorage, previous !== self { previous.layoutManagers.removeAll { $0 === manager } }
        if !layoutManagers.contains(where: { $0 === manager }) { layoutManagers.append(manager) }
        manager.textStorage = self
        manager.textChanged()
    }
    @ObjCMethod("removeLayoutManager:")
    func removeLayoutManager(_ manager: NSLayoutManager?) {
        layoutManagers.removeAll { $0 === manager }
        if let manager, manager.textStorageObject == objcObject { manager.textStorageObject = nil }
    }
    /// AppKit's instance variables for the edit being processed, which
    /// subclasses read themselves (Xcode's text storages read the edited
    /// range and delta in their -processEditing): the edited range and
    /// change in length, the flags holding the edited mask in their low
    /// byte, and side data.
    ///
    /// A 32-bit Mac app's subclass has its own instance variables at fixed
    /// offsets after Mac OS X 10.5's, which held the layout managers too and
    /// end at 28 (0x1c); Bean keeps its word count at 0x20, where the 64-bit
    /// layout's flags would be.
    override public class var objCInstanceVariables: [ObjCInstanceVariable] {
        #if _pointerBitWidth(_32)
        [ObjCInstanceVariable("_editedRange", size: 8, alignment: 2, types: "{_NSRange=II}"),
         ObjCInstanceVariable("_editedDelta", size: 4, alignment: 2, types: "i"),
         ObjCInstanceVariable("_flags", size: 4, alignment: 2, types: "I"),
         ObjCInstanceVariable("_layoutManagers", size: 4, alignment: 2, types: "@"),
         ObjCInstanceVariable("_sideData", size: 4, alignment: 2, types: "@")]
        #else
        [ObjCInstanceVariable("_editedRange", size: 16, alignment: 3, types: "{_NSRange=QQ}"),
         ObjCInstanceVariable("_editedDelta", size: 8, alignment: 3, types: "q"),
         ObjCInstanceVariable("_flags", size: 4, alignment: 2, types: "I"),
         ObjCInstanceVariable("_sideData", types: "@")]
        #endif
    }

    private static let offsets: (range: Int, delta: Int, flags: Int) = (
        ObjCRuntime.ivarOffset(NSTextStorage.objCClass, "_editedRange") ?? 0,
        ObjCRuntime.ivarOffset(NSTextStorage.objCClass, "_editedDelta") ?? 0,
        ObjCRuntime.ivarOffset(NSTextStorage.objCClass, "_flags") ?? 0)

    /// What the last edit changed, as -edited:range:changeInLength: gave it,
    /// kept in AppKit's instance variables.
    var editedMask: UInt {
        get { UInt(objcObject.load(fromByteOffset: Self.offsets.flags, as: UInt32.self) & 0xff) }
        set {
            let flags = objcObject.load(fromByteOffset: Self.offsets.flags, as: UInt32.self)
            objcObject.storeBytes(of: flags & ~0xff | UInt32(newValue & 0xff), toByteOffset: Self.offsets.flags, as: UInt32.self)
        }
    }
    var editedRange: NSRange {
        get { objcObject.load(fromByteOffset: Self.offsets.range, as: NSRange.self) }
        set { objcObject.storeBytes(of: newValue, toByteOffset: Self.offsets.range, as: NSRange.self) }
    }
    var changeInLength: Int {
        get { objcObject.load(fromByteOffset: Self.offsets.delta, as: Int.self) }
        set { objcObject.storeBytes(of: newValue, toByteOffset: Self.offsets.delta, as: Int.self) }
    }

    @ObjCMethod("beginEditing") func beginEditing() { editing += 1 }
    @ObjCMethod("_isEditing") func isEditing() -> Bool { editing > 0 }
    /// The outermost -endEditing processes the edits, through -processEditing
    /// (which subclasses override).
    @ObjCMethod("endEditing")
    func endEditing() {
        editing = max(0, editing - 1)
        if editing == 0, editedMask != 0 { processEdits() }
    }

    /// -processEditing, after which the edits are done with, as on Darwin:
    /// the next batch starts its own range.
    private func processEdits() {
        Send.void(objcObject, "processEditing")
        editedMask = 0
    }
    /// A file read into the storage itself, not the attributed string its
    /// other messages go to: a subclass keeping its own text (Xcode's) gets
    /// it through its -replaceCharactersInRange:withString:.
    @ObjCMethod("readFromURL:options:documentAttributes:")
    func read(from url: NSObject?, options: NSObject?, documentAttributes: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Bool {
        AttributedStringReading.read(into: objcObject, from: url, options: options, documentAttributes: documentAttributes)
    }
    @ObjCMethod("readFromURL:options:documentAttributes:error:")
    func read(from url: NSObject?, options: NSObject?, documentAttributes: UnsafeMutablePointer<UnsafeMutableRawPointer?>?,
              error: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Bool {
        AttributedStringReading.read(into: objcObject, from: url, options: options, documentAttributes: documentAttributes)
    }

    /// The edit's range in the new text, as Darwin keeps it: `range` was
    /// in the old text, so its length grows by `delta` (deleting all of a
    /// text leaves {0, 0}). Edits between -beginEditing and -endEditing
    /// accumulate, their ranges and changes in length merged.
    @ObjCMethod("edited:range:changeInLength:")
    func edited(_ mask: UInt, range: NSRange, changeInLength delta: Int) {
        if mask & Self.editedCharacters != 0 {
            for manager in layoutManagers { manager.editTemporaryAttributes(range, delta: delta) }
        }
        let location = Int(range.location), length = max(0, Int(range.length) + delta)
        if editing > 0, editedMask != 0 {
            // The earlier range, moved by this change where it lies after it.
            var start = Int(editedRange.location), end = start + Int(editedRange.length)
            if start > location + Int(range.length) { start += delta }
            if end > location + Int(range.length) { end += delta } else if end > location { end = max(end, location + length) }
            start = min(start, location)
            end = max(end, location + length)
            editedRange = NSRange(location: UInt(max(0, start)), length: UInt(max(0, end - max(0, start))))
            editedMask |= mask
            changeInLength += delta
        } else {
            (editedMask, editedRange, changeInLength) = (mask, NSRange(location: UInt(location), length: UInt(length)), delta)
        }
        guard editing == 0 else { return }
        // Attributes changed by fixing them (a storage fixing lazily colours
        // its text as it's read, as Xcode's does) are not an edit of their
        // own: processing each lays the whole text out once for every change.
        guard !(ensuringAttributes || fixingAttributes) || mask != Self.editedAttributes else {
            editedMask = 0
            for manager in layoutManagers { manager.attributesFixed() }
            return
        }
        processEdits()
    }
    @ObjCMethod("processEditing") func processEditing() { edited() }
    @ObjCMethod("editedMask") func storageEditedMask() -> UInt { editedMask }
    @ObjCMethod("editedRange") func storageEditedRange() -> NSRange { editedRange }
    @ObjCMethod("changeInLength") func storageChangeInLength() -> Int { changeInLength }
    @ObjCMethod("setAttributedString:")
    func setAttributedString(_ value: NSObject?) {
        guard keepsOwnText else {
            replaceText(in: NSRange(location: 0, length: UInt(textLength)), withAttributed: value?.objcObject)
            return
        }
        let old = textLength
        Send.void(contents.objcObject, "setAttributedString:", value?.objcObject)
        noteEdit(Self.editedAttributes | Self.editedCharacters, NSRange(location: 0, length: UInt(old)), textLength - old)
    }
    @ObjCMethod("appendAttributedString:")
    func appendAttributedString(_ value: NSObject?) {
        guard keepsOwnText else {
            replaceText(in: NSRange(location: UInt(textLength), length: 0), withAttributed: value?.objcObject)
            return
        }
        let old = textLength
        Send.void(contents.objcObject, "appendAttributedString:", value?.objcObject)
        noteEdit(Self.editedAttributes | Self.editedCharacters, NSRange(location: UInt(old), length: 0), textLength - old)
    }
    @ObjCMethod("replaceCharactersInRange:withString:")
    func replaceCharacters(in range: NSRange, with string: String?) {
        typealias F = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, NSRange, UnsafeMutableRawPointer?) -> Void
        unsafeBitCast(ObjCRuntime.msgSend, to: F.self)(contents.objcObject, ObjCRuntime.selector("replaceCharactersInRange:withString:"), range,
                                                       (string ?? "").objCArgument())
        noteEdit(Self.editedCharacters, range, (string ?? "").utf16.count - Int(range.length))
    }
    @ObjCMethod("replaceCharactersInRange:withAttributedString:")
    func replaceCharacters(in range: NSRange, withAttributedString string: NSObject?) {
        guard keepsOwnText else {
            replaceText(in: range, withAttributed: string?.objcObject)
            return
        }
        typealias F = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, NSRange, UnsafeMutableRawPointer?) -> Void
        let old = textLength
        unsafeBitCast(ObjCRuntime.msgSend, to: F.self)(contents.objcObject, ObjCRuntime.selector("replaceCharactersInRange:withAttributedString:"), range,
                                                       string?.objcObject)
        noteEdit(Self.editedAttributes | Self.editedCharacters, range, textLength - old)
    }
    @ObjCMethod("deleteCharactersInRange:")
    func deleteCharacters(in range: NSRange) {
        guard keepsOwnText else {
            replaceText(in: range, with: "")
            return
        }
        unsafeBitCast(ObjCRuntime.msgSend, to: SendRange.self)(contents.objcObject, ObjCRuntime.selector("deleteCharactersInRange:"), range)
        noteEdit(Self.editedCharacters, range, -Int(range.length))
    }
    @ObjCMethod("copyWithZone:")
    func copy(zone: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
        keepsOwnText ? Send.object(contents.objcObject, "copy") : copyText(in: NSRange(location: 0, length: UInt(textLength)), mutable: false)
    }
    @ObjCMethod("mutableCopyWithZone:")
    func mutableCopy(zone: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
        keepsOwnText ? Send.object(contents.objcObject, "mutableCopy") : copyText(in: NSRange(location: 0, length: UInt(textLength)), mutable: true)
    }
    // Document export must ask the storage for its characters and runs.
    // Forwarding to contents would save an empty string for subclasses
    // that implement the storage primitives themselves.
    private var documentText: NSAttributedString { unsafeCast(to: NSAttributedString.self) }

    @ObjCMethod("containsAttachments")
    func containsAttachments() -> Bool { documentText.containsAttachments() }

    @ObjCMethod("RTFFromRange:documentAttributes:")
    func rtf(from range: NSRange, attributes: NSObject?) -> NSObject? {
        documentText.rtf(from: range, attributes: attributes)
    }

    @ObjCMethod("RTFDFromRange:documentAttributes:")
    func rtfd(from range: NSRange, attributes: NSObject?) -> NSObject? {
        documentText.rtfd(from: range, attributes: attributes)
    }

    @ObjCMethod("RTFDFileWrapperFromRange:documentAttributes:")
    func rtfdWrapper(from range: NSRange, attributes: NSObject?) -> NSObject? {
        documentText.rtfdWrapper(from: range, attributes: attributes)
    }

    @ObjCMethod("dataFromRange:documentAttributes:error:")
    func documentData(from range: NSRange, attributes: NSObject?, error: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> NSObject? {
        documentText.documentData(from: range, attributes: attributes, error: error)
    }

    @ObjCMethod("fileWrapperFromRange:documentAttributes:error:")
    func documentWrapper(from range: NSRange, attributes: NSObject?, error: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> NSObject? {
        documentText.documentWrapper(from: range, attributes: attributes, error: error)
    }

    @ObjCMethod("description") func storageDescription() -> String { string }
}

@ObjCClass("NSLayoutManager")
open class NSLayoutManager: NSObject {
    /// Not retained.
    var textStorageObject: UnsafeMutableRawPointer? {
        didSet { if textStorageObject != oldValue { temporary = nil } }
    }
    var containers: [NSTextContainer] = []
    /// Not retained.
    var delegateObject: UnsafeMutableRawPointer?
    /// How attachments' images scale to their cells: kept, since attachments
    /// draw at their own size here. NSImageScaleNone, as AppKit's default.
    var defaultAttachmentScaling = 2
    /// Whether layout uses screen fonts' metrics: kept, since text is laid
    /// out with the printer fonts' here. On by default, as AppKit's.
    var usesScreenFonts = true
    private var hyphenation: Float = 0

    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCMethod("defaultAttachmentScaling") func attachmentScaling() -> Int { defaultAttachmentScaling }
    @ObjCMethod("setDefaultAttachmentScaling:") func setDefaultAttachmentScaling(_ scaling: Int) {
        defaultAttachmentScaling = scaling
    }
    @ObjCMethod("hyphenationFactor") func hyphenationFactor() -> Float { hyphenation }
    @ObjCMethod("setHyphenationFactor:") func setHyphenationFactor(_ factor: Float) { hyphenation = factor }

    @ObjCMethod("usesScreenFonts") func screenFonts() -> Bool { usesScreenFonts }
    @ObjCMethod("setUsesScreenFonts:") func setUsesScreenFonts(_ uses: Bool) { usesScreenFonts = uses }

    @ObjCMethod("initWithCoder:")
    public required init(coder: NSObject?) {
        super.init()
        guard let coder else { return }
        let decoded = Coder(coder: coder)
        containers = decoded.array("NSTextContainers").compactMap { $0.as(NSTextContainer.self) }
        if let storage = decoded.object("NSTextStorage")?.as(NSTextStorage.self) {
            textStorageObject = storage.objcObject
            if !storage.layoutManagers.contains(where: { $0 === self }) { storage.layoutManagers.append(self) }
        }
        delegateObject = decoded.object("NSDelegate")?.objcObject
    }

    /// The storage, which isn't retained: one that has been deallocated,
    /// and so is no Swift object's any more, is forgotten, as AppKit's
    /// storage leaves its layout managers when it goes. Xcode's editor asks
    /// its text view for the storage after the document that owned it has
    /// closed.
    var textStorage: NSTextStorage? {
        get {
            guard let object = textStorageObject else { return nil }
            guard let storage = ObjCPeers.peer(of: object) as? NSTextStorage else {
                textStorageObject = nil
                return nil
            }
            return storage
        }
        set { textStorageObject = newValue?.objcObject }
    }

    func textChanged() {
        for container in containers { container.textView?.textChanged() }
    }

    func attributesFixed() {
        for container in containers { container.textView?.attributesFixed() }
    }

    @ObjCMethod("attributedString") func managerAttributedString() -> NSTextStorage? { textStorage }
    @ObjCMethod("textStorage") func managerTextStorage() -> NSTextStorage? { textStorage }
    @ObjCMethod("setTextStorage:") func setTextStorage(_ value: NSTextStorage?) { textStorage = value }
    /// Sent, so a storage subclass's -addLayoutManager: runs. A text view
    /// that kept the old storage keeps the new one instead, as AppKit's text
    /// views own the text system they made (Xcode's console replaces its
    /// storage with one it autoreleases).
    @ObjCMethod("replaceTextStorage:")
    func replaceTextStorage(_ value: NSTextStorage?) {
        // The old storage lives until the manager has left it.
        let old = textStorage
        Send.void(value?.objcObject, "addLayoutManager:", objcObject)
        for container in containers {
            guard let view = container.textView, view.ownStorage == nil || view.ownStorage === old else { continue }
            view.ownStorage = value
        }
        withExtendedLifetime(old) {}
    }
    @ObjCMethod("firstTextView") func firstTextView() -> NSTextView? { containers.first?.textView }
    @ObjCMethod("textViewForBeginningOfSelection") func textViewForBeginningOfSelection() -> NSTextView? { containers.first?.textView }
    @ObjCMethod("textContainers") func textContainers() -> NSObject { NSMutableArray.of(containers) }
    @ObjCMethod("addTextContainer:")
    func addTextContainer(_ container: NSTextContainer?) {
        guard let container else { return }
        insertTextContainer(container, at: containers.count)
    }

    /// The container in the manager's list. A text view made on the
    /// container before it joined a manager (-initWithFrame:textContainer:
    /// first, as Bean makes its pages) now shows the manager's storage.
    @ObjCMethod("insertTextContainer:atIndex:")
    func insertTextContainer(_ container: NSTextContainer?, at index: Int) {
        guard let container else { return }
        containers.insert(container, at: min(max(index, 0), containers.count))
        container.layoutManagerObject = objcObject
        if let view = container.textView, view.manager !== self {
            view.manager = self
            view.textChanged()
        }
    }
    @ObjCMethod("removeTextContainerAtIndex:") func removeTextContainer(at index: Int) { if containers.indices.contains(index) { containers.remove(at: index) } }
    @ObjCMethod("delegate") func managerDelegate() -> NSObject? { delegateObject.map(NSObject.init) }
    @ObjCMethod("setDelegate:") func setDelegate(_ value: NSObject?) { delegateObject = value?.objcObject }
    /// Kept for the program to ask back; the text views lay out their text
    /// themselves.
    var typesetterObject: NSObject?
    @ObjCMethod("typesetter") func managerTypesetter() -> NSObject? { typesetterObject ?? NSATSTypesetter.sharedTypesetter() }
    @ObjCMethod("setTypesetter:") func setTypesetter(_ value: NSObject?) { typesetterObject = value }
    @ObjCMethod("typesetterBehavior") func typesetterBehavior() -> Int { NSTypesetter.latestBehavior }
    @ObjCMethod("setTypesetterBehavior:") func setTypesetterBehavior(_ value: Int) {}
    @ObjCMethod("ensureLayoutForTextContainer:") func ensureLayout(for container: NSTextContainer?) {}
    @ObjCMethod("ensureLayoutForCharacterRange:") func ensureLayout(forCharacterRange range: NSRange) {}
    @ObjCMethod("usedRectForTextContainer:")
    func usedRect(for container: NSTextContainer?) -> CGRect {
        guard let container else { return .zero }
        if let view = container.textView {
            // textSize expects the full view width and removes the insets.
            let width = container.size.width + 2 * view.textContainerInset.width
            return CGRect(origin: .zero, size: view.textSize(width: width))
        }
        let fragments = detachedFragments(in: container)
        let padding = EngineStrings.isOn ? 2 * container.lineFragmentPadding : 0
        return CGRect(x: 0, y: 0, width: (fragments.map { $0.rect.maxX }.max() ?? 0) + padding,
                      height: fragments.last?.rect.maxY ?? 0)
    }
    // Temporary attributes belong to the layout manager. A backing
    // attributed string keeps their runs separate from the document.
    fileprivate var temporary: NSTextStorage?

    func editTemporaryAttributes(_ range: NSRange, delta: Int) {
        guard let temporary else { return }
        let count = UInt(temporary.textLength)
        guard range.location <= count, range.length <= count - range.location else {
            self.temporary = nil
            return
        }
        let length = max(0, Int(range.length) + delta)
        temporary.replaceCharacters(in: range, with: String(repeating: " ", count: length))
        if length > 0 { temporary.setAttributes(nil, range: NSRange(location: range.location, length: UInt(length))) }
    }

    @ObjCMethod("addTemporaryAttribute:value:forCharacterRange:")
    func addTemporaryAttribute(_ name: NSObject?, value: NSObject?, range: NSRange) {
        let count = numberOfGlyphs()
        guard range.location < count, range.length > 0, range.length <= count - range.location else { return }
        if temporary == nil { temporary = NSTextStorage(string: String(repeating: " ", count: Int(count))) }
        temporary?.addAttribute(name, value: value, range: range)
        attributesFixed()
    }

    @ObjCMethod("removeTemporaryAttribute:forCharacterRange:")
    func removeTemporaryAttribute(_ name: NSObject?, range: NSRange) {
        guard let temporary, range.location < UInt(temporary.textLength), range.length > 0 else { return }
        let length = min(range.length, UInt(temporary.textLength) - range.location)
        temporary.removeAttribute(name, range: NSRange(location: range.location, length: length))
        attributesFixed()
    }

    @ObjCMethod("temporaryAttribute:atCharacterIndex:effectiveRange:")
    func temporaryAttribute(_ name: NSObject?, at index: UInt, effectiveRange: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
        guard let temporary, index < UInt(temporary.textLength) else {
            effectiveRange?.storeBytes(of: NSRange(location: 0, length: numberOfGlyphs()), as: NSRange.self)
            return nil
        }
        return temporary.attribute(name, at: index, effectiveRange: effectiveRange)
    }

    @ObjCMethod("temporaryAttribute:atCharacterIndex:longestEffectiveRange:inRange:")
    func temporaryAttribute(_ name: NSObject?, at index: UInt, longestEffectiveRange result: UnsafeMutableRawPointer?,
                            in limit: NSRange) -> UnsafeMutableRawPointer? {
        guard let result else { return temporaryAttribute(name, at: index, effectiveRange: nil) }
        // The backing string coalesces equal values across runs, including
        // runs where this particular attribute is absent.
        var run = NSRange(location: 0, length: 0)
        let value = temporaryAttribute(name, at: index, effectiveRange: &run)
        let start = max(run.location, limit.location)
        let available = limit.length - min(limit.length, start - limit.location)
        let remaining = run.length - min(run.length, start - run.location)
        result.storeBytes(of: NSRange(location: start, length: min(available, remaining)), as: NSRange.self)
        return value
    }

    @ObjCMethod("textContainerForGlyphAtIndex:effectiveRange:")
    func textContainer(forGlyphAt index: UInt, effectiveRange: UnsafeMutableRawPointer?) -> NSTextContainer? {
        textContainer(forGlyphAt: index, effectiveRange: effectiveRange, withoutAdditionalLayout: false)
    }

    @ObjCMethod("textContainerForGlyphAtIndex:effectiveRange:withoutAdditionalLayout:")
    func textContainer(forGlyphAt index: UInt, effectiveRange: UnsafeMutableRawPointer?, withoutAdditionalLayout: Bool) -> NSTextContainer? {
        for container in containers {
            let range = glyphRange(for: container)
            if index >= range.location && index - range.location < range.length {
                effectiveRange?.storeBytes(of: range, as: NSRange.self)
                return container
            }
        }
        return nil
    }

    /// This layout manager addresses one glyph per UTF-16 code unit.
    @ObjCMethod("glyphAtIndex:")
    func glyph(at index: UInt) -> UInt32 {
        guard let units = textStorage?.string.utf16, index <= UInt(Int.max),
              let position = units.index(units.startIndex, offsetBy: Int(index), limitedBy: units.endIndex),
              position != units.endIndex else { return 0 }
        return UInt32(units[position])
    }

    @ObjCMethod("defaultBaselineOffsetForFont:")
    func defaultBaselineOffset(for font: NSFont?) -> CGFloat {
        (font ?? NSFont.system(size: 12)).ascender()
    }

    @ObjCMethod("numberOfGlyphs") func numberOfGlyphs() -> UInt { UInt(textStorage?.textLength ?? 0) }
    @ObjCMethod("setAllowsNonContiguousLayout:") func setAllowsNonContiguousLayout(_ value: Bool) {}
    @ObjCMethod("setBackgroundLayoutEnabled:") func setBackgroundLayoutEnabled(_ value: Bool) {}
    @ObjCMethod("setShowsInvisibleCharacters:") func setShowsInvisibleCharacters(_ value: Bool) {}
    @ObjCMethod("setShowsControlCharacters:") func setShowsControlCharacters(_ value: Bool) {}
    @ObjCMethod("setUsesFontLeading:") func setUsesFontLeading(_ value: Bool) {}
    /// The font text in `font` is shown in on screen, which is that font.
    @ObjCMethod("substituteFontForFont:") func substituteFont(for font: NSFont?) -> NSFont? { font }
    @ObjCMethod("defaultLineHeightForFont:") func defaultLineHeight(for font: NSFont?) -> CGFloat { Text.lineHeight(font ?? NSFont.system(size: 12)) }
    @ObjCMethod("glyphRangeForTextContainer:") func glyphRange(for container: NSTextContainer?) -> NSRange { NSRange(location: 0, length: numberOfGlyphs()) }

    // MARK: Geometry
    //
    // A glyph is a UTF-16 unit of the text. Rectangles are in the container's
    // coordinates: the view's, less its text container's origin.

    private var view: NSTextView? { containers.first?.textView }

    private static func store(_ range: NSRange, _ pointer: UnsafeMutableRawPointer?) {
        pointer?.storeBytes(of: range, as: NSRange.self)
    }

    /// A layout manager can measure text with a container and no text view.
    private func detachedFragments(in container: NSTextContainer) -> [NSTextView.Fragment] {
        guard let textStorage else { return [] }
        let font = NSFont.system(size: 12)
        let (runs, paragraph) = Text.runs(textStorage.keepsOwnText ? textStorage.contents : textStorage,
                                        font: font, color: NSColor.textColor())
        var style = TextStyle()
        Text.style(paragraph, into: &style)
        let padding = container.lineFragmentPadding
        return NSTextView.makeFragments(runs: runs, style: style, text: textStorage.string,
                                        width: max(1, container.size.width - 2 * padding),
                                        origin: CGPoint(x: padding, y: 0), minimumHeight: Text.lineHeight(font))
    }

    private func layoutFragment(at index: UInt, effectiveRange: UnsafeMutableRawPointer?) -> CGRect {
        guard let offset = Int(exactly: index) else { return .zero }
        let fragment: NSTextView.Fragment?
        if let view {
            fragment = view.fragment(containing: offset)
        } else if let container = containers.first {
            fragment = detachedFragments(in: container).last { $0.range.contains(offset) }
        } else {
            fragment = nil
        }
        if let fragment, fragment.range.contains(offset) {
            NSLayoutManager.store(NSRange(location: UInt(fragment.range.lowerBound), length: UInt(fragment.range.count)), effectiveRange)
            return toContainer(fragment.rect)
        }
        let length: UInt = index < numberOfGlyphs() ? 1 : 0
        NSLayoutManager.store(NSRange(location: index, length: length), effectiveRange)
        return .zero
    }

    private func toContainer(_ rect: CGRect) -> CGRect {
        guard let view else { return rect }
        return CGRect(x: rect.minX - view.textContainerInset.width, y: rect.minY - view.textContainerInset.height, width: rect.width, height: rect.height)
    }

    @ObjCMethod("glyphRangeForBoundingRect:inTextContainer:")
    func glyphRange(forBoundingRect rect: CGRect, in container: NSTextContainer?) -> NSRange {
        guard let view else { return NSRange(location: 0, length: 0) }
        let seen = view.fragments.filter { toContainer($0.rect).maxY >= rect.minY && toContainer($0.rect).minY <= rect.maxY }
        guard let first = seen.first, let last = seen.last else { return NSRange(location: 0, length: 0) }
        return NSRange(location: UInt(first.range.lowerBound), length: UInt(last.range.upperBound - first.range.lowerBound))
    }

    @ObjCMethod("glyphRangeForBoundingRectWithoutAdditionalLayout:inTextContainer:")
    func glyphRangeWithoutLayout(forBoundingRect rect: CGRect, in container: NSTextContainer?) -> NSRange { glyphRange(forBoundingRect: rect, in: container) }

    @ObjCMethod("characterRangeForGlyphRange:actualGlyphRange:")
    func characterRange(forGlyphRange range: NSRange, actual: UnsafeMutableRawPointer?) -> NSRange {
        NSLayoutManager.store(range, actual)
        return range
    }

    @ObjCMethod("glyphRangeForCharacterRange:actualCharacterRange:")
    func glyphRange(forCharacterRange range: NSRange, actual: UnsafeMutableRawPointer?) -> NSRange {
        NSLayoutManager.store(range, actual)
        return range
    }

    @ObjCMethod("characterIndexForGlyphAtIndex:") func characterIndex(forGlyphAt index: UInt) -> UInt { index }
    /// All the text is laid out, always: the first character and glyph
    /// that aren't are past the last.
    @ObjCMethod("getFirstUnlaidCharacterIndex:glyphIndex:")
    func getFirstUnlaid(characterIndex: UnsafeMutablePointer<UInt>?, glyphIndex: UnsafeMutablePointer<UInt>?) {
        characterIndex?.pointee = numberOfGlyphs()
        glyphIndex?.pointee = numberOfGlyphs()
    }
    @ObjCMethod("firstUnlaidCharacterIndex") func firstUnlaidCharacterIndex() -> UInt { numberOfGlyphs() }
    @ObjCMethod("firstUnlaidGlyphIndex") func firstUnlaidGlyphIndex() -> UInt { numberOfGlyphs() }
    // This layout maps UTF-16 units directly to glyph positions. It adds
    // neither elastic spacing glyphs nor a separate bidi embedding level.
    @ObjCMethod("intAttribute:forGlyphAtIndex:")
    func glyphAttribute(_ attribute: Int, at index: UInt) -> Int { 0 }
    @ObjCMethod("glyphIndexForCharacterAtIndex:") func glyphIndex(forCharacterAt index: UInt) -> UInt { index }

    @ObjCMethod("boundingRectForGlyphRange:inTextContainer:")
    func boundingRect(forGlyphRange range: NSRange, in container: NSTextContainer?) -> CGRect {
        view.map { toContainer($0.rect(forCharacters: Int(range.location)..<Int(range.location + range.length))) } ?? .zero
    }

    @ObjCMethod("lineFragmentRectForGlyphAtIndex:effectiveRange:")
    func lineFragmentRect(forGlyphAt index: UInt, effectiveRange: UnsafeMutableRawPointer?) -> CGRect {
        var rect = layoutFragment(at: index, effectiveRange: effectiveRange)
        guard rect.height > 0 else { return rect }
        rect.origin.x = 0
        rect.size.width = view.map { $0.bounds.width - 2 * $0.textContainerInset.width } ?? containers.first?.size.width ?? 0
        return rect
    }

    @ObjCMethod("lineFragmentUsedRectForGlyphAtIndex:effectiveRange:")
    func lineFragmentUsedRect(forGlyphAt index: UInt, effectiveRange: UnsafeMutableRawPointer?) -> CGRect {
        layoutFragment(at: index, effectiveRange: effectiveRange)
    }

    @ObjCMethod("locationForGlyphAtIndex:")
    func location(forGlyphAt index: UInt) -> CGPoint {
        var effective = NSRange(location: 0, length: 0)
        _ = layoutFragment(at: index, effectiveRange: &effective)
        guard effective.length > 0, let fragment = fragments(in: effective).first else { return .zero }
        if let set = fragment.line.set { return CGPoint(x: CGFloat(set.caret(at: Int(index))), y: fragment.line.ascent) }
        var units = Int(index - effective.location)
        var x: CGFloat = 0
        for piece in fragment.line.pieces where units > 0 {
            let text = Array(piece.run.text.utf16)
            if units < text.count {
                x += Text.width(String(decoding: text.prefix(units), as: UTF16.self), font: piece.run.font)
                break
            }
            x += piece.width
            units -= text.count
        }
        return CGPoint(x: x, y: fragment.line.ascent)
    }

    private func fragments(in range: NSRange) -> [NSTextView.Fragment] {
        let all = view?.fragments ?? containers.first.map(detachedFragments(in:)) ?? []
        let upper = range.location.addingReportingOverflow(range.length)
        let end = upper.overflow ? UInt.max : upper.partialValue
        return all.filter { UInt($0.range.lowerBound) < end && UInt($0.range.upperBound) > range.location }
    }

    @ObjCMethod("drawBackgroundForGlyphRange:atPoint:")
    func drawBackground(for range: NSRange, at point: CGPoint) {
        guard let context = NSGraphicsContext.currentCG else { return }
        for fragment in fragments(in: range) {
            let rect = toContainer(fragment.rect)
            var x = point.x + rect.minX
            for piece in fragment.line.pieces {
                if let color = piece.run.background {
                    CG.setFill(context, color)
                    CG.fillRect(context, CGRect(x: x, y: point.y + rect.minY, width: piece.width, height: rect.height))
                }
                x += piece.width
            }
        }
    }

    @ObjCMethod("drawGlyphsForGlyphRange:atPoint:")
    func drawGlyphs(for range: NSRange, at point: CGPoint) {
        for fragment in fragments(in: range) {
            let rect = toContainer(fragment.rect)
            var line = fragment.line
            for index in line.pieces.indices { line.pieces[index].run.background = nil }
            Text.draw([line], in: CGRect(x: point.x + rect.minX, y: point.y + rect.minY,
                                         width: rect.width, height: rect.height))
        }
    }

    /// The glyph under a point in the container (glyphs are characters here),
    /// and how far through it the point is. Xcode's editor gutter finds the
    /// lines it shows numbers for so.
    @ObjCMethod("glyphIndexForPoint:inTextContainer:fractionOfDistanceThroughGlyph:")
    func glyphIndex(for point: CGPoint, in container: NSTextContainer?, fraction: UnsafeMutablePointer<CGFloat>?) -> UInt {
        fraction?.pointee = 0
        guard let view else { return 0 }
        let inView = CGPoint(x: point.x + view.textContainerInset.width, y: point.y + view.textContainerInset.height)
        let length = view.string.utf16.count
        return UInt(max(0, min(view.characterIndex(at: inView), max(0, length - 1))))
    }
    @ObjCMethod("glyphIndexForPoint:inTextContainer:")
    func glyphIndex(for point: CGPoint, in container: NSTextContainer?) -> UInt { glyphIndex(for: point, in: container, fraction: nil) }

    /// The line after text ending in a line break: none is laid out apart here.
    @ObjCMethod("extraLineFragmentTextContainer") func extraLineFragmentTextContainer() -> NSTextContainer? { nil }
    @ObjCMethod("extraLineFragmentRect") func extraLineFragmentRect() -> CGRect { .zero }
    @ObjCMethod("extraLineFragmentUsedRect") func extraLineFragmentUsedRect() -> CGRect { .zero }

    @ObjCMethod("invalidateDisplayForCharacterRange:") func invalidateDisplay(forCharacterRange range: NSRange) { view?.setNeedsDisplay(true) }
    @ObjCMethod("invalidateLayoutForCharacterRange:actualCharacterRange:")
    func invalidateLayout(forCharacterRange range: NSRange, actual: UnsafeMutableRawPointer?) { view?.textChanged() }
}

/// NSTypesetter: the object a layout manager lays lines out with, which
/// programs subclass (Xcode's editor does) and give their layout manager.
/// Text views here lay out their own text, so a typesetter keeps the
/// settings it is given for the program to read back.
@ObjCClass("NSTypesetter")
open class NSTypesetter: NSObject {
    /// NSTypesetterLatestBehavior.
    static let latestBehavior = -1

    var behavior = NSTypesetter.latestBehavior
    var padding: CGFloat = 0
    var fontLeading = true
    var hyphenation: Float = 0
    var bidiProcessing = true

    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCClassMethod("sharedSystemTypesetter") static func sharedSystemTypesetter() -> NSObject { NSATSTypesetter.sharedTypesetter() }
    @ObjCClassMethod("sharedSystemTypesetterForBehavior:") static func sharedSystemTypesetter(forBehavior behavior: Int) -> NSObject {
        NSATSTypesetter.sharedTypesetter()
    }
    @ObjCClassMethod("defaultTypesetterBehavior") static func defaultTypesetterBehavior() -> Int { latestBehavior }

    @ObjCMethod("typesetterBehavior") func typesetterBehavior() -> Int { behavior }
    @ObjCMethod("setTypesetterBehavior:") func setTypesetterBehavior(_ value: Int) { behavior = value }
    @ObjCMethod("lineFragmentPadding") func lineFragmentPadding() -> CGFloat { padding }
    @ObjCMethod("setLineFragmentPadding:") func setLineFragmentPadding(_ value: CGFloat) { padding = value }
    @ObjCMethod("usesFontLeading") func usesFontLeading() -> Bool { fontLeading }
    @ObjCMethod("setUsesFontLeading:") func setUsesFontLeading(_ value: Bool) { fontLeading = value }
    @ObjCMethod("hyphenationFactor") func hyphenationFactor() -> Float { hyphenation }
    @ObjCMethod("setHyphenationFactor:") func setHyphenationFactor(_ value: Float) { hyphenation = value }
    @ObjCMethod("bidiProcessingEnabled") func bidiProcessingEnabled() -> Bool { bidiProcessing }
    @ObjCMethod("setBidiProcessingEnabled:") func setBidiProcessingEnabled(_ value: Bool) { bidiProcessing = value }
}

/// NSATSTypesetter: the system's concrete typesetter.
@ObjCClass("NSATSTypesetter")
open class NSATSTypesetter: NSTypesetter {
    nonisolated(unsafe) private static var shared: NSATSTypesetter?

    @ObjCMethod("init")
    public required init() { super.init() }

    @ObjCClassMethod("sharedTypesetter")
    static func sharedTypesetter() -> NSObject {
        if let shared { return shared }
        let typesetter = NSATSTypesetter()
        shared = typesetter
        return typesetter
    }
}

@ObjCClass("NSTextContainer")
open class NSTextContainer: NSObject {
    @ObjCMethod("layoutOrientation") final func layoutOrientation() -> Int { textView?.layoutOrientation() ?? 0 }
    weak var modernManager: NSTextLayoutManager?
    @ObjCMethod("textLayoutManager") func textLayoutManager() -> NSTextLayoutManager? { modernManager }
    var size = CGSize(width: 10_000_000, height: 10_000_000)
    var lineFragmentPadding: CGFloat = 5
    var widthTracksTextView = true
    var heightTracksTextView = false
    /// Not retained.
    var textViewObject: UnsafeMutableRawPointer?
    /// Not retained.
    var layoutManagerObject: UnsafeMutableRawPointer?

    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCMethod("initWithSize:")
    public required init(size: CGSize) {
        super.init()
        self.size = size
    }

    @ObjCMethod("initWithContainerSize:")
    public required init(containerSize: CGSize) {
        super.init()
        size = containerSize
    }

    @ObjCMethod("initWithCoder:")
    public required init(coder: NSObject?) {
        super.init()
        guard let coder else { return }
        let decoded = Coder(coder: coder)
        if decoded.has("NSWidth") { size.width = decoded.double("NSWidth") }
        textViewObject = decoded.object("NSTextView")?.objcObject
        layoutManagerObject = decoded.object("NSLayoutManager")?.objcObject
        let flags = decoded.integer("NSTCFlags")
        widthTracksTextView = flags & 1 != 0
        heightTracksTextView = flags & 2 != 0
    }

    var textView: NSTextView? { textViewObject.map { NSTextView.objCInstance($0, ownership: .retain) } }
    var layoutManager: NSLayoutManager? { layoutManagerObject.map { NSLayoutManager.objCInstance($0, ownership: .retain) } }

    @ObjCMethod("size") func containerSize() -> CGSize { size }
    @ObjCMethod("setSize:") func setSize(_ value: CGSize) { size = value; textView?.textChanged() }
    @ObjCMethod("containerSize") func legacyContainerSize() -> CGSize { size }
    @ObjCMethod("setContainerSize:") func setContainerSize(_ value: CGSize) { setSize(value) }
    @ObjCMethod("lineFragmentPadding") func containerLineFragmentPadding() -> CGFloat { lineFragmentPadding }
    @ObjCMethod("setLineFragmentPadding:") func setLineFragmentPadding(_ value: CGFloat) { lineFragmentPadding = value }
    @ObjCMethod("widthTracksTextView") func containerWidthTracksTextView() -> Bool { widthTracksTextView }
    @ObjCMethod("setWidthTracksTextView:") func setWidthTracksTextView(_ value: Bool) {
        widthTracksTextView = value
        if value { textView?.updateContainerWidth() }
    }
    @ObjCMethod("heightTracksTextView") func containerHeightTracksTextView() -> Bool { heightTracksTextView }
    @ObjCMethod("setHeightTracksTextView:") func setHeightTracksTextView(_ value: Bool) { heightTracksTextView = value }
    @ObjCMethod("textView") func containerTextView() -> NSTextView? { textView }
    @ObjCMethod("setTextView:") func setTextView(_ view: NSTextView?) { textViewObject = view?.objcObject }
    @ObjCMethod("layoutManager") func containerLayoutManager() -> NSLayoutManager? { layoutManager }
    /// The new layout manager takes the old one's containers and storage,
    /// and their text views use it.
    @ObjCMethod("replaceLayoutManager:")
    func replaceLayoutManager(_ value: NSLayoutManager?) {
        guard let value, let old = layoutManager, old !== value else {
            layoutManagerObject = value?.objcObject
            return
        }
        let moved = old.containers
        old.containers.removeAll()
        for container in moved {
            value.addTextContainer(container)
            container.textView?.manager = value
        }
        if let storage = old.textStorage { Send.void(storage.objcObject, "addLayoutManager:", value.objcObject) }
    }
    @ObjCMethod("setMaximumNumberOfLines:") func setMaximumNumberOfLines(_ value: Int) {}
    @ObjCMethod("setLineBreakMode:") func setLineBreakMode(_ value: Int) {}
}

/// What a nib's text views share: their colors and flags.
@ObjCClass("NSTextViewSharedData")
open class NSTextViewSharedData: NSObject {
    var backgroundColor: NSColor?
    var insertionColor: NSColor?
    var flags = 0
    var defaultParagraphStyle: NSObject?

    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCMethod("initWithCoder:")
    public required init(coder: NSObject?) {
        super.init()
        guard let coder else { return }
        let decoded = Coder(coder: coder)
        backgroundColor = decoded.object("NSBackgroundColor")?.as(NSColor.self)
        insertionColor = decoded.object("NSInsertionColor")?.as(NSColor.self)
        flags = decoded.integer("NSFlags")
        defaultParagraphStyle = decoded.object("NSDefaultParagraphStyle")
    }
}

/// NSText: text's settings, which NSTextView adds to.
@ObjCClass("NSText")
open class NSText: NSView {
    /// AppKit supplies a concrete text view when a program allocates
    /// NSText directly. Keep the requested class for custom subclasses.
    @ObjCClassMethod("allocWithZone:")
    static func allocateText(_ cls: ObjCClass, zone: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
        let concrete = cls == NSText.objCClass ? NSTextView.objCClass : cls
        guard let create = Symbols.symbol("/usr/lib/libobjc.A.dylib", "_class_createInstance") else { return nil }
        typealias Create = @convention(c) (UnsafeMutableRawPointer, Int) -> UnsafeMutableRawPointer?
        return unsafeBitCast(create, to: Create.self)(concrete.pointer, 0)
    }

    var editable = true
    var selectable = true
    var richText = true
    var drawsBackground = true
    var backgroundColor: NSColor = NSColor.textBackgroundColor()
    var textColor: NSColor?
    var font: NSFont?
    var alignment = 4
    var writingDirection = -1
    var writingToolsMode = 0
    var writingToolsOptions: UInt = 0
    var verticallyResizable = true
    var horizontallyResizable = false
    var minSize = CGSize.zero
    var maxSize = CGSize(width: 10_000_000, height: 10_000_000)
    /// Not retained.
    var delegateObject: UnsafeMutableRawPointer?
    var fieldEditor = false
    var editing = false
}

@ObjCClass("NSTextView")
open class NSTextView: NSText {
    /// Display invalidation already defers layout until drawing.
    @ObjCMethod("setNeedsDisplayInRect:avoidAdditionalLayout:")
    func setNeedsDisplay(in rect: CGRect, avoidAdditionalLayout: Bool) {
        setNeedsDisplay(in: rect)
    }

    /// The automatic substitution, spelling and the like switches set, by name.
    var switches: [String: Bool] = [:]
    private var textContentType: String?
    @ObjCMethod("contentType") func contentType() -> String? { textContentType }
    @ObjCMethod("setContentType:") func setContentType(_ value: String?) { textContentType = value }
    var checkingTypes: UInt64 = 0
    /// The storage the view made or was made with, kept alive here.
    var ownStorage: NSTextStorage?
    /// The text: the layout manager's storage, which a program may replace
    /// (Xcode gives its editor's its own).
    var storage: NSTextStorage? {
        get { manager?.textStorage ?? ownStorage }
        set { ownStorage = newValue }
    }
    var container: NSTextContainer?
    var manager: NSLayoutManager?
    var textContainerInset = CGSize.zero
    var selectedRange = NSRange(location: 0, length: 0)
    var insertionPointColor: NSColor?
    var allowsUndo = false
    var acceptsGlyphInfo = false
    var allowsDocumentBackgroundColorChange = false
    var importsGraphics = false
    var usesFindBar = false
    var usesFindPanel = false
    /// Where a selection being extended started.
    var selectionAnchor = 0
    var typingAttributesObject: NSObject?
    var defaultParagraphStyleObject: NSObject?
    var selectedTextAttributesObject: NSObject?
    var linkTextAttributesObject: NSObject?
    var cachedFragments: [Fragment]?

    /// A line of the laid-out text: the characters it holds, with what ends
    /// it, and where it is in the view.
    struct Fragment {
        var range: Range<Int>
        var rect: CGRect
        var line: Text.Line
    }

    public required init() {
        super.init()
        setUpText(size: frame.size)
    }

    @ObjCMethod("initWithFrame:")
    public required init(frame: CGRect) {
        super.init(frame: frame)
        setUpText(size: frame.size)
    }

    private var heldForSuperview = false

    override func attachedToSuperview() {
        guard heldForSuperview else { return }
        heldForSuperview = false
        ObjCRuntime.release(objcObject)
    }

    /// The container's layout manager is the view's, with a storage until
    /// the program gives it its own (Xcode's editor adds its document's
    /// storage to the layout manager it made the view with).
    @ObjCMethod("initWithFrame:textContainer:")
    public required init(frame: CGRect, textContainer: NSTextContainer?) {
        super.init(frame: frame)
        if let textContainer {
            container = textContainer
            manager = textContainer.layoutManager
            storage = manager?.textStorage
            textContainer.textViewObject = objcObject
            // On macOS the text system holds the view, and Xcode 2's editor
            // releases it before putting it in a scroll view. Here the view
            // holds the text system, so the hold lasts only until then.
            _ = ObjCRuntime.retain(objcObject)
            heldForSuperview = true
        }
        if let manager, storage == nil {
            let made = NSTextStorage()
            made.addLayoutManager(manager)
            storage = made
        }
        if storage == nil { setUpText(size: frame.size) }
    }

    /// A nib's text view: its container, the container's layout manager and
    /// the text storage, and its shared data's settings ("NSTVFlags":
    /// horizontally resizable 0x1, vertically 0x2... the editability in the
    /// shared data's "NSFlags": editable 0x2, selectable 0x1, rich 0x4).
    @ObjCMethod("initWithCoder:")
    public required init(coder: NSObject?) {
        super.init(coder: coder)
        guard let coder else { return }
        let decoded = Coder(coder: coder)
        container = decoded.object("NSTextContainer")?.as(NSTextContainer.self)
        container?.textViewObject = objcObject
        manager = container?.layoutManager
        storage = manager?.textStorage
        if decoded.has("NSMaxSize") { maxSize = decoded.size("NSMaxSize") }
        textColor = decoded.object("NSTextViewTextColor")?.as(NSColor.self)
        delegateObject = decoded.object("NSDelegate")?.objcObject
        let flags = decoded.integer("NSTVFlags")
        horizontallyResizable = flags & 1 != 0
        verticallyResizable = flags & 2 != 0
        if let shared = decoded.object("NSSharedData")?.as(NSTextViewSharedData.self) {
            backgroundColor = shared.backgroundColor ?? backgroundColor
            insertionPointColor = shared.insertionColor
            editable = shared.flags & 2 != 0
            selectable = shared.flags & 1 != 0
            richText = shared.flags & 4 != 0
            allowsUndo = shared.flags & 0x400 != 0
            drawsBackground = shared.flags & 0x800 != 0 || shared.backgroundColor != nil
        }
        if storage == nil { setUpText(size: frame.size) }
    }

    private func setUpText(size: CGSize) {
        let storage = NSTextStorage()
        let manager = NSLayoutManager()
        let container = NSTextContainer(size: CGSize(width: size.width, height: 10_000_000))
        storage.addLayoutManager(manager)
        manager.addTextContainer(container)
        container.textViewObject = objcObject
        (self.storage, self.manager, self.container) = (storage, manager, container)
    }

    @ObjCClassMethod("_textHighlightMenuItems")
    static func textHighlightMenuItems() -> NSObject { NSMutableArray.of([]) }

    @ObjCMethod("textLayoutManager") func textLayoutManager() -> NSTextLayoutManager? { container?.modernManager }
    @ObjCMethod("textContentStorage") func textContentStorage() -> NSTextContentStorage? { container?.modernManager?.content }

    @ObjCClassMethod("scrollableTextView")
    static func scrollableTextView() -> NSScrollView {
        let scroll = NSScrollView(frame: CGRect(x: 0, y: 0, width: 400, height: 300))
        scroll.setHasVerticalScroller(true)
        let text = NSTextView(frame: CGRect(x: 0, y: 0, width: 400, height: 300))
        text.autoresizingMask = 2
        scroll.setDocumentView(text)
        return scroll
    }

    var string: String { storage?.string ?? "" }

    // MARK: Text

    @ObjCMethod("string") func textString() -> String { string }
    @ObjCMethod("setString:")
    func setString(_ value: String?) {
        guard let storage else { return }
        if storage.keepsOwnText {
            storage.contents = NSTextStorage.makeContents(value)
        } else {
            storage.replaceText(in: NSRange(location: 0, length: UInt(storage.textLength)), with: value ?? "")
        }
        applyFont(effectiveFont, to: NSRange(location: 0, length: UInt(storage.textLength)))
        textChanged()
    }

    /// Text in a text view always has a font, as AppKit's storage fixes it,
    /// and apps read it back from the attributes.
    private func applyFont(_ font: NSFont, to range: NSRange) { apply("NSFont", font, to: range) }

    private func apply(_ name: String, _ value: NSObject, to range: NSRange) {
        guard range.length > 0, let storage, range.location + range.length <= UInt(storage.textLength) else { return }
        let target = storage.keepsOwnText ? storage.contents.objcObject : storage.objcObject
        typealias Add = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, NSRange) -> Void
        let key = NSObject(objCReturnValue: name.objCReturnValue()).objcObject
        unsafeBitCast(ObjCRuntime.msgSend, to: Add.self)(target, ObjCRuntime.selector("addAttribute:value:range:"), key, value.objcObject, range)
    }

    @ObjCMethod("setAlignment:range:")
    final func setAlignment(_ value: Int, range: NSRange) {
        guard let storage, range.length > 0, range.location <= UInt(storage.textLength),
              range.length <= UInt(storage.textLength) - range.location else { return }
        NSAttributedString.applyAlignment(value, range: range, to: storage.objcObject)
        cachedFragments = nil
        setNeedsDisplay(true)
    }

    @ObjCMethod("setFont:range:")
    func setFont(_ font: NSFont?, range: NSRange) {
        guard let font else { return }
        apply("NSFont", font, to: range)
        setNeedsDisplay(true)
    }

    @ObjCMethod("setTextColor:range:")
    func setTextColor(_ color: NSColor?, range: NSRange) {
        guard let color else { return }
        apply("NSColor", color, to: range)
        setNeedsDisplay(true)
    }

    private var typingFont: NSFont {
        typingAttributesObject?.as(NSDictionary.self)?.object(forKey: "NSFont")?.as(NSFont.self) ?? effectiveFont
    }
    @ObjCMethod("textStorage") func textStorage() -> NSTextStorage? { storage }
    /// NSTextInputClient's whole text, which AppKit answers with the text
    /// storage itself: MacDown's editor reads it as each key is typed.
    @ObjCMethod("attributedString") func attributedString() -> NSTextStorage? { storage }
    @ObjCMethod("layoutManager") func layoutManager() -> NSLayoutManager? { manager }
    @ObjCMethod("textContainer") func textContainer() -> NSTextContainer? { container }
    @ObjCMethod("setTextContainer:")
    func setTextContainer(_ value: NSTextContainer?) {
        container = value
        value?.textViewObject = objcObject
        manager = value?.layoutManager
        storage = manager?.textStorage ?? storage
        textChanged()
    }
    @ObjCMethod("replaceTextContainer:") func replaceTextContainer(_ value: NSTextContainer?) { setTextContainer(value) }
    @ObjCMethod("textContainerInset") func viewTextContainerInset() -> CGSize { textContainerInset }
    @ObjCMethod("setTextContainerInset:") func setTextContainerInset(_ value: CGSize) {
        textContainerInset = value
        updateContainerWidth()
        textChanged()
    }
    @ObjCMethod("textContainerOrigin") func textContainerOrigin() -> CGPoint { CGPoint(x: textContainerInset.width, y: textContainerInset.height) }
    @ObjCMethod("insertText:")
    func insertText(_ value: NSObject?) {
        guard let value else { return }
        insert(value, replacing: selectedRange)
    }
    @ObjCMethod("insertText:replacementRange:")
    func insertText(_ value: NSObject?, replacementRange: NSRange) {
        guard let value else { return }
        insert(value, replacing: replacementRange.location == UInt(Int.max) ? selectedRange : replacementRange)
    }

    /// Replaces a range as typing does, asking first and telling after,
    /// leaving the insertion point after the new text.
    private func insert(_ value: NSObject, replacing range: NSRange) {
        guard let storage else { return }
        let isString = value.responds(to: "UTF8String")
        let text = isString ? value.stringValue : Send.object(value.objcObject, "string").map { NSObject($0).stringValue } ?? ""
        typealias Ask = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, NSRange, UnsafeMutableRawPointer?) -> Bool
        let ask = unsafeBitCast(ObjCRuntime.msgSend, to: Ask.self)
        let replacement = NSObject(objCReturnValue: text.objCReturnValue())
        guard ask(objcObject, ObjCRuntime.selector("shouldChangeTextInRange:replacementString:"), range, replacement.objcObject) else { return }
        registerTextUndo(replacing: range, newLength: UInt(text.utf16.count))
        if isString {
            let attributes = inspector?.attributesForInsertion()
            storage.replaceText(in: range, with: text)
            let inserted = NSRange(location: range.location, length: UInt(text.utf16.count))
            if let attributes, inserted.length > 0 {
                // Replacing the full attribute set also clears a preceding
                // foreground or highlight when the user picks No Color.
                storage.setAttributes(attributes, range: inserted)
            } else {
                applyFont(typingFont, to: inserted)
            }
        } else {
            typealias Replace = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, NSRange, UnsafeMutableRawPointer?) -> Void
            unsafeBitCast(ObjCRuntime.msgSend, to: Replace.self)(storage.objcObject, ObjCRuntime.selector("replaceCharactersInRange:withAttributedString:"),
                                                                 range, value.objcObject)
        }
        // A storage subclass that processes its edits its own way may not
        // reach the layout manager, so the lines are laid out again here.
        textChanged()
        moveInsertionPoint(to: Int(range.location) + text.utf16.count)
        Send.void(objcObject, "didChangeText")
    }

    // Keep the affected run, including its attributes, and the selection
    // before the edit. During undo the same registration builds the redo.
    private func registerTextUndo(replacing range: NSRange, newLength: UInt) {
        guard allowsUndo, let storage, range.length != 0 || newLength != 0,
              let manager = Send.object(objcObject, "undoManager"),
              Send.bool(manager, "isUndoRegistrationEnabled"),
              let previous = storage.attributedSubstring(from: range) else { return }
        let edit = NSMutableArray.empty()
        let inserted = NSRange(location: range.location, length: newLength)
        Send.void(edit.objcObject, "addObject:", previous)
        Send.void(edit.objcObject, "addObject:", boxedRange(inserted))
        Send.void(edit.objcObject, "addObject:", boxedRange(selectedRange))
        typealias Register = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafeMutableRawPointer,
                                              UnsafeRawPointer, UnsafeMutableRawPointer) -> Void
        unsafeBitCast(ObjCRuntime.msgSend, to: Register.self)(manager, ObjCRuntime.selector("registerUndoWithTarget:selector:object:"),
                                                              objcObject, ObjCRuntime.selector("_perryUndoTextEdit:"), edit.objcObject)
    }

    @ObjCMethod("_perryUndoTextEdit:")
    func undoTextEdit(_ edit: NSObject?) {
        guard let storage, let parts = edit?.as(NSArray.self)?.elements, parts.count == 3 else { return }
        let range = unboxedRange(parts[1].objcObject)
        let length = UInt(storage.textLength)
        guard range.location <= length, range.length <= length - range.location else { return }
        registerTextUndo(replacing: range, newLength: UInt(Send.integer(parts[0].objcObject, "length")))
        storage.replaceCharacters(in: range, withAttributedString: parts[0])
        textChanged()
        setSelectedRange(unboxedRange(parts[2].objcObject))
        Send.void(objcObject, "didChangeText")
    }

    @ObjCMethod("replaceCharactersInRange:withString:")
    func replaceCharacters(in range: NSRange, with text: String?) {
        storage?.replaceText(in: range, with: text ?? "")
        textChanged()
    }

    // A program can load a document into a read-only text view. Decode
    // first so an unreadable file leaves both text and selection intact.
    @ObjCMethod("readRTFDFromFile:")
    func readRTFD(fromFile path: String?) -> Bool {
        guard let path, let storage, let value = NSAttributedString.readRichTextFile(path) else { return false }
        storage.setAttributedString(value)
        textChanged()
        setSelectedRange(NSRange(location: 0, length: 0))
        return true
    }

    @ObjCMethod("replaceCharactersInRange:withRTF:")
    func replaceCharacters(in range: NSRange, withRTF data: NSObject?) {
        guard let data, let storage, let cls = Classes.named("NSAttributedString") else { return }
        typealias Allocate = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer) -> UnsafeMutableRawPointer?
        let allocate = unsafeBitCast(ObjCRuntime.msgSend, to: Allocate.self)
        guard let allocated = allocate(cls.pointer, ObjCRuntime.selector("alloc")) else { return }
        typealias Initialize = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafeMutableRawPointer, UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer?
        guard let attributed = unsafeBitCast(ObjCRuntime.msgSend, to: Initialize.self)(
            allocated, ObjCRuntime.selector("initWithRTF:documentAttributes:"), data.objcObject, nil
        ) else { return }
        let string = NSObject(objcObject: attributed, ownership: .adopt)
        storage.replaceCharacters(in: range, withAttributedString: string)
        textChanged()
    }

    @ObjCMethod("didChangeText")
    func didChangeText() {
        let notification = NSNotification.make(name: Constants.NSTextDidChangeNotification, object: self)
        if Send.responds(delegateObject, "textDidChange:") { Send.void(delegateObject, "textDidChange:", notification.objcObject) }
        NSNotificationCenter.defaultCenter().post(notification)
    }
    @ObjCMethod("shouldChangeTextInRange:replacementString:")
    func shouldChangeText(in range: NSRange, replacementString: String?) -> Bool {
        guard editable else { return false }
        guard Send.responds(delegateObject, "textView:shouldChangeTextInRange:replacementString:") else { return true }
        typealias Ask = @convention(c) (UnsafeMutableRawPointer?, UnsafeRawPointer, UnsafeMutableRawPointer, NSRange, UnsafeMutableRawPointer?) -> Bool
        let replacement = replacementString.map { NSObject(objCReturnValue: $0.objCReturnValue()).objcObject }
        return unsafeBitCast(ObjCRuntime.msgSend, to: Ask.self)(delegateObject, ObjCRuntime.selector("textView:shouldChangeTextInRange:replacementString:"),
                                                                objcObject, range, replacement)
    }
    @ObjCMethod("selectedRange") func viewSelectedRange() -> NSRange { selectedRange }
    @ObjCMethod("setSelectedRange:")
    func setSelectedRange(_ range: NSRange) {
        let length = UInt(storage?.textLength ?? 0)
        let location = min(range.location, length)
        selectedRange = NSRange(location: location, length: min(range.length, length - location))
        selectionAnchor = Int(selectedRange.location)
        selectionChanged()
    }
    @ObjCMethod("setSelectedRange:affinity:stillSelecting:")
    func setSelectedRange(_ range: NSRange, affinity: UInt, stillSelecting: Bool) { setSelectedRange(range) }
    private func boxedRange(_ range: NSRange) -> UnsafeMutableRawPointer? {
        typealias Make = @convention(c) (UnsafeMutableRawPointer?, UnsafeRawPointer, NSRange) -> UnsafeMutableRawPointer?
        return unsafeBitCast(ObjCRuntime.msgSend, to: Make.self)(Classes.named("NSValue")?.pointer, ObjCRuntime.selector("valueWithRange:"), range)
    }
    private func unboxedRange(_ value: UnsafeMutableRawPointer) -> NSRange {
        typealias Read = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer) -> NSRange
        return unsafeBitCast(ObjCRuntime.msgSend, to: Read.self)(value, ObjCRuntime.selector("rangeValue"))
    }
    @ObjCMethod("selectedRanges")
    func selectedRanges() -> NSObject {
        let value = boxedRange(selectedRange)
        let array = NSMutableArray.empty()
        Send.void(array.objcObject, "addObject:", value)
        return array
    }
    @ObjCMethod("setSelectedRanges:")
    func setSelectedRanges(_ ranges: NSObject?) {
        guard let first = ranges.flatMap({ Send.object($0.objcObject, "firstObject") }) else { return }
        setSelectedRange(unboxedRange(first))
    }
    @ObjCMethod("scrollRangeToVisible:")
    func scrollRangeToVisible(_ range: NSRange) {
        _ = scrollRectToVisible(rect(forCharacters: Int(range.location)..<Int(range.location + range.length)))
    }
    @ObjCMethod("scrollToEndOfDocument:") func scrollToEndOfDocument(_ sender: NSObject?) { _ = scrollRectToVisible(CGRect(x: 0, y: max(0, bounds.height - 1), width: 1, height: 1)) }
    @ObjCMethod("scrollToBeginningOfDocument:") func scrollToBeginningOfDocument(_ sender: NSObject?) { _ = scrollRectToVisible(CGRect(x: 0, y: 0, width: 1, height: 1)) }
    @ObjCMethod("validateMenuItem:")
    func validateMenuItem(_ item: NSMenuItem?) -> Bool {
        guard let action = item?.action else { return false }
        switch action.name {
        case "selectAll:": return selectable && (storage?.textLength ?? 0) > 0
        case "copy:": return selectedRange.length > 0
        case "cut:", "delete:": return editable && selectedRange.length > 0
        case "paste:": return editable
        default: return Send.responds(objcObject, action.name)
        }
    }

    @ObjCMethod("selectAll:")
    func selectAll(_ sender: NSObject?) { setSelectedRange(NSRange(location: 0, length: UInt(storage?.textLength ?? 0))) }

    private var selectedText: String {
        let utf16 = Array(string.utf16)
        let start = Int(selectedRange.location)
        return String(decoding: utf16[start..<start + Int(selectedRange.length)], as: UTF16.self)
    }

    @ObjCMethod("copy:")
    func copyText(_ sender: NSObject?) {
        guard selectedRange.length > 0 else { return }
        _ = NSPasteboard.generalPasteboard().setString(selectedText, forType: Constants.NSPasteboardTypeString)
    }
    @ObjCMethod("cut:")
    func cut(_ sender: NSObject?) {
        copyText(sender)
        deleteText(sender)
    }
    @ObjCMethod("readablePasteboardTypes")
    func readablePasteboardTypes() -> NSObject {
        NSMutableArray.of([Constants.NSStringPboardType, "public.utf8-plain-text"].compactMap { $0.objCArgument().map(NSObject.init) })
    }

    @ObjCMethod("paste:")
    func paste(_ sender: NSObject?) {
        guard let text = NSPasteboard.generalPasteboard().string(forType: Constants.NSPasteboardTypeString) else { return }
        typeText(text)
    }
    @ObjCMethod("delete:")
    func deleteText(_ sender: NSObject?) { if selectedRange.length > 0 { typeText("") } }

    private func typeText(_ text: String) {
        Send.void(objcObject, "insertText:", NSObject(objCReturnValue: text.objCReturnValue()).objcObject)
    }

    private func deleteTo(_ other: Int) {
        guard selectedRange.length == 0 else { return deleteText(nil) }
        let caret = Int(selectedRange.location)
        guard other != caret else { return }
        selectedRange = NSRange(location: UInt(min(caret, other)), length: UInt(abs(other - caret)))
        typeText("")
    }

    // MARK: Moving the insertion point

    /// Sends the selection's changes to the delegate and observers.
    private func selectionChanged() {
        if Self.lastKillView === self { Self.lastKillView = nil }
        inspector?.selectionChanged()
        setNeedsDisplay(true)
        let notification = NSNotification.make(name: "NSTextViewDidChangeSelectionNotification", object: self)
        if Send.responds(delegateObject, "textViewDidChangeSelection:") { Send.void(delegateObject, "textViewDidChangeSelection:", notification.objcObject) }
        NSNotificationCenter.defaultCenter().post(notification)
    }

    private func moveInsertionPoint(to index: Int, extending: Bool = false) {
        let length = Int(storage?.textLength ?? 0)
        let target = max(0, min(length, index))
        if !extending { selectionAnchor = target }
        selectedRange = NSRange(location: UInt(min(selectionAnchor, target)), length: UInt(abs(selectionAnchor - target)))
        selectionChanged()
        scrollRangeToVisible(NSRange(location: UInt(target), length: 0))
    }

    private var movingEnd: Int {
        let start = Int(selectedRange.location)
        return selectionAnchor == start ? start + Int(selectedRange.length) : start
    }

    private func vertical(_ lines: Int) -> Int {
        let all = fragments
        guard let current = fragment(containing: movingEnd), let index = all.firstIndex(where: { $0.range == current.range }) else { return movingEnd }
        let target = index + lines
        if target < 0 { return 0 }
        if target >= all.count { return Int(storage?.textLength ?? 0) }
        return characterIndex(at: CGPoint(x: x(of: movingEnd, in: current), y: all[target].rect.midY))
    }

    private func word(from index: Int, forward: Bool) -> Int {
        // AppKit supplies UTF-16 offsets. Walk whole characters so neither
        // combining marks nor a letter's surrogate pair split a word.
        let text = string
        let units = text.utf16
        var at = units.index(units.startIndex, offsetBy: min(index, units.count))
        while at.samePosition(in: text) == nil {
            if forward { units.formIndex(before: &at) } else { units.formIndex(after: &at) }
        }
        let limit = forward ? text.endIndex : text.startIndex
        var foundWord = false
        while at != limit {
            let next = forward ? text.index(after: at) : text.index(before: at)
            let character = text[forward ? at : next]
            if character.isLetter || character.isNumber {
                foundWord = true
            } else if foundWord {
                break
            }
            at = next
        }
        return at.utf16Offset(in: text)
    }

    private var lineStart: Int { fragment(containing: movingEnd)?.range.lowerBound ?? 0 }
    private var lineEnd: Int {
        guard let line = fragment(containing: movingEnd) else { return 0 }
        return line.range.lowerBound + line.line.text.utf16.count
    }

    private func moved(left: Bool) -> Int {
        guard selectedRange.length == 0 else { return Int(selectedRange.location) + (left ? 0 : Int(selectedRange.length)) }
        return steppedOneCharacter(left: left)
    }

    private func steppedOneCharacter(left: Bool) -> Int {
        // AppKit ranges count UTF-16 units, but cursor steps follow grapheme boundaries.
        let text = string
        let units = text.utf16
        var offset = min(movingEnd, units.count)
        var index = units.index(units.startIndex, offsetBy: offset)
        let limit = left ? units.startIndex : units.endIndex
        while index != limit {
            if left { units.formIndex(before: &index) } else { units.formIndex(after: &index) }
            offset += left ? -1 : 1
            if index.samePosition(in: text) != nil { break }
        }
        return offset
    }

    @ObjCMethod("moveLeft:") func moveLeft(_ s: NSObject?) { moveInsertionPoint(to: moved(left: true)) }
    @ObjCMethod("moveRight:") func moveRight(_ s: NSObject?) { moveInsertionPoint(to: moved(left: false)) }
    @ObjCMethod("moveBackward:") func moveBackward(_ s: NSObject?) { moveLeft(s) }
    @ObjCMethod("moveForward:") func moveForward(_ s: NSObject?) { moveRight(s) }
    @ObjCMethod("moveUp:") func moveUp(_ s: NSObject?) { moveInsertionPoint(to: vertical(-1)) }
    @ObjCMethod("moveDown:") func moveDown(_ s: NSObject?) { moveInsertionPoint(to: vertical(1)) }
    @ObjCMethod("pageUp:") func pageUp(_ s: NSObject?) { moveInsertionPoint(to: vertical(-30)) }
    @ObjCMethod("pageDown:") func pageDown(_ s: NSObject?) { moveInsertionPoint(to: vertical(30)) }
    @ObjCMethod("moveWordLeft:") func moveWordLeft(_ s: NSObject?) { moveInsertionPoint(to: word(from: movingEnd, forward: false)) }
    @ObjCMethod("moveWordRight:") func moveWordRight(_ s: NSObject?) { moveInsertionPoint(to: word(from: movingEnd, forward: true)) }
    @ObjCMethod("moveToLeftEndOfLine:") func moveToLeftEndOfLine(_ s: NSObject?) { moveInsertionPoint(to: lineStart) }
    @ObjCMethod("moveToRightEndOfLine:") func moveToRightEndOfLine(_ s: NSObject?) { moveInsertionPoint(to: lineEnd) }
    @ObjCMethod("moveToBeginningOfLine:") func moveToBeginningOfLine(_ s: NSObject?) { moveInsertionPoint(to: lineStart) }
    @ObjCMethod("moveToEndOfLine:") func moveToEndOfLine(_ s: NSObject?) { moveInsertionPoint(to: lineEnd) }
    @ObjCMethod("moveToBeginningOfDocument:") func moveToBeginningOfDocument(_ s: NSObject?) { moveInsertionPoint(to: 0) }
    @ObjCMethod("moveToEndOfDocument:") func moveToEndOfDocument(_ s: NSObject?) { moveInsertionPoint(to: Int.max) }
    @ObjCMethod("moveLeftAndModifySelection:") func moveLeftExtending(_ s: NSObject?) { moveInsertionPoint(to: steppedOneCharacter(left: true), extending: true) }
    @ObjCMethod("moveRightAndModifySelection:") func moveRightExtending(_ s: NSObject?) { moveInsertionPoint(to: steppedOneCharacter(left: false), extending: true) }
    @ObjCMethod("moveBackwardAndModifySelection:") func moveBackwardExtending(_ s: NSObject?) { moveLeftExtending(s) }
    @ObjCMethod("moveForwardAndModifySelection:") func moveForwardExtending(_ s: NSObject?) { moveRightExtending(s) }
    @ObjCMethod("moveUpAndModifySelection:") func moveUpExtending(_ s: NSObject?) { moveInsertionPoint(to: vertical(-1), extending: true) }
    @ObjCMethod("moveDownAndModifySelection:") func moveDownExtending(_ s: NSObject?) { moveInsertionPoint(to: vertical(1), extending: true) }
    @ObjCMethod("moveWordLeftAndModifySelection:") func moveWordLeftExtending(_ s: NSObject?) { moveInsertionPoint(to: word(from: movingEnd, forward: false), extending: true) }
    @ObjCMethod("moveWordRightAndModifySelection:") func moveWordRightExtending(_ s: NSObject?) { moveInsertionPoint(to: word(from: movingEnd, forward: true), extending: true) }
    @ObjCMethod("moveToLeftEndOfLineAndModifySelection:") func moveToLeftEndExtending(_ s: NSObject?) { moveInsertionPoint(to: lineStart, extending: true) }
    @ObjCMethod("moveToRightEndOfLineAndModifySelection:") func moveToRightEndExtending(_ s: NSObject?) { moveInsertionPoint(to: lineEnd, extending: true) }
    @ObjCMethod("moveToBeginningOfDocumentAndModifySelection:") func moveToDocumentStartExtending(_ s: NSObject?) { moveInsertionPoint(to: 0, extending: true) }
    @ObjCMethod("moveToEndOfDocumentAndModifySelection:") func moveToDocumentEndExtending(_ s: NSObject?) { moveInsertionPoint(to: Int.max, extending: true) }

    @ObjCMethod("transpose:")
    func transpose(_ sender: NSObject?) {
        guard editable, selectedRange.length == 0, selectedRange.location > 0 else { return }
        let text = string
        let units = text.utf16
        guard selectedRange.location <= units.count else { return }
        let offset = units.index(units.startIndex, offsetBy: Int(selectedRange.location))
        guard let caret = offset.samePosition(in: text) else { return }

        // At the end of a paragraph swap the preceding pair, keeping
        // the paragraph separator in place.
        let right = caret == text.endIndex || text[caret].isNewline ? text.index(before: caret) : caret
        guard right != text.startIndex, !text[right].isNewline else { return }
        let left = text.index(before: right)
        guard !text[left].isNewline else { return }
        let start = left.utf16Offset(in: text)
        let end = text.index(after: right).utf16Offset(in: text)
        let range = NSRange(location: UInt(start), length: UInt(end - start))
        let swapped = String(text[right]) + String(text[left])
        insert(NSObject(objCReturnValue: swapped.objCReturnValue()), replacing: range)
    }

    @ObjCMethod("deleteBackward:") func deleteBackward(_ s: NSObject?) { deleteTo(steppedOneCharacter(left: true)) }
    @ObjCMethod("deleteForward:") func deleteForward(_ s: NSObject?) { deleteTo(steppedOneCharacter(left: false)) }
    @ObjCMethod("deleteWordBackward:") func deleteWordBackward(_ s: NSObject?) { deleteTo(word(from: movingEnd, forward: false)) }
    @ObjCMethod("deleteWordForward:") func deleteWordForward(_ s: NSObject?) { deleteTo(word(from: movingEnd, forward: true)) }
    @ObjCMethod("deleteToBeginningOfLine:") func deleteToBeginningOfLine(_ s: NSObject?) { deleteTo(lineStart) }
    @ObjCMethod("deleteToEndOfLine:") func deleteToEndOfLine(_ s: NSObject?) { deleteTo(lineEnd) }
    @ObjCMethod("insertNewline:") func insertNewline(_ s: NSObject?) { typeText("\n") }
    @ObjCMethod("insertTab:") func insertTab(_ s: NSObject?) { typeText("\t") }
    @ObjCMethod("insertBacktab:") func insertBacktab(_ s: NSObject?) {}
    @ObjCMethod("insertNewlineIgnoringFieldEditor:") func insertNewlineIgnoringFieldEditor(_ s: NSObject?) { typeText("\n") }
    @ObjCMethod("insertTabIgnoringFieldEditor:") func insertTabIgnoringFieldEditor(_ s: NSObject?) { typeText("\t") }
    @ObjCMethod("hasMarkedText") func hasMarkedText() -> Bool { false }
    @ObjCMethod("markedRange") func markedRange() -> NSRange { NSRange(location: UInt(Int.max), length: 0) }

    // MARK: Settings

    @ObjCMethod("isEditable") func isEditable() -> Bool { editable }
    @ObjCMethod("setEditable:") func setEditable(_ value: Bool) { editable = value }
    @ObjCMethod("isSelectable") func isSelectable() -> Bool { selectable }
    @ObjCMethod("setSelectable:") func setSelectable(_ value: Bool) { selectable = value }
    @ObjCMethod("isRichText") func isRichText() -> Bool { richText }
    @ObjCMethod("setRichText:") func setRichText(_ value: Bool) {
        richText = value
        if !value { importsGraphics = false }
        if usesInspectorBar() { enclosingScrollView()?.as(NSScrollView.self)?.tile() }
    }
    @ObjCMethod("drawsBackground") func textDrawsBackground() -> Bool { drawsBackground }
    @ObjCMethod("setDrawsBackground:") func setDrawsBackground(_ value: Bool) { drawsBackground = value; setNeedsDisplay(true) }
    @ObjCMethod("backgroundColor") func textBackgroundColor() -> NSColor { backgroundColor }
    @ObjCMethod("setBackgroundColor:") func setBackgroundColor(_ value: NSColor?) { backgroundColor = value ?? backgroundColor; setNeedsDisplay(true) }
    @ObjCMethod("allowsDocumentBackgroundColorChange")
    func viewAllowsDocumentBackgroundColorChange() -> Bool { allowsDocumentBackgroundColorChange }
    @ObjCMethod("setAllowsDocumentBackgroundColorChange:")
    func setAllowsDocumentBackgroundColorChange(_ value: Bool) { allowsDocumentBackgroundColorChange = value }
    @ObjCMethod("textColor") func viewTextColor() -> NSColor? { textColor }
    @ObjCMethod("setTextColor:") func setTextColor(_ value: NSColor?) { textColor = value; setNeedsDisplay(true) }
    @ObjCMethod("font") func viewFont() -> NSFont? { font }
    @ObjCMethod("setFont:")
    func setFont(_ value: NSFont?) {
        font = value
        if let value { applyFont(value, to: NSRange(location: 0, length: UInt(storage?.textLength ?? 0))) }
        textChanged()
    }
    @ObjCMethod("baseWritingDirection") func baseWritingDirection() -> Int { writingDirection }
    @ObjCMethod("setBaseWritingDirection:")
    func setBaseWritingDirection(_ direction: Int) {
        guard direction != writingDirection else { return }
        writingDirection = direction
        cachedFragments = nil
        setNeedsDisplay(true)
    }

    // Store editor preferences even when no Writing Tools service is available.
    @ObjCMethod("isWritingToolsActive") func isWritingToolsActive() -> Bool { false }
    @ObjCMethod("writingToolsBehavior") func writingToolsBehavior() -> Int { writingToolsMode }
    @ObjCMethod("setWritingToolsBehavior:") func setWritingToolsBehavior(_ mode: Int) { writingToolsMode = mode }
    @ObjCMethod("allowedWritingToolsResultOptions") func allowedWritingToolsResultOptions() -> UInt { writingToolsOptions }
    @ObjCMethod("setAllowedWritingToolsResultOptions:")
    func setAllowedWritingToolsResultOptions(_ options: UInt) { writingToolsOptions = options }

    @ObjCMethod("alignment") func viewAlignment() -> Int { Alignment.app(alignment) }
    @ObjCMethod("setAlignment:") func setAlignment(_ value: Int) { alignment = Alignment.app(value); cachedFragments = nil; setNeedsDisplay(true) }
    @ObjCMethod("delegate") func textDelegate() -> NSObject? { delegateObject.map(NSObject.init) }
    @ObjCMethod("setDelegate:") func setDelegate(_ value: NSObject?) { delegateObject = value?.objcObject }
    @ObjCMethod("isVerticallyResizable") func isVerticallyResizable() -> Bool { verticallyResizable }
    @ObjCMethod("setVerticallyResizable:") func setVerticallyResizable(_ value: Bool) { verticallyResizable = value }
    @ObjCMethod("isHorizontallyResizable") func isHorizontallyResizable() -> Bool { horizontallyResizable }
    @ObjCMethod("setHorizontallyResizable:") func setHorizontallyResizable(_ value: Bool) { horizontallyResizable = value }
    @ObjCMethod("minSize") func textMinSize() -> CGSize { minSize }
    @ObjCMethod("setMinSize:") func setMinSize(_ value: CGSize) { minSize = value }
    @ObjCMethod("maxSize") func textMaxSize() -> CGSize { maxSize }
    @ObjCMethod("setMaxSize:") func setMaxSize(_ value: CGSize) { maxSize = value }
    @ObjCMethod("isFieldEditor") func isFieldEditor() -> Bool { fieldEditor }
    @ObjCMethod("setFieldEditor:") func setFieldEditor(_ value: Bool) { fieldEditor = value }
    @ObjCMethod("insertionPointColor") func viewInsertionPointColor() -> NSColor? { insertionPointColor }
    @ObjCMethod("setInsertionPointColor:") func setInsertionPointColor(_ value: NSColor?) { insertionPointColor = value }
    @ObjCMethod("allowsUndo") func viewAllowsUndo() -> Bool { allowsUndo }
    @ObjCMethod("acceptsGlyphInfo") func viewAcceptsGlyphInfo() -> Bool { acceptsGlyphInfo }
    @ObjCMethod("setAcceptsGlyphInfo:") func setAcceptsGlyphInfo(_ value: Bool) { acceptsGlyphInfo = value }
    @ObjCMethod("setAllowsUndo:") func setAllowsUndo(_ value: Bool) { allowsUndo = value }
    @ObjCMethod("usesFindBar") func viewUsesFindBar() -> Bool { usesFindBar }
    @ObjCMethod("setUsesFindBar:") func setUsesFindBar(_ value: Bool) {
        usesFindBar = value
        if value { usesFindPanel = false }
    }
    @ObjCMethod("usesFindPanel") func viewUsesFindPanel() -> Bool { usesFindPanel }
    @ObjCMethod("setUsesFindPanel:") func setUsesFindPanel(_ value: Bool) {
        usesFindPanel = value
        if value { usesFindBar = false }
    }
    @ObjCMethod("setUsesFontPanel:") func setUsesFontPanel(_ value: Bool) {}
    @ObjCMethod("toggleRuler:") func toggleRuler(_ sender: NSObject?) {
        setRulerVisible(!isRulerVisible())
        updateRuler()
    }
    @ObjCMethod("updateRuler") func updateRuler() {
        guard let scroll = enclosingScrollView()?.as(NSScrollView.self), scroll.rulersVisible else { return }
        scroll.horizontalRulerView()?.setNeedsDisplay(true)
        scroll.verticalRulerView()?.setNeedsDisplay(true)
    }
    @ObjCMethod("isRulerVisible") func isRulerVisible() -> Bool {
        enclosingScrollView()?.as(NSScrollView.self)?.rulersVisible ?? switches["RulerVisible"] ?? false
    }
    @ObjCMethod("setRulerVisible:") func setRulerVisible(_ value: Bool) {
        switches["RulerVisible"] = value
        enclosingScrollView()?.as(NSScrollView.self)?.setRulersVisible(value)
    }
    @ObjCMethod("layoutOrientation") func layoutOrientation() -> Int { switches["VerticalLayout"] == true ? 1 : 0 }
    @ObjCMethod("setLayoutOrientation:") func setLayoutOrientation(_ value: Int) {
        switches["VerticalLayout"] = value == 1
        setNeedsDisplay(true)
    }
    @ObjCMethod("usesRuler") func usesRuler() -> Bool { switches["UsesRuler"] ?? false }
    @ObjCMethod("setUsesRuler:") func setUsesRuler(_ value: Bool) { switches["UsesRuler"] = value }
    @ObjCMethod("usesInspectorBar") func usesInspectorBar() -> Bool { switches["UsesInspectorBar"] ?? false }
    @ObjCMethod("setUsesInspectorBar:") func setUsesInspectorBar(_ value: Bool) {
        cachedFragments = nil
        switches["UsesInspectorBar"] = value
        enclosingScrollView()?.as(NSScrollView.self)?.tile()
    }
    @ObjCMethod("isIncrementalSearchingEnabled") func isIncrementalSearchingEnabled() -> Bool { switches["IncrementalSearchingEnabled"] ?? false }
    @ObjCMethod("setIncrementalSearchingEnabled:") func setIncrementalSearchingEnabled(_ value: Bool) { switches["IncrementalSearchingEnabled"] = value }
    @ObjCMethod("usesAdaptiveColorMappingForDarkAppearance") func usesAdaptiveColorMappingForDarkAppearance() -> Bool { switches["UsesAdaptiveColorMappingForDarkAppearance"] ?? false }
    @ObjCMethod("setUsesAdaptiveColorMappingForDarkAppearance:") func setUsesAdaptiveColorMappingForDarkAppearance(_ value: Bool) { switches["UsesAdaptiveColorMappingForDarkAppearance"] = value }
    @ObjCMethod("importsGraphics") func viewImportsGraphics() -> Bool { importsGraphics }
    @ObjCMethod("setImportsGraphics:") func setImportsGraphics(_ value: Bool) {
        importsGraphics = value
        if value { richText = true }
    }
    @ObjCMethod("setAutomaticQuoteSubstitutionEnabled:") func setAutomaticQuoteSubstitutionEnabled(_ value: Bool) { switches["AutomaticQuoteSubstitution"] = value }
    @ObjCMethod("isAutomaticQuoteSubstitutionEnabled") func isAutomaticQuoteSubstitutionEnabled() -> Bool { switches["AutomaticQuoteSubstitution"] ?? false }
    @ObjCMethod("setAutomaticDashSubstitutionEnabled:") func setAutomaticDashSubstitutionEnabled(_ value: Bool) { switches["AutomaticDashSubstitution"] = value }
    @ObjCMethod("isAutomaticDashSubstitutionEnabled") func isAutomaticDashSubstitutionEnabled() -> Bool { switches["AutomaticDashSubstitution"] ?? false }
    @ObjCMethod("setAutomaticTextReplacementEnabled:") func setAutomaticTextReplacementEnabled(_ value: Bool) { switches["AutomaticTextReplacement"] = value }
    @ObjCMethod("isAutomaticTextReplacementEnabled") func isAutomaticTextReplacementEnabled() -> Bool { switches["AutomaticTextReplacement"] ?? false }
    @ObjCMethod("setAutomaticTextCompletionEnabled:") func setAutomaticTextCompletionEnabled(_ value: Bool) { switches["AutomaticTextCompletion"] = value }
    @ObjCMethod("isAutomaticTextCompletionEnabled") func isAutomaticTextCompletionEnabled() -> Bool { switches["AutomaticTextCompletion"] ?? false }
    @ObjCMethod("setAutomaticSpellingCorrectionEnabled:") func setAutomaticSpellingCorrectionEnabled(_ value: Bool) { switches["AutomaticSpellingCorrection"] = value }
    @ObjCMethod("isAutomaticSpellingCorrectionEnabled") func isAutomaticSpellingCorrectionEnabled() -> Bool { switches["AutomaticSpellingCorrection"] ?? false }
    @ObjCMethod("setContinuousSpellCheckingEnabled:") func setContinuousSpellCheckingEnabled(_ value: Bool) { switches["ContinuousSpellChecking"] = value }
    @ObjCMethod("isContinuousSpellCheckingEnabled") func isContinuousSpellCheckingEnabled() -> Bool { switches["ContinuousSpellChecking"] ?? false }
    @ObjCMethod("setGrammarCheckingEnabled:") func setGrammarCheckingEnabled(_ value: Bool) { switches["GrammarChecking"] = value }
    @ObjCMethod("isGrammarCheckingEnabled") func isGrammarCheckingEnabled() -> Bool { switches["GrammarChecking"] ?? false }
    @ObjCMethod("setAutomaticLinkDetectionEnabled:") func setAutomaticLinkDetectionEnabled(_ value: Bool) { switches["AutomaticLinkDetection"] = value }
    @ObjCMethod("isAutomaticLinkDetectionEnabled") func isAutomaticLinkDetectionEnabled() -> Bool { switches["AutomaticLinkDetection"] ?? false }
    @ObjCMethod("setAutomaticDataDetectionEnabled:") func setAutomaticDataDetectionEnabled(_ value: Bool) { switches["AutomaticDataDetection"] = value }
    @ObjCMethod("isAutomaticDataDetectionEnabled") func isAutomaticDataDetectionEnabled() -> Bool { switches["AutomaticDataDetection"] ?? false }
    @ObjCMethod("enabledTextCheckingTypes") func enabledTextCheckingTypes() -> UInt64 { checkingTypes }
    @ObjCMethod("setEnabledTextCheckingTypes:") func setEnabledTextCheckingTypes(_ types: UInt64) { checkingTypes = types }
    /// A text view's many options without an effect here are accepted when
    /// set by key (nibs and bindings do) and read as nil.
    @ObjCMethod("setValue:forUndefinedKey:") func setValue(_ value: NSObject?, forUndefinedKey key: String) {
        appKitWarning("NSTextView: ignoring \(key)")
    }
    @ObjCMethod("valueForUndefinedKey:") func value(forUndefinedKey key: String) -> NSObject? { nil }
    @ObjCMethod("setSmartInsertDeleteEnabled:") func setSmartInsertDeleteEnabled(_ value: Bool) { switches["SmartInsertDelete"] = value }
    @ObjCMethod("isSmartInsertDeleteEnabled") func isSmartInsertDeleteEnabled() -> Bool { switches["SmartInsertDelete"] ?? true }
    @ObjCMethod("linkTextAttributes") func linkTextAttributes() -> NSObject? { linkTextAttributesObject }
    @ObjCMethod("setLinkTextAttributes:") func setLinkTextAttributes(_ value: NSObject?) { linkTextAttributesObject = value }
    @ObjCMethod("selectedTextAttributes") func selectedTextAttributes() -> NSObject? { selectedTextAttributesObject }
    @ObjCMethod("setSelectedTextAttributes:") func setSelectedTextAttributes(_ value: NSObject?) { selectedTextAttributesObject = value; setNeedsDisplay(true) }
    @ObjCMethod("setTypingAttributes:") func setTypingAttributes(_ value: NSObject?) {
        typingAttributesObject = value
        if usesInspectorBar() { cachedFragments = nil; setNeedsDisplay(true) }
    }
    @ObjCMethod("typingAttributes") func typingAttributes() -> NSObject { typingAttributesObject ?? NSMutableDictionary.empty() }
    @ObjCMethod("defaultParagraphStyle") func defaultParagraphStyle() -> NSObject? { defaultParagraphStyleObject }
    @ObjCMethod("setDefaultParagraphStyle:") func setDefaultParagraphStyle(_ value: NSObject?) { defaultParagraphStyleObject = value }
    /// Private: as it saves, Xcode 2 has the data a text system's views
    /// share stop coalescing undo. Undo isn't coalesced here, so the view
    /// stands for that data.
    @ObjCMethod("_sharedData") func sharedData() -> NSTextView { self }
    @ObjCMethod("stopCoalescing") func stopCoalescing() {}
    @ObjCMethod("breakUndoCoalescing") final func breakUndoCoalescing() { stopCoalescing() }
    @ObjCMethod("isCoalescingUndo") final func isCoalescingUndo() -> Bool { false }
    @ObjCMethod("sizeToFit") func sizeToFit() { textChanged() }
    @ObjCMethod("isFlipped") override func isFlipped() -> Bool { true }
    @ObjCMethod("acceptsFirstResponder") override func acceptsFirstResponder() -> Bool { selectable || editable }

    // MARK: Layout and drawing

    var effectiveFont: NSFont { font ?? NSFont(name: "Helvetica", size: 12) }

    func runs() -> (runs: [TextRun], style: TextStyle) {
        guard let storage else { return ([], TextStyle()) }
        if !storage.keepsOwnText { storage.fixAllAttributes() }
        var (runs, paragraph) = Text.runs(storage.keepsOwnText ? storage.contents : storage, font: effectiveFont, color: textColor ?? NSColor.textColor())
        runs = withTemporaryAttributes(runs, paragraph: &paragraph)
        var style = TextStyle()
        style.alignment = alignment == 4 && writingDirection == 1 ? 2 : alignment
        Text.style(paragraph, into: &style)
        return (runs, style)
    }

    /// The runs as the layout manager's delegate has them drawn: it is asked
    /// (-layoutManager:shouldUseTemporaryAttributes:forDrawingToScreen:
    /// atCharacterIndex:effectiveRange:) for the attributes to draw each
    /// stretch of text with, in place of the storage's. Xcode's editor
    /// colours its syntax so, keeping no colours in its storage.
    private func withTemporaryAttributes(_ runs: [TextRun], paragraph: inout NSObject?) -> [TextRun] {
        let selector = "layoutManager:shouldUseTemporaryAttributes:forDrawingToScreen:atCharacterIndex:effectiveRange:"
        guard let manager else { return runs }
        let delegate = manager.delegateObject.flatMap { Send.responds($0, selector) ? $0 : nil }
        guard delegate != nil || manager.temporary != nil else { return runs }
        typealias Ask = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafeMutableRawPointer, UnsafeMutableRawPointer?, Bool, UInt,
                                        UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer?
        let ask = unsafeBitCast(ObjCRuntime.msgSend, to: Ask.self)
        let empty = NSMutableDictionary.empty()
        var result: [TextRun] = []
        var start = 0
        for run in runs {
            let units = Array(run.text.utf16)
            var offset = 0
            while offset < units.count {
                // The range the storage's attributes hold over, which the
                // delegate narrows to what its own do.
                var range = NSRange(location: UInt(start + offset), length: UInt(units.count - offset))
                let index = UInt(start + offset)
                var attributes: UnsafeMutableRawPointer?
                if let temporary = manager.temporary, index < UInt(temporary.textLength) {
                    attributes = temporary.attributes(at: index, effectiveRange: &range)
                }
                if let delegate {
                    attributes = ask(delegate, ObjCRuntime.selector(selector), manager.objcObject, attributes ?? empty.objcObject, true, index, &range)
                }
                let end = min(units.count, max(offset + 1, Int(range.location + range.length) - start))
                var piece = run
                piece.text = String(decoding: units[offset..<end], as: UTF16.self)
                if let attributes = attributes.map(NSObject.init)?.as(NSDictionary.self) { Text.style(&piece, attributes, paragraph: &paragraph) }
                result.append(piece)
                offset = end
            }
            start += units.count
        }
        return result
    }

    /// The text's size laid out in `width`.
    func textSize(width: CGFloat) -> CGSize {
        let padding = container?.lineFragmentPadding ?? 5
        let (runs, style) = runs()
        if EngineStrings.isOn {
            let fragments = Self.makeFragments(runs: runs, style: style, text: string, width: max(1, width - 2 * padding - 2 * textContainerInset.width),
                                               origin: .zero, minimumHeight: Text.lineHeight(effectiveFont))
            return CGSize(width: (fragments.map(\.rect.width).max() ?? 0).rounded(.up) + 2 * padding, height: (fragments.last?.rect.maxY ?? 0).rounded(.up))
        }
        let size = Text.size(runs, width: max(1, width - 2 * padding - 2 * textContainerInset.width), style: style)
        return CGSize(width: size.width + 2 * padding, height: max(size.height, Text.lineHeight(effectiveFont)))
    }

    /// The text changed: a vertically resizable view grows to hold it (at
    /// least as tall as its clip view), and draws again.
    func textChanged() {
        cachedFragments = nil
        if verticallyResizable {
            // The text's height in the bounds, which are scaled when zoomed,
            // as the frame's.
            let height = (textSize(width: bounds.width).height + 2 * textContainerInset.height) * boundsScale.height
            let clip = superview?.as(NSClipView.self)?.bounds.height ?? 0
            let target = min(maxSize.height, max(minSize.height, max(height, clip)))
            if abs(target - frame.height) > 0.5 { Send.void(objcObject, "setFrameSize:", size: CGSize(width: frame.width, height: target)) }
        }
        setNeedsDisplay(true)
    }

    /// Attributes were fixed: the lines are laid out again when next needed.
    func attributesFixed() {
        cachedFragments = nil
        setNeedsDisplay(true)
    }

    @ObjCMethod("viewDidMoveToSuperview") override func viewDidMoveToSuperview() { textChanged() }

    // A clip view may grow after the document view is installed. Reflow
    // at the new width and cover the viewport even before the first edit.
    @ObjCMethod("resizeWithOldSuperviewSize:")
    override func resize(withOldSuperviewSize old: CGSize) {
        super.resize(withOldSuperviewSize: old)
        if verticallyResizable, superview?.as(NSClipView.self) != nil { textChanged() }
    }

    @ObjCMethod("setFrameSize:")
    override func setFrameSize(_ size: CGSize) {
        if abs(size.width - frame.width) > 0.5 { cachedFragments = nil }
        super.setFrameSize(size)
        updateContainerWidth()
    }

    /// A growing editor can start at zero width. Keep the container used
    /// by the layout manager in sync with the line width drawn by the view.
    fileprivate func updateContainerWidth() {
        guard let container, container.widthTracksTextView else { return }
        container.size.width = max(0, bounds.width - 2 * textContainerInset.width)
    }

    /// Zoomed: the lines are as wide as the bounds now are.
    override func boundsScaleChanged() {
        updateContainerWidth()
        textChanged()
    }

    // MARK: Layout

    /// The text's lines, each with the characters it holds.
    var fragments: [Fragment] {
        if let cachedFragments { return cachedFragments }
        let padding = container?.lineFragmentPadding ?? 5
        let width = max(1, bounds.width - 2 * (textContainerInset.width + padding))
        let (runs, style) = runs()
        var result = Self.makeFragments(runs: runs, style: style, text: string, width: width,
                                        origin: CGPoint(x: textContainerInset.width + padding, y: textContainerInset.height),
                                        minimumHeight: Text.lineHeight(effectiveFont))
        if (usesInspectorBar() || writingDirection == 1), !EngineStrings.isOn { position(&result, width: width) }
        cachedFragments = result
        return result
    }


    /// Use the same line origins for drawing, insertion points and hit testing.
    /// Paragraph styles are per range, even when several paragraphs fit in the view.
    private func position(_ lines: inout [Fragment], width: CGFloat) {
        guard let storage else { return }
        let text = Array(string.utf16)
        var paragraph: NSParagraphStyle?
        var first = true
        for i in lines.indices {
            let range = lines[i].range
            if first {
                let source: NSDictionary?
                if range.lowerBound < text.count {
                    source = storage.attributes(at: UInt(range.lowerBound), effectiveRange: nil).map(NSDictionary.init)
                } else {
                    source = typingAttributesObject?.as(NSDictionary.self)
                }
                paragraph = source?.object(forKey: "NSParagraphStyle")?.as(NSParagraphStyle.self)
            }
            first = range.upperBound >= text.count || LineEndings.endsParagraph(in: text, before: range.upperBound)
            let mode = paragraph?.alignment ?? alignment
            var line = lines[i].line
            let justify = mode == 3 && !first
            if justify || line.text.contains("\t") {
                let stops = paragraph?.tabStops?.as(NSArray.self)?.elements.compactMap { $0.as(NSTextTab.self)?.location } ?? []
                let interval = paragraph?.defaultTabInterval ?? 0
                line.spaceWords(width: width, justify: justify, stops: stops, interval: interval > 0 ? interval : 28)
                lines[i].line = line
                lines[i].rect.size.width = line.width
            }
            let space = max(0, width - line.width)
            if mode == 1 { lines[i].rect.origin.x += (space / 2).rounded() }
            let base = paragraph?.baseWritingDirection ?? -1
            let rightToLeft = (base == -1 ? writingDirection : base) == 1
            if mode == 2 || (mode == 4 && rightToLeft) { lines[i].rect.origin.x += space }
        }
    }

    static func makeFragments(runs: [TextRun], style: TextStyle, text: String, width: CGFloat,
                              origin: CGPoint, minimumHeight: CGFloat) -> [Fragment] {
        if EngineStrings.isOn, !text.isEmpty {
            // Paragraphs are as their own styles have them, if any do.
            let ownStyles = runs.contains { $0.attributes?.as(NSDictionary.self)?.object(forKey: "NSParagraphStyle") != nil }
            let lines = EngineStrings.layout(runs, width: width, style: style, usesLeading: true, ownStyles: ownStyles) ?? []
            return lines.compactMap { line in
                line.set.map {
                    Fragment(range: $0.range, rect: CGRect(x: origin.x + CGFloat($0.x), y: origin.y + CGFloat($0.top), width: line.width, height: line.height), line: line)
                }
            }
        }
        let units = Array(text.utf16)
        var made: [Fragment] = []
        var position = 0
        var top = origin.y
        func add(_ line: Text.Line, upTo end: Int) {
            // A line is as tall as it's drawn; only one with no height of
            // its own (the empty last one) takes the view's font's.
            let height = line.height > 0 ? line.height : minimumHeight
            made.append(Fragment(range: position..<end, rect: CGRect(x: origin.x, y: top, width: line.width, height: height), line: line))
            top += height + style.lineSpacing
            position = end
        }
        for line in Text.layout(runs, width: width, style: style) {
            var end = min(units.count, position + line.text.utf16.count)
            while end < units.count, units[end] == 32 { end += 1 }
            end += LineEndings.length(in: units, at: end)
            add(line, upTo: end)
        }
        // After a last line ending there is one more, empty line, for the caret.
        if let last = units.last, LineEndings.endsLine(last) { add(Text.Line(), upTo: units.count) }
        return made
    }

    func fragment(containing index: Int) -> Fragment? {
        fragments.last { $0.range.lowerBound <= index } ?? fragments.first
    }

    /// The x of the place before a character in its line.
    func x(of index: Int, in fragment: Fragment) -> CGFloat {
        if let set = fragment.line.set { return fragment.rect.minX + CGFloat(set.caret(at: index)) }
        var remaining = index - fragment.range.lowerBound
        var x = fragment.rect.minX
        for piece in fragment.line.pieces {
            let units = Array(piece.run.text.utf16)
            if remaining < units.count {
                return x + Text.width(String(decoding: units.prefix(max(0, remaining)), as: UTF16.self), font: piece.run.font)
            }
            remaining -= units.count
            x += piece.width
        }
        return x
    }

    /// The character boundary nearest a point in the view.
    func characterIndex(at point: CGPoint) -> Int {
        let all = fragments
        guard let line = all.first(where: { point.y < $0.rect.maxY }) ?? all.last else { return 0 }
        if let set = line.line.set {
            return min(set.index(at: Double(point.x - line.rect.minX)), line.range.lowerBound + line.line.text.utf16.count)
        }
        var low = line.range.lowerBound
        var high = low + line.line.text.utf16.count
        let end = high
        while low < high {
            let middle = (low + high) / 2
            if x(of: middle, in: line) < point.x { low = middle + 1 } else { high = middle }
        }
        if low > line.range.lowerBound, low <= end, point.x - x(of: low - 1, in: line) < x(of: low, in: line) - point.x { return low - 1 }
        return low
    }

    /// The rectangle around characters, in the view, or an insertion point's.
    func rect(forCharacters range: Range<Int>) -> CGRect {
        let touched = fragments.filter { $0.range.overlaps(range) || $0.range.lowerBound == range.lowerBound }
        guard let first = touched.first ?? fragment(containing: range.lowerBound), let last = touched.last ?? fragment(containing: range.lowerBound) else {
            return CGRect(x: textContainerInset.width, y: textContainerInset.height, width: 1, height: Text.lineHeight(effectiveFont))
        }
        if first.range == last.range {
            let start = x(of: range.lowerBound, in: first)
            return CGRect(x: start, y: first.rect.minY, width: max(1, x(of: range.upperBound, in: first) - start), height: first.rect.height)
        }
        let left = touched.map(\.rect.minX).min() ?? first.rect.minX
        let right = touched.map(\.rect.maxX).max() ?? first.rect.maxX
        return CGRect(x: left, y: first.rect.minY, width: right - left, height: last.rect.maxY - first.rect.minY)
    }

    private var selectionColor: NSColor {
        let attributes = selectedTextAttributesObject?.as(NSDictionary.self)
        return attributes?.object(forKey: "NSBackgroundColor")?.as(NSColor.self) ?? NSColor.selectedTextBackgroundColor()
    }

    @ObjCMethod("drawRect:")
    override func draw(_ rect: CGRect) {
        guard let context = NSGraphicsContext.currentCG else { return }
        if drawsBackground {
            CG.saveGState(context)
            CG.setFill(context, backgroundColor)
            CG.fillRect(context, bounds)
            CG.restoreGState(context)
        }
        let selection = Int(selectedRange.location)..<Int(selectedRange.location + selectedRange.length)
        CG.saveGState(context)
        if !selection.isEmpty {
            CG.setFill(context, selectionColor)
            for line in fragments where line.range.overlaps(selection) {
                let start = x(of: max(selection.lowerBound, line.range.lowerBound), in: line)
                let end = selection.upperBound >= line.range.upperBound ? line.rect.maxX + 4 : x(of: selection.upperBound, in: line)
                CG.fillRect(context, CGRect(x: start, y: line.rect.minY, width: max(1, end - start), height: line.rect.height))
            }
        } else if editing, let line = fragment(containing: selection.lowerBound) {
            CG.setFill(context, insertionPointColor ?? textColor ?? NSColor.textColor())
            CG.fillRect(context, CGRect(x: x(of: selection.lowerBound, in: line), y: line.rect.minY, width: 1, height: line.rect.height))
        }
        CG.restoreGState(context)
        if usesInspectorBar() || EngineStrings.isOn {
            for fragment in fragments where fragment.rect.maxY >= rect.minY && fragment.rect.minY <= rect.maxY {
                Text.draw([fragment.line], in: fragment.rect)
            }
            return
        }
        let padding = container?.lineFragmentPadding ?? 5
        let (runs, style) = runs()
        let area = CGRect(x: textContainerInset.width + padding, y: textContainerInset.height,
                          width: max(1, bounds.width - 2 * (textContainerInset.width + padding)), height: bounds.height)
        Text.draw(runs, in: area, style: style)
    }

    // MARK: Mouse

    private func point(of event: NSEvent) -> CGPoint { convert(event.locationInWindow, from: nil) }

    @ObjCMethod("mouseDown:")
    override func mouseDown(_ eventObject: NSObject?) {
        guard selectable || editable, let event = eventObject?.as(NSEvent.self) else { return }
        if let window = Send.object(objcObject, "window") { _ = Send.bool(window, "makeFirstResponder:", objcObject) }
        inspector?.dismiss()
        let index = characterIndex(at: point(of: event))
        Trace.log("text view: mouse down at \(point(of: event)), character \(index)")
        switch event.clickCount {
        case 2:
            let start = word(from: min(index + 1, Int(storage?.textLength ?? 0)), forward: false)
            setSelectedRange(NSRange(location: UInt(start), length: UInt(max(start, word(from: start, forward: true)) - start)))
        case 3...:
            if let line = fragment(containing: index) { setSelectedRange(NSRange(location: UInt(line.range.lowerBound), length: UInt(line.range.count))) }
        default:
            moveInsertionPoint(to: index)
        }
    }

    @ObjCMethod("mouseDragged:")
    override func mouseDragged(_ eventObject: NSObject?) {
        guard selectable || editable, let event = eventObject?.as(NSEvent.self) else { return }
        moveInsertionPoint(to: characterIndex(at: point(of: event)), extending: true)
    }

    @ObjCMethod("becomeFirstResponder")
    override func becomeFirstResponder() -> Bool {
        editing = editable
        setNeedsDisplay(true)
        return true
    }

    @ObjCMethod("resignFirstResponder")
    override func resignFirstResponder() -> Bool {
        if Self.lastKillView === self { Self.lastKillView = nil }
        editing = false
        setNeedsDisplay(true)
        return true
    }

    @ObjCMethod("keyDown:")
    override func keyDown(_ eventObject: NSObject?) {
        guard editable || selectable, let event = eventObject?.as(NSEvent.self) else { return super.keyDown(eventObject) }
        if inspector?.handleKey(event) == true { return }
        let flags = event.modifierFlags
        let shift = flags & ModifierFlags.shift != 0, command = flags & ModifierFlags.command != 0, option = flags & ModifierFlags.option != 0
        let typed = event.characters
        let suffix = shift ? "AndModifySelection:" : ":"
        var action: String?
        switch typed.unicodeScalars.first?.value {
        case 0xF702: action = (command ? "moveToLeftEndOfLine" : option ? "moveWordLeft" : "moveLeft") + suffix
        case 0xF703: action = (command ? "moveToRightEndOfLine" : option ? "moveWordRight" : "moveRight") + suffix
        case 0xF700: action = KeyBindings.command(keyCode: 0x7E, flags: flags)
        case 0xF701: action = KeyBindings.command(keyCode: 0x7D, flags: flags)
        case 0xF729: action = "moveToLeftEndOfLine" + suffix
        case 0xF72B: action = "moveToRightEndOfLine" + suffix
        case 0xF72C: action = "pageUp:"
        case 0xF72D: action = "pageDown:"
        case 0xF728: action = option ? "deleteWordForward:" : "deleteForward:"
        case 0x7f, 0x8: action = command ? "deleteToBeginningOfLine:" : option ? "deleteWordBackward:" : "deleteBackward:"
        case 0xD, 0x3: action = "insertNewline:"
        case 0x9: action = shift ? "insertBacktab:" : "insertTab:"
        case 0x19: action = "insertBacktab:"
        default:
            // Control bindings are identified by key code even when the
            // event carries a control character instead of the letter.
            if flags & ModifierFlags.control != 0, !option, !command,
               let binding = KeyBindings.command(keyCode: event.keyCode, flags: flags),
               Send.responds(objcObject, binding) {
                action = binding
            }
        }
        if let action {
            if Send.responds(objcObject, action) { Send.void(objcObject, action, objcObject) }
            return
        }
        guard editing, !command, !typed.isEmpty,
              typed.unicodeScalars.allSatisfy({ $0.value >= 0x20 && !(0xF700...0xF8FF).contains($0.value) }) else { return super.keyDown(eventObject) }
        Send.void(objcObject, "insertText:", NSObject(objCReturnValue: typed.objCReturnValue()).objcObject)
    }

    nonisolated(unsafe) private static weak var lastKillView: NSTextView?

    @ObjCMethod("deleteToEndOfParagraph:")
    func deleteToEndOfParagraph(_ sender: NSObject?) {
        guard editable, let storage else { return }
        let original = selectedRange
        if original.length == 0 {
            let caret = Int(original.location)
            let bounds = paragraph(at: caret)
            let end = caret < bounds.contentsEnd ? bounds.contentsEnd : bounds.end
            guard end > caret else { return }
            selectedRange.length = UInt(end - caret)
        }
        let killed = selectedText
        let length = storage.textLength
        let append = Self.lastKillView === self && TextKillRing.mode == .appending
        typeText("")
        guard storage.textLength < length else {
            selectedRange = original
            return
        }
        if !append { NSNewKillRingSequence() }
        TextKillRing.add(killed, appending: true)
        Self.lastKillView = self
    }

    @ObjCMethod("yank:")
    func yank(_ sender: NSObject?) {
        guard editable, let text = TextKillRing.entry, !text.isEmpty else { return }
        NSSetKillRingToYankedState()
        typeText(text)
    }

    // A paragraph can span wrapped lines and explicit line separators.
    // Use storage offsets, including both code units of a CRLF break.
    private func paragraph(at offset: Int) -> (start: Int, contentsEnd: Int, end: Int) {
        let units = Array(string.utf16)
        func separator(_ unit: UInt16) -> Bool {
            unit == 0x0A || unit == 0x0D || unit == 0x85 || unit == 0x2029
        }
        var start = min(offset, units.count)
        if start > 0, start < units.count, units[start - 1] == 0x0D, units[start] == 0x0A { start -= 1 }
        var end = start
        while start > 0, !separator(units[start - 1]) { start -= 1 }
        while end < units.count, !separator(units[end]) { end += 1 }
        let contentsEnd = end
        if end < units.count {
            end += 1
            if units[end - 1] == 0x0D, end < units.count, units[end] == 0x0A { end += 1 }
        }
        return (start, contentsEnd, end)
    }

    @ObjCMethod("moveToBeginningOfParagraph:")
    func moveToBeginningOfParagraph(_ sender: NSObject?) {
        moveInsertionPoint(to: paragraph(at: Int(selectedRange.location)).start)
    }

    @ObjCMethod("moveToEndOfParagraph:")
    func moveToEndOfParagraph(_ sender: NSObject?) {
        moveInsertionPoint(to: paragraph(at: Int(selectedRange.location + selectedRange.length)).contentsEnd)
    }

    @ObjCMethod("moveToBeginningOfParagraphAndModifySelection:")
    func extendToBeginningOfParagraph(_ sender: NSObject?) {
        moveInsertionPoint(to: paragraph(at: movingEnd).start, extending: true)
    }

    @ObjCMethod("moveToEndOfParagraphAndModifySelection:")
    func extendToEndOfParagraph(_ sender: NSObject?) {
        moveInsertionPoint(to: paragraph(at: movingEnd).contentsEnd, extending: true)
    }
}

@ObjCCategory("TextEditing")
extension NSAttributedString {
    /// Sets the alignment of the paragraph style of each run in a range,
    /// keeping the rest of each run's style.
    @ObjCMethod("setAlignment:range:")
    func setAlignment(_ alignment: Int, range: NSRange) {
        NSAttributedString.applyAlignment(alignment, range: range, to: objcObject)
    }

    fileprivate static func applyAlignment(_ alignment: Int, range: NSRange, to objcObject: UnsafeMutableRawPointer) {
        typealias Read = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafeMutableRawPointer?, UInt, UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer?
        typealias Write = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, NSRange) -> Void
        let read = unsafeBitCast(ObjCRuntime.msgSend, to: Read.self), write = unsafeBitCast(ObjCRuntime.msgSend, to: Write.self)
        let key = NSObject(objCReturnValue: "NSParagraphStyle".objCReturnValue()).objcObject
        var index = range.location
        let end = range.location + range.length
        while index < end {
            var run = NSRange(location: index, length: 1)
            let value = read(objcObject, ObjCRuntime.selector("attribute:atIndex:effectiveRange:"), key, index, &run)
            let next = min(end, run.location + max(run.length, 1))
            let style = NSMutableParagraphStyle()
            if let value, let existing = NSObject(value).as(NSParagraphStyle.self) { existing.copyValues(to: style) }
            style.setAlignment(alignment)
            withExtendedLifetime(style) {
                write(objcObject, ObjCRuntime.selector("addAttribute:value:range:"), key, style.objcObject,
                      NSRange(location: index, length: next - index))
            }
            index = next
        }
    }

    /// Sets or clears NSBoldFontMask (2), NSItalicFontMask (1), NSUnboldFontMask (4)
    /// and NSUnitalicFontMask (0x1000000) on the font of each run in a range.
    @ObjCMethod("applyFontTraits:range:")
    func applyFontTraits(_ traits: UInt, range: NSRange) {
        typealias Read = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafeMutableRawPointer?, UInt, UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer?
        typealias Write = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, NSRange) -> Void
        let read = unsafeBitCast(ObjCRuntime.msgSend, to: Read.self), write = unsafeBitCast(ObjCRuntime.msgSend, to: Write.self)
        let key = NSObject(objCReturnValue: "NSFont".objCReturnValue()).objcObject
        var index = range.location
        let end = range.location + range.length
        while index < end {
            var run = NSRange(location: index, length: 1)
            let value = read(objcObject, ObjCRuntime.selector("attribute:atIndex:effectiveRange:"), key, index, &run)
            let next = min(end, run.location + max(run.length, 1))
            if let value, let font = NSObject(value).as(NSFont.self) {
                // Removing a trait wins when a mask does both.
                let bold: Bool? = traits & 4 != 0 ? false : traits & 2 != 0 ? true : nil
                let italic: Bool? = traits & 0x1000000 != 0 ? false : traits & 1 != 0 ? true : nil
                let converted = font.with(bold: bold, italic: italic)
                withExtendedLifetime(converted) {
                    write(objcObject, ObjCRuntime.selector("addAttribute:value:range:"), key, converted.objcObject,
                          NSRange(location: index, length: next - index))
                }
            }
            index = next
        }
    }
}

// TextKit 2 positions count UTF-16 code units, like the underlying text storage.
@ObjCClass("NSTextLocation")
open class NSTextLocation: NSObject {
    var offset = 0
    @ObjCMethod("init") public required override init() { super.init() }
    static func at(_ offset: Int) -> NSTextLocation {
        let location = NSTextLocation()
        location.offset = offset
        return location
    }
    @ObjCMethod("compare:") func compare(_ other: NSTextLocation) -> Int {
        offset == other.offset ? 0 : (offset < other.offset ? -1 : 1)
    }
}

@ObjCClass("NSTextRange")
open class NSTextRange: NSObject {
    var start = NSTextLocation()
    var end = NSTextLocation()
    @ObjCMethod("init") public required override init() {
        end = start
        super.init()
    }
    @ObjCMethod("initWithLocation:endLocation:")
    public required init(location: NSTextLocation, endLocation: NSTextLocation?) {
        start = location
        end = endLocation ?? location
        super.init()
    }
    @ObjCMethod("location") func location() -> NSTextLocation { start }
    @ObjCMethod("endLocation") func endLocation() -> NSTextLocation { end }
    @ObjCMethod("isEmpty") func isEmpty() -> Bool { start.offset == end.offset }
}

@ObjCClass("NSTextContentStorage")
open class NSTextContentStorage: NSObject {
    var storage: NSTextStorage? = NSTextStorage()
    var managers: [NSTextLayoutManager] = []
    var includesMarkers = false
    private let delegateReference = WeakObject()
    @ObjCMethod("includesTextListMarkers") func includesTextListMarkers() -> Bool { includesMarkers }
    @ObjCMethod("setIncludesTextListMarkers:") func setIncludesTextListMarkers(_ value: Bool) { includesMarkers = value }

    @ObjCMethod("init") public required override init() { super.init() }
    @ObjCMethod("delegate") func delegate() -> NSObject? { delegateReference.object.map(NSObject.init) }
    @ObjCMethod("setDelegate:") func setDelegate(_ value: NSObject?) { delegateReference.object = value?.objcObject }
    @ObjCMethod("textStorage") func textStorage() -> NSTextStorage? { storage }
    @ObjCMethod("setTextStorage:") func setTextStorage(_ value: NSTextStorage?) {
        guard storage !== value else { return }
        for manager in managers {
            storage?.removeLayoutManager(manager.layout)
            value?.addLayoutManager(manager.layout)
        }
        storage = value
    }
    @ObjCMethod("addTextLayoutManager:") func add(_ manager: NSTextLayoutManager) {
        guard manager.content !== self else { return }
        manager.content?.remove(manager)
        managers.append(manager)
        manager.content = self
        storage?.addLayoutManager(manager.layout)
    }
    @ObjCMethod("removeTextLayoutManager:") func remove(_ manager: NSTextLayoutManager) {
        guard manager.content === self else { return }
        managers.removeAll { $0 === manager }
        manager.content = nil
        storage?.removeLayoutManager(manager.layout)
    }
    @ObjCMethod("textLayoutManagers") func layoutManagers() -> NSObject { NSMutableArray.of(managers) }
    @ObjCMethod("performEditingTransactionUsingBlock:")
    func performEditingTransaction(_ block: ObjCBlock?) {
        let current = storage
        current?.beginEditing()
        if let block { Blocks.call(block) }
        current?.endEditing()
    }
    @ObjCMethod("documentRange") func documentRange() -> NSTextRange {
        NSTextRange(location: .at(0), endLocation: .at(Int(storage?.length() ?? 0)))
    }
    @ObjCMethod("locationFromLocation:withOffset:")
    func location(from start: NSTextLocation, offset: Int) -> NSTextLocation? {
        let (position, overflow) = start.offset.addingReportingOverflow(offset)
        guard !overflow, position >= 0, position <= Int(storage?.length() ?? 0) else { return nil }
        return .at(position)
    }
    @ObjCMethod("offsetFromLocation:toLocation:")
    func offset(from start: NSTextLocation, to end: NSTextLocation) -> Int { end.offset - start.offset }
}

// Adapt the single TextKit 2 container to the layout engine used by NSTextView.
@ObjCClass("NSTextLayoutManager")
open class NSTextLayoutManager: NSObject {
    let layout = NSLayoutManager()
    weak var content: NSTextContentStorage?
    var hyphenation = false
    private lazy var viewport = NSTextViewportLayoutController(layoutManager: self)

    @ObjCMethod("init") public required override init() { super.init() }
    @ObjCMethod("textViewportLayoutController") func textViewportLayoutController() -> NSTextViewportLayoutController { viewport }
    @ObjCMethod("textContentManager") func textContentManager() -> NSTextContentStorage? { content }
    @ObjCMethod("textContainer") func textContainer() -> NSTextContainer? { layout.containers.first }
    @ObjCMethod("setTextContainer:") func setTextContainer(_ container: NSTextContainer?) {
        guard textContainer() !== container else { return }
        if let old = textContainer() {
            old.modernManager = nil
            old.layoutManagerObject = nil
            layout.removeTextContainer(at: 0)
        }
        if let container {
            container.modernManager?.setTextContainer(nil)
            container.modernManager = self
            layout.addTextContainer(container)
        }
    }
    @ObjCMethod("usesDefaultHyphenation") func usesDefaultHyphenation() -> Bool { hyphenation }
    @ObjCMethod("setUsesDefaultHyphenation:") func setUsesDefaultHyphenation(_ value: Bool) { hyphenation = value }
    @ObjCMethod("documentRange") func documentRange() -> NSTextRange? { content?.documentRange() }
    @ObjCMethod("ensureLayoutForRange:") func ensureLayout(for range: NSTextRange?) {
        textContainer()?.textView?.setNeedsDisplay(true)
    }
}

@ObjCClass("NSTextViewportLayoutController")
open class NSTextViewportLayoutController: NSObject {
    private weak var manager: NSTextLayoutManager?
    private let delegateReference = WeakObject()

    @ObjCMethod("init") public required override init() { super.init() }
    @ObjCMethod("initWithTextLayoutManager:")
    public required init(layoutManager: NSTextLayoutManager) {
        super.init()
        manager = layoutManager
    }

    @ObjCMethod("delegate") func delegate() -> NSObject? { delegateReference.object.map(NSObject.init) }
    @ObjCMethod("setDelegate:") func setDelegate(_ value: NSObject?) { delegateReference.object = value?.objcObject }
    @ObjCMethod("textLayoutManager") func textLayoutManager() -> NSTextLayoutManager? { manager }

    @ObjCMethod("layoutViewport")
    func layoutViewport() {
        let delegate = delegate()
        let willLayout = "textViewportLayoutControllerWillLayout:"
        if Send.responds(delegate?.objcObject, willLayout) { Send.void(delegate?.objcObject, willLayout, objcObject) }
        manager?.ensureLayout(for: manager?.documentRange())
        let didLayout = "textViewportLayoutControllerDidLayout:"
        if Send.responds(delegate?.objcObject, didLayout) { Send.void(delegate?.objcObject, didLayout, objcObject) }
    }
}

extension Text.Line {
    /// Keep the separator in its own piece. Its width advances both the
    /// glyph origin and the cursor, without changing the stored string.
    mutating func spaceWords(width available: CGFloat, justify: Bool, stops: [CGFloat], interval: CGFloat) {
        let gaps = text.filter { $0 == " " }.count
        let extra = justify && gaps > 0 ? max(0, available - width) / CGFloat(gaps) : 0
        let original = pieces
        pieces.removeAll(keepingCapacity: true)
        width = 0
        for piece in original {
            var run = piece.run
            var word = ""
            func flush() {
                guard !word.isEmpty else { return }
                run.text = word
                let advance = Text.width(word, font: run.font)
                pieces.append((run, advance))
                width += advance
                word = ""
            }
            for character in piece.run.text {
                guard character == "\t" || (extra > 0 && character == " ") else {
                    word.append(character)
                    continue
                }
                flush()
                run.text = String(character)
                let advance: CGFloat
                if character == "\t" {
                    let next = stops.first { $0 > width } ?? ((width / interval).rounded(.down) + 1) * interval
                    advance = next - width
                } else {
                    advance = Text.width(" ", font: run.font) + extra
                }
                pieces.append((run, advance))
                width += advance
            }
            flush()
        }
    }
}

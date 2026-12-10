import CPerryGeometry
import CPerryImageIO
import Glibc
import PerryObjCInterop

// PDF documents, read for their structure: the objects of the file (each
// number's last definition, those in object streams too, whose streams
// zlib inflates), the catalog the trailer names, and its page tree, whose
// pages inherit their boxes and rotation from their parents. A page's
// boxes are as macOS gives them: the crop box is the media box unless the
// page has one, the bleed, trim and art boxes the crop box, each within
// the media box; its rotation is a multiple of 90 from 0 to 270.

/// A PDF object.
indirect enum PDFObject {
    case null
    case bool(Bool)
    case number(Double)
    case name(String)
    case string([UInt8])
    case array([PDFObject])
    case dictionary([String: PDFObject])
    case reference(Int)
    case stream([String: PDFObject], [UInt8])

    var dictionary: [String: PDFObject]? {
        switch self {
        case .dictionary(let entries), .stream(let entries, _): return entries
        default: return nil
        }
    }

    var number: Double? { if case .number(let value) = self { return value } else { return nil } }
    var name: String? { if case .name(let value) = self { return value } else { return nil } }
    var array: [PDFObject]? { if case .array(let value) = self { return value } else { return nil } }
}

/// PDF syntax, from an offset in the file's bytes.
struct PDFParser {
    let bytes: [UInt8]
    var position: Int

    static func isWhitespace(_ byte: UInt8) -> Bool { [0, 9, 10, 12, 13, 32].contains(byte) }
    static func isDelimiter(_ byte: UInt8) -> Bool { Array("()<>[]{}/%".utf8).contains(byte) }

    mutating func skipWhitespace() {
        while position < bytes.count {
            if Self.isWhitespace(bytes[position]) {
                position += 1
            } else if bytes[position] == UInt8(ascii: "%") {
                while position < bytes.count, bytes[position] != 10, bytes[position] != 13 { position += 1 }
            } else {
                return
            }
        }
    }

    mutating func token() -> String {
        skipWhitespace()
        let start = position
        while position < bytes.count, !Self.isWhitespace(bytes[position]), !Self.isDelimiter(bytes[position]) { position += 1 }
        return String(decoding: bytes[start..<position], as: UTF8.self)
    }

    /// The object here: a reference ("n g R") when one is.
    mutating func object() -> PDFObject? {
        skipWhitespace()
        guard position < bytes.count else { return nil }
        let byte = bytes[position]
        switch byte {
        case UInt8(ascii: "/"):
            position += 1
            let start = position
            while position < bytes.count, !Self.isWhitespace(bytes[position]), !Self.isDelimiter(bytes[position]) { position += 1 }
            return .name(decodeName(Array(bytes[start..<position])))
        case UInt8(ascii: "["):
            position += 1
            var items: [PDFObject] = []
            while true {
                skipWhitespace()
                guard position < bytes.count else { return .array(items) }
                if bytes[position] == UInt8(ascii: "]") { position += 1; return .array(items) }
                guard let item = object() else { return .array(items) }
                items.append(item)
            }
        case UInt8(ascii: "<") where position + 1 < bytes.count && bytes[position + 1] == UInt8(ascii: "<"):
            position += 2
            var entries: [String: PDFObject] = [:]
            while true {
                skipWhitespace()
                guard position < bytes.count else { break }
                if bytes[position] == UInt8(ascii: ">") { position += 2; break }
                guard case .name(let key)? = object(), let value = object() else { break }
                entries[key] = value
            }
            // A stream follows its dictionary.
            let after = position
            if token() == "stream" {
                if position < bytes.count, bytes[position] == 13 { position += 1 }
                if position < bytes.count, bytes[position] == 10 { position += 1 }
                let start = position
                var end: Int
                if let length = entries["Length"]?.number, start + Int(length) <= bytes.count {
                    end = start + Int(length)
                } else {
                    end = search("endstream", from: start) ?? bytes.count
                }
                end = min(end, bytes.count)
                position = end
                return .stream(entries, Array(bytes[start..<end]))
            }
            position = after
            return .dictionary(entries)
        case UInt8(ascii: "<"):
            position += 1
            var digits: [UInt8] = []
            while position < bytes.count, bytes[position] != UInt8(ascii: ">") {
                if !Self.isWhitespace(bytes[position]) { digits.append(bytes[position]) }
                position += 1
            }
            position += 1
            if digits.count % 2 == 1 { digits.append(UInt8(ascii: "0")) }
            let values = stride(from: 0, to: digits.count, by: 2).compactMap { UInt8(String(decoding: digits[$0...$0 + 1], as: UTF8.self), radix: 16) }
            return .string(values)
        case UInt8(ascii: "("):
            position += 1
            var depth = 1, value: [UInt8] = []
            while position < bytes.count {
                let next = bytes[position]
                position += 1
                if next == UInt8(ascii: "\\"), position < bytes.count {
                    value.append(bytes[position])
                    position += 1
                    continue
                }
                if next == UInt8(ascii: "(") { depth += 1 }
                if next == UInt8(ascii: ")") { depth -= 1; if depth == 0 { break } }
                value.append(next)
            }
            return .string(value)
        default:
            let word = token()
            switch word {
            case "": position += 1; return object()
            case "null": return .null
            case "true": return .bool(true)
            case "false": return .bool(false)
            default:
                guard let value = Double(word) else { return .null }
                // "n g R" is a reference.
                let saved = position
                if Int(word) != nil {
                    let generation = token()
                    if Int(generation) != nil, token() == "R" { return .reference(Int(word)!) }
                }
                position = saved
                return .number(value)
            }
        }
    }

    private func decodeName(_ raw: [UInt8]) -> String {
        var decoded: [UInt8] = []
        var index = 0
        while index < raw.count {
            if raw[index] == UInt8(ascii: "#"), index + 2 < raw.count,
               let value = UInt8(String(decoding: raw[index + 1...index + 2], as: UTF8.self), radix: 16) {
                decoded.append(value)
                index += 3
            } else {
                decoded.append(raw[index])
                index += 1
            }
        }
        return String(decoding: decoded, as: UTF8.self)
    }

    func search(_ text: String, from start: Int) -> Int? {
        let needle = Array(text.utf8)
        guard !needle.isEmpty, bytes.count >= needle.count else { return nil }
        var index = start
        while index <= bytes.count - needle.count {
            if bytes[index] == needle[0], Array(bytes[index..<index + needle.count]) == needle { return index }
            index += 1
        }
        return nil
    }
}

/// zlib's uncompress, for FlateDecode streams: libz, found when first needed.
enum Inflate {
    typealias Uncompress = @convention(c) (UnsafeMutablePointer<UInt8>?, UnsafeMutablePointer<UInt>?, UnsafePointer<UInt8>?, UInt) -> Int32

    nonisolated(unsafe) private static var function: Uncompress?? = nil

    private static var uncompress: Uncompress? {
        if let function { return function }
        let handle = dlopen("libz.so.1", RTLD_NOW)
        let found = handle.flatMap { dlsym($0, "uncompress") }.map { unsafeBitCast($0, to: Uncompress.self) }
        function = .some(found)
        return found
    }

    static func inflate(_ data: [UInt8]) -> [UInt8]? {
        guard let uncompress, !data.isEmpty else { return nil }
        var capacity = max(data.count * 4, 1024)
        while capacity <= 1 << 30 {
            var output = [UInt8](repeating: 0, count: capacity)
            var length = UInt(capacity)
            let status = data.withUnsafeBufferPointer { input in
                output.withUnsafeMutableBufferPointer { uncompress($0.baseAddress, &length, input.baseAddress, UInt(input.count)) }
            }
            if status == 0 { return Array(output.prefix(Int(length))) }
            guard status == -5 else { return nil }    // Z_BUF_ERROR: more room
            capacity *= 4
        }
        return nil
    }
}

/// A PDF file's objects and pages.
final class PDFDocumentState {
    let bytes: [UInt8]
    let major: Int32, minor: Int32
    private var offsets: [Int: Int] = [:]
    private var compressed: [Int: (stream: Int, index: Int)] = [:]
    private var cache: [Int: PDFObject] = [:]
    /// Each page's dictionary, with what it inherits.
    private(set) var pages: [[String: PDFObject]] = []
    /// The CGPDFPage objects, made with the document, which keeps them.
    var pageObjects: [Ref] = []

    init?(_ bytes: [UInt8]) {
        guard bytes.count > 8, Array(bytes[0..<5]) == Array("%PDF-".utf8) else { return nil }
        self.bytes = bytes
        let version = String(decoding: bytes[5..<min(8, bytes.count)], as: UTF8.self).split(separator: ".")
        major = Int32(version.first ?? "1") ?? 1
        minor = Int32(version.count > 1 ? version[1] : "0") ?? 0
        index()
        guard let root = catalog(), let pagesRoot = resolve(root.dictionary?["Pages"]) else { return nil }
        collect(pagesRoot, inherited: [:], depth: 0)
    }

    deinit { for page in pageObjects { ObjCRuntime.release(page) } }

    /// Every "n g obj", the last of each number winning, as incremental
    /// updates intend; then the objects in object streams, where not
    /// defined directly.
    private func index() {
        let obj = Array("obj".utf8)
        var position = 0
        while position + 3 <= bytes.count {
            guard bytes[position] == obj[0], bytes[position + 1] == obj[1], bytes[position + 2] == obj[2],
                  position + 3 == bytes.count || PDFParser.isWhitespace(bytes[position + 3]) || PDFParser.isDelimiter(bytes[position + 3]) else {
                position += 1
                continue
            }
            // Back over "g", whitespace and "n".
            var cursor = position - 1
            func number() -> Int? {
                while cursor >= 0, PDFParser.isWhitespace(bytes[cursor]) { cursor -= 1 }
                let end = cursor + 1
                while cursor >= 0, bytes[cursor] >= 48, bytes[cursor] <= 57 { cursor -= 1 }
                return end > cursor + 1 ? Int(String(decoding: bytes[(cursor + 1)..<end], as: UTF8.self)) : nil
            }
            if number() != nil, let objectNumber = number() { offsets[objectNumber] = position + 3 }
            position += 3
        }
        for (number, _) in offsets {
            guard case .stream(let entries, _)? = object(number), entries["Type"]?.name == "ObjStm",
                  let count = entries["N"]?.number else { continue }
            guard let content = decoded(number) else { continue }
            var parser = PDFParser(bytes: content, position: 0)
            for index in 0..<Int(count) {
                guard let objectNumber = Int(parser.token()), Int(parser.token()) != nil else { break }
                if offsets[objectNumber] == nil { compressed[objectNumber] = (number, index) }
            }
        }
    }

    /// A stream object's data, inflated if it is FlateDecode's.
    private func decoded(_ number: Int) -> [UInt8]? {
        guard case .stream(let entries, let data)? = object(number) else { return nil }
        let filter = entries["Filter"]?.name ?? entries["Filter"]?.array?.first?.name
        switch filter {
        case nil: return data
        case "FlateDecode": return Inflate.inflate(data)
        default: return nil
        }
    }

    func object(_ number: Int) -> PDFObject? {
        if let cached = cache[number] { return cached }
        var found: PDFObject?
        if let offset = offsets[number] {
            var parser = PDFParser(bytes: bytes, position: offset)
            found = parser.object()
        } else if let (stream, index) = compressed[number], case .stream(let entries, _)? = object(stream),
                  let first = entries["First"]?.number, let content = decoded(stream) {
            var header = PDFParser(bytes: content, position: 0)
            var offset: Int?
            for current in 0...index {
                _ = header.token()
                let value = Int(header.token())
                if current == index { offset = value }
            }
            if let offset {
                var parser = PDFParser(bytes: content, position: Int(first) + offset)
                found = parser.object()
            }
        }
        if let found { cache[number] = found }
        return found
    }

    func resolve(_ value: PDFObject?) -> PDFObject? {
        var value = value
        var hops = 0
        while case .reference(let number)? = value, hops < 32 {
            value = object(number)
            hops += 1
        }
        return value
    }

    /// The catalog: the last trailer's (or cross-reference stream's) /Root,
    /// else the object of /Type /Catalog.
    private func catalog() -> PDFObject? {
        let parser = PDFParser(bytes: bytes, position: 0)
        var position = 0, root: PDFObject?
        while let found = parser.search("trailer", from: position) {
            var trailer = PDFParser(bytes: bytes, position: found + 7)
            if let entry = trailer.object()?.dictionary?["Root"] { root = entry }
            position = found + 7
        }
        if root == nil {
            for number in offsets.keys.sorted() {
                if let entries = object(number)?.dictionary, entries["Type"]?.name == "XRef", let entry = entries["Root"] { root = entry }
            }
        }
        if let catalog = resolve(root) { return catalog }
        for number in Array(offsets.keys) + Array(compressed.keys) where object(number)?.dictionary?["Type"]?.name == "Catalog" {
            return object(number)
        }
        return nil
    }

    private static let inheritable = ["MediaBox", "CropBox", "Rotate", "Resources"]

    private func collect(_ node: PDFObject, inherited: [String: PDFObject], depth: Int) {
        guard depth < 64, let entries = node.dictionary else { return }
        var passed = inherited
        for key in Self.inheritable { if let value = entries[key] { passed[key] = resolve(value) } }
        if entries["Type"]?.name == "Page" || (entries["Kids"] == nil && entries["Type"]?.name != "Pages") {
            pages.append(entries.merging(passed) { own, _ in own })
            return
        }
        for kid in resolve(entries["Kids"])?.array ?? [] {
            if let child = resolve(kid) { collect(child, inherited: passed, depth: depth + 1) }
        }
    }

    /// A rectangle array, normalized.
    func rect(_ value: PDFObject?) -> CGRect? {
        guard let items = resolve(value)?.array, items.count == 4 else { return nil }
        let numbers = items.compactMap { resolve($0)?.number }
        guard numbers.count == 4 else { return nil }
        let (x0, x1) = (min(numbers[0], numbers[2]), max(numbers[0], numbers[2]))
        let (y0, y1) = (min(numbers[1], numbers[3]), max(numbers[1], numbers[3]))
        return CGRect(origin: CGPoint(x: CGFloat(x0), y: CGFloat(y0)), size: CGSize(width: CGFloat(x1 - x0), height: CGFloat(y1 - y0)))
    }
}

final class PDFPageState {
    let document: Ref
    let number: Int
    init(document: Ref, number: Int) { (self.document, self.number) = (document, number) }
}

@ObjCClass("CGPDFDocument")
public final class CGPDFDocumentObject: NSObject {
    static let states = StateTable<PDFDocumentState>()

    @ObjCMethod("dealloc")
    func dealloc() {
        CGPDFDocumentObject.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: CGPDFDocumentObject.objCClass.pointer)
    }

    @ObjCMethod("_cfTypeID") func cfTypeID() -> UInt { TypeIDs.pdfDocument }
}

@ObjCClass("CGPDFPage")
public final class CGPDFPageObject: NSObject {
    static let states = StateTable<PDFPageState>()

    @ObjCMethod("dealloc")
    func dealloc() {
        CGPDFPageObject.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: CGPDFPageObject.objCClass.pointer)
    }

    @ObjCMethod("_cfTypeID") func cfTypeID() -> UInt { TypeIDs.pdfPage }
}

@c(_CGPDFDocumentGetTypeID) public func CGPDFDocumentGetTypeID() -> UInt { TypeIDs.pdfDocument }
@c(_CGPDFPageGetTypeID) public func CGPDFPageGetTypeID() -> UInt { TypeIDs.pdfPage }

/// The document of the provider's bytes; NULL when they aren't a PDF whose
/// pages can be found.
@c(_CGPDFDocumentCreateWithProvider)
public func CGPDFDocumentCreateWithProvider(_ provider: Ref?) -> Ref? {
    guard let bytes = DataProviders.bytes(provider), let state = PDFDocumentState(bytes) else { return nil }
    let document = makeObject(CGPDFDocumentObject.objCClass, CGPDFDocumentObject.states, state)
    state.pageObjects = (0..<state.pages.count).map {
        makeObject(CGPDFPageObject.objCClass, CGPDFPageObject.states, PDFPageState(document: document, number: $0 + 1))
    }
    return document
}

@c(_CGPDFDocumentCreateWithURL)
public func CGPDFDocumentCreateWithURL(_ url: Ref?) -> Ref? {
    guard let provider = CGDataProviderCreateWithURL(url) else { return nil }
    defer { ObjCRuntime.release(provider) }
    return CGPDFDocumentCreateWithProvider(provider)
}

@c(_CGPDFDocumentRetain) public func CGPDFDocumentRetain(_ document: Ref?) -> Ref? { ObjCRuntime.retain(document) }
@c(_CGPDFDocumentRelease) public func CGPDFDocumentRelease(_ document: Ref?) { ObjCRuntime.release(document) }

@c(_CGPDFDocumentGetNumberOfPages)
public func CGPDFDocumentGetNumberOfPages(_ document: Ref?) -> Int { CGPDFDocumentObject.states[document]?.pages.count ?? 0 }

/// The page (+0) of the number, counted from 1; NULL past the last.
@c(_CGPDFDocumentGetPage)
public func CGPDFDocumentGetPage(_ document: Ref?, _ number: Int) -> Ref? {
    guard let state = CGPDFDocumentObject.states[document], number >= 1, number <= state.pageObjects.count else { return nil }
    return state.pageObjects[number - 1]
}

@c(_CGPDFDocumentGetVersion)
public func CGPDFDocumentGetVersion(_ document: Ref?, _ major: UnsafeMutablePointer<Int32>?, _ minor: UnsafeMutablePointer<Int32>?) {
    let state = CGPDFDocumentObject.states[document]
    major?.pointee = state?.major ?? 0
    minor?.pointee = state?.minor ?? 0
}

@c(_CGPDFPageRetain) public func CGPDFPageRetain(_ page: Ref?) -> Ref? { ObjCRuntime.retain(page) }
@c(_CGPDFPageRelease) public func CGPDFPageRelease(_ page: Ref?) { ObjCRuntime.release(page) }

@c(_CGPDFPageGetPageNumber) public func CGPDFPageGetPageNumber(_ page: Ref?) -> Int { CGPDFPageObject.states[page]?.number ?? 0 }
@c(_CGPDFPageGetDocument) public func CGPDFPageGetDocument(_ page: Ref?) -> Ref? { CGPDFPageObject.states[page]?.document }

private func pageEntries(_ page: Ref?) -> (PDFDocumentState, [String: PDFObject])? {
    guard let state = CGPDFPageObject.states[page], let document = CGPDFDocumentObject.states[state.document],
          state.number <= document.pages.count else { return nil }
    return (document, document.pages[state.number - 1])
}

private func intersect(_ a: CGRect, _ b: CGRect) -> CGRect {
    let x0 = max(a.origin.x, b.origin.x), y0 = max(a.origin.y, b.origin.y)
    let x1 = min(a.origin.x + a.size.width, b.origin.x + b.size.width), y1 = min(a.origin.y + a.size.height, b.origin.y + b.size.height)
    guard x1 > x0, y1 > y0 else { return CGRect(origin: CGPoint(x: x0, y: y0), size: CGSize(width: 0, height: 0)) }
    return CGRect(origin: CGPoint(x: x0, y: y0), size: CGSize(width: x1 - x0, height: y1 - y0))
}

/// kCGPDFMediaBox 0, CropBox 1, BleedBox 2, TrimBox 3, ArtBox 4.
@DarwinC("_CGPDFPageGetBoxRect")
public func CGPDFPageGetBoxRect(_ page: Ref?, _ box: Int32) -> CGRect {
    let zero = CGRect(origin: CGPoint(x: 0, y: 0), size: CGSize(width: 0, height: 0))
    guard let (document, entries) = pageEntries(page) else { return zero }
    let media = document.rect(entries["MediaBox"])
        ?? CGRect(origin: CGPoint(x: 0, y: 0), size: CGSize(width: 612, height: 792))
    let crop = document.rect(entries["CropBox"]).map { intersect($0, media) } ?? media
    switch box {
    case 0: return media
    case 1: return crop
    case 2: return document.rect(entries["BleedBox"]).map { intersect($0, media) } ?? crop
    case 3: return document.rect(entries["TrimBox"]).map { intersect($0, media) } ?? crop
    case 4: return document.rect(entries["ArtBox"]).map { intersect($0, media) } ?? crop
    default: return zero
    }
}

@c(_CGPDFPageGetRotationAngle)
public func CGPDFPageGetRotationAngle(_ page: Ref?) -> Int32 {
    guard let (document, entries) = pageEntries(page), let rotate = document.resolve(entries["Rotate"])?.number else { return 0 }
    let quarter = Int(rotate / 90) % 4
    return Int32((quarter + 4) % 4 * 90)
}

/// The transform that puts one of the page's boxes in `rect`: turned by
/// the page's own rotation and `rotate` more degrees clockwise, a multiple
/// of 90, then centered. A box larger than `rect` is scaled down to fit,
/// by one factor when `preserveAspectRatio` is set; a smaller one is left
/// its size, as Quartz leaves it.
@DarwinC("_CGPDFPageGetDrawingTransform")
public func CGPDFPageGetDrawingTransform(_ page: Ref?, _ box: Int32, _ rect: CGRect, _ rotate: Int32,
                                         _ preserveAspectRatio: Bool) -> CGAffineTransform {
    let boxRect = CGPDFPageGetBoxRect(page, box)
    guard boxRect.size.width > 0, boxRect.size.height > 0 else { return CGAffineTransform(a: 1, b: 0, c: 0, d: 1, tx: 0, ty: 0) }
    let quarters = ((Int(CGPDFPageGetRotationAngle(page)) + Int(rotate)) / 90 % 4 + 4) % 4
    // A point's clockwise quarter turns about the origin.
    let turn: (a: CGFloat, b: CGFloat, c: CGFloat, d: CGFloat) = switch quarters {
    case 1: (0, -1, 1, 0)
    case 2: (-1, 0, 0, -1)
    case 3: (0, 1, -1, 0)
    default: (1, 0, 0, 1)
    }
    let turned = quarters % 2 == 1 ? CGSize(width: boxRect.size.height, height: boxRect.size.width) : boxRect.size
    var sx = min(1, rect.size.width / turned.width), sy = min(1, rect.size.height / turned.height)
    if preserveAspectRatio {
        sx = min(sx, sy)
        sy = sx
    }
    let fromX = boxRect.origin.x + boxRect.size.width / 2, fromY = boxRect.origin.y + boxRect.size.height / 2
    let toX = rect.origin.x + rect.size.width / 2, toY = rect.origin.y + rect.size.height / 2
    // The box's center to the origin, the turn, the scale, then to the rect's center.
    let a = turn.a * sx, b = turn.b * sy, c = turn.c * sx, d = turn.d * sy
    return CGAffineTransform(a: a, b: b, c: c, d: d, tx: toX - (fromX * a + fromY * c), ty: toY - (fromX * b + fromY * d))
}

/// A raster of the page's crop box at the PDF decoder's resolution, owned by the caller.
@c(__perryCGPDFPageCreateImage)
public func perryCGPDFPageCreateImage(_ page: Ref?) -> Ref? {
    guard let state = CGPDFPageObject.states[page], let document = CGPDFDocumentObject.states[state.document] else { return nil }
    var decoded = perry_decoded()
    guard document.bytes.withUnsafeBufferPointer({
        perry_pdf_decode_page($0.baseAddress, $0.count, Int32(state.number - 1), &decoded)
    }) != 0 else { return nil }
    defer { perry_decoded_free(&decoded) }
    guard let frame = decoded.frames?.pointee, let bytes = frame.rgba else { return nil }
    return Images.make(Bitmap(width: Int(frame.width), height: Int(frame.height), straight: bytes))
}

@c(_CGContextDrawPDFPage)
public func CGContextDrawPDFPage(_ context: Ref?, _ page: Ref?) {
    guard let image = perryCGPDFPageCreateImage(page) else { return }
    defer { ObjCRuntime.release(image) }
    CGContextDrawImage(context, CGPDFPageGetBoxRect(page, 1), image)
}

@DarwinC("_CGContextDrawPDFDocument")
public func CGContextDrawPDFDocument(_ context: Ref?, _ rect: CGRect, _ document: Ref?, _ page: Int32) {
    guard let image = perryCGPDFPageCreateImage(CGPDFDocumentGetPage(document, Int(page))) else { return }
    defer { ObjCRuntime.release(image) }
    CGContextDrawImage(context, rect, image)
}

import AppKitPrivate
import CPerryGeometry
import PerryObjCInterop

// The document methods belong to AppKit's category on NSAttributedString.
// A flat file holds the encoded text, a text package holds TXT.rtf and
// the files named by the attachment runs.
@ObjCCategory("NSAttributedStringDocuments")
extension NSAttributedString {
    @ObjCMethod("initWithRTFDFileWrapper:documentAttributes:")
    func initialize(rtfdFileWrapper wrapper: NSObject?, attributes: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> NSObject? {
        Self.readPackage(wrapper, attributes: attributes)
    }

    @ObjCMethod("initWithRTFD:documentAttributes:")
    func initialize(rtfd data: NSObject?, attributes: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> NSObject? {
        guard let data, let package = wrapper("initWithSerializedRepresentation:", contents: data) else { return nil }
        return Self.readPackage(package, attributes: attributes)
    }

    @ObjCMethod("containsAttachments")
    func containsAttachments() -> Bool {
        typealias Attribute = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafeMutableRawPointer?, UInt, UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer?
        let attribute = unsafeBitCast(ObjCRuntime.msgSend, to: Attribute.self)
        let length = UInt(Send.integer(objcObject, "length"))
        var index: UInt = 0
        while index < length {
            var range = NSRange(location: index, length: 1)
            if attribute(objcObject, ObjCRuntime.selector("attribute:atIndex:effectiveRange:"), "NSAttachment".objCArgument(), index, &range) != nil { return true }
            index = max(index + 1, range.location + range.length)
        }
        return false
    }

    private func documentPart(_ range: NSRange) -> NSObject? {
        typealias Part = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, NSRange) -> UnsafeMutableRawPointer?
        let length = UInt(Send.integer(objcObject, "length"))
        guard range.location <= length, range.length <= length - range.location else { return nil }
        return unsafeBitCast(ObjCRuntime.msgSend, to: Part.self)(objcObject, ObjCRuntime.selector("attributedSubstringFromRange:"), range).map(NSObject.init)
    }

    private func richText(_ range: NSRange, attributes: NSObject?, files: NSMutableDictionary?) -> NSData? {
        guard let part = documentPart(range) else { return nil }
        var document = RichTextDocument()
        let options = attributes?.as(NSDictionary.self)
        func number(_ key: String) -> Double? {
            options?.object(forKey: key).map { Send.double($0.objcObject, "doubleValue") }
        }
        document.leftMargin = number("LeftMargin")
        document.rightMargin = number("RightMargin")
        document.topMargin = number("TopMargin")
        document.bottomMargin = number("BottomMargin")
        for key in ["Author", "Title", "Subject", "Comment", "Company", "Copyright", "Editor"] {
            document.info[key.lowercased()] = options?.object(forKey: "NS" + key + "DocumentAttribute")?.stringValue
        }
        func color(_ value: NSColor) -> RichTextColor {
            RichTextColor(red: Double(value.red), green: Double(value.green), blue: Double(value.blue))
        }
        let runs = Text.runs(part, font: NSFont(name: "Helvetica", size: 12), color: nil).runs
        guard range.length == 0 || !runs.isEmpty else { return nil }
        for run in runs {
            var style = RichTextStyle()
            style.fontName = run.font.name
            style.size = Double(run.font.size)
            style.bold = run.font.bold
            style.italic = run.font.italic
            style.underline = run.underline ? 1 : 0
            style.strikethrough = run.strikethrough ? 1 : 0
            style.foreground = run.color.map(color)
            style.background = run.background.map(color)
            let dictionary = run.attributes?.as(NSDictionary.self)
            if let link = dictionary?.object(forKey: "NSLink") {
                if link.responds(to: "absoluteString") {
                    style.link = Send.object(link.objcObject, "absoluteString").map { String(objCArgument: $0) }
                } else if link.responds(to: "UTF8String") {
                    style.link = link.stringValue
                }
            }
            if let attachment = dictionary?.object(forKey: "NSAttachment") {
                guard let files, let wrapper = Send.object(attachment.objcObject, "fileWrapper").map(NSObject.init) else { return nil }
                let name = Send.object(wrapper.objcObject, "preferredFilename").map { String(objCArgument: $0) } ?? "attachment"
                guard !name.isEmpty, !name.contains("/"), name != ".", name != "..", name != "TXT.rtf" else { return nil }
                var key = name, suffix = 1
                while files.object(forKey: key) != nil { suffix += 1; key = "\(suffix)-\(name)" }
                files.set(wrapper, forKey: key)
                style.attachment = key
            }
            document.runs.append(RichTextRun(text: run.text, style: style))
        }
        return RichTextFormat.write(document).withUnsafeBytes { NSData.make(bytes: $0.baseAddress, length: UInt($0.count)) }
    }

    private func wrapper(_ selector: String, contents: NSObject) -> NSObject? {
        guard let allocated = Send.object(Classes.named("NSFileWrapper")?.pointer, "alloc"),
              let object = Send.object(allocated, selector, contents.objcObject) else { return nil }
        return NSObject(objcObject: object, ownership: .adopt)
    }

    @ObjCMethod("RTFFromRange:documentAttributes:")
    func rtf(from range: NSRange, attributes: NSObject?) -> NSObject? {
        richText(range, attributes: attributes, files: nil)
    }

    @ObjCMethod("RTFDFileWrapperFromRange:documentAttributes:")
    func rtfdWrapper(from range: NSRange, attributes: NSObject?) -> NSObject? {
        let files = NSMutableDictionary.empty()
        guard let data = richText(range, attributes: attributes, files: files),
              let text = wrapper("initRegularFileWithContents:", contents: data) else { return nil }
        files.set(text, forKey: "TXT.rtf")
        return wrapper("initDirectoryWithFileWrappers:", contents: files)
    }

    @ObjCMethod("RTFDFromRange:documentAttributes:")
    func rtfd(from range: NSRange, attributes: NSObject?) -> NSObject? {
        guard let package = rtfdWrapper(from: range, attributes: attributes) else { return nil }
        return Send.object(package.objcObject, "serializedRepresentation").map(NSObject.init)
    }

    @ObjCMethod("dataFromRange:documentAttributes:error:")
    func documentData(from range: NSRange, attributes: NSObject?, error: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> NSObject? {
        let options = attributes?.as(NSDictionary.self)
        switch options?.object(forKey: "DocumentType")?.stringValue {
        case "NSRTF": return rtf(from: range, attributes: attributes)
        case "NSRTFD": return rtfd(from: range, attributes: attributes)
        case "NSPlainText", nil:
            guard let part = documentPart(range), let text = Send.object(part.objcObject, "string") else { return nil }
            let encoding = options?.object(forKey: "CharacterEncoding").map { Send.integer($0.objcObject, "integerValue") } ?? 4
            typealias Encode = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, Int) -> UnsafeMutableRawPointer?
            return unsafeBitCast(ObjCRuntime.msgSend, to: Encode.self)(text, ObjCRuntime.selector("dataUsingEncoding:"), encoding).map(NSObject.init)
        default:
            error?.pointee = DocumentError.make(domain: "NSCocoaErrorDomain", code: 3328, userInfo: nil).objcObject
            return nil
        }
    }

    @ObjCMethod("fileWrapperFromRange:documentAttributes:error:")
    func documentWrapper(from range: NSRange, attributes: NSObject?, error: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> NSObject? {
        if attributes?.as(NSDictionary.self)?.object(forKey: "DocumentType")?.stringValue == "NSRTFD" {
            return rtfdWrapper(from: range, attributes: attributes)
        }
        guard let data = documentData(from: range, attributes: attributes, error: error) else { return nil }
        return wrapper("initRegularFileWithContents:", contents: data)
    }
}

extension NSAttributedString {
    static func readRichTextFile(_ path: String) -> NSObject? {
        guard !path.isEmpty else { return nil }
        if path.lowercased().hasSuffix(".rtfd") {
            guard let allocated = Send.object(Classes.named("NSFileWrapper")?.pointer, "alloc"),
                  let object = Send.object(allocated, "initWithPath:", path.objCArgument()) else { return nil }
            let wrapper = NSObject(objcObject: object, ownership: .adopt)
            return withExtendedLifetime(wrapper) {
                if Send.bool(object, "isDirectory") {
                    return readPackage(wrapper, attributes: nil)
                }
                guard Send.bool(object, "isRegularFile") else { return nil }
                return readRichText(Send.object(object, "regularFileContents"), files: nil, attributes: nil)
            }
        }
        let data = Send.object(Classes.named("NSData")?.pointer, "dataWithContentsOfFile:", path.objCArgument())
        return readRichText(data, files: nil, attributes: nil)
    }

    /// Reconstitute the runs using the same NSString attribute names the
    /// text view uses. Attachments refer to siblings of TXT.rtf.
    fileprivate static func readPackage(_ package: NSObject?, attributes: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> NSObject? {
        guard let files = Send.object(package?.objcObject, "fileWrappers").map(NSObject.init)?.as(NSDictionary.self),
              let text = files.object(forKey: "TXT.rtf") else { return nil }
        return readRichText(Send.object(text.objcObject, "regularFileContents"), files: files, attributes: attributes)
    }

    static func readRichText(_ object: UnsafeMutableRawPointer?, files: NSDictionary?,
                             attributes: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> NSObject? {
        guard let data = object.map(NSObject.init)?.as(NSData.self),
              let document = RichTextFormat.read(data.byteArray) else { return nil }
        let result = NSTextStorage(string: document.text)
        var start: UInt = 0
        func color(_ source: RichTextColor) -> NSColor {
            NSColor(red: CGFloat(source.red), green: CGFloat(source.green), blue: CGFloat(source.blue), alpha: 1)
        }
        for run in document.runs {
            let style = run.style
            let font = NSFont(name: style.fontName, size: CGFloat(style.size))
            font.bold = style.bold
            font.italic = style.italic
            let values = NSMutableDictionary.empty()
            values.set(font, forKey: "NSFont")
            if let foreground = style.foreground { values.set(color(foreground), forKey: "NSColor") }
            if let background = style.background { values.set(color(background), forKey: "NSBackgroundColor") }
            if style.underline != 0 { values.set(NSNumber.make(integer: style.underline), forKey: "NSUnderline") }
            if style.strikethrough != 0 { values.set(NSNumber.make(integer: style.strikethrough), forKey: "NSStrikethrough") }
            if let link = style.link { values.set(link.objCObject, forKey: "NSLink") }
            if let name = style.attachment, let wrapper = files?.object(forKey: name) {
                values.set(NSTextAttachment(fileWrapper: wrapper), forKey: "NSAttachment")
            }
            let length = UInt(run.text.utf16.count)
            result.setAttributes(values, range: NSRange(location: start, length: length))
            start += length
        }
        if let attributes {
            let dict = NSMutableDictionary.empty()
            dict.set((files == nil ? "NSRTF" : "NSRTFD").objCObject, forKey: "DocumentType")
            for (key, margin) in [("LeftMargin", document.leftMargin), ("RightMargin", document.rightMargin),
                                  ("TopMargin", document.topMargin), ("BottomMargin", document.bottomMargin)] {
                if let margin { dict.set(NSNumber.make(double: margin), forKey: key) }
            }
            for key in ["Author", "Title", "Subject", "Comment", "Company", "Copyright", "Editor"] {
                if let value = document.info[key.lowercased()] { dict.set(value.objCObject, forKey: "NS" + key + "DocumentAttribute") }
            }
            attributes.pointee = ObjCRuntime.autorelease(ObjCRuntime.retain(dict.objcObject))
        }
        return result.contents
    }
}

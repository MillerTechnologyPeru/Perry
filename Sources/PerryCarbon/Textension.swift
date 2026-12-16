import CPerryCarbon
import Glibc
import GraphiteControls
import GraphiteCore
import GraphiteText

// A user pane owns its callback addresses for the life of its ControlRef.
private final class Pane {
    var value: UserPane
    init(_ initial: Int16) { value = UserPane(initialValue: initial) }
}

@c(carbon_pane_create)
public func paneCreate(_ initial: Int16) -> UnsafeMutableRawPointer {
    Unmanaged.passRetained(Pane(initial)).toOpaque()
}

@c(carbon_pane_release)
public func paneRelease(_ pane: UnsafeMutableRawPointer) {
    Unmanaged<Pane>.fromOpaque(pane).release()
}

@c(carbon_pane_features)
public func paneFeatures(_ pane: UnsafeMutableRawPointer) -> UInt32 {
    Unmanaged<Pane>.fromOpaque(pane).takeUnretainedValue().value.features
}

@c(carbon_pane_get)
public func paneGet(_ pane: UnsafeMutableRawPointer, _ tag: UInt32, _ value: UnsafeMutablePointer<UInt>) -> Bool {
    guard let callback = Unmanaged<Pane>.fromOpaque(pane).takeUnretainedValue().value.callback(for: tag) else { return false }
    value.pointee = callback
    return true
}

@c(carbon_pane_set)
public func paneSet(_ pane: UnsafeMutableRawPointer, _ tag: UInt32, _ value: UInt) -> Bool {
    Unmanaged<Pane>.fromOpaque(pane).takeUnretainedValue().value.setCallback(value, for: tag)
}

// The Carbon host owns the views. Graphite owns the document and all
// positions, measured in UTF-16 units even for MacRoman input.
private func editor(_ pointer: UnsafeMutableRawPointer) -> TXNObject {
    Unmanaged<TXNObject>.fromOpaque(pointer).takeUnretainedValue()
}

private func rect(_ r: CPerryCarbon.Rect) -> GraphiteCore.Rect {
    .init(top: r.top, left: r.left, bottom: r.bottom, right: r.right)
}

@c(carbon_txn_create)
public func txnCreate(_ frame: UnsafePointer<CPerryCarbon.Rect>, _ options: UInt32) -> UnsafeMutableRawPointer {
    Unmanaged.passRetained(TXNObject(frame: rect(frame.pointee), options: .init(rawValue: options))).toOpaque()
}

@c(carbon_txn_release)
public func txnRelease(_ p: UnsafeMutableRawPointer) {
    Unmanaged<TXNObject>.fromOpaque(p).release()
}

@c(carbon_txn_bounds)
public func txnBounds(_ p: UnsafeMutableRawPointer, _ view: UnsafeMutablePointer<CPerryCarbon.Rect>?,
                      _ destination: UnsafeMutablePointer<Int32>?, _ text: UnsafeMutablePointer<Int32>?) {
    let model = editor(p)
    let r = model.view
    view?.pointee = .init(top: r.top, left: r.left, bottom: r.bottom, right: r.right)
    func store(_ bounds: TXNLongRect, in pointer: UnsafeMutablePointer<Int32>?) {
        guard let pointer else { return }
        pointer[0] = bounds.top
        pointer[1] = bounds.left
        pointer[2] = bounds.bottom
        pointer[3] = bounds.right
    }
    store(model.destination, in: destination)
    store(model.textBounds, in: text)
}

@c(carbon_txn_set_bounds)
public func txnSetBounds(_ p: UnsafeMutableRawPointer, _ view: UnsafePointer<CPerryCarbon.Rect>?,
                         _ destination: UnsafePointer<Int32>?) {
    editor(p).setRectBounds(view: view.map { rect($0.pointee) }, destination: destination.map {
        TXNLongRect(top: $0[0], left: $0[1], bottom: $0[2], right: $0[3])
    })
}

@c(carbon_txn_controls)
public func txnControls(_ p: UnsafeMutableRawPointer, _ clear: Bool, _ count: UInt32, _ tags: UnsafePointer<UInt32>?,
                        _ data: UnsafePointer<UInt>?, _ editable: UnsafeMutablePointer<Bool>) -> Bool {
    let model = editor(p)
    if clear { model.resetControls() }
    var supported = true
    if let tags, let data {
        for i in 0..<Int(count) where !model.setControl(tags[i], value: data[i]) { supported = false }
    }
    editable.pointee = !model.readOnly
    return supported
}

@c(carbon_txn_select)
public func txnSelect(_ p: UnsafeMutableRawPointer, _ start: UInt32, _ end: UInt32) -> Bool {
    editor(p).setSelection(from: start, to: end)
}

@c(carbon_txn_selection)
public func txnSelection(_ p: UnsafeMutableRawPointer, _ start: UnsafeMutablePointer<UInt>, _ length: UnsafeMutablePointer<UInt>) {
    let range = editor(p).selection
    start.pointee = UInt(range.lowerBound)
    length.pointee = UInt(range.count)
}

@c(carbon_txn_replace)
public func txnReplace(_ p: UnsafeMutableRawPointer, _ type: UInt32, _ bytes: UnsafeRawPointer?, _ size: UInt32,
                       _ start: UInt32, _ end: UInt32, _ location: UnsafeMutablePointer<UInt>,
                       _ length: UnsafeMutablePointer<UInt>) -> UnsafeMutableRawPointer? {
    guard let count = Int(exactly: size), count == 0 || bytes != nil else { return nil }
    let buffer = UnsafeRawBufferPointer(start: bytes, count: count)
    let decoded = type == 0x7574_6638 ? String(decoding: buffer, as: UTF8.self) : TXNObject.decode(buffer, type: type)
    guard let decoded, let range = editor(p).replace(from: start, to: end, with: decoded) else { return nil }
    location.pointee = UInt(range.lowerBound)
    length.pointee = UInt(range.count)
    return decoded.withCString { carbon_string($0) }
}

// MARK: - Editing

/// What AppKit's view has, which typing in it changes, made the document's.
@c(carbon_txn_sync)
public func txnSync(_ p: UnsafeMutableRawPointer, _ units: UnsafePointer<UInt16>?, _ count: UInt, _ start: UInt, _ length: UInt) {
    let model = editor(p), text = UnsafeBufferPointer(start: units, count: units == nil ? 0 : Int(count))
    if !model.units.elementsEqual(text) {
        model.replace(from: 0, to: TXNObject.endOffset, with: String(decoding: text, as: UTF16.self))
    }
    // An unpaired surrogate decodes as one unit, so the offsets still fit.
    let lower = min(Int(start), model.units.count), upper = min(lower + Int(length), model.units.count)
    model.setSelection(from: UInt32(lower), to: UInt32(upper))
}

@c(carbon_txn_set_text_bounds)
public func txnSetTextBounds(_ p: UnsafeMutableRawPointer, _ bounds: UnsafePointer<Int32>) {
    editor(p).setTextBounds(TXNLongRect(top: bounds[0], left: bounds[1], bottom: bounds[2], right: bounds[3]))
}

/// The range two offsets are, kTXNUseCurrentSelection for the selection's.
@c(carbon_txn_range)
public func txnRange(_ p: UnsafeMutableRawPointer, _ start: UnsafeMutablePointer<UInt32>, _ end: UnsafeMutablePointer<UInt32>) -> Bool {
    let model = editor(p)
    if start.pointee == UInt32.max {
        start.pointee = UInt32(model.selection.lowerBound)
        end.pointee = UInt32(model.selection.upperBound)
    }
    guard let range = model.range(from: start.pointee, to: end.pointee) else { return false }
    start.pointee = UInt32(range.lowerBound)
    end.pointee = UInt32(range.upperBound)
    return true
}

/// The word around a character, as a double click selects it, or the one
/// character that is no part of one.
@c(carbon_txn_word)
public func txnWord(_ p: UnsafeMutableRawPointer, _ offset: UInt32, _ start: UnsafeMutablePointer<UInt32>, _ end: UnsafeMutablePointer<UInt32>) {
    let units = editor(p).units
    func inWord(_ index: Int) -> Bool {
        // Half of a pair is a letter's or a symbol's: either stays whole.
        guard let scalar = Unicode.Scalar(units[index]) else { return true }
        return scalar.properties.isAlphabetic || scalar.properties.numericType != nil || scalar == "_" || scalar == "'" || scalar == "\u{2019}"
    }
    guard !units.isEmpty else {
        (start.pointee, end.pointee) = (0, 0)
        return
    }
    let at = min(Int(offset), units.count - 1)
    var lower = at, upper = at + 1
    if inWord(at) {
        while lower > 0, inWord(lower - 1) { lower -= 1 }
        while upper < units.count, inWord(upper) { upper += 1 }
    }
    start.pointee = UInt32(lower)
    end.pointee = UInt32(upper)
}

/// What a key down event's character and modifiers do to the text: the name
/// of one of AppKit's commands, or a string to insert, given back as NSString
/// either way. Nothing for a key that types nothing.
@c(carbon_txn_key)
public func txnKey(_ character: UInt8, _ modifiers: UInt16, _ isCommand: UnsafeMutablePointer<Bool>) -> UnsafeMutableRawPointer? {
    let command = modifiers & 0x100 != 0, shift = modifiers & 0x200 != 0, option = modifiers & 0x800 != 0
    let suffix = shift ? "AndModifySelection:" : ":"
    let action: String? = switch character {
    case 0x01: "moveToBeginningOfDocument" + suffix
    case 0x04: "moveToEndOfDocument" + suffix
    case 0x0B: "pageUp:"
    case 0x0C: "pageDown:"
    case 0x1C: (command ? "moveToLeftEndOfLine" : option ? "moveWordLeft" : "moveLeft") + suffix
    case 0x1D: (command ? "moveToRightEndOfLine" : option ? "moveWordRight" : "moveRight") + suffix
    case 0x1E: (command ? "moveToBeginningOfDocument" : "moveUp") + suffix
    case 0x1F: (command ? "moveToEndOfDocument" : "moveDown") + suffix
    case 0x08: command ? "deleteToBeginningOfLine:" : option ? "deleteWordBackward:" : "deleteBackward:"
    case 0x7F: option ? "deleteWordForward:" : "deleteForward:"
    case 0x03, 0x0D: "insertNewline:"
    case 0x09: "insertTab:"
    default: nil
    }
    isCommand.pointee = action != nil
    if let action { return action.withCString { carbon_string($0) } }
    guard !command, character >= 0x20 else { return nil }
    return withUnsafeBytes(of: character) { TXNObject.decode($0, type: 0x5445_5854) }?.withCString { carbon_string($0) }
}

// MARK: - Documents

/// A character as Mac OS Roman, a question mark for one it lacks.
private let romanByCharacter: [UInt16: UInt8] = {
    var table: [UInt16: UInt8] = [:]
    for byte in UInt8.min...UInt8.max {
        let unit = withUnsafeBytes(of: byte) { TXNObject.decode($0, type: 0x5445_5854) }?.utf16.first
        if let unit { table[unit] = byte }
    }
    return table
}()

/// Plain text as RTF. The view's styles aren't written: there is nothing here
/// that reads them back as RTF's.
private func richText(_ units: ArraySlice<UInt16>) -> [UInt8] {
    var out = Array("{\\rtf1\\mac\\ansicpg10000\\deff0{\\fonttbl\\f0\\fnil Helvetica;}\n\\pard\\f0\\fs24 ".utf8), afterReturn = false
    for unit in units {
        switch unit {
        case 0x0A where afterReturn: break
        case 0x0A, 0x0D: out += "\\par\n".utf8
        case 0x09: out += "\\tab ".utf8
        case 0x5C, 0x7B, 0x7D: out += [0x5C, UInt8(unit)]
        case 0x20..<0x7F: out.append(UInt8(unit))
        case 0x80...: out += "\\uc0\\u\(Int16(bitPattern: unit)) ".utf8
        default: break
        }
        afterReturn = unit == 0x0D
    }
    return out + "}".utf8
}

/// A range of the text as a document's bytes, in memory the caller frees:
/// 'TEXT', 'utxt', 'utf8' or 'RTF '. False for a type that isn't one.
@c(carbon_txn_encode)
public func txnEncode(_ p: UnsafeMutableRawPointer, _ type: UInt32, _ start: UInt32, _ end: UInt32,
                      _ out: UnsafeMutablePointer<UnsafeMutableRawPointer?>, _ size: UnsafeMutablePointer<UInt>) -> Bool {
    let model = editor(p)
    guard let range = model.range(from: start, to: end) else { return false }
    let units = model.units[range]
    let bytes: [UInt8]
    switch type {
    case 0x5445_5854: bytes = units.map { romanByCharacter[$0] ?? 0x3F }
    case 0x7574_7874: bytes = units.flatMap { unit in withUnsafeBytes(of: unit) { [UInt8]($0) } }
    case 0x7574_6638: bytes = Array(String(decoding: units, as: UTF16.self).utf8)
    case 0x5254_4620: bytes = richText(units)
    default: return false
    }
    guard let memory = malloc(max(1, bytes.count)) else { return false }
    memory.copyMemory(from: bytes, byteCount: bytes.count)
    out.pointee = memory
    size.pointee = UInt(bytes.count)
    return true
}

import CPerryCarbon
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

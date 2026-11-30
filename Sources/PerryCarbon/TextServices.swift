import GraphiteCore
import GraphiteEvents
import Synchronization

// The Text Services Manager's documents over Graphite's. A TSMDocumentID is
// a token this keeps the document by: an ID never made, or deleted, is a
// parameter error.

private let services = TextServices()
private let documents = Mutex<[UInt: TSMDocument]>([:])

private func document(_ id: UnsafeRawPointer?) throws(MacError) -> TSMDocument {
    guard let id, let document = documents.withLock({ $0[UInt(bitPattern: id)] }) else { throw .parameter }
    return document
}

/// OSErr NewTSMDocument(SInt16 numOfInterface, InterfaceTypeList,
/// TSMDocumentID *, SRefCon).
@c(_NewTSMDocument)
public func NewTSMDocument(_ count: Int16, _ interfaces: UnsafePointer<UInt32>?,
                           _ id: UnsafeMutablePointer<UnsafeRawPointer?>?, _ refCon: Int) -> Int16 {
    guard let id else { return MacError.parameter.osErr }
    let types = interfaces.map { pointer in (0..<max(Int(count), 0)).map { FourCharCode(rawValue: pointer[$0]) } } ?? []
    let made = services.newDocument(interfaces: types, refCon: refCon)
    let token = UnsafeMutableRawPointer.allocate(byteCount: 1, alignment: 1)
    documents.withLock { $0[UInt(bitPattern: token)] = made }
    id.pointee = UnsafeRawPointer(token)
    return 0
}

/// OSErr DeleteTSMDocument(TSMDocumentID).
@c(_DeleteTSMDocument)
public func DeleteTSMDocument(_ id: UnsafeRawPointer?) -> Int16 {
    osErr { () throws(MacError) in
        try services.delete(try document(id))
        documents.withLock { _ = $0.removeValue(forKey: UInt(bitPattern: id)) }
    }
}

/// OSErr ActivateTSMDocument(TSMDocumentID).
@c(_ActivateTSMDocument)
public func ActivateTSMDocument(_ id: UnsafeRawPointer?) -> Int16 {
    osErr { () throws(MacError) in try services.activate(try document(id)) }
}

/// OSErr DeactivateTSMDocument(TSMDocumentID).
@c(_DeactivateTSMDocument)
public func DeactivateTSMDocument(_ id: UnsafeRawPointer?) -> Int16 {
    osErr { () throws(MacError) in try services.deactivate(try document(id)) }
}

/// OSErr FixTSMDocument(TSMDocumentID).
@c(_FixTSMDocument)
public func FixTSMDocument(_ id: UnsafeRawPointer?) -> Int16 {
    osErr { () throws(MacError) in try services.fix(try document(id)) }
}

/// OSErr UseInputWindow(TSMDocumentID, Boolean). A null document sets it for
/// every document of the application, which has no effect here.
@c(_UseInputWindow)
public func UseInputWindow(_ id: UnsafeRawPointer?, _ useWindow: UInt8) -> Int16 {
    guard id != nil else { return 0 }
    return osErr { () throws(MacError) in try services.useInputWindow(try document(id), useWindow != 0) }
}

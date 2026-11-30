import Glibc
import PerryObjCInterop

// Mac apps' alone: armv7 runs only iOS apps, so it has none of this.
#if !arch(arm)
// PrintCore, the Printing Manager, which ApplicationServices re-exports and
// the loader maps here on every Mac architecture. There are no printers: a session's page
// formats and print settings answer as a fresh one would (US Letter, all
// pages, one-sided), and a document can't be begun, which sets the
// session's error to kPMNoDefaultPrinter, as AppKit's NSPrintOperation
// answers that nothing printed. NSPrintInfo's PMPrintSession, PMPageFormat
// and PMPrintSettings make these classes' objects with +new, so their state
// is made the first time a function is given one; a print info gives its
// page format its paper each time it hands it out.

private let noErr: Int32 = 0
/// kPMInvalidParameter.
private let paramErr: Int32 = -50
private let outOfScope: Int32 = -30871
private let noDefaultPrinter: Int32 = -30872
private let invalidPrintSettings: Int32 = -30875
private let invalidPageFormat: Int32 = -30876
private let invalidPrintSession: Int32 = -30879
private let noSuchEntry: Int32 = -30874
private let invalidPrinter: Int32 = -30880
private let invalidPaper: Int32 = -30897
private let keyNotFound: Int32 = -9589

/// The Printing Manager's CFTypeIDs.
let printSessionTypeID: UInt = 0x111, pageFormatTypeID: UInt = 0x112, printSettingsTypeID: UInt = 0x113
let paperTypeID: UInt = 0x119

final class PrintSessionState: @unchecked Sendable {
    /// What PMSessionError reports: kPMNoDefaultPrinter once a document
    /// was asked for, or what PMSessionSetError set.
    var error: Int32 = 0
}

final class PageFormatState: @unchecked Sendable {
    /// The paper, in points, and the part of it a printer can print on, as
    /// NSPrintInfo's paperSize and imageablePageBounds give them (the
    /// origin at the paper's bottom left): Perry's print info's US Letter
    /// with a quarter inch all round, until one says otherwise.
    var paperWidth = 612.0, paperHeight = 792.0
    var imageableX = 18.0, imageableY = 18.0, imageableWidth = 576.0, imageableHeight = 756.0
    /// The paper's name and identifier, as PMPaper gives them.
    var paperID = "na-letter", paperName = "US Letter"
    /// kPMPortrait (1) or kPMLandscape (2), which doesn't change the rects.
    var orientation: UInt16 = 1
    /// The PMPaper PMGetPageFormatPaper hands out, which the page format
    /// owns: made when first asked for, again after the paper changes.
    var paperObject: Ref?

    func copy(from other: PageFormatState) {
        (paperWidth, paperHeight) = (other.paperWidth, other.paperHeight)
        (imageableX, imageableY, imageableWidth, imageableHeight) = (other.imageableX, other.imageableY, other.imageableWidth, other.imageableHeight)
        (paperID, paperName, orientation) = (other.paperID, other.paperName, other.orientation)
        forgetPaper()
    }

    func forgetPaper() {
        if let paperObject { ObjCRuntime.release(paperObject) }
        paperObject = nil
    }

    deinit { forgetPaper() }
}

final class PrintSettingsState: @unchecked Sendable {
    var firstPage: UInt32 = 1
    /// kPMPrintAllPages (-1).
    var lastPage = UInt32.max
    var jobName: String?
    var copies: UInt32 = 1
    var collate = true
    /// kPMDuplexNone (1), kPMDuplexNoTumble (2) or kPMDuplexTumble (3).
    var duplex: UInt32 = 1
    /// PMPrintSettingsSetValue's values, retained, by key.
    var values: [String: Ref] = [:]

    deinit { values.values.forEach { ObjCRuntime.release($0) } }
}

/// A paper: its size in points, and the margins a printer can't print in
/// (top, left, bottom and right).
final class PaperState: @unchecked Sendable {
    let id: String, name: String
    let width: Double, height: Double
    let top: Double, left: Double, bottom: Double, right: Double

    init(id: String, name: String, width: Double, height: Double, top: Double, left: Double, bottom: Double, right: Double) {
        (self.id, self.name, self.width, self.height) = (id, name, width, height)
        (self.top, self.left, self.bottom, self.right) = (top, left, bottom, right)
    }
}

@ObjCClass("PMPaper")
public final class PMPaperObject: NSObject {
    static let states = StateTable<PaperState>()

    @ObjCMethod("dealloc")
    func dealloc() {
        PMPaperObject.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: PMPaperObject.objCClass.pointer)
    }

    @ObjCMethod("_cfTypeID") func cfTypeID() -> UInt { paperTypeID }
}

@ObjCClass("PMPrintSession")
public final class PMPrintSessionObject: NSObject {
    static let states = StateTable<PrintSessionState>()

    @ObjCMethod("dealloc")
    func dealloc() {
        PMPrintSessionObject.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: PMPrintSessionObject.objCClass.pointer)
    }

    @ObjCMethod("_cfTypeID") func cfTypeID() -> UInt { printSessionTypeID }
}

@ObjCClass("PMPageFormat")
public final class PMPageFormatObject: NSObject {
    static let states = StateTable<PageFormatState>()

    @ObjCMethod("dealloc")
    func dealloc() {
        PMPageFormatObject.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: PMPageFormatObject.objCClass.pointer)
    }

    @ObjCMethod("_cfTypeID") func cfTypeID() -> UInt { pageFormatTypeID }

    /// NSPrintInfo's paper, which AppKit's print info sends as it hands
    /// the page format out.
    @ObjCMethod("_perrySetPaperWidth:height:imageableX:imageableY:imageableWidth:imageableHeight:")
    func setPaper(width: Double, height: Double, imageableX: Double, imageableY: Double, imageableWidth: Double, imageableHeight: Double) {
        guard let state = Printing.pageFormat(objcObject), width > 0, height > 0, imageableWidth > 0, imageableHeight > 0 else { return }
        if (state.paperWidth, state.paperHeight) != (width, height) || (state.imageableX, state.imageableY) != (imageableX, imageableY) ||
            (state.imageableWidth, state.imageableHeight) != (imageableWidth, imageableHeight) { state.forgetPaper() }
        (state.paperWidth, state.paperHeight) = (width, height)
        (state.imageableX, state.imageableY, state.imageableWidth, state.imageableHeight) = (imageableX, imageableY, imageableWidth, imageableHeight)
    }
}

@ObjCClass("PMPrintSettings")
public final class PMPrintSettingsObject: NSObject {
    static let states = StateTable<PrintSettingsState>()

    @ObjCMethod("dealloc")
    func dealloc() {
        PMPrintSettingsObject.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: PMPrintSettingsObject.objCClass.pointer)
    }

    @ObjCMethod("_cfTypeID") func cfTypeID() -> UInt { printSettingsTypeID }
}

enum Printing {
    static func session(_ object: Ref?) -> PrintSessionState? {
        state(object, PMPrintSessionObject.objCClass, PMPrintSessionObject.states, PrintSessionState.init)
    }

    static func pageFormat(_ object: Ref?) -> PageFormatState? {
        state(object, PMPageFormatObject.objCClass, PMPageFormatObject.states, PageFormatState.init)
    }

    static func settings(_ object: Ref?) -> PrintSettingsState? {
        state(object, PMPrintSettingsObject.objCClass, PMPrintSettingsObject.states, PrintSettingsState.init)
    }

    /// The object's state, made the first time for one of the class that
    /// was made with +new rather than a Create function.
    private static func state<State: AnyObject>(_ object: Ref?, _ cls: ObjCClass, _ table: StateTable<State>, _ make: () -> State) -> State? {
        guard let object else { return nil }
        if let state = table[object] { return state }
        guard NSObject(objCArgument: object).isKind(of: cls) else { return nil }
        let state = make()
        table.set(object, state)
        return state
    }

    nonisolated(unsafe) static var warned = false

    /// Says once that nothing prints here.
    static func warnNoPrinter() {
        guard !warned else { return }
        warned = true
        let line = "perry: CoreGraphics: no printer here; nothing printed\n"
        line.withCString { _ = write(2, $0, strlen($0)) }
    }
}

/// Writes a PMRect: top, left, bottom and right, doubles.
private func store(_ rect: UnsafeMutableRawPointer, top: Double, left: Double, bottom: Double, right: Double) {
    rect.storeBytes(of: top, as: Double.self)
    rect.storeBytes(of: left, toByteOffset: 8, as: Double.self)
    rect.storeBytes(of: bottom, toByteOffset: 16, as: Double.self)
    rect.storeBytes(of: right, toByteOffset: 24, as: Double.self)
}

// MARK: Objects

@c(_PMRetain)
public func PMRetain(_ object: Ref?) -> Int32 {
    _ = ObjCRuntime.retain(object)
    return noErr
}

@c(_PMRelease)
public func PMRelease(_ object: Ref?) -> Int32 {
    ObjCRuntime.release(object)
    return noErr
}

@c(_PMCreateSession)
public func PMCreateSession(_ session: UnsafeMutablePointer<Ref?>?) -> Int32 {
    guard let session else { return paramErr }
    session.pointee = makeObject(PMPrintSessionObject.objCClass, PMPrintSessionObject.states, PrintSessionState())
    return noErr
}

@c(_PMCreatePageFormat)
public func PMCreatePageFormat(_ format: UnsafeMutablePointer<Ref?>?) -> Int32 {
    guard let format else { return paramErr }
    format.pointee = makeObject(PMPageFormatObject.objCClass, PMPageFormatObject.states, PageFormatState())
    return noErr
}

@c(_PMCreatePrintSettings)
public func PMCreatePrintSettings(_ settings: UnsafeMutablePointer<Ref?>?) -> Int32 {
    guard let settings else { return paramErr }
    settings.pointee = makeObject(PMPrintSettingsObject.objCClass, PMPrintSettingsObject.states, PrintSettingsState())
    return noErr
}

// MARK: Sessions

@c(_PMSessionError) public func PMSessionError(_ session: Ref?) -> Int32 { Printing.session(session)?.error ?? invalidPrintSession }

@c(_PMSessionSetError)
public func PMSessionSetError(_ session: Ref?, _ error: Int32) -> Int32 {
    guard let state = Printing.session(session) else { return invalidPrintSession }
    state.error = error
    return noErr
}

/// Valid as they are: `changed` is false.
@c(_PMSessionValidatePageFormat)
public func PMSessionValidatePageFormat(_ session: Ref?, _ format: Ref?, _ changed: UnsafeMutablePointer<UInt8>?) -> Int32 {
    changed?.pointee = 0
    guard Printing.session(session) != nil else { return invalidPrintSession }
    return Printing.pageFormat(format) == nil ? invalidPageFormat : noErr
}

@c(_PMSessionValidatePrintSettings)
public func PMSessionValidatePrintSettings(_ session: Ref?, _ settings: Ref?, _ changed: UnsafeMutablePointer<UInt8>?) -> Int32 {
    changed?.pointee = 0
    guard Printing.session(session) != nil else { return invalidPrintSession }
    return Printing.settings(settings) == nil ? invalidPrintSettings : noErr
}

/// No printer to send it to: kPMNoDefaultPrinter, which the session keeps
/// as its error.
@c(_PMSessionBeginCGDocumentNoDialog)
public func PMSessionBeginCGDocumentNoDialog(_ session: Ref?, _ settings: Ref?, _ format: Ref?) -> Int32 {
    guard let state = Printing.session(session) else { return invalidPrintSession }
    guard Printing.settings(settings) != nil else { return invalidPrintSettings }
    guard Printing.pageFormat(format) != nil else { return invalidPageFormat }
    Printing.warnNoPrinter()
    state.error = noDefaultPrinter
    return noDefaultPrinter
}

/// No document is ever begun, so pages and its end are out of scope.
@c(_PMSessionEndDocumentNoDialog)
public func PMSessionEndDocumentNoDialog(_ session: Ref?) -> Int32 { Printing.session(session) == nil ? invalidPrintSession : outOfScope }

@c(_PMSessionBeginPageNoDialog)
public func PMSessionBeginPageNoDialog(_ session: Ref?, _ format: Ref?, _ pageFrame: UnsafeRawPointer?) -> Int32 {
    Printing.session(session) == nil ? invalidPrintSession : outOfScope
}

@c(_PMSessionEndPageNoDialog)
public func PMSessionEndPageNoDialog(_ session: Ref?) -> Int32 { Printing.session(session) == nil ? invalidPrintSession : outOfScope }

/// No page to draw into: NULL.
@c(_PMSessionGetCGGraphicsContext)
public func PMSessionGetCGGraphicsContext(_ session: Ref?, _ context: UnsafeMutablePointer<Ref?>?) -> Int32 {
    guard let context else { return paramErr }
    context.pointee = nil
    return Printing.session(session) == nil ? invalidPrintSession : outOfScope
}

// MARK: Page formats

/// The printable part of the page, its top left at the origin, y down.
@c(_PMGetAdjustedPageRect)
public func PMGetAdjustedPageRect(_ format: Ref?, _ pageRect: UnsafeMutableRawPointer?) -> Int32 {
    guard let pageRect else { return paramErr }
    guard let state = Printing.pageFormat(format) else { return invalidPageFormat }
    store(pageRect, top: 0, left: 0, bottom: state.imageableHeight, right: state.imageableWidth)
    return noErr
}

/// The paper, from the same origin: the margins above and to the left of
/// the printable part are negative.
@c(_PMGetAdjustedPaperRect)
public func PMGetAdjustedPaperRect(_ format: Ref?, _ paperRect: UnsafeMutableRawPointer?) -> Int32 {
    guard let paperRect else { return paramErr }
    guard let state = Printing.pageFormat(format) else { return invalidPageFormat }
    let top = -(state.paperHeight - state.imageableY - state.imageableHeight), left = -state.imageableX
    store(paperRect, top: top, left: left, bottom: top + state.paperHeight, right: left + state.paperWidth)
    return noErr
}

// MARK: Print settings

/// kPMDuplexNone (1) until another is set.
@c(_PMGetDuplex)
public func PMGetDuplex(_ settings: Ref?, _ duplex: UnsafeMutablePointer<UInt32>?) -> Int32 {
    guard let duplex else { return paramErr }
    guard let state = Printing.settings(settings) else { return invalidPrintSettings }
    duplex.pointee = state.duplex
    return noErr
}

@c(_PMGetFirstPage)
public func PMGetFirstPage(_ settings: Ref?, _ first: UnsafeMutablePointer<UInt32>?) -> Int32 {
    guard let first else { return paramErr }
    guard let state = Printing.settings(settings) else { return invalidPrintSettings }
    first.pointee = state.firstPage
    return noErr
}

@c(_PMGetLastPage)
public func PMGetLastPage(_ settings: Ref?, _ last: UnsafeMutablePointer<UInt32>?) -> Int32 {
    guard let last else { return paramErr }
    guard let state = Printing.settings(settings) else { return invalidPrintSettings }
    last.pointee = state.lastPage
    return noErr
}

@c(_PMPrintSettingsSetJobName)
public func PMPrintSettingsSetJobName(_ settings: Ref?, _ name: Ref?) -> Int32 {
    guard let name else { return paramErr }
    guard let state = Printing.settings(settings) else { return invalidPrintSettings }
    state.jobName = String(objCArgument: name)
    return noErr
}
@c(_PMSetDuplex)
public func PMSetDuplex(_ settings: Ref?, _ duplex: UInt32) -> Int32 {
    guard let state = Printing.settings(settings) else { return invalidPrintSettings }
    guard (1...3).contains(duplex) else { return paramErr }
    state.duplex = duplex
    return noErr
}

/// Pages are taken as given: a last page before the first is the caller's.
@c(_PMSetFirstPage)
public func PMSetFirstPage(_ settings: Ref?, _ first: UInt32, _ lock: UInt8) -> Int32 {
    guard let state = Printing.settings(settings) else { return invalidPrintSettings }
    state.firstPage = first
    return noErr
}

@c(_PMSetLastPage)
public func PMSetLastPage(_ settings: Ref?, _ last: UInt32, _ lock: UInt8) -> Int32 {
    guard let state = Printing.settings(settings) else { return invalidPrintSettings }
    state.lastPage = last
    return noErr
}

@c(_PMSetCopies)
public func PMSetCopies(_ settings: Ref?, _ copies: UInt32, _ lock: UInt8) -> Int32 {
    guard let state = Printing.settings(settings) else { return invalidPrintSettings }
    state.copies = copies
    return noErr
}

@c(_PMGetCopies)
public func PMGetCopies(_ settings: Ref?, _ copies: UnsafeMutablePointer<UInt32>?) -> Int32 {
    guard let copies else { return paramErr }
    guard let state = Printing.settings(settings) else { return invalidPrintSettings }
    copies.pointee = state.copies
    return noErr
}

@c(_PMSetCollate)
public func PMSetCollate(_ settings: Ref?, _ collate: UInt8) -> Int32 {
    guard let state = Printing.settings(settings) else { return invalidPrintSettings }
    state.collate = collate != 0
    return noErr
}

@c(_PMGetCollate)
public func PMGetCollate(_ settings: Ref?, _ collate: UnsafeMutablePointer<UInt8>?) -> Int32 {
    guard let collate else { return paramErr }
    guard let state = Printing.settings(settings) else { return invalidPrintSettings }
    collate.pointee = state.collate ? 1 : 0
    return noErr
}

/// A value under a key, retained; NULL takes the key's away.
@c(_PMPrintSettingsSetValue)
public func PMPrintSettingsSetValue(_ settings: Ref?, _ key: Ref?, _ value: Ref?, _ locked: UInt8) -> Int32 {
    guard let key else { return paramErr }
    guard let state = Printing.settings(settings) else { return invalidPrintSettings }
    let name = String(objCArgument: key)
    if let old = state.values[name] { ObjCRuntime.release(old) }
    state.values[name] = value.flatMap { ObjCRuntime.retain($0) }
    return noErr
}

/// The value under a key, which the settings own; kPMKeyNotFound for none.
@c(_PMPrintSettingsGetValue)
public func PMPrintSettingsGetValue(_ settings: Ref?, _ key: Ref?, _ value: UnsafeMutablePointer<Ref?>?) -> Int32 {
    guard let key, let value else { return paramErr }
    guard let state = Printing.settings(settings) else { return invalidPrintSettings }
    value.pointee = state.values[String(objCArgument: key)]
    return value.pointee == nil ? keyNotFound : noErr
}

// MARK: Papers

private func makePaper(_ state: PaperState) -> Ref { makeObject(PMPaperObject.objCClass, PMPaperObject.states, state) }

/// A paper of a size and margins, for any printer (or none).
@c(_PMPaperCreateCustom)
public func PMPaperCreateCustom(_ printer: Ref?, _ id: Ref?, _ name: Ref?, _ width: Double, _ height: Double,
                                _ margins: UnsafePointer<Double>?, _ paper: UnsafeMutablePointer<Ref?>?) -> Int32 {
    guard let id, let name, let margins, let paper, width > 0, height > 0 else { return paramErr }
    paper.pointee = makePaper(PaperState(id: String(objCArgument: id), name: String(objCArgument: name), width: width, height: height,
                                         top: margins[0], left: margins[1], bottom: margins[2], right: margins[3]))
    return noErr
}

@c(_PMPaperGetWidth)
public func PMPaperGetWidth(_ paper: Ref?, _ width: UnsafeMutablePointer<Double>?) -> Int32 {
    guard let width else { return paramErr }
    guard let state = PMPaperObject.states[paper] else { return invalidPaper }
    width.pointee = state.width
    return noErr
}

@c(_PMPaperGetHeight)
public func PMPaperGetHeight(_ paper: Ref?, _ height: UnsafeMutablePointer<Double>?) -> Int32 {
    guard let height else { return paramErr }
    guard let state = PMPaperObject.states[paper] else { return invalidPaper }
    height.pointee = state.height
    return noErr
}

/// Top, left, bottom and right.
@c(_PMPaperGetMargins)
public func PMPaperGetMargins(_ paper: Ref?, _ margins: UnsafeMutablePointer<Double>?) -> Int32 {
    guard let margins else { return paramErr }
    guard let state = PMPaperObject.states[paper] else { return invalidPaper }
    (margins[0], margins[1], margins[2], margins[3]) = (state.top, state.left, state.bottom, state.right)
    return noErr
}

@c(_PMPaperGetID)
public func PMPaperGetID(_ paper: Ref?, _ id: UnsafeMutablePointer<Ref?>?) -> Int32 {
    guard let id else { return paramErr }
    guard let state = PMPaperObject.states[paper] else { return invalidPaper }
    id.pointee = state.id.objCReturnValue()
    return noErr
}

/// A paper's name in its printer's PPD: no printer, no PPD.
@c(_PMPaperGetPPDPaperName)
public func PMPaperGetPPDPaperName(_ paper: Ref?, _ name: UnsafeMutablePointer<Ref?>?) -> Int32 {
    guard let name else { return paramErr }
    name.pointee = nil
    return PMPaperObject.states[paper] == nil ? invalidPaper : noSuchEntry
}

// MARK: Page formats and their papers

/// Sets a page format to a paper: its size, and the part inside its margins
/// (from the paper's bottom left, as NSPrintInfo's bounds are).
private func setPaper(_ format: PageFormatState, _ paper: PaperState) {
    format.forgetPaper()
    (format.paperWidth, format.paperHeight) = (paper.width, paper.height)
    (format.imageableX, format.imageableY) = (paper.left, paper.bottom)
    format.imageableWidth = paper.width - paper.left - paper.right
    format.imageableHeight = paper.height - paper.top - paper.bottom
    (format.paperID, format.paperName) = (paper.id, paper.name)
}

@c(_PMCreatePageFormatWithPMPaper)
public func PMCreatePageFormatWithPMPaper(_ format: UnsafeMutablePointer<Ref?>?, _ paper: Ref?) -> Int32 {
    guard let format else { return paramErr }
    guard let paperState = PMPaperObject.states[paper] else { return invalidPaper }
    let state = PageFormatState()
    setPaper(state, paperState)
    format.pointee = makeObject(PMPageFormatObject.objCClass, PMPageFormatObject.states, state)
    return noErr
}

/// The page format's paper, which it owns: a paper of its size and margins.
@c(_PMGetPageFormatPaper)
public func PMGetPageFormatPaper(_ format: Ref?, _ paper: UnsafeMutablePointer<Ref?>?) -> Int32 {
    guard let paper else { return paramErr }
    guard let state = Printing.pageFormat(format) else { return invalidPageFormat }
    if state.paperObject == nil {
        let top = state.paperHeight - state.imageableY - state.imageableHeight
        let right = state.paperWidth - state.imageableX - state.imageableWidth
        state.paperObject = makePaper(PaperState(id: state.paperID, name: state.paperName, width: state.paperWidth, height: state.paperHeight,
                                                 top: top, left: state.imageableX, bottom: state.imageableY, right: right))
    }
    paper.pointee = state.paperObject
    return noErr
}

@c(_PMCopyPageFormat)
public func PMCopyPageFormat(_ source: Ref?, _ destination: Ref?) -> Int32 {
    guard let from = Printing.pageFormat(source), let to = Printing.pageFormat(destination) else { return invalidPageFormat }
    to.copy(from: from)
    return noErr
}

@c(_PMGetOrientation)
public func PMGetOrientation(_ format: Ref?, _ orientation: UnsafeMutablePointer<UInt16>?) -> Int32 {
    guard let orientation else { return paramErr }
    guard let state = Printing.pageFormat(format) else { return invalidPageFormat }
    orientation.pointee = state.orientation
    return noErr
}

/// kPMPortrait (1), kPMLandscape (2), and their reverses (3, 4).
@c(_PMSetOrientation)
public func PMSetOrientation(_ format: Ref?, _ orientation: UInt16, _ lock: UInt8) -> Int32 {
    guard let state = Printing.pageFormat(format) else { return invalidPageFormat }
    guard (1...4).contains(orientation) else { return paramErr }
    state.orientation = orientation
    return noErr
}

// MARK: Printers

/// There are no printers here: none has an identifier, and a session has
/// no current one (kPMNoDefaultPrinter).
@c(_PMPrinterCreateFromPrinterID)
public func PMPrinterCreateFromPrinterID(_ id: Ref?) -> Ref? { nil }

@c(_PMPrinterGetID)
public func PMPrinterGetID(_ printer: Ref?) -> Ref? { nil }

@c(_PMPrinterGetPaperList)
public func PMPrinterGetPaperList(_ printer: Ref?, _ list: UnsafeMutablePointer<Ref?>?) -> Int32 {
    list?.pointee = nil
    return invalidPrinter
}

@c(_PMPrinterGetPrinterResolutionCount)
public func PMPrinterGetPrinterResolutionCount(_ printer: Ref?, _ count: UnsafeMutablePointer<UInt32>?) -> Int32 {
    count?.pointee = 0
    return invalidPrinter
}

@c(_PMPrinterGetIndexedPrinterResolution)
public func PMPrinterGetIndexedPrinterResolution(_ printer: Ref?, _ index: UInt32, _ resolution: UnsafeMutableRawPointer?) -> Int32 {
    invalidPrinter
}

@c(_PMPrinterSetOutputResolution)
public func PMPrinterSetOutputResolution(_ printer: Ref?, _ settings: Ref?, _ resolution: UnsafeRawPointer?) -> Int32 { invalidPrinter }

@c(_PMSessionGetCurrentPrinter)
public func PMSessionGetCurrentPrinter(_ session: Ref?, _ printer: UnsafeMutablePointer<Ref?>?) -> Int32 {
    guard let printer else { return paramErr }
    printer.pointee = nil
    return Printing.session(session) == nil ? invalidPrintSession : noDefaultPrinter
}

@c(_PMSessionSetCurrentPMPrinter)
public func PMSessionSetCurrentPMPrinter(_ session: Ref?, _ printer: Ref?) -> Int32 {
    Printing.session(session) == nil ? invalidPrintSession : invalidPrinter
}

/// Where a document would go (a printer, a file, a preview): taken, as
/// nothing is sent anywhere.
@c(_PMSessionSetDestination)
public func PMSessionSetDestination(_ session: Ref?, _ settings: Ref?, _ destination: UInt16, _ format: Ref?, _ location: Ref?) -> Int32 {
    guard Printing.session(session) != nil else { return invalidPrintSession }
    return Printing.settings(settings) == nil ? invalidPrintSettings : noErr
}
#endif

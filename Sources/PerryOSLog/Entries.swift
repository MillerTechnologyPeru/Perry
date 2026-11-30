import Glibc
import PerryObjCInterop

// OSLog's entries. A store gives OSLogEntryLog for each message; this
// process records no activities, signposts or boundaries, whose classes
// are here for programs that check an entry's class.

/// The process's name and identifier, as each entry gives them.
enum Process {
    static let name = NSProcessInfo.current().processName()
    static let identifier = getpid()
}

@ObjCClass("OSLogEntry")
open class OSLogEntry: NSObject {
    var message = Message()

    @ObjCMethod("init") public required override init() { super.init() }

    @ObjCMethod("composedMessage") func composedMessage() -> String { message.text }
    @ObjCMethod("date") func date() -> NSDate { NSDate.make(timeIntervalSince1970: message.time) }
    /// OSLogEntryStoreCategoryUndefined: nothing here is stored past the
    /// process.
    @ObjCMethod("storeCategory") func storeCategory() -> Int { 0 }
}

@ObjCClass("OSLogEntryLog")
open class OSLogEntryLog: OSLogEntry {
    @ObjCMethod("level") func level() -> Int { message.level }

    // OSLogEntryFromProcess
    @ObjCMethod("activityIdentifier") func activityIdentifier() -> UInt64 { 0 }
    @ObjCMethod("process") func process() -> String { Process.name }
    @ObjCMethod("processIdentifier") func processIdentifier() -> Int32 { Process.identifier }
    /// The library that logged it, which is not recorded: the process.
    @ObjCMethod("sender") func sender() -> String { Process.name }
    @ObjCMethod("threadIdentifier") func threadIdentifier() -> UInt64 { message.thread }

    // OSLogEntryWithPayload
    @ObjCMethod("category") func category() -> String { message.category }
    @ObjCMethod("subsystem") func subsystem() -> String { message.subsystem }
    @ObjCMethod("formatString") func formatString() -> String { message.format }
    @ObjCMethod("components") func components() -> NSMutableArray {
        NSMutableArray.of(message.parts.map { part in
            let component = OSLogMessageComponent()
            component.part = part
            return component
        })
    }
}

@ObjCClass("OSLogEntryActivity")
open class OSLogEntryActivity: OSLogEntry {
    @ObjCMethod("parentActivityIdentifier") func parentActivityIdentifier() -> UInt64 { 0 }
    @ObjCMethod("activityIdentifier") func activityIdentifier() -> UInt64 { 0 }
    @ObjCMethod("process") func process() -> String { Process.name }
    @ObjCMethod("processIdentifier") func processIdentifier() -> Int32 { Process.identifier }
    @ObjCMethod("sender") func sender() -> String { Process.name }
    @ObjCMethod("threadIdentifier") func threadIdentifier() -> UInt64 { message.thread }
}

@ObjCClass("OSLogEntrySignpost")
open class OSLogEntrySignpost: OSLogEntry {
    @ObjCMethod("signpostIdentifier") func signpostIdentifier() -> UInt64 { 0 }
    @ObjCMethod("signpostName") func signpostName() -> String { "" }
    /// OSLogEntrySignpostTypeUndefined.
    @ObjCMethod("signpostType") func signpostType() -> Int { 0 }
    @ObjCMethod("activityIdentifier") func activityIdentifier() -> UInt64 { 0 }
    @ObjCMethod("process") func process() -> String { Process.name }
    @ObjCMethod("processIdentifier") func processIdentifier() -> Int32 { Process.identifier }
    @ObjCMethod("sender") func sender() -> String { Process.name }
    @ObjCMethod("threadIdentifier") func threadIdentifier() -> UInt64 { message.thread }
    @ObjCMethod("category") func category() -> String { message.category }
    @ObjCMethod("subsystem") func subsystem() -> String { message.subsystem }
    @ObjCMethod("formatString") func formatString() -> String { message.format }
    @ObjCMethod("components") func components() -> NSMutableArray { NSMutableArray.empty() }
}

@ObjCClass("OSLogEntryBoundary")
open class OSLogEntryBoundary: OSLogEntry {}

/// A part of a message: the format before a placeholder, the placeholder,
/// and its argument as the category says it reads.
@ObjCClass("OSLogMessageComponent")
open class OSLogMessageComponent: NSObject {
    var part = MessagePart()

    @ObjCMethod("init") public required override init() { super.init() }

    @ObjCMethod("formatSubstring") func formatSubstring() -> String { part.substring }
    @ObjCMethod("placeholder") func placeholder() -> String { part.placeholder }
    @ObjCMethod("argumentCategory") func argumentCategory() -> Int { part.category }
    /// Data arguments (%P) are not decoded.
    @ObjCMethod("argumentDataValue") func argumentDataValue() -> NSObject? { nil }
    @ObjCMethod("argumentDoubleValue") func argumentDoubleValue() -> Double { part.category == 2 ? part.double : 0 }
    @ObjCMethod("argumentInt64Value") func argumentInt64Value() -> Int64 { part.category == 3 ? part.integer : 0 }
    @ObjCMethod("argumentUInt64Value") func argumentUInt64Value() -> UInt64 {
        part.category == 5 ? UInt64(bitPattern: part.integer) : 0
    }
    @ObjCMethod("argumentStringValue") func argumentStringValue() -> String? { part.category == 4 ? part.string : nil }

    @ObjCMethod("argumentNumberValue")
    func argumentNumberValue() -> NSNumber? {
        switch part.category {
        case 2: NSNumber.make(double: part.double)
        case 3: NSNumber.make(longLong: part.integer)
        case 5: NSNumber.make(unsignedLongLong: UInt64(bitPattern: part.integer))
        default: nil
        }
    }
}

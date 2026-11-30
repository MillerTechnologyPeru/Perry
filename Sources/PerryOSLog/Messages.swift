import Glibc
import PerryObjCInterop

// The messages this process logged, as libdispatch's provider keeps them
// (Sources/PerryDispatch/Logging.swift): each has a sequence number, and
// the oldest are dropped past a limit.

/// A component of a message: OSLogMessageComponent's values.
struct MessagePart {
    var substring = ""
    var placeholder = ""
    var category = 0
    var integer: Int64 = 0
    var double = 0.0
    var string: String?
}

/// A logged message.
final class Message {
    var time = 0.0
    var type: UInt8 = 0
    var subsystem = ""
    var category = ""
    var format = ""
    var text = ""
    var thread: UInt64 = 0
    var parts: [MessagePart] = []

    /// OSLogEntryLogLevel for an os_log_type_t: debug 1, info 2, notice 3
    /// (OS_LOG_TYPE_DEFAULT), error 4, fault 5.
    var level: Int {
        switch type {
        case 0: 3
        case 1: 2
        case 2: 1
        case 16: 4
        case 17: 5
        default: 0
        }
    }
}

enum Messages {
    typealias Records = @convention(c) (UnsafeMutablePointer<Int>?, UnsafeMutablePointer<Int>?) -> Void
    typealias Visit = @convention(c) (UnsafeMutableRawPointer?, Double, UInt8, UnsafePointer<CChar>, UnsafePointer<CChar>,
                                      UnsafePointer<CChar>, UnsafePointer<CChar>, UInt64, Int) -> Void
    typealias VisitPart = @convention(c) (UnsafeMutableRawPointer?, UnsafePointer<CChar>, UnsafePointer<CChar>, Int, Int64,
                                          Double, UnsafePointer<CChar>?) -> Void
    typealias Record = @convention(c) (Int, UnsafeMutableRawPointer?, Visit, VisitPart) -> Bool

    nonisolated(unsafe) static var records: Records?
    nonisolated(unsafe) static var record: Record?

    /// The sequence numbers of the messages kept now.
    static var kept: Range<Int> {
        var first = 0, end = 0
        records?(&first, &end)
        return first..<max(first, end)
    }

    /// The message with this sequence number, nil once it is dropped.
    static func message(_ sequence: Int) -> Message? {
        guard let record else { return nil }
        let message = Message()
        let context = Unmanaged.passUnretained(message).toOpaque()
        let found = record(sequence, context, { context, time, type, subsystem, category, format, text, thread, count in
            guard let context else { return }
            let message = Unmanaged<Message>.fromOpaque(context).takeUnretainedValue()
            message.time = time
            message.type = type
            message.subsystem = String(cString: subsystem)
            message.category = String(cString: category)
            message.format = String(cString: format)
            message.text = String(cString: text)
            message.thread = thread
            message.parts.reserveCapacity(count)
        }, { context, substring, placeholder, category, integer, double, string in
            guard let context else { return }
            let message = Unmanaged<Message>.fromOpaque(context).takeUnretainedValue()
            message.parts.append(MessagePart(substring: String(cString: substring), placeholder: String(cString: placeholder),
                                             category: category, integer: integer, double: double,
                                             string: string.map { String(cString: $0) }))
        })
        return found ? message : nil
    }
}

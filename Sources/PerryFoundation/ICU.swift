import _FoundationICU

/// Calls into ICU's C API: the Swift toolchain's copy (swift-foundation's
/// build of Apple's ICU), which swift-foundation's calendars and locales
/// run on, so formatters and calendars share one ICU and one set of data.
enum ICU {
    static func failed(_ status: UErrorCode) -> Bool { status.rawValue > U_ZERO_ERROR.rawValue }

    /// A string an ICU function writes into a buffer, retried at the length
    /// it asks for.
    static func string(_ body: (UnsafeMutablePointer<UChar>?, Int32, UnsafeMutablePointer<UErrorCode>) -> Int32) -> String? {
        var status = U_ZERO_ERROR
        var buffer = [UChar](repeating: 0, count: 256)
        var length = body(&buffer, Int32(buffer.count), &status)
        if status == U_BUFFER_OVERFLOW_ERROR {
            status = U_ZERO_ERROR
            buffer = [UChar](repeating: 0, count: Int(length) + 1)
            length = body(&buffer, Int32(buffer.count), &status)
        }
        guard !failed(status), length >= 0 else { return nil }
        return String(decoding: buffer.prefix(Int(length)), as: UTF16.self)
    }

    /// Runs `body` with a string as UTF-16 and its length.
    static func withUChars<T>(_ string: String, _ body: (UnsafePointer<UChar>, Int32) -> T) -> T {
        let units = Array(string.utf16) + [0]
        return units.withUnsafeBufferPointer { body($0.baseAddress!, Int32(units.count - 1)) }
    }
}

/// Where lines may break in text, from its start, for CoreText's breaks in
/// Thai, Lao, Khmer and Burmese, which need a dictionary. `starts` has room
/// for `count`; the result is how many were written.
@c(_perry_icu_line_breaks)
public func perryICULineBreaks(_ text: UnsafePointer<UInt16>?, _ count: Int, _ starts: UnsafeMutablePointer<Int>?) -> Int {
    guard let text, let starts, count > 0 else { return 0 }
    var status = U_ZERO_ERROR
    guard let iterator = swift_ubrk_open(UBRK_LINE, "th", text, Int32(count), &status), !ICU.failed(status) else { return 0 }
    defer { swift_ubrk_close(iterator) }
    var written = 0
    var position = swift_ubrk_first(iterator)
    while position != UBRK_DONE, Int(position) < count, written < count {
        starts[written] = Int(position)
        written += 1
        position = swift_ubrk_next(iterator)
    }
    return written
}

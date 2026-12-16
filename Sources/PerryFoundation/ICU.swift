import Foundation
import _FoundationICU
import PerryObjCInterop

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

/// Each language's letters, by its identifier ("fr", "sr-Latn"): what its
/// locale's standard exemplar set has, in either case.
private let languageLetters: [(language: String, ranges: [ClosedRange<UInt32>])] = {
    let regions = { (part: Substring) in part.utf8.count == 2 || part.utf8.count == 3 && part.allSatisfy(\.isNumber) }
    let languages = Set(Locale.availableIdentifiers.map { identifier -> String in
        let parts = identifier.split { $0 == "_" || $0 == "-" }
        return (parts.prefix(1) + parts.dropFirst().filter { !regions($0) && $0.utf8.count == 4 }).joined(separator: "-")
    })
    return languages.sorted().map { ($0, Locales.exemplarRanges($0)) }.filter { !$0.ranges.isEmpty }
}()

/// The languages (+1) whose letters are all within `count` ranges of
/// characters, each its first and its last, in order: for CoreText's
/// CTFontCopySupportedLanguages.
@c(_perry_icu_copy_languages)
public func perryICUCopyLanguages(_ ranges: UnsafePointer<UInt32>?, _ count: Int) -> UnsafeMutableRawPointer? {
    func has(_ wanted: ClosedRange<UInt32>) -> Bool {
        guard let ranges else { return false }
        var next = wanted.lowerBound
        var low = 0, high = count
        while low < high {
            let middle = (low + high) / 2
            if ranges[middle * 2 + 1] < next { low = middle + 1 } else { high = middle }
        }
        while low < count, ranges[low * 2] <= next {
            if ranges[low * 2 + 1] >= wanted.upperBound { return true }
            next = ranges[low * 2 + 1] + 1
            low += 1
        }
        return false
    }
    let languages = languageLetters.filter { $0.ranges.allSatisfy(has) }.map(\.language)
    return Locales.strings(languages).objCOwnedReturnValue()
}

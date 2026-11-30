// Date ranges as their components, built on a Mac with Xcode:
// Date.ComponentsFormatStyle in each style, with chosen fields, in
// several locales, as a time ("1:01:01"), signed, archived, and its
// discrete inputs; a decimal stepped by Strideable's advanced(by:); and a
// file's content type from its resource values. The calendar is UTC's.
import Foundation
import UniformTypeIdentifiers

var calendar = Calendar(identifier: .gregorian)
calendar.timeZone = TimeZone(identifier: "UTC")!
let english = Locale(identifier: "en_US")
let start = Date(timeIntervalSinceReferenceDate: 0)

func span(_ seconds: TimeInterval) -> Range<Date> { start..<start.addingTimeInterval(seconds) }

let spans: [TimeInterval] = [0, 1, 61, 3661, 90061, 604805, 3456000, 34563723, 1.6]
let styles: [(String, Date.ComponentsFormatStyle.Style)] = [
    ("wide", .wide), ("abbreviated", .abbreviated), ("condensedAbbreviated", .condensedAbbreviated),
    ("narrow", .narrow), ("spellOut", .spellOut),
]
for (name, style) in styles {
    let format = Date.ComponentsFormatStyle(style: style, locale: english, calendar: calendar)
    print(name, spans.map { format.format(span($0)) }.joined(separator: " | "))
}

let fieldSets: [(String, Set<Date.ComponentsFormatStyle.Field>)] = [
    ("hour", [.hour]), ("hour minute", [.hour, .minute]), ("day second", [.day, .second]),
    ("week", [.week]), ("year month", [.year, .month]),
]
for (name, fields) in fieldSets {
    let format = Date.ComponentsFormatStyle(style: .wide, locale: english, calendar: calendar, fields: fields)
    print("fields", name, [0, 59, 3661, 90061, 3456000].map { format.format(span($0)) }.joined(separator: " | "))
}

for identifier in ["fr_FR", "de_DE", "ja_JP", "ar_EG"] {
    let locale = Locale(identifier: identifier)
    let wide = Date.ComponentsFormatStyle(style: .wide, locale: locale, calendar: calendar)
    let spelled = Date.ComponentsFormatStyle(style: .spellOut, locale: locale, calendar: calendar)
    let time = Date.ComponentsFormatStyle.timeDuration.locale(locale).calendar(calendar)
    print(identifier, wide.format(span(90061)), "|", spelled.format(span(3661)), "|", time.format(span(90061)))
}

var time = Date.ComponentsFormatStyle.timeDuration.locale(english).calendar(calendar)
print("time", [0, 5, 65, 3605, 90061, 3456000].map { time.format(span($0)) }.joined(separator: " | "))
time.fields = [.day, .hour, .minute]
print("time days", time.format(span(90061)), time.format(span(86400)), time.format(span(5)))
time.fields = [.minute, .second]
print("time minutes", time.format(span(3661)))

let encoder = JSONEncoder()
encoder.outputFormatting = .sortedKeys
let archived = try! encoder.encode(Date.ComponentsFormatStyle(style: .narrow, locale: english, calendar: calendar, fields: [.hour]))
let decoded = try! JSONDecoder().decode(Date.ComponentsFormatStyle.self, from: archived)
let styleOptions = try! [Date.ComponentsFormatStyle.Style.wide, .narrow, .abbreviated, .condensedAbbreviated, .spellOut,
                         Date.ComponentsFormatStyle.timeDuration.style].map { String(decoding: try encoder.encode($0), as: UTF8.self) }
print("archived", decoded.format(span(7200)), decoded == Date.ComponentsFormatStyle(style: .narrow, locale: english, calendar: calendar, fields: [.hour]))
print("style options", styleOptions.joined(separator: " "))
print("timeDuration", Date.ComponentsFormatStyle.timeDuration.fields == nil)

// What macOS 15 and iOS 18 added: the sign, which is archived too, and the
// discrete inputs.
if #available(macOS 15, iOS 18, *) {
    var negative = Date.ComponentsFormatStyle(style: .wide, locale: english, calendar: calendar)
    negative.isPositive = false
    time.fields = nil
    time.isPositive = false
    print("negative", negative.format(span(3661)), "|", negative.format(span(0)), "|", time.format(span(3661)))

    print("timeDuration positive", Date.ComponentsFormatStyle.timeDuration.isPositive)

    func bounds(_ range: Range<Date>?) -> String {
        range.map { "\($0.lowerBound.timeIntervalSinceReferenceDate)..<\($0.upperBound.timeIntervalSinceReferenceDate)" } ?? "nil"
    }
    let seconds = Date.ComponentsFormatStyle(style: .wide, locale: english, calendar: calendar)
    let months = Date.ComponentsFormatStyle(style: .wide, locale: english, calendar: calendar, fields: [.year, .month])
    for value in [0, 0.5, 61] as [TimeInterval] {
        print("discrete", value, bounds(seconds.discreteInput(before: span(value))), bounds(seconds.discreteInput(after: span(value))),
              bounds(seconds.input(before: span(value))), bounds(seconds.input(after: span(value))))
    }
    print("discrete months", bounds(months.discreteInput(before: span(3456000))), bounds(months.discreteInput(after: span(3456000))))
}

print("range", span(3661).formatted(.components(style: .abbreviated, fields: [.minute, .second])))

let step = Decimal(string: "0.25")!
print("decimal", Decimal(1).advanced(by: step), Decimal(10).distance(to: Decimal(string: "12.5")!))

let folder = FileManager.default.temporaryDirectory.appendingPathComponent("hourglass-\(getpid())")
try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
for name in ["notes.txt", "data.json", "picture.png"] {
    let file = folder.appendingPathComponent(name)
    try! Data("x".utf8).write(to: file)
    let values = try! file.resourceValues(forKeys: [.contentTypeKey])
    print("content type", name, values.contentType?.identifier ?? "nil", values.contentType?.conforms(to: .data) ?? false)
}
print("folder", (try! folder.resourceValues(forKeys: [.contentTypeKey])).contentType?.identifier ?? "nil")
try! FileManager.default.removeItem(at: folder)

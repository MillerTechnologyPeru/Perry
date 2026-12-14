import GraphiteCore

// The Date and Time Utilities and the Mac's clocks, over Graphite's MacDate
// and SystemClock: seconds since 1904 in local time, and ticks and
// microseconds of the monotonic clock.

private func store(_ parts: DateParts, at date: UnsafeMutablePointer<DateTimeRec>) {
    date.pointee = DateTimeRec(year: parts.year, month: parts.month, day: parts.day, hour: parts.hour,
                               minute: parts.minute, second: parts.second, dayOfWeek: parts.dayOfWeek)
}

/// void GetDateTime(unsigned long *secs).
@c(_GetDateTime)
public func GetDateTime(_ seconds: UnsafeMutablePointer<UInt32>?) {
    seconds?.pointee = MacDate.now.classicSeconds
}

/// void SecondsToDate(unsigned long secs, DateTimeRec *d).
@c(_SecondsToDate)
public func SecondsToDate(_ seconds: UInt32, _ date: UnsafeMutablePointer<DateTimeRec>?) {
    guard let date else { return }
    store(MacDate(classicSeconds: seconds).parts, at: date)
}

/// void DateToSeconds(const DateTimeRec *d, unsigned long *secs): the
/// inverse of SecondsToDate, ignoring the day of the week.
@c(_DateToSeconds)
public func DateToSeconds(_ date: UnsafePointer<DateTimeRec>?, _ seconds: UnsafeMutablePointer<UInt32>?) {
    guard let date, let seconds else { return }
    let record = date.pointee
    seconds.pointee = MacDate(DateParts(year: record.year, month: record.month, day: record.day, hour: record.hour,
                                        minute: record.minute, second: record.second)).classicSeconds
}

/// Formats a calendar date using the Roman script's date forms.
@c(_DateString)
public func DateString(_ seconds: UInt32, _ form: Int8, _ text: UnsafeMutableRawPointer?, _ table: UnsafeRawPointer?) {
    guard let text else { return }
    let parts = MacDate(classicSeconds: seconds).parts
    let months = ["January", "February", "March", "April", "May", "June",
                  "July", "August", "September", "October", "November", "December"]
    let weekdays = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
    let month = months[Int(parts.month) - 1]
    let weekday = weekdays[Int(parts.dayOfWeek) - 1]
    let date: String
    switch form {
    case 1:
        date = "\(weekday), \(month) \(parts.day), \(parts.year)"
    case 2:
        date = "\(weekday.prefix(3)), \(month.prefix(3)) \(parts.day), \(parts.year)"
    default:
        let year = parts.year % 100
        date = "\(parts.month)/\(parts.day)/\(year < 10 ? "0" : "")\(year)"
    }
    store(PascalString(date) ?? PascalString(), at: text)
}

/// Formats a local wall clock time as a Pascal string.
@c(_TimeString)
public func TimeString(_ seconds: UInt32, _ includeSeconds: Bool, _ text: UnsafeMutableRawPointer?, _ table: UnsafeRawPointer?) {
    guard let text else { return }
    let parts = MacDate(classicSeconds: seconds).parts
    func twoDigits(_ value: Int16) -> String { value < 10 ? "0\(value)" : String(value) }
    let hour = (parts.hour + 11) % 12 + 1
    let suffix = parts.hour < 12 ? "AM" : "PM"
    let fraction = includeSeconds ? ":" + twoDigits(parts.second) : ""
    store(PascalString("\(hour):\(twoDigits(parts.minute))\(fraction) \(suffix)") ?? PascalString(), at: text)
}

/// void GetTime(DateTimeRec *d): now, in local time.
@c(_GetTime)
public func GetTime(_ date: UnsafeMutablePointer<DateTimeRec>?) {
    guard let date else { return }
    store(MacDate.now.parts, at: date)
}

/// void LongSecondsToDate(const LongDateTime *, LongDateRec *): fourteen
/// shorts, era first; the last three reserved.
@c(_LongSecondsToDate)
public func LongSecondsToDate(_ seconds: UnsafeRawPointer?, _ date: UnsafeMutableRawPointer?) {
    guard let seconds, let date else { return }
    let parts = MacDate(seconds: seconds.loadUnaligned(as: Int64.self)).longParts
    let fields = [parts.era, parts.year, parts.month, parts.day, parts.hour, parts.minute, parts.second,
                  parts.dayOfWeek, parts.dayOfYear, parts.weekOfYear, parts.pm, 0, 0, 0]
    for (index, field) in fields.enumerated() {
        date.storeBytes(of: field, toByteOffset: index * 2, as: Int16.self)
    }
}

/// void ReadLocation(MachineLocation *): latitude and longitude, not known
/// here, and the time zone's offset with daylight saving time's flag.
@c(_ReadLocation)
public func ReadLocation(_ location: UnsafeMutableRawPointer?) {
    guard let location else { return }
    let current = MachineLocation.current
    location.storeBytes(of: current.latitude.rawValue, as: Int32.self)
    location.storeBytes(of: current.longitude.rawValue, toByteOffset: 4, as: Int32.self)
    location.storeBytes(of: current.packedGMTDelta, toByteOffset: 8, as: Int32.self)
}

/// OSStatus ConvertUTCToLocalDateTime(const UTCDateTime *, LocalDateTime *):
/// each a 48-bit count of seconds since 1904 (a UInt16 and a UInt32, packed
/// to two bytes) and a fraction.
@c(_ConvertUTCToLocalDateTime)
public func ConvertUTCToLocalDateTime(_ utc: UnsafeRawPointer?, _ local: UnsafeMutableRawPointer?) -> Int32 {
    guard let utc, let local else { return MacError.parameter.status }
    let seconds = Int64(utc.loadUnaligned(as: UInt16.self)) << 32 | Int64(utc.loadUnaligned(fromByteOffset: 2, as: UInt32.self))
    let fraction = utc.loadUnaligned(fromByteOffset: 6, as: UInt16.self)
    let localSeconds = MacDate(utcSeconds: seconds).seconds
    local.storeBytes(of: UInt16(truncatingIfNeeded: localSeconds >> 32), as: UInt16.self)
    local.storeBytes(of: UInt32(truncatingIfNeeded: localSeconds), toByteOffset: 2, as: UInt32.self)
    local.storeBytes(of: fraction, toByteOffset: 6, as: UInt16.self)
    return 0
}

/// Convert a 32-bit count of UTC seconds since 1904 to local time.
@c(_ConvertUTCToLocalTime)
public func ConvertUTCToLocalTime(_ utc: UInt32, _ local: UnsafeMutablePointer<UInt32>?) -> Int32 {
    guard let local else { return MacError.parameter.status }
    local.pointee = UInt32(truncatingIfNeeded: MacDate(utcSeconds: Int64(utc)).seconds)
    return 0
}

/// UInt32 TickCount(void): sixtieths of a second since the system started.
@c(_TickCount)
public func TickCount() -> UInt32 {
    SystemClock.ticks
}

/// void Microseconds(UnsignedWide *): an UnsignedWide's words are a 64-bit
/// number's in the processor's order, so it is stored as one.
@c(_Microseconds)
public func Microseconds(_ microseconds: UnsafeMutableRawPointer?) {
    microseconds?.storeBytes(of: SystemClock.microseconds, as: UInt64.self)
}

/// UInt32 GetDblTime(void).
@c(_GetDblTime)
public func GetDblTime() -> UInt32 {
    SystemClock.doubleClickTicks
}

/// UInt32 GetCaretTime(void).
@c(_GetCaretTime)
public func GetCaretTime() -> UInt32 {
    SystemClock.caretBlinkTicks
}

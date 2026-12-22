import AppKit
import Foundation

// Date pickers. Values marked QUIRK were read from the system's AppKit
// (macOS 27.0.1) through its public API.

func runDatePickerTests() {
    _ = NSApplication.shared
    let picker = NSDatePicker(frame: NSRect(x: 0, y: 0, width: 100, height: 30))
    check(abs(picker.dateValue.timeIntervalSinceNow) < 5, "QUIRK: a new picker holds the current time")
    check(picker.datePickerStyle == .textFieldAndStepper && picker.datePickerElements.rawValue == 238 && picker.datePickerMode == .single, "QUIRK: style, elements and mode")
    check(picker.minDate == nil && picker.maxDate == nil && picker.timeInterval == 0 && picker.isBezeled && !picker.isBordered && !picker.drawsBackground && !picker.presentsCalendarOverlay, "QUIRK: limits and looks")
    check(picker.calendar == nil && picker.locale == nil && picker.timeZone == nil && !picker.isContinuous && picker.tag == 0 && picker.cell is NSDatePickerCell, "no calendar, locale or zone; the cell")
    picker.minDate = Date(timeIntervalSince1970: 500)
    picker.maxDate = Date(timeIntervalSince1970: 2000)
    check(picker.dateValue.timeIntervalSince1970 == 2000, "limits bring the date in")
    picker.dateValue = Date(timeIntervalSince1970: 5000)
    check(picker.dateValue.timeIntervalSince1970 == 2000, "a date above the maximum is the maximum")
    picker.dateValue = Date(timeIntervalSince1970: 100)
    check(picker.dateValue.timeIntervalSince1970 == 500, "a date below the minimum is the minimum")
    picker.dateValue = Date(timeIntervalSince1970: 1000)
    check(picker.dateValue.timeIntervalSince1970 == 1000 && (picker.objectValue as? Date)?.timeIntervalSince1970 == 1000, "a date inside is kept, as the object value too")
    picker.minDate = nil
    picker.maxDate = nil
    picker.dateValue = Date(timeIntervalSince1970: 1234.5678)
    check(abs(picker.dateValue.timeIntervalSince1970 - 1234.5678) < 1e-5, "without limits any date, with its fraction")
    picker.datePickerMode = .range
    picker.timeInterval = 60
    picker.datePickerElements = [.yearMonthDay]
    picker.datePickerStyle = .clockAndCalendar
    picker.timeZone = TimeZone(identifier: "UTC")
    check(picker.datePickerMode == .range && picker.timeInterval == 60 && picker.datePickerElements.rawValue == 224 && picker.datePickerStyle == .clockAndCalendar && picker.timeZone == TimeZone(identifier: "UTC"), "settings")
    check(NSDatePickerCell().minDate == nil && abs(NSDatePickerCell().dateValue.timeIntervalSinceNow) < 5, "the cell")
}

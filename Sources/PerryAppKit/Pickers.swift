import CPerryGeometry
import Glibc
import PerryObjCInterop

// NSDatePicker and NSDatePickerCell, NSFormCell, NSColorList and
// NSColorPanel, and NSSpellChecker: classes Interface Builder's tools load
// and set up. They keep their values and settings; none of them is drawn
// as AppKit draws it yet.

@ObjCClass("NSDatePickerCell")
open class NSDatePickerCell: NSActionCell {
    @ObjCMethod("init") public required init() { super.init() }
    @ObjCMethod("initTextCell:") public required init(textCell text: String?) { super.init(textCell: text) }
    @ObjCMethod("initImageCell:") public required init(imageCell image: NSImage?) { super.init(imageCell: image) }
    @ObjCMethod("initWithCoder:")
    public required init(coder: NSObject?) {
        super.init(coder: coder)
        guard let coder else { return }
        let decoded = Coder(coder: coder)
        if decoded.has("NSDatePickerElements") { elements = UInt(truncatingIfNeeded: decoded.integer("NSDatePickerElements")) }
        if decoded.has("NSDatePickerType") { pickerStyle = UInt(truncatingIfNeeded: decoded.integer("NSDatePickerType")) }
        if decoded.bool("NSDatePickerUseCurrentDateDuringDecoding") {
            objectValue = NSDate.make(timeIntervalSinceReferenceDate: Clock.absolute)
        }
    }

    var showsDate: Bool { elements == 0xe0 && pickerStyle != 1 }
    var showsDateAndTime: Bool { (elements == 0xec || elements == 0xee) && pickerStyle != 1 }
    var usesDateFormatter: Bool { showsDate || showsDateAndTime }

    var dateDigits = ""
    var dateSelected = false
    private var firstSeparator: (offset: Int, text: String)?
    var enteringISODate: Bool { firstSeparator?.offset == 4 && firstSeparator?.text == "-" }

    func resetDateEntry() {
        dateSelected = false
        dateDigits = ""
        firstSeparator = nil
    }

    func deleteDateDigit() {
        dateDigits.removeLast()
        if let firstSeparator, dateDigits.count < firstSeparator.offset { self.firstSeparator = nil }
    }

    // The localized template determines the field order and separators.
    // Keep the original time of day when parsing a replacement date.
    private func withDateFormatter<T>(iso: Bool = false, _ body: (UnsafeMutableRawPointer, String) -> T?) -> T? {
        guard usesDateFormatter, let date = objectValue, date.responds(to: "timeIntervalSinceReferenceDate"),
              let cls = Classes.named("NSDateFormatter"), let formatter = Send.object(cls.pointer, "new") else { return nil }
        defer { ObjCRuntime.release(formatter) }
        if let locale { Send.void(formatter, "setLocale:", locale.objcObject) }
        if let calendar { Send.void(formatter, "setCalendar:", calendar.objcObject) }
        if let timeZone { Send.void(formatter, "setTimeZone:", timeZone.objcObject) }
        Send.void(formatter, "setDefaultDate:", date.objcObject)
        if iso {
            Send.void(formatter, "setDateFormat:", "yyyy-MM-dd".objCArgument())
        } else {
            // The locale chooses the hour cycle, field order and separators.
            let template = showsDateAndTime ? (elements == 0xee ? "yyyyMMddjms" : "yyyyMMddjm") : "yyyyMMdd"
            Send.void(formatter, "setLocalizedDateFormatFromTemplate:", template.objCArgument())
        }
        guard let value = Send.object(formatter, "stringFromDate:", date.objcObject) else { return nil }
        var text = String(objCArgument: value)
        if !dateDigits.isEmpty {
            guard text.filter({ $0.wholeNumberValue != nil }).count == 8 else { return nil }
            var digits = dateDigits.makeIterator()
            text = String(text.map { $0.wholeNumberValue == nil ? $0 : (digits.next() ?? "_") })
        }
        return body(formatter, text)
    }

    // A separator completes a one-digit day or month. Read field widths
    // from the localized display so a leading year stays four digits.
    private func dateFieldWidths() -> [Int]? {
        withDateFormatter { _, text in
            Array(text).split { $0 != "_" && $0.wholeNumberValue == nil }.map { $0.count }
        }
    }

    func completeDateField(_ separator: String) {
        // Only the first separator can establish year-first entry.
        // The second dash in 02-29-2028 must keep the localized order.
        if firstSeparator == nil { firstSeparator = (dateDigits.count, separator) }
        guard let widths = enteringISODate ? [4, 2, 2] : dateFieldWidths() else { return }
        var start = 0
        for width in widths {
            if width == 2 && dateDigits.count == start + 1 {
                dateDigits.insert("0", at: dateDigits.index(before: dateDigits.endIndex))
                return
            }
            start += width
        }
    }

    /// Paste one complete date atomically. Only an unambiguous year-first
    /// ISO date overrides the displayed order. A failed paste leaves any
    /// partially typed date in place.
    func pastedDate(_ string: String) -> NSObject? {
        guard string.utf8.count <= 64 else { return nil }
        var text = string[...]
        while text.first?.isWhitespace == true { text.removeFirst() }
        while text.last?.isWhitespace == true { text.removeLast() }
        if showsDateAndTime {
            // Only accept a complete value in the displayed format. Reject
            // normalized invalid dates and partial time strings.
            return withDateFormatter { formatter, _ in
                guard let result = Send.object(formatter, "dateFromString:", String(text).objCArgument()),
                      let check = Send.object(formatter, "stringFromDate:", result),
                      String(objCArgument: check) == text else { return nil }
                return NSObject(result)
            }
        }
        let previous = dateDigits
        defer { dateDigits = previous }
        func decimal(_ c: Character) -> Bool { (c.wholeNumberValue ?? 10) < 10 }
        if text.count == 8 && text.allSatisfy(decimal) {
            dateDigits = String(text)
            return enteredDate()
        }
        guard let separator = text.first(where: { "/-.".contains($0) }) else { return nil }
        let parts = text.split(separator: separator, omittingEmptySubsequences: false)
        guard parts.count == 3, parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy(decimal) }) else { return nil }
        let iso = separator == "-" && parts.map(\.count) == [4, 2, 2]
        guard let widths = iso ? [4, 2, 2] : dateFieldWidths(), widths.count == 3 else { return nil }
        dateDigits = ""
        for (part, width) in zip(parts, widths) {
            if width == 2 && part.count == 1 { dateDigits += "0" }
            else if part.count != width { return nil }
            dateDigits += part
        }
        guard dateDigits.count == 8 else { return nil }
        return enteredDate(iso: iso)
    }

    func enteredDate(iso: Bool = false) -> NSObject? {
        withDateFormatter(iso: iso) { formatter, text in
            guard let result = Send.object(formatter, "dateFromString:", text.objCArgument()),
                  let value = Send.object(formatter, "stringFromDate:", result),
                  String(objCArgument: value).compactMap({ $0.wholeNumberValue }) == dateDigits.compactMap({ $0.wholeNumberValue })
            else { return nil }
            return NSObject(result)
        }
    }

    var displayedDate: String? { withDateFormatter(iso: enteringISODate) { _, text in text } }

    override func textRuns(color: NSColor?) -> [TextRun] {
        guard let text = displayedDate else { return super.textRuns(color: color) }
        return [TextRun(text: text, font: effectiveFont, color: dateSelected ? NSColor.selectedTextColor() : color)]
    }

    var clockTime: tm? {
        guard elements & 0xf0 == 0, elements & 0xc != 0,
              let date = objectValue, date.responds(to: "timeIntervalSinceReferenceDate") else { return nil }
        var seconds = time_t(date.sendTimeIntervalSinceReferenceDate() + 978_307_200)
        var local = tm()
        localtime_r(&seconds, &local)
        return local
    }

    @ObjCMethod("drawInteriorWithFrame:inView:")
    override func drawInterior(withFrame frame: CGRect, in view: NSView?) {
        if dateSelected, usesDateFormatter, let context = NSGraphicsContext.currentCG {
            CG.saveGState(context)
            CG.setFill(context, NSColor.selectedTextBackgroundColor())
            CG.fillRect(context, titleRect(forBounds: frame))
            CG.restoreGState(context)
        }
        guard let local = clockTime else { return super.drawInterior(withFrame: frame, in: view) }
        let hour = local.tm_hour % 12
        let minute = local.tm_min
        let text = String(hour == 0 ? 12 : hour) + ":" + (minute < 10 ? "0" : "") + String(minute)
        var style = TextStyle()
        style.alignment = 2
        style.maximumLines = 1
        let height = Text.lineHeight(effectiveFont)
        let rect = CGRect(x: frame.minX, y: frame.midY - height / 2, width: frame.width, height: height)
        Text.draw([TextRun(text: text, font: effectiveFont, color: displayColor(textColor))], in: rect, style: style)
    }

    var minDate: NSObject?
    var maxDate: NSObject?
    /// NSDatePickerStyle: text field and stepper 0, clock and calendar 1, text field 2.
    var pickerStyle: UInt = 0
    var elements: UInt = 0xe
    var mode: UInt = 0
    var timeInterval: Double = 0
    var calendar: NSObject?
    var locale: NSObject?
    var timeZone: NSObject?
    var textColor: NSColor?
    var backgroundColor: NSColor?
    var drawsBackground = false

    @ObjCMethod("dateValue") func dateValue() -> NSObject? { objectValue }
    @ObjCMethod("setDateValue:") func setDateValue(_ value: NSObject?) { objectValue = value }
    @ObjCMethod("minDate") func cellMinDate() -> NSObject? { minDate }
    @ObjCMethod("setMinDate:") func setMinDate(_ value: NSObject?) { minDate = value }
    @ObjCMethod("maxDate") func cellMaxDate() -> NSObject? { maxDate }
    @ObjCMethod("setMaxDate:") func setMaxDate(_ value: NSObject?) { maxDate = value }
    @ObjCMethod("datePickerStyle") func datePickerStyle() -> UInt { pickerStyle }
    @ObjCMethod("setDatePickerStyle:") func setDatePickerStyle(_ value: UInt) { pickerStyle = value }
    @ObjCMethod("datePickerElements") func datePickerElements() -> UInt { elements }
    @ObjCMethod("setDatePickerElements:") func setDatePickerElements(_ value: UInt) { elements = value }
    @ObjCMethod("datePickerMode") func datePickerMode() -> UInt { mode }
    @ObjCMethod("setDatePickerMode:") func setDatePickerMode(_ value: UInt) { mode = value }
    @ObjCMethod("timeInterval") func cellTimeInterval() -> Double { timeInterval }
    @ObjCMethod("setTimeInterval:") func setTimeInterval(_ value: Double) { timeInterval = value }
    @ObjCMethod("calendar") func cellCalendar() -> NSObject? { calendar }
    @ObjCMethod("setCalendar:") func setCalendar(_ value: NSObject?) { calendar = value }
    @ObjCMethod("locale") func cellLocale() -> NSObject? { locale }
    @ObjCMethod("setLocale:") func setLocale(_ value: NSObject?) { locale = value }
    @ObjCMethod("timeZone") func cellTimeZone() -> NSObject? { timeZone }
    @ObjCMethod("setTimeZone:") func setTimeZone(_ value: NSObject?) { timeZone = value }
    @ObjCMethod("textColor") func cellTextColor() -> NSColor? { textColor }
    @ObjCMethod("setTextColor:") func setTextColor(_ value: NSColor?) { textColor = value }
    @ObjCMethod("backgroundColor") func cellBackgroundColor() -> NSColor? { backgroundColor }
    @ObjCMethod("setBackgroundColor:") func setBackgroundColor(_ value: NSColor?) { backgroundColor = value }
    @ObjCMethod("drawsBackground") func cellDrawsBackground() -> Bool { drawsBackground }
    @ObjCMethod("setDrawsBackground:") func setDrawsBackground(_ value: Bool) { drawsBackground = value }
}

/// NSDatePicker: its values are its cell's.
@ObjCClass("NSDatePicker")
open class NSDatePicker: NSControl {
    @ObjCClassMethod("cellClass") static func datePickerCellClass() -> UnsafeMutableRawPointer? { Classes.named("NSDatePickerCell")?.pointer }

    private var editingMinutes = false
    private var firstDigit: Int32?
    @ObjCMethod("acceptsFirstResponder") override func acceptsFirstResponder() -> Bool { enabled && !refusesFirstResponder }
    @ObjCMethod("mouseDown:")
    override func mouseDown(_ object: NSObject?) {
        if enabled, let cell = pickerCell, cell.usesDateFormatter {
            cell.dateSelected = false
            if cell.showsDateAndTime { editingMinutes = false }
            setNeedsDisplay(true)
            _ = window?.makeFirstResponder(self)
            return
        }
        guard enabled, pickerCell?.clockTime != nil, let event = object?.as(NSEvent.self) else { return super.mouseDown(object) }
        _ = window?.makeFirstResponder(self)
        editingMinutes = convert(event.locationInWindow, from: nil).x >= bounds.midX
        firstDigit = nil
    }
    private func clearDateEntry() {
        guard let cell = pickerCell, cell.dateSelected || !cell.dateDigits.isEmpty else { return }
        cell.resetDateEntry()
        setNeedsDisplay(true)
    }

    @ObjCMethod("resignFirstResponder")
    override func resignFirstResponder() -> Bool {
        clearDateEntry()
        return super.resignFirstResponder()
    }

    private func applyDate(_ next: NSObject, in cell: NSDatePickerCell) {
        let value = next.sendTimeIntervalSinceReferenceDate()
        if let min = cell.minDate, value < min.sendTimeIntervalSinceReferenceDate() { return }
        if let max = cell.maxDate, value > max.sendTimeIntervalSinceReferenceDate() { return }
        setDateValue(next)
        _ = sendAction(action, to: target.map(NSObject.init))
    }

    @ObjCMethod("selectAll:")
    func selectAll(_ sender: NSObject?) {
        guard enabled, let cell = pickerCell, cell.usesDateFormatter else { return }
        cell.dateSelected = true
        setNeedsDisplay(true)
    }

    @ObjCMethod("copy:")
    func copyDate(_ sender: NSObject?) {
        guard enabled, let cell = pickerCell, cell.dateDigits.isEmpty,
              let text = cell.displayedDate else { return }
        let board = NSPasteboard.generalPasteboard()
        _ = board.clearContents()
        _ = board.setString(text, forType: Constants.NSPasteboardTypeString)
    }

    @ObjCMethod("paste:")
    func paste(_ sender: NSObject?) {
        guard enabled, let cell = pickerCell, cell.usesDateFormatter,
              let text = NSPasteboard.generalPasteboard().string(forType: Constants.NSPasteboardTypeString),
              let date = cell.pastedDate(text) else { return }
        applyDate(date, in: cell)
    }

    private func enterDate(_ event: NSEvent, in cell: NSDatePickerCell) -> Bool {
        let input = event.characters
        let modifiers = ModifierFlags.command | ModifierFlags.control | ModifierFlags.option | ModifierFlags.shift
        if event.modifierFlags & modifiers == ModifierFlags.command {
            switch event.charactersIgnoringModifiers.lowercased() {
            case "a": selectAll(nil)
            case "c": copyDate(nil)
            case "v": paste(nil)
            default: return false
            }
            return true
        }
        guard event.modifierFlags & (ModifierFlags.command | ModifierFlags.control) == 0 else { return false }
        if cell.showsDateAndTime {
            // Step elapsed time so midnight and DST changes update the
            // displayed date and zone together. Leave date-only entry alone.
            switch input {
            case "\u{f702}", "\u{f703}":
                editingMinutes = input == "\u{f703}"
            case "\u{f700}", "\u{f701}":
                guard let date = cell.objectValue, date.responds(to: "timeIntervalSinceReferenceDate") else { return false }
                let step: Double = editingMinutes ? 60 : 3600
                let value = date.sendTimeIntervalSinceReferenceDate() + (input == "\u{f700}" ? step : -step)
                applyDate(NSDate.make(timeIntervalSinceReferenceDate: value), in: cell)
            default: return false
            }
            return true
        }
        if input.count == 1, let digit = input.first?.wholeNumberValue, digit < 10 {
            if cell.dateSelected { clearDateEntry() }
            cell.dateDigits += String(digit)
        } else {
            if cell.dateSelected {
                clearDateEntry()
                return input == "\u{7f}" || input == "\u{8}" || input == "\u{1b}"
            }
            guard !cell.dateDigits.isEmpty else { return false }
            switch input {
            case "\u{7f}", "\u{8}": cell.deleteDateDigit()
            case "/", "-", ".": cell.completeDateField(input)
            case "\u{1b}": clearDateEntry()
            default:
                clearDateEntry()
                return false
            }
        }
        setNeedsDisplay(true)
        if cell.dateDigits.count == 8 {
            let result = cell.enteredDate(iso: cell.enteringISODate)
            clearDateEntry()
            if let result { applyDate(result, in: cell) }
        }
        return true
    }

    // Use calendar arithmetic so month ends and daylight saving transitions
    // preserve the local time of the selected date.
    private func dateStep(_ characters: String) -> (unit: UInt, value: Int)? {
        let day: UInt = 1 << 4, month: UInt = 1 << 3
        switch characters {
        case "\u{f700}": return (day, 1)
        case "\u{f701}": return (day, -1)
        case "\u{f72c}": return (month, -1) // Page Up
        case "\u{f72d}": return (month, 1)  // Page Down
        default: return nil
        }
    }

    @ObjCMethod("keyDown:")
    override func keyDown(_ object: NSObject?) {
        if enabled, let cell = pickerCell, cell.usesDateFormatter, let event = object?.as(NSEvent.self),
           enterDate(event, in: cell) { return }
        if enabled, let cell = pickerCell, cell.showsDate, let date = cell.objectValue,
           date.responds(to: "timeIntervalSinceReferenceDate"), let event = object?.as(NSEvent.self),
           let step = dateStep(event.characters) {
            guard let calendar = cell.calendar?.objcObject ?? Send.object(Classes.named("NSCalendar")?.pointer, "currentCalendar") else { return }
            typealias Add = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UInt, Int, UnsafeMutableRawPointer, UInt) -> UnsafeMutableRawPointer?
            let add = unsafeBitCast(ObjCRuntime.msgSend, to: Add.self)
            guard let result = add(calendar, ObjCRuntime.selector("dateByAddingUnit:value:toDate:options:"), step.unit, step.value, date.objcObject, 0) else { return }
            applyDate(NSObject(result), in: cell)
            return
        }
        guard enabled, var local = pickerCell?.clockTime, let event = object?.as(NSEvent.self) else { return super.keyDown(object) }
        let input = event.characters
        switch input {
        case "\u{f702}", "\u{f703}", ":", "\t":
            editingMinutes = input != "\u{f702}"
            firstDigit = nil
            return
        case "\u{f700}", "\u{f701}":
            let step: Int32 = input == "\u{f700}" ? 1 : -1
            if editingMinutes { local.tm_min = (local.tm_min + 60 + step) % 60 }
            else { local.tm_hour = (local.tm_hour + 12 + step) % 12 + (local.tm_hour / 12) * 12 }
            firstDigit = nil
        default:
            guard let digit = Int32(input), (0...9).contains(digit) else { return super.keyDown(object) }
            let value = (firstDigit ?? 0) * 10 + digit
            let wasMinutes = editingMinutes
            if firstDigit == nil && digit <= (editingMinutes ? 5 : 1) { firstDigit = digit }
            else { firstDigit = nil; editingMinutes = true }
            if wasMinutes { local.tm_min = value }
            else if (1...12).contains(value) { local.tm_hour = (local.tm_hour / 12) * 12 + value % 12 }
            else { return }
        }
        local.tm_sec = 0
        local.tm_isdst = -1
        let date = NSDate.make(timeIntervalSinceReferenceDate: Double(mktime(&local)) - 978_307_200)
        setDateValue(date)
        _ = sendAction(action, to: target.map(NSObject.init))
    }

    private var pickerCell: NSDatePickerCell? { cellObject?.as(NSDatePickerCell.self) }
    @ObjCMethod("locale") func pickerLocale() -> NSObject? { pickerCell?.locale }
    @ObjCMethod("setLocale:") func setLocale(_ value: NSObject?) { pickerCell?.locale = value; invalidateIntrinsicContentSize(); setNeedsDisplay(true) }
    @ObjCMethod("isBezeled") func isBezeled() -> Bool { pickerCell?.bezeled ?? false }
    @ObjCMethod("setBezeled:") func setBezeled(_ value: Bool) { pickerCell?.setBezeled(value); invalidateIntrinsicContentSize() }
    @ObjCMethod("isBordered") func isBordered() -> Bool { pickerCell?.bordered ?? false }
    @ObjCMethod("setBordered:") func setBordered(_ value: Bool) { pickerCell?.setBordered(value); invalidateIntrinsicContentSize() }
    @ObjCMethod("drawsBackground") func drawsBackground() -> Bool { pickerCell?.drawsBackground ?? false }
    @ObjCMethod("setDrawsBackground:") func setDrawsBackground(_ value: Bool) { pickerCell?.drawsBackground = value; setNeedsDisplay(true) }
    @ObjCMethod("calendar") func pickerCalendar() -> NSObject? { pickerCell?.calendar }
    @ObjCMethod("setCalendar:") func setCalendar(_ value: NSObject?) { pickerCell?.calendar = value; setNeedsDisplay(true) }

    @ObjCMethod("dateValue") func dateValue() -> NSObject? { pickerCell?.objectValue }
    @ObjCMethod("setDateValue:") func setDateValue(_ value: NSObject?) { pickerCell?.resetDateEntry(); pickerCell?.objectValue = value; setNeedsDisplay(true) }
    @ObjCMethod("minDate") func pickerMinDate() -> NSObject? { pickerCell?.minDate }
    @ObjCMethod("setMinDate:") func setMinDate(_ value: NSObject?) { pickerCell?.minDate = value }
    @ObjCMethod("maxDate") func pickerMaxDate() -> NSObject? { pickerCell?.maxDate }
    @ObjCMethod("setMaxDate:") func setMaxDate(_ value: NSObject?) { pickerCell?.maxDate = value }
    @ObjCMethod("datePickerStyle") func datePickerStyle() -> UInt { pickerCell?.pickerStyle ?? 0 }
    @ObjCMethod("setDatePickerStyle:") func setDatePickerStyle(_ value: UInt) { pickerCell?.pickerStyle = value }
    @ObjCMethod("datePickerElements") func datePickerElements() -> UInt { pickerCell?.elements ?? 0 }
    @ObjCMethod("setDatePickerElements:") func setDatePickerElements(_ value: UInt) {
        clearDateEntry()
        pickerCell?.elements = value
        invalidateIntrinsicContentSize()
        setNeedsDisplay(true)
    }
    @ObjCMethod("timeZone") func pickerTimeZone() -> NSObject? { pickerCell?.timeZone }
    @ObjCMethod("setTimeZone:") func setTimeZone(_ value: NSObject?) {
        pickerCell?.timeZone = value
        invalidateIntrinsicContentSize()
        setNeedsDisplay(true)
    }
    @ObjCMethod("datePickerMode") func datePickerMode() -> UInt { pickerCell?.mode ?? 0 }
    @ObjCMethod("setDatePickerMode:") func setDatePickerMode(_ value: UInt) { pickerCell?.mode = value }
    @ObjCMethod("delegate") func pickerDelegate() -> NSObject? { nil }
    @ObjCMethod("setDelegate:") func setDelegate(_ value: NSObject?) {}
}

/// NSFormCell: a title beside an editable field, a cell of a form.
@ObjCClass("NSFormCell")
open class NSFormCell: NSActionCell {
    /// AppKit's instance variable for the cell that draws the title, which
    /// Interface Builder reads itself. The title isn't drawn by a cell
    /// here, so it stays nil.
    override public class var objCInstanceVariables: [ObjCInstanceVariable] { [ObjCInstanceVariable("_titleCell", types: "@")] }

    var titleWidth: CGFloat = -1
    var titleFont: NSFont?
    var titleAlignment = 2
    var placeholder: NSObject?

    /// The title, beside the cell's own value.
    @ObjCMethod("title") override func cellTitle() -> String { title }
    @ObjCMethod("setTitle:") override func setTitle(_ value: String?) { title = value ?? "" }
    @ObjCMethod("titleWidth") func cellTitleWidth() -> CGFloat { titleWidth >= 0 ? titleWidth : CGFloat(title.count) * 7 }
    @ObjCMethod("setTitleWidth:") func setTitleWidth(_ value: CGFloat) { titleWidth = value }
    @ObjCMethod("titleWidth:") func titleWidth(_ size: CGSize) -> CGFloat { cellTitleWidth() }
    @ObjCMethod("titleFont") func cellTitleFont() -> NSFont? { titleFont ?? font }
    @ObjCMethod("setTitleFont:") func setTitleFont(_ value: NSFont?) { titleFont = value }
    @ObjCMethod("titleAlignment") func cellTitleAlignment() -> Int { Alignment.app(titleAlignment) }
    @ObjCMethod("setTitleAlignment:") func setTitleAlignment(_ value: Int) { titleAlignment = Alignment.app(value) }
    @ObjCMethod("placeholderString") func placeholderString() -> NSObject? { placeholder }
    @ObjCMethod("setPlaceholderString:") func setPlaceholderString(_ value: NSObject?) { placeholder = value }
    @ObjCMethod("placeholderAttributedString") func placeholderAttributedString() -> NSObject? { placeholder }
    @ObjCMethod("setPlaceholderAttributedString:") func setPlaceholderAttributedString(_ value: NSObject?) { placeholder = value }
}

/// NSColorList: named colors, in order.
@ObjCClass("NSColorList")
open class NSColorList: NSObject {
    var name = ""
    var keys: [String] = []
    var colors: [String: NSColor] = [:]

    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCMethod("initWithName:")
    public required init(name: String?) {
        super.init()
        self.name = name ?? ""
    }

    @ObjCMethod("initWithName:fromFile:")
    public required init(name: String?, fromFile path: String?) {
        super.init()
        self.name = name ?? ""
    }

    @ObjCClassMethod("availableColorLists") static func availableColorLists() -> NSObject { NSMutableArray.of([]) }
    @ObjCClassMethod("colorListNamed:") static func colorList(named name: String?) -> NSObject? { nil }

    @ObjCMethod("name") func listName() -> String { name }
    @ObjCMethod("allKeys") func allKeys() -> NSObject { NSMutableArray.of(keys.map { NSObject(objCReturnValue: $0.objCReturnValue()) }) }
    @ObjCMethod("colorWithKey:") func color(withKey key: String?) -> NSColor? { key.flatMap { colors[$0] } }
    @ObjCMethod("setColor:forKey:")
    func setColor(_ color: NSColor?, forKey key: String?) {
        guard let key else { return }
        if !keys.contains(key) { keys.append(key) }
        colors[key] = color
    }
    @ObjCMethod("insertColor:key:atIndex:")
    func insertColor(_ color: NSColor?, key: String?, at index: Int) {
        guard let key else { return }
        keys.removeAll { $0 == key }
        keys.insert(key, at: min(max(index, 0), keys.count))
        colors[key] = color
    }
    @ObjCMethod("removeColorWithKey:") func removeColor(withKey key: String?) { keys.removeAll { $0 == key }; if let key { colors[key] = nil } }
    @ObjCMethod("isEditable") func isEditable() -> Bool { true }
    @ObjCMethod("writeToFile:") func write(toFile path: String?) -> Bool { false }
}

/// NSColorPanel: the shared color panel. It keeps a color and its
/// settings; it isn't shown.
@ObjCClass("NSColorPanel")
open class NSColorPanel: NSPanel {
    nonisolated(unsafe) private static var shared: NSColorPanel?

    var panelColor: NSColor = NSColor.whiteColor()
    private var colorAccessoryView: NSView?
    var showsAlpha = false
    var continuous = true
    var mode = 0
    /// Not retained.
    var colorTarget: UnsafeMutableRawPointer?
    var colorAction: ObjCSelector?

    @ObjCClassMethod("sharedColorPanel")
    static func sharedColorPanel() -> NSColorPanel {
        if let shared { return shared }
        let panel = NSColorPanel(contentRect: CGRect(x: 0, y: 0, width: 220, height: 300), styleMask: 0xb, backing: 2, defer: true)
        shared = panel
        return panel
    }
    @ObjCClassMethod("sharedColorPanelExists") static func sharedColorPanelExists() -> Bool { shared != nil }
    @ObjCClassMethod("setPickerMask:") static func setPickerMask(_ mask: UInt) {}
    @ObjCClassMethod("setPickerMode:") static func setPickerMode(_ mode: Int) {}
    @ObjCClassMethod("dragColor:withEvent:fromView:") static func dragColor(_ color: NSColor?, with event: NSObject?, from view: NSView?) -> Bool { false }

    @ObjCMethod("color") func color() -> NSColor { panelColor }
    @ObjCMethod("setColor:")
    func setColor(_ value: NSColor?) {
        panelColor = value ?? panelColor
        if let colorAction, let colorTarget { Send.void(colorTarget, colorAction.name, objcObject) }
    }
    @ObjCMethod("alpha") func alpha() -> CGFloat { panelColor.alpha }
    @ObjCMethod("showsAlpha") func panelShowsAlpha() -> Bool { showsAlpha && !NSColor.ignoresAlpha() }
    @ObjCMethod("setShowsAlpha:") func setShowsAlpha(_ value: Bool) { showsAlpha = value }
    @ObjCMethod("isContinuous") func isContinuous() -> Bool { continuous }
    @ObjCMethod("setContinuous:") func setContinuous(_ value: Bool) { continuous = value }
    @ObjCMethod("mode") func panelMode() -> Int { mode }
    @ObjCMethod("setMode:") func setMode(_ value: Int) { mode = value }
    @ObjCMethod("setTarget:") func setTarget(_ value: NSObject?) { colorTarget = value?.objcObject }
    @ObjCMethod("setAction:") func setAction(_ value: ObjCSelector?) { colorAction = value }
    @ObjCMethod("accessoryView") func accessoryView() -> NSView? { colorAccessoryView }
    @ObjCMethod("setAccessoryView:") func setAccessoryView(_ value: NSView?) { colorAccessoryView = value }
    @ObjCMethod("attachColorList:") func attachColorList(_ list: NSObject?) {}
    @ObjCMethod("detachColorList:") func detachColorList(_ list: NSObject?) {}
}

/// NSSpellChecker: the shared spelling checker. It finds no misspellings
/// and offers no guesses.
@ObjCClass("NSSpellChecker")
open class NSSpellChecker: NSObject {
    nonisolated(unsafe) private static var shared: NSSpellChecker?
    var language = "en"

    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCClassMethod("sharedSpellChecker")
    static func sharedSpellChecker() -> NSSpellChecker {
        if let shared { return shared }
        let checker = NSSpellChecker()
        shared = checker
        return checker
    }
    @ObjCClassMethod("sharedSpellCheckerExists") static func sharedSpellCheckerExists() -> Bool { shared != nil }
    private static func preference(_ key: String) -> Bool {
        let defaults = Send.object(Classes.named("NSUserDefaults")?.pointer, "standardUserDefaults")
        return Send.bool(defaults, "boolForKey:", key.objCReturnValue())
    }

    @ObjCClassMethod("isAutomaticSpellingCorrectionEnabled")
    static func isAutomaticSpellingCorrectionEnabled() -> Bool { preference("NSAutomaticSpellingCorrectionEnabled") }

    @ObjCClassMethod("isAutomaticQuoteSubstitutionEnabled")
    static func isAutomaticQuoteSubstitutionEnabled() -> Bool { preference("NSAutomaticQuoteSubstitutionEnabled") }

    @ObjCClassMethod("isAutomaticDashSubstitutionEnabled")
    static func isAutomaticDashSubstitutionEnabled() -> Bool { preference("NSAutomaticDashSubstitutionEnabled") }

    @ObjCClassMethod("isAutomaticTextReplacementEnabled")
    static func isAutomaticTextReplacementEnabled() -> Bool { preference("NSAutomaticTextReplacementEnabled") }

    @ObjCClassMethod("uniqueSpellDocumentTag") static func uniqueSpellDocumentTag() -> Int {
        tag += 1
        return tag
    }
    nonisolated(unsafe) private static var tag = 0

    @ObjCMethod("language") func checkerLanguage() -> String { language }
    @ObjCMethod("setLanguage:") func setLanguage(_ value: String?) -> Bool { language = value ?? language; return true }
    @ObjCMethod("availableLanguages") func availableLanguages() -> NSObject { NSMutableArray.of([NSObject(objCReturnValue: language.objCReturnValue())]) }
    @ObjCMethod("checkSpellingOfString:startingAt:")
    func checkSpelling(of string: String?, startingAt start: Int) -> NSRange { NSRange(location: UInt(Int.max), length: 0) }
    @ObjCMethod("checkSpellingOfString:startingAt:language:wrap:inSpellDocumentWithTag:wordCount:")
    func checkSpelling(of string: String?, startingAt start: Int, language: String?, wrap: Bool, inSpellDocumentWithTag tag: Int,
                       wordCount: UnsafeMutablePointer<Int>?) -> NSRange {
        wordCount?.pointee = string.map { $0.split(whereSeparator: \.isWhitespace).count } ?? 0
        return NSRange(location: UInt(Int.max), length: 0)
    }
    @ObjCMethod("guessesForWordRange:inString:language:inSpellDocumentWithTag:")
    func guesses(forWordRange range: NSRange, in string: String?, language: String?, inSpellDocumentWithTag tag: Int) -> NSObject {
        NSMutableArray.of([])
    }
    @ObjCMethod("closeSpellDocumentWithTag:") func closeSpellDocument(withTag tag: Int) {}
    @ObjCMethod("ignoreWord:inSpellDocumentWithTag:") func ignoreWord(_ word: String?, inSpellDocumentWithTag tag: Int) {}
    @ObjCMethod("setIgnoredWords:inSpellDocumentWithTag:") func setIgnoredWords(_ words: NSObject?, inSpellDocumentWithTag tag: Int) {}
    // The correction bubble: there is none to show or to dismiss.
    @ObjCMethod("dismissCorrectionIndicatorForView:") func dismissCorrectionIndicator(forView view: NSObject?) {}
    @ObjCMethod("showCorrectionIndicatorOfType:primaryString:alternativeStrings:forStringInRect:view:completionHandler:")
    func showCorrectionIndicator(ofType type: Int, primaryString: String?, alternativeStrings: NSObject?, forStringInRect rect: CGRect,
                                 view: NSObject?, completionHandler: NSObject?) {}
    @ObjCMethod("spellingPanel") func spellingPanel() -> NSObject? { nil }
    @ObjCMethod("substitutionsPanel") func substitutionsPanel() -> NSObject? { nil }
}

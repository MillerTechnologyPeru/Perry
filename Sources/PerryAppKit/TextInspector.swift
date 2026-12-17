import CPerryGeometry
import Glibc
import PerryCoreTextShared
import PerryObjCInterop

/// The formatting strip installed by rich text views that request an inspector bar.
@ObjCClass("_PerryTextInspector")
open class TextInspector: NSView {
    final weak var editor: NSTextView?
    private weak var owner: TextInspector?
    private var popup: Tool?
    private var pending: NSMutableDictionary?
    private var barHeight: CGFloat = 0
    private var activeWell: Tool = .ink
    private var chosen = NSColor.blackColor()
    private var drag: Int?
    private var sizeEntry = ""
    private var panelHue: CGFloat = 0
    private var panelSaturation: CGFloat = 0
    public required init() { super.init() }
    @ObjCMethod("initWithFrame:")
    public required init(frame: CGRect) { super.init(frame: frame) }
    @ObjCMethod("initWithCoder:")
    public required init(coder: NSObject?) { super.init(coder: coder) }
    @ObjCMethod("isFlipped") override func isFlipped() -> Bool { true }
    @ObjCMethod("drawRect:") override func draw(_ rect: CGRect) { paint() }
    @ObjCMethod("mouseDown:") override func mouseDown(_ event: NSObject?) { click(event) }
    @ObjCMethod("mouseDragged:") override func mouseDragged(_ event: NSObject?) { updateDrag(event) }
    @ObjCMethod("mouseUp:") override func mouseUp(_ event: NSObject?) {
        drag = nil
        owner?.window?.makeKeyAndOrderFront(nil)
    }
}

extension NSTextView {
    var inspector: TextInspector? {
        guard usesInspectorBar(), let scroll = enclosingScrollView()?.as(NSScrollView.self) else { return nil }
        return scroll.subviews.compactMap { $0.as(TextInspector.self) }.first
    }
}

extension TextInspector {
    private enum Tool: CaseIterable {
        case bold, italic, underline, strike, ink, highlight, family, face, size
        case left, center, right, justify, list
    }

    private var current: NSDictionary? {
        guard let view = editor else { return nil }
        if let pending { return pending }
        if let storage = view.storage, storage.textLength > 0 {
            var index = Int(view.selectedRange.location)
            if view.selectedRange.length == 0 { index = max(0, index - 1) }
            if index < storage.textLength, let p = storage.attributes(at: UInt(index), effectiveRange: nil) {
                return NSDictionary(p)
            }
        }
        return view.typingAttributesObject?.as(NSDictionary.self)
    }

    private var font: NSFont {
        current?.object(forKey: "NSFont")?.as(NSFont.self) ?? editor?.effectiveFont ?? NSFont.system(size: 12)
    }

    private func attributes() -> NSMutableDictionary {
        let result = NSMutableDictionary.empty()
        if let source = current { Send.void(result.objcObject, "addEntriesFromDictionary:", source.objcObject) }
        result.set(font, forKey: "NSFont")
        return result
    }

    func attributesForInsertion() -> NSObject? { attributes() }

    func selectionChanged() {
        pending = nil
        setNeedsDisplay(true)
    }

    private func apply(_ key: String, _ value: NSObject?, range: NSRange? = nil) {
        guard let view = editor, view.editable, let storage = view.storage else { return }
        let target = range ?? view.selectedRange
        let name = NSObject(objCReturnValue: key.objCReturnValue())
        if target.length > 0 {
            if let value { storage.addAttribute(name, value: value, range: target) }
            else { storage.removeAttribute(name, range: target) }
            view.textChanged()
            Send.void(view.objcObject, "didChangeText")
        } else {
            let values = attributes()
            if let value { values.set(value, forKey: key) }
            else { Send.void(values.objcObject, "removeObjectForKey:", name.objcObject) }
            pending = values
            view.setTypingAttributes(values)
        }
        setNeedsDisplay(true)
    }

    private var paragraphRange: NSRange {
        guard let view = editor else { return NSRange(location: 0, length: 0) }
        let units = Array(view.string.utf16)
        var start = min(units.count, Int(view.selectedRange.location))
        var end = min(units.count, start + Int(view.selectedRange.length))
        while start > 0 && !LineEndings.endsParagraph(in: units, before: start) { start -= 1 }
        if end == start || !LineEndings.endsParagraph(in: units, before: end) {
            repeat { end = min(end + 1, units.count) } while end < units.count && !LineEndings.endsParagraph(in: units, before: end)
        }
        return NSRange(location: UInt(start), length: UInt(end - start))
    }

    private var paragraph: NSMutableParagraphStyle {
        let style = NSMutableParagraphStyle()
        current?.object(forKey: "NSParagraphStyle")?.as(NSParagraphStyle.self)?.copyValues(to: style)
        return style
    }

    private func list(_ choice: Int) {
        guard let view = editor else { return }
        let range = paragraphRange
        guard view.editable else { return }
        let units = Array(view.string.utf16)
        let start = Int(range.location)
        var lines = LineEndings.lines(of: String(decoding: units[start..<(start + Int(range.length))], as: UTF16.self))
        if lines.count > 1 && lines.last?.isEmpty == true { lines.removeLast() }
        var index = start
        var edits: [(Int, Int, String)] = []
        for (i, line) in lines.enumerated() {
            let digits = line.prefix { $0.isNumber }
            var count = 0
            if line.hasPrefix("• ") || line.hasPrefix("– ") { count = 2 }
            else if !digits.isEmpty && line.dropFirst(digits.count).hasPrefix(". ") { count = digits.utf16.count + 2 }
            let mark = ["", "• ", "– ", "\(i + 1). "][choice]
            edits.append((index, count, mark))
            index += line.utf16.count
            index += LineEndings.length(in: units, at: index)
        }
        var caret = Int(view.selectedRange.location)
        for (offset, count, mark) in edits.reversed() {
            view.replaceCharacters(in: NSRange(location: UInt(offset), length: UInt(count)), with: mark)
            if offset <= caret { caret = max(offset, caret - count) + mark.utf16.count }
        }
        view.setSelectedRange(NSRange(location: UInt(caret), length: 0))
        Send.void(view.objcObject, "didChangeText")
    }

    private func toggle(_ tool: Tool) {
        let f = font
        switch tool {
        case .bold: apply("NSFont", f.with(bold: !f.bold))
        case .italic: apply("NSFont", f.with(italic: !f.italic))
        case .underline, .strike:
            let key = tool == .underline ? "NSUnderline" : "NSStrikethrough"
            apply(key, NSNumber.make(bool: !enabled(key)))
        case .left, .center, .right, .justify:
            let style = paragraph
            style.alignment = alignment(tool)
            apply("NSParagraphStyle", style, range: paragraphRange)
        default:
            popup = popup == tool ? nil : tool
            sizeEntry = ""
            if tool == .ink || tool == .highlight { activeWell = tool }
            refresh()
        }
    }

    private func enabled(_ key: String) -> Bool {
        Send.bool(current?.object(forKey: key)?.objcObject, "boolValue")
    }

    private func alignment(_ tool: Tool) -> Int {
        switch tool {
        case .center: return 1
        case .right: return 2
        case .justify: return 3
        default: return 0
        }
    }

    private func refresh() {
        superview?.as(NSScrollView.self)?.tile()
        setNeedsDisplay(true)
    }

    func dismiss() {
        guard popup != nil else { return }
        popup = nil
        refresh()
    }

    func handleKey(_ event: NSEvent) -> Bool {
        guard popup != nil else { return false }
        let key = event.characters
        if key == "\u{1b}" { dismiss(); return true }
        if popup == .size {
            if key == "\r" {
                if let size = Int(sizeEntry), (1...512).contains(size) { apply("NSFont", font.with(size: CGFloat(size))) }
                dismiss()
                return true
            }
            if key == "\u{7f}" || key == "\u{8}" {
                if !sizeEntry.isEmpty { sizeEntry.removeLast() }
                setNeedsDisplay(true)
                return true
            }
            if !key.isEmpty && key.allSatisfy({ $0.isNumber }) {
                if sizeEntry.count < 3 { sizeEntry += key }
                setNeedsDisplay(true)
                return true
            }
        }
        dismiss()
        return false
    }
}

extension TextInspector {
    private var dark: Bool { Appearances.currentIsDark }
    private var label: NSColor { NSColor.labelColor() }
    private var surface: NSColor { NSColor(white: dark ? 0.16 : 0.95, alpha: 1) }
    private var subtle: NSColor { label.withAlphaComponent(0.18) }
    private var accent: NSColor { NSColor.controlAccentColor() }
    private var pitch: CGFloat { min(1, max(0.6, bounds.width / 546)) }
    private var isPalette: Bool { popup == .ink || popup == .highlight }

    func layout(in rect: CGRect) -> CGFloat {
        barHeight = min(rect.height, editor?.isRulerVisible() == true ? 68 : 36)
        let size = CGSize(width: rect.width, height: popup == nil ? barHeight : rect.height)
        let next = CGRect(origin: rect.origin, size: size)
        if next != frame { setFrame(next) }
        setNeedsDisplay(true)
        return barHeight
    }

    private var controls: [(Tool, CGRect)] {
        var x: CGFloat = 8
        var positions: [(Tool, CGRect)] = []
        for tool in Tool.allCases {
            let width: CGFloat
            switch tool {
            case .family, .face: width = 84
            case .size, .list: width = 52
            case .left, .center, .right, .justify: width = 25
            default: width = 22
            }
            positions.append((tool, CGRect(x: (x * pitch).rounded(), y: 7, width: (width * pitch).rounded(), height: 22)))
            x += width
            switch tool {
            case .strike, .ink, .highlight, .family, .face, .size, .justify: x += 6
            default: break
            }
        }
        return positions
    }

    private func box(_ rect: CGRect, _ color: NSColor, radius: CGFloat = 0) {
        guard let cg = NSGraphicsContext.currentCG else { return }
        if radius > 0 { CG.fill(CG.roundedRect(rect, radius: radius), color, in: cg) }
        else { CG.setFill(cg, color); CG.fillRect(cg, rect) }
    }

    private func caption(_ text: String, _ rect: CGRect, _ color: NSColor, size: CGFloat = 12, bold: Bool = false, italic: Bool = false) {
        let face = NSFont.system(size: size).with(bold: bold, italic: italic)
        let h = Text.lineHeight(face)
        var style = TextStyle()
        style.alignment = 1
        style.maximumLines = 1
        Text.draw([TextRun(text: text, font: face, color: color)],
                  in: CGRect(x: rect.minX, y: (rect.midY - h / 2).rounded(), width: rect.width, height: h), style: style)
    }

    private func swatch(_ color: NSColor?, in rect: CGRect) {
        box(rect, subtle, radius: 5)
        box(rect.insetBy(dx: 1, dy: 1), color ?? surface, radius: 4)
        if color == nil {
            caption("A", rect, label)
            NSColor.redColor().setStroke()
            NSBezierPath.strokeLine(from: CGPoint(x: rect.minX + 3, y: rect.maxY - 3), to: CGPoint(x: rect.maxX - 3, y: rect.minY + 3))
        }
    }

    private var family: String {
        let name = font.name
        return name.hasPrefix(".") ? "Helvetica" : String(name.prefix { $0 != "-" })
    }

    private var faceIndex: Int { (font.bold ? 1 : 0) + (font.italic ? 2 : 0) }
    private var faces: [String] { ["Regular", "Bold", "Italic", "Bold Italic"] }
    private var sizes: [Int] { [9, 10, 11, 12, 14, 16, 18, 20, 24, 28, 32, 36, 48, 64, 72] }
    private var families: [String] { ["Helvetica", "Menlo", "Times", "Courier", "DejaVu Serif", "DejaVu Sans", "Monaco"] }
    private var lists: [String] { ["None", "•  Bullet", "–  Dash", "1.  Numbered"] }

    private func paint() {
        if window is NSColorPanel { paintPanel(); return }
        guard let view = editor else { return }
        box(CGRect(x: 0, y: 0, width: bounds.width, height: barHeight), surface)
        let attributes = current
        let align = paragraph.alignment
        for (tool, rect) in controls {
            var title = ""
            var active = popup == tool
            switch tool {
            case .ink:
                swatch(attributes?.object(forKey: "NSColor")?.as(NSColor.self) ?? view.textColor ?? NSColor.textColor(), in: rect)
                continue
            case .highlight:
                swatch(attributes?.object(forKey: "NSBackgroundColor")?.as(NSColor.self), in: rect)
                continue
            case .bold: title = "B"; active = font.bold
            case .italic: title = "I"; active = font.italic
            case .underline: title = "U"; active = enabled("NSUnderline")
            case .strike: title = "S"; active = enabled("NSStrikethrough")
            case .family: title = family
            case .face: title = faces[faceIndex]
            case .size: title = popup == .size && !sizeEntry.isEmpty ? sizeEntry : String(Int(font.size))
            case .list: title = "☷"
            case .left, .center, .right, .justify:
                active = alignment(tool) == (align == 4 ? 0 : align)
            }
            let ink = active ? NSColor.whiteColor() : label
            box(rect.insetBy(dx: 0.4, dy: 0), active ? accent : label.withAlphaComponent(dark ? 0.13 : 0.08), radius: 4)
            if title.isEmpty {
                for n in 0..<4 {
                    let width: CGFloat = (n % 2 == 0 || tool == .justify ? 13 : 9) * pitch
                    let x = tool == .left ? rect.minX + 6 * pitch : (tool == .right ? rect.maxX - 6 * pitch - width : rect.midX - width / 2)
                    box(CGRect(x: x.rounded(), y: rect.minY + 6 + CGFloat(3 * n), width: width, height: 1), ink)
                }
            } else {
                let menu = rect.width > 29
                var area = rect
                if menu {
                    area.size.width -= 12 * pitch
                    caption("▾", CGRect(x: area.maxX - 2, y: rect.minY, width: 13, height: rect.height), ink)
                }
                caption(title, area, ink, size: (tool == .list ? 16 : 12) * pitch, bold: tool == .bold, italic: tool == .italic)
                if tool == .underline || tool == .strike {
                    box(CGRect(x: rect.midX - 5, y: rect.midY + (tool == .underline ? 6 : 0), width: 10, height: 1), ink)
                }
            }
        }
        if barHeight > 36 { paintRuler() }
        box(CGRect(x: 0, y: barHeight - 1, width: bounds.width, height: 1), subtle)
        if let popup { paintPopup(popup) }
    }

    private var tabStops: [NSTextTab] {
        paragraph.tabStops?.as(NSArray.self)?.elements.compactMap { $0.as(NSTextTab.self) } ?? []
    }

    private func toggleTab(at x: CGFloat) {
        let style = paragraph
        let location = max(1, (x - 5).rounded())
        if let stop = tabStops.first(where: { abs($0.location - location) <= 5 }) {
            style.removeTabStop(stop)
        } else {
            style.addTabStop(NSTextTab(type: 0, location: location))
        }
        apply("NSParagraphStyle", style, range: paragraphRange)
    }

    private func paintRuler() {
        for y: CGFloat in [35, 51] { box(CGRect(x: 0, y: y, width: bounds.width, height: 1), subtle) }
        let step: CGFloat = 72 / 2.54
        for n in 0...Int(bounds.width / step) {
            let x = 5 + CGFloat(n) * step
            box(CGRect(x: x.rounded(), y: 51, width: 1, height: 8), label.withAlphaComponent(0.5))
            box(CGRect(x: (x + step / 2).rounded(), y: 51, width: 1, height: 4), subtle)
            caption(String(n), CGRect(x: x + 1, y: 54, width: 14, height: 12), label, size: 9)
        }
        let stops = tabStops.map { $0.location }
        for x in stops where x < bounds.width {
            caption("▸", CGRect(x: x, y: 36, width: 11, height: 15), label.withAlphaComponent(0.7), size: 13)
        }
        caption("▼", CGRect(x: 0, y: 36, width: 12, height: 15), label, size: 10)
        caption("▼", CGRect(x: bounds.width - 12, y: 36, width: 12, height: 15), label, size: 10)
    }
}

extension TextInspector {
    private var options: [String] {
        switch popup {
        case .family: return families
        case .size: return sizes.map(String.init)
        case .face: return faces
        case .list: return lists
        default: return []
        }
    }

    private var rowHeight: CGFloat { max(1, min(23, (bounds.height - 44) / CGFloat(max(1, options.count)))) }

    private var popover: CGRect {
        let w: CGFloat = isPalette ? 244 : 128
        let h: CGFloat = isPalette ? 274 : CGFloat(options.count) * rowHeight + 8
        let center = controls.first { $0.0 == popup }?.1.midX ?? 0
        return CGRect(x: max(2, min(center - w / 2, bounds.width - w - 2)), y: 34, width: w, height: h)
    }

    private var showColors: CGRect {
        CGRect(x: popover.midX - 55, y: popover.maxY - 34, width: 110, height: 22)
    }

    private func sample(_ column: Int, _ row: Int) -> NSColor? {
        if row == -1 {
            let colors = [0xff2800, 0xff9500, 0xffed00, 0x00f000, 0x00ffff, 0x003dff, 0xff42ff, 0x92278f, 0xae7c42, 0xffffff, 0x888888, 0]
            let rgb = colors[column]
            return NSColor(red: CGFloat(rgb >> 16) / 255, green: CGFloat((rgb >> 8) & 255) / 255, blue: CGFloat(rgb & 255) / 255, alpha: 1)
        }
        if row == 0 { return column == 0 ? nil : NSColor(white: CGFloat(11 - column) / 10, alpha: 1) }
        let hue: [CGFloat] = [192, 217, 255, 284, 333, 7, 23, 38, 43, 54, 67, 94]
        let level = CGFloat(row)
        return NSColor.color(hue: hue[column] / 360, saturation: min(1, (10 - level) / 5),
                             brightness: min(1, 0.15 + level * 0.17), alpha: 1)
    }

    private func cell(_ col: Int, _ row: Int) -> CGRect {
        CGRect(x: popover.minX + 14 + 18 * CGFloat(col), y: popover.minY + (row < 0 ? 14 : 46 + 18 * CGFloat(row)), width: 18, height: 18)
    }

    private func paintPopup(_ tool: Tool) {
        let rect = popover
        box(rect.insetBy(dx: -2, dy: -2), NSColor.blackColor().withAlphaComponent(0.25), radius: 14)
        box(rect, surface, radius: 12)
        if let anchor = controls.first(where: { $0.0 == tool })?.1.midX {
            for i in 0..<7 {
                let half = CGFloat(i + 1)
                box(CGRect(x: anchor - half, y: rect.minY - 7 + CGFloat(i), width: 2 * half, height: 1), surface)
            }
        }
        if isPalette {
            var selected: CGRect?
            let color = current?.object(forKey: colorKey)?.as(NSColor.self) ?? (tool == .ink ? NSColor.textColor() : nil)
            for row in -1...9 {
                for col in 0..<12 {
                    let area = cell(col, row)
                    let sample = sample(col, row)
                    box(area, sample ?? NSColor.whiteColor())
                    if let color, let sample {
                        if abs(color.red - sample.red) + abs(color.green - sample.green) + abs(color.blue - sample.blue) < 0.015 {
                            selected = area
                        }
                    } else if sample == nil {
                        if color == nil { selected = area }
                    }
                    if sample == nil {
                        NSColor.redColor().setStroke()
                        NSBezierPath.strokeLine(from: CGPoint(x: area.minX + 1, y: area.maxY - 1), to: CGPoint(x: area.maxX - 1, y: area.minY + 1))
                    }
                }
            }
            if let selected, color != nil {
                box(selected.insetBy(dx: -4, dy: -4), NSColor.blackColor().withAlphaComponent(0.5), radius: 7)
                box(selected.insetBy(dx: -3, dy: -3), NSColor.whiteColor(), radius: 6)
                box(selected, color ?? surface, radius: 4)
            }
            box(showColors, subtle, radius: 6)
            caption("Show Colors…", showColors, label)
        } else {
            for (i, option) in options.enumerated() {
                let area = CGRect(x: rect.minX + 4, y: rect.minY + 4 + CGFloat(i) * rowHeight, width: rect.width - 8, height: rowHeight)
                let selected = (tool == .family && family == option) || (tool == .face && faceIndex == i) ||
                    (tool == .size && Int(font.size) == sizes[i])
                if selected { box(area, accent, radius: 4) }
                caption(option, area, selected ? NSColor.whiteColor() : label)
            }
        }
    }

    private var colorKey: String { activeWell == .ink ? "NSColor" : "NSBackgroundColor" }

    private func select(_ point: CGPoint, in tool: Tool) {
        if isPalette {
            if showColors.contains(point) { openPanel() }
            else {
                for row in -1...9 {
                    for col in 0..<12 where cell(col, row).contains(point) {
                        let picked = sample(col, row)
                        apply(colorKey, picked)
                        if NSColorPanel.sharedColorPanelExists() {
                            let panel = NSColorPanel.sharedColorPanel()
                            if let picker = panel.contentView?.as(TextInspector.self), picker.owner === self {
                                picker.syncColor(picked ?? NSColor.textColor())
                            }
                        }
                        dismiss()
                        return
                    }
                }
                return
            }
        } else {
            let index = Int((point.y - popover.minY - 4) / rowHeight)
            guard options.indices.contains(index) else { return }
            switch tool {
            case .family:
                let f = NSFont(name: families[index], size: font.size).with(bold: font.bold, italic: font.italic)
                apply("NSFont", f)
            case .face: apply("NSFont", font.with(bold: index & 1 != 0, italic: index & 2 != 0))
            case .size: apply("NSFont", font.with(size: CGFloat(sizes[index])))
            case .list: list(index)
            default: break
            }
        }
        dismiss()
    }

    private func click(_ object: NSObject?) {
        guard let event = object?.as(NSEvent.self) else { return }
        let point = convert(event.locationInWindow, from: nil)
        if window is NSColorPanel {
            if point.y < 198 { drag = 0 }
            else if (199...228).contains(point.y) { drag = 1 }
            else if (243...271).contains(point.y) { drag = 2 }
            else { return }
            updateDrag(object)
        } else if let popup, popover.contains(point) {
            select(point, in: popup)
        } else if let (tool, _) = controls.first(where: { $0.1.contains(point) }) {
            if popup != tool { dismiss() }
            toggle(tool)
        } else if popup == nil && point.y >= 36 && point.y < barHeight {
            toggleTab(at: point.x)
        } else {
            dismiss()
        }
    }
}

extension TextInspector {
    func showTextColors() {
        activeWell = .ink
        dismiss()
        openPanel()
    }

    private func openPanel() {
        let panel = NSColorPanel.sharedColorPanel()
        let picker = TextInspector(frame: CGRect(x: 0, y: 0, width: 220, height: 300))
        picker.owner = self
        picker.syncColor(current?.object(forKey: colorKey)?.as(NSColor.self) ?? NSColor.textColor())
        picker.autoresizingMask = 18
        panel.setContentView(picker)
        panel.setTitle("Colors")
        panel.setReleasedWhenClosed(false)
        panel.setShowsAlpha(true)
        if let parent = window, !panel.isVisible() {
            panel.setFrameOrigin(CGPoint(x: max(0, parent.frame.minX - 236), y: max(0, parent.frame.maxY - 330)))
        }
        panel.orderFront(nil)
    }

    private func syncColor(_ color: NSColor) {
        chosen = color
        panelHue = color.hueComponent()
        panelSaturation = color.saturationComponent()
        NSColorPanel.sharedColorPanel().setColor(color)
        setNeedsDisplay(true)
    }

    private func paintPanel() {
        box(bounds, surface)
        let (h, s, v) = (panelHue, panelSaturation, chosen.brightnessComponent())
        let center = bounds.midX
        let step: CGFloat = 2
        for y in stride(from: -84 as CGFloat, through: 84, by: step) {
            for x in stride(from: -84 as CGFloat, through: 84, by: step) {
                let r = sqrt(x * x + y * y) / 84
                guard r <= 1 else { continue }
                let angle = atan2(-y, x) / (2 * CGFloat.pi)
                let pixel = NSColor.color(hue: angle < 0 ? angle + 1 : angle, saturation: r, brightness: max(v, 0.15), alpha: 1)
                box(CGRect(x: center + x - 1, y: 99 + y, width: step, height: step), pixel)
            }
        }
        func cursor(_ x: CGFloat, _ y: CGFloat, _ color: NSColor) {
            box(CGRect(x: x - 6, y: y - 6, width: 12, height: 12), NSColor.blackColor(), radius: 6)
            box(CGRect(x: x - 5, y: y - 5, width: 10, height: 10), NSColor.whiteColor(), radius: 5)
            box(CGRect(x: x - 3, y: y - 3, width: 6, height: 6), color, radius: 3)
        }
        cursor(center + 84 * s * cos(2 * .pi * h), 100 - 84 * s * sin(2 * .pi * h), chosen)
        for n in 0..<96 {
            let x = center - 96 + CGFloat(2 * n)
            let level = CGFloat(n) / 95
            box(CGRect(x: x, y: 205, width: 2, height: 17), NSColor.color(hue: h, saturation: s, brightness: 1 - level, alpha: 1))
            for j in 0..<3 {
                box(CGRect(x: x, y: CGFloat(248 + 6 * j), width: 2, height: 6), NSColor(white: (n / 3 + j) % 2 == 0 ? 1 : 0.65, alpha: 1))
            }
            box(CGRect(x: x, y: 248, width: 2, height: 18), chosen.withAlphaComponent(level))
        }
        cursor(center - 96 + 192 * (1 - v), 214, chosen)
        cursor(center - 96 + 192 * chosen.alpha, 257, chosen)
        caption("Opacity  \(Int((chosen.alpha * 100).rounded()))%", CGRect(x: 0, y: 226, width: bounds.width, height: 20), label)
        swatch(chosen, in: CGRect(x: center - 96, y: 273, width: 192, height: 20))
    }

    private func updateDrag(_ object: NSObject?) {
        guard let event = object?.as(NSEvent.self), let owner, let drag else { return }
        let point = convert(event.locationInWindow, from: nil)
        let x = point.x - bounds.midX, y = 100 - point.y
        let fraction = min(1, max(0, (x + 96) / 192))
        var (h, s, v) = (panelHue, panelSaturation, chosen.brightnessComponent())
        var alpha = chosen.alpha
        if drag == 0 {
            h = atan2(y, x) / (2 * .pi)
            if h < 0 { h += 1 }
            s = min(1, sqrt(x * x + y * y) / 84)
            if v == 0 { v = 1 }
        } else if drag == 1 { v = 1 - fraction }
        else { alpha = fraction }
        panelHue = h
        panelSaturation = s
        chosen = NSColor.color(hue: h, saturation: s, brightness: v, alpha: alpha)
        NSColorPanel.sharedColorPanel().setColor(chosen)
        owner.apply(owner.colorKey, chosen)
        setNeedsDisplay(true)
    }
}

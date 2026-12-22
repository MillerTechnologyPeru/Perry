import AppKit
import Foundation

// Tab stops, paragraph style refinements, lists, blocks, tables and text
// attachments. Values marked QUIRK were read from the system's AppKit
// (macOS 27.0.1) through its public API.

func runTextBlockTests() {
    // Paragraph styles
    let plain = NSParagraphStyle.default
    check(plain.tabStops.count == 12 && plain.tabStops.first?.location == 28 && plain.tabStops.last?.location == 336, "QUIRK: twelve default tab stops, 28 points apart")
    check(plain.tabStops.allSatisfy { $0.alignment == .left && $0.options.isEmpty }, "QUIRK: the default stops are left stops")
    check(plain.defaultTabInterval == 0 && plain.baseWritingDirection == .natural && plain.hyphenationFactor == 0 && !plain.usesDefaultHyphenation, "QUIRK: the default style's values")
    check(plain.allowsDefaultTighteningForTruncation && plain.lineBreakStrategy.rawValue == 0 && plain.tighteningFactorForTruncation == 0 && plain.headerLevel == 0, "QUIRK: more defaults")
    check(plain.textLists.isEmpty && plain.textBlocks.isEmpty, "no lists or blocks")
    let style = NSMutableParagraphStyle()
    check(style.tabStops.count == 12 && style == plain, "a new mutable style is the default")
    style.addTabStop(NSTextTab(textAlignment: .right, location: 50, options: [:]))
    check(style.tabStops.map(\.location).prefix(3) == [28, 50, 56], "QUIRK: a stop is added in its place")
    style.removeTabStop(NSTextTab(type: .leftTabStopType, location: 28))
    check(style.tabStops.first?.location == 50 && style.tabStops.count == 12, "an equal stop is removed")
    style.tabStops = [NSTextTab(type: .leftTabStopType, location: 100), NSTextTab(type: .leftTabStopType, location: 10)]
    check(style.tabStops.map(\.location) == [100, 10], "QUIRK: stops set together keep their order")
    let empty = NSMutableParagraphStyle()
    empty.tabStops = []
    check(empty != plain, "QUIRK: a style without stops differs from the default")
    let list = NSTextList(markerFormat: .decimal, options: 0)
    style.textLists = [list]
    style.headerLevel = 2
    style.baseWritingDirection = .rightToLeft
    let copy = style.copy() as! NSParagraphStyle
    check(copy.textLists.first === list && copy.headerLevel == 2 && copy.baseWritingDirection == .rightToLeft && copy == style, "copies keep the new values")
    let taken = NSMutableParagraphStyle()
    taken.setParagraphStyle(style)
    check(taken == style && taken.tabStops.count == 2, "setParagraphStyle takes everything")
    // Tabs
    let right = NSTextTab(type: .rightTabStopType, location: 5)
    check(right.alignment == .right && right.tabStopType == .rightTabStopType && right.options.isEmpty, "QUIRK: a right stop")
    check(NSTextTab(type: .centerTabStopType, location: 5).alignment == .center, "QUIRK: a center stop")
    let decimal = NSTextTab(type: .decimalTabStopType, location: 5)
    check(decimal.alignment == .right && decimal.tabStopType == .decimalTabStopType && decimal.options.count == 1, "QUIRK: a decimal stop aligns right with terminators")
    check(NSTextTab(textAlignment: .right, location: 5, options: [NSTextTab.OptionKey(rawValue: "NSTabColumnTerminatorsAttributeName"): NSTextTab.columnTerminators(for: nil)]).tabStopType == .rightTabStopType, "QUIRK: a right stop with terminators is still right")
    check(NSTextTab(type: .leftTabStopType, location: 5) == NSTextTab(textAlignment: .left, location: 5, options: [:]), "equal stops")
    check(NSTextTab.columnTerminators(for: Locale(identifier: "en_US")).contains(".") && NSTextTab.columnTerminators(for: Locale(identifier: "fr_FR")).contains(","), "QUIRK: the decimal separator ends a column")
    // Lists
    check(list.markerFormat.rawValue == "{decimal}" && list.listOptions.rawValue == 0 && list.startingItemNumber == 1 && list.isOrdered && list.marker(forItemNumber: 3) == "3", "QUIRK: a decimal list")
    check(!NSTextList.includesTextListMarkers, "QUIRK: markers are not in the text")
    let markers: [(String, [String], Bool)] = [
        ("{box}", ["\u{25AB}"], false), ("{check}", ["\u{2713}"], false), ("{circle}", ["\u{25E6}"], false), ("{diamond}", ["\u{25C6}"], false),
        ("{disc}", ["\u{2022}"], false), ("{hyphen}", ["\u{2043}"], false), ("{square}", ["\u{25AA}"], false),
        ("{lower-hexadecimal}", ["1", "4", "1b", "1e"], true), ("{upper-hexadecimal}", ["1", "4", "1B", "1E"], true), ("{octal}", ["1", "4", "33", "36"], true),
        ("{lower-alpha}", ["a", "d", "a", "d"], true), ("{upper-latin}", ["A", "D", "A", "D"], true),
        ("{lower-roman}", ["i", "iv", "xxvii", "xxx"], true), ("{upper-roman}", ["I", "IV", "XXVII", "XXX"], true), ("{decimal}", ["1", "4", "27", "30"], true),
    ]
    for (format, expected, ordered) in markers {
        let made = NSTextList(markerFormat: NSTextList.MarkerFormat(rawValue: format), options: 0)
        let numbers = [1, 4, 27, 30].prefix(expected.count == 1 ? 1 : 4)
        check(made.isOrdered == ordered && numbers.map { made.marker(forItemNumber: $0) } == expected, "QUIRK: the markers of \(format)")
    }
    check(NSTextList(markerFormat: NSTextList.MarkerFormat(rawValue: "({decimal})"), options: 0).marker(forItemNumber: 2) == "(2)", "text around the token stays")
    check(NSTextList(markerFormat: NSTextList.MarkerFormat(rawValue: "x"), options: 0).marker(forItemNumber: 2) == "x", "QUIRK: a format without a token is its own marker")
    check(NSTextList(markerFormat: .decimal, options: 1).listOptions.rawValue == 1, "options are kept")
    // Blocks
    let block = NSTextBlock()
    check(block.contentWidth == 0 && block.contentWidthValueType == .absoluteValueType && block.value(for: .width) == 0 && block.verticalAlignment == .topAlignment, "QUIRK: an empty block")
    check(block.backgroundColor == nil && block.borderColor(for: .minX) == nil && block.width(for: .padding, edge: .minX) == 0, "QUIRK: no colors or widths")
    block.setValue(10, type: .percentageValueType, for: .minimumWidth)
    check(block.value(for: .minimumWidth) == 10 && block.valueType(for: .minimumWidth) == .percentageValueType, "a dimension")
    block.setContentWidth(50, type: .absoluteValueType)
    check(block.contentWidth == 50 && block.value(for: .width) == 50, "QUIRK: the content width is the width")
    block.setWidth(3, type: .absoluteValueType, for: .border)
    check([NSRectEdge.minX, .maxX, .minY, .maxY].allSatisfy { block.width(for: .border, edge: $0) == 3 }, "QUIRK: a layer width on every edge")
    block.setBorderColor(.red)
    check(block.borderColor(for: .maxY) == .red, "a border color on every edge")
    let laidOut = NSTextBlock()
    laidOut.setWidth(2, type: .absoluteValueType, for: .padding)
    laidOut.setWidth(1, type: .absoluteValueType, for: .border)
    let container = NSTextContainer(size: NSSize(width: 200, height: 100))
    let content = laidOut.rectForLayout(at: NSPoint(x: 10, y: 0), in: NSRect(x: 0, y: 0, width: 200, height: 100), textContainer: container, characterRange: NSRange(location: 0, length: 1))
    check(content == NSRect(x: 13, y: 3, width: 184, height: 94), "the content lies inside the layers")
    check(laidOut.boundsRect(forContentRect: content, in: NSRect(x: 0, y: 0, width: 200, height: 100), textContainer: container, characterRange: NSRange(location: 0, length: 1)) == NSRect(x: 10, y: 0, width: 190, height: 100), "the bounds grow by the layers")
    // Tables
    let table = NSTextTable()
    check(table.numberOfColumns == 0 && table.layoutAlgorithm == .automaticLayoutAlgorithm && !table.collapsesBorders && !table.hidesEmptyCells, "QUIRK: an empty table")
    let cell = NSTextTableBlock(table: table, startingRow: 1, rowSpan: 2, startingColumn: 3, columnSpan: 4)
    check(cell.table === table && cell.startingRow == 1 && cell.rowSpan == 2 && cell.startingColumn == 3 && cell.columnSpan == 4 && table.numberOfColumns == 0, "QUIRK: a cell does not change the table")
    table.numberOfColumns = 2
    let first = NSTextTableBlock(table: table, startingRow: 0, rowSpan: 1, startingColumn: 1, columnSpan: 1)

    // Attachments
    let attachment = NSTextAttachment()
    check(attachment.contents == nil && attachment.fileType == nil && attachment.fileWrapper == nil && attachment.image == nil && attachment.bounds == .zero, "QUIRK: an empty attachment")
    check(attachment.lineLayoutPadding == 0 && attachment.allowsTextAttachmentView && attachment.usesTextAttachmentView, "QUIRK: attachment view defaults")
    guard let attachmentCell = attachment.attachmentCell as? NSTextAttachmentCell else { check(false, "QUIRK: an attachment makes a cell"); return }
    check(attachmentCell.attachment === attachment && attachment.attachmentCell === attachmentCell && attachmentCell.cellSize() == .zero && attachmentCell.wantsToTrackMouse(), "QUIRK: the cell belongs to the attachment")
    let picture = NSImage(size: NSSize(width: 20, height: 10))
    attachment.image = picture
    check(attachment.attachmentCell == nil, "QUIRK: setting the image lets the cell go")
    let data = NSTextAttachment(data: Data("hi".utf8), ofType: "public.plain-text")
    check(data.contents == Data("hi".utf8) && data.fileType == "public.plain-text" && data.fileWrapper?.regularFileContents == Data("hi".utf8) && data.image == nil, "QUIRK: an attachment of data has a file wrapper")
    let wrapper = FileWrapper(regularFileWithContents: Data([1, 2]))
    let file = NSTextAttachment(fileWrapper: wrapper)
    check(file.contents == nil && file.fileType == "public.plain-text" && file.fileWrapper === wrapper && file.attachmentCell != nil, "QUIRK: an attachment of a file")
    let imageCell = NSTextAttachmentCell(imageCell: picture)
    check(imageCell.cellSize() == NSSize(width: 20, height: 10) && imageCell.cellBaselineOffset() == .zero, "QUIRK: an image cell is as big as its image")
    check(imageCell.cellFrame(for: container, proposedLineFragment: NSRect(x: 0, y: 0, width: 100, height: 20), glyphPosition: NSPoint(x: 5, y: 15), characterIndex: 0) == NSRect(x: 0, y: 0, width: 20, height: 10), "QUIRK: the cell frame ignores the line")
    let bare = NSTextAttachmentCell()
    check(bare.type == .nullCellType && bare.cellSize() == .zero && bare.attachment == nil, "QUIRK: a plain attachment cell")
}

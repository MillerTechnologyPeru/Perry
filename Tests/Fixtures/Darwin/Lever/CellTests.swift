import AppKit
import Foundation

// Cell geometry, drawing hooks and the settings cells gained. Values marked
// QUIRK were read from the system's AppKit (macOS 27.0.1) through its public
// API.

func runCellTests() {
    _ = NSApplication.shared
    let font = NSFont.systemFont(ofSize: 13)
    let helloWidth = ("Hello world" as NSString).size(withAttributes: [.font: font]).width
    let okWidth = ("OK" as NSString).size(withAttributes: [.font: font]).width

    // Text cells.
    let text = NSCell(textCell: "Hello world")
    check(abs(text.cellSize.width - (helloWidth + 4)) < 0.01 && text.cellSize.height == 16, "QUIRK: a text cell is its text plus 4 across, one line high")
    check(text.titleRect(forBounds: NSRect(x: 0, y: 0, width: 100, height: 20)) == NSRect(x: 0, y: 0, width: 100, height: 20), "QUIRK: a plain cell's title fills the bounds")
    check(text.imageRect(forBounds: NSRect(x: 0, y: 0, width: 100, height: 20)) == NSRect(x: 0, y: 0, width: 100, height: 20), "QUIRK: a cell without an image answers its bounds for the image")
    let wrapped = text.cellSize(forBounds: NSRect(x: 0, y: 0, width: 40, height: 100))
    check(wrapped.height == 32 && wrapped.width <= 40, "a wrapping cell measures two lines in a narrow frame")
    text.isBezeled = true
    check(abs(text.cellSize.width - (helloWidth + 10)) < 0.01 && text.cellSize.height == 22, "QUIRK: a bezel adds 10 across and 6 down")
    check(text.titleRect(forBounds: NSRect(x: 0, y: 0, width: 100, height: 20)) == NSRect(x: 3, y: 3, width: 94, height: 14), "QUIRK: the title sits 3 inside a bezel")
    text.isBezeled = false
    text.isBordered = true
    check(abs(text.cellSize.width - (helloWidth + 8)) < 0.01 && text.cellSize.height == 20, "QUIRK: a border adds 8 across and 4 down")
    check(text.drawingRect(forBounds: NSRect(x: 0, y: 0, width: 100, height: 20)) == NSRect(x: 2, y: 2, width: 96, height: 16), "QUIRK: the drawing rectangle sits 2 inside a border")
    text.isBordered = false
    text.wraps = false
    check(text.cellSize(forBounds: NSRect(x: 0, y: 0, width: 40, height: 100)) == NSSize(width: 40, height: 16), "QUIRK: a cell that does not wrap is cut to the bounds' width")
    text.wraps = true
    check(NSCell().cellSize == NSSize(width: 40000, height: 40000), "QUIRK: a null cell asks for 40000 square")
    check(NSCell(textCell: "").cellSize == NSSize(width: 4, height: 16), "an empty text cell")

    // Images in plain cells.
    let picture = NSImage(size: NSSize(width: 16, height: 8))
    let imageCell = NSCell(imageCell: picture)
    check(imageCell.cellSize == NSSize(width: 16, height: 8), "an image cell is its image's size")
    check(imageCell.imageRect(forBounds: NSRect(x: 0, y: 0, width: 100, height: 20)) == NSRect(x: 42, y: 6, width: 16, height: 8), "QUIRK: the image is centered at its size")
    check(imageCell.imageRect(forBounds: NSRect(x: 0, y: 0, width: 20, height: 4)) == NSRect(x: 2, y: 0, width: 16, height: 4), "QUIRK: on an axis where it does not fit, the image takes the frame")
    check(imageCell.imageRect(forBounds: NSRect(x: 0, y: 0, width: 10, height: 20)) == NSRect(x: 0, y: 6, width: 10, height: 8), "QUIRK: the same across")

    // Settings and their defaults.
    check(text.controlTint == .defaultControlTint && !text.truncatesLastVisibleLine && !text.usesSingleLineMode && text.focusRingType == .default && NSCell.defaultFocusRingType == .exterior, "QUIRK: tint, truncation, single line and focus ring defaults")
    check(!text.showsFirstResponder && !text.allowsEditingTextAttributes && !text.importsGraphics && text.allowsUndo && text.mouseDownFlags == 0 && !text.isOpaque, "QUIRK: more defaults")
    check(text.interiorBackgroundStyle == .normal && text.acceptsFirstResponder && !NSCell.prefersTrackingUntilMouseUp && text.baseWritingDirection == .natural && text.menu == nil && NSCell.defaultMenu == nil && !text.wantsNotificationForMarkedText, "QUIRK: and the rest")
    var delay: Float = 0, interval: Float = 0
    text.getPeriodicDelay(&delay, interval: &interval)
    check(delay == 0.2 && interval == 0.025, "QUIRK: a cell repeats after 0.2 seconds every 0.025")
    text.isEnabled = false
    check(!text.acceptsFirstResponder, "a disabled cell takes no focus")
    text.isEnabled = true
    text.refusesFirstResponder = true
    check(!text.acceptsFirstResponder, "a refusing cell takes no focus")
    text.refusesFirstResponder = false
    text.focusRingType = .none
    text.truncatesLastVisibleLine = true
    check(text.focusRingType == .none && text.truncatesLastVisibleLine, "settings are kept")

    // Attributes by number.
    let attributes = NSCell(textCell: "x")
    attributes.isBordered = true
    check((0...16).map { attributes.cellAttribute(NSCell.Attribute(rawValue: UInt($0))!) } == [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0], "QUIRK: a bordered text cell answers 1 only for the bordered attribute")
    attributes.setCellAttribute(.cellDisabled, to: 1)
    check(!attributes.isEnabled && attributes.cellAttribute(.cellDisabled) == 1, "setting the disabled attribute")
    attributes.setCellAttribute(.cellState, to: 5)
    check(attributes.state == .on, "QUIRK: any nonzero state attribute is on")
    attributes.setCellAttribute(.cellHighlighted, to: 1)
    check(attributes.isHighlighted, "setting the highlighted attribute")
    attributes.highlight(false, withFrame: .zero, in: NSView())
    check(!attributes.isHighlighted, "highlight:withFrame:inView: sets the highlight")

    // Taking values.
    let taker = NSCell(textCell: "A")
    taker.takeIntegerValueFrom(NSNumber(value: 4))
    check((taker.objectValue as? NSNumber)?.intValue == 4, "taking an integer")
    let source = NSCell(textCell: "12.5")
    taker.takeDoubleValueFrom(source)
    check((taker.objectValue as? NSNumber)?.doubleValue == 12.5, "taking a double")
    taker.takeStringValueFrom(source)
    check(taker.objectValue as? String == "12.5", "taking a string")
    taker.takeIntValueFrom(source)
    check((taker.objectValue as? NSNumber)?.intValue == 12, "taking an int")
    taker.takeObjectValueFrom(source)
    check(taker.objectValue as? String == "12.5", "taking an object")

    // Attributed values and copies.
    let attributed = NSCell(textCell: "Hello").attributedStringValue
    let style = attributed.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle
    check(attributed.string == "Hello" && (attributed.attribute(.font, at: 0, effectiveRange: nil) as? NSFont) == font && style?.alignment == .left, "QUIRK: the attributed value carries the font and alignment")
    let original = NSCell(textCell: "copy me")
    original.isBordered = true
    let copy = original.copy() as! NSCell
    check(copy !== original && copy.stringValue == "copy me" && copy.isBordered && copy.font == original.font, "a copy keeps the values")

    // Hit testing.
    let view = NSView(frame: NSRect(x: 0, y: 0, width: 100, height: 20))
    let down = NSEvent.mouseEvent(with: .leftMouseDown, location: NSPoint(x: 5, y: 5), modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    let inside = NSRect(x: 0, y: 0, width: 100, height: 20), outside = NSRect(x: 50, y: 50, width: 100, height: 20)
    check(NSCell(textCell: "x").hitTest(for: down, in: inside, of: view) == .contentArea && NSCell(textCell: "x").hitTest(for: down, in: outside, of: view) == [], "QUIRK: a text cell is hit in its frame")
    check(NSCell(imageCell: picture).hitTest(for: down, in: inside, of: view) == [], "QUIRK: an image cell is hit only on its image")
    check(NSButtonCell(textCell: "x").hitTest(for: down, in: inside, of: view) == [.contentArea, .trackableArea], "QUIRK: a button cell tracks")
    let editable = NSCell(textCell: "x")
    editable.isEditable = true
    check(editable.hitTest(for: down, in: inside, of: view) == [.contentArea, .editableTextArea], "QUIRK: editable text")
    check(NSCell(textCell: "x").focusRingMaskBounds(forFrame: inside, in: view) == .zero && NSCell(textCell: "x").expansionFrame(withFrame: inside, in: view) == .zero, "QUIRK: no focus shape or expansion frame")

    // Button cells.
    let button = NSButtonCell(textCell: "OK")
    let half = { (w: CGFloat) -> CGFloat in (w * 2).rounded(.up) / 2 }
    check(button.cellSize == NSSize(width: half(okWidth) + 24, height: 24), "QUIRK: a push button is its title plus 24, 24 high")
    check(button.drawingRect(forBounds: NSRect(x: 0, y: 0, width: 100, height: 32)) == NSRect(x: 12, y: 4, width: 76, height: 24), "QUIRK: the bezel's inside")
    check(button.imageRect(forBounds: NSRect(x: 0, y: 0, width: 100, height: 32)) == .zero, "a button without an image has no image rectangle")
    check(button.titleRect(forBounds: NSRect(x: 0, y: 0, width: 100, height: 32)).minY == 8 && button.titleRect(forBounds: NSRect(x: 0, y: 0, width: 100, height: 32)).height == 16, "QUIRK: the title is centered")
    check((0...14).map { button.cellAttribute(NSCell.Attribute(rawValue: UInt($0))!) } == [0, 0, 1, 0, 0, 0, 0, 1, 0, 1, 0, 0, 0, 0, 0], "QUIRK: a push button's attributes follow its masks")
    button.getPeriodicDelay(&delay, interval: &interval)
    check(delay == 0.4 && interval == 0.075, "QUIRK: a button repeats after 0.4 seconds every 0.075")
    button.setPeriodicDelay(1, interval: 0.5)
    button.getPeriodicDelay(&delay, interval: &interval)
    check(delay == 1 && interval == 0.5, "the repeat timing is kept")
    check(!button.isOpaque && !button.imageDimsWhenDisabled && button.backgroundColor == nil && button.gradientType == .none && button.keyEquivalentFont == font, "QUIRK: button cell defaults")
    check(button.attributedTitle.string == "OK" && (button.attributedTitle.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle)?.alignment == .center && button.attributedAlternateTitle.length == 0, "the attributed titles")
    button.attributedTitle = NSAttributedString(string: "Bold")
    check(button.title == "Bold", "an attributed title sets the title")
    button.title = "OK"
    button.setButtonType(.switch)
    check(button.cellSize == NSSize(width: half(okWidth) + 22, height: 16), "QUIRK: a check box is its title plus 22, a line high")
    check(button.imageRect(forBounds: NSRect(x: 0, y: 0, width: 100, height: 18)) == NSRect(x: 0, y: 1, width: 16, height: 16), "QUIRK: the box of a check box")
    check(button.titleRect(forBounds: NSRect(x: 0, y: 0, width: 100, height: 18)) == NSRect(x: 22, y: 1, width: half(okWidth), height: 16), "QUIRK: the title after the box")
    check((0...14).map { button.cellAttribute(NSCell.Attribute(rawValue: UInt($0))!) } == [0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 1, 1, 1], "QUIRK: a check box's attributes")
    let borderless = NSButtonCell(textCell: "OK")
    borderless.isBordered = false
    check(borderless.cellSize == NSSize(width: okWidth.rounded(.up) + 4, height: 16), "QUIRK: a borderless button is its title plus 4")
    let wide = NSButtonCell(textCell: "Hello world")
    wide.bezelStyle = .smallSquare
    check(wide.cellSize == NSSize(width: half(helloWidth) + 6, height: 22), "QUIRK: a small square button")
    wide.bezelStyle = .circular
    check(wide.cellSize == NSSize(width: half(helloWidth) + 8, height: 24), "QUIRK: a circular button")
    let imageButton = NSButtonCell(imageCell: picture)
    check(imageButton.cellSize == NSSize(width: 40, height: 24), "QUIRK: an image button is its image plus 24")
    imageButton.title = "Hello"
    imageButton.imagePosition = .imageLeft
    let helloHalf = half(("Hello" as NSString).size(withAttributes: [.font: font]).width)
    check(imageButton.cellSize == NSSize(width: 16 + 2 + helloHalf + 24, height: 24), "QUIRK: an image beside the title")
    imageButton.imagePosition = .imageAbove
    check(imageButton.cellSize == NSSize(width: helloHalf + 24, height: 24), "QUIRK: an image above the title")
    let big = NSButtonCell(imageCell: NSImage(size: NSSize(width: 40, height: 40)))
    check(big.cellSize == NSSize(width: 64, height: 48), "QUIRK: a tall image makes the bezel 8 higher")
    big.isBordered = false
    check(big.cellSize == NSSize(width: 40, height: 40), "a borderless image button is its image")

    // Image cells and views.
    let pictureCell = NSImageCell(imageCell: picture)
    check(pictureCell.imageScaling == .scaleProportionallyDown && pictureCell.imageAlignment == .alignCenter && pictureCell.imageFrameStyle == .none, "image cell defaults")
    check(pictureCell.objectValue as? NSImage === picture && pictureCell.type == .nullCellType && pictureCell.cellSize == .zero, "QUIRK: the value is the image, the type null and the size the frame's")
    check(pictureCell.imageRect(forBounds: NSRect(x: 0, y: 0, width: 100, height: 40)) == NSRect(x: 0, y: 0, width: 100, height: 40), "QUIRK: the image rectangle is the bounds")
    let frames: [(NSImageView.FrameStyle, NSSize, NSRect)] = [
        (.none, .zero, NSRect(x: 0, y: 0, width: 100, height: 40)),
        (.photo, NSSize(width: 6, height: 6), NSRect(x: 1, y: 2, width: 97, height: 37)),
        (.grayBezel, NSSize(width: 18, height: 21), NSRect(x: 8, y: 8, width: 84, height: 24)),
        (.groove, NSSize(width: 4, height: 4), NSRect(x: 2, y: 2, width: 96, height: 36)),
        (.button, NSSize(width: 4, height: 4), NSRect(x: 2, y: 2, width: 96, height: 36)),
    ]
    for (style, size, rect) in frames {
        pictureCell.imageFrameStyle = style
        check(pictureCell.cellSize == size && pictureCell.drawingRect(forBounds: NSRect(x: 0, y: 0, width: 100, height: 40)) == rect, "QUIRK: frame style \(style.rawValue)")
    }
    pictureCell.imageScaling = .scaleProportionallyUpOrDown
    let pictureCopy = pictureCell.copy() as! NSImageCell
    check(pictureCopy.imageScaling == .scaleProportionallyUpOrDown && pictureCopy.imageFrameStyle == .button, "a copy keeps the scaling and frame")

    let imageView = NSImageView(frame: NSRect(x: 0, y: 0, width: 50, height: 50))
    check(imageView.cell is NSImageCell && imageView.imageScaling == .scaleProportionallyDown && imageView.imageFrameStyle == .none && !imageView.isEditable && imageView.animates && imageView.allowsCutCopyPaste && imageView.contentTintColor == nil && imageView.image == nil, "QUIRK: image view defaults")
    imageView.image = picture
    check(imageView.cell?.image === picture && imageView.objectValue as? NSImage === picture && imageView.intrinsicContentSize == NSSize(width: 16, height: 8), "QUIRK: the image is the value and the intrinsic size")
    imageView.imageFrameStyle = .grayBezel
    check(imageView.intrinsicContentSize == NSSize(width: -1, height: -1), "QUIRK: a framed image view has no intrinsic size")
    imageView.objectValue = nil
    check(imageView.image == nil, "clearing the value clears the image")
    let made = NSImageView(image: picture)
    check(made.frame == .zero && made.image === picture && made.imageScaling == .scaleProportionallyDown, "QUIRK: an image view made with an image has a zero frame")

    // Controls size and draw through their cells.
    let sized = NSButton(frame: .zero)
    sized.title = "OK"
    sized.sizeToFit()
    check(sized.frame.size == NSSize(width: (half(okWidth) + 24).rounded(.up), height: 24), "sizeToFit takes the cell's size")
    check(sized.sizeThatFits(NSSize(width: 500, height: 500)) == sized.cell!.cellSize, "sizeThatFits answers the cell's size")
    check(NSControl(frame: .zero).intrinsicContentSize == NSSize(width: -1, height: -1), "a plain control has no intrinsic size")
    check(sized.currentEditor() == nil && !sized.allowsExpansionToolTips, "no editor and no expansion tool tips")
}

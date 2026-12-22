import AppKit
import Foundation

// The kinds of touch bar item, and the parts of scrubbers. The expected
// values were read back from the system's own AppKit on macOS 27.0.1 with
// the same calls, on a Mac without a Touch Bar.

/// Counts the actions it is sent and keeps the last sender.
private final class TouchBarActionCounter: NSObject {
    var count = 0
    var sender: Any?
    @objc func act(_ sender: Any?) {
        count += 1
        self.sender = sender
    }
}

/// Ten items of 50 by 30, or of sizes growing by 10 when asked.
private final class ScrubberItems: NSObject, NSScrubberDataSource, NSScrubberFlowLayoutDelegate {
    var count = 10
    var sized = false
    var made = 0
    func numberOfItems(for scrubber: NSScrubber) -> Int { count }
    func scrubber(_ scrubber: NSScrubber, viewForItemAt index: Int) -> NSScrubberItemView {
        made += 1
        let view = NSScrubberTextItemView()
        view.title = "\(index)"
        return view
    }
}

/// Gives items sizes that grow with their index.
private final class GrowingSizes: NSObject, NSScrubberDataSource, NSScrubberFlowLayoutDelegate {
    func numberOfItems(for scrubber: NSScrubber) -> Int { 3 }
    func scrubber(_ scrubber: NSScrubber, viewForItemAt index: Int) -> NSScrubberItemView { NSScrubberItemView() }
    func scrubber(_ scrubber: NSScrubber, layout: NSScrubberFlowLayout, sizeForItemAt itemIndex: Int) -> NSSize {
        NSSize(width: 10 * (itemIndex + 1), height: 20)
    }
}

private func indexes(_ attributes: Set<NSScrubberLayoutAttributes>) -> [Int] { attributes.map(\.itemIndex).sorted() }

func runTouchBarItemTests() {
    _ = NSApplication.shared
    let counter = TouchBarActionCounter()

    let button = NSButtonTouchBarItem(identifier: .init("b"), title: "Hi", target: counter, action: #selector(TouchBarActionCounter.act(_:)))
    check(button.title == "Hi" && button.image == nil && button.bezelColor == nil && button.isEnabled
          && button.customizationLabel == "", "a button item's defaults")
    let buttonView = button.view as? NSButton
    check(buttonView?.title == "Hi", "a button item shows a button with its title")
    buttonView?.performClick(nil)
    check(counter.count == 1 && counter.sender as? NSButtonTouchBarItem === button, "pressing sends the action from the item")
    button.title = "X"
    button.isEnabled = false
    check(buttonView?.title == "X" && buttonView?.isEnabled == false, "the button follows the item")
    let plainButton = NSButtonTouchBarItem(identifier: .init("b2"))
    check(plainButton.title == "" && plainButton.view is NSButton, "a plain button item has no title")

    let picker = NSColorPickerTouchBarItem.colorPicker(withIdentifier: .init("c"))
    check(picker.color == NSColor(genericGamma22White: 0, alpha: 1) && picker.showsAlpha && picker.allowedColorSpaces == nil
          && picker.isEnabled && picker.target == nil && picker.action == nil, "a colour picker's defaults")
    check(picker.customizationLabel == "Color Picker", "a colour picker's palette name")
    check(picker.colorList.name == "ApplePopoverTopBar" && picker.colorList.allKeys.count == 12
          && picker.colorList.allKeys.first == "Red" && picker.colorList.allKeys.last == "Black",
          "a colour picker's standard colours")
    picker.target = counter
    picker.action = #selector(TouchBarActionCounter.act(_:))
    counter.count = 0
    picker.color = .blue
    check(counter.count == 0 && picker.color == .blue, "setting the colour does not send the action")
    let ownList = NSColorList(name: "TouchBarItemTests")
    picker.colorList = ownList
    check(picker.colorList === ownList, "a picker keeps its own list")
    picker.setValue(nil, forKey: "colorList")
    check(picker.colorList.name == "ApplePopoverTopBar", "a nil list is the standard one")
    picker.isEnabled = false
    check((picker.view as? NSButton)?.isEnabled == false, "the picker's button follows it")
    check((NSColorPickerTouchBarItem.textColorPicker(withIdentifier: .init("t")).view as? NSButton)?.image?.value(forKey: "name") as? String
          == "NSTouchBarColorPickerFont", "a text colour picker shows a letter")

    let slider = NSSliderTouchBarItem(identifier: .init("s"))
    check(slider.slider.minValue == 0 && slider.slider.maxValue == 1 && slider.doubleValue == 0, "a slider item's slider")
    check(slider.minimumSliderWidth == 64 && slider.maximumSliderWidth == CGFloat(Float.greatestFiniteMagnitude),
          "a slider item's widths")
    check(slider.label == nil && slider.minimumValueAccessory == nil && slider.maximumValueAccessory == nil
          && slider.valueAccessoryWidth.rawValue == 36 && slider.customizationLabel == "", "a slider item's other defaults")
    slider.label = "Volume"
    check(slider.customizationLabel == "", "the label is not the palette name")
    slider.doubleValue = 0.7
    check(slider.slider.doubleValue == 0.7, "the item's value is the slider's")
    slider.slider.doubleValue = 0.3
    check(slider.doubleValue == 0.3, "the slider's value is the item's")
    check(slider.view.activeCompressionOptions.isEmpty, "a slider item is not shrunk")
    check(NSSliderAccessory.Width.default.rawValue == 36 && NSSliderAccessory.Width.wide.rawValue == 72, "accessory widths")

    let stepper = NSStepperTouchBarItem(identifier: .init("st"), formatter: NumberFormatter())
    check(stepper.minValue == 0 && stepper.maxValue == 59 && stepper.increment == 1 && stepper.value == 0
          && stepper.customizationLabel == "", "a stepper item's defaults")
    stepper.value = 500
    check(stepper.value == 59, "a value is held at the highest")
    stepper.value = -3
    check(stepper.value == 0, "a value is held at the lowest")
    stepper.value = 20
    stepper.maxValue = 10
    check(stepper.value == 10, "a lower highest brings the value down")
    stepper.minValue = 5
    stepper.maxValue = 2
    check(stepper.value == 5 && stepper.minValue == 5 && stepper.maxValue == 2, "the lowest wins over the highest")
    stepper.target = counter
    stepper.action = #selector(TouchBarActionCounter.act(_:))
    counter.count = 0
    stepper.value = 3
    check(counter.count == 0, "setting the value does not send the action")

    let popover = NSPopoverTouchBarItem(identifier: .init("p"))
    check(popover.showsCloseButton && popover.pressAndHoldTouchBar == nil && popover.customizationLabel == ""
          && popover.popoverTouchBar.defaultItemIdentifiers.isEmpty, "a popover item's defaults")
    let collapsed = popover.collapsedRepresentation as? NSButton
    check(collapsed != nil && popover.view === collapsed && collapsed?.target === popover
          && collapsed?.action == #selector(NSPopoverTouchBarItem.showPopover(_:)), "the collapsed button opens the popover")
    popover.collapsedRepresentationLabel = "More"
    check(collapsed?.title == "More", "the collapsed button shows the label")
    popover.showPopover(nil)
    popover.dismissPopover(nil)
    let ownView = NSView()
    popover.collapsedRepresentation = ownView
    check(popover.collapsedRepresentation === ownView && popover.view === ownView, "a collapsed view of the program's")
    let press = popover.makeStandardActivatePopoverGestureRecognizer() as? NSPressGestureRecognizer
    check(press?.minimumPressDuration == 0.25 && press?.allowableMovement == 5, "the standard press recognizer")

    let options = NSPickerTouchBarItem(identifier: .init("pk"), labels: ["a", "b", "c"], selectionMode: .selectOne,
                                       target: counter, action: #selector(TouchBarActionCounter.act(_:)))
    check(options.numberOfOptions == 3 && options.label(at: 0) == "a" && options.selectedIndex == -1
          && options.controlRepresentation == .automatic && options.collapsedRepresentationLabel == ""
          && options.selectionColor == nil && options.isEnabled && options.isEnabled(at: 0) && options.customizationLabel == "",
          "a picker item's defaults")
    check(options.image(at: 0)?.size == .zero, "an option without an image has an empty one")
    options.numberOfOptions = 5
    check(options.label(at: 4) == "" && options.isEnabled(at: 4), "new options are blank")
    checkRaises("picker-label", "NSRangeException", "a label past the end raises") { _ = options.label(at: 9) }
    checkRaises("picker-choice", "NSRangeException", "a choice past the end raises") { options.selectedIndex = 7 }
    checkRaises("picker-nil-image", "NSInvalidArgumentException", "a nil image raises") {
        options.setImage(nil, at: 0)
    }
    check(!options.isEnabled(at: 9), "an option past the end is not enabled")
    options.selectedIndex = 1
    options.numberOfOptions = 2
    check(options.selectedIndex == 1, "fewer options keep a choice that is still there")
    options.numberOfOptions = 0
    check(options.selectedIndex == -1, "a choice past the end is forgotten")
    let momentary = NSPickerTouchBarItem(identifier: .init("m"), labels: ["x"], selectionMode: .momentary, target: nil, action: nil)
    momentary.selectedIndex = 0
    check(momentary.selectedIndex == -1, "a momentary picker keeps no choice")

    let share = NSSharingServicePickerTouchBarItem(identifier: .init("sh"))
    check(share.isEnabled && share.buttonTitle == "" && share.buttonImage?.value(forKey: "name") as? String == "NSTouchBarShareTemplate"
          && share.delegate == nil && share.customizationLabel == "Share", "a sharing item's defaults")
    share.buttonTitle = "T"
    share.isEnabled = false
    check((share.view as? NSButton)?.title == "T" && (share.view as? NSButton)?.isEnabled == false,
          "the share button follows the item")

    let candidates = NSCandidateListTouchBarItem<AnyObject>(identifier: .init("cl"))
    check(candidates.client == nil && !candidates.isCollapsed && candidates.allowsCollapsing
          && candidates.isCandidateListVisible && candidates.allowsTextInputContextCandidates
          && candidates.candidates.isEmpty && candidates.customizationLabel == "", "a candidate list's defaults")
    candidates.setCandidates(["x" as NSString, "y" as NSString], forSelectedRange: NSRange(location: 0, length: 1), in: "z")
    check(candidates.candidates.count == 2, "a candidate list keeps its candidates")
    candidates.update(withInsertionPointVisibility: false)
    check(!candidates.isCandidateListVisible, "the list hides with the insertion point")
    candidates.update(withInsertionPointVisibility: true)
    candidates.isCollapsed = true
    check(!candidates.isCandidateListVisible && candidates.isCollapsed, "a folded list is hidden")
    candidates.allowsCollapsing = false
    check(!candidates.isCollapsed, "forbidding folding unfolds the list")
    check(NSView().candidateListTouchBarItem == nil, "a view offers no candidate list")
    check(NSTouchBarItem.Identifier.candidateList.rawValue == "NSTouchBarItemIdentifierCandidateList", "the candidate list identifier")

    let alert = NSGroupTouchBarItem(alertStyleWithIdentifier: .init("g"))
    check(alert.prefersEqualWidths && alert.preferredItemWidth == 108 && alert.groupTouchBar.defaultItemIdentifiers.isEmpty,
          "an alert-style group")
    check(alert.effectiveCompressionOptions.isEmpty && alert.prioritizedCompressionOptions
          == [NSUserInterfaceCompressionOptions.breakEqualWidths, .reduceMetrics, .hideText, .hideImages], "a group's ways of shrinking")
    let allowed = NSGroupTouchBarItem(identifier: .init("g2"), items: [button], allowedCompressionOptions: .hideImages)
    check(allowed.preferredItemWidth == -1 && allowed.prioritizedCompressionOptions == [NSUserInterfaceCompressionOptions.hideImages],
          "a group shrinking only as allowed")

    let base = NSScrubberLayout()
    check(NSScrubberLayout.layoutAttributesClass == NSScrubberLayoutAttributes.self && base.scrubber == nil
          && base.visibleRect == .zero && base.scrubberContentSize == .zero && base.layoutAttributesForItem(at: 0) == nil
          && base.layoutAttributesForItems(in: NSRect(x: 0, y: 0, width: 100, height: 100)).isEmpty,
          "a plain layout places nothing")
    check(!base.shouldInvalidateLayoutForSelectionChange && !base.shouldInvalidateLayoutForHighlightChange
          && base.automaticallyMirrorsInRightToLeftLayout
          && !base.shouldInvalidateLayoutForChange(fromVisibleRect: .zero, toVisibleRect: NSRect(x: 0, y: 0, width: 1, height: 1)),
          "a plain layout's answers")

    let scrubber = NSScrubber(frame: NSRect(x: 0, y: 0, width: 300, height: 30))
    let items = ScrubberItems()
    scrubber.dataSource = items
    check(scrubber.highlightedIndex == -1 && !scrubber.showsAdditionalContentIndicators && scrubber.backgroundView == nil
          && scrubber.scrubberLayout.scrubber === scrubber, "a scrubber's other defaults")
    scrubber.reloadData()
    let layout = scrubber.scrubberLayout
    check(layout.visibleRect == NSRect(x: 0, y: 0, width: 300, height: 30)
          && layout.scrubberContentSize == NSSize(width: 500, height: 30), "a flow layout's content")
    let third = layout.layoutAttributesForItem(at: 2)
    check(third?.itemIndex == 2 && third?.frame == NSRect(x: 100, y: 0, width: 50, height: 30) && third?.alpha == 1,
          "a flow layout places items in a row")
    check(layout.layoutAttributesForItem(at: 99)?.frame.minX == 4950 && layout.layoutAttributesForItem(at: -1)?.frame.minX == -50,
          "a flow layout continues the row")
    check(indexes(layout.layoutAttributesForItems(in: NSRect(x: 0, y: 0, width: 130, height: 30))) == [0, 1, 2, 3],
          "the items in a rectangle")
    let spaced = NSScrubberFlowLayout()
    scrubber.scrubberLayout = spaced
    spaced.itemSpacing = 5
    spaced.itemSize = NSSize(width: 40, height: 30)
    check(spaced.scrubber === scrubber && spaced.scrubberContentSize == NSSize(width: 445, height: 30)
          && spaced.layoutAttributesForItem(at: 1)?.frame == NSRect(x: 45, y: 0, width: 40, height: 30),
          "spacing between items")
    check(scrubber.itemViewForItem(at: 0) == nil && items.made == 0, "no item views are made before the scrubber is shown")

    items.count = 12
    scrubber.insertItems(at: IndexSet(integersIn: 0..<2))
    check(scrubber.numberOfItems == 12, "inserting reads the count again")
    items.count = 11
    scrubber.removeItems(at: IndexSet(integer: 3))
    check(scrubber.numberOfItems == 11, "removing reads the count again")
    scrubber.selectedIndex = 5
    scrubber.moveItem(at: 5, to: 1)
    check(scrubber.selectedIndex == 1, "the selection moves with its item")
    scrubber.selectedIndex = 4
    items.count = 10
    scrubber.removeItems(at: IndexSet(integer: 1))
    check(scrubber.selectedIndex == 3, "removing an item before the selection moves it back")
    items.count = 11
    scrubber.insertItems(at: IndexSet(integer: 0))
    check(scrubber.selectedIndex == 4, "inserting an item before the selection moves it on")
    var ran = 0
    scrubber.performSequentialBatchUpdates { ran += 1 }
    check(ran == 1, "a batch runs its block")
    scrubber.selectedIndex = -5
    check(scrubber.selectedIndex == -5, "a negative selection is kept")

    let growing = GrowingSizes()
    let sized = NSScrubber(frame: NSRect(x: 0, y: 0, width: 300, height: 30))
    sized.dataSource = growing
    sized.delegate = growing
    sized.reloadData()
    let sizedLayout = sized.scrubberLayout
    check(sizedLayout.scrubberContentSize == NSSize(width: 60, height: 30)
          && sizedLayout.layoutAttributesForItem(at: 1)?.frame == NSRect(x: 10, y: 5, width: 20, height: 20)
          && sizedLayout.layoutAttributesForItem(at: 2)?.frame == NSRect(x: 30, y: 5, width: 30, height: 20),
          "the delegate's sizes, centred")
    let proportional = NSScrubberProportionalLayout(numberOfVisibleItems: 4)
    sized.scrubberLayout = proportional
    check(proportional.numberOfVisibleItems == 4 && proportional.scrubberContentSize == NSSize(width: 225, height: 30)
          && proportional.layoutAttributesForItem(at: 1)?.frame == NSRect(x: 75, y: 0, width: 75, height: 30),
          "a proportional layout shares the width")
    check(NSScrubberProportionalLayout().numberOfVisibleItems == 5, "a proportional layout shows five items")

    let attributes = NSScrubberLayoutAttributes(forItemAt: 7)
    check(attributes.itemIndex == 7 && attributes.frame == .zero && attributes.alpha == 1
          && attributes.isEqual(attributes.copy()), "made attributes")
    check(NSScrubberLayoutAttributes().itemIndex == -1, "plain attributes have no index")

    check(NSScrubberSelectionStyle.outlineOverlay === NSScrubberSelectionStyle.outlineOverlay
          && NSScrubberSelectionStyle.outlineOverlay.makeSelectionView() != nil
          && NSScrubberSelectionStyle.roundedBackground.makeSelectionView() != nil
          && NSScrubberSelectionStyle().makeSelectionView() == nil, "selection styles")

    let text = NSScrubberTextItemView()
    check(text.title == "" && text.textField.stringValue == "" && text.textField.alignment == .center && text.subviews.count == 1,
          "a text item view")
    text.title = "Hi"
    check(text.textField.stringValue == "Hi", "the title is the field's")
    let image = NSScrubberImageItemView()
    check(image.imageAlignment == .alignCenter && image.imageView.imageScaling == .scaleProportionallyUpOrDown
          && image.subviews.count == 1, "an image item view")
    image.imageAlignment = .alignLeft
    check(image.imageView.imageAlignment == .alignLeft, "the alignment is the image view's")
}

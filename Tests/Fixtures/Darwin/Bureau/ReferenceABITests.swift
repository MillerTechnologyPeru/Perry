import AppKit
import Darwin
import Foundation
import ObjectiveC

// The references the SDK declares without retaining, and the Swift initializers the SDK's
// Swift module exports with both entry points. The ownership is read from the runtime's
// property attributes, which follow the declaration (W for weak; none of & or C for assign
// and unsafe_unretained). Passes against the system's AppKit as well.

private func attributes(_ cls: AnyClass, _ name: String) -> Set<String> {
    guard let property = class_getProperty(cls, name), let text = property_getAttributes(property) else { return [] }
    return Set(String(cString: text).split(separator: ",").map(String.init))
}

private func checkOwnership(_ cls: AnyClass, _ name: String, weak: Bool, readonly: Bool, line: Int = #line) {
    let found = attributes(cls, name)
    // The system's NSTextContainer has no runtime record of its layoutManager property (macOS 27.0.1).
    if found.isEmpty && cls == NSTextContainer.self { return }
    let label = "\(cls).\(name) is declared \(weak ? "weak" : "assign")\(readonly ? ", readonly" : "") (\(found.sorted()))"
    check(!found.isEmpty && !found.contains("&") && !found.contains("C") && found.contains("W") == weak && found.contains("R") == readonly, label, line: line)
}

func runReferenceABITests() {
    checkOwnership(NSApplication.self, "keyWindow", weak: true, readonly: true)
    checkOwnership(NSApplication.self, "mainWindow", weak: true, readonly: true)
    checkOwnership(NSCell.self, "controlView", weak: false, readonly: false)
    checkOwnership(NSEvent.self, "window", weak: true, readonly: true)
    checkOwnership(NSMenuItem.self, "menu", weak: false, readonly: false)
    checkOwnership(NSMenuItem.self, "parentItem", weak: false, readonly: true)
    checkOwnership(NSView.self, "superview", weak: false, readonly: true)
    checkOwnership(NSView.self, "window", weak: false, readonly: true)
    checkOwnership(NSWindow.self, "firstResponder", weak: true, readonly: true)
    checkOwnership(NSText.self, "delegate", weak: false, readonly: false)
    checkOwnership(NSLayoutManager.self, "textStorage", weak: false, readonly: false)
    checkOwnership(NSTextContainer.self, "layoutManager", weak: false, readonly: false)
    checkOwnership(NSTextView.self, "textContainer", weak: false, readonly: false)
    checkOwnership(NSTextView.self, "layoutManager", weak: false, readonly: true)
    checkOwnership(NSTextView.self, "textStorage", weak: false, readonly: true)

    // The references read what was set, and the text view's read its own text system.
    let cell = NSCell()
    let holder = NSControl(frame: .zero)
    cell.controlView = holder
    check(cell.controlView === holder, "a cell reads back its control view")
    cell.controlView = nil
    check(cell.controlView == nil, "a cell's control view can be cleared")
    let menu = NSMenu(title: "M")
    let item = NSMenuItem(title: "I", action: nil, keyEquivalent: "")
    menu.addItem(item)
    check(item.menu === menu, "an item reads the menu it is in")
    let parent = NSView(frame: .zero)
    let child = NSView(frame: .zero)
    parent.addSubview(child)
    check(child.superview === parent && child.window == nil, "a view reads its superview, and no window outside one")
    let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 100, height: 100))
    check(textView.textContainer != nil && textView.layoutManager === textView.textContainer?.layoutManager
          && textView.textStorage === textView.layoutManager?.textStorage, "a text view reads its container, layout manager and text")
    let text = NSText(frame: .zero)
    let delegate = TextDelegateProbe()
    text.delegate = delegate
    check(text.delegate === delegate, "a text object reads back its delegate")
    text.delegate = nil

    // The Swift initializers of pop-up buttons.
    let commands = NSMenu(title: "Commands")
    commands.addItem(withTitle: "One", action: nil, keyEquivalent: "")
    let pullDown = NSPopUpButton(title: "Title", pullDownMenu: commands)
    check(pullDown.pullsDown && pullDown.menu === commands, "init(title:image:pullDownMenu:) makes a pull-down of the menu")
    let picture = NSImage(size: NSSize(width: 4, height: 4))
    let imagePullDown = NSPopUpButton(image: picture, pullDownMenu: commands)
    check(imagePullDown.pullsDown && imagePullDown.menu === commands, "init(image:pullDownMenu:) makes a pull-down of the menu")
    let choices = NSMenu(title: "Choices")
    choices.addItem(withTitle: "A", action: nil, keyEquivalent: "")
    let target = TextDelegateProbe()
    let popUp = NSPopUpButton(popUpMenu: choices, target: target, action: #selector(TextDelegateProbe.act(_:)))
    check(!popUp.pullsDown && popUp.menu === choices && popUp.target === target && popUp.action == #selector(TextDelegateProbe.act(_:)),
          "init(popUpMenu:target:action:) makes a pop-up of the menu with the target and action")

    // Both entry points of each of these initializers are exported.
    let initializing = [
        "$sSo13NSPopUpButtonC6AppKitE03popB4Menu6target6actionABSo6NSMenuC_yXlSg10ObjectiveC8SelectorVSgtcfc",
        "$sSo13NSPopUpButtonC6AppKitE5image12pullDownMenuABSo7NSImageC_So6NSMenuCtcfc",
        "$sSo13NSPopUpButtonC6AppKitE5title5image12pullDownMenuABSS_So7NSImageCSgSo6NSMenuCtcfc",
        "$sSo15NSMenuItemBadgeC6AppKitE4fromABs7Decoder_p_tKcfc",
        "$sSo20NSAdaptiveImageGlyphC6AppKitEyAB10Foundation16AttributedStringV8CoreTextE08AdaptivebC0Vcfc",
        "$sSo7NSColorC6AppKitE8resourceAB21DeveloperToolsSupport13ColorResourceV_tcfc",
        "$sSo7NSImageC6AppKitE24imageLiteralResourceNameABSS_tcfc",
        "$sSo7NSImageC6AppKitE8resourceAB21DeveloperToolsSupport13ImageResourceV_tcfc",
    ]
    let process = dlopen(nil, RTLD_NOW)
    for name in initializing {
        let allocating = dlsym(process, String(name.dropLast(2)) + "fC")
        check(allocating != nil, "the allocating entry point of \(name) is exported")
        // The installed system (macOS 27.0.1) lacks the initializing entry points its SDK lists; they are checked in this framework only.
        var image = Dl_info()
        guard let allocating, dladdr(allocating, &image) != 0, let path = image.dli_fname.map({ String(cString: $0) }),
              !path.hasPrefix("/System/"), !path.hasPrefix("/usr/lib/") else { continue }
        check(dlsym(process, name) != nil, "\(name) is exported")
    }
}

private final class TextDelegateProbe: NSObject, NSTextDelegate {
    @objc func act(_ sender: Any?) {}
}

import Foundation
import Testing
@testable import AppKitPrivate

// The roles, subroles, flags and actions were read back from new instances
// of the system's classes on macOS 27.0.1.
@Suite("Accessibility roles") struct AccessibilityRoleTests {
    @Test func classDefaults() {
        #expect(AccessibilityRoles.defaults(forClassChain: ["NSResponder", "NSObject"])
            == AccessibilityDefaults(role: nil, isElement: false, isEnabled: false))
        #expect(AccessibilityRoles.defaults(forClassChain: ["NSButton", "NSControl", "NSView", "NSResponder"])
            == AccessibilityDefaults(role: "AXUnknown", isElement: false, isEnabled: true))
        #expect(AccessibilityRoles.defaults(forClassChain: ["NSSwitch", "NSControl"])
            == AccessibilityDefaults(role: "AXButton", subrole: "AXSwitch", isElement: true, isEnabled: true))
        #expect(AccessibilityRoles.defaults(forClassChain: ["NSSecureTextFieldCell", "NSTextFieldCell"]).subrole == "AXSecureTextField")
        #expect(AccessibilityRoles.defaults(forClassChain: ["MyCell", "NSSliderCell", "NSCell"]).role == "AXSlider")
        #expect(AccessibilityRoles.defaults(forClassChain: ["NSObject"]) == AccessibilityDefaults(role: nil, isElement: false, isEnabled: false))
    }

    @Test func buttons() {
        #expect(AccessibilityRoles.button(.momentaryLight) == ("AXButton", nil))
        #expect(AccessibilityRoles.button(.toggle) == ("AXCheckBox", "AXToggle"))
        #expect(AccessibilityRoles.button(.pushOnPushOff) == ("AXCheckBox", "AXToggle"))
        #expect(AccessibilityRoles.button(.onOff) == ("AXCheckBox", "AXToggle"))
        #expect(AccessibilityRoles.button(.switch) == ("AXCheckBox", nil))
        #expect(AccessibilityRoles.button(.radio) == ("AXRadioButton", nil))
        #expect(AccessibilityRoles.button(.accelerator) == ("AXButton", nil))
        #expect(AccessibilityRoles.hasState(.switch) && !AccessibilityRoles.hasState(.momentaryPushIn))
    }

    @Test func windows() {
        #expect(AccessibilityRoles.windowSubrole(titled: false, utility: false) == "AXUnknown")
        #expect(AccessibilityRoles.windowSubrole(titled: true, utility: true) == "AXFloatingWindow")
        #expect(AccessibilityRoles.windowSubrole(titled: true, utility: false) == "AXDialog")
    }

    @Test func actions() {
        #expect(AccessibilityRoles.actions(forRole: "AXButton") == ["AXPress"])
        #expect(AccessibilityRoles.actions(forRole: "AXPopUpButton") == ["AXShowMenu", "AXPress"])
        #expect(AccessibilityRoles.actions(forRole: "AXSlider") == ["AXIncrement", "AXDecrement"])
        #expect(AccessibilityRoles.actions(forRole: "AXTextField") == ["AXShowMenu", "AXConfirm"])
        #expect(AccessibilityRoles.actions(forRole: "AXTextArea") == ["AXShowMenu"])
        #expect(AccessibilityRoles.actions(forRole: "AXScrollArea").count == 4)
        #expect(AccessibilityRoles.actions(forRole: "AXScrubber") == ["AXScrollLeftByPage", "AXScrollRightByPage"])
        #expect(AccessibilityRoles.actions(forRole: "AXMenu") == ["AXCancel"])
        #expect(AccessibilityRoles.actions(forRole: "AXMenuItem") == ["AXCancel", "AXPress", "AXPick"])
        #expect(AccessibilityRoles.actions(forRole: "AXWindow") == ["AXRaise"])
        #expect(AccessibilityRoles.actions(forRole: "AXStaticText").isEmpty)
        #expect(AccessibilityRoles.actions(forRole: nil).isEmpty)
    }

    @Test func settableAttributes() {
        #expect(AccessibilityRoles.valueIsSettable(forRole: "AXSlider"))
        #expect(!AccessibilityRoles.valueIsSettable(forRole: "AXButton"))
        #expect(AccessibilityRoles.focusIsSettable(forRole: "AXButton"))
        #expect(!AccessibilityRoles.focusIsSettable(forRole: "AXStaticText"))
    }

    @Test func steps() {
        #expect(AccessibilityRoles.sliderStep(minimum: 0, maximum: 100) == 5)
        #expect(AccessibilityRoles.progressFraction(value: 40, minimum: 0, maximum: 100) == 0.4)
        #expect(AccessibilityRoles.progressFraction(value: 3, minimum: 5, maximum: 5) == 0)
    }

    @Test func badArguments() {
        #expect(AccessibilityRoles.badArgumentReason(attribute: "AXValue", valueClass: "NSNumber", value: "1", element: "x")
            == "\"AXValue\" attribute used with bad argument (NSNumber:1) for element x")
        #expect(AccessibilityRoles.badArgumentErrorCode == "-25201")
    }
}

// The lines and characters were read back from a text field's cell, which
// could be typed in, on macOS 27.0.1.
@Suite("Accessibility text") struct AccessibilityTextTests {
    @Test func lines() {
        let text = "ab\ncd\n"
        #expect(AccessibilityText.lineRanges(of: text) == [NSRange(location: 0, length: 3), NSRange(location: 3, length: 3)])
        #expect(AccessibilityText.line(forIndex: 4, in: text) == 1)
        #expect(AccessibilityText.line(forIndex: 6, in: text) == 0)
        #expect(AccessibilityText.line(forIndex: -1, in: text) == 0)
        #expect(AccessibilityText.range(forLine: 1, in: text) == NSRange(location: 3, length: 3))
        #expect(AccessibilityText.range(forLine: 2, in: text) == NSRange(location: 0, length: 0))
        #expect(AccessibilityText.range(forLine: -1, in: text) == NSRange(location: 0, length: 0))
    }

    @Test func characters() {
        #expect(AccessibilityText.composedRange(at: 2, in: "ab\ncd") == NSRange(location: 2, length: 1))
        #expect(AccessibilityText.composedRange(at: 1, in: "a\u{1F600}") == NSRange(location: 1, length: 2))
        #expect(AccessibilityText.composedRange(at: 9, in: "ab") == NSRange(location: 0, length: 0))
        #expect(AccessibilityText.substring("ab\ncd", range: NSRange(location: 1, length: 3)) == "b\nc")
        #expect(AccessibilityText.substring("ab\ncd", range: NSRange(location: 4, length: 3)) == nil)
    }
}

// The labels were read back from rotors made with initWithRotorType: on
// macOS 27.0.1.
@Suite("Accessibility rotors") struct AccessibilityRotorTests {
    @Test func labels() {
        #expect(AccessibilityRotorNames.label(forType: 0) == "Custom")
        #expect(AccessibilityRotorNames.label(forType: 1) == nil)
        #expect(AccessibilityRotorNames.label(forType: 4) == "Heading")
        #expect(AccessibilityRotorNames.label(forType: 21) == "Audiograph")
        #expect(AccessibilityRotorNames.label(forType: 99) == nil)
    }
}

// The names were read back from the system's NSColor accessibilityName on
// macOS 27.0.1.
@Suite("Accessibility colour names") struct AccessibilityColorNameTests {
    @Test func greys() {
        #expect(AccessibilityColorNames.name(red: 0, green: 0, blue: 0, alpha: 1) == "black")
        #expect(AccessibilityColorNames.name(red: 1, green: 1, blue: 1, alpha: 1) == "white")
        #expect(AccessibilityColorNames.name(red: 0.5, green: 0.5, blue: 0.5, alpha: 1) == "gray")
        #expect(AccessibilityColorNames.name(red: 1, green: 0, blue: 0, alpha: 0) == "transparent")
    }

    @Test func hues() {
        #expect(AccessibilityColorNames.name(red: 1, green: 0, blue: 0, alpha: 1) == "dark red")
        #expect(AccessibilityColorNames.name(red: 0, green: 0, blue: 1, alpha: 1) == "very dark blue")
        #expect(AccessibilityColorNames.name(red: 0, green: 1, blue: 0, alpha: 1) == "vibrant green")
        #expect(AccessibilityColorNames.name(red: 1, green: 1, blue: 0, alpha: 1) == "very light vibrant yellow")
    }
}

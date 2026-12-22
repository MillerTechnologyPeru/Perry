import Testing
@testable import AppKitPrivate

/// Writes down what it is told.
private final class RecordingAccessibilitySink: AccessibilitySink {
    var posted: [String] = []
    func post(_ notification: String, for element: AnyObject, userInfo: [String: Any]?) {
        posted.append("\(notification) \(userInfo?.keys.sorted() ?? [])")
    }
    func setMayContainProtectedContent(_ flag: Bool) -> Bool { false }
}

// The words were read back from the system's NSAccessibilityRoleDescription
// and NSAccessibilityActionDescription on macOS 27.0.1.
@Suite("Accessibility descriptions") struct AccessibilityDescriptionTests {
    @Test func roles() {
        #expect(AccessibilityDescriptions.role("AXButton", subrole: nil) == "button")
        #expect(AccessibilityDescriptions.role("AXPopUpButton", subrole: nil) == "pop up button")
        #expect(AccessibilityDescriptions.role("AXStaticText", subrole: nil) == "text")
        #expect(AccessibilityDescriptions.role("AXTextArea", subrole: nil) == "text entry area")
        #expect(AccessibilityDescriptions.role("AXIncrementor", subrole: nil) == "stepper")
        #expect(AccessibilityDescriptions.role("AXCheckBox", subrole: nil) == "checkbox")
    }

    @Test func subrolesNameTheRole() {
        #expect(AccessibilityDescriptions.role("AXWindow", subrole: "AXDialog") == "dialog")
        #expect(AccessibilityDescriptions.role("AXButton", subrole: "AXToggle") == "toggle button")
        #expect(AccessibilityDescriptions.role("AXButton", subrole: "AXCloseButton") == "close button")
        #expect(AccessibilityDescriptions.role("AXGroup", subrole: "AXFoo") == "group")
    }

    @Test func unknownNamesAreThemselves() {
        #expect(AccessibilityDescriptions.role("AXFoo", subrole: nil) == "AXFoo")
        #expect(AccessibilityDescriptions.role("Button", subrole: nil) == "Button")
        #expect(AccessibilityDescriptions.action("AXFoo") == "AXFoo")
    }

    @Test func actions() {
        #expect(AccessibilityDescriptions.action("AXPress") == "press")
        #expect(AccessibilityDescriptions.action("AXShowMenu") == "show menu")
        #expect(AccessibilityDescriptions.action("AXIncrement") == "increment")
        #expect(AccessibilityDescriptions.action("AXRaise") == "raise")
    }

    @Test func words() {
        #expect(AccessibilityDescriptions.words("MenuBarItem") == "menu bar item")
        #expect(AccessibilityDescriptions.words("ShowAlternateUI") == "show alternate ui")
    }
}

@Suite("Accessibility sink", .serialized) struct AccessibilitySinkTests {
    @Test func silentByDefault() {
        #expect(AccessibilitySinks.current is SilentAccessibilitySink)
        #expect(AccessibilitySinks.current.setMayContainProtectedContent(true))
    }

    @Test func installedSinkHears() {
        let sink = RecordingAccessibilitySink()
        AccessibilitySinks.current = sink
        defer { AccessibilitySinks.current = SilentAccessibilitySink() }
        AccessibilitySinks.current.post("AXValueChanged", for: sink, userInfo: ["b": 1, "a": 2])
        #expect(sink.posted == ["AXValueChanged [\"a\", \"b\"]"])
        #expect(!AccessibilitySinks.current.setMayContainProtectedContent(true))
    }
}

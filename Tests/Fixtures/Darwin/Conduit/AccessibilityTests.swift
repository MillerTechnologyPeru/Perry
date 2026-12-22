import AppKit
import Foundation
import ObjectiveC

// Accessibility state and functions. The expected values were read back
// from the system's own AppKit on macOS 27.0.1 with the same calls.

/// Lets a test name roles, actions and notifications by their raw strings
/// whether they are imported as strings or as wrapper types.
private extension String {
    init(rawValue: String) { self = rawValue }
    var rawValue: String { self }
}

/// The accessibility functions, found by their C names: Swift sees them
/// under other names in the system's module.
private func function<T>(_ name: String, as type: T.Type) -> T {
    unsafeBitCast(dlsym(UnsafeMutableRawPointer(bitPattern: -2), name)!, to: type)
}
private let roleDescription = function("NSAccessibilityRoleDescription",
                                       as: (@convention(c) (NSString, NSString?) -> Unmanaged<NSString>?).self)
private let roleDescriptionForElement = function("NSAccessibilityRoleDescriptionForUIElement",
                                                 as: (@convention(c) (AnyObject) -> Unmanaged<NSString>?).self)
private let actionDescription = function("NSAccessibilityActionDescription",
                                         as: (@convention(c) (NSString) -> Unmanaged<NSString>?).self)
private let frameInView = function("NSAccessibilityFrameInView", as: (@convention(c) (NSView, NSRect) -> NSRect).self)
private let pointInView = function("NSAccessibilityPointInView", as: (@convention(c) (NSView, NSPoint) -> NSPoint).self)
private let postNotification = function("NSAccessibilityPostNotification", as: (@convention(c) (AnyObject, NSString) -> Void).self)
private let setProtectedContent = function("NSAccessibilitySetMayContainProtectedContent", as: (@convention(c) (Bool) -> Bool).self)

private func describeRole(_ role: String, _ subrole: String?) -> String? {
    roleDescription(role as NSString, subrole as NSString?)?.takeUnretainedValue() as String?
}
private func describeAction(_ action: String) -> String? {
    actionDescription(action as NSString)?.takeUnretainedValue() as String?
}

/// Calls the class's factory through the runtime: Swift names it
/// differently in the system's module.
private func makeElement(role: String, frame: NSRect, label: String?, parent: AnyObject?) -> NSAccessibilityElement? {
    let selector = NSSelectorFromString("accessibilityElementWithRole:frame:label:parent:")
    let method = class_getClassMethod(NSAccessibilityElement.self, selector)!
    typealias Factory = @convention(c) (AnyClass, Selector, NSString, NSRect, NSString?, AnyObject?) -> Unmanaged<AnyObject>?
    let factory = unsafeBitCast(method_getImplementation(method), to: Factory.self)
    return factory(NSAccessibilityElement.self, selector, role as NSString, frame, label as NSString?, parent)?
        .takeUnretainedValue() as? NSAccessibilityElement
}

/// Sends an accessibility message that Swift does not show, through the
/// runtime.
private func send(_ object: NSObject, _ selector: String, _ argument: Any? = nil, _ second: Any? = nil) -> Any? {
    object.perform(NSSelectorFromString(selector), with: argument, with: second)?.takeUnretainedValue()
}

func runAccessibilityTests() {
    let view = NSView(frame: NSRect(x: 5, y: 5, width: 20, height: 10))
    check(view.accessibilityLabel() == nil && !view.isAccessibilityElement(), "a view has no label and is no element")
    view.setAccessibilityLabel("Volume")
    view.setAccessibilityIdentifier("volume")
    view.setAccessibilityHelp("Changes the volume")
    check(view.accessibilityLabel() == "Volume" && view.accessibilityIdentifier() == "volume"
          && view.accessibilityHelp() == "Changes the volume", "a view keeps what it is told")
    view.setAccessibilityElement(true)
    check(view.isAccessibilityElement(), "a view can be made an element")

    let window = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 200, height: 100), styleMask: [.titled],
                          backing: .buffered, defer: true)
    window.setFrameOrigin(NSPoint(x: 100, y: 100))
    let content = NSView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
    window.contentView = content
    content.addSubview(view)
    let base = window.contentRect(forFrameRect: window.frame).origin
    let onScreen = frameInView(view, view.bounds)
    check(onScreen == NSRect(x: base.x + 5, y: base.y + 5, width: 20, height: 10), "a view's bounds on screen")
    check(pointInView(view, .zero) == NSPoint(x: base.x + 5, y: base.y + 5), "a point on screen")

    let element = NSAccessibilityElement()
    check(element.accessibilityRole() == nil && element.isAccessibilityElement() && !element.isAccessibilityEnabled(),
          "an element is one, and is not enabled")
    let parent = NSAccessibilityElement()
    parent.setAccessibilityFrame(NSRect(x: 10, y: 20, width: 100, height: 100))
    let made = makeElement(role: "AXButton", frame: NSRect(x: 1, y: 2, width: 3, height: 4), label: "OK", parent: parent)
    check(made?.accessibilityRole()?.rawValue == "AXButton" && made?.accessibilityLabel() == "OK"
          && made?.accessibilityFrame() == NSRect(x: 1, y: 2, width: 3, height: 4)
          && made?.accessibilityParent() as? NSAccessibilityElement === parent, "a made element has what it was given")
    check(parent.accessibilityChildren() == nil, "a made element is not one of its parent's children")
    let child = NSAccessibilityElement()
    parent.accessibilityAddChildElement(child)
    check(child.accessibilityParent() as? NSAccessibilityElement === parent
          && (parent.accessibilityChildren() ?? []).count == 1, "adding a child makes it the parent's")
    child.setValue(NSValue(rect: NSRect(x: 5, y: 6, width: 7, height: 8)), forKey: "accessibilityFrameInParentSpace")
    check(child.accessibilityFrame() == NSRect(x: 15, y: 26, width: 7, height: 8), "a frame in the parent's space")

    check(describeRole("AXButton", nil) == "button", "a button's role")
    check(describeRole("AXWindow", "AXDialog") == "dialog", "a subrole names the role")
    check(describeRole("AXButton", "AXToggle") == "toggle button", "a toggle button")
    check(describeRole("AXButton", "AXCloseButton") == "close button", "a close button")
    check(describeRole("AXFoo", nil) == "AXFoo", "an unknown role is itself")
    check(describeRole("AXGroup", "AXFoo") == "group", "an unknown subrole is passed over")
    check(describeRole("AXStaticText", nil) == "text"
          && describeRole("AXIncrementor", nil) == "stepper"
          && describeRole("AXCheckBox", nil) == "checkbox"
          && describeRole("AXTextArea", nil) == "text entry area", "roles with their own names")
    check(describeAction("AXPress") == "press" && describeAction("AXShowMenu") == "show menu"
          && describeAction("AXIncrement") == "increment" && describeAction("AXRaise") == "raise",
          "actions")
    check(describeAction("AXFoo") == "AXFoo", "an unknown action is itself")
    let imageElement = NSAccessibilityElement()
    imageElement.setAccessibilityRole(.init(rawValue: "AXImage"))
    check(roleDescriptionForElement(imageElement)?.takeUnretainedValue() as String? == "image", "an element's role")
    check(setProtectedContent(true), "the protected-content request is taken")
    postNotification(view, "AXValueChanged")

    let overridden = NSView()
    let taken = overridden.perform(NSSelectorFromString("accessibilitySetOverrideValue:forAttribute:"), with: "Other",
                                   with: "AXDescription") != nil
    check(taken, "an override is taken")
    check(overridden.accessibilityLabel() == nil, "an override leaves the property alone")
    check((send(overridden, "accessibilityActionNames") as? [Any])?.isEmpty == true, "a view has no legacy actions")
}

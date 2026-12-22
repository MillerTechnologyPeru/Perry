import AppKit
import Foundation

// The responder's further members: key interpretation, menu, activity and touch bar.

private final class Typist: NSResponder {
    var typed: [String] = []
    var commands: [String] = []
    var bars = 0
    override func insertText(_ text: Any) { typed.append(text as? String ?? "") }
    override func doCommand(by selector: Selector) { commands.append(NSStringFromSelector(selector)) }
    override func makeTouchBar() -> NSTouchBar? { bars += 1; return nil }
}

func runResponderMoreTests() {
    let typist = Typist()
    let letters = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                                   characters: "hi", charactersIgnoringModifiers: "hi", isARepeat: false, keyCode: 4)!
    let tab = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                               characters: "\t", charactersIgnoringModifiers: "\t", isARepeat: false, keyCode: 48)!
    let release = NSEvent.keyEvent(with: .keyUp, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                                   characters: "x", charactersIgnoringModifiers: "x", isARepeat: false, keyCode: 7)!
    typist.interpretKeyEvents([letters, tab, release])
    check(typist.typed == ["hi"], "typed keys are inserted as text")
    check(typist.commands == ["insertTab:"], "bound keys become commands")

    let plain = NSResponder()
    check(plain.userActivity == nil, "no activity")
    let activity = NSUserActivity(activityType: "test.activity")
    plain.userActivity = activity
    check(plain.userActivity === activity, "the activity is kept")
    plain.updateUserActivityState(activity)
    plain.invalidateRestorableState()

    check(typist.touchBar == nil && typist.touchBar == nil, "with no touch bar made there is none")
    check(typist.bars == 2, "makeTouchBar is asked again each time while it makes none")
}

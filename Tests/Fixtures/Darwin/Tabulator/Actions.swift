import AppKit

/// Records the senders of the actions it gets.
final class ActionLog: NSObject {
    var senders: [Any?] = []
    var highlightedDuring: [Bool] = []
    var statesDuring: [Int] = []
    @objc func fire(_ sender: Any?) {
        senders.append(sender)
        if let button = sender as? NSButton {
            highlightedDuring.append(button.isHighlighted)
            statesDuring.append(button.state.rawValue)
        }
    }
}

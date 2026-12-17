// Android's notifications are the system's NotificationManager, not a desktop's D-Bus server: this keeps the
// API Foundation uses and shows nothing until a bridge to the system's exists.

/// A Mac app's notifications, which this build does not show.
///
/// Notifications are named by the app's own identifiers: posting one with
/// an identifier already shown replaces it in place. When the user clicks a
/// notification or one of its buttons, `onResponse` hears the identifier
/// and the action's key, `default` for the notification itself. Requests
/// are sent in order from a task of their own. With no session bus or no
/// server, nothing is shown.
public final class DesktopNotifications: Sendable {

    /// A notification to show.
    public struct Notification: Sendable {
        public var identifier: String
        public var appName: String
        public var summary: String
        public var body: String
        /// The buttons, in order: each action's key and its label.
        public var actions: [Action]
        /// Whether clicking the notification itself does something.
        public var hasDefaultAction: Bool

        public struct Action: Sendable, Equatable {
            public var key: String
            public var label: String

            public init(key: String, label: String) {
                self.key = key
                self.label = label
            }
        }

        public init(identifier: String, appName: String, summary: String, body: String = "",
                    actions: [Action] = [], hasDefaultAction: Bool = true) {
            self.identifier = identifier
            self.appName = appName
            self.summary = summary
            self.body = body
            self.actions = actions
            self.hasDefaultAction = hasDefaultAction
        }
    }

    /// The key of the action the notification itself stands for.
    public static let defaultAction = "default"

    /// Takes the handler, which is never called.
    public init(address: String? = nil, onResponse: @escaping @Sendable (_ identifier: String, _ action: String) -> Void) {}

    public func post(_ notification: Notification) {}

    public func close(identifier: String) {}
}

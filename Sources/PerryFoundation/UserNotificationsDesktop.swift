import Glibc
import PerryDesktopNotifications
import PerryObjCInterop

// NSUserNotificationCenter's notifications on the desktop, through its
// notification server, as Cacao's menu bar runs one: the title, with the
// subtitle and the informative text below it, the action button once the
// app has titled it, and the extra actions as buttons after it. A click on
// the notification or on a button reaches the center's delegate as
// -userNotificationCenter:didActivateNotification:, with the notification's
// activationType saying which. Removing a delivered notification takes it
// off the desktop.
//
// PERRY_USER_NOTIFICATIONS_DESKTOP=0 shows nothing, as it does for
// UNUserNotificationCenter's.

enum UserNotificationsDesktop {
    static var enabled: Bool { getenv("PERRY_USER_NOTIFICATIONS_DESKTOP").map { String(cString: $0) != "0" } ?? true }

    /// The action button's key among the desktop's actions; an extra
    /// action's is its identifier after `extraPrefix`.
    static let actionButtonKey = "action-button"
    static let extraPrefix = "extra:"

    // NSUserNotificationActivationType.
    static let contentsClicked = 1
    static let actionButtonClicked = 2
    static let additionalActionClicked = 4

    nonisolated(unsafe) private static var client: DesktopNotifications?

    private static var started: DesktopNotifications? {
        guard enabled else { return nil }
        if let client { return client }
        client = DesktopNotifications { identifier, action in
            ItemProviderQueue.onMain { respond(identifier, action) }
        }
        return client
    }

    /// A delivered notification's name on the desktop: its object's.
    static func identifier(of notification: id) -> String { "user-\(UInt(bitPattern: notification))" }

    /// The app's name, as its bundle gives it.
    static let appName: String = {
        for key in ["CFBundleDisplayName", "CFBundleName"] {
            let value = ObjC.send(Bundles.main, ObjC.selector("objectForInfoDictionaryKey:"), Strings.autoreleased(key))
            if let name = Strings.value(of: value), !name.isEmpty { return name }
        }
        return ""
    }()

    /// What the desktop shows for a notification: a title, the lines under
    /// it, and its buttons.
    static func content(title: String?, subtitle: String?, informativeText: String?, appName: String,
                        actionButtonTitle: String?, extras: [(identifier: String, title: String)])
        -> (summary: String, body: String, actions: [DesktopNotifications.Notification.Action]) {
        let filled = { (text: String?) in text.flatMap { $0.isEmpty ? nil : $0 } }
        var lines = [filled(subtitle), filled(informativeText)].compactMap { $0 }
        // With no title, the first line stands for it.
        let summary = filled(title) ?? (lines.isEmpty ? appName : lines.removeFirst())
        var actions: [DesktopNotifications.Notification.Action] = []
        if let actionButtonTitle = filled(actionButtonTitle) { actions.append(.init(key: actionButtonKey, label: actionButtonTitle)) }
        actions += extras.filter { !$0.title.isEmpty }.map { .init(key: extraPrefix + $0.identifier, label: $0.title) }
        return (summary, lines.joined(separator: "\n"), actions)
    }

    /// Shows a delivered notification; whether the desktop was given it.
    static func show(_ notification: id) -> Bool {
        guard let peer = ObjCPeers.peer(of: notification) as? NSUserNotification, let client = started else { return false }
        let extras = Arrays.elements(peer.values["additionalActions"]).compactMap { action -> (identifier: String, title: String)? in
            guard let action = ObjCPeers.peer(of: action) as? NSUserNotificationAction,
                  let identifier = Strings.value(of: action.identifier) else { return nil }
            return (identifier, Strings.value(of: action.title) ?? "")
        }
        let content = content(title: peer.string("title"), subtitle: peer.string("subtitle"), informativeText: peer.string("informativeText"),
                              appName: appName, actionButtonTitle: peer.actionButton ? peer.string("actionButtonTitle") : nil, extras: extras)
        client.post(DesktopNotifications.Notification(identifier: identifier(of: notification), appName: appName,
                                                      summary: content.summary, body: content.body, actions: content.actions))
        return true
    }

    /// Takes a delivered notification off the desktop.
    static func remove(_ notification: id) {
        client?.close(identifier: identifier(of: notification))
    }

    /// The person clicked a notification or one of its buttons: the
    /// delegate hears it, as on a Mac.
    private static func respond(_ identifier: String, _ action: String) {
        guard let shared = NSUserNotificationCenter.shared,
              let notification = NSUserNotificationCenter.delivered.first(where: { self.identifier(of: $0) == identifier }),
              let peer = ObjCPeers.peer(of: notification) as? NSUserNotification
        else { return }
        if action == actionButtonKey {
            peer.activate(actionButtonClicked)
        } else if action.hasPrefix(extraPrefix) {
            let wanted = String(action.dropFirst(extraPrefix.count))
            let chosen = Arrays.elements(peer.values["additionalActions"]).first { candidate in
                (ObjCPeers.peer(of: candidate) as? NSUserNotificationAction).flatMap { Strings.value(of: $0.identifier) } == wanted
            }
            peer.activate(additionalActionClicked, action: chosen)
        } else {
            peer.activate(contentsClicked)
        }
        let selector = ObjC.selector("userNotificationCenter:didActivateNotification:")
        if let delegate = NSUserNotificationCenter.delegate, ObjC.sendBool(delegate, ObjC.selector("respondsToSelector:"), UnsafeMutableRawPointer(mutating: selector)) {
            _ = ObjC.send(delegate, selector, shared, notification)
        }
    }
}

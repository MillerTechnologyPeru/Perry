import Glibc

// AMDeviceNotificationSubscribe: the callback hears of the devices attached,
// and of ones attached or removed later, on the run loop of the thread that
// subscribed. libimobiledevice reports from a thread of its own, so events
// are queued and a run loop source delivers them.

/// MobileDevice's am_device_notification_callback_info.
struct NotificationInfo {
    var device: CFRef?
    var message: UInt32
    var subscription: CFRef?
}

typealias NotificationCallback = @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> Void

/// ADNCI_MSG_CONNECTED and ADNCI_MSG_DISCONNECTED.
private enum Message {
    static let connected: UInt32 = 1
    static let disconnected: UInt32 = 2
}

private struct QueuedEvent {
    var message: UInt32
    var udid: String
    var interface: Int32
}

final class Subscription: @unchecked Sendable {
    /// The reference the program holds (+1, ours): a number and a tag.
    let object: CFRef
    fileprivate let callback: NotificationCallback
    fileprivate let context: UnsafeMutableRawPointer?
    private var source: RunLoopSource?
    private let lock = Lock()
    private var queue: [QueuedEvent] = []

    fileprivate init?(callback: NotificationCallback, context: UnsafeMutableRawPointer?, number: UInt32) {
        guard let object = CF.data(Devices.tag(.device, number)) else { return nil }
        (self.object, self.callback, self.context) = (object, callback, context)
        source = RunLoopSource { [unowned self] in self.deliver() }
        if source == nil { return nil }
    }

    fileprivate func enqueue(_ event: QueuedEvent) {
        lock.withLock { queue.append(event) }
        source?.signal()
    }

    fileprivate func cancel() {
        source?.cancel()
        source = nil
    }

    /// Calls the program's callback for what is queued, on the run loop's thread.
    private func deliver() {
        let events = lock.withLock { () -> [QueuedEvent] in
            defer { queue.removeAll() }
            return queue
        }
        for event in events {
            let device: Device?
            if event.message == Message.connected {
                device = Devices.attach(udid: event.udid, interface: event.interface)
            } else {
                device = Devices.find(udid: event.udid)
            }
            guard let device else { continue }
            var info = NotificationInfo(device: device.object, message: event.message, subscription: object)
            mobileTrace("notification \(event.message == Message.connected ? "attached" : "removed") \(event.udid)")
            withUnsafeMutableBytes(of: &info) { _ = callback($0.baseAddress, context) }
            if event.message == Message.disconnected { Devices.detach(udid: event.udid) }
        }
    }
}

enum Notifications {
    private static let lock = Lock()
    nonisolated(unsafe) private static var subscriptions: [Subscription] = []
    nonisolated(unsafe) private static var listening = false

    /// libimobiledevice's event callback, on its thread.
    private static let heard: IMD.EventCallback = { event, _ in
        guard let event = event.map({ DeviceEvent($0) }), let udid = event.udid else { return }
        // IDEVICE_DEVICE_ADD, IDEVICE_DEVICE_REMOVE (and _PAIRED, which MobileDevice doesn't send).
        let message: UInt32
        switch event.event {
        case 1: message = Message.connected
        case 2: message = Message.disconnected
        default: return
        }
        let queued = QueuedEvent(message: message, udid: udid, interface: event.connection == 2 ? 2 : 1)
        let hearers = lock.withLock { subscriptions }
        for subscription in hearers { subscription.enqueue(queued) }
    }

    static func subscribe(callback: NotificationCallback, context: UnsafeMutableRawPointer?) -> Subscription? {
        guard IMD.isAvailable, let subscribe = IMD.eventSubscribe else { return nil }
        guard let made = Subscription(callback: callback, context: context, number: Devices.newID()) else { return nil }
        let start = lock.withLock { () -> Bool in
            subscriptions.append(made)
            defer { listening = true }
            return !listening
        }
        if start {
            let status = subscribe(heard, nil)
            if status != 0 {
                mobileTrace("idevice_event_subscribe: \(status)")
                _ = remove(made)
                return nil
            }
        } else {
            // usbmuxd told the first subscriber of the devices already there.
            for device in Devices.all() {
                made.enqueue(QueuedEvent(message: Message.connected, udid: device.udid, interface: device.interface))
            }
        }
        return made
    }

    /// Takes a subscription away; the last one stops libimobiledevice's events.
    static func remove(_ subscription: Subscription) -> Bool {
        let last = lock.withLock { () -> Bool? in
            guard let index = subscriptions.firstIndex(where: { $0 === subscription }) else { return nil }
            subscriptions.remove(at: index)
            if subscriptions.isEmpty { listening = false }
            return subscriptions.isEmpty
        }
        guard let last else { return false }
        subscription.cancel()
        if last { _ = IMD.eventUnsubscribe?() }
        return true
    }

    static func find(_ reference: CFRef?) -> Subscription? {
        let hearers = lock.withLock { subscriptions }
        return hearers.first { $0.object == reference }
    }
}

/// int AMDeviceNotificationSubscribe(callback, unsigned, unsigned, void *context,
/// AMDeviceNotificationRef *): the reference the program passes to
/// AMDeviceNotificationUnsubscribe.
@c(_AMDeviceNotificationSubscribe)
public func AMDeviceNotificationSubscribe(_ callback: UnsafeMutableRawPointer?, _ unused0: UInt32, _ unused1: UInt32,
                                          _ context: UnsafeMutableRawPointer?, _ notification: UnsafeMutablePointer<CFRef?>?) -> Int32 {
    guard let callback, let notification else { return AMDError.invalidArgument }
    mobileTrace("AMDeviceNotificationSubscribe")
    guard let made = Notifications.subscribe(callback: unsafeBitCast(callback, to: NotificationCallback.self), context: context) else {
        return AMDError.undefined
    }
    notification.pointee = made.object
    return AMDError.success
}

@c(_AMDeviceNotificationUnsubscribe)
public func AMDeviceNotificationUnsubscribe(_ notification: CFRef?) -> Int32 {
    guard let subscription = Notifications.find(notification) else { return AMDError.invalidArgument }
    return Notifications.remove(subscription) ? AMDError.success : AMDError.invalidArgument
}

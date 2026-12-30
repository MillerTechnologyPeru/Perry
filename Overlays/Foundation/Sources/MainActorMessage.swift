// As with ObservationToken, emit the overlay on the imported Objective-C
// class. The native Swift NotificationCenter has a different ABI.
@available(*, unavailable)
extension NSNotificationCenter {
    public protocol MainActorMessage: SendableMetatype {
        associatedtype Subject
        static var name: Notification.Name { get }
        static func makeMessage(_ notification: Notification) -> Self?
        static func makeNotification(_ message: Self) -> Notification
    }

    public protocol MessageIdentifier {
        associatedtype MessageType
    }

    public struct BaseMessageIdentifier<MessageType>: MessageIdentifier {
        public init() where MessageType: MainActorMessage {}
    }

    @MainActor
    public func addObserver<Message: MainActorMessage>(
        of subject: Message.Subject? = nil, for messageType: Message.Type,
        using observer: @escaping @MainActor (Message) -> Void
    ) -> ObservationToken where Message.Subject: AnyObject {
        let registration = addObserver(forName: messageType.name, object: subject, queue: nil) { note in
            // A legacy notification can be posted on any thread. Never
            // invoke main-actor observers on a background posting thread.
            guard Thread.isMainThread else { return }
            MainActor.assumeIsolated {
                if let message = messageType.makeMessage(note) { observer(message) }
            }
        }
        return ObservationToken(center: self, observer: registration)
    }

    @MainActor
    public func addObserver<Identifier: MessageIdentifier, Message: MainActorMessage>(
        of subject: Message.Subject, for identifier: Identifier,
        using observer: @escaping @MainActor (Message) -> Void
    ) -> ObservationToken where Identifier.MessageType == Message, Message.Subject: AnyObject {
        addObserver(of: subject, for: Message.self, using: observer)
    }

    @MainActor
    public func post<Message: MainActorMessage>(_ message: Message, subject: Message.Subject)
    where Message.Subject: AnyObject {
        var notification = Message.makeNotification(message)
        notification.object = subject
        post(notification)
    }
}

@available(*, unavailable)
extension NSNotificationCenter.MainActorMessage {
    public static var name: Notification.Name { Notification.Name(String(reflecting: Self.self)) }

    public static func makeMessage(_ notification: Notification) -> Self? {
        notification.userInfo?["message"] as? Self
    }

    public static func makeNotification(_ message: Self) -> Notification {
        Notification(name: name, userInfo: ["message": message])
    }
}

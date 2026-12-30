// Copies of a token share a single block observer registration.
// The overlay also has a native Swift NotificationCenter. Use the imported
// Objective-C name here to emit the symbols that SDK clients reference.
@available(*, unavailable)
extension NSNotificationCenter {
    public struct ObservationToken: Hashable, Sendable {
        private final class Registration: @unchecked Sendable {
            let center: NSNotificationCenter
            let observer: AnyObject

            init(center: NSNotificationCenter, observer: AnyObject) {
                self.center = center
                self.observer = observer
            }

            deinit { center.removeObserver(observer) }
        }

        private let registration: Registration

        init(center: NSNotificationCenter, observer: AnyObject) {
            registration = Registration(center: center, observer: observer)
        }

        public static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.registration === rhs.registration
        }

        public func hash(into hasher: inout Hasher) {
            hasher.combine(ObjectIdentifier(registration))
        }

        fileprivate func remove(from center: NSNotificationCenter) {
            guard registration.center === center else { return }
            center.removeObserver(registration.observer)
        }
    }

    public func removeObserver(_ token: ObservationToken) {
        token.remove(from: self)
    }
}

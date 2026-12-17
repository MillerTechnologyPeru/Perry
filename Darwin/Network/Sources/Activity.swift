import Foundation

/// Local lifecycle state for the Network activity associated with a request.
/// The activity is independent of the connection and its transport.
public final class NWActivity: CustomStringConvertible, @unchecked Sendable {
    public enum CompletionReason: Sendable {
        case none
        case success
        case failure
        case cancelled
        case failureWithUnderlyingError(Int, Int)
        case failureWithUnderlyingErrorString(String, Int)

        public static func failure(withUnderlyingError error: NSError) -> Self {
            .failureWithUnderlyingErrorString(error.domain, error.code)
        }
    }

    public let token: UUID
    private let domain: Int?
    private let label: Int?
    private let lock = NSLock()
    private var parent: NWActivity?
    private var activated = false
    private var result: CompletionReason?

    public init(domain: Int, label: Int) {
        self.domain = domain
        self.label = label
        token = UUID()
    }

    public init(token: UUID) {
        self.token = token
        domain = nil
        label = nil
    }

    public init(retryOf activity: NWActivity) {
        token = UUID()
        domain = activity.domain
        label = activity.label
        parent = activity.parentActivity
    }

    public var parentActivity: NWActivity? {
        get { lock.withLock { parent } }
        set { lock.withLock { parent = newValue } }
    }

    public var isActivated: Bool { lock.withLock { activated } }
    public var isComplete: Bool { lock.withLock { result != nil } }
    public var completionReason: CompletionReason { lock.withLock { result ?? .none } }

    public func activate() {
        lock.withLock {
            if result == nil { activated = true }
        }
    }

    public func complete(reason: CompletionReason) {
        lock.withLock {
            if result == nil { result = reason }
        }
    }

    public var description: String {
        if let domain, let label { return "NWActivity(\(domain):\(label), \(token))" }
        return "NWActivity(\(token))"
    }
}

#if os(macOS)
public import StoreKit
public import SwiftUI

/// The state passed to a view observing an entitlement request.
@available(macOS 14.0, *)
public enum EntitlementTaskState<Value> {
    case loading
    case success(Value)
    case failure(any Error)

    public var value: Value? {
        guard case let .success(result) = self else { return nil }
        return result
    }
}

@available(macOS 14.0, *)
extension View {
    /// There is no App Store service here. Report that to the view when
    /// its task starts, without supplying a subscription or a transaction.
    nonisolated public func subscriptionStatusTask(
        for groupID: String,
        priority: TaskPriority = .userInitiated,
        action: @escaping (EntitlementTaskState<[Product.SubscriptionInfo.Status]>) async -> Void
    ) -> some View {
        task(priority: priority) {
            guard !Task.isCancelled else { return }
            await action(.failure(StoreKitError.unsupported))
        }
    }
}
#endif

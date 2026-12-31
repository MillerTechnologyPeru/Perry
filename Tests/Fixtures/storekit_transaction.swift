// Intel macOS. Link StoreKit and run with the macOS Swift runtime.
// Compile with -Onone so the concrete Transaction metadata lookup survives specialization.
// Check the metadata used at Word startup without initiating a purchase.
import StoreKit

@inline(never)
func checkTransactions<S: AsyncSequence>(_ sequence: S) {
    precondition(S.Element.self == VerificationResult<Transaction>.self)
    _ = sequence.makeAsyncIterator()
}

@inline(never)
func checkIdentifier<T: Identifiable>(_ type: T.Type) {
    precondition(T.ID.self == UInt64.self)
}

checkIdentifier(Transaction.self)
checkTransactions(Transaction.currentEntitlements)
checkTransactions(Transaction.updates)

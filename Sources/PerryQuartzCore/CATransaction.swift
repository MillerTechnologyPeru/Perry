import CPerryGeometry
import PerryObjCInterop

// CATransaction: the settings changes to layers are animated with, nested
// by -begin and -commit; outside them, an implicit transaction lasts the
// run loop's turn. A transaction's completion block runs once the
// animations added in it have finished, or when it ends if there are none,
// and not before every completion item made during it is invalidated.

@ObjCClass("CATransaction")
open class CATransaction: NSObject {
    struct Transaction {
        var values: [String: NSObject] = [:]
        var completion: ObjCBlock?
        /// Blocks added with +addCommitHandler:forPhase:, and their phases.
        var handlers: [(phase: Int, block: ObjCBlock)] = []
        /// When the last animation added in it ends.
        var end: Double = 0
        /// Which transaction it is, for its completion items.
        var id = CATransaction.makeID()
        /// Completion items made during it and not yet invalidated.
        var holds = 0
    }

    nonisolated(unsafe) private static var nextID = 0
    static func makeID() -> Int {
        nextID += 1
        return nextID
    }

    /// Transactions that have ended and wait for their completion items.
    nonisolated(unsafe) private static var held: [Int: Transaction] = [:]

    nonisolated(unsafe) static var stack: [Transaction] = []
    /// The run loop turn's transaction, outside any explicit one.
    nonisolated(unsafe) static var implicit = Transaction()
    nonisolated(unsafe) private static var implicitEnds = false
    /// Layers removed during the run loop's turn after they were drawn,
    /// kept until it ends.
    nonisolated(unsafe) private static var removed: [CALayer] = []
    /// Whether removed layers are kept: iOS keeps a layer it has committed
    /// until the turn's transaction commits (AirPort Utility counts on it
    /// as it takes its topology apart), while a Mac app's go at once.
    nonisolated(unsafe) private static var keepsRemoved: Bool = ObjCRuntime.registeredClassPair("UIApplication") != nil

    /// Keeps a removed layer, if it was drawn, until the turn ends.
    static func keepRemoved(_ layer: CALayer) {
        guard keepsRemoved, layer.state.rendered else { return }
        removed.append(layer)
        endImplicitSoon()
    }

    private static var current: Transaction {
        get { stack.last ?? implicit }
        set {
            if stack.isEmpty {
                implicit = newValue
                endImplicitSoon()
            } else {
                stack[stack.count - 1] = newValue
            }
        }
    }

    /// Ends the implicit transaction once the run loop's turn is done.
    private static func endImplicitSoon() {
        guard !implicitEnds else { return }
        implicitEnds = true
        Dispatch.onMain {
            implicitEnds = false
            let transaction = implicit
            implicit = Transaction()
            finish(transaction)
            removed = []
        }
    }

    /// Runs the completion block when the transaction's animations end,
    /// once its completion items are invalidated.
    private static func finish(_ transaction: Transaction) {
        // Commit handlers run as the transaction commits, by phase: before
        // layout 0, after it 1, before the commit 2, after it 3.
        for handler in transaction.handlers.enumerated().sorted(by: { ($0.element.phase, $0.offset) < ($1.element.phase, $1.offset) }) {
            Blocks.call(handler.element.block)
        }
        var transaction = transaction
        transaction.handlers = []
        if transaction.holds > 0 {
            held[transaction.id] = transaction
            return
        }
        guard let completion = transaction.completion else { return }
        let wait = transaction.end - Clock.now
        if wait > 0 { Dispatch.onMain(after: wait) { Blocks.call(completion) } } else { Dispatch.onMain { Blocks.call(completion) } }
    }

    /// Notes an animation added to a layer in the current transaction.
    static func added(_ animation: CAAnimation) {
        let end = Presentation.end(of: animation)
        guard end.isFinite else { return }
        current.end = max(current.end, end)
    }

    @ObjCClassMethod("begin") static func begin() { stack.append(Transaction()) }

    /// Holds the current transaction's completion: the id of the transaction.
    static func holdCompletion() -> Int {
        current.holds += 1
        return current.id
    }

    /// Releases a hold on a transaction's completion, running it if the
    /// transaction has ended and this was its last hold.
    static func releaseCompletion(of id: Int) {
        if let index = stack.lastIndex(where: { $0.id == id }) {
            stack[index].holds -= 1
        } else if implicit.id == id {
            implicit.holds -= 1
        } else if var transaction = held[id] {
            transaction.holds -= 1
            if transaction.holds > 0 {
                held[id] = transaction
            } else {
                held[id] = nil
                finish(transaction)
            }
        }
    }

    @ObjCClassMethod("commit")
    static func commit() {
        guard let transaction = stack.popLast() else { return }
        // An enclosing transaction waits for these animations too.
        if !stack.isEmpty { stack[stack.count - 1].end = max(stack[stack.count - 1].end, transaction.end) }
        finish(transaction)
    }

    /// Core Animation's private +addCommitHandler:forPhase:, which Chromium
    /// uses to learn when its layers are committed.
    @ObjCClassMethod("addCommitHandler:forPhase:")
    static func addCommitHandler(_ block: ObjCBlock?, forPhase phase: Int) {
        guard let block else { return }
        current.handlers.append((phase, block))
    }

    @ObjCClassMethod("flush") static func flush() {}
    @ObjCClassMethod("lock") static func lock() {}
    @ObjCClassMethod("unlock") static func unlock() {}

    @ObjCClassMethod("valueForKey:") static func value(forKey key: String) -> NSObject? { current.values[key] }
    @ObjCClassMethod("setValue:forKey:")
    static func setValue(_ value: NSObject?, forKey key: String) { current.values[key] = value }

    @ObjCClassMethod("disableActions")
    static func disableActions() -> Bool { (stack.last ?? implicit).values["disableActions"].map { $0.sendBoolValue() } ?? false }
    /// Core Animation's private switch to a background thread's context:
    /// transactions here are one tree's, whatever the thread.
    @ObjCClassMethod("activateBackground:")
    static func activateBackground(_ activate: Bool) {}

    @ObjCClassMethod("setDisableActions:")
    static func setDisableActions(_ disable: Bool) { current.values["disableActions"] = NSNumber.make(bool: disable) }

    @ObjCClassMethod("animationDuration")
    static func animationDuration() -> Double { (stack.last ?? implicit).values["animationDuration"].map { $0.sendDoubleValue() } ?? 0.25 }
    @ObjCClassMethod("setAnimationDuration:")
    static func setAnimationDuration(_ duration: Double) { current.values["animationDuration"] = NSNumber.make(double: duration) }

    @ObjCClassMethod("animationTimingFunction")
    static func animationTimingFunction() -> CAMediaTimingFunction? {
        (stack.last ?? implicit).values["animationTimingFunction"]?.as(CAMediaTimingFunction.self)
    }
    @ObjCClassMethod("setAnimationTimingFunction:")
    static func setAnimationTimingFunction(_ function: CAMediaTimingFunction?) { current.values["animationTimingFunction"] = function }

    @ObjCClassMethod("completionBlock") static func completionBlock() -> ObjCBlock? { (stack.last ?? implicit).completion }
    @ObjCClassMethod("setCompletionBlock:") static func setCompletionBlock(_ block: ObjCBlock?) { current.completion = block }
}

@ObjCConstants
enum TransactionConstants {
    static let kCATransactionDisableActions = "disableActions"
    static let kCATransactionAnimationDuration = "animationDuration"
    static let kCATransactionAnimationTimingFunction = "animationTimingFunction"
    static let kCATransactionCompletionBlock = "completionBlock"
}

/// Core Animation's private hold on the current transaction's completion
/// block, which SwiftUI takes while its own updates are outstanding: the
/// block waits until every item made during the transaction is invalidated
/// (or deallocated).
@ObjCClass("CATransactionCompletionItem")
open class CATransactionCompletionItem: NSObject {
    var transaction: Int?

    @ObjCMethod("init")
    public required override init() {
        super.init()
        transaction = CATransaction.holdCompletion()
    }

    @ObjCClassMethod("completionItem") static func completionItem() -> CATransactionCompletionItem { CATransactionCompletionItem() }

    @ObjCMethod("invalidate")
    func invalidate() {
        guard let transaction else { return }
        self.transaction = nil
        CATransaction.releaseCompletion(of: transaction)
    }

    deinit { invalidate() }
}

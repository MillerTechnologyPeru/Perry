import CPerryGeometry
import Glibc
import PerryObjCInterop

// UIKit's private update functions, which SwiftUI calls to fit its updates
// into UIKit's. Here UIKit has no update cycle of its own (UIUpdateLink's):
// SwiftUI then updates from run loop observers, as before iOS 18, and asks
// nothing of the update sequence.

@c(__UIUpdateCycleEnabled) public func _UIUpdateCycleEnabled() -> Bool { false }

/// Whether displays vary their refresh rate; none does here.
@c(__UIUpdateAdaptiveRateNeeded) public func _UIUpdateAdaptiveRateNeeded() -> Bool { false }

/// The factor UIKit slows animations by (Debug > Slow Animations): none.
@DarwinC("_UIAnimationDragCoefficient") public func UIAnimationDragCoefficient() -> Float { 1 }

/// Whether a view ignores touches during an animation; views here never do.
@c(_UIViewIgnoresTouchEvents) public func UIViewIgnoresTouchEvents(_ view: UnsafeMutableRawPointer?) -> Bool { false }

/// The hit test in progress, which UIKit keeps for gesture recognizers;
/// none here.
@c(__UICurrentHitTestContext) public func _UICurrentHitTestContext() -> UnsafeMutableRawPointer? { nil }

/// Idle observers run after the scheduled UIKit work has committed.
enum UpdateIdleObservers {
    static let lock = Lock()
    nonisolated(unsafe) private static var observers: [NSObject] = []

    static func register(_ observer: NSObject) {
        lock.withLock {
            if !observers.contains(where: { $0.objcObject == observer.objcObject }) {
                observers.append(observer)
            }
        }
        Updates.schedule()
    }

    static func unregister(_ observer: UnsafeMutableRawPointer) {
        lock.withLock { observers.removeAll { $0.objcObject == observer } }
    }

    static func notify() {
        let snapshot = lock.withLock { observers }
        let nanoseconds = UInt64((Clock.now + 0.002) * 1e9)
        #if arch(i386) || arch(x86_64)
        let deadline = nanoseconds
        #else
        let deadline = nanoseconds / 125 * 3 + nanoseconds % 125 * 3 / 125
        #endif
        for observer in snapshot where observer.responds(to: "_updateCycleIdleUntil:") {
            let registered = lock.withLock { observers.contains(where: { $0.objcObject == observer.objcObject }) }
            if registered { observer.sendUpdateCycleIdle(until: deadline) }
        }
    }
}

@c(__UIUpdateCycleRegisterIdleObserver)
public func UIUpdateCycleRegisterIdleObserver(_ observer: UnsafeMutableRawPointer?) {
    guard let observer else { return }
    UpdateIdleObservers.register(NSObject(objcObject: observer, ownership: .retain))
}

@c(__UIUpdateCycleUnregisterIdleObserver)
public func UIUpdateCycleUnregisterIdleObserver(_ observer: UnsafeMutableRawPointer?) {
    guard let observer else { return }
    UpdateIdleObservers.unregister(observer)
}

extension NSObject {
    @ObjCMethod("_updateCycleIdleUntil:")
    func sendUpdateCycleIdle(until deadline: UInt64)
}

// MARK: - Update sequence

/// UIKit's update sequence: its phases' items in order, as a linked list
/// that clients insert their own items into before a phase. Each item is
/// `_UIUpdateSequenceItem` { next, sequence, name, flags, context, callback }.
/// UIKit runs the items' callbacks in its update cycle, which is off here
/// (_UIUpdateCycleEnabled), so items are kept in order and never run.
enum UpdateSequence {
    static let itemSize = 48
    static let lock = Lock()
    /// `_UIUpdateSequence` { first }.
    nonisolated(unsafe) static let sequence: UnsafeMutableRawPointer = {
        let sequence = UnsafeMutableRawPointer.allocate(byteCount: 8, alignment: 8)
        sequence.storeBytes(of: nil, as: UnsafeMutableRawPointer?.self)
        return sequence
    }()

    /// The phases, in the order UIKit runs them.
    static let phaseNames = ["Scheduled", "HIDEvents", "CADisplayLinks", "Animations", "CATransactionCommit",
                             "LowLatencyHIDEvents", "LowLatencyCATransactionCommit", "Done"]

    /// Each phase's item, linked in order.
    nonisolated(unsafe) static let phases: [String: UnsafeMutableRawPointer] = {
        var items: [String: UnsafeMutableRawPointer] = [:]
        var previous: UnsafeMutableRawPointer?
        for name in phaseNames {
            let item = make(name: strdup(name), flags: 0, context: nil, callback: nil)
            if let previous { previous.storeBytes(of: item, as: UnsafeMutableRawPointer?.self) } else {
                sequence.storeBytes(of: item, as: UnsafeMutableRawPointer?.self)
            }
            previous = item
            items[name] = item
        }
        return items
    }()

    /// The constants' storage: each holds a pointer to its phase's item.
    nonisolated(unsafe) static let constants: [String: UnsafeMutableRawPointer] = {
        var values: [String: UnsafeMutableRawPointer] = [:]
        for (name, item) in phases {
            let storage = UnsafeMutablePointer<UnsafeMutableRawPointer>.allocate(capacity: 1)
            storage.initialize(to: item)
            values["__UIUpdateSequence\(name)Item"] = UnsafeMutableRawPointer(storage)
        }
        return values
    }()

    static func make(name: UnsafePointer<CChar>?, flags: UInt32, context: UnsafeMutableRawPointer?,
                     callback: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer {
        let item = UnsafeMutableRawPointer.allocate(byteCount: itemSize, alignment: 8)
        item.storeBytes(of: nil, as: UnsafeMutableRawPointer?.self)
        item.storeBytes(of: sequence, toByteOffset: 8, as: UnsafeMutableRawPointer.self)
        item.storeBytes(of: name, toByteOffset: 16, as: UnsafePointer<CChar>?.self)
        item.storeBytes(of: UInt64(flags), toByteOffset: 24, as: UInt64.self)
        item.storeBytes(of: context, toByteOffset: 32, as: UnsafeMutableRawPointer?.self)
        item.storeBytes(of: callback, toByteOffset: 40, as: UnsafeMutableRawPointer?.self)
        return item
    }

    static func next(_ item: UnsafeMutableRawPointer) -> UnsafeMutableRawPointer? {
        item.load(as: UnsafeMutableRawPointer?.self)
    }

    /// The item before `item`, or nil when it is first or not in the sequence.
    static func previous(_ item: UnsafeMutableRawPointer) -> UnsafeMutableRawPointer? {
        var current = sequence.load(as: UnsafeMutableRawPointer?.self)
        while let each = current {
            if next(each) == item { return each }
            current = next(each)
        }
        return nil
    }
}

/// void *_UIUpdateSequenceInsertItem(const _UIUpdateSequenceItem *next,
/// const _UIUpdateSequence *, const char *name, uint32_t flags, void *context,
/// _UIUpdateSequenceCallback): a new item just before `next` (last when
/// `next` is NULL), holding a copy of the callback.
@c(__UIUpdateSequenceInsertItem)
public func _UIUpdateSequenceInsertItem(_ next: UnsafeMutableRawPointer?, _ sequence: UnsafeMutableRawPointer?,
                                        _ name: UnsafePointer<CChar>?, _ flags: UInt32, _ context: UnsafeMutableRawPointer?,
                                        _ callback: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer {
    _ = UpdateSequence.phases
    let item = UpdateSequence.make(name: name.map { UnsafePointer(strdup($0)!) }, flags: flags, context: context,
                                   callback: callback.flatMap { ObjCRuntime.functions.retainBlock($0) })
    UpdateSequence.lock.withLock {
        item.storeBytes(of: next, as: UnsafeMutableRawPointer?.self)
        if let next, let previous = UpdateSequence.previous(next) {
            previous.storeBytes(of: item, as: UnsafeMutableRawPointer?.self)
        } else if next == nil || UpdateSequence.sequence.load(as: UnsafeMutableRawPointer?.self) == next {
            if next == nil {
                var last = UpdateSequence.sequence.load(as: UnsafeMutableRawPointer?.self)
                while let each = last, let following = UpdateSequence.next(each) { last = following }
                if let last { last.storeBytes(of: item, as: UnsafeMutableRawPointer?.self) } else {
                    UpdateSequence.sequence.storeBytes(of: item, as: UnsafeMutableRawPointer?.self)
                }
            } else {
                UpdateSequence.sequence.storeBytes(of: item, as: UnsafeMutableRawPointer?.self)
            }
        }
    }
    return item
}

/// Unlinks an item _UIUpdateSequenceInsertItem made and frees it.
@c(__UIUpdateSequenceRemoveItem)
public func _UIUpdateSequenceRemoveItem(_ item: UnsafeMutableRawPointer?) {
    guard let item, !UpdateSequence.phases.values.contains(item) else { return }
    UpdateSequence.lock.withLock {
        let following = UpdateSequence.next(item)
        if let previous = UpdateSequence.previous(item) {
            previous.storeBytes(of: following, as: UnsafeMutableRawPointer?.self)
        } else if UpdateSequence.sequence.load(as: UnsafeMutableRawPointer?.self) == item {
            UpdateSequence.sequence.storeBytes(of: following, as: UnsafeMutableRawPointer?.self)
        }
    }
    if let callback = item.load(fromByteOffset: 40, as: UnsafeMutableRawPointer?.self) { ObjCRuntime.release(callback) }
    free(UnsafeMutableRawPointer(mutating: item.load(fromByteOffset: 16, as: UnsafePointer<CChar>?.self)))
    item.deallocate()
}

// MARK: - Hit testing

/// Where a hit test looks and the event that caused it, which UIKit gives
/// views' private _hitTestWithContext:.
@ObjCClass("_UIHitTestContext")
open class _UIHitTestContext: NSObject {
    var point = CGPoint(x: 0, y: 0)
    var radius: CGFloat = 0
    var event: NSObject?

    @ObjCMethod("init") public required override init() { super.init() }

    @ObjCMethod("initWithPoint:radius:event:")
    public required init(point: CGPoint, radius: CGFloat, event: NSObject?) {
        super.init()
        (self.point, self.radius, self.event) = (point, radius, event)
    }

    @ObjCClassMethod("contextWithPoint:radius:")
    static func context(point: CGPoint, radius: CGFloat) -> _UIHitTestContext { make(point, radius, nil) }

    @ObjCClassMethod("contextWithPoint:radius:event:")
    static func context(point: CGPoint, radius: CGFloat, event: NSObject?) -> _UIHitTestContext { make(point, radius, event) }

    private static func make(_ point: CGPoint, _ radius: CGFloat, _ event: NSObject?) -> _UIHitTestContext {
        _UIHitTestContext(point: point, radius: radius, event: event)
    }

    @ObjCMethod("point") func hitPoint() -> CGPoint { point }
    @ObjCMethod("radius") func hitRadius() -> CGFloat { radius }
    @ObjCMethod("event") func hitEvent() -> NSObject? { event }
}

/// Key commands' special inputs.
@ObjCConstants
enum KeyInputs {
    static let UIKeyInputUpArrow = "UIKeyInputUpArrow"
    static let UIKeyInputDownArrow = "UIKeyInputDownArrow"
    static let UIKeyInputLeftArrow = "UIKeyInputLeftArrow"
    static let UIKeyInputRightArrow = "UIKeyInputRightArrow"
    static let UIKeyInputEscape = "UIKeyInputEscape"
    static let UIKeyInputPageUp = "UIKeyInputPageUp"
    static let UIKeyInputPageDown = "UIKeyInputPageDown"
    static let UIKeyInputHome = "UIKeyInputHome"
    static let UIKeyInputEnd = "UIKeyInputEnd"
    static let UIKeyInputDelete = "UIKeyInputDelete"
    static let UIKeyInputF1 = "UIKeyInputF1"
    static let UIKeyInputF2 = "UIKeyInputF2"
    static let UIKeyInputF3 = "UIKeyInputF3"
    static let UIKeyInputF4 = "UIKeyInputF4"
    static let UIKeyInputF5 = "UIKeyInputF5"
    static let UIKeyInputF6 = "UIKeyInputF6"
    static let UIKeyInputF7 = "UIKeyInputF7"
    static let UIKeyInputF8 = "UIKeyInputF8"
    static let UIKeyInputF9 = "UIKeyInputF9"
    static let UIKeyInputF10 = "UIKeyInputF10"
    static let UIKeyInputF11 = "UIKeyInputF11"
    static let UIKeyInputF12 = "UIKeyInputF12"
    static let UILargeContentViewerInteractionEnabledStatusDidChangeNotification =
        "UILargeContentViewerInteractionEnabledStatusDidChangeNotification"
    static let UISceneSystemProtectionDidChangeNotification = "UISceneSystemProtectionDidChangeNotification"
    static let NSAttachmentAttributeName = "NSAttachment"
    static let NSAdaptiveImageGlyphAttributeName = "CTAdaptiveImageProvider"
    static let NSTextEncapsulationAttributeName = "NSTextEncapsulation"
    static let UIFontDescriptorFeatureSettingsAttribute = "NSCTFontFeatureSettingsAttribute"
}

/// UIKit's Swift UIFocusSystem.focusSystem(for:): no environment has a
/// focus system here, which only devices with a pointer or keyboard focus
/// give.
@_silgen_name("_$sSo13UIFocusSystemC5UIKitE05focusB03forABSgSo0A11Environment_p_tFZ")
public func UIFocusSystemFocusSystem(_ environment: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? { nil }

import CPerryFoundation
import Glibc
import PerryObjCInterop

/// An NSNotification's name, object and user info, each retained.
final class NotificationStorage {
    let name: id?
    let object: id?
    let userInfo: id?

    init(name: id?, object: id?, userInfo: id?) {
        self.name = ObjC.send(name, Selectors.copyWithZone, nil)
        self.object = ObjC.retain(object)
        self.userInfo = ObjC.retain(userInfo)
    }

    deinit {
        for value in [name, object, userInfo] { ObjC.release(value) }
    }
}

/// A notification center's observers, in the order they were added. Any
/// thread may add, remove and post, so the list is changed and copied under
/// a lock; observers are called, and what they hold released, outside it.
final class NotificationCenterStorage {
    struct Observer {
        /// Not retained, as Foundation does not retain observers: their
        /// address, to remove them by.
        let observer: id?
        /// A selector observer, weakly: one that goes away without removing
        /// itself is passed over, as Foundation has done since iOS 9.
        var weakObserver: WeakObject? = nil
        let selector: SEL?
        /// Block observers: the block, copied to the heap as a block that outlives the call must be, and the token returned for removing it, both retained.
        let block: id?
        let token: id?
        let name: String?
        let object: id?
        /// CFNotificationCenterAddObserver's callback, called with the
        /// center, observer, name, object and user info.
        var callback: CFNotificationCallback? = nil
    }

    typealias CFNotificationCallback = @convention(c) (id?, id?, id?, id?, id?) -> Void

    private var observers: [Observer] = []
    private let lock = UnsafeMutablePointer<pthread_mutex_t>.allocate(capacity: 1)

    init() { pthread_mutex_init(lock, nil) }

    deinit {
        for observer in observers {
            ObjC.release(observer.block)
            ObjC.release(observer.token)
        }
        pthread_mutex_destroy(lock)
        lock.deallocate()
    }

    private func withLock<T>(_ body: () -> T) -> T {
        pthread_mutex_lock(lock)
        defer { pthread_mutex_unlock(lock) }
        return body()
    }

    func add(_ observer: Observer) { withLock { observers.append(observer) } }

    func remove(where matches: (Observer) -> Bool) {
        let removed = withLock {
            let removed = observers.filter(matches)
            if !removed.isEmpty { observers.removeAll(where: matches) }
            return removed
        }
        for observer in removed {
            ObjC.release(observer.block)
            ObjC.release(observer.token)
        }
    }

    /// The observers a notification goes to, their blocks retained: one may
    /// be removed, here or on another thread, before it is called.
    func matching(name: String?, object: id?) -> [Observer] {
        withLock {
            let found = observers.filter { ($0.name == nil || $0.name == name) && ($0.object == nil || $0.object == object) }
            for observer in found { ObjC.retain(observer.block) }
            return found
        }
    }
}

enum Notifications {
    nonisolated(unsafe) static var notificationClass: Class!
    nonisolated(unsafe) static var centerClass: Class!
    /// NSDistributedNotificationCenter, which CoreFoundation's distributed
    /// center is an instance of.
    nonisolated(unsafe) static var distributedCenterClass: Class?
    nonisolated(unsafe) static var defaultCenter: id!

    static func storage(_ notification: id?) -> NotificationStorage? {
        Storage.get(notification, as: NotificationStorage.self)
    }

    static func center(_ object: id?) -> NotificationCenterStorage? {
        Storage.get(object, as: NotificationCenterStorage.self)
    }

    static func make(name: id?, object: id?, userInfo: id?, cls: id? = nil) -> id? {
        guard let notification = Storage.allocate(cls ?? UnsafeMutableRawPointer(notificationClass)) else { return nil }
        Storage.set(notification, NotificationStorage(name: name, object: object, userInfo: userInfo))
        return notification
    }

    /// Delivers to every matching observer, in the order they were added.
    /// Observers added or removed while posting take effect next time.
    static func post(_ notification: id, from center: id?) {
        let centerObject = center
        guard let center = Notifications.center(center), let storage = storage(notification) else { return }
        let name = Strings.value(of: storage.name)
        let matching = center.matching(name: name, object: storage.object)
        var gone = false
        for observer in matching {
            if let weak = observer.weakObserver {
                guard let live = weak.object else {
                    gone = true
                    continue
                }
                if let selector = observer.selector { _ = ObjC.send(live, selector, notification) }
            } else if let callback = observer.callback {
                callback(centerObject, observer.observer, storage.name, storage.object, storage.userInfo)
            } else if let block = observer.block {
                defer { ObjC.release(block) }
                Blocks.invoke(block, as: (@convention(c) (id, id?) -> Void).self)(block, notification)
            } else if let selector = observer.selector {
                _ = ObjC.send(observer.observer, selector, notification)
            }
        }
        if gone { center.remove { $0.weakObserver.map { $0.object == nil } ?? false } }
    }

}

/// NSNotification.
@ObjCClass("NSNotification")
public final class NSNotification: NSObject {
    /// Set-up after the class is defined.
    override public class func didDefineObjCClass(_ cls: ObjCClass) {
        NSObject.registerObjCCategoryStorageAllocated(cls)
        Notifications.notificationClass = cls.storage
    }

    private var storage: NotificationStorage? { Notifications.storage(objcObject) }

    @ObjCClassMethod("notificationWithName:object:")
    static func notification(_ cls: ObjCClass, name: ObjCObject, object: ObjCObject?) -> NSNotification? {
        Notifications.make(name: name.id, object: object?.id, userInfo: nil, cls: cls.pointer).map { NSNotification(objCOwned: $0) }
    }

    @ObjCClassMethod("notificationWithName:object:userInfo:")
    static func notification(_ cls: ObjCClass, name: ObjCObject, object: ObjCObject?, userInfo: ObjCObject?) -> NSNotification? {
        Notifications.make(name: name.id, object: object?.id, userInfo: userInfo?.id, cls: cls.pointer)
            .map { NSNotification(objCOwned: $0) }
    }

    @ObjCMethod("initWithName:object:userInfo:")
    func initialize(name: ObjCObject, object: ObjCObject?, userInfo: ObjCObject?) -> Self {
        Storage.set(objcObject, NotificationStorage(name: name.id, object: object?.id, userInfo: userInfo?.id))
        return self
    }

    @ObjCMethod("dealloc")
    func dealloc() {
        Storage.set(objcObject, nil)
        ObjC.superDealloc(objcObject, from: Notifications.notificationClass)
    }

    @ObjCMethod("name") func name() -> ObjCObject? { storage?.name.map(ObjCObject.init) }
    @ObjCMethod("object") func object() -> ObjCObject? { storage?.object.map(ObjCObject.init) }
    @ObjCMethod("userInfo") func userInfo() -> ObjCObject? { storage?.userInfo.map(ObjCObject.init) }

    @ObjCMethod("copyWithZone:")
    func copy(zone: UnsafeMutableRawPointer?) -> NSNotification { self }
}

/// NSNotificationCenter.
@ObjCClass("NSNotificationCenter")
public class NSNotificationCenter: NSObject {
    /// Set-up after the class is defined.
    override public class func didDefineObjCClass(_ cls: ObjCClass) {
        NSObject.registerObjCCategoryStorageAllocated(cls)
        Notifications.centerClass = cls.storage
        // The default center lives for the whole process.
        Notifications.defaultCenter = Storage.allocate(cls.pointer)
        Storage.set(Notifications.defaultCenter, NotificationCenterStorage())
    }

    private var observers: NotificationCenterStorage {
        guard let storage = Notifications.center(objcObject) else {
            foundationFatal("message sent to an uninitialized NSNotificationCenter")
        }
        return storage
    }

    @ObjCClassMethod("defaultCenter")
    static func defaultCenter() -> NSNotificationCenter { NSNotificationCenter(objCArgument: Notifications.defaultCenter) }

    @ObjCMethod("init")
    func initialize() -> Self {
        Storage.set(objcObject, NotificationCenterStorage())
        return self
    }

    @ObjCMethod("dealloc")
    func dealloc() {
        Storage.set(objcObject, nil)
        ObjC.superDealloc(objcObject, from: Notifications.centerClass)
    }

    /// A nil observer is not added, as Foundation adds none: a program may
    /// pass an object it has not made yet.
    @ObjCMethod("addObserver:selector:name:object:")
    func add(observer: ObjCObject?, selector: ObjCSelector, name: String?, object: ObjCObject?) {
        guard let observer else { return }
        observers.add(.init(observer: observer.id, weakObserver: WeakObject(observer.id),
                            selector: selector.pointer.assumingMemoryBound(to: CChar.self),
                            block: nil, token: nil, name: name, object: object?.id))
    }

    /// Calls `block` for each matching notification. Operation queues do not
    /// exist yet, so the block runs on the posting thread whatever `queue` is.
    @ObjCMethod("addObserverForName:object:queue:usingBlock:")
    func add(name: String?, object: ObjCObject?, queue: ObjCObject?, block: ObjCBlock) -> ObjCObject {
        let token = ObjCObject.new()
        observers.add(.init(observer: nil, selector: nil, block: ObjC.retainBlock(block.object),
                            token: ObjC.retain(token.id), name: name, object: object?.id))
        return token
    }

    @ObjCMethod("removeObserver:")
    func remove(_ observer: ObjCObject?) {
        guard let observer else { return }
        observers.remove { $0.observer == observer.id || $0.token == observer.id }
    }

    @ObjCMethod("removeObserver:name:object:")
    func remove(_ observer: ObjCObject?, name: String?, object: ObjCObject?) {
        guard let observer else { return }
        observers.remove {
            ($0.observer == observer.id || $0.token == observer.id)
                && (name == nil || $0.name == name) && (object == nil || $0.object == object?.id)
        }
    }

    @ObjCMethod("postNotification:")
    func post(_ notification: NSNotification) { Notifications.post(notification.id, from: objcObject) }

    @ObjCMethod("postNotificationName:object:")
    func post(name: ObjCObject, object: ObjCObject?) { post(name: name, object: object, userInfo: nil) }

    @ObjCMethod("postNotificationName:object:userInfo:")
    func post(name: ObjCObject, object: ObjCObject?, userInfo: ObjCObject?) {
        guard let notification = Notifications.make(name: name.id, object: object?.id, userInfo: userInfo?.id) else { return }
        Notifications.post(notification, from: objcObject)
        ObjC.release(notification)
    }
}

// MARK: - NSDistributedNotificationCenter

/// NSDistributedNotificationCenter: notifications between a Mac's apps.
/// There are no other Mac apps here to post or hear them, so its default
/// center is CoreFoundation's distributed center, whose observers are this
/// process's own: what the system tells every app, such as AppKit's
/// AppleInterfaceThemeChangedNotification when the desktop turns dark,
/// reaches the app's observers, as do the app's own posts. Notifications
/// are delivered at once, on the posting thread, and never suspended.
@ObjCClass("NSDistributedNotificationCenter")
public final class NSDistributedNotificationCenter: NSNotificationCenter {
    /// Not NSNotificationCenter's set-up, which makes the default center.
    override public class func didDefineObjCClass(_ cls: ObjCClass) {
        Notifications.distributedCenterClass = cls.storage
    }

    @ObjCClassMethod("defaultCenter")
    static func distributedDefaultCenter() -> UnsafeMutableRawPointer? { CFNotificationCenterGetDistributedCenter() }

    /// NSLocalNotificationCenterType, the one type there is.
    @ObjCClassMethod("notificationCenterForType:")
    static func notificationCenter(forType type: String?) -> UnsafeMutableRawPointer? { CFNotificationCenterGetDistributedCenter() }

    /// How notifications wait while the app is suspended: it never is here.
    @ObjCMethod("addObserver:selector:name:object:suspensionBehavior:")
    func add(observer: ObjCObject?, selector: ObjCSelector, name: String?, object: ObjCObject?, suspensionBehavior: UInt) {
        add(observer: observer, selector: selector, name: name, object: object)
    }

    @ObjCMethod("postNotificationName:object:userInfo:deliverImmediately:")
    func post(name: ObjCObject, object: ObjCObject?, userInfo: ObjCObject?, deliverImmediately: Bool) {
        post(name: name, object: object, userInfo: userInfo)
    }

    @ObjCMethod("postNotificationName:object:userInfo:options:")
    func post(name: ObjCObject, object: ObjCObject?, userInfo: ObjCObject?, options: UInt) {
        post(name: name, object: object, userInfo: userInfo)
    }

    @ObjCMethod("suspended") func suspended() -> Bool { CFNotificationCenterIsSuspended(objcObject) }
    @ObjCMethod("setSuspended:") func setSuspended(_ suspended: Bool) { CFNotificationCenterSetSuspended(objcObject, suspended ? 1 : 0) }
}

// MARK: - CFNotificationCenter

/// The default center, which NSNotificationCenter's is.
@c(_CFNotificationCenterGetLocalCenter)
public func CFNotificationCenterGetLocalCenter() -> id? { Notifications.defaultCenter }

/// Notifications between processes: there are no others to hear them, so
/// they reach this process's own observers. Made once, whichever thread
/// asks first.
nonisolated(unsafe) private let darwinCenter: id? = makeCenter(Notifications.centerClass)

/// Notifications for other apps, as distributed notifications are: none
/// are listening, so they reach this process's own observers of the
/// distributed center, an NSDistributedNotificationCenter as it is on macOS.
nonisolated(unsafe) private let distributedCenter: id? = makeCenter(Notifications.distributedCenterClass ?? Notifications.centerClass)

private func makeCenter(_ cls: Class) -> id? {
    guard let center = Storage.allocate(UnsafeMutableRawPointer(cls)) else { return nil }
    Storage.set(center, NotificationCenterStorage())
    return center
}

@c(_CFNotificationCenterGetDistributedCenter)
public func CFNotificationCenterGetDistributedCenter() -> id? { distributedCenter }

@c(_CFNotificationCenterGetDarwinNotifyCenter)
public func CFNotificationCenterGetDarwinNotifyCenter() -> id? { darwinCenter }

@c(_CFNotificationCenterAddObserver)
public func CFNotificationCenterAddObserver(_ center: id?, _ observer: id?, _ callback: (@convention(c) (id?, id?, id?, id?, id?) -> Void)?,
                                            _ name: id?, _ object: id?, _ suspension: Int) {
    guard let storage = Notifications.center(center), let callback else { return }
    storage.add(.init(observer: observer, selector: nil, block: nil, token: nil,
                      name: Strings.value(of: name), object: object, callback: callback))
}

@c(_CFNotificationCenterRemoveObserver)
public func CFNotificationCenterRemoveObserver(_ center: id?, _ observer: id?, _ name: id?, _ object: id?) {
    let text = Strings.value(of: name)
    Notifications.center(center)?.remove {
        $0.callback != nil && $0.observer == observer && (text == nil || $0.name == text) && (object == nil || $0.object == object)
    }
}

@c(_CFNotificationCenterRemoveEveryObserver)
public func CFNotificationCenterRemoveEveryObserver(_ center: id?, _ observer: id?) {
    Notifications.center(center)?.remove { $0.callback != nil && $0.observer == observer }
}

@c(_CFNotificationCenterPostNotification)
public func CFNotificationCenterPostNotification(_ center: id?, _ name: id?, _ object: id?, _ userInfo: id?, _ immediately: UInt8) {
    guard let center, let notification = Notifications.make(name: name, object: object, userInfo: userInfo) else { return }
    Notifications.post(notification, from: center)
    ObjC.release(notification)
}

@c(_CFNotificationCenterPostNotificationWithOptions)
public func CFNotificationCenterPostNotificationWithOptions(_ center: id?, _ name: id?, _ object: id?, _ userInfo: id?, _ options: UInt) {
    CFNotificationCenterPostNotification(center, name, object, userInfo, 0)
}

import CPerryFoundation
import FoundationEssentials
import PerryObjCInterop

/// An NSURLHandle's state: its URL, its clients (not retained, as they
/// remove themselves when they go away), the data loaded so far, and how
/// the load went.
final class URLHandleStorage {
    private(set) var url: id?
    var clients: [id] = []
    var data = Data()
    var status = URLHandles.notLoaded
    var failureReason: String?

    init(url: id?) {
        self.url = ObjC.retain(url)
    }

    deinit {
        ObjC.release(url)
    }
}

enum URLHandles {
    /// NSURLHandleStatus.
    static let notLoaded = 0, loadSucceeded = 1, loadInProgress = 2, loadFailed = 3

    nonisolated(unsafe) static var handleClass: Class!
    /// The classes +registerURLHandleClass: added, the latest first, as
    /// +URLHandleClassForURL: asks them.
    nonisolated(unsafe) static var registered: [id] = []
    /// Handles made with cached:YES, by their URL's string, for
    /// +cachedHandleForURL:.
    nonisolated(unsafe) static var cache: [String: id] = [:]

    static func storage(_ handle: id?) -> URLHandleStorage? {
        Storage.get(handle, as: URLHandleStorage.self)
    }

    static func key(_ url: id?) -> String? {
        guard let url, ObjC.isKind(url, of: URLs.urlClass) else { return nil }
        return ObjCObject(url).unsafeCast(to: NSURL.self).url.absoluteString
    }

    /// Sends a message with the handle, and maybe another argument, to each
    /// client; one may remove itself as it is told.
    static func tell(_ handle: id, _ selector: String, _ argument: id? = nil) {
        guard let clients = storage(handle)?.clients else { return }
        let sel = ObjC.selector(selector)
        for client in clients {
            if let argument { _ = ObjC.send(client, sel, handle, argument) } else { _ = ObjC.send(client, sel, handle) }
        }
    }

    /// The data loaded so far, as a new autoreleased NSData.
    static func data(_ handle: id) -> id? {
        DataObjects.autoreleased(storage(handle)?.data ?? Data())
    }
}

/// NSURLHandle, which the URL loading system replaced: the class apps'
/// handles (CURLHandle) subclass, and which loads file URLs and those
/// NSURLConnection loads, as +[NSData dataWithContentsOfURL:] loads them.
/// Subclasses load in the background from -beginLoadInBackground, and give
/// what they load to -didLoadBytes:loadComplete:.
@ObjCClass("NSURLHandle")
public final class NSURLHandle: NSObject {
    /// Set-up after the class is defined.
    override public class func didDefineObjCClass(_ cls: ObjCClass) {
        NSObject.registerObjCCategoryStorageAllocated(cls)
        URLHandles.handleClass = cls.storage
    }

    private var storage: URLHandleStorage? { URLHandles.storage(objcObject) }

    // MARK: Classes

    @ObjCClassMethod("registerURLHandleClass:")
    static func register(_ cls: ObjCClass, handleClass: UnsafeMutableRawPointer?) {
        guard let handleClass, !URLHandles.registered.contains(handleClass) else { return }
        URLHandles.registered.insert(handleClass, at: 0)
    }

    /// The first registered class that can load the URL, or this one when
    /// it can.
    @ObjCClassMethod("URLHandleClassForURL:")
    static func handleClass(_ cls: ObjCClass, url: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
        let canInit = ObjC.selector("canInitWithURL:")
        for handleClass in URLHandles.registered where ObjC.sendBool(handleClass, canInit, url) {
            return handleClass
        }
        let base = UnsafeMutableRawPointer(URLHandles.handleClass!)
        return ObjC.sendBool(base, canInit, url) ? base : nil
    }

    /// File URLs and those NSURLConnection loads.
    @ObjCClassMethod("canInitWithURL:")
    static func canInit(_ cls: ObjCClass, url: UnsafeMutableRawPointer?) -> Bool {
        guard let key = URLHandles.key(url), let scheme = URL(string: key)?.scheme?.lowercased() else { return false }
        return ["file", "http", "https"].contains(scheme)
    }

    @ObjCClassMethod("cachedHandleForURL:")
    static func cachedHandle(_ cls: ObjCClass, url: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
        URLHandles.key(url).flatMap { URLHandles.cache[$0] }
    }

    // MARK: Creating

    @ObjCMethod("initWithURL:cached:")
    func initialize(url: UnsafeMutableRawPointer?, cached: Bool) -> UnsafeMutableRawPointer? {
        Storage.set(objcObject, URLHandleStorage(url: url))
        if cached, let key = URLHandles.key(url), URLHandles.cache[key] == nil {
            URLHandles.cache[key] = ObjC.retain(objcObject)
        }
        return objcObject
    }

    @ObjCMethod("dealloc")
    func dealloc() {
        Storage.set(objcObject, nil)
        ObjC.superDealloc(objcObject, from: URLHandles.handleClass)
    }

    // MARK: Clients

    @ObjCMethod("addClient:")
    func addClient(_ client: UnsafeMutableRawPointer?) {
        guard let client, let storage, !storage.clients.contains(client) else { return }
        storage.clients.append(client)
    }

    @ObjCMethod("removeClient:")
    func removeClient(_ client: UnsafeMutableRawPointer?) {
        storage?.clients.removeAll { $0 == client }
    }

    // MARK: Status

    @ObjCMethod("status") func status() -> Int { storage?.status ?? URLHandles.notLoaded }
    @ObjCMethod("failureReason") func failureReason() -> String? { storage?.failureReason }
    @ObjCMethod("expectedResourceDataSize") func expectedResourceDataSize() -> Int { -1 }

    // MARK: Loading

    /// The resource's data, loaded in the foreground when it hasn't been.
    @ObjCMethod("resourceData")
    func resourceData() -> UnsafeMutableRawPointer? {
        guard let storage else { return nil }
        if storage.status != URLHandles.loadSucceeded {
            storage.status = URLHandles.loadInProgress
            if let data = ObjC.send(objcObject, ObjC.selector("loadInForeground")) {
                storage.data = DataObjects.data(data)
                storage.status = URLHandles.loadSucceeded
            } else {
                storage.status = URLHandles.loadFailed
                if storage.failureReason == nil { storage.failureReason = "The resource could not be loaded." }
                return nil
            }
        }
        return URLHandles.data(objcObject)
    }

    @ObjCMethod("availableResourceData")
    func availableResourceData() -> UnsafeMutableRawPointer? { URLHandles.data(objcObject) }

    @ObjCMethod("flushCachedData")
    func flushCachedData() {
        guard let storage else { return }
        storage.data = Data()
        storage.status = URLHandles.notLoaded
        if let key = URLHandles.key(storage.url), URLHandles.cache[key] == objcObject {
            URLHandles.cache[key] = nil
            ObjC.release(objcObject)
        }
    }

    /// The URL's contents, waiting for them.
    @ObjCMethod("loadInForeground")
    func loadInForeground() -> UnsafeMutableRawPointer? {
        guard let url = storage?.url, ObjC.isKind(url, of: URLs.urlClass),
              let bytes = NSData.contents(of: ObjCObject(url).unsafeCast(to: NSURL.self)) else { return nil }
        return DataObjects.autoreleased(bytes)
    }

    /// Tells the clients the load began, then starts it with
    /// -beginLoadInBackground.
    @ObjCMethod("loadInBackground")
    func loadInBackground() {
        guard let storage, storage.status != URLHandles.loadInProgress else { return }
        storage.data = Data()
        storage.failureReason = nil
        storage.status = URLHandles.loadInProgress
        URLHandles.tell(objcObject, "URLHandleResourceDidBeginLoading:")
        _ = ObjC.send(objcObject, ObjC.selector("beginLoadInBackground"))
    }

    /// Loads the contents at once, as there is no other thread to load
    /// them on; subclasses start their own loads.
    @ObjCMethod("beginLoadInBackground")
    func beginLoadInBackground() {
        typealias DidLoad = @convention(c) (id?, SEL, id?, Bool) -> Void
        if let data = ObjC.send(objcObject, ObjC.selector("loadInForeground")) {
            unsafeBitCast(ObjC.msgSend, to: DidLoad.self)(objcObject, ObjC.selector("didLoadBytes:loadComplete:"), data, true)
        } else {
            _ = ObjC.send(objcObject, ObjC.selector("backgroundLoadDidFailWithReason:"),
                          Strings.autoreleased("The resource could not be loaded."))
        }
    }

    @ObjCMethod("endLoadInBackground") func endLoadInBackground() {}

    @ObjCMethod("cancelLoadInBackground")
    func cancelLoadInBackground() {
        guard let storage, storage.status == URLHandles.loadInProgress else { return }
        storage.status = URLHandles.notLoaded
        URLHandles.tell(objcObject, "URLHandleResourceDidCancelLoading:")
        _ = ObjC.send(objcObject, ObjC.selector("endLoadInBackground"))
    }

    /// Takes what a load gave: tells the clients there is more data, and
    /// when it is all there, that the load finished.
    @ObjCMethod("didLoadBytes:loadComplete:")
    func didLoad(bytes: UnsafeMutableRawPointer?, complete: Bool) {
        guard let storage else { return }
        if let bytes {
            let data = DataObjects.data(bytes)
            storage.data.append(data)
            if !data.isEmpty {
                URLHandles.tell(objcObject, "URLHandle:resourceDataDidBecomeAvailable:", bytes)
            }
        }
        guard complete else { return }
        storage.status = URLHandles.loadSucceeded
        URLHandles.tell(objcObject, "URLHandleResourceDidFinishLoading:")
        _ = ObjC.send(objcObject, ObjC.selector("endLoadInBackground"))
    }

    @ObjCMethod("backgroundLoadDidFailWithReason:")
    func backgroundLoadDidFail(reason: String?) {
        guard let storage else { return }
        storage.status = URLHandles.loadFailed
        storage.failureReason = reason
        URLHandles.tell(objcObject, "URLHandle:resourceDidFailLoadingWithReason:", Strings.autoreleased(reason ?? ""))
        _ = ObjC.send(objcObject, ObjC.selector("endLoadInBackground"))
    }

    // MARK: Properties and writing

    /// Headers and the like, which subclasses give.
    @ObjCMethod("propertyForKey:") func property(forKey key: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? { nil }
    @ObjCMethod("propertyForKeyIfAvailable:") func propertyIfAvailable(forKey key: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? { nil }
    @ObjCMethod("writeProperty:forKey:") func writeProperty(_ value: UnsafeMutableRawPointer?, forKey key: UnsafeMutableRawPointer?) -> Bool { false }

    /// Writes a file URL's contents; other URLs can't be written.
    @ObjCMethod("writeData:")
    func writeData(_ data: UnsafeMutableRawPointer?) -> Bool {
        guard let url = storage?.url, ObjC.isKind(url, of: URLs.urlClass) else { return false }
        let fileURL = ObjCObject(url).unsafeCast(to: NSURL.self).url
        return fileURL.isFileURL && (try? DataObjects.data(data).write(to: fileURL)) != nil
    }
}

/// The keys of the properties HTTP and FTP handles give.
@ObjCConstants
enum URLHandlePropertyKeys {
    static let NSHTTPPropertyStatusCodeKey = "HTTPPropertyStatusCodeKey"
    static let NSHTTPPropertyStatusReasonKey = "HTTPPropertyStatusReasonKey"
    static let NSHTTPPropertyServerHTTPVersionKey = "HTTPPropertyServerHTTPVersionKey"
    static let NSHTTPPropertyRedirectionHeadersKey = "HTTPPropertyRedirectionHeadersKey"
    static let NSHTTPPropertyErrorPageDataKey = "HTTPPropertyErrorPageDataKey"
    static let NSHTTPPropertyHTTPProxy = "NSHTTPPropertyHTTPProxy"
    static let NSFTPPropertyUserLoginKey = "NSFTPPropertyUserLoginKey"
    static let NSFTPPropertyUserPasswordKey = "NSFTPPropertyUserPasswordKey"
    static let NSFTPPropertyActiveTransferModeKey = "NSFTPPropertyActiveTransferModeKey"
    static let NSFTPPropertyFileOffsetKey = "NSFTPPropertyFileOffsetKey"
    static let NSFTPPropertyFTPProxy = "NSFTPPropertyFTPProxy"
}

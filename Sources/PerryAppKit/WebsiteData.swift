import Glibc
import PerryObjCInterop

// WebKit's website data stores: the cookies, caches and storage pages left,
// which an app lists and removes by site (a sign-in clears the last one's
// cookies first, and waits for the answer). The default store is WPE's
// default network session, which every page here uses. Without WPE no page
// leaves any, so there are no records and removing them succeeds.

/// The kinds of data a store holds, by WebKit's names.
@ObjCConstants
enum WebsiteDataTypeConstants {
    static let WKWebsiteDataTypeFetchCache = "WKWebsiteDataTypeFetchCache"
    static let WKWebsiteDataTypeDiskCache = "WKWebsiteDataTypeDiskCache"
    static let WKWebsiteDataTypeMemoryCache = "WKWebsiteDataTypeMemoryCache"
    static let WKWebsiteDataTypeOfflineWebApplicationCache = "WKWebsiteDataTypeOfflineWebApplicationCache"
    static let WKWebsiteDataTypeCookies = "WKWebsiteDataTypeCookies"
    static let WKWebsiteDataTypeSessionStorage = "WKWebsiteDataTypeSessionStorage"
    static let WKWebsiteDataTypeLocalStorage = "WKWebsiteDataTypeLocalStorage"
    static let WKWebsiteDataTypeWebSQLDatabases = "WKWebsiteDataTypeWebSQLDatabases"
    static let WKWebsiteDataTypeIndexedDBDatabases = "WKWebsiteDataTypeIndexedDBDatabases"
    static let WKWebsiteDataTypeServiceWorkerRegistrations = "WKWebsiteDataTypeServiceWorkerRegistrations"
}

enum WebsiteDataTypes {
    /// WebKitWebsiteDataTypes' flags by WebKit's names. Web SQL is gone from
    /// WPE, which has no flag for it.
    static let flags: [(name: String, flag: UInt32)] = [
        (WebsiteDataTypeConstants.WKWebsiteDataTypeMemoryCache, 1 << 0),
        (WebsiteDataTypeConstants.WKWebsiteDataTypeDiskCache, 1 << 1),
        (WebsiteDataTypeConstants.WKWebsiteDataTypeOfflineWebApplicationCache, 1 << 2),
        (WebsiteDataTypeConstants.WKWebsiteDataTypeSessionStorage, 1 << 3),
        (WebsiteDataTypeConstants.WKWebsiteDataTypeLocalStorage, 1 << 4),
        (WebsiteDataTypeConstants.WKWebsiteDataTypeIndexedDBDatabases, 1 << 5),
        (WebsiteDataTypeConstants.WKWebsiteDataTypeCookies, 1 << 6),
        (WebsiteDataTypeConstants.WKWebsiteDataTypeServiceWorkerRegistrations, 1 << 10),
        (WebsiteDataTypeConstants.WKWebsiteDataTypeFetchCache, 1 << 11),
    ]

    static func flags(of types: NSObject?) -> UInt32 {
        guard let types else { return 0 }
        return flags.reduce(0) { $0 | (types.sendContainsObject(NSObject.string($1.name)) ? $1.flag : 0) }
    }

    static func set(_ flag: UInt32) -> NSObject {
        let set = NSMutableSet.empty()
        for (name, value) in flags where flag & value != 0 { set.add(NSObject.string(name)) }
        return set
    }
}

extension NSObject {
    @ObjCMethod("containsObject:") func sendContainsObject(_ object: NSObject) -> Bool
}

/// The data one site left.
@ObjCClass("WKWebsiteDataRecord")
open class WKWebsiteDataRecord: NSObject {
    var name = ""
    var types: UInt32 = 0

    @ObjCMethod("init") public required override init() { super.init() }

    @ObjCMethod("displayName") func displayName() -> String { name }
    @ObjCMethod("dataTypes") func dataTypes() -> NSObject { WebsiteDataTypes.set(types) }
}

@ObjCClass("WKWebsiteDataStore")
open class WKWebsiteDataStore: NSObject {
    var persistent = true

    @ObjCMethod("init") public required override init() { super.init() }

    nonisolated(unsafe) static let defaultStore = WKWebsiteDataStore()

    @ObjCClassMethod("defaultDataStore") static func defaultDataStore() -> WKWebsiteDataStore { defaultStore }

    /// Pages share one session, so what this store's leave is the default
    /// store's too.
    @ObjCClassMethod("nonPersistentDataStore")
    static func nonPersistentDataStore() -> WKWebsiteDataStore {
        let store = WKWebsiteDataStore()
        store.persistent = false
        return store
    }

    @ObjCClassMethod("allWebsiteDataTypes")
    static func allWebsiteDataTypes() -> NSObject { WebsiteDataTypes.set(.max) }

    @ObjCMethod("isPersistent") func isPersistent() -> Bool { persistent }

    @ObjCMethod("fetchDataRecordsOfTypes:completionHandler:")
    func fetchDataRecords(ofTypes types: NSObject?, completionHandler: ObjCBlock?) {
        guard let completionHandler else { return }
        let flags = WebsiteDataTypes.flags(of: types)
        Dispatch.onMain {
            WebsiteData.fetch(flags) { sites in
                let records = sites.map { site -> NSObject in
                    let record = WKWebsiteDataRecord()
                    (record.name, record.types) = (site.name, site.types & flags)
                    return record
                }
                Blocks.call(completionHandler, NSMutableArray.of(records).objcObject)
            }
        }
    }

    @ObjCMethod("removeDataOfTypes:forDataRecords:completionHandler:")
    func removeData(ofTypes types: NSObject?, forDataRecords records: NSObject?, completionHandler: ObjCBlock?) {
        let flags = WebsiteDataTypes.flags(of: types)
        let names = Set(records?.as(NSArray.self)?.elements.compactMap { $0.as(WKWebsiteDataRecord.self)?.name } ?? [])
        Dispatch.onMain {
            WebsiteData.remove(flags, from: names) { if let completionHandler { Blocks.call(completionHandler) } }
        }
    }

    /// WPE counts the time back from now: a date in the future, or none,
    /// takes in nothing or everything.
    @ObjCMethod("removeDataOfTypes:modifiedSince:completionHandler:")
    func removeData(ofTypes types: NSObject?, modifiedSince date: NSObject?, completionHandler: ObjCBlock?) {
        let flags = WebsiteDataTypes.flags(of: types)
        let age = date.map { Clock.absolute - $0.sendTimeIntervalSinceReferenceDate() }
        Dispatch.onMain {
            WebsiteData.clear(flags, newerThan: age) { if let completionHandler { Blocks.call(completionHandler) } }
        }
    }
}

#if os(Android)
/// Android's web views keep their own data.
enum WebsiteData {
    static func fetch(_ types: UInt32, _ done: @escaping ([(name: String, types: UInt32)]) -> Void) { done([]) }
    static func remove(_ types: UInt32, from names: Set<String>, _ done: @escaping () -> Void) { done() }
    static func clear(_ types: UInt32, newerThan age: Double?, _ done: @escaping () -> Void) { done() }
}
#else
/// WPE's website data manager, on the main queue.
enum WebsiteData {
    typealias Pointer = UnsafeMutableRawPointer
    private typealias Ready = @convention(c) (Pointer?, Pointer, Pointer?) -> Void

    /// GList's first words.
    private struct Node {
        var data: Pointer?
        var next: UnsafeMutablePointer<Node>?
    }

    private struct Functions {
        let manager: Pointer
        let fetch: @convention(c) (Pointer, UInt32, Pointer?, Ready, Pointer?) -> Void
        let fetchFinish: @convention(c) (Pointer, Pointer, UnsafeMutablePointer<Pointer?>?) -> Pointer?
        let remove: @convention(c) (Pointer, UInt32, Pointer?, Pointer?, Ready, Pointer?) -> Void
        let removeFinish: @convention(c) (Pointer, Pointer, UnsafeMutablePointer<Pointer?>?) -> Int32
        let clear: @convention(c) (Pointer, UInt32, Int64, Pointer?, Ready, Pointer?) -> Void
        let clearFinish: @convention(c) (Pointer, Pointer, UnsafeMutablePointer<Pointer?>?) -> Int32
        let name: @convention(c) (Pointer) -> UnsafePointer<CChar>?
        let types: @convention(c) (Pointer) -> UInt32
        let unref: @convention(c) (Pointer) -> Void
        let listPrepend: @convention(c) (Pointer?, Pointer?) -> Pointer?
        let listFree: @convention(c) (Pointer?) -> Void

        init?() {
            guard WPE.shared != nil, let webkit = dlopen("libWPEWebKit-2.0.so.1", RTLD_NOW | RTLD_LOCAL),
                  let glib = dlopen("libglib-2.0.so.0", RTLD_NOW | RTLD_LOCAL),
                  let session = dlsym(webkit, "webkit_network_session_get_default"),
                  let managerOf = dlsym(webkit, "webkit_network_session_get_website_data_manager"),
                  let fetch = dlsym(webkit, "webkit_website_data_manager_fetch"),
                  let fetchFinish = dlsym(webkit, "webkit_website_data_manager_fetch_finish"),
                  let remove = dlsym(webkit, "webkit_website_data_manager_remove"),
                  let removeFinish = dlsym(webkit, "webkit_website_data_manager_remove_finish"),
                  let clear = dlsym(webkit, "webkit_website_data_manager_clear"),
                  let clearFinish = dlsym(webkit, "webkit_website_data_manager_clear_finish"),
                  let name = dlsym(webkit, "webkit_website_data_get_name"),
                  let types = dlsym(webkit, "webkit_website_data_get_types"),
                  let unref = dlsym(webkit, "webkit_website_data_unref"),
                  let prepend = dlsym(glib, "g_list_prepend"), let free = dlsym(glib, "g_list_free") else { return nil }
            let getSession = unsafeBitCast(session, to: (@convention(c) () -> Pointer?).self)
            let getManager = unsafeBitCast(managerOf, to: (@convention(c) (Pointer) -> Pointer?).self)
            guard let manager = getSession().flatMap({ getManager($0) }) else { return nil }
            self.manager = manager
            self.fetch = unsafeBitCast(fetch, to: (@convention(c) (Pointer, UInt32, Pointer?, Ready, Pointer?) -> Void).self)
            self.fetchFinish = unsafeBitCast(fetchFinish, to: (@convention(c) (Pointer, Pointer, UnsafeMutablePointer<Pointer?>?) -> Pointer?).self)
            self.remove = unsafeBitCast(remove, to: (@convention(c) (Pointer, UInt32, Pointer?, Pointer?, Ready, Pointer?) -> Void).self)
            self.removeFinish = unsafeBitCast(removeFinish, to: (@convention(c) (Pointer, Pointer, UnsafeMutablePointer<Pointer?>?) -> Int32).self)
            self.clear = unsafeBitCast(clear, to: (@convention(c) (Pointer, UInt32, Int64, Pointer?, Ready, Pointer?) -> Void).self)
            self.clearFinish = unsafeBitCast(clearFinish, to: (@convention(c) (Pointer, Pointer, UnsafeMutablePointer<Pointer?>?) -> Int32).self)
            self.name = unsafeBitCast(name, to: (@convention(c) (Pointer) -> UnsafePointer<CChar>?).self)
            self.types = unsafeBitCast(types, to: (@convention(c) (Pointer) -> UInt32).self)
            self.unref = unsafeBitCast(unref, to: (@convention(c) (Pointer) -> Void).self)
            listPrepend = unsafeBitCast(prepend, to: (@convention(c) (Pointer?, Pointer?) -> Pointer?).self)
            listFree = unsafeBitCast(free, to: (@convention(c) (Pointer?) -> Void).self)
        }
    }

    nonisolated(unsafe) private static let functions = Functions()

    /// What to do with an operation's GAsyncResult.
    private final class Operation {
        let finish: (Pointer) -> Void
        init(_ finish: @escaping (Pointer) -> Void) { self.finish = finish }
    }

    private static let ready: Ready = { _, result, context in
        WebPage.endWork()
        guard let context else { return }
        Unmanaged<Operation>.fromOpaque(context).takeRetainedValue().finish(result)
    }

    private static func begin(_ finish: @escaping (Pointer) -> Void) -> Pointer {
        WebPage.beginWork()
        return Unmanaged.passRetained(Operation(finish)).toOpaque()
    }

    private static func report(_ operation: String, _ error: Pointer?) {
        guard let error, let wpe = WPE.shared else { return }
        WPE.log("website data: \(operation): \(wpe.error(error).message)")
        wpe.errorFree(error)
    }

    /// The sites' WebKitWebsiteData, each +1.
    private static func list(_ functions: Functions, _ types: UInt32, _ done: @escaping ([Pointer]) -> Void) {
        functions.fetch(functions.manager, types, nil, ready, begin { result in
            var error: Pointer?
            let list = functions.fetchFinish(functions.manager, result, &error)
            report("fetch", error)
            var sites: [Pointer] = []
            var node = list?.assumingMemoryBound(to: Node.self)
            while let current = node {
                if let data = current.pointee.data { sites.append(data) }
                node = current.pointee.next
            }
            functions.listFree(list)
            done(sites)
        })
    }

    private static func name(_ functions: Functions, _ site: Pointer) -> String {
        functions.name(site).map { String(cString: $0) } ?? ""
    }

    static func fetch(_ types: UInt32, _ done: @escaping ([(name: String, types: UInt32)]) -> Void) {
        guard types != 0, let functions else { return done([]) }
        list(functions, types) { sites in
            let found = sites.map { (name: name(functions, $0), types: functions.types($0)) }
            sites.forEach(functions.unref)
            done(found)
        }
    }

    static func remove(_ types: UInt32, from names: Set<String>, _ done: @escaping () -> Void) {
        guard types != 0, !names.isEmpty, let functions else { return done() }
        list(functions, types) { sites in
            let chosen = sites.filter { names.contains(name(functions, $0)) }
            guard !chosen.isEmpty else {
                sites.forEach(functions.unref)
                return done()
            }
            let list = chosen.reduce(nil as Pointer?) { functions.listPrepend($0, $1) }
            functions.remove(functions.manager, types, list, nil, ready, begin { result in
                var error: Pointer?
                _ = functions.removeFinish(functions.manager, result, &error)
                report("remove", error)
                functions.listFree(list)
                sites.forEach(functions.unref)
                done()
            })
        }
    }

    /// Removes what changed in the last `age` seconds; everything with none.
    static func clear(_ types: UInt32, newerThan age: Double?, _ done: @escaping () -> Void) {
        guard types != 0, age.map({ $0 > 0 }) ?? true, let functions else { return done() }
        // GTimeSpan's microseconds, 0 for all time, which over a century is.
        let span = age.map { $0 < 3_000_000_000 ? max(1, Int64($0 * 1_000_000)) : 0 } ?? 0
        functions.clear(functions.manager, types, span, nil, ready, begin { result in
            var error: Pointer?
            _ = functions.clearFinish(functions.manager, result, &error)
            report("clear", error)
            done()
        })
    }
}
#endif

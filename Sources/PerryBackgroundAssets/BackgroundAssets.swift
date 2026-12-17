import Glibc
import PerryObjCInterop

// BackgroundAssets for an app with no asset packs: the manager has none to
// list, find or download, and a download scheduled with the download manager
// is never started. Every completion handler is called once, before the
// message that took it returns.

@ObjCConstants
enum BackgroundAssetsConstants {
    static let BAErrorDomain = "BAErrorDomain"
    static let BAManagedErrorDomain = "BAManagedErrorDomain"
}

@ObjCWrapper("NSError")
class NSError: NSObject {
    @ObjCClassMethod("errorWithDomain:code:userInfo:") static func make(domain: String, code: Int, userInfo: NSObject?) -> NSError
}

extension NSObject {
    @ObjCMethod("new") func newInstance() -> NSObject
}

private func empty(_ name: String) -> NSObject { NSObject(ObjCClass(named: name).pointer).newInstance() }

/// BAManagedErrorCodeAssetPackNotFound.
private func notFound() -> NSError {
    NSError.make(domain: BackgroundAssetsConstants.BAManagedErrorDomain, code: 0, userInfo: nil)
}

private typealias Handler1 = @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> Void
private typealias Handler2 = @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> Void

/// Calls a handler that takes one object (an NSError, or an NSArray).
private func call(_ block: ObjCBlock?, _ first: NSObject?) {
    guard let block else { return }
    block.function(as: Handler1.self)(block.object, first?.objcObject)
}

/// Calls a handler that takes an object and an NSError.
private func call(_ block: ObjCBlock?, _ first: NSObject?, _ error: NSObject?) {
    guard let block else { return }
    block.function(as: Handler2.self)(block.object, first?.objcObject, error?.objcObject)
}

@ObjCClass("BAAssetPack")
open class BAAssetPack: NSObject {
    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCMethod("identifier") func identifier() -> String { "" }
    @ObjCMethod("downloadSize") func downloadSize() -> Int { 0 }
    @ObjCMethod("version") func version() -> Int { 0 }
    @ObjCMethod("language") func language() -> String? { nil }
    @ObjCMethod("userInfo") func userInfo() -> NSObject? { nil }
    @ObjCMethod("copyWithZone:") func copy(zone: UnsafeMutableRawPointer?) -> NSObject { self }
}

@ObjCClass("BAAssetPackManifest")
open class BAAssetPackManifest: NSObject {
    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCMethod("assetPacks") func assetPacks() -> NSObject { empty("NSSet") }
    @ObjCMethod("localizedAssetPacks") func localizedAssetPacks() -> NSObject { empty("NSSet") }
    @ObjCMethod("availableLanguages") func availableLanguages() -> NSObject { empty("NSArray") }
    @ObjCMethod("primaryLanguage") func primaryLanguage() -> String? { nil }
    @ObjCMethod("resolvedLanguage") func resolvedLanguage() -> String? { nil }
    @ObjCMethod("assetPackWithIdentifier:") func assetPack(identifier: String?) -> BAAssetPack? { nil }
    @ObjCMethod("localizedAssetPacksForLanguage:") func localizedAssetPacks(language: String?) -> NSObject { empty("NSSet") }
    @ObjCMethod("copyWithZone:") func copy(zone: UnsafeMutableRawPointer?) -> NSObject { self }
}

@ObjCClass("BAAssetPackManager")
open class BAAssetPackManager: NSObject {
    nonisolated(unsafe) static var shared = BAAssetPackManager()
    var language: String?

    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCClassMethod("sharedManager") static func sharedManager() -> BAAssetPackManager { shared }

    @ObjCMethod("delegate") func delegate() -> NSObject? { nil }
    @ObjCMethod("setDelegate:") func setDelegate(_ value: NSObject?) {}
    @ObjCMethod("resolvedLanguage") func resolvedLanguage() -> String? { language }
    @ObjCMethod("setResolvedLanguage:") func setResolvedLanguage(_ value: String?) { language = value }

    /// An empty manifest.
    @ObjCMethod("getManifestWithCompletionHandler:")
    func manifest(completionHandler: ObjCBlock?) { call(completionHandler, BAAssetPackManifest(), nil) }

    @ObjCMethod("getAllAssetPacksWithCompletionHandler:")
    func allAssetPacks(completionHandler: ObjCBlock?) { call(completionHandler, empty("NSSet"), nil) }

    @ObjCMethod("getAssetPackWithIdentifier:completionHandler:")
    func assetPack(identifier: String?, completionHandler: ObjCBlock?) { call(completionHandler, nil, notFound()) }

    /// No status bit is set for a pack that is not there.
    @ObjCMethod("getLocalStatusOfAssetPackWithIdentifier:completionHandler:")
    func localStatus(identifier: String?, completionHandler: ObjCBlock?) {
        guard let block = completionHandler else { return }
        block.function(as: (@convention(c) (UnsafeMutableRawPointer?, UInt) -> Void).self)(block.object, 0)
    }

    @ObjCMethod("getStatusOfAssetPackWithIdentifier:completionHandler:")
    func status(identifier: String?, completionHandler: ObjCBlock?) {
        guard let block = completionHandler else { return }
        block.function(as: (@convention(c) (UnsafeMutableRawPointer?, UInt, UnsafeMutableRawPointer?) -> Void).self)(
            block.object, 0, notFound().objcObject)
    }

    @ObjCMethod("getStatusRelativeToAssetPack:completionHandler:")
    func status(relativeTo pack: NSObject?, completionHandler: ObjCBlock?) {
        guard let block = completionHandler else { return }
        block.function(as: (@convention(c) (UnsafeMutableRawPointer?, UInt, UnsafeMutableRawPointer?) -> Void).self)(
            block.object, 0, notFound().objcObject)
    }

    @ObjCMethod("assetPackIsAvailableLocallyWithIdentifier:") func isAvailableLocally(identifier: String?) -> Bool { false }

    @ObjCMethod("getLocallyAvailableLanguagesWithCompletionHandler:")
    func localLanguages(completionHandler: ObjCBlock?) { call(completionHandler, empty("NSArray")) }

    @ObjCMethod("reconcilePreferredLanguagesWithCompletionHandler:")
    func reconcileLanguages(completionHandler: ObjCBlock?) { call(completionHandler, nil) }

    @ObjCMethod("ensureLocalAvailabilityOfAssetPack:completionHandler:")
    func ensureLocalAvailability(pack: NSObject?, completionHandler: ObjCBlock?) { call(completionHandler, notFound()) }

    @ObjCMethod("ensureLocalAvailabilityOfAssetPacks:completionHandler:")
    func ensureLocalAvailability(packs: NSObject?, completionHandler: ObjCBlock?) { call(completionHandler, notFound()) }

    /// Nothing is updating or removed.
    @ObjCMethod("checkForUpdatesWithCompletionHandler:")
    func checkForUpdates(completionHandler: ObjCBlock?) {
        guard let block = completionHandler else { return }
        block.function(as: (@convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> Void).self)(
            block.object, empty("NSSet").objcObject, empty("NSSet").objcObject, nil)
    }

    @ObjCMethod("removeAssetPackWithIdentifier:completionHandler:")
    func remove(identifier: String?, completionHandler: ObjCBlock?) { call(completionHandler, nil) }

    @ObjCMethod("URLForPath:") func url(path: String?) -> NSObject? { nil }
    @ObjCMethod("URLForPath:asLocalizedForLanguage:") func url(path: String?, language: String?) -> NSObject? { nil }
}

@ObjCClass("BADownload")
open class BADownload: NSObject {
    var name = ""
    var important = false
    var rank = 0

    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCMethod("identifier") func identifier() -> String { name }
    @ObjCMethod("uniqueIdentifier") func uniqueIdentifier() -> String { name }
    @ObjCMethod("isEssential") func isEssential() -> Bool { important }
    @ObjCMethod("priority") func priority() -> Int { rank }
    /// BADownloadStateCreated.
    @ObjCMethod("state") func state() -> Int { 0 }
    @ObjCMethod("copyAsNonEssential") func copyAsNonEssential() -> BADownload {
        let copy = type(of: self).init()
        copy.name = name
        copy.rank = rank
        return copy
    }
    @ObjCMethod("copyWithZone:") func copy(zone: UnsafeMutableRawPointer?) -> NSObject { self }
}

@ObjCClass("BAURLDownload")
open class BAURLDownload: BADownload {
    @ObjCMethod("initWithIdentifier:request:essential:fileSize:applicationGroupIdentifier:priority:")
    func initialize(identifier: String?, request: NSObject?, essential: Bool, fileSize: Int, group: String?, priority: Int) -> Self {
        name = identifier ?? ""
        important = essential
        rank = priority
        return self
    }

    @ObjCMethod("initWithIdentifier:request:fileSize:applicationGroupIdentifier:")
    func initialize(identifier: String?, request: NSObject?, fileSize: Int, group: String?) -> Self {
        name = identifier ?? ""
        return self
    }
}

@ObjCClass("BADownloadManager")
open class BADownloadManager: NSObject {
    nonisolated(unsafe) static var shared = BADownloadManager()

    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCClassMethod("sharedManager") static func sharedManager() -> BADownloadManager { shared }

    @ObjCMethod("delegate") func delegate() -> NSObject? { nil }
    @ObjCMethod("setDelegate:") func setDelegate(_ value: NSObject?) {}

    @ObjCMethod("fetchCurrentDownloadsWithCompletionHandler:")
    func fetchCurrentDownloads(completionHandler: ObjCBlock?) { call(completionHandler, empty("NSArray"), nil) }

    @ObjCMethod("fetchCurrentDownloads:")
    func fetchCurrentDownloads(error: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> NSObject {
        error?.pointee = nil
        return empty("NSArray")
    }

    /// A download is declined: there is no network to run it on.
    @ObjCMethod("scheduleDownload:") func schedule(download: NSObject?) -> Bool { false }
    @ObjCMethod("startForegroundDownload:") func startForeground(download: NSObject?) -> Bool { false }
    @ObjCMethod("cancelDownload:") func cancel(download: NSObject?) -> Bool { false }
}

/// What a downloader extension may still download: no allowance is known.
@ObjCClass("BAAppExtensionInfo")
open class BAAppExtensionInfo: NSObject {
    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCMethod("restrictedDownloadSizeRemaining") func restrictedDownloadSizeRemaining() -> NSObject? { nil }
    @ObjCMethod("restrictedEssentialDownloadSizeRemaining") func restrictedEssentialDownloadSizeRemaining() -> NSObject? { nil }
}

@ObjCProtocol("BADownloadManagerDelegate")
protocol BADownloadManagerDelegate {
    @ObjCOptional("downloadDidBegin:") func downloadDidBegin(_ download: BADownload)
    @ObjCOptional("downloadDidPause:") func downloadDidPause(_ download: BADownload)
    @ObjCOptional("download:failedWithError:") func download(_ download: BADownload, failedWithError error: NSError)
    @ObjCOptional("download:finishedWithFileURL:") func download(_ download: BADownload, finishedWithFileURL url: NSObject)
}

@ObjCProtocol("BAManagedAssetPackDownloadDelegate")
protocol BAManagedAssetPackDownloadDelegate {
    @ObjCOptional("downloadOfAssetPackBegan:") func downloadOfAssetPackBegan(_ assetPack: BAAssetPack)
    @ObjCOptional("downloadOfAssetPackPaused:") func downloadOfAssetPackPaused(_ assetPack: BAAssetPack)
    @ObjCOptional("downloadOfAssetPackFinished:") func downloadOfAssetPackFinished(_ assetPack: BAAssetPack)
}

@ObjCProtocol("BADownloaderExtension")
protocol BADownloaderExtension {
    @ObjCOptional("extensionWillTerminate") func extensionWillTerminate()
}

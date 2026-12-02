import PerryObjCInterop

// ICDeviceBrowser: the cameras libgphoto2 detects, polled each second while
// a browser browses. Starting tells the delegate the local devices were
// enumerated, then of each device, on the main queue; a camera that
// appears or goes later is told as it does. A browser keeps the devices it
// has told of after it stops, as macOS's does.

@ObjCClass("ICDeviceBrowser")
open class ICDeviceBrowser: NSObject {
    var delegate: NSObject?
    /// ICDeviceTypeMaskCamera | ICDeviceLocationTypeMaskLocal, the default.
    var mask: UInt = 0x101
    var browsing = false
    var known: [ICCameraDevice] = []

    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCMethod("delegate") func browserDelegate() -> NSObject? { delegate }
    @ObjCMethod("setDelegate:") func setBrowserDelegate(_ value: NSObject?) { delegate = value }
    @ObjCMethod("isBrowsing") func isBrowsing() -> Bool { Cameras.lock.withLock { browsing } }
    @ObjCMethod("browsedDeviceTypeMask") func browsedDeviceTypeMask() -> UInt { mask }
    @ObjCMethod("setBrowsedDeviceTypeMask:") func setBrowsedDeviceTypeMask(_ value: UInt) { mask = value }
    @ObjCMethod("devices") func devices() -> NSObject { NSMutableArray.of(Cameras.lock.withLock { known }) }
    @ObjCMethod("preferredDevice") func preferredDevice() -> NSObject? { nil }

    @ObjCMethod("start")
    func start() {
        guard Cameras.start(self) else { return }
        let browser = Unchecked(self)
        Dispatch.onMain {
            Delegates.send(browser.value.delegate, "deviceBrowserDidEnumerateLocalDevices:", Delegates.word(browser.value))
            browser.value.announce(added: Cameras.attached, removed: [])
        }
    }

    @ObjCMethod("stop") func stop() { Cameras.stop(self) }

    /// Tells the delegate of devices that came and went, of those the browser wants.
    func announce(added: [ICCameraDevice], removed: [ICCameraDevice]) {
        guard mask & 1 != 0 else { return }
        let fresh = added.filter { device in !Cameras.lock.withLock { known.contains { $0 === device } } }
        Cameras.lock.withLock { known.append(contentsOf: fresh) }
        for (index, device) in fresh.enumerated() {
            Delegates.send(delegate, "deviceBrowser:didAddDevice:moreComing:", Delegates.word(self), Delegates.word(device), Delegates.word(index < fresh.count - 1))
        }
        let gone = removed.filter { device in Cameras.lock.withLock { known.contains { $0 === device } } }
        Cameras.lock.withLock { known.removeAll { device in gone.contains { $0 === device } } }
        for (index, device) in gone.enumerated() {
            Delegates.send(delegate, "deviceBrowser:didRemoveDevice:moreGoing:", Delegates.word(self), Delegates.word(device), Delegates.word(index < gone.count - 1))
        }
    }
}

/// The cameras attached, which the browsers browsing share.
enum Cameras {
    static let lock = Lock()
    nonisolated(unsafe) private static var devices: [String: ICCameraDevice] = [:]
    nonisolated(unsafe) private static var browsers: [ICDeviceBrowser] = []

    static var attached: [ICCameraDevice] { lock.withLock { Array(devices.values) } }

    /// Whether the browser began, and wasn't already browsing.
    static func start(_ browser: ICDeviceBrowser) -> Bool {
        let began = lock.withLock { () -> Bool in
            guard !browser.browsing else { return false }
            browser.browsing = true
            browsers.append(browser)
            return true
        }
        guard began else { return false }
        Worker.shared.poll = { poll() }
        Worker.shared.setPolling(true)
        return true
    }

    static func stop(_ browser: ICDeviceBrowser) {
        let last = lock.withLock { () -> Bool in
            guard browser.browsing else { return false }
            browser.browsing = false
            browsers.removeAll { $0 === browser }
            return browsers.isEmpty
        }
        if last { Worker.shared.setPolling(false) }
    }

    /// On the worker: asks libgphoto2 what is attached.
    private static func poll() {
        guard let found = GPhoto.detect() else { return }
        Dispatch.onMain { reconcile(found) }
    }

    /// On the main queue: the devices of the cameras found, and the browsers told of the difference.
    private static func reconcile(_ found: [GPhoto.Camera]) {
        let (added, removed, watching) = lock.withLock { () -> ([ICCameraDevice], [ICCameraDevice], [ICDeviceBrowser]) in
            let keys = Set(found.map(\.key))
            var added: [ICCameraDevice] = [], removed: [ICCameraDevice] = []
            for camera in found where devices[camera.key] == nil {
                let device = ICCameraDevice.make(camera)
                devices[camera.key] = device
                added.append(device)
            }
            for (key, device) in devices where !keys.contains(key) {
                devices[key] = nil
                removed.append(device)
            }
            return (added, removed, browsers)
        }
        guard !added.isEmpty || !removed.isEmpty else { return }
        cameraTrace("\(added.count) cameras added, \(removed.count) removed")
        for browser in watching { browser.announce(added: added, removed: removed) }
        removed.forEach { $0.gone() }
    }
}

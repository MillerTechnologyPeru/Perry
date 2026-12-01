import CPerryGPhoto
import Glibc
import PerryObjCInterop

// ICDevice and ICCameraDevice: a camera libgphoto2 detected. It is a camera
// of the local machine, over USB, or a mass storage one. Its session opens
// the camera on libgphoto2's thread and lists its folders and files; the
// delegate hears of it on the main queue, in the order macOS gives: the
// session opened, the items added, the device ready, and ready with its
// complete catalog. A session closes the same way, and the camera's
// contents are gone after it.

extension NSObject {
    var stringValue: String { String(objCArgument: objcObject) }
}

@ObjCClass("ICDevice")
open class ICDevice: NSObject {
    var delegate: NSObject?
    var camera = GPhoto.Camera(model: "", port: "")
    private var userDataStore: NSMutableDictionary?

    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCMethod("delegate") func deviceDelegate() -> NSObject? { delegate }
    @ObjCMethod("setDelegate:") func setDeviceDelegate(_ value: NSObject?) { delegate = value }

    /// ICDeviceTypeCamera, local: ICDeviceTypeCamera | ICDeviceLocationTypeLocal.
    @ObjCMethod("type") func deviceType() -> UInt { 0x101 }
    @ObjCMethod("capabilities")
    func capabilities() -> NSObject { NSMutableArray.of([.string("ICDeviceCanEjectOrDisconnect")]) }
    @ObjCMethod("name") func name() -> String? { camera.model.isEmpty ? nil : camera.model }
    @ObjCMethod("productKind") func productKind() -> String? { "Camera" }
    @ObjCMethod("icon") func icon() -> UnsafeMutableRawPointer? { nil }
    @ObjCMethod("systemSymbolName") func systemSymbolName() -> String? { camera.model.isEmpty ? nil : camera.isStorage ? "sdcard" : "camera" }
    @ObjCMethod("transportType")
    func transportType() -> String? { camera.model.isEmpty ? nil : camera.isStorage ? "ICTransportTypeMassStorage" : "ICTransportTypeUSB" }
    @ObjCMethod("locationDescription")
    func locationDescription() -> String? {
        camera.model.isEmpty ? nil : camera.isStorage ? "ICDeviceLocationDescriptionMassStorage" : "ICDeviceLocationDescriptionUSB"
    }
    @ObjCMethod("UUIDString") func uuidString() -> String? { camera.model.isEmpty ? nil : ICDevice.uuid(camera.key) }
    @ObjCMethod("persistentIDString") func persistentIDString() -> String? { uuidString() }
    @ObjCMethod("modulePath") func modulePath() -> String? { nil }
    @ObjCMethod("moduleVersion") func moduleVersion() -> String? { nil }
    @ObjCMethod("serialNumberString") func serialNumberString() -> String? { nil }
    @ObjCMethod("isRemote") func isRemote() -> Bool { false }
    @ObjCMethod("usbVendorID") func usbVendorID() -> Int32 { camera.vendor }
    @ObjCMethod("usbProductID") func usbProductID() -> Int32 { camera.product }

    /// The USB bus and device number of "usb:001,004", as the high bytes of a location.
    @ObjCMethod("usbLocationID")
    func usbLocationID() -> Int32 {
        guard camera.port.hasPrefix("usb:") else { return 0 }
        let numbers = camera.port.dropFirst(4).split(separator: ",").compactMap { Int32($0) }
        return numbers.count == 2 ? numbers[0] << 24 | numbers[1] << 16 : 0
    }

    @ObjCMethod("userData")
    func userData() -> NSObject {
        if userDataStore == nil { userDataStore = NSMutableDictionary.empty() }
        return userDataStore!
    }

    /// A version 5 UUID of the seed, as a camera keeps its identifier while it is attached.
    static func uuid(_ seed: String) -> String {
        func hash(_ basis: UInt64) -> UInt64 {
            var value = basis
            for byte in seed.utf8 { value = (value ^ UInt64(byte)) &* 0x100_0000_01B3 }
            return value
        }
        var bytes = withUnsafeBytes(of: hash(0xCBF2_9CE4_8422_2325).bigEndian) { Array($0) }
            + withUnsafeBytes(of: hash(0x8422_2325_CBF2_9CE4).bigEndian) { Array($0) }
        bytes[6] = bytes[6] & 0x0F | 0x50
        bytes[8] = bytes[8] & 0x3F | 0x80
        let digits = bytes.map { String($0, radix: 16, uppercase: true) }.map { $0.count == 1 ? "0" + $0 : $0 }
        return [digits[0..<4], digits[4..<6], digits[6..<8], digits[8..<10], digits[10..<16]].map { $0.joined() }.joined(separator: "-")
    }
}

@ObjCClass("ICCameraDevice")
open class ICCameraDevice: ICDevice {
    private let lock = Lock()
    private var isOpen = false
    private var isOpening = false
    /// Bumped when a session closes, so what a session's work finds when it
    /// is done is dropped.
    private var generation = 0
    /// The opened camera: the worker's alone.
    private var handle: OpaquePointer?
    private var topLevel: [ICCameraItem] = []
    private var media: [ICCameraFile] = []
    private var catalogPercent: UInt = 0

    @ObjCMethod("init")
    public required override init() { super.init() }

    static func make(_ camera: GPhoto.Camera) -> ICCameraDevice {
        let device = ICCameraDevice()
        device.camera = camera
        return device
    }

    // MARK: What it is

    @ObjCMethod("hasOpenSession") func hasOpenSession() -> Bool { lock.withLock { isOpen } }
    @ObjCMethod("contents") func contents() -> NSObject { NSMutableArray.of(lock.withLock { topLevel }) }
    @ObjCMethod("mediaFiles") func mediaFiles() -> NSObject { NSMutableArray.of(lock.withLock { media }) }
    @ObjCMethod("contentCatalogPercentCompleted") func contentCatalogPercentCompleted() -> UInt { lock.withLock { catalogPercent } }
    @ObjCMethod("isEjectable") func isEjectable() -> Bool { !camera.model.isEmpty }
    @ObjCMethod("isLocked") func isLocked() -> Bool { false }
    @ObjCMethod("isAccessRestrictedAppleDevice") func isAccessRestrictedAppleDevice() -> Bool { false }
    @ObjCMethod("iCloudPhotosEnabled") func iCloudPhotosEnabled() -> Bool { false }
    @ObjCMethod("mountPoint") func mountPoint() -> String? { nil }
    @ObjCMethod("batteryLevelAvailable") func batteryLevelAvailable() -> Bool { false }
    @ObjCMethod("batteryLevel") func batteryLevel() -> UInt { 0 }
    @ObjCMethod("tetheredCaptureEnabled") func tetheredCaptureEnabled() -> Bool { false }

    // MARK: Sessions

    @ObjCMethod("requestOpenSession") func requestOpenSession() { open() }
    @ObjCMethod("requestOpenSessionWithOptions:") func requestOpenSession(options: NSObject?) { open() }
    @ObjCMethod("requestCloseSession") func requestCloseSession() { close(ejecting: false) }
    @ObjCMethod("requestCloseSessionWithOptions:") func requestCloseSession(options: NSObject?) { close(ejecting: false) }
    @ObjCMethod("requestEject") func requestEject() { close(ejecting: true) }
    @ObjCMethod("requestEjectOrDisconnect") func requestEjectOrDisconnect() { close(ejecting: true) }

    private func open() {
        let session = lock.withLock { () -> Int? in
            guard !isOpen, !isOpening, !camera.model.isEmpty else { return nil }
            isOpening = true
            return generation
        }
        guard let session else { return }
        let device = Unchecked(self), camera = camera
        Worker.shared.async {
            let (handle, error) = GPhoto.open(camera)
            guard let handle else {
                Dispatch.onMain { device.value.openFailed(session, error) }
                return
            }
            device.value.handle = handle
            Dispatch.onMain { device.value.opened(session) }
            let walked = GPhoto.walk(handle)
            Dispatch.onMain { device.value.cataloged(session, walked.items) }
        }
    }

    private func current(_ session: Int) -> Bool { lock.withLock { generation == session } }

    private func openFailed(_ session: Int, _ error: Int32) {
        guard current(session) else { return }
        lock.withLock { isOpening = false }
        Delegates.send(delegate, "device:didOpenSessionWithError:", Delegates.word(self), Delegates.word(ICError.make(ICError.failedToOpenSession)))
    }

    private func opened(_ session: Int) {
        guard current(session) else { return }
        lock.withLock {
            isOpening = false
            isOpen = true
        }
        Delegates.send(delegate, "device:didOpenSessionWithError:", Delegates.word(self), 0)
    }

    /// The camera's items arrive: its files are listed, the delegate hears
    /// of them and that the device is ready.
    private func cataloged(_ session: Int, _ items: [GPhoto.Item]) {
        guard current(session) else { return }
        var folders: [String: ICCameraFolder] = [:]
        var top: [ICCameraItem] = [], all: [ICCameraItem] = [], files: [ICCameraFile] = []
        for item in items {
            let object: ICCameraItem
            if item.isFolder {
                let folder = ICCameraFolder()
                folders[(item.folder == "/" ? "" : item.folder) + "/" + item.name] = folder
                object = folder
            } else {
                let file = ICCameraFile()
                file.size = Int64(clamping: item.size)
                object = file
            }
            object.camera = self
            object.itemName = item.name
            object.folderPath = item.folder
            object.modified = item.modified
            object.uniformType = item.isFolder ? "public.folder" : Uniform.identifier(name: item.name, mime: item.mime)
            if let parent = folders[item.folder] {
                object.parent = parent
                parent.children.append(object)
            } else {
                top.append(object)
            }
            all.append(object)
            if let file = object as? ICCameraFile, file.isMedia { files.append(file) }
        }
        lock.withLock {
            topLevel = top
            media = files
            catalogPercent = 100
        }
        if !all.isEmpty { Delegates.send(delegate, "cameraDevice:didAddItems:", Delegates.word(self), Delegates.word(NSMutableArray.of(all))) }
        Delegates.send(delegate, "deviceDidBecomeReady:", Delegates.word(self))
        Delegates.send(delegate, "deviceDidBecomeReadyWithCompleteContentCatalog:", Delegates.word(self))
    }

    /// Ends the session, on the worker, then tells the delegate: the
    /// session is open until it hears.
    private func close(ejecting: Bool) {
        let session = lock.withLock { () -> Int? in
            guard isOpen || isOpening else { return nil }
            generation += 1
            return generation
        }
        guard session != nil else { return }
        let device = Unchecked(self)
        Worker.shared.async {
            if let handle = device.value.handle {
                GPhoto.close(handle)
                device.value.handle = nil
            }
            Dispatch.onMain { device.value.closed(ejecting: ejecting) }
        }
    }

    private func closed(ejecting: Bool) {
        lock.withLock {
            isOpen = false
            isOpening = false
            topLevel = []
            media = []
            catalogPercent = 0
        }
        Delegates.send(delegate, "device:didCloseSessionWithError:", Delegates.word(self), 0)
        if ejecting { Delegates.send(delegate, "device:didEjectWithError:", Delegates.word(self), 0) }
    }

    /// The camera was unplugged: its session ends, and its delegate hears.
    func gone() {
        let wasOpen = lock.withLock { () -> Bool in
            generation += 1
            let was = isOpen || isOpening
            isOpen = false
            isOpening = false
            topLevel = []
            media = []
            return was
        }
        if wasOpen {
            let device = Unchecked(self)
            Worker.shared.async {
                if let handle = device.value.handle {
                    GPhoto.close(handle)
                    device.value.handle = nil
                }
            }
        }
        Delegates.send(delegate, "didRemoveDevice:", Delegates.word(self))
    }

    // MARK: Downloads

    /// Downloads the file to the options' directory, under its own name or
    /// the one asked for, overwriting only if asked; the download delegate's
    /// selector is sent the file, the error, the options with the name the
    /// file was saved as, and the context.
    @ObjCMethod("requestDownloadFile:options:downloadDelegate:didDownloadSelector:contextInfo:")
    func requestDownload(_ file: NSObject?, options: NSObject?, downloadDelegate: NSObject?, didDownloadSelector: ObjCSelector?,
                         contextInfo: UnsafeMutableRawPointer?) {
        guard let file, let item = file.as(ICCameraFile.self), let selector = didDownloadSelector else { return }
        let dictionary = options?.as(NSDictionary.self)
        let directory = dictionary?.object(forKey: "ICDownloadsDirectoryURL")?.as(NSURL.self)?.path()
            ?? getenv("HOME").map { String(cString: $0) + "/Pictures" } ?? "."
        let name = dictionary?.object(forKey: "ICSaveAsFilename")?.stringValue ?? item.itemName ?? "file"
        let overwrite = dictionary?.object(forKey: "ICOverwrite")?.as(NSNumber.self)?.boolValue() ?? false
        let device = Unchecked(self), request = Unchecked((file, options, downloadDelegate)), context = Unchecked(contextInfo)
        let folder = item.folderPath, source = item.itemName ?? ""

        func finish(_ saved: String?, _ code: Int?) {
            let (file, options, delegate) = request.value
            Dispatch.onMain {
                let results = options.map { NSMutableDictionary.copy(of: $0) } ?? NSMutableDictionary.empty()
                if let saved { results.set(.string(saved), forKey: "ICSavedFilename") }
                let error = code.map { Delegates.word(ICError.make($0)) } ?? 0
                Delegates.send(delegate, selector.pointer, [Delegates.word(file), error, Delegates.word(results), UInt(bitPattern: context.value)])
            }
        }

        Worker.shared.async {
            guard let handle = device.value.handle, device.value.lock.withLock({ device.value.isOpen }) else {
                finish(nil, ICError.sessionNotOpened)
                return
            }
            guard let (descriptor, saved) = ICCameraDevice.create(directory, name, overwrite: overwrite) else {
                finish(nil, ICError.downloadPathInvalid)
                return
            }
            let status = GPhoto.download(handle, folder: folder, name: source, to: descriptor)
            Glibc.close(descriptor)
            if status < 0 { unlink(directory + "/" + saved) }
            finish(status < 0 ? nil : saved, status < 0 ? ICError.downloadFailed : nil)
        }
    }

    /// The file made in the directory, open for writing, and its name: the
    /// one asked for if it can be overwritten or is free, else the name with
    /// "_1", "_2" and so on before its extension.
    private static func create(_ directory: String, _ name: String, overwrite: Bool) -> (Int32, String)? {
        mkdir(directory, 0o755)
        let dot = name.lastIndex(of: ".")
        let (stem, ext) = dot.map { (String(name[..<$0]), String(name[$0...])) } ?? (name, "")
        for attempt in 0..<10_000 {
            let candidate = attempt == 0 ? name : "\(stem)_\(attempt)\(ext)"
            let descriptor = Glibc.open(directory + "/" + candidate, O_WRONLY | O_CREAT | (overwrite ? O_TRUNC : O_EXCL), 0o644)
            if descriptor >= 0 { return (descriptor, candidate) }
            if errno != EEXIST { return nil }
        }
        return nil
    }
}

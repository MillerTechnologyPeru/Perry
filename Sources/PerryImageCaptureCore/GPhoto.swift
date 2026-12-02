import CPerryGPhoto
import Glibc

// libgphoto2, through CPerryGPhoto: the cameras it detects, and a camera
// opened for walking its folders and downloading its files. Calls come from
// the worker thread alone.

enum GPhoto {
    /// A camera libgphoto2 finds: its model and port, which together name it.
    struct Camera: Hashable {
        var model: String
        var port: String
        var vendor: Int32 = 0, product: Int32 = 0
        var canCapture = false, canDelete = false, canUpload = false
        var isPTP = false
        var isStorage = false

        var key: String { "\(model)@\(port)" }
    }

    /// A folder or file of a camera: in the folder it is in.
    struct Item {
        var folder: String
        var name: String
        var isFolder: Bool
        var size: UInt64
        var modified: Int64
        var mime: String
    }

    /// The cameras attached, and the directories asked for as cameras; nil
    /// without libgphoto2.
    static func detect() -> [Camera]? {
        var found = [perry_gp_camera](repeating: perry_gp_camera(), count: 64)
        let count = perry_gp_detect(&found, Int32(found.count))
        guard count >= 0 else { return nil }
        // The directories asked for first, and the cameras on other ports: libgphoto2
        // finds a directory it was opened on as a mass storage camera too.
        var cameras: [Camera] = []
        if let directories = getenv("PERRY_ICA_DISK").map({ String(cString: $0) }) {
            for directory in directories.split(separator: ":") where !directory.isEmpty {
                cameras.append(Camera(model: "Directory Browse", port: "disk:\(directory)", canDelete: true, isStorage: true))
            }
        }
        for camera in found.prefix(Int(count)) where !cameras.contains(where: { $0.port == string(camera.port) }) {
            cameras.append(Camera(model: string(camera.model), port: string(camera.port), vendor: camera.usb_vendor, product: camera.usb_product,
                                  canCapture: camera.can_capture != 0, canDelete: camera.can_delete != 0, canUpload: camera.can_upload != 0,
                                  isPTP: camera.is_ptp != 0, isStorage: camera.is_storage != 0))
        }
        return cameras
    }

    /// The camera opened; libgphoto2's error if not.
    static func open(_ camera: Camera) -> (handle: OpaquePointer?, error: Int32) {
        var error: Int32 = 0
        let handle = perry_gp_open(camera.model, camera.port, &error)
        cameraTrace("open \(camera.key): \(handle == nil ? "error \(error)" : "ok")")
        return (handle.map { OpaquePointer($0) }, error)
    }

    static func close(_ handle: OpaquePointer) {
        cameraTrace("close")
        perry_gp_close(UnsafeMutableRawPointer(handle))
    }

    /// Every folder and file of the camera.
    static func walk(_ handle: OpaquePointer) -> (items: [Item], error: Int32) {
        final class Collected { var items: [Item] = [] }
        let collected = Collected()
        let error = perry_gp_walk(UnsafeMutableRawPointer(handle), { context, folder, name, isFolder, size, modified, mime in
            guard let context, let folder, let name else { return }
            Unmanaged<Collected>.fromOpaque(context).takeUnretainedValue().items.append(
                Item(folder: String(cString: folder), name: String(cString: name), isFolder: isFolder != 0, size: size, modified: modified,
                     mime: mime.map { String(cString: $0) } ?? ""))
        }, Unmanaged.passUnretained(collected).toOpaque())
        cameraTrace("walk: \(collected.items.count) items, error \(error)")
        return (collected.items, error)
    }

    /// Writes the file to the descriptor; libgphoto2's error, or 0.
    static func download(_ handle: OpaquePointer, folder: String, name: String, to descriptor: Int32) -> Int32 {
        let error = perry_gp_download(UnsafeMutableRawPointer(handle), folder, name, descriptor)
        cameraTrace("download \(folder)/\(name): error \(error)")
        return error
    }

    private static func string<T>(_ characters: T) -> String {
        withUnsafeBytes(of: characters) { String(cString: $0.bindMemory(to: CChar.self).baseAddress!) }
    }
}

/// The one thread libgphoto2 is called on, which also polls for cameras
/// while a browser browses.
final class Worker: @unchecked Sendable {
    static let shared = Worker()

    private let mutex = UnsafeMutablePointer<pthread_mutex_t>.allocate(capacity: 1)
    private let condition = UnsafeMutablePointer<pthread_cond_t>.allocate(capacity: 1)
    private var jobs: [() -> Void] = []
    private var started = false
    private var polling = false
    /// Run each second while polling, and when polling begins.
    var poll: (() -> Void)?

    private init() {
        pthread_mutex_init(mutex, nil)
        pthread_cond_init(condition, nil)
    }

    func async(_ job: @escaping () -> Void) {
        pthread_mutex_lock(mutex)
        jobs.append(job)
        startIfNeeded()
        pthread_cond_signal(condition)
        pthread_mutex_unlock(mutex)
    }

    /// Whether the poll runs.
    func setPolling(_ on: Bool) {
        pthread_mutex_lock(mutex)
        if on { startIfNeeded() }
        if on, !polling, let poll { jobs.append(poll) }
        polling = on
        pthread_cond_signal(condition)
        pthread_mutex_unlock(mutex)
    }

    private func startIfNeeded() {
        guard !started else { return }
        started = true
        var thread = pthread_t()
        let status = pthread_create(&thread, nil, { context in
            Unmanaged<Worker>.fromOpaque(context!).takeUnretainedValue().run()
            return nil
        }, Unmanaged.passUnretained(self).toOpaque())
        if status == 0 { pthread_detach(thread) } else { cameraTrace("no thread for libgphoto2") }
    }

    private func run() {
        pthread_mutex_lock(mutex)
        while true {
            if !jobs.isEmpty {
                let job = jobs.removeFirst()
                pthread_mutex_unlock(mutex)
                job()
                pthread_mutex_lock(mutex)
            } else if polling {
                var deadline = timespec()
                clock_gettime(CLOCK_REALTIME, &deadline)
                deadline.tv_sec += 1
                if pthread_cond_timedwait(condition, mutex, &deadline) == ETIMEDOUT, polling, jobs.isEmpty, let poll {
                    pthread_mutex_unlock(mutex)
                    poll()
                    pthread_mutex_lock(mutex)
                }
            } else {
                pthread_cond_wait(condition, mutex)
            }
        }
    }
}

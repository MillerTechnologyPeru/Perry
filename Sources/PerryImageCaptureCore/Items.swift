import PerryObjCInterop

// ICCameraItem and its files and folders: what a camera's session lists.
// An item knows the folder of the camera it is in, to be downloaded from;
// of the file metadata libgphoto2 gives, only the size, modification time
// and MIME type are kept, so a file's creation date is its modification
// date. Thumbnails and metadata are not read.

@ObjCClass("ICCameraItem")
open class ICCameraItem: NSObject {
    var camera: ICCameraDevice?
    var parent: ICCameraFolder?
    var itemName: String?
    /// Where in the camera the item is: the folder's path.
    var folderPath = "/"
    var uniformType = "public.data"
    var modified: Int64 = 0
    private var userDataStore: NSMutableDictionary?

    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCMethod("device") func device() -> NSObject? { camera }
    @ObjCMethod("parentFolder") func parentFolder() -> NSObject? { parent }
    @ObjCMethod("name") func name() -> String? { itemName }
    @ObjCMethod("UTI") func uti() -> String? { itemName == nil ? nil : uniformType }
    @ObjCMethod("fileSystemPath") func fileSystemPath() -> String? { nil }
    @ObjCMethod("isLocked") func isLocked() -> Bool { false }
    @ObjCMethod("isRaw") func isRaw() -> Bool { ["public.camera-raw-image", "com.adobe.raw-image"].contains(uniformType) }
    @ObjCMethod("isInTemporaryStore") func isInTemporaryStore() -> Bool { false }
    @ObjCMethod("creationDate") func creationDate() -> NSObject? { date }
    @ObjCMethod("modificationDate") func modificationDate() -> NSObject? { date }
    @ObjCMethod("thumbnail") func thumbnail() -> UnsafeMutableRawPointer? { nil }
    @ObjCMethod("metadata") func metadata() -> NSObject? { nil }
    @ObjCMethod("ptpObjectHandle") func ptpObjectHandle() -> UInt32 { 0 }
    @ObjCMethod("wasAddedAfterContentCatalogCompleted") func addedAfterContentCatalogCompleted() -> Bool { false }
    @ObjCMethod("requestThumbnail") func requestThumbnail() {}
    @ObjCMethod("requestMetadata") func requestMetadata() {}
    @ObjCMethod("flushThumbnailCache") func flushThumbnailCache() {}
    @ObjCMethod("flushMetadataCache") func flushMetadataCache() {}

    @ObjCMethod("userData")
    func userData() -> NSObject {
        if userDataStore == nil { userDataStore = NSMutableDictionary.empty() }
        return userDataStore!
    }

    /// Nil for an item that was never in a camera.
    var date: NSObject? { itemName == nil ? nil : NSDate.make(since1970: Double(modified)) }
}

@ObjCClass("ICCameraFile")
open class ICCameraFile: ICCameraItem {
    var size: Int64 = 0

    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCMethod("fileSize") func fileSize() -> Int64 { size }
    @ObjCMethod("width") func width() -> Int { 0 }
    @ObjCMethod("height") func height() -> Int { 0 }
    @ObjCMethod("originalFilename") func originalFilename() -> String? { itemName }
    @ObjCMethod("createdFilename") func createdFilename() -> String? { nil }
    @ObjCMethod("duration") func duration() -> Double { 0 }
    @ObjCMethod("highFramerate") func highFramerate() -> Bool { false }
    @ObjCMethod("timeLapse") func timeLapse() -> Bool { false }
    @ObjCMethod("firstPicked") func firstPicked() -> Bool { false }
    @ObjCMethod("originatingAssetID") func originatingAssetID() -> String? { nil }
    @ObjCMethod("groupUUID") func groupUUID() -> String? { nil }
    @ObjCMethod("gpsString") func gpsString() -> String? { nil }
    @ObjCMethod("relatedUUID") func relatedUUID() -> String? { nil }
    @ObjCMethod("burstUUID") func burstUUID() -> String? { nil }
    @ObjCMethod("burstFavorite") func burstFavorite() -> Bool { false }
    @ObjCMethod("burstPicked") func burstPicked() -> Bool { false }
    @ObjCMethod("sidecarFiles") func sidecarFiles() -> NSObject? { nil }
    @ObjCMethod("pairedRawImage") func pairedRawImage() -> NSObject? { nil }
    @ObjCMethod("fileCreationDate") func fileCreationDate() -> NSObject? { date }
    @ObjCMethod("fileModificationDate") func fileModificationDate() -> NSObject? { date }
    @ObjCMethod("exifCreationDate") func exifCreationDate() -> NSObject? { nil }
    @ObjCMethod("exifModificationDate") func exifModificationDate() -> NSObject? { nil }
    @ObjCMethod("fingerprint") func fingerprint() -> String? { nil }

    /// Whether the file is an image, a movie or sound: what the camera's
    /// media files are.
    var isMedia: Bool { ["public.image", "public.movie", "public.audio"].contains { Uniform.conforms(uniformType, to: $0) } }
}

@ObjCClass("ICCameraFolder")
open class ICCameraFolder: ICCameraItem {
    var children: [ICCameraItem] = []

    @ObjCMethod("init")
    public required override init() { super.init() }

    @ObjCMethod("contents") func contents() -> NSObject? { NSMutableArray.of(children) }
}

/// The uniform type identifiers a camera's files have, from their names
/// and MIME types.
enum Uniform {
    private static let byExtension: [String: String] = [
        "jpg": "public.jpeg", "jpeg": "public.jpeg", "jpe": "public.jpeg", "png": "public.png", "gif": "com.compuserve.gif",
        "tif": "public.tiff", "tiff": "public.tiff", "heic": "public.heic", "heif": "public.heif", "bmp": "com.microsoft.bmp",
        "dng": "com.adobe.raw-image", "cr2": "public.camera-raw-image", "cr3": "public.camera-raw-image", "crw": "public.camera-raw-image",
        "nef": "public.camera-raw-image", "nrw": "public.camera-raw-image", "arw": "public.camera-raw-image", "orf": "public.camera-raw-image",
        "rw2": "public.camera-raw-image", "raf": "public.camera-raw-image", "pef": "public.camera-raw-image", "srw": "public.camera-raw-image",
        "mov": "com.apple.quicktime-movie", "mp4": "public.mpeg-4", "m4v": "com.apple.m4v-video", "avi": "public.avi",
        "mpg": "public.mpeg", "mpeg": "public.mpeg", "3gp": "public.3gpp", "mts": "public.avchd-mpeg-2-transport-stream",
        "mp3": "public.mp3", "wav": "com.microsoft.waveform-audio", "m4a": "public.mpeg-4-audio", "aac": "public.aac-audio",
        "txt": "public.plain-text", "xml": "public.xml", "thm": "public.jpeg",
    ]

    /// What a type conforms to besides itself, to the media kinds.
    private static let parents: [String: String] = [
        "public.jpeg": "public.image", "public.png": "public.image", "com.compuserve.gif": "public.image", "public.tiff": "public.image",
        "public.heic": "public.image", "public.heif": "public.image", "com.microsoft.bmp": "public.image",
        "public.camera-raw-image": "public.image", "com.adobe.raw-image": "public.camera-raw-image",
        "com.apple.quicktime-movie": "public.movie", "public.mpeg-4": "public.movie", "com.apple.m4v-video": "public.movie",
        "public.avi": "public.movie", "public.mpeg": "public.movie", "public.3gpp": "public.movie",
        "public.avchd-mpeg-2-transport-stream": "public.movie",
        "public.mp3": "public.audio", "com.microsoft.waveform-audio": "public.audio", "public.mpeg-4-audio": "public.audio",
        "public.aac-audio": "public.audio",
    ]

    static func identifier(name: String, mime: String) -> String {
        if let dot = name.lastIndex(of: "."), let type = byExtension[name[name.index(after: dot)...].lowercased()] { return type }
        for (prefix, type) in [("image/", "public.image"), ("video/", "public.movie"), ("audio/", "public.audio")] where mime.hasPrefix(prefix) { return type }
        return "public.data"
    }

    static func conforms(_ type: String, to other: String) -> Bool {
        var current: String? = type
        while let candidate = current {
            if candidate == other { return true }
            current = parents[candidate]
        }
        return false
    }
}

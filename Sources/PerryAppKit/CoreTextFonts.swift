import CPerryGeometry
import Glibc
import PerryCoreTextShared
import PerryObjCInterop

// Core Text's fonts are PerryCoreTextShared's, over AppKitCoreTextHost's
// NSFonts; here are its functions that pass geometry by value, and ATS'
// references to fonts.

// MARK: - Geometry

@DarwinC("_CTFontGetMatrix")
public func CTFontGetMatrix(_ font: UnsafeMutableRawPointer?) -> CGAffineTransform { fontMatrix(font) }

@DarwinC("_CTFontGetBoundingBox")
public func CTFontGetBoundingBox(_ font: UnsafeMutableRawPointer?) -> CGRect { fontBoundingBox(font) }

/// The glyphs' bounding rectangles from their origins; their union.
@DarwinC("_CTFontGetBoundingRectsForGlyphs")
public func CTFontGetBoundingRectsForGlyphs(_ font: UnsafeMutableRawPointer?, _ orientation: UInt32, _ glyphs: UnsafePointer<UInt16>?,
                                            _ rects: UnsafeMutablePointer<CGRect>?, _ count: Int) -> CGRect {
    glyphBounds(font, orientation, glyphs, rects, count)
}

@DarwinC("_CTFontGetOpticalBoundsForGlyphs")
public func CTFontGetOpticalBoundsForGlyphs(_ font: UnsafeMutableRawPointer?, _ glyphs: UnsafePointer<UInt16>?,
                                            _ rects: UnsafeMutablePointer<CGRect>?, _ count: Int, _ options: UInt) -> CGRect {
    opticalBounds(font, glyphs, rects, count)
}

/// The font (+1) to draw the range's characters in.
@DarwinC("_CTFontCreateForString")
public func CTFontCreateForString(_ font: UnsafeMutableRawPointer?, _ string: UnsafeMutableRawPointer?, _ range: PerryCFRange) -> UnsafeMutableRawPointer? {
    fontForString(font, string, location: range.location, length: range.length)
}

@DarwinC("_CTFontCreateForStringWithLanguage")
public func CTFontCreateForStringWithLanguage(_ font: UnsafeMutableRawPointer?, _ string: UnsafeMutableRawPointer?, _ range: PerryCFRange,
                                              _ language: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    fontForString(font, string, location: range.location, length: range.length)
}

/// Pictures in text (Genmoji) aren't drawn here, and take no room.
@DarwinC("_CTFontGetTypographicBoundsForAdaptiveImageProvider")
public func CTFontGetTypographicBoundsForAdaptiveImageProvider(_ font: UnsafeMutableRawPointer?, _ provider: UnsafeMutableRawPointer?) -> CGRect {
    CGRect(origin: CGPoint(x: 0, y: 0), size: CGSize(width: 0, height: 0))
}

@DarwinC("_CTFontDrawImageFromAdaptiveImageProviderAtPoint")
public func CTFontDrawImageFromAdaptiveImageProviderAtPoint(_ font: UnsafeMutableRawPointer?, _ provider: UnsafeMutableRawPointer?, _ point: CGPoint,
                                                            _ context: UnsafeMutableRawPointer?) {}

// MARK: - ATS

/// A recursive mutex.
final class RecursiveLock: @unchecked Sendable {
    private let mutex = UnsafeMutablePointer<pthread_mutex_t>.allocate(capacity: 1)

    init() {
        var attributes = pthread_mutexattr_t()
        pthread_mutexattr_init(&attributes)
        pthread_mutexattr_settype(&attributes, Int32(PTHREAD_MUTEX_RECURSIVE))
        pthread_mutex_init(mutex, &attributes)
        pthread_mutexattr_destroy(&attributes)
    }

    func withLock<T>(_ body: () -> T) -> T {
        pthread_mutex_lock(mutex)
        defer { pthread_mutex_unlock(mutex) }
        return body()
    }
}

#if arch(x86_64) || arch(arm64)
// Keep ATS references stable across changes to the CoreText catalog.
// The Font Manager and CGFontCreateWithPlatformFont use the same IDs.
enum ATSFaces {
    static let lock = RecursiveLock()
    nonisolated(unsafe) static var names: [String] = []

    static func register(_ name: String) -> UInt32 {
        lock.withLock {
            if let index = names.firstIndex(of: name) { return UInt32(index + 1) }
            names.append(name)
            return UInt32(names.count)
        }
    }

    static func name(_ id: UInt32) -> String? {
        lock.withLock { id > 0 && Int(id) <= names.count ? names[Int(id) - 1] : nil }
    }
}

@c(_ATSFontFindFromPostScriptName)
public func ATSFontFindFromPostScriptName(_ name: UnsafeMutableRawPointer?, _ options: UInt32) -> UInt32 {
    guard let name else { return 0 }
    let requested = String(objCArgument: name)
    guard installedFont(requested) == requested else { return 0 }
    return ATSFaces.register(requested)
}

@c(_ATSFontFindFromName)
public func ATSFontFindFromName(_ name: UnsafeMutableRawPointer?, _ options: UInt32) -> UInt32 {
    guard let name, let face = installedFont(String(objCArgument: name)) else { return 0 }
    return ATSFaces.register(face)
}

@c(_FMGetFontFromATSFontRef)
public func FMGetFontFromATSFontRef(_ font: UInt32) -> UInt32 { ATSFaces.name(font) != nil ? font : 0 }

@c(perry_ats_font_postscript_name)
public func atsFontPostScriptName(_ font: UInt32, _ buffer: UnsafeMutablePointer<CChar>?, _ capacity: Int) -> Bool {
    guard let buffer, let name = ATSFaces.name(font), name.utf8.count < capacity else { return false }
    name.withCString { buffer.update(from: $0, count: name.utf8.count + 1) }
    return true
}
#endif

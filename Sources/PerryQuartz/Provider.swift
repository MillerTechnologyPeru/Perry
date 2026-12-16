import Synchronization
import Glibc
import PerryInterface
import PerryObjCInterop

// libPerryQuartz: the provider for the Quartz umbrella framework, whose own
// class is QLPreviewPanel (Quick Look's panel, QuickLookUI on later systems);
// its views, Image Kit's and PDFKit's, are others'. PerryProviderPlugin
// generates the provider's entry points from the module's declarations;
// this file binds libobjc. It starts after AppKit, whose panel the preview
// panel is.

private let libobjc = "/usr/lib/libobjc.A.dylib"

func providerWillStart(_ info: perry_startup_info) -> Bool {
    guard info.version >= 2, let lookup = info.lookup_symbol else { return false }
    guard ObjCRuntime.load({ name in libobjc.withCString { library in name.withCString { lookup(library, $0) } } }) else {
        quartzFatal("Quartz needs libPerryobjc, which is missing or incomplete")
    }
    loadQuartzDigest(info)
    let coreGraphics = "/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics"
    if info.version >= 3 { _ = coreGraphics.withCString { info.load_library?($0) } }
    PDFGraphics.lookup = { name in coreGraphics.withCString { library in name.withCString { lookup(library, $0) } } }
    return true
}

func quartzFatal(_ message: String) -> Never {
    let line = "perry: Quartz: *** \(message)\n"
    line.withCString { _ = write(2, $0, strlen($0)) }
    abort()
}

// MARK: - AppKit, as this provider calls it

@ObjCWrapper("NSResponder")
class NSResponder: NSObject {
    @ObjCMethod("nextResponder") func nextResponder() -> NSResponder?
}

@ObjCWrapper("NSWindow")
class NSWindow: NSResponder {
    @ObjCMethod("firstResponder") func firstResponder() -> NSResponder?
    @ObjCMethod("delegate") func windowDelegate() -> NSObject?
    @ObjCMethod("windowController") func windowController() -> NSObject?
    @ObjCMethod("setLevel:") func setLevel(_ level: Int)
    @ObjCMethod("orderOut:") func orderOut(_ sender: NSObject?)
}

@ObjCWrapper("NSPanel")
class NSPanel: NSWindow {}

@ObjCWrapper("NSApplication")
class NSApplication: NSResponder {
    @ObjCClassMethod("sharedApplication") static func shared() -> NSApplication
    @ObjCMethod("keyWindow") func keyWindow() -> NSWindow?
    @ObjCMethod("delegate") func appDelegate() -> NSObject?
}

/// Messages to objects whose classes are the app's: arguments and results
/// are the words objects, integers and BOOLs are passed as.
enum Send {
    static func responds(_ target: NSObject, _ selector: String) -> Bool {
        typealias Responds = @convention(c) (UnsafeMutableRawPointer?, UnsafeRawPointer, UnsafeRawPointer) -> Bool
        return unsafeBitCast(ObjCRuntime.msgSend, to: Responds.self)(target.objcObject, ObjCRuntime.selector("respondsToSelector:"),
                                                                     ObjCRuntime.selector(selector))
    }

    static func bool(_ target: NSObject, _ selector: String, _ argument: NSObject?) -> Bool {
        typealias Message = @convention(c) (UnsafeMutableRawPointer?, UnsafeRawPointer, UnsafeMutableRawPointer?) -> Bool
        return unsafeBitCast(ObjCRuntime.msgSend, to: Message.self)(target.objcObject, ObjCRuntime.selector(selector), argument?.objcObject)
    }

    static func void(_ target: NSObject, _ selector: String, _ argument: NSObject?) {
        typealias Message = @convention(c) (UnsafeMutableRawPointer?, UnsafeRawPointer, UnsafeMutableRawPointer?) -> Void
        unsafeBitCast(ObjCRuntime.msgSend, to: Message.self)(target.objcObject, ObjCRuntime.selector(selector), argument?.objcObject)
    }

    static func integer(_ target: NSObject, _ selector: String, _ argument: NSObject?) -> Int {
        typealias Message = @convention(c) (UnsafeMutableRawPointer?, UnsafeRawPointer, UnsafeMutableRawPointer?) -> Int
        return unsafeBitCast(ObjCRuntime.msgSend, to: Message.self)(target.objcObject, ObjCRuntime.selector(selector), argument?.objcObject)
    }

    /// An object (+0) from a message with an object and an index.
    static func object(_ target: NSObject, _ selector: String, _ argument: NSObject?, _ index: Int) -> UnsafeMutableRawPointer? {
        typealias Message = @convention(c) (UnsafeMutableRawPointer?, UnsafeRawPointer, UnsafeMutableRawPointer?, Int) -> UnsafeMutableRawPointer?
        return unsafeBitCast(ObjCRuntime.msgSend, to: Message.self)(target.objcObject, ObjCRuntime.selector(selector), argument?.objcObject, index)
    }

    /// A message to the panel's superclass's implementation from a method
    /// defined on `cls`, with an object argument and no result.
    static func superVoid(_ object: UnsafeMutableRawPointer, _ selector: String, _ argument: NSObject?, definedOn cls: ObjCClass) {
        var superInfo = (object, cls.pointer)
        typealias Message = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer?, UnsafeMutableRawPointer?) -> Void
        withUnsafeMutablePointer(to: &superInfo) {
            unsafeBitCast(ObjCRuntime.msgSendSuper2, to: Message.self)(UnsafeMutableRawPointer($0), ObjCRuntime.selector(selector), argument?.objcObject)
        }
    }
}

// Quartz Composer's ProFX allocator and matching deallocator belong to
// the guest. Keep the pair together when a host replaces its callbacks.
private struct ProFXAllocator: @unchecked Sendable {
    let allocate: UnsafeRawPointer
    let deallocate: UnsafeRawPointer
}

private let proFXAllocator = Synchronization.Mutex<ProFXAllocator?>(nil)

@c(_QCProFXRegisterAllocationCallbacks)
public func QCProFXRegisterAllocationCallbacks(_ allocate: UnsafeRawPointer?, _ deallocate: UnsafeRawPointer?) {
    proFXAllocator.withLock { pair in
        if let allocate, let deallocate {
            pair = ProFXAllocator(allocate: allocate, deallocate: deallocate)
        } else {
            pair = nil
        }
    }
}

// Approximate the ProMedia RGB working spaces with the display's RGB
// space until Quartz Composer has its own indexed ICC profiles.
@c(_QCGetIndexedColorSpace)
public func QCGetIndexedColorSpace(_ index: UInt32) -> UnsafeMutableRawPointer? {
    guard index == 7 || index == 11 else { return nil }
    typealias Create = @convention(c) () -> UnsafeMutableRawPointer?
    return PDFGraphics.function("_CGColorSpaceCreateDeviceRGB", as: Create.self)?()
}

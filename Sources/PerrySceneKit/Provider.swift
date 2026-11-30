import CPerryGeometry
import Glibc
import PerryInterface
import PerryObjCInterop

// libPerrySceneKit: the provider for SceneKit, SpriteKit and GameplayKit, in
// iOS and Mac apps alike. PerryProviderPlugin generates its entry points from
// the module's Objective-C declarations; this file binds libobjc, libdispatch
// and CoreGraphics first, and notes the app's platform, which its nodes and
// views take their superclasses from: UIKit's responders and views in an iOS
// app, AppKit's in a Mac app (Platform.swift). The loader starts it after
// both.

private let libobjc = "/usr/lib/libobjc.A.dylib"
private let libSystem = "/usr/lib/libSystem.B.dylib"

func providerWillStart(_ info: perry_startup_info) -> Bool {
    guard info.version >= 2, let lookup = info.lookup_symbol else { return false }
    let symbol = { (library: String, name: String) in library.withCString { library in name.withCString { lookup(library, $0) } } }
    guard ObjCRuntime.load({ symbol(libobjc, $0) }), Dispatch.load({ symbol(libSystem, $0) }) else {
        fatal("SceneKit needs libPerryobjc and libPerrySystem, which are missing or incomplete")
    }
    guard CG.load(symbol) else { fatal("SceneKit needs libPerryCoreGraphics, which is missing or incomplete") }
    GLHost.isMacApp = isMacApp(info.main_header)
    GLHost.lookup = symbol
    // SpriteKit and SceneKit link UIKit (AppKit on a Mac), whose responders and views their nodes and views
    // subclass: an app that links only them has it too, loaded before their classes are defined.
    if info.version >= 3, let load = info.load_library {
        let framework = GLHost.isMacApp ? "/System/Library/Frameworks/AppKit.framework/Versions/C/AppKit"
            : "/System/Library/Frameworks/UIKit.framework/UIKit"
        if ObjCRuntime.registeredClassPair(GLHost.isMacApp ? "NSView" : "UIView") == nil { _ = framework.withCString { load($0) } }
    }
    return true
}

func providerDidStart(_ info: perry_startup_info) {
    // A Mac app's views do what NSViews don't, and its mouse events have
    // their places in a node, as an iOS app's touches do.
    if GLHost.isMacApp {
        SCNView.registerObjCCategorySCNViewAppKit(SCNView.objCClass)
        SKView.registerObjCCategorySKViewAppKit(SKView.objCClass)
        if let cls = ObjCRuntime.registeredClassPair("NSEvent") { NSObject.registerObjCCategorySKNodeEventLocation(ObjCClass(cls.cls)) }
    } else if let cls = ObjCRuntime.registeredClassPair("UITouch") {
        NSObject.registerObjCCategorySKNodeTouchLocation(ObjCClass(cls.cls))
    }
}

/// SceneKit's structure constants, which the loader asks for while binding
/// images.
func providerSymbol(_ name: String) -> UnsafeMutableRawPointer? { StructureConstants.values[name] }

enum StructureConstants {
    nonisolated(unsafe) static let values: [String: UnsafeMutableRawPointer] = {
        func value<T>(_ value: T) -> UnsafeMutableRawPointer {
            let storage = UnsafeMutablePointer<T>.allocate(capacity: 1)
            storage.initialize(to: value)
            return UnsafeMutableRawPointer(storage)
        }
        return [
            "_SCNMatrix4Identity": value(SCNMath.matrix4(SCNMath.identity)),
            "_SCNVector3Zero": value(SCNVector3(x: 0, y: 0, z: 0)),
            "_SCNVector4Zero": value(SCNVector4(x: 0, y: 0, z: 0, w: 0)),
        ]
    }()
}

private func fatal(_ message: String) -> Never {
    let line = "perry: SceneKit: *** \(message)\n"
    line.withCString { _ = write(2, $0, strlen($0)) }
    exit(1)
}

/// Whether the main program was built for macOS: its LC_BUILD_VERSION's
/// platform, or an older Mac program's LC_VERSION_MIN_MACOSX.
private func isMacApp(_ header: UnsafeRawPointer?) -> Bool {
    guard let header else { return false }
    let magic = header.load(as: UInt32.self)
    guard magic == 0xFEED_FACF || magic == 0xFEED_FACE else { return false }
    let count = header.load(fromByteOffset: 16, as: UInt32.self)
    var command = header + (magic == 0xFEED_FACF ? 32 : 28)
    for _ in 0..<count {
        let cmd = command.load(as: UInt32.self), size = command.load(fromByteOffset: 4, as: UInt32.self)
        if cmd == 0x32 { return command.load(fromByteOffset: 8, as: UInt32.self) == 1 }   // LC_BUILD_VERSION, PLATFORM_MACOS
        if cmd == 0x24 { return true }      // LC_VERSION_MIN_MACOSX
        if cmd == 0x25 { return false }     // LC_VERSION_MIN_IPHONEOS
        guard size >= 8 else { return false }
        command += Int(size)
    }
    return false
}

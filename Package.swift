// swift-tools-version: 6.4
import CompilerPluginSupport
import Foundation
import PackageDescription

// PERRY_CLOUDKIT_MISTKIT=1 builds CloudKit's MistKit backend, which talks to CloudKit Web Services when
// PERRY_CLOUDKIT_API_TOKEN is set. It stays out of the package graph otherwise.
let mistKit = Context.environment["PERRY_CLOUDKIT_MISTKIT"] == "1"
let mediaAudioToolbox = Context.environment["PERRY_AUDIO_TOOLBOX"] == "1"

// PERRY_JAVASCRIPTCORE=wpe builds JavaScriptCore's provider over WPE WebKit's JavaScriptCore rather than
// WebKitGTK's: the same C API, in libWPEWebKit, for a system that has WPE WebKit and no GTK. WPE's own build
// keeps that API to itself; a WPE WebKit that exports it and installs its headers (as WebKitGTK does) is needed.
let javaScriptCorePackage = Context.environment["PERRY_JAVASCRIPTCORE"] == "wpe" ? "wpe-webkit-2.0" : "javascriptcoregtk-4.1"

let package = Package(
    name: "Perry",
    products: [
        // Loader: runs arm64 iOS and macOS Mach-O binaries on arm64 Linux.
        .executable(name: "perry", targets: ["PerryLoader"]),
        // Finds an app's Metal libraries and makes what it can of their pipelines ahead of its first launch.
        .executable(name: "perry-shader-prepare", targets: ["PerryShaderPrepare"]),
        // Darwin libSystem ABI over glibc, loaded by perry as a provider.
        .library(name: "PerrySystem", type: .dynamic, targets: ["PerrySystem"]),
        // Objective-C runtime, the provider for /usr/lib/libobjc.A.dylib.
        .library(name: "Perryobjc", type: .dynamic, targets: ["PerryObjC"]),
        // libdispatch, which libSystem re-exports.
        .library(name: "Perrydispatch", type: .dynamic, targets: ["PerryDispatch"]),
        // Foundation and CoreFoundation.
        .library(name: "PerryFoundation", type: .dynamic, targets: ["PerryFoundation"]),
        // C libraries over Linux's builds of the same libraries.
        .library(name: "Perryxml2", type: .dynamic, targets: ["PerryXML2"]),
        .library(name: "Perryz", type: .dynamic, targets: ["PerryZ"]),
        .library(name: "PerryCXX", type: .dynamic, targets: ["PerryCXX"]),
        .library(name: "PerryStdCXX", type: .dynamic, targets: ["PerryStdCXX"]),
        // malloc from a window above 4 GB, as iOS's heap is, for games that
        // keep pointers in 32 bits; loaded with LD_PRELOAD.
        .library(name: "PerryLowHeap", type: .dynamic, targets: ["PerryLowHeap"]),
        // Linux programs a Mac program starts (a shell running its compiler)
        // run the Mac programs they exec under perry; loaded with LD_PRELOAD.
        .library(name: "PerryExecShim", type: .dynamic, targets: ["PerryExecShim"]),
        .library(name: "PerryOpenAL", type: .dynamic, targets: ["PerryOpenAL"]),
        // OpenGL.framework: a Mac program's desktop OpenGL, over libGL.
        .library(name: "PerryOpenGL", type: .dynamic, targets: ["PerryOpenGL"]),
        // OpenCL.framework, with no devices.
        .library(name: "PerryOpenCL", type: .dynamic, targets: ["PerryOpenCL"]),
        // WPE WebKit's web process extension for AppKit's web views' scripting.
        .library(name: "PerryWebExtension", type: .dynamic, targets: ["PerryWebExtension"]),
        // Steamworks' libsteam_api, over the running Linux Steam client.
        .library(name: "Perrysteam_api", type: .dynamic, targets: ["PerrySteamAPI"]),
        .library(name: "Perrybz2", type: .dynamic, targets: ["PerryBZ2"]),
        .library(name: "PerryBom", type: .dynamic, targets: ["PerryBom"]),
        .library(name: "PerryiPod", type: .dynamic, targets: ["PerryiPod"]),
        .library(name: "Perryxar", type: .dynamic, targets: ["PerryXar"]),
        // libcurl, Linux's, opened at run time.
        .library(name: "Perrycurl", type: .dynamic, targets: ["PerryCurl"]),
        // libcups 2, Linux's, opened at run time.
        .library(name: "Perrycups", type: .dynamic, targets: ["PerryCUPS"]),
        .library(name: "Perryexpat", type: .dynamic, targets: ["PerryExpat"]),
        // libcrypto 0.9.7's MD5, over Linux's libcrypto.
        .library(name: "Perrycrypto", type: .dynamic, targets: ["PerryCrypto"]),
        // AppleSRP, over Linux's libcrypto.
        .library(name: "PerryAppleSRP", type: .dynamic, targets: ["PerryAppleSRP"]),
        .library(name: "Perrysqlite3", type: .dynamic, targets: ["PerrySQLite3"]),
        .library(name: "Perryiconv", type: .dynamic, targets: ["PerryIconv"]),
        // libffi, over Linux's, opened at run time.
        .library(name: "Perryffi", type: .dynamic, targets: ["PerryFFI"]),
        // libresolv: Darwin's resolver state, from glibc's configuration.
        .library(name: "Perryresolv", type: .dynamic, targets: ["PerryResolv"]),
        // ncurses 5.4: termcap, terminfo and curses, over Linux's, opened at run time.
        .library(name: "Perryncurses", type: .dynamic, targets: ["PerryNcurses"]),
        .library(name: "Perryedit", type: .dynamic, targets: ["PerryEdit"]),
        .library(name: "Perryicucore", type: .dynamic, targets: ["PerryICUCore"]),
        // libcompression, Apple's API over open compressors.
        .library(name: "Perrycompression", type: .dynamic, targets: ["PerryCompression"]),
        // CFNetwork, whose URL loading classes Foundation re-exports.
        .library(name: "PerryCFNetwork", type: .dynamic, targets: ["PerryCFNetwork"]),
        // Security.
        .library(name: "PerrySecurity", type: .dynamic, targets: ["PerrySecurity"]),
        // UniformTypeIdentifiers, and MobileCoreServices' UTType functions.
        .library(name: "PerryUniformTypeIdentifiers", type: .dynamic, targets: ["PerryUniformTypeIdentifiers"]),
        // Carbon.framework, for 32-bit Mac programs: HIToolbox, QuickDraw and
        // the rest of the Toolbox, moving from C to Swift over Graphite.
        .library(name: "PerryCarbon", type: .dynamic, targets: ["PerryCarbon"]),
        // Accelerate: vDSP, vForce and vImage, with BLAS and LAPACK from OpenBLAS.
        .library(name: "PerryAccelerate", type: .dynamic, targets: ["PerryAccelerate"]),
        // JavaScriptCore over WebKitGTK's.
        .library(name: "PerryJavaScriptCore", type: .dynamic, targets: ["PerryJavaScriptCore"]),
        // AudioToolbox, played through GStreamer.
        .library(name: "PerryAudioToolbox", type: .dynamic,
                 targets: mediaAudioToolbox ? ["PerryAudioToolbox", "PerryMediaAudioBridge"] : ["PerryAudioToolbox"]),
        .library(name: "PerryEventKit", type: .dynamic, targets: ["PerryEventKit"]),
        // UserNotifications.
        .library(name: "PerryUserNotifications", type: .dynamic, targets: ["PerryUserNotifications"]),
        .library(name: "PerryAVFoundation", type: .dynamic, targets: ["PerryAVFoundation"]),
        .library(name: "PerrySystemConfiguration", type: .dynamic, targets: ["PerrySystemConfiguration"]),
        // Network.framework's C API: connections, listeners and groups.
        .library(name: "PerryNetwork", type: .dynamic, targets: ["PerryNetwork"]),
        // IOKit: the registry a Mac app reads, HID managers and power sources.
        .library(name: "PerryIOKit", type: .dynamic, targets: ["PerryIOKit"]),
        .library(name: "PerryPCSC", type: .dynamic, targets: ["PerryPCSC"]),
        // CoreTelephony, on a device without a cellular radio.
        .library(name: "PerryCoreTelephony", type: .dynamic, targets: ["PerryCoreTelephony"]),
        .library(name: "PerryStoreKit", type: .dynamic, targets: ["PerryStoreKit"]),
        // VideoToolbox, with no video codecs.
        .library(name: "PerryVideoToolbox", type: .dynamic, targets: ["PerryVideoToolbox"]),
        .library(name: "PerryCarPlay", type: .dynamic, targets: ["PerryCarPlay"]),
        // CoreSpotlight, which takes an app's searchable items and forgets them.
        .library(name: "PerryCallKit", type: .dynamic, targets: ["PerryCallKit"]),
        .library(name: "PerryIntents", type: .dynamic, targets: ["PerryIntents"]),
        .library(name: "PerryDeviceCheck", type: .dynamic, targets: ["PerryDeviceCheck"]),
        .library(name: "PerryWatchConnectivity", type: .dynamic, targets: ["PerryWatchConnectivity"]),
        .library(name: "PerryMetricKit", type: .dynamic, targets: ["PerryMetricKit"]),
        // IOSurface: surfaces of the process's memory.
        .library(name: "PerryIOSurface", type: .dynamic, targets: ["PerryIOSurface"]),
        .library(name: "PerryOSLog", type: .dynamic, targets: ["PerryOSLog"]),
        .library(name: "PerryBackgroundAssets", type: .dynamic, targets: ["PerryBackgroundAssets"]),
        // libate: Apple's texture encoder, with ASTC's LDR formats.
        .library(name: "Perryate", type: .dynamic, targets: ["PerryAppleTextureEncoder"]),
        .library(name: "PerryBackgroundTasks", type: .dynamic, targets: ["PerryBackgroundTasks"]),
        .library(name: "PerryLocalAuthentication", type: .dynamic, targets: ["PerryLocalAuthentication"]),
        .library(name: "PerryPushKit", type: .dynamic, targets: ["PerryPushKit"]),
        .library(name: "PerryCoreSpotlight", type: .dynamic, targets: ["PerryCoreSpotlight"]),
        .library(name: "PerryPreferencePanes", type: .dynamic, targets: ["PerryPreferencePanes"]),
        .library(name: "PerryGameKit", type: .dynamic, targets: ["PerryGameKit"]),
        .library(name: "PerryGameController", type: .dynamic, targets: ["PerryGameController"]),
        // MediaPlayer, with no media library and no movies.
        .library(name: "PerryMediaPlayer", type: .dynamic, targets: ["PerryMediaPlayer"]),
        .library(name: "PerryCoreLocation", type: .dynamic, targets: ["PerryCoreLocation"]),
        // CoreBluetooth, a central over BlueZ.
        .library(name: "PerryCoreBluetooth", type: .dynamic, targets: ["PerryCoreBluetooth"]),
        // CoreMIDI, over the ALSA sequencer.
        .library(name: "PerryCoreMIDI", type: .dynamic, targets: ["PerryCoreMIDI"]),
        // ImageCaptureCore, cameras over libgphoto2.
        .library(name: "PerryImageCaptureCore", type: .dynamic, targets: ["PerryImageCaptureCore"]),
        // OpenDirectory, over the system's users and groups.
        .library(name: "PerryOpenDirectory", type: .dynamic, targets: ["PerryOpenDirectory"]),
        // Quartz, whose Quick Look panel is an AppKit panel.
        .library(name: "PerryQuartz", type: .dynamic, targets: ["PerryQuartz"]),
        // QuickLook, file thumbnails over ImageIO.
        .library(name: "PerryQuickLook", type: .dynamic, targets: ["PerryQuickLook"]),
        // MediaAccessibility, macOS's default caption appearance.
        .library(name: "PerryMediaAccessibility", type: .dynamic, targets: ["PerryMediaAccessibility"]),
        // IOBluetooth, classic Bluetooth over BlueZ.
        .library(name: "PerryIOBluetooth", type: .dynamic, targets: ["PerryIOBluetooth"]),
        // CoreWLAN and MobileWiFi, over NetworkManager's D-Bus API.
        .library(name: "PerryCoreWLAN", type: .dynamic, targets: ["PerryCoreWLAN"]),
        .library(name: "PerryMobileWiFi", type: .dynamic, targets: ["PerryMobileWiFi"]),
        .library(name: "PerryMobileDevice", type: .dynamic, targets: ["PerryMobileDevice"]),
        .library(name: "PerryMapKit", type: .dynamic, targets: ["PerryMapKit"]),
        .library(name: "PerryMapKitAppKit", type: .dynamic, targets: ["PerryMapKitAppKit"]),
        .library(name: "PerryCloudKit", type: .dynamic, targets: ["PerryCloudKit"]),
        // Core Data.
        .library(name: "PerryCoreData", type: .dynamic, targets: ["PerryCoreData"]),
        // CoreGraphics.
        .library(name: "PerryCoreGraphics", type: .dynamic, targets: ["PerryCoreGraphics"]),
        // QuartzCore: Core Animation's layers, their rendering and animations.
        .library(name: "PerryQuartzCore", type: .dynamic, targets: ["PerryQuartzCore"]),
        // UIKit.
        .library(name: "PerryUIKit", type: .dynamic, targets: ["PerryUIKit"]),
        // SceneKit, SpriteKit and GameplayKit, for iOS and Mac apps.
        .library(name: "PerrySceneKit", type: .dynamic, targets: ["PerrySceneKit"]),
        // AppKit, for macOS apps.
        .library(name: "PerryAppKit", type: .dynamic, targets: ["PerryAppKit"]),
        // The platform layer of the native AppKit (Sources/PerryLoaderCore/native_frameworks.h).
        .library(name: "PerryTunkiPlatform", type: .dynamic, targets: ["PerryTunkiPlatform"]),
        // Metal, on Vulkan.
        .library(name: "PerryMetal", type: .dynamic, targets: ["PerryMetal"]),
        // Model I/O: meshes, their vertex layouts and generators, OBJ assets.
        .library(name: "PerryModelIO", type: .dynamic, targets: ["PerryModelIO"]),
    ],
    traits: [
        // The desktop's services over D-Bus: dark mode, menus, the dock and status items, notifications,
        // Bluetooth, location, Wi-Fi and network settings. Android has none of them.
        .trait(name: "DBus", description: "Desktop integration over D-Bus"),
        // Android's services, through swift-android-native: logcat.
        .trait(name: "Android", description: "Android services through swift-android-native"),
        .default(enabledTraits: ["DBus"]),
    ],
    dependencies: [
        // CoreModel's macros need swift-syntax 603; Perry's work with 603 and 604.
        .package(url: "https://github.com/swiftlang/swift-syntax.git", "603.0.1"..<"605.0.0"),
        .package(url: "https://github.com/PureSwift/CoreModel.git", from: "2.11.0"),
        .package(url: "https://github.com/PureSwift/CoreModel-SQLite.git", from: "0.3.3"),
        // CryptoKit's API with its own BoringSSL, and X.509, for Security. The frameworks' SecurityPrivate, built
        // off Apple platforms, needs swift-crypto 4.
        .package(url: "https://github.com/apple/swift-crypto.git", "3.15.0"..<"5.0.0"),
        .package(url: "https://github.com/apple/swift-certificates.git", from: "1.21.0"),
        // SpriteKit's physics (Box2D v3 in Swift), keyframes, timing curves and particles, shared with swift-sprite.
        .package(url: "https://github.com/PureSwift/swift-sprite.git", branch: "master"),
        // Silica: CoreGraphics' drawing model in Swift, and its Cairo renderer.
        .package(url: "https://github.com/PureSwift/Silica.git", exact: "3.4.0", traits: ["Onyx2D", "Cairo"]),
        // Graphite: the Mac Toolbox in Swift, which Carbon's provider is moving onto.
        // Its FreeType trait, on by default, draws QuickDraw's text in the fonts installed.
        .package(url: "https://github.com/PureSwift/Graphite.git", branch: "master"),
        // Cairo and FontConfig, which Silica renders with, and CoreGraphics
        // and CoreText use directly.
        .package(url: "https://github.com/PureSwift/Cairo.git", from: "1.4.0"),
        .package(url: "https://github.com/PureSwift/FontConfig.git", from: "2.0.0"),
        // Core Text's lines: shaping with HarfBuzz, directions and breaks.
        .package(url: "https://github.com/PureSwift/swift-text.git", exact: "0.1.11"),
        // Cacao's engine: the display list QuartzCore's layers are drawn as,
        // and its compositor on an SDL renderer; and its settings portal
        // client, which AppKit's appearance follows.
        .package(url: "https://github.com/PureSwift/Cacao.git", branch: "develop"),
        // WPE WebKit's engine, shared with Cacao's web views: the pages
        // UIKit's web views show.
        .package(url: "https://github.com/PureSwift/WebKit.git", branch: "master"),
        // SDL3, which UIKit's and AppKit's windows, QuartzCore's compositor, CoreGraphics' displays and
        // GameController's gamepads are drawn and read through.
        .package(url: "https://github.com/PureSwift/SDL.git", branch: "master"),
        // TunkiPlatform: the windows, input, display and desktop services the native frameworks are written against.
        // This is 0.2.1, by its commit: SwiftPM takes a package with linker flags of its own that way, not by version.
        .package(url: "https://github.com/TunkiOS/Platform.git", revision: "d2023e634ea54babc2246f31e31df8531cd449d2", traits: ["Linux"]),
        // D-Bus, which CoreBluetooth talks to BlueZ over, CoreLocation to GeoClue and CoreWLAN to
        // NetworkManager.
        .package(url: "https://github.com/PureSwift/DBus.git", from: "0.3.3"),
        .package(url: "https://github.com/PureSwift/swift-hardware.git", branch: "master"),
        // swift-scene's SceneModel: Model I/O's engine, written Swift-first against Apple's recorded output, which
        // Model I/O's provider is moving onto.
        .package(url: "https://github.com/PureSwift/swift-scene.git", branch: "master"),
        // Sockets and their addresses, typed, for CFSocket.
        .package(url: "https://github.com/PureSwift/Socket.git", from: "0.7.0"),
        .package(url: "https://github.com/apple/swift-log.git", from: "1.4.0"),
        .package(url: "https://github.com/apple/swift-http-types.git", from: "1.0.0"),
        .package(url: "https://github.com/apple/swift-collections", from: "1.7.6"),
        .package(url: "https://github.com/swiftlang/swift-subprocess.git", from: "1.0.2"),
    ] + (mistKit ? [.package(url: "https://github.com/brightdigit/MistKit.git", from: "1.0.0-beta.5")] : []),
    targets: [
        // perry_settings.def is read by perry_settings.h, not compiled.
        .target(name: "PerryInterface", exclude: ["perry_settings.def"]),
        // The Cassowary constraint solver of UIKit's Auto Layout. AppKit uses
        // the same solver from AppKitPrivate.
        .target(name: "PerryLayoutSolver"),
        // Compiled asset catalogs (Assets.car), which UIKit's and AppKit's
        // named images and colors read.
        .target(name: "PerryAssetCatalog"),
        // Touch scrolling's velocity and deceleration, for UIKit. AppKit uses
        // the same physics from AppKitPrivate.
        .target(name: "PerryScrollPhysics"),
        .target(
            name: "PerryLoaderCore",
            dependencies: ["PerryInterface"]
        ),
        .executableTarget(
            name: "PerryLoader",
            dependencies: ["PerryLoaderCore"]
        ),
        .executableTarget(
            name: "PerryShaderPrepare",
            dependencies: ["PerryLoaderCore", "CPerryMetal"],
            linkerSettings: [.linkedLibrary("dl"), .linkedLibrary("pthread")]
        ),
        .target(
            name: "PerrySystem",
            dependencies: ["PerryInterface", .product(name: "CHardwareVolumes", package: "swift-hardware")],
            linkerSettings: [.linkedLibrary("m"), .linkedLibrary("gcc_s", .when(platforms: [.linux]))]
        ),
        // Objective-C runtime: Apple's metadata layouts and objc_msgSend.
        .target(name: "CPerryObjC", dependencies: ["PerryInterface"]),
        // Objective-C runtime engine.
        .target(
            name: "PerryObjCRuntime",
            dependencies: ["CPerryObjC", "PerryObjCInterop"]
        ),
        // libobjc's C API under Darwin symbol names.
        .target(
            name: "PerryObjC",
            dependencies: ["PerryObjCRuntime", "CPerryObjC", "PerryInterface"]
        ),
        // @ObjCClass, @ObjCMethod and the other Objective-C macros.
        .macro(
            name: "PerryObjCMacros",
            dependencies: [
                .product(name: "SwiftSyntaxMacros", package: "swift-syntax"),
                .product(name: "SwiftCompilerPlugin", package: "swift-syntax"),
            ]
        ),
        // C types for values at the Objective-C boundary.
        .target(name: "CPerryObjCInterop"),
        .target(
            name: "PerryObjCInterop",
            dependencies: ["CPerryObjCInterop", "PerryObjCMacros"]
        ),
        .testTarget(
            name: "PerryObjCMacrosTests",
            dependencies: [
                "PerryObjCMacros",
                .product(name: "SwiftSyntaxMacrosGenericTestSupport", package: "swift-syntax"),
            ]
        ),
        // libdispatch: Linux's declared under other names, and Darwin's
        // exported data.
        .target(name: "CPerryDispatch"),
        // libdispatch's Darwin API over Linux's libdispatch.
        .target(
            name: "PerryDispatch",
            dependencies: ["CPerryDispatch", "PerryInterface", "PerryObjCInterop"],
            linkerSettings: [.linkedLibrary("dispatch")],
            plugins: ["PerryProviderPlugin"]
        ),
        // Foundation: exported class storage and variadic entry points.
        .target(name: "CPerryFoundation"),
        // Linux's libxml2, for NSXMLParser.
        .systemLibrary(name: "CLibXML2", pkgConfig: "libxml-2.0", providers: [.apt(["libxml2-dev"])]),
        // swift-cmark, Swift's cmark-gfm, for NSAttributedString's Markdown.
        .systemLibrary(name: "CCmarkGFM"),
        // Foundation, a client of libobjc's C API.
        .target(
            name: "PerryFoundation",
            dependencies: [
                "CCmarkGFM", "CLibXML2", "CPerryFoundation", "CPerryGeometry", "PerryDesktopNotifications", "PerryInterface", "PerryObjCInterop",
                .product(name: "Socket", package: "Socket"),
                .product(name: "FoundationPrivate", package: "frameworks"),
            ],
            plugins: ["PerryProviderPlugin"]
        ),
        // Binding a Darwin library's imports to the Linux build of the same
        // library, and thunks for Darwin's variadic ABI.
        .target(name: "CPerryWrapped"),
        // libxml2: Linux's, with thunks for Darwin's variadic ABI.
        .target(
            name: "PerryXML2",
            dependencies: ["CPerryWrapped"],
            linkerSettings: [.linkedLibrary("xml2")]
        ),
        .target(name: "PerryZ", dependencies: ["CPerryWrapped"], linkerSettings: [.linkedLibrary("z")]),
        .target(name: "PerryPCSC", linkerSettings: [.linkedLibrary("dl")]),
        .target(name: "PerryLowHeap"),
        .target(name: "PerryExecShim"),
        // libc++ and libc++abi, and OpenAL: LLVM's and OpenAL Soft, opened at run time.
        .target(name: "PerryCXX", dependencies: ["CPerryWrapped", "PerryInterface"]),
        .target(name: "PerryStdCXX", dependencies: ["CPerryWrapped"]),
        .target(name: "PerryOpenAL", dependencies: ["CPerryWrapped"]),
        .target(name: "PerryOpenGL", dependencies: ["CPerryWrapped", "PerryInterface"]),
        .target(name: "PerryOpenCL"),
        .target(name: "PerryWebExtension"),
        // Steamworks: libsteam_api's part, over steamclient.so, opened at run time.
        .target(name: "PerrySteamAPI", dependencies: ["PerryInterface"]),
        .target(name: "PerryBZ2", dependencies: ["CPerryWrapped"], linkerSettings: [.linkedLibrary("bz2")]),
        // Bom's copier: unpacks zip archives and copies directories.
        .target(name: "PerryBom", linkerSettings: [.linkedLibrary("z")]),
        .target(name: "CPerrySCSI"),
        .target(
            name: "PerryiPod",
            dependencies: ["PerryInterface", .product(name: "CHardwareVolumes", package: "swift-hardware")]
        ),
        // libxar, Linux's, opened at run time.
        .target(name: "PerryXar", dependencies: ["CPerryWrapped"]),
        // libcurl, Linux's, opened at run time.
        .target(name: "PerryCurl", dependencies: ["CPerryWrapped", "PerryInterface"]),
        .target(name: "PerryCUPS", dependencies: ["CPerryWrapped"]),
        .target(name: "PerryExpat", dependencies: ["CPerryWrapped"], linkerSettings: [.linkedLibrary("expat")]),
        .target(name: "PerryCrypto", linkerSettings: [.linkedLibrary("crypto")]),
        .target(name: "PerryAppleSRP", linkerSettings: [.linkedLibrary("crypto")]),
        // SQLite 3.54, built in the Docker image as libperry-sqlite3.
        .target(name: "PerrySQLite3", dependencies: ["CPerryWrapped"], linkerSettings: [.linkedLibrary("perry-sqlite3")]),
        .target(name: "PerryIconv"),
        .target(name: "PerryFFI", linkerSettings: [.linkedLibrary("dl")]),
        .target(name: "PerryResolv", linkerSettings: [.linkedLibrary("resolv")]),
        .target(name: "PerryNcurses", dependencies: ["CPerryWrapped"]),
        .target(name: "PerryEdit", dependencies: ["CPerryWrapped", "PerryInterface"]),
        // The system's ICU, opened when first needed: its names carry its version.
        .target(name: "PerryICUCore", linkerSettings: [.linkedLibrary("dl")]),
        .target(name: "PerryAccelerate", dependencies: ["CPerryWrapped"], linkerSettings: [.linkedLibrary("openblas")]),
        // AudioToolbox: files, converters, queues and audio units, played
        // through GStreamer.
        .target(name: "PerryAudioToolbox", dependencies: ["PerryInterface"], linkerSettings: [.linkedLibrary("m")]),
        .target(
            name: "PerryCompression",
            linkerSettings: [
                .linkedLibrary("z"), .linkedLibrary("lzma"), .linkedLibrary("lz4"),
                .linkedLibrary("brotlienc"), .linkedLibrary("brotlidec"), .linkedLibrary("lzfse"),
            ]
        ),
        // URL loading over swift-corelibs-foundation's URLSession.
        .target(name: "PerryURLLoading"),
        // CFNetwork's Objective-C classes over PerryURLLoading.
        .target(
            name: "PerryCFNetwork",
            dependencies: [
                "PerryInterface", "PerryObjCInterop", "PerryURLLoading",
                .product(name: "HTTPTypes", package: "swift-http-types"),
            ],
            plugins: ["PerryProviderPlugin"]
        ),
        // Security's exported data that Swift cannot define.
        .target(name: "CPerrySecurity"),
        // Security over swift-crypto and swift-certificates: keys,
        // certificates, trust and the keychain.
        .target(
            name: "PerrySecurity",
            dependencies: [
                "CPerrySecurity", "PerryInterface", "PerryObjCInterop",
                .product(name: "Crypto", package: "swift-crypto"),
                .product(name: "_CryptoExtras", package: "swift-crypto"),
                .product(name: "X509", package: "swift-certificates"),
            ],
            plugins: ["PerryProviderPlugin"]
        ),
        // Carbon and CoreServices both export the classic Time Manager.
        .target(
            name: "PerryTimeManager",
            dependencies: [
                "PerryObjCInterop",
                .product(name: "GraphiteCore", package: "Graphite"),
                .product(name: "GraphiteTasks", package: "Graphite"),
            ]
        ),
        // UTType and the type database, and the rest of CoreServices; its
        // variadic functions' entry points are CPerryUniformTypeIdentifiers'.
        .target(name: "CPerryUniformTypeIdentifiers"),
        .target(
            name: "PerryUniformTypeIdentifiers",
            dependencies: [
                "CPerryUniformTypeIdentifiers", "PerryInterface", "PerryObjCInterop", "PerryTimeManager",
                .product(name: "GraphiteCore", package: "Graphite"),
                .product(name: "GraphiteEvents", package: "Graphite"),
                .product(name: "GraphiteFiles", package: "Graphite"),
                .product(name: "GraphiteAutomation", package: "Graphite"),
            ],
            plugins: ["PerryProviderPlugin"]
        ),
        // Carbon's provider: PerryCarbon's Swift over Graphite, and CPerryCarbon, the parts still in C.
        .systemLibrary(name: "CPerryFreeType", pkgConfig: "freetype2"),
        .target(
            name: "CPerryCarbon",
            dependencies: ["CPerryFreeType", "PerryInterface"],
            linkerSettings: [.linkedLibrary("m"), .linkedLibrary("pthread")]
        ),
        .target(
            name: "PerryCarbon",
            dependencies: [
                "CPerryCarbon", "PerryObjCInterop", "PerryTimeManager",
                .product(name: "GraphiteCore", package: "Graphite"),
                .product(name: "Graphite2D", package: "Graphite"),
                .product(name: "GraphiteTasks", package: "Graphite"),
                .product(name: "GraphiteFiles", package: "Graphite"),
                .product(name: "GraphiteResources", package: "Graphite"),
                .product(name: "GraphiteControls", package: "Graphite"),
                .product(name: "GraphiteEvents", package: "Graphite"),
                .product(name: "GraphiteAppearance", package: "Graphite"),
                .product(name: "GraphiteText", package: "Graphite"),
                .product(name: "GraphiteViews", package: "Graphite"),
            ],
            exclude: ["exports.txt"]
        ),
        // WebKitGTK's JavaScriptCore, whose C API is Apple's, and the
        // Objective-C API built on it; or WPE WebKit's (PERRY_JAVASCRIPTCORE).
        .systemLibrary(name: "CJavaScriptCore", pkgConfig: javaScriptCorePackage),
        .target(name: "CPerryJavaScriptCore"),
        .target(
            name: "PerryJavaScriptCore",
            dependencies: ["CJavaScriptCore", "CPerryJavaScriptCore", "PerryInterface", "PerryObjCInterop"],
            plugins: ["PerryProviderPlugin"]
        ),
        // Notification content, triggers and requests, and a center that
        // delivers them to its delegate.
        .target(
            name: "PerryUserNotifications",
            dependencies: ["PerryDesktopNotifications", "PerryInterface", "PerryObjCInterop"],
            plugins: ["PerryProviderPlugin"]
        ),
        .target(
            name: "PerryEventKit",
            dependencies: ["PerryDesktopNotifications", "PerryInterface", "PerryObjCInterop"],
            plugins: ["PerryProviderPlugin"]
        ),
        // CloudKit, with no iCloud account unless MistKit is built in and given a token.
        .target(
            name: "PerryCloudKit",
            dependencies: ["PerryInterface", "PerryObjCInterop"]
                + (mistKit ? [.product(name: "MistKit", package: "MistKit")] : []),
            swiftSettings: mistKit ? [.define("PERRY_MISTKIT")] : [],
            plugins: ["PerryProviderPlugin"]
        ),
        // CoreLocation, over GeoClue's D-Bus API.
        .target(
            name: "PerryCoreLocation",
            dependencies: [
                "CPerryGeometry", "PerryInterface", "PerryObjCInterop",
                .product(name: "DBus", package: "DBus", condition: .when(traits: ["DBus"])),
            ],
            plugins: ["PerryProviderPlugin"]
        ),
        // CoreBluetooth: a central over BlueZ's D-Bus API, or on Android over android.bluetooth, shaped
        // as BlueZ's objects.
        .target(
            name: "PerryCoreBluetooth",
            dependencies: [
                "PerryInterface", "PerryObjCInterop",
                .product(name: "CoreBluetoothPrivate", package: "frameworks"),
                .product(name: "DBus", package: "DBus", condition: .when(traits: ["DBus"])),
            ],
            plugins: ["PerryProviderPlugin"]
        ),
        // CoreMIDI: clients, ports and the system's sources and destinations,
        // over the ALSA sequencer, which libasound is opened for at run time.
        .target(
            name: "PerryCoreMIDI",
            dependencies: [
                "PerryInterface", "PerryObjCInterop",
                .product(name: "MIDI", package: "Media"),
                .product(name: "CoreMIDI", package: "Media")
            ],
            plugins: ["PerryProviderPlugin"]
        ),
        // ImageCaptureCore: the cameras libgphoto2 detects, their sessions,
        // folders and files. CPerryGPhoto opens libgphoto2 at run time.
        .target(
            name: "CPerryGPhoto",
            linkerSettings: [.linkedLibrary("dl")]
        ),
        .target(
            name: "PerryImageCaptureCore",
            dependencies: ["CPerryGPhoto", "PerryInterface", "PerryObjCInterop"],
            plugins: ["PerryProviderPlugin"]
        ),
        // OpenDirectory: users and groups from getpwent and getgrent.
        .target(
            name: "PerryOpenDirectory",
            dependencies: ["PerryInterface", "PerryObjCInterop"],
            plugins: ["PerryProviderPlugin"]
        ),
        // Quartz: Quick Look's preview panel.
        .target(
            name: "PerryQuartz",
            dependencies: ["CPerryGeometry", "PerryInterface", "PerryObjCInterop"],
            plugins: ["PerryProviderPlugin"]
        ),
        // QuickLook: thumbnails of the files ImageIO reads.
        .target(
            name: "PerryQuickLook",
            dependencies: ["CPerryGeometry", "PerryInterface", "PerryObjCInterop"],
            plugins: ["PerryProviderPlugin"]
        ),
        // MediaAccessibility: the caption appearance of a Mac whose captions
        // were never restyled, with colors and fonts from CoreGraphics and
        // CoreText.
        .target(
            name: "PerryMediaAccessibility",
            dependencies: ["PerryInterface", "PerryObjCInterop"],
            plugins: ["PerryProviderPlugin"]
        ),
        // IOBluetooth: the host controller, devices and inquiries over
        // PureSwift's BlueZ clients.
        .target(
            name: "PerryIOBluetooth",
            dependencies: [
                "PerryInterface", "PerryObjCInterop",
                .product(name: "DBus", package: "DBus", condition: .when(traits: ["DBus"])),
                .product(name: "BlueZ", package: "DBus", condition: .when(traits: ["DBus"])),
            ],
            plugins: ["PerryProviderPlugin"]
        ),
        // CoreWLAN and MobileWiFi: Wi-Fi interfaces and scans over
        // NetworkManager's D-Bus API, whose client they share.
        .target(
            name: "PerryNetworkManager",
            dependencies: [.product(name: "DBus", package: "DBus", condition: .when(traits: ["DBus"]))]
        ),
        .target(
            name: "PerryCoreWLAN",
            dependencies: ["PerryInterface", "PerryNetworkManager", "PerryObjCInterop"],
            plugins: ["PerryProviderPlugin"]
        ),
        .target(
            name: "PerryMobileWiFi",
            dependencies: ["PerryInterface", "PerryNetworkManager", "PerryObjCInterop"],
            plugins: ["PerryProviderPlugin"]
        ),
        // MobileDevice: iPhones, iPads and iPod touches over USB, through
        // libimobiledevice, which it opens at run time.
        .target(
            name: "PerryMobileDevice",
            dependencies: ["PerryInterface", "PerryObjCInterop"],
            plugins: ["PerryProviderPlugin"]
        ),
        // MapKit, its map drawn by MapLibre when libPerryMapLibre.so is
        // there: an iOS app's, whose views are UIKit's, and a Mac app's map
        // views, AppKit's, which re-export the rest of it. Both providers'
        // map views share PerryMapKitShared.
        .target(
            name: "PerryMapKitShared",
            dependencies: ["CPerryGeometry", "PerryObjCInterop"]
        ),
        .target(
            name: "PerryMapKit",
            dependencies: ["CPerryGeometry", "PerryInterface", "PerryMapKitShared", "PerryObjCInterop"],
            plugins: ["PerryProviderPlugin"]
        ),
        .target(
            name: "PerryMapKitAppKit",
            dependencies: ["CPerryGeometry", "PerryInterface", "PerryMapKitShared", "PerryObjCInterop"],
            plugins: ["PerryProviderPlugin"]
        ),
        // GameController, over SDL3's gamepads, and CoreMotion, whose
        // attitude is a gamepad's stick.
        .target(
            name: "PerryGameController",
            dependencies: ["CPerryMotion", "PerryInterface", "PerryObjCInterop", .product(name: "SDL3Swift", package: "SDL")],
            plugins: ["PerryProviderPlugin"]
        ),
        // SystemConfiguration's network reachability, always offline, and
        // its variadic SCDynamicStoreKeyCreate's entry point.
        .target(name: "CPerrySystemConfiguration"),
        .target(
            name: "PerrySystemConfiguration",
            dependencies: ["CPerrySystemConfiguration", "PerryInterface", "PerryObjCInterop"],
            plugins: ["PerryProviderPlugin"]
        ),
        // Network.framework and libnetwork (nw_*): TCP, UDP, TLS (through
        // Security's Secure Transport), WebSocket and framers over Linux
        // sockets, listeners, multicast groups, paths and reports.
        .target(name: "CPerryNetwork"),
        .target(
            name: "PerryNetwork",
            dependencies: ["CPerryNetwork", "PerryInterface", "PerryObjCInterop"],
            plugins: ["PerryProviderPlugin"]
        ),
        // IOKit registry and power sources backed by Linux HardwareKit.
        .target(
            name: "PerryIOKit",
            dependencies: [
                "CPerrySCSI", "PerryInterface", "PerryObjCInterop",
                .product(name: "HardwareKit", package: "swift-hardware"),
                .product(name: "HardwareKitDBus", package: "swift-hardware", condition: .when(traits: ["DBus"])),
            ],
            plugins: ["PerryProviderPlugin"]
        ),
        // StoreKit's Objective-C classes, with no App Store.
        .target(
            name: "PerryStoreKit",
            dependencies: ["PerryInterface", "PerryObjCInterop"],
            plugins: ["PerryProviderPlugin"]
        ),
        // PushKit's registry, with no pushes.
        .target(
            name: "PerryPushKit",
            dependencies: ["PerryInterface", "PerryObjCInterop", .product(name: "PushKitPrivate", package: "frameworks")],
            plugins: ["PerryProviderPlugin"]
        ),
        // LocalAuthentication's context, which can evaluate nothing.
        .target(
            name: "PerryLocalAuthentication",
            dependencies: ["PerryInterface", "PerryObjCInterop", .product(name: "LocalAuthenticationPrivate", package: "frameworks")],
            plugins: ["PerryProviderPlugin"]
        ),
        // libate's encoder objects over the ASTC codec.
        .target(
            name: "PerryAppleTextureEncoder",
            dependencies: ["CPerryASTC", "PerryInterface", "PerryObjCInterop"],
            plugins: ["PerryProviderPlugin"]
        ),
        // BackgroundAssets for an app with no asset packs.
        .target(
            name: "PerryBackgroundAssets",
            dependencies: ["PerryInterface", "PerryObjCInterop"],
            plugins: ["PerryProviderPlugin"]
        ),
        // BackgroundTasks' scheduler, which never launches a task.
        .target(
            name: "PerryBackgroundTasks",
            dependencies: ["PerryInterface", "PerryObjCInterop"],
            plugins: ["PerryProviderPlugin"]
        ),
        // MetricKit's manager, with no metrics.
        .target(
            name: "PerryMetricKit",
            dependencies: ["PerryInterface", "PerryObjCInterop"],
            plugins: ["PerryProviderPlugin"]
        ),
        // IOSurface's surfaces, of the process's memory.
        .target(
            name: "PerryIOSurface",
            dependencies: ["PerryInterface", "PerryObjCInterop"],
            plugins: ["PerryProviderPlugin"]
        ),
        // OSLog's store of the messages the process has logged.
        .target(
            name: "PerryOSLog",
            dependencies: ["PerryInterface", "PerryObjCInterop"],
            plugins: ["PerryProviderPlugin"]
        ),
        // WatchConnectivity's session, with no watch.
        .target(
            name: "PerryWatchConnectivity",
            dependencies: ["PerryInterface", "PerryObjCInterop"],
            plugins: ["PerryProviderPlugin"]
        ),
        // DeviceCheck's device and attestation service, neither supported.
        .target(
            name: "PerryDeviceCheck",
            dependencies: ["PerryInterface", "PerryObjCInterop", .product(name: "DeviceCheckPrivate", package: "frameworks")],
            plugins: ["PerryProviderPlugin"]
        ),
        // CallKit's classes, with no telephone.
        .target(
            name: "PerryCallKit",
            dependencies: ["PerryInterface", "PerryObjCInterop"],
            plugins: ["PerryProviderPlugin"]
        ),
        // Intents' classes, with no Siri or Shortcuts.
        .target(
            name: "PerryIntents",
            dependencies: ["PerryInterface", "PerryObjCInterop"],
            plugins: ["PerryProviderPlugin"]
        ),
        // CarPlay's scene session roles, with no car.
        .target(
            name: "PerryCarPlay",
            dependencies: ["PerryInterface", "PerryObjCInterop"],
            plugins: ["PerryProviderPlugin"]
        ),
        // CoreSpotlight's Objective-C classes, with no Spotlight.
        .target(
            name: "PerryCoreSpotlight",
            dependencies: ["PerryInterface", "PerryObjCInterop"],
            plugins: ["PerryProviderPlugin"]
        ),
        // VideoToolbox's functions and keys, with no video codecs.
        .target(
            name: "PerryVideoToolbox",
            dependencies: ["PerryInterface", "PerryObjCInterop"],
            plugins: ["PerryProviderPlugin"]
        ),
        .target(
            name: "PerryPreferencePanes",
            dependencies: ["PerryInterface", "PerryObjCInterop"],
            plugins: ["PerryProviderPlugin"]
        ),
        // GameKit's Objective-C classes, with no Game Center account.
        .target(
            name: "PerryGameKit",
            dependencies: ["PerryInterface", "PerryObjCInterop"],
            plugins: ["PerryProviderPlugin"]
        ),
        // CoreTelephony, with no SIM and no carrier.
        .target(
            name: "PerryCoreTelephony",
            dependencies: ["PerryInterface", "PerryObjCInterop"],
            plugins: ["PerryProviderPlugin"]
        ),
        // MediaPlayer's names, and players with nothing to play.
        .target(
            name: "PerryMediaPlayer",
            dependencies: ["CPerryGeometry", "PerryInterface", "PerryObjCInterop"],
            plugins: ["PerryProviderPlugin"]
        ),
        // AVFoundation's players, assets and video outputs, played through
        // GStreamer, with CoreMedia's times and CoreVideo's pixel buffers.
        .target(
            name: "PerryAVFoundation",
            dependencies: ["CPerryGeometry", "CPerryMedia", "PerryInterface", "PerryObjCInterop"],
            plugins: ["PerryProviderPlugin"]
        ),
        // Core Data over CoreModel: SQLite stores through CoreModel-SQLite,
        // every other store type in memory.
        .target(
            name: "PerryCoreData",
            dependencies: [
                "PerryInterface", "PerryObjCInterop",
                .product(name: "CoreModel", package: "CoreModel"),
                .product(name: "CoreModelSQLite", package: "CoreModel-SQLite"),
            ],
            plugins: ["PerryProviderPlugin"]
        ),
        // CoreGraphics' geometry types, shared by the providers that pass them.
        .target(name: "CPerryGeometry"),
        // CoreMedia's times, which AVFoundation's provider passes.
        .target(name: "CPerryMedia"),
        // CoreMotion's accelerations, quaternions and rotation matrices.
        .target(name: "CPerryMotion"),
        // Entry points for programs' OpenGL ES calls, which give the calling
        // thread its context.
        .target(name: "CPerryOpenGL", dependencies: ["PerryInterface"]),
        // CoreGraphics: exported constants, and geometry in Swift.
        .target(name: "CPerryCoreGraphics", dependencies: ["CPerryGeometry"]),
        // A decoder for ASTC's LDR blocks, for ImageIO and the texture encoder.
        .target(name: "CPerryASTC"),
        // ImageIO's codecs over Linux's image libraries.
        .target(
            name: "CPerryImageIO",
            dependencies: ["CPerryASTC"],
            linkerSettings: [.linkedLibrary("png"), .linkedLibrary("jpeg"), .linkedLibrary("gif"), .linkedLibrary("webp"),
                             .linkedLibrary("heif"), .linkedLibrary("z")]
        ),
        // CoreGraphics' images, colors and bitmap contexts, which draw
        // through Silica's Cairo renderer, and ImageIO.
        .target(
            name: "PerryCoreGraphics",
            dependencies: ["CPerryCoreGraphics", "CPerryGeometry", "CPerryImageIO", "PerryInterface", "PerryObjCInterop",
                           .product(name: "SilicaCairo", package: "Silica"), .product(name: "Cairo", package: "Cairo"),
                           .product(name: "CoreGraphicsPrivate", package: "frameworks"),
                           .product(name: "FontConfig", package: "FontConfig"), .product(name: "SDL3Swift", package: "SDL")],
            plugins: ["PerryProviderPlugin"]
        ),
        // Core Animation: the layer tree UIKit's views are backed by, drawn
        // through CoreGraphics and composited on the GPU, and its animations.
        .target(
            name: "PerryQuartzCore",
            dependencies: ["CPerryGeometry", "PerryInterface", "PerryObjCInterop", .product(name: "SDL3Swift", package: "SDL"),
                           .product(name: "CacaoRender", package: "Cacao"), .product(name: "CacaoSDLRenderer", package: "Cacao"),
                           .product(name: "QuartzCorePrivate", package: "frameworks")],
            plugins: ["PerryProviderPlugin"]
        ),
        // Core Text's lines, runs and typesetters, over SwiftText, which
        // AppKit's and UIKit's providers share.
        .target(
            name: "PerryCoreTextShared",
            dependencies: ["CPerryGeometry", "PerryInterface", "PerryObjCInterop", .product(name: "SwiftText", package: "swift-text")]
        ),
        // UIKit, a client of libobjc's C API and Foundation's classes.
        .target(
            name: "PerryUIKit",
            dependencies: ["CPerryGeometry", "CPerryOpenGL", "PerryAssetCatalog", "PerryCoreTextShared", "PerryInterface", "PerryLayoutSolver", "PerryObjCInterop",
                           "PerryScrollPhysics", .product(name: "SDL3Swift", package: "SDL"), .product(name: "WPEWebKit", package: "WebKit")],
            plugins: ["PerryProviderPlugin"]
        ),
        // SceneKit, SpriteKit and GameplayKit: one provider, as SceneKit draws
        // SpriteKit's scenes as overlays and materials. Its nodes are
        // UIResponders in an iOS app and NSResponders in a Mac app, and its
        // views UIViews or NSViews. It draws with OpenGL ES: UIKit's contexts
        // in an iOS app, an EGL context of its own in a Mac app. SpriteKit's
        // physics, keyframes and particles are swift-sprite's, and the decisions
        // SpriteKit makes of them (units, transitions, tile patterns) the frameworks' SpriteKitPrivate's.
        .target(
            name: "PerrySceneKit",
            dependencies: ["CPerryGeometry", "PerryInterface", "PerryObjCInterop", .product(name: "SpriteCore", package: "swift-sprite"),
                           .product(name: "SpritePhysics", package: "swift-sprite"), .product(name: "SpriteKitPrivate", package: "frameworks")],
            plugins: ["PerryProviderPlugin"]
        ),
        // The desktop's appearance for AppKit: light or dark, accent and
        // contrast, from the settings portal through Cacao's portal client,
        // with its changes.
        .target(
            name: "PerryDesktopAppearance",
            dependencies: [.product(name: "CacaoDBus", package: "Cacao", condition: .when(traits: ["DBus"]))]
        ),
        // A Mac app's main menu in the desktop's global menu bar: NSMenu's
        // items as dbusmenu's, served with Cacao's exporter, found by the
        // app's app_id and tied to windows with the appmenu protocol.
        .target(
            name: "PerryDesktopMenus",
            dependencies: [.product(name: "CacaoDBusMenu", package: "Cacao", condition: .when(traits: ["DBus"])), .product(name: "CacaoWayland", package: "Cacao"),
                           .product(name: "DBus", package: "DBus", condition: .when(traits: ["DBus"]))]
        ),
        // A Mac app's icon in the desktop's dock: its badge, progress and
        // requests for attention, sent as com.canonical.Unity.LauncherEntry.
        .target(
            name: "PerryDesktopDock",
            dependencies: [.product(name: "CacaoDBusMenu", package: "Cacao", condition: .when(traits: ["DBus"])), .product(name: "DBus", package: "DBus", condition: .when(traits: ["DBus"]))]
        ),
        // A Mac app's notifications on the desktop, through its notification
        // server, org.freedesktop.Notifications.
        .target(
            name: "PerryDesktopNotifications",
            dependencies: [.product(name: "DBus", package: "DBus", condition: .when(traits: ["DBus"]))]
        ),
        // A Mac app's status items on the desktop, as Cacao's menu bar's own
        // or as StatusNotifierItems, with their menus served as dbusmenu's,
        // and their windows placed under them by Cacao's compositor.
        .target(
            name: "PerryDesktopStatusItems",
            dependencies: [.product(name: "CacaoDBusMenu", package: "Cacao", condition: .when(traits: ["DBus"])), .product(name: "CacaoWayland", package: "Cacao"),
                           .product(name: "DBus", package: "DBus", condition: .when(traits: ["DBus"]))]
        ),
        // AppKit: variadic entry points.
        .target(name: "CPerryAppKit"),
        // AppKit, a client of libobjc's C API and Foundation's classes, whose
        // views are backed by QuartzCore's layers.
        .target(
            name: "PerryAppKit",
            dependencies: ["CPerryAppKit", "CPerryGeometry", "PerryAssetCatalog", "PerryCoreTextShared", "PerryDesktopAppearance", .target(name: "PerryDesktopDock", condition: .when(traits: ["DBus"])), .target(name: "PerryDesktopMenus", condition: .when(traits: ["DBus"])), .target(name: "PerryDesktopStatusItems", condition: .when(traits: ["DBus"])), "PerryInterface",
                           "PerryObjCInterop", .product(name: "CacaoDBus", package: "Cacao", condition: .when(traits: ["DBus"])),
                           .product(name: "CacaoDBusMenu", package: "Cacao", condition: .when(traits: ["DBus"])), .product(name: "SDL3Swift", package: "SDL"),
                           .product(name: "GraphiteCore", package: "Graphite"), .product(name: "GraphiteEvents", package: "Graphite"),
                           .product(name: "GraphiteSound", package: "Graphite"),
                           .product(name: "AppKitPrivate", package: "frameworks")],
            plugins: ["PerryProviderPlugin"]
        ),
        // TunkiPlatform's Linux library, as the libTunkiPlatform.dylib that the native AppKit opens.
        .target(
            name: "PerryTunkiPlatform",
            dependencies: [.product(name: "TunkiPlatformLinux", package: "Platform")]
        ),
        // Metal's declarations of metal2vulkan's C ABI, and its loader:
        // metal2vulkan (LGPL) is a separate library opened at run time.
        .target(name: "CPerryMetal"),
        // Compiles Metal Shading Language source with a stock clang, run as a
        // program, to a library metal2vulkan loads.
        .target(name: "PerryShaderCompiler"),
        // Metal over metal2vulkan's Metal API on Vulkan.
        .target(
            name: "PerryMetal",
            dependencies: ["CPerryGeometry", "CPerryMetal", "PerryInterface", "PerryObjCInterop", "PerryShaderCompiler"],
            plugins: ["PerryProviderPlugin"]
        ),
        // Model I/O's simd values, as its methods pass them.
        .target(name: "CPerryModelIO"),
        // Model I/O: vertex descriptors, mesh buffers, meshes and their
        // generators, materials, transforms, animated values and assets,
        // which load and export Wavefront OBJ files. Its peers are moving onto
        // SceneModel, family by family.
        .target(
            name: "PerryModelIO",
            dependencies: ["CPerryModelIO", "PerryInterface", "PerryObjCInterop",
                           .product(name: "SceneCore", package: "swift-scene"),
                           .product(name: "SceneModel", package: "swift-scene")],
            plugins: ["PerryProviderPlugin"]
        ),
        // Generates a provider's perry_provider_startup and perry_provider_symbol
        // from its Objective-C declarations.
        .executableTarget(
            name: "PerryProviderGenerator",
            dependencies: [
                .product(name: "SwiftSyntax", package: "swift-syntax"),
                .product(name: "SwiftParser", package: "swift-syntax"),
            ]
        ),
        .plugin(
            name: "PerryProviderPlugin",
            capability: .buildTool(),
            dependencies: ["PerryProviderGenerator"]
        ),
        .testTarget(
            name: "PerryLoaderTests",
            dependencies: ["PerryLoaderCore", "PerryShaderCompiler"]
        ),
        .testTarget(
            name: "PerryShaderCompilerTests",
            dependencies: ["PerryShaderCompiler"]
        ),
        .testTarget(
            name: "PerryAssetCatalogTests",
            dependencies: ["PerryAssetCatalog"]
        ),
        // The tests of the portable AppKit logic the AppKit provider is built
        // on, from TunkiOS/frameworks, run here against the version Perry uses.
        .testTarget(
            name: "AppKitPrivateTests",
            dependencies: [.product(name: "AppKitPrivate", package: "frameworks")],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "PerryDesktopAppearanceTests",
            dependencies: ["PerryDesktopAppearance", .product(name: "CacaoDBus", package: "Cacao", condition: .when(traits: ["DBus"])), .product(name: "DBus", package: "DBus", condition: .when(traits: ["DBus"]))]
        ),
        .testTarget(
            name: "PerryDesktopMenusTests",
            dependencies: ["PerryDesktopMenus", .product(name: "CacaoDBusMenu", package: "Cacao", condition: .when(traits: ["DBus"])), .product(name: "DBus", package: "DBus", condition: .when(traits: ["DBus"]))]
        ),
        .testTarget(
            name: "PerryDesktopDockTests",
            dependencies: ["PerryDesktopDock", .product(name: "CacaoDBusMenu", package: "Cacao", condition: .when(traits: ["DBus"])), .product(name: "DBus", package: "DBus", condition: .when(traits: ["DBus"]))]
        ),
        .testTarget(
            name: "PerryDesktopNotificationsTests",
            dependencies: ["PerryDesktopNotifications", .product(name: "DBus", package: "DBus", condition: .when(traits: ["DBus"]))]
        ),
        .testTarget(
            name: "PerryDesktopStatusItemsTests",
            dependencies: ["PerryDesktopStatusItems", .product(name: "CacaoDBusMenu", package: "Cacao", condition: .when(traits: ["DBus"])), .product(name: "DBus", package: "DBus", condition: .when(traits: ["DBus"]))]
        ),
    ]
)

// The portable framework modules have no dependency on Perry's Objective-C
// runtime. Use the same implementation behind both frameworks' ABI adapters:
// the Darwin submodule's, or the checkout PERRY_FRAMEWORKS_PATH names.
package.dependencies.append(.package(name: "frameworks", path: Context.environment["PERRY_FRAMEWORKS_PATH"] ?? "Darwin", traits: []))

// CoreMIDI uses Media's MIDI transport. The other Media providers are optional.
package.dependencies.append(.package(url: "https://github.com/PureSwift/Media.git", branch: "master"))

if Context.environment["PERRY_MEDIA"] == "1" || Context.environment["PERRY_COREVIDEO"] == "1" {
    if let index = package.targets.firstIndex(where: { $0.name == "PerryAVFoundation" }) {
        package.targets[index].dependencies.append(.product(name: "MediaCore", package: "Media"))
        package.targets[index].swiftSettings = (package.targets[index].swiftSettings ?? []) + [.define("PERRY_MEDIA")]
    }
    package.targets.append(.testTarget(name: "PerryMediaTimeBridgeTests",
                                       dependencies: ["PerryAVFoundation", "CPerryMedia"]))
}

// CoreVideo is a Linux-only Media product. Its use is separately opt-in so
// system images can install that product before enabling the provider.
if Context.environment["PERRY_COREVIDEO"] == "1",
   let index = package.targets.firstIndex(where: { $0.name == "PerryAVFoundation" }) {
    package.targets[index].dependencies.append(.product(name: "CoreVideo", package: "Media"))
    package.targets[index].swiftSettings = (package.targets[index].swiftSettings ?? []) + [.define("PERRY_COREVIDEO")]
    package.targets.append(.testTarget(name: "PerryMediaPixelBufferTests", dependencies: ["PerryAVFoundation"]))
}

// AudioFormat, AudioConverter and AudioFile can use Media's Linux AudioToolbox implementation
// independently of AVFoundation. Other entry points retain their existing backend.
if mediaAudioToolbox, let index = package.targets.firstIndex(where: { $0.name == "PerryAudioToolbox" }) {
    package.targets[index].cSettings = (package.targets[index].cSettings ?? []) + [.define("PERRY_MEDIA_AUDIO_TOOLBOX")]
    package.targets.append(.target(name: "PerryMediaAudioBridge",
                                   dependencies: [.product(name: "AudioToolbox", package: "Media")]))
    package.targets.append(.testTarget(name: "PerryMediaAudioFormatTests",
                                       dependencies: ["PerryMediaAudioBridge", .product(name: "CoreAudioTypes", package: "Media"), .product(name: "AudioToolbox", package: "Media")]))
}

// PERRY_SYSTEM_PACKAGES=1 builds against the Swift libraries a system image (Buildroot) installs as shared
// libraries in the compiler's resource directory, rather than compiling a copy of each package into every
// provider that uses it: the modules are found where the compiler finds its own, and the libraries are linked
// by name. swift-syntax stays a package, as macros run on the machine doing the build; so do swift-sprite,
// which one provider uses, and MistKit, which brings its own swift-crypto.
if Context.environment["PERRY_SYSTEM_PACKAGES"] == "1" {
    let packaged = Set(["swift-syntax", "swift-sprite", "mistkit", "frameworks"] + (mistKit ? ["swift-crypto"] : []))
    func identity(_ dependency: Package.Dependency) -> String? {
        guard case .sourceControl(_, let location, _) = dependency.kind else { return nil }
        var name = Substring(location.split(separator: "/").last ?? "")
        if name.hasSuffix(".git") { name = name.dropLast(4) }
        return name.lowercased()
    }
    package.dependencies.removeAll { dependency in
        identity(dependency).map { !packaged.contains($0) } ?? false
    }
    for index in package.targets.indices {
        var libraries: [LinkerSetting] = []
        package.targets[index].dependencies.removeAll { dependency in
            guard case .productItem(let name, let packageName?, _, _) = dependency,
                  !packaged.contains(packageName.lowercased()) else { return false }
            libraries.append(.linkedLibrary(name))
            return true
        }
        if !libraries.isEmpty {
            package.targets[index].linkerSettings = (package.targets[index].linkerSettings ?? []) + libraries
        }
    }
}

// swift-java, which swift-hardware asks for on every platform and Perry's Android libraries use. Cacao asks for
// swift-syntax 604 and Perry for swift-subprocess 1.0, which swiftlang's main doesn't accept yet: PureSwift's fork does
// (swiftlang/swift-java#1011). PERRY_ANDROID_SWIFTJAVA is a local copy to build against instead.
if let swiftJava = Context.environment["PERRY_ANDROID_SWIFTJAVA"] {
    package.dependencies.append(.package(path: swiftJava))
} else {
    package.dependencies.append(.package(url: "https://github.com/PureSwift/swift-java.git", branch: "main"))
}

// swift-android-native, which Perry's Android libraries use and PureSwift/Android (through swift-hardware) asks for
// on every platform. Its 2.1.1 adds an AndroidMedia target, which PureSwift/Android also has, and target names must
// be unique in a package graph: stay on 2.1.0 until one of them renames it.
package.dependencies.append(.package(url: "https://github.com/swift-android-sdk/swift-android-native.git", exact: "2.1.0"))

// PERRY_ANDROID=1 keeps the loader and the libraries it runs on, for the Swift SDK for Android: SwiftPM
// checks every target and product, and the rest need Linux libraries Android does not have.
if Context.environment["PERRY_ANDROID"] == "1" {
    // PERRY_ANDROID_PROVIDERS adds targets, comma separated, as the port grows past the loader.
    let more = (Context.environment["PERRY_ANDROID_PROVIDERS"] ?? "").split(separator: ",").map(String.init)
    let roots = ["PerryLoader", "PerrySystem", "PerryObjC", "PerryDispatch"] + more
    var kept = Set<String>()
    var pending = roots
    while let name = pending.popLast() {
        guard kept.insert(name).inserted, let target = package.targets.first(where: { $0.name == name }) else { continue }
        for dependency in target.dependencies {
            switch dependency {
            case .targetItem(let name, _), .byNameItem(let name, _): pending.append(name)
            default: break
            }
        }
        for usage in target.plugins ?? [] {
            if case .plugin(let name, nil) = usage { pending.append(name) }
        }
    }
    package.targets.removeAll { !kept.contains($0.name) }
    // The Swift targets import Glibc, which Android calls Android: Sources/AndroidGlibc is a module of that name.
    for target in package.targets where (target.type == .regular || target.type == .executable) && target.name != "PerryProviderGenerator" {
        let sources = Context.packageDirectory + "/" + (target.path ?? "Sources/" + target.name)
        let files = (try? FileManager.default.contentsOfDirectory(atPath: sources)) ?? []
        if files.contains(where: { $0.hasSuffix(".swift") }) {
            target.dependencies.append("Glibc")
        }
    }
    package.targets.append(.target(name: "Glibc", path: "Sources/AndroidGlibc"))
    // CoreBluetooth calls the app's Java class (Android/App/PerryBluetooth.java) through JNI.
    if let bluetooth = package.targets.first(where: { $0.name == "PerryCoreBluetooth" }) {
        package.targets.append(.target(name: "CPerryAndroidBluetooth"))
        bluetooth.dependencies.append("CPerryAndroidBluetooth")
        kept.insert("CPerryAndroidBluetooth")
    }
    // Logging goes to logcat through swift-android-native's AndroidLogging: NSLog, CFLog, os_log and AppKit's warnings.
    for target in package.targets where ["PerryFoundation", "PerryDispatch", "PerryAppKit"].contains(target.name) {
        target.dependencies.append(.product(name: "AndroidLogging", package: "swift-android-native", condition: .when(traits: ["Android"])))
    }
    // swift-cmark is a package here, in place of the system library the Linux image provides.
    if package.targets.contains(where: { $0.name == "CCmarkGFM" }) {
        package.targets.removeAll { $0.name == "CCmarkGFM" }
        package.dependencies.append(.package(url: "https://github.com/swiftlang/swift-cmark.git", branch: "gfm"))
        for target in package.targets {
            let uses = target.dependencies.contains { dependency in
                if case .targetItem("CCmarkGFM", _) = dependency { return true }
                if case .byNameItem("CCmarkGFM", _) = dependency { return true }
                return false
            }
            guard uses else { continue }
            target.dependencies.removeAll { dependency in
                if case .targetItem("CCmarkGFM", _) = dependency { return true }
                if case .byNameItem("CCmarkGFM", _) = dependency { return true }
                return false
            }
            target.dependencies += [.product(name: "cmark-gfm", package: "swift-cmark"),
                                    .product(name: "cmark-gfm-extensions", package: "swift-cmark")]
        }
    }
    // Socket leaves UnixSocketAddress out on Android, which D-Bus needs: PERRY_ANDROID_SOCKET is a copy with it.
    if let socket = Context.environment["PERRY_ANDROID_SOCKET"] {
        package.dependencies.removeAll { dependency in
            guard case .sourceControl(_, let location, _) = dependency.kind else { return false }
            return location.lowercased().hasSuffix("/socket.git") || location.lowercased().hasSuffix("/socket")
        }
        package.dependencies.append(.package(path: socket))
    }
    // Cacao's Wayland code needs a compositor: PERRY_ANDROID_CACAO is a copy whose CacaoWayland offers no protocol.
    if let cacao = Context.environment["PERRY_ANDROID_CACAO"] {
        package.dependencies.removeAll { dependency in
            guard case .sourceControl(_, let location, _) = dependency.kind else { return false }
            return location.lowercased().hasSuffix("/cacao.git") || location.lowercased().hasSuffix("/cacao")
        }
        package.dependencies.append(.package(path: cacao))
    }
    // Silica's conditions leave Android out of its Cairo renderer: PERRY_ANDROID_SILICA is a copy with .android added.
    if let silica = Context.environment["PERRY_ANDROID_SILICA"] {
        package.dependencies.removeAll { dependency in
            guard case .sourceControl(_, let location, _) = dependency.kind else { return false }
            return location.lowercased().contains("/silica")
        }
        package.dependencies.append(.package(path: silica))
    }
    // CoreWLAN and MobileWiFi on Android: android.net.wifi.WifiManager through AndroidKit's bindings (swift-java).
    // PERRY_ANDROID_ANDROIDKIT is a local checkout of PureSwift/Android, for building against one.
    if let androidKit = Context.environment["PERRY_ANDROID_ANDROIDKIT"] {
        package.dependencies.append(.package(path: androidKit))
    } else {
        package.dependencies.append(.package(url: "https://github.com/PureSwift/Android.git", branch: "master"))
    }
    // AppKit's native views on Android (AndroidViewHost) call Android's View classes through swift-java.
    for target in package.targets where target.name == "PerryAppKit" {
        target.dependencies.append(.product(name: "SwiftJavaStatic", package: "swift-java"))
    }
    for target in package.targets where target.name == "PerryNetworkManager" {
        target.dependencies += [
            .product(name: "SwiftJavaStatic", package: "swift-java"),
            .product(name: "AndroidNet", package: "Android"), .product(name: "AndroidContent", package: "Android"),
            .product(name: "AndroidApp", package: "Android"), .product(name: "AndroidJava", package: "Android"),
            .product(name: "AndroidContext", package: "swift-android-native"),
        ]
    }
    // JavaScriptCore runs on Android's JavaScript engine (Jetpack's androidx.javascriptengine) over JNI.
    if kept.contains("PerryJavaScriptCore") {
        package.targets.append(.target(name: "CPerryJavaScriptEngine"))
        package.targets.first { $0.name == "PerryJavaScriptCore" }?.dependencies.append("CPerryJavaScriptEngine")
    }
    // D-Bus is the desktop's; Android's services replace it. Targets that use it get stubs with the same API.
    for target in package.targets where target.name == "PerryDesktopNotifications" {
        target.path = "Sources/AndroidStubs/PerryDesktopNotifications"
        target.dependencies.removeAll()
    }
    // The C targets get Sources/AndroidCompat/perry_android.h in every file. PerrySystem has its own shims.
    let compat = Context.packageDirectory + "/Sources/AndroidCompat/perry_android.h"
    for target in package.targets where target.type != .macro && target.name != "PerrySystem" && target.name != "Glibc" {
        let directory = Context.packageDirectory + "/" + (target.path ?? "Sources/" + target.name)
        let files = (try? FileManager.default.subpathsOfDirectory(atPath: directory)) ?? []
        if files.contains(where: { $0.hasSuffix(".c") || $0.hasSuffix(".m") }) {
            target.cSettings = (target.cSettings ?? []) + [.unsafeFlags(["-include", compat])]
        }
        if files.contains(where: { $0.hasSuffix(".cpp") || $0.hasSuffix(".mm") }) {
            target.cxxSettings = (target.cxxSettings ?? []) + [.unsafeFlags(["-include", compat])]
        }
    }
    package.products.removeAll { product in
        let targets = (product as? Product.Library)?.targets ?? (product as? Product.Executable)?.targets ?? []
        return targets.contains { !kept.contains($0) }
    }
    var packages = Set<String>()
    for target in package.targets {
        for dependency in target.dependencies {
            if case .productItem(_, let name, _, _) = dependency, let name { packages.insert(name.lowercased()) }
            if case .byNameItem(let name, _) = dependency { packages.insert(name.lowercased()) }
        }
        for usage in target.plugins ?? [] {
            if case .plugin(_, let name?) = usage { packages.insert(name.lowercased()) }
        }
    }
    package.dependencies.removeAll { dependency in
        guard case .sourceControl(_, let location, _) = dependency.kind else { return false }
        var name = Substring(location.split(separator: "/").last ?? "")
        if name.hasSuffix(".git") { name = name.dropLast(4) }
        return !packages.contains(name.lowercased())
    }
}

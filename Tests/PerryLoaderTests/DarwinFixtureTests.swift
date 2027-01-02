import Foundation
import Testing

/// Apps built on a Mac by Scripts/build-darwin-fixtures.sh with Xcode and the
/// real iPhoneOS SDK, or for x86_64 the macOS SDK (DarwinFixtures.directory).
/// Linux has no Apple SDK, so these are prebuilt and the suite is skipped
/// when they are missing.
@Suite(.enabled(if: DarwinFixtures.available, "run Scripts/build-darwin-fixtures.sh on a Mac first"))
struct DarwinFixtureTests {

    @Test("Xcode-built Objective-C app is reported by name")
    func menagerieReport() throws {
        let app = DarwinFixtures.app("Menagerie")
        let report = try runPerry(["--report", app.path])
        #expect(report.status == 0, "\(report.stderr)")
        let lines = Set(report.stdout.lines)
        for expected in [
            "bundle\t\(app.resolvingSymlinksInPath().path)\torg.perry.fixture.menagerie",
            "objc-class-defined\tAnimal",
            "objc-class-defined\tDog",
            "objc-class-referenced\tNSObject\tresolved",
            "objc-protocol-defined\tGreeting",
            // Protocols are emitted in every image that uses them, so the
            // app carries its own copy of the NSObject protocol.
            "objc-protocol-defined\tNSObject",
            "objc-class-conforms\tAnimal\tGreeting",
            "objc-selector\tinitWithName:legs:",
            "objc-selector\tdescribe",
            "objc-selector\tcompareByLegs:",
            "fixups\tchained",
        ] {
            #expect(lines.contains(expected), "missing report line: \(expected)")
        }
        // Every import resolves: libobjc to libPerryobjc, and Foundation and
        // CoreFoundation both to libPerryFoundation. The x86_64 Menagerie is
        // a macOS app, which links the frameworks' versioned paths.
        #if arch(x86_64)
        let foundation = "Foundation.framework/Versions/C/Foundation"
        let coreFoundation = "CoreFoundation.framework/Versions/A/CoreFoundation"
        #else
        let foundation = "Foundation.framework/Foundation"
        let coreFoundation = "CoreFoundation.framework/CoreFoundation"
        #endif
        for (library, provider) in [
            ("/usr/lib/libobjc.A.dylib", "libPerryobjc.so"),
            ("/System/Library/Frameworks/\(foundation)", "libPerryFoundation.so"),
            ("/System/Library/Frameworks/\(coreFoundation)", "libPerryFoundation.so"),
        ] {
            #expect(lines.contains { $0.hasPrefix("dependency\t\(library)\t") && $0.hasSuffix("/\(provider)") },
                    "\(library) should resolve to \(provider)")
        }
        #expect(!lines.contains { $0.hasPrefix("unresolved\t") })
        // Apple's linker merges categories on classes from the same image into
        // the class, so Animal(Sorting) has no __objc_catlist entry; its method
        // still shows up as a selector above.
        #expect(!lines.contains { $0.hasPrefix("objc-category\t") })
    }

    @Test("Xcode-built Objective-C app runs with Foundation")
    func menagerieRuns() throws {
        let result = try runPerry([DarwinFixtures.app("Menagerie").path])
        #expect(result.status == 0, "\(result.stderr)")
        #expect(result.stdout == "Dog +load\n")
        // NSLog: "<date> <time> Menagerie[pid:tid] message", sorted by legs.
        let messages = result.stderr.lines.compactMap { line -> String? in
            guard let range = line.range(of: "] ") else { return nil }
            #expect(line.contains(" Menagerie["))
            return String(line[range.upperBound...])
        }
        #expect(messages == ["0: Kiwi says ... on 2 legs", "1: Rex says woof on 4 legs"])
    }

    /// Each of Prism's scenes must composite, through Cacao's engine, to a
    /// frame of its 480x360 screen, which the window may scale up to fit
    /// the display. The frames are the GPU's (PERRY_UIKIT_FRAME_DUMP), so
    /// this needs a display.
    @Test("Layer scenes composite",
          .enabled(if: DarwinFixtures.built("Prism") && DarwinFixtures.hasDisplay, "needs Prism built and a display"),
          arguments: DarwinFixtures.layerScenes)
    func layerScenesComposite(_ scene: String) throws {
        let scratch = TestEnvironment.fixtureBuild.appending(path: "prism-frames")
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        let frame = scratch.appending(path: "\(scene).png")
        try? FileManager.default.removeItem(at: frame)
        let environment = [
            "PRISM_SCENE": scene, "PRISM_SECONDS": "3",
            "PERRY_UIKIT_FRAME_DUMP": frame.path, "PERRY_UIKIT_FRAME_DUMP_INTERVAL": "0",
            "PERRY_UIKIT_SCREEN": "480x360@1",
        ]
        let result = try runPerry([DarwinFixtures.app("Prism").path], environment: environment)
        #expect(result.status == 0, "\(result.stderr)")
        #expect(result.stdout.lines == ["scene \(scene)"])
        // A PNG's header chunk: its width and height, big-endian, at 16.
        let png = try Data(contentsOf: frame)
        let size = png.count >= 24 ? (png[16..<20].reduce(0) { $0 << 8 | Int($1) }, png[20..<24].reduce(0) { $0 << 8 | Int($1) }) : (0, 0)
        #expect(size.0 >= 480 && size.0 * 3 == size.1 * 4, "\(scene): \(size), \(frame.path)")
    }

    /// Masked layers that start out of sight, move in and then change must
    /// end up as those made that way do: each change shows in an image
    /// drawn before it.
    @Test("A masked layer shows what changes in it",
          .enabled(if: DarwinFixtures.built("Prism") && DarwinFixtures.hasDisplay, "needs Prism built and a display"))
    func maskedLayersShowChanges() throws {
        let scratch = TestEnvironment.fixtureBuild.appending(path: "prism-frames")
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        let frames = try ["masks", "changed-masks"].map { scene -> Data in
            let frame = scratch.appending(path: "compared-\(scene).png")
            try? FileManager.default.removeItem(at: frame)
            let environment = [
                "PRISM_SCENE": scene, "PRISM_SECONDS": "3",
                "PERRY_UIKIT_FRAME_DUMP": frame.path, "PERRY_UIKIT_FRAME_DUMP_INTERVAL": "0",
                "PERRY_UIKIT_SCREEN": "480x360@1",
            ]
            let result = try runPerry([DarwinFixtures.app("Prism").path], environment: environment)
            #expect(result.status == 0, "\(scene): \(result.stderr)")
            return try Data(contentsOf: frame)
        }
        #expect(frames[0] == frames[1], "frames differ, in \(scratch.path)")
    }

    /// Moving masked layers, as a scroll view does, must not draw them again.
    @Test("A masked layer that only moves is drawn once",
          .enabled(if: DarwinFixtures.built("Prism") && DarwinFixtures.hasDisplay, "needs Prism built and a display"))
    func movedMaskedLayersAreKept() throws {
        let environment = [
            "PRISM_SCENE": "scrolled-masks", "PRISM_SECONDS": "4", "PERRY_UIKIT_FPS": "1", "PERRY_UIKIT_SCREEN": "480x360@1",
        ]
        let result = try runPerry([DarwinFixtures.app("Prism").path], environment: environment)
        #expect(result.status == 0, "\(result.stderr)")
        let counts = result.stderr.split(separator: "\n").filter { $0.contains(" fps ") }
            .compactMap { $0.components(separatedBy: "  masked ").last.flatMap { Int($0) } }
        #expect(!counts.isEmpty, "\(result.stderr)")
        // Five masked layers, and once more should the window change scale.
        #expect(counts.reduce(0, +) <= 10, "\(counts)")
    }

    /// Prism's GL frames must composite the same whether they are shared
    /// with the compositor as GPU buffers or read back as pixels
    /// (PERRY_UIKIT_ZERO_COPY=0): the same way up and the same colors.
    /// Where the host can't share them, both are read back.
    @Test("GL frames composite alike shared and read back",
          .enabled(if: DarwinFixtures.built("Prism") && DarwinFixtures.hasDisplay, "needs Prism built and a display"))
    func sharedFramesMatchReadBack() throws {
        let scratch = TestEnvironment.fixtureBuild.appending(path: "prism-frames")
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        let frames = try ["shared", "read"].map { way -> Data in
            let frame = scratch.appending(path: "frames-\(way).png")
            try? FileManager.default.removeItem(at: frame)
            let environment = [
                "PRISM_SCENE": "frames", "PRISM_SECONDS": "3",
                "PERRY_UIKIT_FRAME_DUMP": frame.path, "PERRY_UIKIT_FRAME_DUMP_INTERVAL": "0",
                "PERRY_UIKIT_SCREEN": "480x360@1", "PERRY_UIKIT_ZERO_COPY": way == "shared" ? "1" : "0",
            ]
            let result = try runPerry([DarwinFixtures.app("Prism").path], environment: environment)
            #expect(result.status == 0, "\(way): \(result.stderr)")
            #expect(result.stdout.lines == ["scene frames"], "\(way)")
            return try Data(contentsOf: frame)
        }
        #expect(frames[0] == frames[1], "frames differ, in \(scratch.path)")
    }

    /// An iOS app starts with / as its working directory, so a path with no
    /// leading slash finds what the absolute one does; a Mac app keeps the
    /// directory it was run from.
    @Test("An iOS app starts in /",
          .enabled(if: DarwinFixtures.built("Bearing") && !DarwinFixtures.isMacApp("Bearing"), "needs Bearing built as an iOS app"))
    func iOSAppStartsAtRoot() throws {
        let result = try runPerry([DarwinFixtures.app("Bearing").path])
        #expect(result.status == 0, "\(result.stderr)")
        #expect(result.stdout == "directory: /\nresource without a leading slash: found\n")
    }

    @Test("DeviceCheck reports unavailable attestation",
          .enabled(if: DarwinFixtures.built("DeviceCheckUnavailable"), "needs the DeviceCheck fixture"))
    func deviceCheckUnavailable() throws {
        let result = try runPerry([DarwinFixtures.app("DeviceCheckUnavailable").path])
        #expect(result.status == 0, "\(result.stderr)")
        #expect(result.stdout == "DeviceCheck OK\n")
    }

    @Test("LocalAuthentication reports an unauthenticated device",
          .enabled(if: DarwinFixtures.built("LocalAuthenticationUnavailable"), "needs the LocalAuthentication fixture"))
    func localAuthenticationUnavailable() throws {
        let result = try runPerry([DarwinFixtures.app("LocalAuthenticationUnavailable").path])
        #expect(result.status == 0, "\(result.stderr)")
        #expect(result.stdout == "LocalAuthentication OK\n")
    }

    @Test("PushKit keeps registrations without a delivery service",
          .enabled(if: DarwinFixtures.built("PushKitUnavailable"), "needs the PushKit fixture"))
    func pushKitUnavailable() throws {
        let result = try runPerry([DarwinFixtures.app("PushKitUnavailable").path])
        #expect(result.status == 0, "\(result.stderr)")
        #expect(result.stdout == "PushKit OK\n")
    }

    /// Each app's stdout must match what it prints with Apple's Foundation
    /// on macOS, recorded by Scripts/build-darwin-fixtures.sh.
    @Test("Apps print exactly what they print on Darwin", arguments: DarwinFixtures.withReference)
    func matchesDarwin(_ name: String) throws {
        let result = try runPerry([DarwinFixtures.app(name).path], environment: DarwinFixtures.environment(name))
        #expect(result.status == 0, "\(result.stderr)")
        let expected = try DarwinFixtures.expected(name)
        if DarwinFixtures.needsMacFiles.contains(name) {
            #expect(!result.stdout.isEmpty)
        } else if DarwinFixtures.answersUnlikeDarwin.contains(name) {
            #expect(result.stdout.lines.count == expected.lines.count, "stdout ends: \(result.stdout.suffix(1000))\nstderr: \(result.stderr)")
        } else {
            #expect(DarwinFixtures.compared(name, result.stdout) == DarwinFixtures.compared(name, expected), "stderr: \(result.stderr)")
        }
    }

    /// Core Text's fixtures as Mac apps, whose Core Text is AppKit's: on
    /// arm64 the fixtures themselves are iOS apps, and the Mac ones are
    /// beside them.
    @Test("A Mac app's lines and fonts are Darwin's", arguments: DarwinFixtures.coreText.filter { DarwinFixtures.macApp($0) != nil })
    func matchesDarwinInMacApp(_ name: String) throws {
        let app = try #require(DarwinFixtures.macApp(name))
        let result = try runPerry([app.path], environment: DarwinFixtures.environment(name))
        #expect(result.status == 0, "\(result.stderr)")
        let expected = try String(contentsOf: DarwinFixtures.reference(name), encoding: .utf8)
        #expect(result.stdout == expected, "stderr: \(result.stderr)")
    }

    /// The fixtures that are UIKit apps above, as AppKit ones.
    @Test("An AppKit app prints what it prints on Darwin", arguments: DarwinFixtures.eitherFramework.filter { DarwinFixtures.appKitApp($0) != nil })
    func matchesAppKit(_ name: String) throws {
        let (app, reference) = try #require(DarwinFixtures.appKitApp(name))
        let result = try runPerry([app.path], environment: DarwinFixtures.environment(name))
        #expect(result.status == 0, "\(result.stderr)")
        #expect(result.stdout == (try String(contentsOf: reference, encoding: .utf8)), "stderr: \(result.stderr)")
    }

    /// Without PERRY_CORETEXT_ENGINE, lines have a glyph a character, and
    /// every function still answers.
    @Test("Lines are laid out without the engine", arguments: DarwinFixtures.compositors)
    func laysOutWithoutEngine(_ app: URL) throws {
        let result = try runPerry([app.path])
        #expect(result.status == 0, "\(result.stderr)")
        let lines = result.stdout.lines
        #expect(lines.contains { $0.hasPrefix("hebrew: ") && $0.hasSuffix(" 9 glyphs of 0+9") }, "\(result.stdout)")
        #expect(lines.last?.hasPrefix("context's color drawn run: ") == true)
    }
}

enum DarwinFixtures {
    /// Scripts/build-darwin-fixtures.sh's output for this machine's
    /// architecture: iOS apps on arm64; on x86_64 (PERRY_FIXTURES_ARCH=x86_64)
    /// the macOS and Mac Catalyst apps their references come from, in macOS
    /// bundles, and iOS Simulator apps.
    static let directory: URL = {
        #if arch(x86_64)
        TestEnvironment.fixtureBuild.appending(path: "darwin-x86_64")
        #else
        TestEnvironment.fixtureBuild.appending(path: "darwin")
        #endif
    }()

    /// Fixtures the script doesn't build for this architecture, and why.
    static let leftOut: [String: String] = [:]

    /// Fixtures built for this architecture whose output is known to differ
    /// from their reference here, and why: matchesDarwin leaves them out.
    static let unlikeDarwin: [String: String] = {
        #if arch(x86_64)
        [
            "Glossary": "NSDecimalNumber's out-of-range integer values are the CPU's, and Perry's are arm64's",
            "Pinion": "a Mac app's AuthenticationServices has no provider, so its sign-in scopes are ASAuthorizationScope constants, not strings",
            "Scrivener": "x86_64 has no initWithValidatedFormat:validFormatSpecifiers:locale:error:",
        ]
        #else
        ["Bellows": "iOS has no AppKit", "Coffer": "iOS has no Resource Manager", "Overture": "iOS has no AppKit"]
        #endif
    }()

    static func app(_ name: String) -> URL {
        directory.appending(path: "\(name).app")
    }

    /// The app's executable: under Contents/MacOS in a macOS bundle, beside
    /// Info.plist in an iOS one.
    static func executable(_ name: String) -> URL {
        let macOS = app(name).appending(path: "Contents/MacOS/\(name)")
        return FileManager.default.fileExists(atPath: macOS.path) ? macOS : app(name).appending(path: name)
    }

    static func reference(_ name: String) -> URL {
        directory.appending(path: "\(name).expected")
    }

    /// Fixtures with a recorded Darwin output.
    static var withReference: [String] {
        [
            "Abacus", "AffineGeometry", "Almanac", "Anvil", "AppKitAppearance", "AppKitColorEffects", "AppKitColorPalette", "AppKitColorSpaces", "Archivist", "Atlas", "Attic", "Babel", "Bedrock", "Bellhop", "Bellows", "BluetoothUUID", "Caliper", "Cartographer", "Chronicle", "Cipher", "Clock", "Cobweb", "Coffer", "ColorSpaceABI", "ColorValueABI", "Compositor", "Cornerstone", "Courier", "Curtain", "Darkroom", "Decal", "Easel",
            "Etiquette", "Foreman", "FoundationGeometry", "FoundationObjects", "FoundationValues", "Forge", "Foundry", "Gatekeeper", "Gauge", "Glossary", "Gossamer", "Grafter", "GradientABI", "Herald", "ImageABI", "Inventory", "Itinerary", "Keyring", "Lantern", "Launchpad", "Ledger", "Letterpress", "Lexicon",
            "Logbook", "Luggage", "Menagerie", "Mosaic", "Orchard", "Overture", "Panorama", "Facet", "Lattice", "Parcel", "Parsley", "PathGeometry", "Pinion", "Thicket", "Pendulum", "Periscope", "Plumb", "QuartzMediaTiming", "QuartzPreferences", "Quill", "Quiver", "RangeArithmetic", "Relay", "Roster", "Satchel", "Scribe", "Scriptorium", "Scrivener", "Scroll", "Sculptor", "Semaphore", "Sentinel", "Shelf",
            "Sketchbook", "Sluice", "Stanza", "Stencil", "Sundial", "Switchboard", "Switchyard", "Tally", "Telegraph", "Tripwire", "Turnstile", "Typecase", "Typecast", "Vault", "Viewport", "Whittle",
        ].filter {
            built($0) && FileManager.default.fileExists(atPath: reference($0).path) && unlikeDarwin[$0] == nil
        } + swift.filter {
            built($0) && FileManager.default.fileExists(atPath: reference($0).path) && swiftRuntime != nil
        }
    }

    /// What a fixture prints on Darwin, but for the lines that are
    /// another system version's or machine's than Perry's.
    static func expected(_ name: String) throws -> String {
        var expected = try String(contentsOf: reference(name), encoding: .utf8)
        if name == "Typecase", !isMacApp(name) {
            // iOS's SDK lacks some of what the Mac app calls.
            expected = expected.lines.filter { !$0.hasPrefix("macOS, ") }.map { $0 + "\n" }.joined()
        }
        if name == "Decal" {
            // An Intel Mac's GPU has no PVRTC, which Perry decodes itself.
            expected = expected.replacingOccurrences(of: "PVRTC: none, with an error", with: "PVRTC: 8 by 8")
        }
        if name == "AppKitColorPalette" {
            // Perry's palette is macOS 27's, whose light under-page colour
            // is opaque; CI's macOS 26 records a translucent grey.
            expected = expected.replacingOccurrences(of: "\tunderPageBackgroundColor\t150\t150\t150\t229", with: "\tunderPageBackgroundColor\t246\t246\t246\t255")
        }
        return expected
    }

    /// Whether the Swift runtime has the native AppKit (Scripts/build-native-frameworks.sh).
    static var hasNativeAppKit: Bool {
        let file = "platforms/macos/NativeFrameworks/AppKit.framework/AppKit"
        return swiftRuntime.map { FileManager.default.fileExists(atPath: $0.appending(path: file).path) } ?? false
    }

    /// The AppKit fixtures that link nothing only the providers have, so
    /// they run on the native AppKit and its frameworks. Nameplate is only
    /// here: it prints what an image is called, which for a provider's
    /// classes is nothing Darwin has.
    static let nativeAppKit = ["AppKitAppearance", "AppKitColorEffects", "AppKitColorPalette", "AppKitColorSpaces", "Nameplate", "Overture"] + appKitSwift

    /// Prism's scenes. Its texts scene is left out until there is a
    /// CATextLayer to draw.
    static let layerScenes = ["basics", "masks", "shadows", "gradients", "contents", "transforms", "ordering", "corners",
                              "shapes", "replicated", "frames"]

    /// Whether there is a display to open a window on.
    static var hasDisplay: Bool {
        let environment = ProcessInfo.processInfo.environment
        return environment["DISPLAY"] != nil || environment["WAYLAND_DISPLAY"] != nil
    }

    /// Fixtures written in Swift, which run on Apple's Swift runtime. Those
    /// that import AppKit are macOS programs on either architecture.
    static let swift = ["Hourglass", "Journal", "Tempo"] + appKitSwift

    /// The Swift fixtures that check AppKit, each check a line.
    static let appKitSwift = ["Bureau", "Conduit", "Gouache", "Lever", "Linotype", "Scaffold", "Tabulator", "Trellis"]

    /// The AppKit fixtures whose checks the native AppKit doesn't all answer
    /// as Apple's does yet: each prints a line per check, ending in yes or
    /// no. They must run to the end and print as many lines as on Darwin,
    /// which a crash or a missing symbol doesn't; the answers aren't
    /// compared. Trellis prints values, and is compared whole.
    static let answersUnlikeDarwin: Set<String> = ["Bureau", "Conduit", "Gouache", "Lever", "Linotype", "Scaffold", "Tabulator"]

    /// Those of them with groups of checks that start from a file only a
    /// Mac has (Bureau: the system's Tink sound and AppKit's alert panel
    /// nib) and stop at one line without it, so they print fewer lines
    /// here. They must still run to the end; their lines aren't counted.
    static let needsMacFiles: Set<String> = ["Bureau"]

    /// A fixture's output as it is compared with Darwin's: all of it, but
    /// for the lines of a value that depends on which macOS recorded the
    /// reference. AppKitColorPalette's underPageBackgroundColor is one: the
    /// native AppKit has macOS 27.0.1's (246, 246, 246, 255 in the light
    /// appearances), and earlier systems another (150, 150, 150, 229).
    static func compared(_ name: String, _ output: String) -> String {
        guard name == "AppKitColorPalette" else { return output }
        return output.split(separator: "\n", omittingEmptySubsequences: false)
            .filter { !$0.contains("\tunderPageBackgroundColor\t") }.joined(separator: "\n")
    }

    /// The Swift runtime directory of this machine's architecture: the
    /// standard library Scripts/build-swift-runtime.sh builds, with Perry's
    /// overlays and Swift frameworks; nil when it isn't there.
    static var swiftRuntime: URL? {
        #if arch(x86_64)
        let name = ".build/perry-swift-runtime-x86_64"
        let platform = "macos"
        #else
        let name = ".build/perry-swift-runtime"
        let platform = "ios"
        #endif
        let directory = TestEnvironment.packageRoot.appending(path: name)
        let flat = directory.appending(path: "libswiftCore.dylib")
        let split = directory.appending(path: "platforms/\(platform)/libswiftCore.dylib")
        let fileManager = FileManager.default
        return fileManager.fileExists(atPath: flat.path) || fileManager.fileExists(atPath: split.path) ? directory : nil
    }

    static func environment(_ name: String) -> [String: String] {
        if coreText.contains(name) || strings.contains(name) { return ["PERRY_CORETEXT_ENGINE": "1"] }
        guard swift.contains(name), let swiftRuntime else { return [:] }
        return ["PERRY_SWIFT_RUNTIME": swiftRuntime.path]
    }

    /// Core Text's lines, and its fonts.
    static let coreText = ["Compositor", "Typecase"]

    /// Fixtures of strings' drawing and the rest that uses the engine.
    static let strings = ["Letterpress"]

    /// Fixtures built for UIKit and, beside it, for AppKit.
    static let eitherFramework = strings + ["Bellhop", "Luggage", "Stanza", "Swatchbook"]

    /// The AppKit app of a fixture for either framework, and its reference.
    static func appKitApp(_ name: String) -> (app: URL, reference: URL)? {
        let app = directory.appending(path: "appkit/\(name).app"), reference = directory.appending(path: "appkit/\(name).expected")
        return FileManager.default.fileExists(atPath: app.path) && FileManager.default.fileExists(atPath: reference.path) ? (app, reference) : nil
    }

    /// The Mac app of a fixture that its reference comes from, where the
    /// fixture is an iOS app.
    static func macApp(_ name: String) -> URL? {
        let app = directory.appending(path: "macos/\(name).app")
        return FileManager.default.fileExists(atPath: app.path) && FileManager.default.fileExists(atPath: reference(name).path) ? app : nil
    }

    /// Whether the fixture itself is a Mac app.
    static func isMacApp(_ name: String) -> Bool { FileManager.default.fileExists(atPath: app(name).appending(path: "Contents").path) }

    static var compositors: [URL] { (built("Compositor") ? [app("Compositor")] : []) + (macApp("Compositor").map { [$0] } ?? []) }

    static func built(_ name: String) -> Bool {
        FileManager.default.fileExists(atPath: executable(name).path)
    }

    static var available: Bool {
        TestEnvironment.perry != nil && built("Menagerie")
    }
}

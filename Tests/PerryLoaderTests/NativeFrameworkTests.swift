import Foundation
import Testing

/// AppKit and the frameworks under it as Mach-O, from the Swift runtime
/// (Sources/PerryLoaderCore/native_frameworks.h), in place of the providers.
@Suite(.enabled(if: DarwinFixtures.available && DarwinFixtures.hasNativeAppKit, "needs the Darwin fixtures and the native frameworks"))
struct NativeFrameworkTests {

    static let provider = "libPerryAppKit.so"
    static let native = "NativeFrameworks/AppKit.framework/AppKit"

    /// Runs a fixture on the runtime that has the native frameworks, tracing what is loaded.
    func run(_ name: String, _ environment: [String: String] = [:]) throws -> ProcessResult {
        let runtime = try #require(DarwinFixtures.swiftRuntime)
        let settings = ["PERRY_SWIFT_RUNTIME": runtime.path, "PERRY_TRACE": "load"]
        return try runPerry([DarwinFixtures.app(name).path], environment: settings.merging(environment) { $1 })
    }

    /// Fixtures with no reference on this architecture (PERRY_FIXTURES_UNRECORDED) are left out, as matchesDarwin leaves them.
    @Test("An AppKit app has the native AppKit, no provider of its classes, and Darwin's output",
          arguments: DarwinFixtures.nativeAppKit.filter {
              DarwinFixtures.built($0) && DarwinFixtures.isMacApp($0) && FileManager.default.fileExists(atPath: DarwinFixtures.reference($0).path)
          })
    func fixture(name: String) throws {
        let result = try run(name)
        #expect(result.stderr.contains(Self.native))
        for library in [Self.provider, "libPerryUIKit.so", "libPerryQuartzCore.so"] {
            #expect(!result.stderr.contains(library), "\(library) was loaded beside the native AppKit")
        }
        #expect(result.status == 0, "stderr: \(result.stderr.suffix(4000))")
        let expected = try DarwinFixtures.expected(name)
        if DarwinFixtures.needsMacFiles.contains(name) {
            #expect(!result.stdout.isEmpty)
        } else if DarwinFixtures.answersUnlikeDarwin.contains(name) {
            #expect(result.stdout.lines.count == expected.lines.count, "stdout ends: \(result.stdout.suffix(1000))\nstderr: \(result.stderr.suffix(4000))")
        } else {
            #expect(DarwinFixtures.compared(name, result.stdout) == DarwinFixtures.compared(name, expected), "stderr: \(result.stderr.suffix(4000))")
        }
    }

    @Test("PERRY_NATIVE_FRAMEWORKS turns them off", arguments: ["", "0", "off"])
    func turnedOff(setting: String) throws {
        let result = try run("AppKitAppearance", ["PERRY_NATIVE_FRAMEWORKS": setting])
        #expect(result.stderr.contains(Self.provider))
        #expect(!result.stderr.contains(Self.native))
        #expect(result.stdout == (try DarwinFixtures.expected("AppKitAppearance")))
    }
}

import Foundation
import PerryShaderCompiler
import Testing

/// perry-shader-prepare, which finds an app's Metal libraries and makes their
/// kernels' pipelines before the app starts. Forge's kernels run on lavapipe
/// where there is no GPU.
@Suite(.enabled(if: ShaderPrepare.available, "needs perry-shader-prepare and the Darwin fixtures"))
struct ShaderPrepareTests {

    private func container() throws -> URL {
        let directory = TestEnvironment.fixtureBuild.appending(path: "shader-prepare-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private func prepare(_ arguments: [String], in container: URL) throws -> ProcessResult {
        try run(try #require(ShaderPrepare.tool), arguments, environment: ["PERRY_CONTAINER": container.path])
    }

    private func result(_ output: String) -> [String: Int] {
        guard let line = output.lines.last(where: { $0.hasPrefix("result ") }) else { return [:] }
        var values: [String: Int] = [:]
        for field in line.dropFirst("result ".count).split(separator: " ") {
            let parts = field.split(separator: "=")
            if parts.count == 2, let number = Int(parts[1]) { values[String(parts[0])] = number }
        }
        return values
    }

    @Test("Forge's kernels are made, and the stamp says so")
    func forgeIsPrepared() throws {
        let app = DarwinFixtures.app("Forge").path
        let container = try container()
        defer { try? FileManager.default.removeItem(at: container) }

        let stale = try prepare(["--check", app], in: container)
        #expect(stale.status == 3 && stale.stdout == "stale\n", "\(stale.stdout) \(stale.stderr)")

        let first = try prepare([app], in: container)
        #expect(first.status == 0, "\(first.stdout) \(first.stderr)")
        let counts = result(first.stdout)
        #expect(counts["libraries"] == 1, "\(first.stdout)")
        #expect((counts["kernel"] ?? 0) >= 3, "\(first.stdout)")
        #expect(counts["prepared"] == counts["kernel"] && counts["unsupported"] == 0, "\(first.stdout)")
        #expect(first.stdout.lines.contains { $0.hasPrefix("prepared ") && $0.hasSuffix(" add_arrays") }, "\(first.stdout)")

        let stamp = container.appending(path: "Library/Caches/perry-shaders/stamp")
        let text = try String(contentsOf: stamp, encoding: .utf8)
        // An iOS app keeps its library beside Info.plist, a macOS bundle's under Contents/Resources.
        #expect(text.hasPrefix("perry-shader-stamp 1\n") && text.lines.contains { $0.hasPrefix("library ") && $0.contains("default.metallib ") }, "\(text)")

        let current = try prepare(["--check", app], in: container)
        #expect(current.status == 0 && current.stdout == "current\n", "\(current.stdout) \(current.stderr)")
        let again = try prepare([app], in: container)
        #expect(again.status == 0 && again.stdout.isEmpty, "\(again.stdout)")
        let forced = try prepare(["--force", app], in: container)
        #expect(result(forced.stdout)["prepared"] == counts["prepared"], "\(forced.stdout)")
    }

    @Test("A change to a library makes the stamp stale")
    func changedLibraryIsStale() throws {
        let app = DarwinFixtures.app("Forge")
        let container = try container()
        let copy = container.appending(path: "Forge.app")
        defer { try? FileManager.default.removeItem(at: container) }
        try FileManager.default.copyItem(at: app, to: copy)
        let isolated = container.appending(path: "home")

        #expect(try prepare([copy.path], in: isolated).status == 0)
        #expect(try prepare(["--check", copy.path], in: isolated).stdout == "current\n")
        let inBundle = copy.appending(path: "Contents/Resources/default.metallib")
        let library = FileManager.default.fileExists(atPath: inBundle.path) ? inBundle : copy.appending(path: "default.metallib")
        var bytes = try Data(contentsOf: library)
        bytes.append(0)
        try bytes.write(to: library)
        let after = try prepare(["--check", copy.path], in: isolated)
        #expect(after.status == 3 && after.stdout == "stale\n", "\(after.stdout)")
    }

    private func stamp(in container: URL) -> URL {
        container.appending(path: "Library/Caches/perry-shaders/stamp")
    }

    @Test("The loader prepares an app's shaders before it starts")
    func loaderPreparesBeforeStart() throws {
        let container = try container()
        defer { try? FileManager.default.removeItem(at: container) }
        let environment = ["PERRY_CONTAINER": container.path, "PERRY_METAL_PREPARE": "headless",
                           "PERRY_SHADER_PREPARE": try #require(ShaderPrepare.tool).path]
        let result = try runPerry([DarwinFixtures.app("Forge").path], environment: environment)
        #expect(result.status == 0, "\(result.stderr)")
        #expect(result.stderr.contains("perry: prepared 3 kernels and 0 pipelines"), "\(result.stderr)")
        #expect(FileManager.default.fileExists(atPath: stamp(in: container).path))
        let expected = try String(contentsOf: DarwinFixtures.reference("Forge"), encoding: .utf8)
        #expect(result.stdout == expected, "\(result.stdout)")

        // The second launch finds the stamp current and says nothing.
        let again = try runPerry([DarwinFixtures.app("Forge").path], environment: environment)
        #expect(again.status == 0 && !again.stderr.contains("perry: prepared"), "\(again.stderr)")
    }

    // The Mac build of Anvil has no recorded output to compare with.
    @Test("The pipelines an app makes are made before its next launch",
          .enabled(if: FileManager.default.fileExists(atPath: DarwinFixtures.reference("Anvil").path), "needs Anvil's recorded output"))
    func manifestIsReplayed() throws {
        let container = try container()
        defer { try? FileManager.default.removeItem(at: container) }
        let app = DarwinFixtures.app("Anvil")
        let environment = ["PERRY_CONTAINER": container.path, "PERRY_METAL_PREPARE": "headless",
                           "PERRY_SHADER_PREPARE": try #require(ShaderPrepare.tool).path]
        func launch() throws -> ProcessResult {
            let result = try runPerry([app.path], environment: environment)
            #expect(result.status == 0, "\(result.stderr)")
            let expected = try String(contentsOf: DarwinFixtures.reference("Anvil"), encoding: .utf8)
            #expect(result.stdout == expected, "\(result.stdout)")
            return result
        }

        // The first launch has nothing to go on, and records its two pipelines.
        let first = try launch()
        #expect(first.stderr.contains("perry: prepared 0 kernels and 0 pipelines"), "\(first.stderr)")
        let manifest = try String(contentsOf: container.appending(path: "Library/Caches/perry-shaders/manifest"), encoding: .utf8)
        let lines = manifest.lines
        #expect(lines.first?.hasPrefix("perry-shader-manifest 1 ") == true, "\(manifest)")
        #expect(lines.filter { $0.hasPrefix("R ") }.count == 2, "\(manifest)")
        #expect(lines.contains { $0.contains("/solid_vertex ") }, "\(manifest)")

        // The second makes them before it starts.
        let second = try launch()
        #expect(second.stderr.contains("perry: prepared 0 kernels and 2 pipelines"), "\(second.stderr)")

        // The third finds nothing new, and nothing more to do.
        let third = try launch()
        #expect(!third.stderr.contains("perry: prepared"), "\(third.stderr)")
        let after = try String(contentsOf: container.appending(path: "Library/Caches/perry-shaders/manifest"), encoding: .utf8)
        #expect(after == manifest, "the manifest grew: \(after)")
    }

    /// The app with its library compiled here from its source, which answers
    /// as it did with Apple's.
    @Test("Shaders compiled from source draw and compute as Apple's do", .enabled(if: ShaderCompiler.clang != nil, "needs clang"),
          arguments: ["Forge", "Anvil"].filter { FileManager.default.fileExists(atPath: DarwinFixtures.reference($0).path) })
    func compiledFromSource(name: String) throws {
        let container = try container()
        defer { try? FileManager.default.removeItem(at: container) }
        let app = container.appending(path: "\(name).app")
        try FileManager.default.copyItem(at: DarwinFixtures.app(name), to: app)
        let source = try String(contentsOf: URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Fixtures/Darwin/\(name)/Shaders.metal"), encoding: .utf8)
        let library = try #require(FileManager.default.enumerator(at: app, includingPropertiesForKeys: nil)?
            .compactMap { $0 as? URL }.first { $0.lastPathComponent == "default.metallib" })
        try Data(ShaderCompiler.compile(source)).write(to: library)
        let result = try runPerry([app.path], environment: ["PERRY_CONTAINER": container.path, "PERRY_METAL_PREPARE": "0"])
        #expect(result.status == 0, "\(result.stderr)")
        #expect(try result.stdout == String(contentsOf: DarwinFixtures.reference(name), encoding: .utf8), "\(result.stderr)")
    }

    @Test("PERRY_METAL_PREPARE=0 starts the app without preparing")
    func loaderCanBeTold() throws {
        let container = try container()
        defer { try? FileManager.default.removeItem(at: container) }
        let environment = ["PERRY_CONTAINER": container.path, "PERRY_METAL_PREPARE": "0",
                           "PERRY_SHADER_PREPARE": try #require(ShaderPrepare.tool).path]
        let result = try runPerry([DarwinFixtures.app("Forge").path], environment: environment)
        #expect(result.status == 0, "\(result.stderr)")
        #expect(!FileManager.default.fileExists(atPath: stamp(in: container).path))
    }

    @Test("An app with no Metal library has nothing to prepare")
    func noLibraries() throws {
        let container = try container()
        defer { try? FileManager.default.removeItem(at: container) }
        let result = try prepare(["--check", DarwinFixtures.app("Menagerie").path], in: container)
        #expect(result.status == 4, "\(result.stdout) \(result.stderr)")
    }
}

enum ShaderPrepare {
    static var tool: URL? { TestEnvironment.products?.appending(path: "perry-shader-prepare") }

    static var available: Bool {
        guard let tool else { return false }
        return FileManager.default.isExecutableFile(atPath: tool.path) && DarwinFixtures.built("Forge")
            && DarwinFixtures.built("Menagerie") && DarwinFixtures.built("Anvil")
    }
}

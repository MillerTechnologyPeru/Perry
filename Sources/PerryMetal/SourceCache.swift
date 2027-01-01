import Glibc
import PerryObjCInterop
import PerryShaderCompiler
import Synchronization

// Libraries for Metal Shading Language source. metal2vulkan reads compiled
// libraries only, so a source is compiled the first time it is seen, by
// PerryShaderCompiler, which needs a clang on the machine. Each is keyed by
// its UTF-8 bytes (FNV-1a and length) and kept in the cache directory, which
// is PERRY_METAL_SOURCES, else metal-sources beside the app's bundle:
//
//   <key>.metal            the source, with the options that change it
//   <key>.metallib         what Scripts/compile-metal-sources.sh built from
//                          it on a Mac, which is used when it is there
//   <key>.perry<n>.metallib  what PerryShaderCompiler's version n built
//   <key>-<hash>.perry<n>.metallib  the same with function constants' values,
//                          which Perry's compiler builds in
//   header-<hash>.{h,pch}  PerryShaderCompiler's header, precompiled
//
// With PERRY_METAL_WAIT set to a number of seconds, a source that cannot be
// compiled here is waited for that long, as a Mac running
// Scripts/watch-metal-sources.sh compiles it as soon as it is written, and
// the app gets its library instead of a failure.

enum SourceCache {
    enum Result {
        /// `here`: by Perry, which builds function constants' values in.
        case compiled([UInt8], here: Bool)
        /// Where the source was written, and why it was not compiled.
        case missing(String, String)
    }

    static let directory: String = {
        if let setting = getenv("PERRY_METAL_SOURCES"), setting.pointee != 0 { return String(cString: setting) }
        let bundle = NSBundle.main().bundlePath() ?? "."
        let parent = bundle.split(separator: "/", omittingEmptySubsequences: false).dropLast().joined(separator: "/")
        return (parent.isEmpty ? "." : parent) + "/metal-sources"
    }()

    /// How long a source not compiled yet is waited for, in seconds.
    static let wait: Double = getenv("PERRY_METAL_WAIT").flatMap { Double(String(cString: $0)) } ?? 0

    static func key(_ source: [UInt8]) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in source { hash = (hash ^ UInt64(byte)) &* 0x0000_0100_0000_01b3 }
        let hex = String(hash, radix: 16)
        return String(repeating: "0", count: 16 - hex.count) + hex + "-\(source.count)"
    }

    /// The source with `options` in it, so that its key and a Mac that
    /// compiles it have them too.
    private static func text(_ source: String, _ options: ShaderOptions) -> String {
        let macros = options.macros.sorted { $0.name < $1.name }.map { "#define \($0.name) \($0.value)\n" }.joined()
        return (options.fastMath ? "" : "#pragma METAL fp math_mode(safe)\n") + macros + source
    }

    /// Whether the lack of a compiler has been said.
    private static let warned = Atomic<Bool>(false)

    static func library(for source: String, _ options: ShaderOptions) -> Result {
        let text = text(source, options), bytes = Array(text.utf8)
        let base = directory + "/" + key(bytes)
        let values = options.constants.map { "\($0.name ?? "#\($0.index ?? 0)")=\($0.value)" }.sorted().joined(separator: ";")
        let own = base + (values.isEmpty ? "" : "-" + key(Array(values.utf8))) + ".perry\(ShaderCompiler.version).metallib"
        if values.isEmpty, let library = readFile(base + ".metallib") { return .compiled(library, here: false) }
        if let library = readFile(own) { return .compiled(library, here: true) }
        let path = base + ".metal"
        if access(path, F_OK) != 0 { store(bytes, path) }
        let reason: String
        do throws(ShaderCompiler.Failure) {
            var options = options
            options.macros = []
            let library = try ShaderCompiler.compile(text, options, cache: directory)
            store(library, own)
            return .compiled(library, here: true)
        } catch {
            reason = error.message
            if case .environment = error, !warned.exchange(true, ordering: .relaxed) {
                metalWarning("cannot compile Metal source here: \(reason)")
            }
        }
        if wait > 0 {
            var waited = 0.0
            while waited < wait {
                usleep(50_000)
                waited += 0.05
                if let library = readFile(base + ".metallib") { return .compiled(library, here: false) }
            }
        }
        return .missing(path, reason)
    }

    /// Written whole and renamed, so no one reads half a file. Threads may
    /// write the same one.
    private static func store(_ bytes: [UInt8], _ path: String) {
        mkdir(directory, 0o755)
        let partial = path + ".\(getpid()).\(pthread_self()).partial"
        guard let file = fopen(partial, "wb") else { return }
        let written = bytes.withUnsafeBytes { fwrite($0.baseAddress, 1, $0.count, file) == $0.count }
        if fclose(file) == 0, written { rename(partial, path) } else { unlink(partial) }
    }
}

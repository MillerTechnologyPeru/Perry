import CPerryMetal
import Glibc
import Synchronization

// The pipelines an app makes, written to Library/Caches/perry-shaders/manifest
// in its container so that perry-shader-prepare can make them before the next
// launch (Documentation/Plans/metal-shader-precompile.md). A line is a
// pipeline: the descriptor's bytes, with its functions' addresses left out,
// and each function as the library it came from (by the hash of the library's
// bytes, which the helper takes of the bundle's files), its name and the
// constants it was specialized with. Nothing of a shader is kept, only where
// to find it. PERRY_METAL_MANIFEST=0 writes nothing.
//
//   perry-shader-manifest 1 <size of a render pipeline descriptor>
//   R <descriptor, hex> <vertex function> <fragment function or ->
//   K <compute function>
//
// A function is <library hash>/<name>[/<constant>,…]; a constant is
// <index, as #3, or name>@<MTLDataType>=<bytes, hex>.

/// Where a function came from.
struct FunctionOrigin {
    var libraryHash: UInt64
    var name: String
    var constants: [MTLFunctionConstantValues.Entry]
}

enum ShaderManifest {
    nonisolated(unsafe) static let enabled: Bool = {
        if let setting = getenv("PERRY_METAL_MANIFEST"), setting.pointee == 0x30 { return false }
        return path != nil
    }()

    private static let path: String? = {
        guard let home = getenv("HOME"), home.pointee != 0 else { return nil }
        return "\(String(cString: home))/Library/Caches/perry-shaders/manifest"
    }()

    private static let header = "perry-shader-manifest 1 \(MemoryLayout<perry_m2v_render_pipeline_descriptor>.size)"

    private struct State {
        var descriptor: Int32 = -1
        var seen: Set<String> = []
        var loaded = false
    }

    private static let state = Mutex(State())

    /// FNV-1a, which the helper takes of a library's file.
    static func hash(_ bytes: [UInt8]) -> UInt64 {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in bytes { hash = (hash ^ UInt64(byte)) &* 0x100_0000_01b3 }
        return hash
    }

    private static func hex<S: Sequence>(_ bytes: S) -> String where S.Element == UInt8 {
        let digits = Array("0123456789abcdef".utf8)
        var text: [UInt8] = []
        for byte in bytes {
            text.append(digits[Int(byte >> 4)])
            text.append(digits[Int(byte & 15)])
        }
        return String(decoding: text, as: UTF8.self)
    }

    /// A name the manifest's lines can hold.
    private static func plain(_ name: String) -> Bool {
        !name.isEmpty && !name.utf8.contains { $0 == 0x20 || $0 == 0x2f || $0 == 0x2c || $0 == 0x40 || $0 == 0x3d || $0 == 0x0a }
    }

    private static func describe(_ function: FunctionOrigin) -> String? {
        guard plain(function.name), function.constants.allSatisfy({ $0.name.map(plain) ?? true }) else { return nil }
        let digits = String(function.libraryHash, radix: 16)
        var text = "\(String(repeating: "0", count: 16 - digits.count))\(digits)/\(function.name)"
        if !function.constants.isEmpty {
            text += "/" + function.constants.map { entry in
                "\(entry.name ?? "#\(entry.index)")@\(entry.type)=\(hex(entry.bytes))"
            }.joined(separator: ",")
        }
        return text
    }

    static func recordRender(_ descriptor: perry_m2v_render_pipeline_descriptor, vertex: FunctionOrigin,
                             fragment: FunctionOrigin?) {
        guard let vertexText = describe(vertex) else { return }
        var fragmentText = "-"
        if let fragment {
            guard let text = describe(fragment) else { return }
            fragmentText = text
        }
        var input = descriptor
        var copy = perry_m2v_render_pipeline_descriptor()
        perry_m2v_canonical_render_descriptor(&input, &copy)
        let bytes = withUnsafeBytes(of: &copy) { hex($0) }
        append("R \(bytes) \(vertexText) \(fragmentText)")
    }

    /// Only a kernel with constants: one without is made from the library alone.
    static func recordCompute(_ function: FunctionOrigin) {
        guard !function.constants.isEmpty, let text = describe(function) else { return }
        append("K \(text)")
    }

    private static func append(_ line: String) {
        guard enabled, let path else { return }
        state.withLock { state in
            if !state.loaded {
                state.loaded = true
                directories(of: path)
                var contents = ""
                if let file = fopen(path, "r") {
                    var buffer = [CChar](repeating: 0, count: 1 << 16)
                    while fgets(&buffer, Int32(buffer.count), file) != nil { contents += String(cString: buffer) }
                    fclose(file)
                }
                let lines = contents.split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
                if lines.first == header {
                    state.seen = Set(lines.dropFirst())
                } else if !contents.isEmpty {
                    unlink(path)   // another version's: start again
                }
                state.descriptor = open(path, O_WRONLY | O_APPEND | O_CREAT | O_CLOEXEC, 0o644)
                if state.descriptor >= 0, lines.first != header {
                    let first = header + "\n"
                    _ = first.withCString { write(state.descriptor, $0, strlen($0)) }
                }
            }
            guard state.descriptor >= 0, state.seen.insert(line).inserted else { return }
            let text = line + "\n"
            _ = text.withCString { write(state.descriptor, $0, strlen($0)) }
        }
    }

    /// Makes the directories above a file, as mkdir -p does.
    private static func directories(of path: String) {
        var partial = ""
        for part in path.split(separator: "/", omittingEmptySubsequences: true).dropLast() {
            partial += "/" + part
            mkdir(partial, 0o755)
        }
    }
}

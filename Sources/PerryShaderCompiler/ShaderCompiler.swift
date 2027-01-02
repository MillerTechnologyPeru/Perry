#if canImport(Darwin)
import Darwin
#elseif canImport(Android)
import Android
#else
import Glibc
#endif
import Synchronization

// Compiles Metal Shading Language source to a library metal2vulkan loads,
// with a stock clang, run as a separate program so that no version of LLVM
// is tied to Perry. The source goes through these, each its own file:
//
//   preprocess (clang)  its macros, so that attributes in them are seen
//   SourceRewriter      Metal's syntax to C++ over MetalHeader
//   clang               C++ to LLVM assembly, not optimized
//   AIRText.link        entry points with Metal's arguments
//   clang               optimized, so that one function an entry is left
//   AIRText.finish      AIR's address spaces, operations and metadata
//   clang               bitcode, which LibraryWriter puts in a library

/// A function constant's value, as MTLFunctionConstantValues has it.
public struct ShaderConstant: Sendable {
    /// What it is set by: its index, or its name.
    public var index: Int?, name: String?
    /// The value in C++: a literal, or one for each lane, with commas.
    public var value: String

    public init(index: Int?, name: String?, value: String) {
        self.index = index
        self.name = name
        self.value = value
    }
}

public struct ShaderOptions: Sendable {
    /// MTLCompileOptions.fastMathEnabled, which is on unless turned off.
    public var fastMath = true
    /// Macros to define, as name and value.
    public var macros: [(name: String, value: String)] = []
    /// The function constants that are set. The others are not defined, and 0.
    public var constants: [ShaderConstant] = []

    public init(fastMath: Bool = true, macros: [(name: String, value: String)] = []) {
        self.fastMath = fastMath
        self.macros = macros
    }
}

public enum ShaderCompiler {
    public enum Failure: Error {
        /// The source has an error, or something this compiler does not take.
        case source(String)
        /// The compiler could not run.
        case environment(String)

        public var message: String { switch self { case .source(let text), .environment(let text): text } }
    }

    /// Counts changes to what this compiler makes of a source, for caches.
    public static let version = 3

    /// The clang to run: PERRY_METAL_CLANG, else the first in PERRY_LLVM_BIN
    /// or on PATH.
    public static let clang: String? = {
        if let setting = getenv("PERRY_METAL_CLANG"), setting.pointee != 0 { return String(cString: setting) }
        let path = getenv("PATH").map { String(cString: $0) } ?? "/usr/local/bin:/usr/bin:/bin"
        let tools = getenv("PERRY_LLVM_BIN").map { String(cString: $0) } ?? ""
        let names = ["clang"] + (17...23).reversed().map { "clang-\($0)" }
        for name in names {
            for directory in (tools + ":" + path).split(separator: ":") where access("\(directory)/\(name)", X_OK) == 0 { return "\(directory)/\(name)" }
        }
        return nil
    }()

    /// Headers a source may include, all of which MetalHeader covers.
    private static let headers = ["metal_stdlib", "metal_common", "metal_math", "metal_matrix", "metal_geometric", "metal_graphics", "metal_texture",
                                  "metal_atomic", "metal_compute", "metal_integer", "metal_pack", "metal_relational", "metal_types",
                                  "simd/simd.h", "TargetConditionals.h"]

    /// The library for a source. MetalHeader takes clang most of the time a
    /// small source needs, so it is precompiled into `cache`, a directory,
    /// where one is given.
    public static func compile(_ source: String, _ options: ShaderOptions = ShaderOptions(), cache: String? = nil) throws(Failure) -> [UInt8] {
        guard let clang else { throw .environment("there is no clang (PERRY_METAL_CLANG names one; else PATH is searched)") }
        let temporary = getenv("TMPDIR").map { String(cString: $0) } ?? "/tmp"
        var template = Array((temporary + "/perry-metal-XXXXXX").utf8CString)
        guard mkdtemp(&template) != nil else { throw .environment("cannot make a directory in \(temporary)") }
        let directory = String(decoding: template.dropLast().map { UInt8(bitPattern: $0) }, as: UTF8.self)
        var files: [String] = []
        defer {
            // For looking into a failure, what each step wrote can stay.
            if getenv("PERRY_METAL_KEEP") == nil {
                for file in files { unlink(file) }
                rmdir(directory + "/simd")
                rmdir(directory)
            }
        }
        func path(_ name: String) -> String {
            let path = directory + "/" + name
            files.append(path)
            return path
        }
        func write(_ name: String, _ text: String) throws(Failure) -> String {
            let path = path(name)
            guard let file = fopen(path, "wb") else { throw .environment("cannot write \(path)") }
            var text = text
            let written = text.withUTF8 { fwrite($0.baseAddress, 1, $0.count, file) == $0.count }
            guard fclose(file) == 0, written else { throw .environment("cannot write \(path)") }
            return path
        }
        func read(_ path: String) throws(Failure) -> [UInt8] {
            guard let file = fopen(path, "rb") else { throw .environment("cannot read \(path)") }
            defer { fclose(file) }
            var out: [UInt8] = [], buffer = [UInt8](repeating: 0, count: 65536)
            while case let count = fread(&buffer, 1, buffer.count, file), count > 0 { out += buffer[..<count] }
            return out
        }
        func text(_ path: String) throws(Failure) -> String { String(decoding: try read(path), as: UTF8.self) }
        let log = path("log")
        func check(_ status: Int32, log: String) throws(Failure) {
            guard status != 0 else { return }
            let message = (try? text(log)) ?? ""
            throw status < 0 ? .environment("cannot run \(clang)") : .source(message.replacingAll(directory + "/", ""))
        }
        // Starting clang takes longer than what each step has it do, so those
        // the steps need are started at once, and read their input when the
        // step before has made it.
        var waiting: [ClangProcess] = []
        defer { for process in waiting { process.cancel() } }
        func start(_ arguments: [String], _ output: String) -> ClangProcess {
            let process = ClangProcess(clang, arguments + ["-", "-o", path(output)], output: directory + "/" + output, log: path(output + ".log"))
            waiting.append(process)
            return process
        }
        func finish(_ process: ClangProcess, _ input: String) throws(Failure) { try check(process.finish(input), log: process.log) }
        func own<T>(_ body: () throws -> T) throws(Failure) -> T {
            do { return try body() } catch { throw .source((error as? ShaderSourceError)?.message ?? "\(error)") }
        }

        mkdir(directory + "/simd", 0o700)
        for header in headers { _ = try write(header, "") }
        let macros = options.macros.map { "#define \($0.name) \($0.value)\n" }.joined()
        let prefix = try write("macros.h", MetalHeader.macros)
        // The language's own macros, not those of the machine Perry is on.
        let target = ["-target", "spir64-unknown-unknown", "-w"]
        let math = options.fastMath ? ["-ffast-math"] : ["-ffp-contract=off"]
        let language = target + math + ["-std=c++17", "-fdeclspec", "-ffreestanding", "-nostdinc", "-fno-exceptions", "-fno-rtti",
                                        "-fno-threadsafe-statics", "-fno-builtin", "-O1"]
        let lower = ["-x", "c++", "-Xclang", "-disable-llvm-passes", "-S", "-emit-llvm"]
        // Vector combining takes a load of a few lanes apart again, on what it
        // costs a CPU: each is then an access of its own to the GPU.
        let optimize = ["-x", "ir", "-O1", "-fno-vectorize", "-fno-slp-vectorize", "-mllvm", "-disable-vector-combine", "-S", "-emit-llvm"]
        let assemble = ["-x", "ir", "-O0", "-Xclang", "-disable-llvm-passes", "-c", "-emit-llvm"]

        let preprocessor = start(target + ["-E", "-P", "-x", "c++", "-std=c++14", "-undef", "-nostdinc", "-I", directory, "-include", prefix], "expanded")
        let header = MetalHeader.text(fastMath: options.fastMath)
        let precompiled = cache.flatMap { precompiledHeader(header, language, clang: clang, in: $0, log: log) }
        let compiler = precompiled.map { start(language + ["-include-pch", $0] + lower, "program.ll") }
        let optimizer = start(target + optimize, "optimized.ll")
        var assemblers = [start(target + assemble, "finished0.bc")]

        // Errors are to have the name and lines of the app's source.
        try finish(preprocessor, macros + "#line 1 \"program_source\"\n" + source)
        let preprocessed = MetalHeader.structures + (try text(preprocessor.output))
        let rewriter = try own { try SourceRewriter(preprocessed, constants: options.constants) }
        guard !rewriter.entries.isEmpty else { throw .source("the source has no vertex, fragment or kernel function") }

        var assembly = directory + "/program.ll"
        if compiler == nil || compiler?.finish(rewriter.output) != 0 {
            // The source's error, which this reports, or the precompiled
            // header's, which is then not to be used again.
            let whole = start(language + lower, "whole.ll")
            try finish(whole, header + rewriter.output)
            if let precompiled { unlink(precompiled) }
            assembly = whole.output
        }
        var air = AIRText(entries: rewriter.entries, structures: rewriter.structureFields)
        let unlinked = try text(assembly)
        try finish(optimizer, try own { try air.link(unlinked) })
        let single = try text(optimizer.output)
        let modules = try own { try air.finish(single) }
        var functions: [(entry: ShaderEntry, bitcode: [UInt8])] = []
        for (number, module) in modules.enumerated() {
            // The one after this starts while this works.
            if number + 1 < modules.count { assemblers.append(start(target + assemble, "finished\(number + 1).bc")) }
            // Without a name, clang writes the file's.
            try finish(assemblers[number], "source_filename = \"program_source\"\n" + module)
            functions.append((rewriter.entries[number], try read(assemblers[number].output)))
        }
        return LibraryWriter.library(functions)
    }

    /// One thread makes the header, and the others wait for it.
    private static let headerLock = Mutex(())

    /// The precompiled header in `directory`, made if it is not there. Its
    /// name has a hash of the header, the arguments and the clang that made
    /// it, as no other can read it.
    private static func precompiledHeader(_ header: String, _ arguments: [String], clang: String, in directory: String, log: String) -> String? {
        var information = stat()
        guard stat(clang, &information) == 0 else { return nil }
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for text in [header, arguments.joined(separator: " "), "\(clang) \(information.st_size) \(information.st_ino)"] {
            for byte in text.utf8 { hash = (hash ^ UInt64(byte)) &* 0x0000_0100_0000_01b3 }
        }
        let base = directory + "/header-" + String(hash, radix: 16), result = base + ".pch"
        return headerLock.withLock { _ in
            if access(result, R_OK) == 0 { return result }
            mkdir(directory, 0o755)
            // Under names of this process, as another may be at it too. clang
            // wants the header it read to be there when it reads the result.
            let partial = "\(base).\(getpid()).partial", text = base + ".h"
            guard let file = fopen(partial, "wb") else { return nil }
            var header = header
            let written = header.withUTF8 { fwrite($0.baseAddress, 1, $0.count, file) == $0.count }
            guard fclose(file) == 0, written, rename(partial, text) == 0,
                  spawn(clang, arguments + ["-Xclang", "-fno-pch-timestamp", "-Xclang", "-fpch-instantiate-templates",
                                            "-x", "c++-header", text, "-o", partial], log: log) == 0,
                  rename(partial, result) == 0 else {
                unlink(partial)
                return nil
            }
            return result
        }
    }

    /// Runs a program with its output in `log`; its status, or -1.
    private static func spawn(_ program: String, _ arguments: [String], log: String) -> Int32 {
        guard let child = launch(program, arguments, input: nil, log: log) else { return -1 }
        return wait(child)
    }

    /// Starts a program that reads `input`, or nothing, with what it prints
    /// in `log`.
    fileprivate static func launch(_ program: String, _ arguments: [String], input: Int32?, log: String) -> pid_t? {
        #if canImport(Darwin)
        var actions: posix_spawn_file_actions_t?
        #else
        var actions = posix_spawn_file_actions_t()
        #endif
        posix_spawn_file_actions_init(&actions)
        defer { posix_spawn_file_actions_destroy(&actions) }
        if let input {
            posix_spawn_file_actions_adddup2(&actions, input, 0)
        } else {
            posix_spawn_file_actions_addopen(&actions, 0, "/dev/null", O_RDONLY, 0)
        }
        posix_spawn_file_actions_addopen(&actions, 1, log, O_WRONLY | O_CREAT | O_TRUNC, 0o600)
        posix_spawn_file_actions_adddup2(&actions, 1, 2)
        var argv: [UnsafeMutablePointer<CChar>?] = ([program] + arguments).map { strdup($0) }
        argv.append(nil)
        // Not the app's environment, whose library paths are for the app.
        let path = getenv("PATH").map { String(cString: $0) } ?? "/usr/bin:/bin"
        var environment: [UnsafeMutablePointer<CChar>?] = [strdup("PATH=" + path), strdup("LC_ALL=C"), nil]
        defer { for pointer in argv + environment { free(pointer) } }
        var child: pid_t = 0
        guard posix_spawn(&child, program, &actions, nil, &argv, &environment) == 0 else { return nil }
        return child
    }

    fileprivate static func wait(_ child: pid_t) -> Int32 {
        var status: Int32 = 0
        while waitpid(child, &status, 0) < 0 {
            // The app may collect its children itself; what the program
            // wrote then says whether it worked.
            if errno != EINTR { return errno == ECHILD ? 0 : -1 }
        }
        return status & 0x7f == 0 ? status >> 8 & 0xff : -1
    }
}

/// A clang that has been started and waits for its input.
private final class ClangProcess {
    let output: String, log: String
    private var child: pid_t?
    /// This end of its standard input: a socket, as writing to a pipe whose
    /// reader is gone would end the app with SIGPIPE.
    private var input: Int32 = -1

    init(_ clang: String, _ arguments: [String], output: String, log: String) {
        (self.output, self.log) = (output, log)
        var ends: [Int32] = [-1, -1]
        // No other program the app starts meanwhile may hold this end open:
        // clang would wait for more.
        #if canImport(Darwin)
        guard socketpair(AF_UNIX, SOCK_STREAM, 0, &ends) == 0 else { return }
        var on: Int32 = 1
        setsockopt(ends[0], SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        for end in ends { _ = fcntl(end, F_SETFD, FD_CLOEXEC) }
        #else
        guard socketpair(AF_UNIX, Int32(SOCK_STREAM.rawValue | SOCK_CLOEXEC.rawValue), 0, &ends) == 0 else { return }
        #endif
        child = ShaderCompiler.launch(clang, arguments, input: ends[1], log: log)
        close(ends[1])
        input = ends[0]
    }

    /// Gives it the input and waits for it to end: its status, or -1.
    func finish(_ text: String) -> Int32 {
        guard let child else { return -1 }
        var text = text
        text.withUTF8 { bytes in
            #if canImport(Darwin)
            let flags: Int32 = 0
            #else
            let flags = Int32(MSG_NOSIGNAL)
            #endif
            var sent = 0
            while sent < bytes.count {
                let count = send(input, bytes.baseAddress! + sent, bytes.count - sent, flags)
                // One that ended without reading it all has an error to report.
                if count < 0, errno != EINTR { break }
                sent += max(count, 0)
            }
        }
        self.child = nil
        closeInput()
        return ShaderCompiler.wait(child)
    }

    /// Ends one that turned out not to be needed.
    func cancel() {
        if let child {
            kill(child, SIGKILL)
            _ = ShaderCompiler.wait(child)
            self.child = nil
        }
        closeInput()
    }

    private func closeInput() {
        if input >= 0 { close(input) }
        input = -1
    }
}

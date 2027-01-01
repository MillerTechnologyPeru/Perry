import Foundation
import Testing
@testable import PerryShaderCompiler

/// Metal Shading Language source to a library, in the steps that need no
/// compiler and, where there is a clang, whole.
@Suite("Metal source")
struct ShaderCompilerTests {
    static let program = """
    #include <metal_stdlib>
    using namespace metal;
    #define LOCATION(n) [[attribute(n)]]
    struct Uniforms { float4x4 transform; packed_float3 light; float strength; };
    struct In { float3 position LOCATION(0); float2 uv LOCATION(1); };
    struct Out { float4 position [[position]]; float2 uv [[user(uv)]]; uint layer [[flat]]; };
    constexpr sampler smooth(filter::linear, address::repeat);
    static float3 lit(float3 color, constant Uniforms &u) { return saturate(color * u.strength + float3(u.light) * 0.5); }
    vertex Out draw_vertex(In in [[stage_in]], constant Uniforms &u [[buffer(1)]], uint id [[instance_id]]) {
        Out out;
        out.position = u.transform * float4(in.position, 1);
        out.uv.yx = in.uv.xy;
        out.layer = id;
        return out;
    }
    fragment half4 draw_fragment(Out in [[stage_in]], texture2d<float> image, constant Uniforms &u [[buffer(0)]]) {
        float4 color = image.sample(smooth, in.uv);
        if (color.a < 0.5) { discard_fragment(); }
        return half4(half3(lit(color.rgb, u)), 1.0h);
    }
    """

    static let hasClang = ShaderCompiler.clang != nil

    @Test("Entry points are read with their arguments and indexes")
    func entries() throws {
        let rewriter = try SourceRewriter(Self.program.replacingOccurrences(of: "LOCATION(0)", with: "[[attribute(0)]]")
            .replacingOccurrences(of: "LOCATION(1)", with: "[[attribute(1)]]"))
        #expect(rewriter.entries.map(\.name) == ["draw_vertex", "draw_fragment"])
        #expect(rewriter.entries.map(\.stage) == [.vertex, .fragment])
        let vertex = rewriter.entries[0].parameters
        #expect(vertex.map(\.kind) == [.stageIn, .buffer, .value])
        #expect(vertex[0].fields.map { $0.attribute("attribute") } == ["0", "1"])
        #expect(vertex[1].index == 1 && vertex[1].space == 2 && vertex[1].isReference && vertex[1].isReadOnly)
        let fragment = rewriter.entries[1].parameters
        #expect(fragment[1].kind == .texture && fragment[1].index == 0)
        #expect(fragment[1].value.type == "texture2d<float, metal::access::sample>")
        #expect(!rewriter.output.contains("[["))
    }

    @Test("An empty stage input leaves the following buffer usable", .enabled(if: hasClang, "needs clang"))
    func emptyStageInput() throws {
        let library = try ShaderCompiler.compile("""
        #include <metal_stdlib>
        using namespace metal;
        struct Inputs {};
        fragment float4 solid(Inputs in [[stage_in]], constant float4 &color [[buffer(0)]]) {
            return color;
        }
        """)
        #expect(library.starts(with: Array("MTLB".utf8)))
    }

    @Test("Metal scalar names and unqualified bit casts", .enabled(if: hasClang, "needs clang"))
    func scalarAliases() throws {
        let library = try ShaderCompiler.compile("""
        #include <metal_stdlib>
        using metal::uint;
        fragment metal::float4 unpack(constant uint &bits [[buffer(0)]]) {
            metal::uchar low = metal::uchar(bits);
            return metal::float4(as_type<float>(bits), float(low), 0.0, 1.0);
        }
        """)
        #expect(library.starts(with: Array("MTLB".utf8)))
    }

    @Test("Qualified sampler and texture with a scalar select operand", .enabled(if: hasClang, "needs clang"))
    func qualifiedResources() throws {
        _ = try ShaderCompiler.compile("""
        #include <metal_stdlib>
        fragment metal::float4 sampleColor(metal::texture2d<float> tex [[texture(0)]],
                                           metal::sampler s [[sampler(0)]],
                                           constant metal::int2 &v [[buffer(0)]]) {
            metal::int2 p = metal::select(v, 1, v == 0);
            return tex.sample(s, metal::float2(p));
        }
        """)
    }

    @Test("What is not supported is an error that names it", arguments: [
        ("fragment float4 f(array<texture2d<float>, 2> t [[texture(0)]]) { return 0; }", "array<texture2d<float>,2>"),
        ("fragment float4 f(Missing in [[stage_in]]) { return 0; }", "in"),
    ])
    func unsupported(source: String, name: String) {
        let error = #expect(throws: ShaderSourceError.self) { try SourceRewriter(source) }
        #expect(error?.message.contains(name) == true)
    }

    @Test("A literal is a float, or a half where it says so")
    func literals() throws {
        let output = try SourceRewriter("constant float a = 1.5, b = 1e3, c = 2.0h; constant int d = 0x1e, e = 12;").output
        #expect(output.contains("1.5f") && output.contains("1e3f") && output.contains("half(2.0f)"))
        #expect(output.contains("0x1e,") && output.contains("12;"))
    }

    @Test("The library's hash is SHA-256")
    func hash() {
        func hex(_ text: String) -> String { LibraryWriter.sha256(Array(text.utf8)).map { String(format: "%02x", $0) }.joined() }
        #expect(hex("abc") == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        #expect(hex("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq") == "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1")
    }

    @Test("A program compiles to a library with a function for each entry point", .enabled(if: hasClang, "needs clang"))
    func library() throws {
        let library = try ShaderCompiler.compile(Self.program)
        #expect(library.starts(with: Array("MTLB".utf8)))
        func word(_ at: Int) -> Int { (0..<8).reduce(0) { $0 | Int(library[at + $1]) << ($1 * 8) } }
        #expect(word(16) == library.count)
        let functions = word(24)
        #expect(library[functions] == 2)
        let text = String(decoding: library, as: Unicode.ASCII.self)
        #expect(text.contains("draw_vertex") && text.contains("draw_fragment"))
    }

    @Test("Packed vector swizzles preserve scalar layout", .enabled(if: hasClang, "needs clang"))
    func packedSwizzles() throws {
        let source = """
        using namespace metal;
        static_assert(sizeof(packed_float3) == 3 * sizeof(float));
        static_assert(alignof(packed_float4) == alignof(float));
        fragment float4 packed_test() {
            packed_float4 clip(1.0f, 2.0f, 3.0f, 4.0f);
            clip.yx = clip.zw;
            return float4(clip.xy, clip.rg);
        }
        """
        let library = try ShaderCompiler.compile(source)
        #expect(library.starts(with: Array("MTLB".utf8)))
        #expect(throws: ShaderCompiler.Failure.self) {
            try ShaderCompiler.compile(source.replacingOccurrences(of: "clip.yx", with: "clip.xx"))
        }
    }

    @Test("Neighbouring elements of an array are read at once")
    func neighbours() throws {
        func rewritten(_ expression: String) throws -> Bool {
            try SourceRewriter("struct Cell { uint value[4]; }; kernel void f(device Cell *cells [[buffer(0)]], uint i [[thread_position_in_grid]]) { \(expression); }")
                .output.contains("_impl::lanes<")
        }
        // As HLSLcc writes them, in any order, and as floats' bits.
        #expect(try rewritten("uint4 a = uint4(cells[i].value[(0x0 >> 2) + 0], cells[i].value[(0x0 >> 2) + 1], cells[i].value[(0x0 >> 2) + 2], cells[i].value[(0x0 >> 2) + 3])"))
        #expect(try rewritten("float2 a = float2(as_type<float>(cells[i].value[(0x8 >> 2) + 1]), as_type<float>(cells[i].value[(0x8 >> 2) + 0]))"))
        // Not two cells', elements too far apart, or what may change between.
        #expect(try !rewritten("uint2 a = uint2(cells[i].value[0], cells[i + 1].value[1])"))
        #expect(try !rewritten("uint2 a = uint2(cells[i].value[0], cells[i].value[4])"))
        #expect(try !rewritten("uint2 a = uint2(cells[i++].value[0], cells[i++].value[1])"))
        #expect(try !rewritten("uint2 a = uint2(cells[next()].value[0], cells[next()].value[1])"))
        #expect(try !rewritten("uint2 a = uint2(cells[i].value[0], i)"))
    }

    @Test("Arrays read at once compile, whatever holds them", .enabled(if: hasClang, "needs clang"))
    func neighboursCompile() throws {
        let library = try ShaderCompiler.compile("""
        #include <metal_stdlib>
        using namespace metal;
        struct Cell { uint value[4]; }; struct Short { uint value[3]; }; struct Half { half value[4]; }; struct Lanes { float4 value; };
        kernel void f(device Cell *cells [[buffer(0)]], const device Short *shorts [[buffer(1)]], const device Half *halves [[buffer(2)]],
                      constant Lanes &lanes [[buffer(3)]], uint i [[thread_position_in_grid]]) {
            uint4 all = uint4(cells[i].value[0], cells[i].value[1], cells[i].value[2], cells[i].value[3]);
            float3 last = float3(as_type<float>(cells[i].value[3]), as_type<float>(cells[i].value[2]), as_type<float>(cells[i].value[1]));
            uint3 three = uint3(shorts[i].value[0], shorts[i].value[1], shorts[i].value[2]);
            int2 two = int2(shorts[i].value[1], shorts[i].value[2]);
            float2 mixed = float2(halves[i].value[0], halves[i].value[1]) + float2(lanes.value[2], lanes.value[3]);
            cells[i].value[0] = all.x + all.w + three.z + uint(two.y) + uint(last.x + mixed.y);
        }
        """)
        #expect(library.starts(with: Array("MTLB".utf8)))
    }

    /// As Unity writes them, for where a render pass's outputs go.
    private static let remapped = """
    #include <metal_stdlib>
    using namespace metal;
    constant uint32_t remap [[ function_constant(1) ]];
    constant const uint remap_0 = (remap >> 4) & 0xF;
    constant bool tinted [[function_constant(tint_index)]];
    constant float2 scale [[function_constant(3)]];
    struct Out { float4 color [[ color(remap_0) ]]; };
    fragment Out paint(constant float4 &tint [[buffer(remap_0 + 1)]]) {
        Out out;
        out.color = is_function_constant_defined(tinted) && tinted ? tint * scale.x : float4(scale, 0, 1);
        return out;
    }
    """

    @Test("Function constants have the values given, in attributes' indexes too")
    func functionConstants() throws {
        let set = [ShaderConstant(index: 1, name: nil, value: "50u"), ShaderConstant(index: nil, name: "tinted", value: "true")]
        let entry = try #require(try SourceRewriter(Self.remapped, constants: set).entries.first)
        #expect(entry.outputs.first?.attribute("color") == "3")
        #expect(entry.parameters.first?.index == 4)
        let plain = try #require(try SourceRewriter(Self.remapped).entries.first)
        #expect(plain.outputs.first?.attribute("color") == "0")
    }

    @Test("A source with function constants compiles for each set of values", .enabled(if: hasClang, "needs clang"))
    func specialized() throws {
        var options = ShaderOptions()
        let plain = try ShaderCompiler.compile(Self.remapped, options)
        options.constants = [ShaderConstant(index: 1, name: nil, value: "16u"), ShaderConstant(index: nil, name: "tinted", value: "true"),
                             ShaderConstant(index: 3, name: nil, value: "__builtin_bit_cast(float, 0x3f000000u), __builtin_bit_cast(float, 0x3f800000u)")]
        #expect(try ShaderCompiler.compile(Self.remapped, options) != plain)
    }

    /// As Unity 2021 writes them: an array, and no function constants.
    private static let remappedByArray = """
    #ifndef XLT_REMAP_O
        #define XLT_REMAP_O {0, 1, 2, 3, 4, 5, 6, 7}
    #endif
    constexpr constant uint xlt_remap_o[] = XLT_REMAP_O;
    struct In { float4 color [[ user(COLOR0) ]]; };
    struct Out { float4 first [[ color(xlt_remap_o[0]) ]]; float4 second [[ color(xlt_remap_o[1]) ]]; };
    fragment Out paint(In input [[ stage_in ]]) { return { input.color, input.color }; }
    """

    @Test("An attribute's index can be an element of a constant array", .enabled(if: hasClang, "needs clang"))
    func constantArrays() throws {
        let source = "constexpr constant uint xlt_remap_o[] = {5, 2 + 1};\n" + Self.remappedByArray.split(separator: "\n").dropFirst(4).joined(separator: "\n")
        let entry = try #require(try SourceRewriter(source).entries.first)
        #expect(entry.outputs.map { $0.attribute("color") } == ["5", "3"])
        var options = ShaderOptions()
        let plain = try ShaderCompiler.compile(Self.remappedByArray, options)
        options.macros = [(name: "XLT_REMAP_O", value: "{5, 3}")]
        #expect(try ShaderCompiler.compile(Self.remappedByArray, options) != plain)
    }

    @Test("Integer expressions of constants", arguments: [
        ("1 + 2 * 3", 7), ("(mask >> 4) & 0xFu", 2), ("mask == 0x21 && !false ? 5 : 6", 5), ("uint(mask) % 16 | 8", 9), ("1 << 3 >> 1", 4),
        ("mask < 3 || 2 <= 1", 0), ("-~4", 5), ("missing", nil), ("1 +", nil), ("4 / 0", nil),
        ("list[1]", 9), ("list[mask - 0x21] + 1", 4), ("list[3]", nil), ("list", nil), ("mask[0]", nil),
    ] as [(String, Int?)])
    func expressions(text: String, value: Int?) {
        let constants = ["mask": SourceRewriter.tokenize("0x21"), "list": SourceRewriter.tokenize("{3, (4 + 5), mask}")]
        #expect(ConstantExpression.value(of: SourceRewriter.tokenize(text), with: constants) == value)
    }

    @Test("Lanes of a vector of bool are written", .enabled(if: hasClang, "needs clang"))
    func boolLanes() throws {
        let library = try ShaderCompiler.compile("""
        using namespace metal;
        kernel void lanes(constant int4 &limit [[buffer(0)]], device uint *out [[buffer(1)]], uint3 at [[thread_position_in_grid]]) {
            bool2 past;
            past.xy = (int2(at.xy) >= limit.xy);
            past.x = past.y || past.x;
            bool4 all = bool4(past, past);
            all.zw = all.yx;
            all[at.x & 3] = past.x;
            bool3 few(true);
            few.y = all[at.y & 3];
            if (past.x && few.y) return;
            out[at.x] = uint(all.w) + uint(few[1]);
        }
        """)
        #expect(library.starts(with: Array("MTLB".utf8)))
    }

    @Test("Macros and exact math are taken from the options", .enabled(if: hasClang, "needs clang"))
    func options() throws {
        let source = "#ifndef COUNT\n#error no count\n#endif\nusing namespace metal; kernel void k(device float *o [[buffer(0)]]) { o[COUNT] = sin(o[0]); }"
        #expect(throws: ShaderCompiler.Failure.self) { try ShaderCompiler.compile(source) }
        let fast = try ShaderCompiler.compile(source, ShaderOptions(macros: [("COUNT", "3")]))
        let exact = try ShaderCompiler.compile(source, ShaderOptions(fastMath: false, macros: [("COUNT", "3")]))
        func has(_ library: [UInt8], _ name: String) -> Bool { library.firstRange(of: Array(name.utf8)) != nil }
        #expect(has(fast, "air.fast_sin.f32") && has(exact, "air.sin.f32"))
    }

    @Test("An error names the source's own line", .enabled(if: ShaderCompiler.clang != nil, "needs clang"))
    func errorLines() throws {
        let macros = ShaderOptions(macros: [("A", "1"), ("B", "2")])
        for (source, line) in [("kernel void f() {}\n\n#error stop\n", 3), ("#if A != 1 || B != 2\n#error macros\n#endif\n#include <nothing>\n", 4)] {
            let error = #expect(throws: ShaderCompiler.Failure.self) { try ShaderCompiler.compile(source, macros) }
            #expect(error?.message.contains("program_source:\(line):") == true, "\(error?.message ?? "")")
        }
    }

    @Test("A source longer than a socket holds reaches clang whole", .enabled(if: ShaderCompiler.clang != nil, "needs clang"))
    func longSource() throws {
        let source = "kernel void f(device float *a [[buffer(0)]], uint i [[thread_position_in_grid]]) { a[i] = 1.0f; }\n"
        let long = String(repeating: "// nothing here but a comment that makes the source longer\n", count: 40_000) + source
        #expect(try ShaderCompiler.compile(long) == ShaderCompiler.compile(source))
    }

    @Test("A precompiled header changes nothing, and a bad one is replaced", .enabled(if: hasClang, "needs clang"))
    func precompiledHeader() throws {
        let cache = FileManager.default.temporaryDirectory.appending(path: "perry-shader-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: cache) }
        let expected = try ShaderCompiler.compile(Self.program)
        #expect(try ShaderCompiler.compile(Self.program, cache: cache.path) == expected)
        func made() throws -> URL? {
            try FileManager.default.contentsOfDirectory(at: cache, includingPropertiesForKeys: nil).first { $0.pathExtension == "pch" }
        }
        let header = try #require(try made())
        try Data("not one".utf8).write(to: header)
        #expect(try ShaderCompiler.compile(Self.program, cache: cache.path) == expected)
        #expect(try made() == nil)
        #expect(try ShaderCompiler.compile(Self.program, cache: cache.path) == expected)
        #expect(try made() != nil)
        #expect(throws: ShaderCompiler.Failure.self) {
            try ShaderCompiler.compile("using namespace metal; fragment float4 f() { return missing_name; }", cache: cache.path)
        }
        #expect(try made() != nil)
    }

    @Test("An error is the compiler's, on the app's names", .enabled(if: hasClang, "needs clang"))
    func diagnostics() {
        let error = #expect(throws: ShaderCompiler.Failure.self) {
            try ShaderCompiler.compile("using namespace metal; fragment float4 f() { return missing_name; }")
        }
        #expect(error?.message.contains("missing_name") == true)
    }
}

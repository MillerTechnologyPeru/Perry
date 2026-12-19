#if os(Android)
import CPerryJavaScriptEngine
import Glibc

// An isolate of androidx.javascriptengine as a JSContext's engine: requests to the runtime in
// AndroidRuntime.swift, their answers, and the loop that runs the native calls the script made.

// MARK: - JSON

indirect enum JSON {
    case null, bool(Bool), number(Double), string(String), array([JSON]), object([(String, JSON)])
}

struct JSONParser {
    let bytes: [UInt8]
    var position = 0

    init(_ text: String) { bytes = Array(text.utf8) }

    static func parse(_ text: String) -> JSON? {
        var parser = JSONParser(text)
        return parser.value()
    }

    mutating func skip() { while position < bytes.count, bytes[position] == 32 || bytes[position] == 10 || bytes[position] == 13 || bytes[position] == 9 { position += 1 } }

    mutating func value() -> JSON? {
        skip()
        guard position < bytes.count else { return nil }
        switch bytes[position] {
        case UInt8(ascii: "n"): position += 4; return .null
        case UInt8(ascii: "t"): position += 4; return .bool(true)
        case UInt8(ascii: "f"): position += 5; return .bool(false)
        case UInt8(ascii: "\""): return string().map(JSON.string)
        case UInt8(ascii: "["):
            position += 1
            var items: [JSON] = []
            skip()
            if position < bytes.count, bytes[position] == UInt8(ascii: "]") { position += 1; return .array(items) }
            while let item = value() {
                items.append(item)
                skip()
                guard position < bytes.count else { return nil }
                if bytes[position] == UInt8(ascii: ",") { position += 1; continue }
                if bytes[position] == UInt8(ascii: "]") { position += 1; return .array(items) }
                return nil
            }
            return nil
        case UInt8(ascii: "{"):
            position += 1
            var items: [(String, JSON)] = []
            skip()
            if position < bytes.count, bytes[position] == UInt8(ascii: "}") { position += 1; return .object(items) }
            while true {
                skip()
                guard let key = string() else { return nil }
                skip()
                guard position < bytes.count, bytes[position] == UInt8(ascii: ":") else { return nil }
                position += 1
                guard let item = value() else { return nil }
                items.append((key, item))
                skip()
                guard position < bytes.count else { return nil }
                if bytes[position] == UInt8(ascii: ",") { position += 1; continue }
                if bytes[position] == UInt8(ascii: "}") { position += 1; return .object(items) }
                return nil
            }
        default:
            let start = position
            while position < bytes.count, "+-.eE0123456789".utf8.contains(bytes[position]) { position += 1 }
            guard let number = Double(String(decoding: bytes[start..<position], as: UTF8.self)) else { return nil }
            return .number(number)
        }
    }

    mutating func string() -> String? {
        guard position < bytes.count, bytes[position] == UInt8(ascii: "\"") else { return nil }
        position += 1
        var units: [UInt16] = []
        var plain: [UInt8] = []
        func flush() {
            if !plain.isEmpty { units.append(contentsOf: String(decoding: plain, as: UTF8.self).utf16); plain.removeAll(keepingCapacity: true) }
        }
        while position < bytes.count {
            let byte = bytes[position]
            position += 1
            if byte == UInt8(ascii: "\"") {
                flush()
                return String(decoding: units, as: UTF16.self)
            }
            if byte != UInt8(ascii: "\\") { plain.append(byte); continue }
            flush()
            guard position < bytes.count else { return nil }
            let escape = bytes[position]
            position += 1
            switch escape {
            case UInt8(ascii: "n"): units.append(10)
            case UInt8(ascii: "t"): units.append(9)
            case UInt8(ascii: "r"): units.append(13)
            case UInt8(ascii: "b"): units.append(8)
            case UInt8(ascii: "f"): units.append(12)
            case UInt8(ascii: "u"):
                guard position + 4 <= bytes.count, let unit = UInt16(String(decoding: bytes[position..<position + 4], as: UTF8.self), radix: 16) else { return nil }
                position += 4
                units.append(unit)
            default: units.append(UInt16(escape))
            }
        }
        return nil
    }
}

/// A string as a JSON (and JavaScript) string literal.
func jsonQuote(_ text: String) -> String {
    var result = "\""
    for scalar in text.unicodeScalars {
        switch scalar {
        case "\"": result += "\\\""
        case "\\": result += "\\\\"
        case "\n": result += "\\n"
        case "\r": result += "\\r"
        case "\t": result += "\\t"
        default:
            if scalar.value < 32 || scalar.value == 0x2028 || scalar.value == 0x2029 {
                let hex = String(scalar.value, radix: 16)
                result += "\\u" + String(repeating: "0", count: 4 - hex.count) + hex
            } else {
                result.unicodeScalars.append(scalar)
            }
        }
    }
    return result + "\""
}

// MARK: - Values as they come back

/// A value of the isolate, as the host holds it: primitives themselves, objects by handle.
indirect enum Wire {
    case undefined, null, bool(Bool), number(Double), string(String)
    /// An object of the isolate: its handle and kind (a array, d date, f function, e error, r regexp, y symbol, b bigint, o other).
    case handle(Int, UInt8)
    /// A native object or block, by id, as the script has it.
    case native(Int)
    // Only from toObject and the like.
    case array([Wire]), dictionary([(String, Wire)]), date(Double)

    init(_ json: JSON) {
        switch json {
        case .null: self = .null
        case .bool(let value): self = .bool(value)
        case .number(let value): self = .number(value)
        case .string(let value): self = .string(value)
        case .object: self = .undefined
        case .array(let items):
            guard case .number(let tag)? = items.first else { self = .undefined; return }
            switch Int(tag) {
            case 1:
                if case .string(let text)? = items.dropFirst().first {
                    self = .number(text == "NaN" ? .nan : text == "Infinity" ? .infinity : text == "-Infinity" ? -.infinity : -0.0)
                } else { self = .undefined }
            case 2:
                if items.count > 2, case .number(let id) = items[1], case .string(let kind) = items[2] {
                    self = .handle(Int(id), kind.utf8.first ?? UInt8(ascii: "o"))
                } else if case .number(let id)? = items.dropFirst().first {
                    self = .handle(Int(id), UInt8(ascii: "o"))
                } else { self = .undefined }
            case 3:
                if case .number(let id)? = items.dropFirst().first { self = .native(Int(id)) } else { self = .undefined }
            case 4:
                if case .array(let elements)? = items.dropFirst().first { self = .array(elements.map(Wire.init)) } else { self = .undefined }
            case 5:
                var pairs: [(String, Wire)] = []
                if case .array(let entries)? = items.dropFirst().first {
                    for entry in entries {
                        if case .array(let pair) = entry, pair.count == 2, case .string(let key) = pair[0] { pairs.append((key, Wire(pair[1]))) }
                    }
                }
                self = .dictionary(pairs)
            case 6:
                if case .number(let milliseconds)? = items.dropFirst().first { self = .date(milliseconds) } else { self = .date(0) }
            default: self = .undefined
            }
        }
    }

    /// The value as a script argument: literals, or [2, handle] and [3, id].
    var spec: String {
        switch self {
        case .undefined: return "[0]"
        case .null: return "null"
        case .bool(let value): return value ? "true" : "false"
        case .number(let value): return numberSpec(value)
        case .string(let value): return jsonQuote(value)
        case .handle(let id, _): return "[2,\(id)]"
        case .native(let id): return "[3,\(id)]"
        case .array(let items): return "[4,[" + items.map(\.spec).joined(separator: ",") + "]]"
        case .dictionary(let pairs): return "[5,[" + pairs.map { "[\(jsonQuote($0.0)),\($0.1.spec)]" }.joined(separator: ",") + "]]"
        case .date(let milliseconds): return "[6,\(numberSpec(milliseconds))]"
        }
    }
}

func numberSpec(_ value: Double) -> String {
    if value.isNaN { return "[1,\"NaN\"]" }
    if value.isInfinite { return value < 0 ? "[1,\"-Infinity\"]" : "[1,\"Infinity\"]" }
    if value == 0 && value.sign == .minus { return "[1,\"-0\"]" }
    return "\(value)"
}

// MARK: - The sandbox

func warn(_ message: String) {
    let line = "perry: JavaScriptCore: \(message)\n"
    line.withCString { _ = write(2, $0, strlen($0)) }
}

enum Sandbox {
    nonisolated(unsafe) private static var started: String?? = nil
    private static let lock = NSLockLike()

    /// Connects to the WebView's JavaScript sandbox once; nil if it is there, else why not.
    static func unavailableReason() -> String? {
        lock.lock()
        defer { lock.unlock() }
        if let started { return started }
        var reason = [CChar](repeating: 0, count: 512)
        let result: String? = perry_js_start(&reason, reason.count) ? nil : String(cString: reason)
        if let result { warn("no JavaScript engine: \(result)") }
        started = .some(result)
        return result
    }
}

final class NSLockLike: @unchecked Sendable {
    private var mutex = pthread_mutex_t()
    init(recursive: Bool = false) {
        var attributes = pthread_mutexattr_t()
        pthread_mutexattr_init(&attributes)
        if recursive { pthread_mutexattr_settype(&attributes, Int32(PTHREAD_MUTEX_RECURSIVE)) }
        pthread_mutex_init(&mutex, &attributes)
    }
    func lock() { pthread_mutex_lock(&mutex) }
    func unlock() { pthread_mutex_unlock(&mutex) }
}

// MARK: - An isolate

/// A native call a script made: a block or an exported method or setter, by id, with its this and arguments.
struct NativeCall {
    let call: Int
    let callee: Int
    let this: Wire
    let arguments: [Wire]
}

/// What running a native call came to, for the script's promise.
enum NativeReply {
    case none                  // a void call: nothing to resolve
    case value(String)         // a spec
    case thrown(String)        // a spec
}

enum Outcome {
    case value(Wire)
    case thrown(Wire)
    case failed(String)
}

final class Isolate: @unchecked Sendable {
    let id: Int32
    private let lock = NSLockLike(recursive: true)
    private var counts: [Int: Int] = [:]
    private var released: [Int] = []
    /// Runs a native call; set by the context that owns the isolate.
    var execute: ((NativeCall) -> NativeReply)?
    /// Native objects' properties as of now, for the script's copies: [id, [[name, spec]]] as JSON.
    var snapshots: (() -> String)?

    init?() {
        guard Sandbox.unavailableReason() == nil else { return nil }
        let isolate = perry_js_create()
        guard isolate >= 0 else { return nil }
        id = isolate
        guard case .string("ready")? = rawRequest(source: javaScriptRuntime, raw: true) else { return nil }
    }

    deinit { perry_js_close(id) }

    // Handles the host holds: one count per JSValue.
    func retain(_ handle: Int) {
        lock.lock(); counts[handle, default: 0] += 1; lock.unlock()
    }

    func release(_ handle: Int) {
        lock.lock()
        if handle != 0, let count = counts[handle] {
            if count <= 1 { counts[handle] = nil; released.append(handle) } else { counts[handle] = count - 1 }
        }
        lock.unlock()
    }

    private func evaluate(_ source: String) -> String? {
        var reason = [CChar](repeating: 0, count: 1024)
        var length = 0
        var bytes = Array(source.utf8)
        guard let result = perry_js_evaluate(id, &bytes, bytes.count, &length, &reason, reason.count) else {
            warn(String(cString: reason))
            return nil
        }
        defer { free(result) }
        return String(decoding: UnsafeBufferPointer(start: result, count: length), as: UTF8.self)
    }

    private func rawRequest(source: String, raw: Bool) -> Wire? {
        evaluate(source).map { .string($0) }
    }

    /// One request to the runtime: its outcome and the native calls made meanwhile.
    private func request(_ op: String, _ arguments: String) -> (Outcome, [NativeCall]) {
        let free = released.filter { counts[$0] == nil }
        released.removeAll()
        guard let text = evaluate("__p.x([\(free.map(String.init).joined(separator: ","))],\"\(op)\",\(arguments))"),
              case .object(let fields)? = JSONParser.parse(text) else { return (.failed("the JavaScript engine failed"), []) }
        var outcome = Outcome.value(.undefined)
        var calls: [NativeCall] = []
        for (key, value) in fields {
            switch key {
            case "v": outcome = .value(Wire(value))
            case "x": outcome = .thrown(Wire(value))
            case "c":
                guard case .array(let list) = value else { break }
                for entry in list {
                    guard case .array(let parts) = entry, parts.count == 4, case .number(let call) = parts[0], case .number(let callee) = parts[1],
                          case .array(let arguments) = parts[3] else { continue }
                    calls.append(NativeCall(call: Int(call), callee: Int(callee), this: Wire(parts[2]), arguments: arguments.map(Wire.init)))
                }
            default: break
            }
        }
        return (outcome, calls)
    }

    /// Runs an operation, then the native calls it caused and the ones their promises' continuations make, until
    /// the script has nothing more to ask. `arguments` is a JSON array.
    func run(_ op: String, _ arguments: String) -> Outcome {
        lock.lock()
        defer { lock.unlock() }
        var (outcome, calls) = request(op, arguments)
        var resolved = false
        while true {
            if calls.isEmpty {
                // Promise continuations run once the evaluation that settled them is over: another request sees what they asked.
                guard resolved else { break }
                resolved = false
                calls = request("flush", "[]").1
                continue
            }
            var results: [String] = []
            for call in calls {
                switch execute?(call) ?? .none {
                case .none: break
                case .value(let spec): results.append("[\(call.call),true,\(spec)]")
                case .thrown(let spec): results.append("[\(call.call),false,\(spec)]")
                }
            }
            calls = request("settle", "[[\(results.joined(separator: ","))],\(snapshots?() ?? "[]")]").1
            resolved = true
        }
        return outcome
    }
}

#endif

#if os(Android)
import Glibc
import PerryObjCInterop

// JSVirtualMachine, JSContext (an isolate), JSValue (a value of one, held by handle) and JSManagedValue, over
// Android's JavaScript engine. A virtual machine here is only a name: every context is an isolate with a heap
// of its own, so values cannot move between contexts but as plain data. See AndroidRuntime.swift.

// MARK: - Virtual machines

@ObjCClass("JSVirtualMachine")
public final class JSVirtualMachine: NSObject {
    @ObjCMethod("init")
    func initialize() -> Self { self }

    @ObjCMethod("addManagedReference:withOwner:") func addManagedReference(_ object: NSObject?, owner: NSObject?) {}
    @ObjCMethod("removeManagedReference:withOwner:") func removeManagedReference(_ object: NSObject?, owner: NSObject?) {}
}

// MARK: - Contexts

final class ContextState: @unchecked Sendable {
    let isolate: Isolate?
    let machine: Ref
    var exception: ValueState?
    var handler: ObjCBlock?
    var name: String?
    // What the script holds of ours (Natives).
    var nextId = 1
    var callables: [Int: Callable] = [:]
    var callableIds: [String: Int] = [:]
    var ids: [Ref: Int] = [:]
    var objects: [Int: Ref] = [:]
    var exportedIds: Set<Int> = []
    var exportedProperties: [Int: (object: Ref, properties: [Exports.Property])] = [:]

    init(isolate: Isolate?, machine: Ref) {
        self.isolate = isolate
        self.machine = ObjCRuntime.retain(machine)!
    }

    deinit {
        for object in objects.values { ObjCRuntime.release(object) }
        ObjCRuntime.release(machine)
    }
}

enum Contexts {
    static let states = StateTable<ContextState>()

    static func attach(_ context: Ref, machine: Ref) {
        let isolate = Isolate()
        let state = ContextState(isolate: isolate, machine: machine)
        states.set(context, state)
        let unretained = UInt(bitPattern: context)
        isolate?.execute = { call in Natives.execute(call, in: UnsafeMutableRawPointer(bitPattern: unretained)!) }
        isolate?.snapshots = { Natives.snapshots(UnsafeMutableRawPointer(bitPattern: unretained)!) }
    }

    /// An exception: to the handler if there is one, else kept as the context's exception.
    static func report(_ context: Ref, _ exception: Wire) {
        guard let state = states[context] else { return }
        let value = JSValues.make(exception, in: context)
        if let handler = state.handler {
            typealias Handler = @convention(c) (Ref, Ref?, Ref?) -> Void
            handler.function(as: Handler.self)(handler.object, context, value)
        } else {
            state.exception = value.flatMap { JSValues.state($0) }
        }
    }

    /// Runs an operation in the context, reporting an exception; the value, or undefined after one.
    static func run(_ context: Ref, _ op: String, _ arguments: String) -> Wire {
        guard let state = states[context], let isolate = state.isolate else {
            report(context, .string("JavaScript is not available: the device's WebView has no JavaScript sandbox"))
            return .undefined
        }
        switch isolate.run(op, arguments) {
        case .value(let wire): return wire
        case .thrown(let wire): report(context, wire); return .undefined
        case .failed(let message): report(context, .string(message)); return .undefined
        }
    }

    /// A script's top-level const, let and class declarations as var and var … = class, so that they outlive the
    /// evaluation as a script's do (the script runs as an indirect eval, whose own lexical scope they would stay in).
    /// Found by scanning for statements at depth 0 outside strings, templates and comments; a regular expression
    /// literal holding a quote or bracket can fool it, and then the declaration is left as it was.
    static func hoisted(_ script: String) -> String {
        guard script.contains("const ") || script.contains("let ") || script.contains("class ") else { return script }
        let bytes = Array(script.utf8)
        var result: [UInt8] = []
        var depth = 0
        var index = 0
        var statementStart = true
        func isWord(_ byte: UInt8) -> Bool { byte == 95 || byte == 36 || (byte >= 48 && byte <= 57) || (byte >= 65 && byte <= 90) || (byte >= 97 && byte <= 122) || byte >= 128 }
        func word(at index: Int, _ text: String) -> Bool {
            let letters = Array(text.utf8)
            guard index + letters.count < bytes.count, Array(bytes[index..<index + letters.count]) == letters, bytes[index + letters.count] == 32 || bytes[index + letters.count] == 9 else { return false }
            return index == 0 || !isWord(bytes[index - 1])
        }
        while index < bytes.count {
            let byte = bytes[index]
            if byte == UInt8(ascii: "\"") || byte == UInt8(ascii: "'") || byte == UInt8(ascii: "`") {
                let quote = byte
                result.append(byte)
                index += 1
                while index < bytes.count, bytes[index] != quote {
                    if bytes[index] == UInt8(ascii: "\\"), index + 1 < bytes.count { result.append(bytes[index]); index += 1 }
                    result.append(bytes[index])
                    index += 1
                }
                if index < bytes.count { result.append(bytes[index]); index += 1 }
                statementStart = false
                continue
            }
            if byte == UInt8(ascii: "/"), index + 1 < bytes.count, bytes[index + 1] == UInt8(ascii: "/") {
                while index < bytes.count, bytes[index] != 10 { result.append(bytes[index]); index += 1 }
                continue
            }
            if byte == UInt8(ascii: "/"), index + 1 < bytes.count, bytes[index + 1] == UInt8(ascii: "*") {
                result.append(contentsOf: [byte, bytes[index + 1]])
                index += 2
                while index < bytes.count, !(bytes[index] == UInt8(ascii: "*") && index + 1 < bytes.count && bytes[index + 1] == UInt8(ascii: "/")) { result.append(bytes[index]); index += 1 }
                if index < bytes.count { result.append(contentsOf: [bytes[index], bytes[index + 1]]); index += 2 }
                continue
            }
            if depth == 0 && statementStart {
                if word(at: index, "const") { result.append(contentsOf: Array("var".utf8)); index += 5; statementStart = false; continue }
                if word(at: index, "let") { result.append(contentsOf: Array("var".utf8)); index += 3; statementStart = false; continue }
                if word(at: index, "class") {
                    var end = index + 6
                    while end < bytes.count, bytes[end] == 32 { end += 1 }
                    let start = end
                    while end < bytes.count, isWord(bytes[end]) { end += 1 }
                    if end > start {
                        result.append(contentsOf: Array("var ".utf8) + bytes[start..<end] + Array(" = ".utf8))
                    }
                    statementStart = false
                    continue
                }
            }
            switch byte {
            case UInt8(ascii: "{"), UInt8(ascii: "("), UInt8(ascii: "["): depth += 1; statementStart = byte == UInt8(ascii: "{") && depth == 0
            case UInt8(ascii: "}"), UInt8(ascii: ")"), UInt8(ascii: "]"): depth = max(0, depth - 1); statementStart = byte == UInt8(ascii: "}") && depth == 0
            case UInt8(ascii: ";"), 10: if depth == 0 { statementStart = true }
            case 32, 9, 13: break
            default: statementStart = false
            }
            result.append(byte)
            index += 1
        }
        return String(decoding: result, as: UTF8.self)
    }
}

@ObjCClass("JSContext")
public final class JSContext: NSObject {
    var state: ContextState {
        if let state = Contexts.states[objcObject] { return state }
        Contexts.attach(objcObject, machine: JSVirtualMachine.objCClass.autoreleasedInstance().objcObject)
        return Contexts.states[objcObject]!
    }

    @ObjCMethod("init")
    func initialize() -> Self {
        _ = state
        return self
    }

    @ObjCMethod("initWithVirtualMachine:")
    func initialize(virtualMachine: NSObject) -> Self {
        Contexts.attach(objcObject, machine: virtualMachine.objcObject)
        return self
    }

    @ObjCMethod("dealloc")
    func dealloc() {
        Contexts.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: JSContext.objCClass.pointer)
    }

    @ObjCMethod("virtualMachine") func virtualMachine() -> UnsafeMutableRawPointer { state.machine }

    @ObjCMethod("evaluateScript:")
    func evaluate(_ script: String) -> UnsafeMutableRawPointer? { evaluate(script, sourceURL: nil) }

    @ObjCMethod("evaluateScript:withSourceURL:")
    func evaluate(_ script: String, sourceURL: NSObject?) -> UnsafeMutableRawPointer? {
        _ = state
        return JSValues.make(Contexts.run(objcObject, "ev", "[\(jsonQuote(Contexts.hoisted(script)))]"), in: objcObject)
    }

    @ObjCMethod("globalObject")
    func globalObject() -> UnsafeMutableRawPointer? { JSValues.make(.handle(0, UInt8(ascii: "o")), in: objcObject) }

    @ObjCMethod("exception") func exception() -> UnsafeMutableRawPointer? { state.exception?.object }

    @ObjCMethod("setException:")
    func setException(_ value: NSObject?) { state.exception = value.flatMap { JSValues.state($0.objcObject) } }

    @ObjCMethod("exceptionHandler") func exceptionHandler() -> ObjCBlock? { state.handler }
    @ObjCMethod("setExceptionHandler:") func setExceptionHandler(_ handler: ObjCBlock?) { state.handler = handler }

    @ObjCMethod("name") func name() -> String? { state.name }
    @ObjCMethod("setName:") func setName(_ name: String?) { state.name = name }

    @ObjCMethod("objectForKeyedSubscript:")
    func object(forKeyedSubscript key: NSObject) -> UnsafeMutableRawPointer? {
        _ = state
        return JSValues.make(Contexts.run(objcObject, "get", "[[2,0],\(jsonQuote(key.describedByObject() ?? ""))]"), in: objcObject)
    }

    @ObjCMethod("setObject:forKeyedSubscript:")
    func setObject(_ object: NSObject?, forKeyedSubscript key: NSObject) {
        _ = state
        _ = Contexts.run(objcObject, "set", "[[2,0],\(jsonQuote(key.describedByObject() ?? "")),\(Natives.spec(object?.objcObject, objcObject))]")
    }

    // The callback running now.

    @ObjCClassMethod("currentContext")
    static func currentContext() -> UnsafeMutableRawPointer? { Natives.frames.last?.context }

    @ObjCClassMethod("currentThis")
    static func currentThis() -> UnsafeMutableRawPointer? {
        guard let frame = Natives.frames.last else { return nil }
        return JSValues.make(frame.this, in: frame.context)
    }

    @ObjCClassMethod("currentCallee")
    static func currentCallee() -> UnsafeMutableRawPointer? {
        guard let frame = Natives.frames.last else { return nil }
        return JSValues.make(frame.callee, in: frame.context)
    }

    @ObjCClassMethod("currentArguments")
    static func currentArguments() -> UnsafeMutableRawPointer? {
        guard let frame = Natives.frames.last else { return nil }
        let array = NSMutableArray.empty()
        for argument in frame.arguments { array.add(NSObject(JSValues.make(argument, in: frame.context)!)) }
        return array.objCReturnValue()
    }
}

// MARK: - Values

final class ValueState: @unchecked Sendable {
    /// The JSValue object, unretained: the state lives as long as it.
    let object: Ref
    let context: Ref
    let wire: Wire

    init(object: Ref, context: Ref, wire: Wire) {
        self.object = object
        self.context = ObjCRuntime.retain(context)!
        self.wire = wire
        if case .handle(let id, _) = wire { Contexts.states[context]?.isolate?.retain(id) }
    }

    deinit {
        if case .handle(let id, _) = wire { Contexts.states[context]?.isolate?.release(id) }
        ObjCRuntime.release(context)
    }
}

enum JSValues {
    static let states = StateTable<ValueState>()

    static func state(_ value: Ref?) -> ValueState? { states[value] }

    /// A new JSValue (+0) for the value in the context.
    static func make(_ wire: Wire, in context: Ref) -> Ref? {
        guard Contexts.states[context] != nil else { return nil }
        let value = JSValue.objCClass.autoreleasedInstance().objcObject
        states.set(value, ValueState(object: value, context: context, wire: wire))
        return value
    }

    /// The value a spec stands for: itself when it is a primitive or already in the isolate, else decoded there.
    static func wire(spec: String, in context: Ref) -> Wire {
        if let json = JSONParser.parse(spec) {
            let wire = Wire(json)
            switch wire {
            case .array, .dictionary, .date: break
            default: if !spec.hasPrefix("[7") && !spec.hasPrefix("[8") && !spec.hasPrefix("[9") { return wire }
            }
        }
        return Contexts.run(context, "dec", "[\(spec)]")
    }
}

@ObjCClass("JSValue")
public final class JSValue: NSObject {
    var state: ValueState { JSValues.state(objcObject)! }
    var wire: Wire { state.wire }
    var context: Ref { state.context }

    @ObjCMethod("dealloc")
    func dealloc() {
        JSValues.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: JSValue.objCClass.pointer)
    }

    func make(_ wire: Wire) -> UnsafeMutableRawPointer? { JSValues.make(wire, in: context) }

    /// An operation on this value, for a value in the isolate.
    func run(_ op: String, _ arguments: String) -> Wire { Contexts.run(context, op, arguments) }

    var isObjectLike: Bool {
        switch wire {
        case .handle(_, let kind): return kind != UInt8(ascii: "y") && kind != UInt8(ascii: "b")
        case .native, .array, .dictionary, .date: return true
        default: return false
        }
    }

    // MARK: Making values

    static func inContext(_ context: NSObject, _ wire: Wire) -> UnsafeMutableRawPointer? { JSValues.make(wire, in: context.objcObject) }

    @ObjCClassMethod("valueWithObject:inContext:")
    static func value(object: NSObject?, inContext context: NSObject) -> UnsafeMutableRawPointer? {
        inContext(context, JSValues.wire(spec: Natives.spec(object?.objcObject, context.objcObject), in: context.objcObject))
    }

    @ObjCClassMethod("valueWithBool:inContext:")
    static func value(bool: Bool, inContext context: NSObject) -> UnsafeMutableRawPointer? { inContext(context, .bool(bool)) }

    @ObjCClassMethod("valueWithDouble:inContext:")
    static func value(double: Double, inContext context: NSObject) -> UnsafeMutableRawPointer? { inContext(context, .number(double)) }

    @ObjCClassMethod("valueWithInt32:inContext:")
    static func value(int32: Int32, inContext context: NSObject) -> UnsafeMutableRawPointer? { inContext(context, .number(Double(int32))) }

    @ObjCClassMethod("valueWithUInt32:inContext:")
    static func value(uint32: UInt32, inContext context: NSObject) -> UnsafeMutableRawPointer? { inContext(context, .number(Double(uint32))) }

    @ObjCClassMethod("valueWithNewObjectInContext:")
    static func newObject(inContext context: NSObject) -> UnsafeMutableRawPointer? {
        inContext(context, Contexts.run(context.objcObject, "ev", "[\"({})\"]"))
    }

    @ObjCClassMethod("valueWithNewArrayInContext:")
    static func newArray(inContext context: NSObject) -> UnsafeMutableRawPointer? {
        inContext(context, Contexts.run(context.objcObject, "ev", "[\"[]\"]"))
    }

    @ObjCClassMethod("valueWithNullInContext:")
    static func null(inContext context: NSObject) -> UnsafeMutableRawPointer? { inContext(context, .null) }

    @ObjCClassMethod("valueWithUndefinedInContext:")
    static func undefined(inContext context: NSObject) -> UnsafeMutableRawPointer? { inContext(context, .undefined) }

    @ObjCClassMethod("valueWithNewRegularExpressionFromPattern:flags:inContext:")
    static func regularExpression(pattern: String, flags: String, inContext context: NSObject) -> UnsafeMutableRawPointer? {
        inContext(context, Contexts.run(context.objcObject, "ev", "[\(jsonQuote("new RegExp(\(jsonQuote(pattern)), \(jsonQuote(flags)))"))]"))
    }

    @ObjCClassMethod("valueWithNewErrorFromMessage:inContext:")
    static func error(message: String, inContext context: NSObject) -> UnsafeMutableRawPointer? {
        inContext(context, Contexts.run(context.objcObject, "ev", "[\(jsonQuote("new Error(\(jsonQuote(message)))"))]"))
    }

    @ObjCMethod("context") func contextObject() -> UnsafeMutableRawPointer { context }

    // MARK: Converting

    func plain() -> Wire {
        if case .handle(_, let kind) = wire, !"fyb".utf8.contains(kind) { return run("plain", "[\(wire.spec)]") }
        return wire
    }

    func string() -> String {
        switch wire {
        case .undefined: return "undefined"
        case .null: return "null"
        case .bool(let value): return value ? "true" : "false"
        case .string(let text): return text
        case .number(let value) where value == value.rounded() && abs(value) < 1e15 && !(value == 0 && value.sign == .minus): return String(Int64(value))
        default:
            if case .string(let text) = run("str", "[\(wire.spec)]") { return text }
            return ""
        }
    }

    func double() -> Double {
        switch wire {
        case .undefined: return .nan
        case .handle, .native, .array, .dictionary, .date:
            if case .number(let value) = run("num", "[\(wire.spec)]") { return value }
            return .nan
        default: return Natives.number(wire)
        }
    }

    @ObjCMethod("toObject") func toObject() -> UnsafeMutableRawPointer? { Natives.object(plain(), context) }
    @ObjCMethod("toObjectOfClass:") func toObject(ofClass cls: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? { toObject() }

    @ObjCMethod("toBool")
    func toBool() -> Bool {
        if case .handle(_, let kind) = wire, kind == UInt8(ascii: "b") {
            if case .bool(let value) = run("bool", "[\(wire.spec)]") { return value }
        }
        return Natives.truthy(wire)
    }

    @ObjCMethod("toDouble") func toDouble() -> Double { double() }
    @ObjCMethod("toInt32") func toInt32() -> Int32 { Natives.int32(double()) }
    @ObjCMethod("toUInt32") func toUInt32() -> UInt32 { UInt32(bitPattern: Natives.int32(double())) }
    @ObjCMethod("toNumber") func toNumber() -> UnsafeMutableRawPointer? { NSNumber.make(double: double()).objCReturnValue() }
    @ObjCMethod("toString") func toString() -> String { string() }
    @ObjCMethod("description") func description() -> String { string() }

    @ObjCMethod("toDate")
    func toDate() -> UnsafeMutableRawPointer? {
        if case .handle(_, UInt8(ascii: "d")) = wire { return toObject() }
        return NSDate.make(since1970: double() / 1000).objCReturnValue()
    }

    @ObjCMethod("toArray")
    func toArray() -> UnsafeMutableRawPointer? {
        if case .handle(_, UInt8(ascii: "a")) = wire { return toObject() }
        return nil
    }

    @ObjCMethod("toDictionary")
    func toDictionary() -> UnsafeMutableRawPointer? { isObjectLike ? toObject() : nil }

    // MARK: Kinds

    @ObjCMethod("isUndefined") func isUndefined() -> Bool { if case .undefined = wire { return true } else { return false } }
    @ObjCMethod("isNull") func isNull() -> Bool { if case .null = wire { return true } else { return false } }
    @ObjCMethod("isBoolean") func isBoolean() -> Bool { if case .bool = wire { return true } else { return false } }
    @ObjCMethod("isNumber") func isNumber() -> Bool { if case .number = wire { return true } else { return false } }
    @ObjCMethod("isString") func isString() -> Bool { if case .string = wire { return true } else { return false } }
    @ObjCMethod("isObject") func isObject() -> Bool { isObjectLike }
    @ObjCMethod("isArray") func isArray() -> Bool { if case .handle(_, UInt8(ascii: "a")) = wire { return true } else { return false } }
    @ObjCMethod("isDate") func isDate() -> Bool { if case .handle(_, UInt8(ascii: "d")) = wire { return true } else { return false } }
    @ObjCMethod("isSymbol") func isSymbol() -> Bool { if case .handle(_, UInt8(ascii: "y")) = wire { return true } else { return false } }

    func spec(_ object: NSObject?) -> String { Natives.spec(object?.objcObject, context) }

    func flag(_ wire: Wire) -> Bool { if case .bool(let value) = wire { return value } else { return false } }

    @ObjCMethod("isEqualToObject:")
    func isEqual(toObject other: NSObject?) -> Bool { flag(run("eq", "[\(wire.spec),\(spec(other))]")) }

    @ObjCMethod("isEqualWithTypeCoercionToObject:")
    func isEqualWithTypeCoercion(toObject other: NSObject?) -> Bool { flag(run("eql", "[\(wire.spec),\(spec(other))]")) }

    @ObjCMethod("isInstanceOf:")
    func isInstance(of other: NSObject?) -> Bool { flag(run("inst", "[\(wire.spec),\(spec(other))]")) }

    // MARK: Calling

    func specs(_ arguments: NSArray?) -> String { "[" + (arguments?.elements.map { spec($0) } ?? []).joined(separator: ",") + "]" }

    var isCallable: Bool {
        if case .handle(_, UInt8(ascii: "f")) = wire { return true }
        if case .native = wire { return true }
        return false
    }

    @ObjCMethod("callWithArguments:")
    func call(arguments: NSArray?) -> UnsafeMutableRawPointer? {
        guard isCallable else { return make(.undefined) }
        return make(run("call", "[\(wire.spec),[0],\(specs(arguments))]"))
    }

    @ObjCMethod("constructWithArguments:")
    func construct(arguments: NSArray?) -> UnsafeMutableRawPointer? {
        guard isCallable else { return make(.undefined) }
        return make(run("ctor", "[\(wire.spec),\(specs(arguments))]"))
    }

    @ObjCMethod("invokeMethod:withArguments:")
    func invoke(method: String, arguments: NSArray?) -> UnsafeMutableRawPointer? {
        guard isObjectLike else { return make(.undefined) }
        return make(run("inv", "[\(wire.spec),\(jsonQuote(method)),\(specs(arguments))]"))
    }

    // MARK: Properties

    func key(_ property: NSObject) -> String {
        if let value = JSValues.state(property.objcObject) { return value.wire.spec }
        return jsonQuote(property.describedByObject() ?? "")
    }

    @ObjCMethod("valueForProperty:")
    func value(forProperty property: NSObject) -> UnsafeMutableRawPointer? {
        guard isObjectLike else { return make(.undefined) }
        return make(run("get", "[\(wire.spec),\(key(property))]"))
    }

    @ObjCMethod("setValue:forProperty:")
    func setValue(_ value: NSObject?, forProperty property: NSObject) {
        guard isObjectLike else { return }
        _ = run("set", "[\(wire.spec),\(key(property)),\(spec(value))]")
    }

    @ObjCMethod("deleteProperty:")
    func deleteProperty(_ property: NSObject) -> Bool {
        guard isObjectLike else { return false }
        return flag(run("del", "[\(wire.spec),\(key(property))]"))
    }

    @ObjCMethod("hasProperty:")
    func hasProperty(_ property: NSObject) -> Bool {
        guard isObjectLike else { return false }
        return flag(run("has", "[\(wire.spec),\(key(property))]"))
    }

    @ObjCMethod("defineProperty:descriptor:")
    func defineProperty(_ property: NSObject, descriptor: NSObject?) {
        guard isObjectLike else { return }
        _ = run("def", "[\(wire.spec),\(key(property)),\(spec(descriptor))]")
    }

    @ObjCMethod("valueAtIndex:")
    func value(atIndex index: UInt) -> UnsafeMutableRawPointer? {
        guard isObjectLike else { return make(.undefined) }
        return make(run("get", "[\(wire.spec),\(index)]"))
    }

    @ObjCMethod("setValue:atIndex:")
    func setValue(_ value: NSObject?, atIndex index: UInt) {
        guard isObjectLike else { return }
        _ = run("set", "[\(wire.spec),\(index),\(spec(value))]")
    }

    @ObjCMethod("objectForKeyedSubscript:")
    func object(forKeyedSubscript key: NSObject) -> UnsafeMutableRawPointer? { value(forProperty: key) }

    @ObjCMethod("setObject:forKeyedSubscript:")
    func setObject(_ object: NSObject?, forKeyedSubscript key: NSObject) { setValue(object, forProperty: key) }

    @ObjCMethod("objectAtIndexedSubscript:")
    func object(atIndexedSubscript index: UInt) -> UnsafeMutableRawPointer? { value(atIndex: index) }

    @ObjCMethod("setObject:atIndexedSubscript:")
    func setObject(_ object: NSObject?, atIndexedSubscript index: UInt) { setValue(object, atIndex: index) }
}

// MARK: - Managed values

final class ManagedState: @unchecked Sendable {
    let value: Ref?
    init(_ value: Ref?) { self.value = value.flatMap { ObjCRuntime.retain($0) } }
    deinit { ObjCRuntime.release(value) }
}

@ObjCClass("JSManagedValue")
public final class JSManagedValue: NSObject {
    static let states = StateTable<ManagedState>()

    @ObjCMethod("dealloc")
    func dealloc() {
        JSManagedValue.states.remove(objcObject)
        ObjCRuntime.superDealloc(objcObject, definedOn: JSManagedValue.objCClass.pointer)
    }

    @ObjCClassMethod("managedValueWithValue:")
    static func managed(value: NSObject?) -> UnsafeMutableRawPointer? {
        let object = objCClass.autoreleasedInstance().objcObject
        states.set(object, ManagedState(value?.objcObject))
        return object
    }

    @ObjCClassMethod("managedValueWithValue:andOwner:")
    static func managed(value: NSObject?, owner: NSObject?) -> UnsafeMutableRawPointer? { managed(value: value) }

    @ObjCMethod("initWithValue:")
    func initialize(value: NSObject?) -> Self {
        JSManagedValue.states.set(objcObject, ManagedState(value?.objcObject))
        return self
    }

    @ObjCMethod("value") func value() -> UnsafeMutableRawPointer? { JSManagedValue.states[objcObject]?.value }
}

#endif

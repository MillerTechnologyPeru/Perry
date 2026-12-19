#if os(Android)
import CPerryJavaScriptCore
import Glibc
import PerryObjCInterop

// Between Objective-C objects and the isolate's values, and native calls. What goes in is a spec (see
// AndroidRuntime.swift): strings, numbers, booleans, dates, arrays and dictionaries as JavaScript's own,
// NSNull as null, blocks as functions, and any other object as a stand-in with the properties and methods
// its JSExport protocols export. JavaScript calls these asynchronously: a call returns a promise of the
// result (undefined from a void method or block), the native code runs when the evaluation that made the
// call is over, and an exported object's properties are copies made when it went in, written through and
// refreshed after each call.

/// What a script can call.
enum Callable {
    case block(Ref)
    case method(receiver: Ref, selector: UnsafeRawPointer, types: String)
}

/// A callback running now: for JSContext.currentThis and the others.
struct CallFrame {
    let context: Ref
    let this: Wire
    let arguments: [Wire]
    let callee: Wire
}

enum Natives {
    nonisolated(unsafe) static var frames: [CallFrame] = []

    // MARK: Types

    /// Types in an encoding: "d24@?0d8d16" is d, @?, d, d.
    static func types(_ encoding: String) -> [String] {
        let characters = Array(encoding)
        var types: [String] = []
        var index = 0
        while index < characters.count {
            while index < characters.count, "rnNoORVA".contains(characters[index]) { index += 1 }
            guard index < characters.count else { break }
            let start = index
            switch characters[index] {
            case "@":
                index += 1
                if index < characters.count, characters[index] == "?" { index += 1 }
                else if index < characters.count, characters[index] == "\"" {
                    index += 1
                    while index < characters.count, characters[index] != "\"" { index += 1 }
                    index += 1
                }
            case "^":
                index += 1
                while index < characters.count, characters[index] == "^" { index += 1 }
                index += 1
            case "{", "(", "[":
                var depth = 0
                repeat {
                    if "{([".contains(characters[index]) { depth += 1 }
                    if "})]".contains(characters[index]) { depth -= 1 }
                    index += 1
                } while depth > 0 && index < characters.count
            default:
                index += 1
            }
            types.append(String(characters[start..<index]))
            while index < characters.count, characters[index].isNumber { index += 1 }
        }
        return types
    }

    /// ToInt32, as JavaScript converts numbers to integers.
    static func int32(_ number: Double) -> Int32 {
        guard number.isFinite else { return 0 }
        let truncated = number.rounded(.towardZero).truncatingRemainder(dividingBy: 4294967296)
        return Int32(truncatingIfNeeded: Int64(truncated < 0 ? truncated + 4294967296 : truncated))
    }

    /// A block's invoke function and its signature's types.
    static func blockSignature(_ block: Ref) -> (entry: UnsafeRawPointer, types: [String]) {
        // Block layout: isa, flags, reserved, invoke, descriptor; the descriptor's signature follows its copy and dispose helpers.
        let flags = block.load(fromByteOffset: MemoryLayout<UnsafeRawPointer>.size, as: Int32.self)
        let entry = block.load(fromByteOffset: MemoryLayout<UnsafeRawPointer>.size + 8, as: UnsafeRawPointer.self)
        let descriptor = block.load(fromByteOffset: 2 * MemoryLayout<UnsafeRawPointer>.size + 8, as: UnsafeRawPointer.self)
        var signature = "v8@?0"
        if flags & (1 << 30) != 0 {
            let offset = (flags & (1 << 25) != 0 ? 4 : 2) * MemoryLayout<UnsafeRawPointer>.size
            if let text = descriptor.load(fromByteOffset: offset, as: UnsafePointer<CChar>?.self) { signature = String(cString: text) }
        }
        return (entry, types(signature))
    }

    // MARK: Objective-C to a spec

    /// The id of an object (a block, an exported object or a class) the script holds, made on first use.
    static func nativeId(_ object: Ref, _ state: ContextState) -> Int {
        if let id = state.ids[object] { return id }
        let id = state.nextId
        state.nextId += 1
        state.ids[object] = id
        state.objects[id] = ObjCRuntime.retain(object)
        return id
    }

    static func callableId(_ key: String, _ callable: Callable, _ state: ContextState) -> Int {
        if let id = state.callableIds[key] { return id }
        let id = state.nextId
        state.nextId += 1
        state.callableIds[key] = id
        state.callables[id] = callable
        return id
    }

    static func spec(_ object: Ref?, _ context: Ref, depth: Int = 0) -> String {
        guard let object, let state = Contexts.states[context] else { return "[0]" }
        if let value = JSValues.state(object) {
            if value.context == context { return value.wire.spec }
            switch value.wire {
            case .handle, .native: return "[0]"
            default: return value.wire.spec
            }
        }
        if Runtime.isMetaClass(Runtime.getClass(object)) { return exported(object, classMethods: true, context, state, depth) }
        if object == Runtime.booleans.0 { return "true" }
        if object == Runtime.booleans.1 { return "false" }
        let wrapped = NSObject(object)
        if wrapped.isA("NSNull") { return "null" }
        if wrapped.isA("NSString") { return jsonQuote(wrapped.stringValue) }
        if wrapped.isA("NSNumber") { return numberSpec(wrapped.unsafeCast(to: NSNumber.self).doubleValue()) }
        if wrapped.isA("NSDate") { return "[6,\(numberSpec(wrapped.unsafeCast(to: NSDate.self).timeIntervalSince1970() * 1000))]" }
        if wrapped.isA("NSArray") {
            return "[4,[" + wrapped.unsafeCast(to: NSArray.self).elements.map { spec($0.objcObject, context, depth: depth + 1) }.joined(separator: ",") + "]]"
        }
        if wrapped.isA("NSDictionary") {
            let dictionary = wrapped.unsafeCast(to: NSDictionary.self)
            let pairs = dictionary.allKeys().elements.map { key in
                "[\(jsonQuote(key.describedByObject() ?? "")),\(spec(dictionary.object(forKey: key)?.objcObject, context, depth: depth + 1))]"
            }
            return "[5,[" + pairs.joined(separator: ",") + "]]"
        }
        if wrapped.isA("NSBlock") {
            let id = nativeId(object, state)
            state.callables[id] = .block(object)
            return "[7,\(id),\(blockSignature(object).types.first?.first == "v" ? "true" : "false")]"
        }
        return exported(object, classMethods: false, context, state, depth)
    }

    /// An exported object or class: its properties' values now, and its methods.
    static func exported(_ object: Ref, classMethods: Bool, _ context: Ref, _ state: ContextState, _ depth: Int) -> String {
        let id = nativeId(object, state)
        let known = state.exportedIds.contains(id)
        if depth > 3 && known { return "[3,\(id)]" }
        if depth > 3 { return "[0]" }
        state.exportedIds.insert(id)
        let exports = Exports.of(classMethods ? object : Runtime.getClass(object)!, classMethods: classMethods)
        var methods: [String] = []
        for method in exports.methods {
            let name = String(cString: method.selector.assumingMemoryBound(to: CChar.self))
            let types = self.types(method.types)
            let callable = callableId("\(id).\(name)", .method(receiver: object, selector: method.selector, types: method.types), state)
            methods.append("[\(jsonQuote(method.name)),\(callable),\(types.first?.first == "v" ? "true" : "false")]")
        }
        var properties: [String] = []
        for property in exports.properties {
            let getterName = String(cString: property.getter.assumingMemoryBound(to: CChar.self))
            var setter = 0
            if let selector = property.setter {
                setter = callableId("\(id).\(getterName)=", .method(receiver: object, selector: selector, types: property.setterTypes), state)
            }
            let value = read(property, of: object, context, depth: depth + 1)
            properties.append("[\(jsonQuote(property.name)),\(value),\(setter)]")
        }
        state.exportedProperties[id] = (object, exports.properties)
        return "[\(classMethods ? 9 : 8),\(id),{\"p\":[\(properties.joined(separator: ","))],\"m\":[\(methods.joined(separator: ","))]}]"
    }

    static func read(_ property: Exports.Property, of object: Ref, _ context: Ref, depth: Int) -> String {
        let types = self.types(property.getterTypes)
        return invoke(ObjCRuntime.msgSend, fixed: [UInt64(UInt(bitPattern: object)), UInt64(UInt(bitPattern: property.getter))], argumentTypes: [],
                      returnType: types.first ?? "@", arguments: [], context, depth: depth)
    }

    /// The properties of every exported object, as the script keeps them: [[id, [[name, spec]]]].
    static func snapshots(_ context: Ref) -> String {
        guard let state = Contexts.states[context] else { return "[]" }
        let entries = state.exportedProperties.map { id, entry -> String in
            let values = entry.properties.map { "[\(jsonQuote($0.name)),\(read($0, of: entry.object, context, depth: 1))]" }
            return "[\(id),[\(values.joined(separator: ","))]]"
        }
        return "[" + entries.joined(separator: ",") + "]"
    }

    // MARK: Values to Objective-C

    static func number(_ wire: Wire) -> Double {
        switch wire {
        case .number(let value): return value
        case .bool(let value): return value ? 1 : 0
        case .null: return 0
        case .string(let text): return Double(text.trimmingSpaces()) ?? (text.trimmingSpaces().isEmpty ? 0 : .nan)
        default: return .nan
        }
    }

    static func truthy(_ wire: Wire) -> Bool {
        switch wire {
        case .undefined, .null: return false
        case .bool(let value): return value
        case .number(let value): return value != 0 && !value.isNaN
        case .string(let text): return !text.isEmpty
        default: return true
        }
    }

    /// The Objective-C object for a value (autoreleased), as toObject converts.
    static func object(_ wire: Wire, _ context: Ref) -> Ref? {
        switch wire {
        case .undefined: return nil
        case .null: return NSNull.null().objCReturnValue()
        case .bool(let value): return value ? Runtime.booleans.0 : Runtime.booleans.1
        case .number(let value): return NSNumber.make(double: value).objCReturnValue()
        case .string(let text): return NSObject.string(text).objCReturnValue()
        case .date(let milliseconds): return NSDate.make(since1970: milliseconds / 1000).objCReturnValue()
        case .array(let items):
            let array = NSMutableArray.empty()
            for item in items { array.add(object(item, context).map { NSObject($0) } ?? NSNull.null()) }
            return array.objCReturnValue()
        case .dictionary(let pairs):
            let dictionary = NSMutableDictionary.empty()
            for (key, value) in pairs {
                guard let converted = object(value, context) else { continue }
                dictionary.set(NSObject(converted), forKey: NSObject.string(key))
            }
            return dictionary.objCReturnValue()
        case .native(let id): return Contexts.states[context]?.objects[id]
        case .handle(_, let kind):
            if "fyb".utf8.contains(kind) { return JSValues.make(wire, in: context) }
            guard let state = Contexts.states[context], case .value(let plain)? = state.isolate?.run("plain", "[\(wire.spec)]") else { return nil }
            if case .handle = plain { return JSValues.make(wire, in: context) }
            return object(plain, context)
        }
    }

    // MARK: Calling

    /// Calls `function` with the fixed register words, then the arguments converted to `argumentTypes`; the result as a spec.
    static func invoke(_ function: UnsafeRawPointer, fixed: [UInt64], argumentTypes: [String], returnType: String, arguments: [Wire],
                       _ context: Ref, depth: Int = 0) -> String {
        var x = [UInt64](repeating: 0, count: 8), d = [UInt64](repeating: 0, count: 8)
        var nextX = 0, nextD = 0
        for word in fixed {
            x[nextX] = word
            nextX += 1
        }
        var keep: [Ref] = []
        for (index, type) in argumentTypes.enumerated() {
            let value: Wire = index < arguments.count ? arguments[index] : .undefined
            let first = type.first ?? "@"
            switch first {
            case "d", "f":
                guard nextD < 8 else { continue }
                let number = self.number(value)
                d[nextD] = first == "d" ? number.bitPattern : UInt64(Float(number).bitPattern)
                nextD += 1
            default:
                guard nextX < 8 else { continue }
                switch first {
                case "@", "#":
                    let object: Ref?
                    if type.contains("JSValue") { object = JSValues.make(value, in: context) } else { object = self.object(value, context) }
                    if let object { keep.append(ObjCRuntime.retain(object)!) }
                    x[nextX] = UInt64(UInt(bitPattern: object))
                case "B": x[nextX] = truthy(value) ? 1 : 0
                case "c", "C", "s", "S", "i", "I": x[nextX] = UInt64(UInt32(bitPattern: int32(number(value))))
                case "q", "Q", "l", "L":
                    let number = self.number(value)
                    x[nextX] = UInt64(bitPattern: number.isFinite ? Int64(number) : 0)
                default: x[nextX] = 0
                }
                nextX += 1
            }
        }
        defer { keep.forEach { ObjCRuntime.release($0) } }
        var d0: UInt64 = 0
        let x0 = perry_jsc_call(function, x, d, &d0)
        switch returnType.first ?? "v" {
        case "v": return "[0]"
        case "@", "#": return spec(UnsafeMutableRawPointer(bitPattern: UInt(x0)), context, depth: depth)
        case "d": return numberSpec(Double(bitPattern: d0))
        case "f": return numberSpec(Double(Float(bitPattern: UInt32(truncatingIfNeeded: d0))))
        case "B": return x0 & 0xff != 0 ? "true" : "false"
        case "c": return "\(Int8(truncatingIfNeeded: x0))"
        case "C": return "\(UInt8(truncatingIfNeeded: x0))"
        case "s": return "\(Int16(truncatingIfNeeded: x0))"
        case "S": return "\(UInt16(truncatingIfNeeded: x0))"
        case "i": return "\(Int32(truncatingIfNeeded: x0))"
        case "I": return "\(UInt32(truncatingIfNeeded: x0))"
        case "Q", "L": return numberSpec(Double(x0))
        default: return numberSpec(Double(Int64(bitPattern: x0)))
        }
    }

    /// Runs a call a script made, with the current context, this and arguments set; an exception the Objective-C side set
    /// is the promise's rejection, or, from a void call, the context's exception handler's.
    static func execute(_ call: NativeCall, in context: Ref) -> NativeReply {
        guard let state = Contexts.states[context], let callable = state.callables[call.callee] else { return .none }
        let function: UnsafeRawPointer, fixed: [UInt64], argumentTypes: [String], returnType: String
        switch callable {
        case .block(let block):
            let signature = blockSignature(block)
            function = signature.entry
            fixed = [UInt64(UInt(bitPattern: block))]
            argumentTypes = Array(signature.types.dropFirst(2))
            returnType = signature.types.first ?? "v"
        case .method(let receiver, let selector, let encoding):
            let types = self.types(encoding)
            function = ObjCRuntime.msgSend
            fixed = [UInt64(UInt(bitPattern: receiver)), UInt64(UInt(bitPattern: selector))]
            argumentTypes = Array(types.dropFirst(3))
            returnType = types.first ?? "v"
        }
        let previous = state.exception
        state.exception = nil
        frames.append(CallFrame(context: context, this: call.this, arguments: call.arguments, callee: .native(call.callee)))
        let spec = invoke(function, fixed: fixed, argumentTypes: argumentTypes, returnType: returnType, arguments: call.arguments, context)
        frames.removeLast()
        let thrown = state.exception
        state.exception = previous
        let isVoid = returnType.first == "v"
        if let thrown {
            if isVoid { Contexts.report(context, thrown.wire); return .none }
            return .thrown(thrown.wire.spec)
        }
        return isVoid ? .none : .value(spec)
    }
}

extension String {
    func trimmingSpaces() -> String {
        var scalars = Substring(self)
        while let first = scalars.first, first == " " || first == "\n" || first == "\t" || first == "\r" { scalars = scalars.dropFirst() }
        while let last = scalars.last, last == " " || last == "\n" || last == "\t" || last == "\r" { scalars = scalars.dropLast() }
        return String(scalars)
    }
}

#endif

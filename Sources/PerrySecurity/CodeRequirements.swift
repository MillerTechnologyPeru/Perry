import FoundationEssentials
import PerryObjCInterop

// Code requirements' compiled form, which SecRequirementCopyData gives: a
// blob (magic 0xfade0c00, its length, the expression kind 1) of an
// expression, words big-endian, as codesign compiles it. The compiler here
// takes the requirement language's always and never (true, false), anchor
// apple and anchor apple generic, identifier, !, and, or and parentheses;
// a requirement of anything more keeps no compiled form, and its data is
// errSecCSUnimplemented. And SecTask, the app's own task: it is signed
// and valid, as the app's code is (CodeSigning.swift), and has no
// entitlements, there being no signature here to hold them.

enum RequirementCompiler {
    private enum Op: UInt32 {
        case never = 0, always = 1, identifier = 2, appleAnchor = 3, and = 6, or = 7, not = 9, appleGenericAnchor = 15
    }

    private struct Tokens {
        var items: [String]
        var index = 0
        var peek: String? { index < items.count ? items[index] : nil }
        mutating func next() -> String? {
            defer { index += 1 }
            return peek
        }
    }

    /// The blob of the requirement's text; nil for text past what this compiler takes.
    static func compile(_ text: String) -> [UInt8]? {
        guard let items = tokenize(text) else { return nil }
        var tokens = Tokens(items: items)
        guard var expression = disjunction(&tokens), tokens.peek == nil else { return nil }
        expression = word(0xFADE_0C00) + word(UInt32(12 + expression.count)) + word(1) + expression
        return expression
    }

    private static func word(_ value: UInt32) -> [UInt8] {
        [UInt8(value >> 24), UInt8(value >> 16 & 0xFF), UInt8(value >> 8 & 0xFF), UInt8(value & 0xFF)]
    }

    private static func op(_ op: Op) -> [UInt8] { word(op.rawValue) }

    /// Words, quoted strings (marked by their leading quote), and ( ) !.
    private static func tokenize(_ text: String) -> [String]? {
        var items: [String] = []
        var characters = Array(text)[...]
        while let first = characters.first {
            if first.isWhitespace {
                characters = characters.dropFirst()
            } else if "()!=".contains(first) {
                items.append(String(first))
                characters = characters.dropFirst()
            } else if first == "\"" {
                characters = characters.dropFirst()
                var value = "\""
                while let next = characters.first, next != "\"" {
                    characters = characters.dropFirst()
                    if next == "\\", let escaped = characters.first {
                        value.append(escaped)
                        characters = characters.dropFirst()
                    } else {
                        value.append(next)
                    }
                }
                guard characters.first == "\"" else { return nil }
                characters = characters.dropFirst()
                items.append(value)
            } else {
                let word = characters.prefix { !$0.isWhitespace && !"()!=\"".contains($0) }
                items.append(String(word))
                characters = characters.dropFirst(word.count)
            }
        }
        return items
    }

    private static func disjunction(_ tokens: inout Tokens) -> [UInt8]? {
        guard var left = conjunction(&tokens) else { return nil }
        while tokens.peek == "or" {
            _ = tokens.next()
            guard let right = conjunction(&tokens) else { return nil }
            left = op(.or) + left + right
        }
        return left
    }

    private static func conjunction(_ tokens: inout Tokens) -> [UInt8]? {
        guard var left = factor(&tokens) else { return nil }
        while tokens.peek == "and" {
            _ = tokens.next()
            guard let right = factor(&tokens) else { return nil }
            left = op(.and) + left + right
        }
        return left
    }

    private static func factor(_ tokens: inout Tokens) -> [UInt8]? {
        switch tokens.next() {
        case "(":
            guard let inner = disjunction(&tokens), tokens.next() == ")" else { return nil }
            return inner
        case "!":
            return factor(&tokens).map { op(.not) + $0 }
        case "always", "true":
            return op(.always)
        case "never", "false":
            return op(.never)
        case "anchor":
            guard tokens.next() == "apple" else { return nil }
            if tokens.peek == "generic" {
                _ = tokens.next()
                return op(.appleGenericAnchor)
            }
            return op(.appleAnchor)
        case "identifier":
            if tokens.peek == "=" { _ = tokens.next() }
            guard let value = tokens.next(), !["(", ")", "!", "=", "and", "or"].contains(value) else { return nil }
            let bytes = Array((value.hasPrefix("\"") ? String(value.dropFirst()) : value).utf8)
            let padding = (4 - bytes.count % 4) % 4
            return op(.identifier) + word(UInt32(bytes.count)) + bytes + [UInt8](repeating: 0, count: padding)
        default:
            return nil
        }
    }
}

/// errSecCSUnimplemented: a requirement of text this compiler doesn't take.
private let unimplemented: Int32 = -67072

/// The requirement's compiled form (+1).
@c(_SecRequirementCopyData)
public func SecRequirementCopyData(_ requirement: UnsafeMutableRawPointer?, _ flags: UInt32,
                                   _ data: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> Int32 {
    guard let requirement, let data else { return -50 }
    data.pointee = nil
    guard let bytes = SecRequirementObject.data[requirement]?.bytes else { return unimplemented }
    data.pointee = ObjCRuntime.retain(NSData.of(Data(bytes)).objcObject)
    return 0
}

// MARK: - Tasks

@ObjCClass("__SecTask")
final class SecTaskObject: NSObject {}

@c(_SecTaskCreateFromSelf)
public func SecTaskCreateFromSelf(_ allocator: UnsafeRawPointer?) -> UnsafeMutableRawPointer? { SecTaskObject.objCClass.ownedInstance() }

/// No entitlement has a value: NULL, with no error.
@c(_SecTaskCopyValueForEntitlement)
public func SecTaskCopyValueForEntitlement(_ task: UnsafeMutableRawPointer?, _ entitlement: UnsafeMutableRawPointer?,
                                           _ error: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> UnsafeMutableRawPointer? {
    error?.pointee = nil
    return nil
}

/// An empty dictionary (+1): none of the entitlements has a value.
@c(_SecTaskCopyValuesForEntitlements)
public func SecTaskCopyValuesForEntitlements(_ task: UnsafeMutableRawPointer?, _ entitlements: UnsafeMutableRawPointer?,
                                             _ error: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> UnsafeMutableRawPointer? {
    error?.pointee = nil
    return ObjCRuntime.retain(NSMutableDictionary.of([]).objcObject)
}

/// CS_VALID | CS_SIGNED: the app's code is signed and valid.
@c(_SecTaskGetCodeSignStatus)
public func SecTaskGetCodeSignStatus(_ task: UnsafeMutableRawPointer?) -> UInt32 { 0x2000_0001 }

@c(_SecTaskCopySigningIdentifier)
public func SecTaskCopySigningIdentifier(_ task: UnsafeMutableRawPointer?,
                                         _ error: UnsafeMutablePointer<UnsafeMutableRawPointer?>?) -> UnsafeMutableRawPointer? {
    error?.pointee = nil
    return NSBundle.main().bundleIdentifier().map { ObjCRuntime.retain(NSObject.string($0).objcObject) } ?? nil
}

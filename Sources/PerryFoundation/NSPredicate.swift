import CPerryFoundation
import Glibc
import PerryObjCInterop

// NSPredicate, NSComparisonPredicate, NSCompoundPredicate and NSExpression:
// a predicate tree parsed from Apple's format syntax, printed back as
// Darwin prints it, and evaluated against objects through key-value
// coding. Core Data reads the tree through the public API to run fetches.

/// An expression's value.
indirect enum ExpressionNode {
    case keyPath(String)
    case constant(ObjCObject?)
    case evaluatedObject
    case aggregate([ExpressionNode])
    /// A function by name ("count:", "max:") of argument expressions.
    case function(String, [ExpressionNode])
    /// A substitution variable ("$p"), bound by a subquery.
    case variable(String)
    /// SUBQUERY(collection, $variable, predicate): the members of the
    /// collection the predicate holds for.
    case subquery(ExpressionNode, String, PredicateNode)
    /// TERNARY(predicate, whenTrue, whenFalse).
    case conditional(PredicateNode, ExpressionNode, ExpressionNode)
    /// FUNCTION(operand, 'selector:', arguments...): the selector sent to
    /// the operand's value.
    case method(ExpressionNode, String, [ExpressionNode])
    /// ANYKEY: Spotlight's any attribute, which has no value in memory.
    case anyKey
    /// UNION, INTERSECT or MINUS (NSExpressionType 5, 6, 7) of two
    /// collections' members.
    case setOperation(UInt, ExpressionNode, ExpressionNode)
    /// expressionForBlock:arguments:'s block, given the arguments' values.
    case block(BlockReference, [ExpressionNode])
    /// initWithExpressionType:'s bare expression of a type.
    case placeholder(UInt)
    /// FIRST, LAST or SIZE, as a subscript's index: "items[LAST]".
    case symbolic(String)

    /// NSExpressionType.
    var type: UInt {
        switch self {
        case .constant: return 0
        case .evaluatedObject: return 1
        case .keyPath: return 3
        case .aggregate: return 14
        case .function, .method: return 4
        case .variable: return 2
        case .subquery: return 13
        case .conditional: return 20
        case .anyKey: return 15
        case .setOperation(let type, _, _): return type
        case .block: return 19
        case .placeholder(let type): return type
        case .symbolic: return 11
        }
    }
}

/// A predicate.
indirect enum PredicateNode {
    case truth(Bool)
    case comparison(Comparison)
    case compound(UInt, [PredicateNode])
    /// predicateWithBlock:'s block, copied, which the predicate keeps.
    case block(BlockReference)

    struct Comparison {
        var left: ExpressionNode
        var right: ExpressionNode
        var operation: UInt
        var modifier: UInt
        var options: UInt
        /// NSCustomSelectorPredicateOperatorType's selector, sent to the
        /// left value with the right one.
        var selector: String? = nil
    }
}

/// A block a predicate holds: copied when made, released with the last
/// predicate to hold it.
final class BlockReference {
    let block: id
    init?(_ block: id?) {
        guard let copied = block.flatMap({ ObjC.retainBlock($0) }) else { return nil }
        self.block = copied
    }
    deinit { ObjC.release(block) }

    /// The block's answer for an object and substitution variables.
    func evaluate(_ object: id?, _ bindings: id?) -> Bool {
        Blocks.invoke(block, as: (@convention(c) (id, id?, id?) -> Bool).self)(block, object, bindings)
    }
}

/// The functions the infix operators of an expression stand for, by their
/// NSExpression names.
enum PredicateArithmetic {
    static let symbols: [String: String] = [
        "add:to:": "+", "from:subtract:": "-", "multiply:by:": "*", "divide:by:": "/",
        "bitwiseAnd:with:": "&", "bitwiseOr:with:": "|",
    ]

    /// An operator's function, and the precedence it binds with: bitwise or,
    /// bitwise and, sums, then products.
    static let operators: [String: (function: String, level: Int)] = [
        "|": ("bitwiseOr:with:", 0), "&": ("bitwiseAnd:with:", 1),
        "+": ("add:to:", 2), "-": ("from:subtract:", 2), "*": ("multiply:by:", 3), "/": ("divide:by:", 3),
    ]

    /// The result of a function on two numbers: integers stay integers
    /// where both operands are, and a division by zero has none.
    static func apply(_ name: String, _ left: id?, _ right: id?) -> id? {
        guard let left, let right, ObjC.isKind(left, of: Numbers.numberClass), ObjC.isKind(right, of: Numbers.numberClass) else {
            return nil
        }
        let a = Numbers.storage(left), b = Numbers.storage(right)
        if name == "bitwiseAnd:with:" { return Numbers.make(nil, .signed(a.int64 & b.int64)) }
        if name == "bitwiseOr:with:" { return Numbers.make(nil, .signed(a.int64 | b.int64)) }
        if a.isFloatingPoint || b.isFloatingPoint {
            let x = a.double, y = b.double
            switch name {
            case "add:to:": return Numbers.make(nil, .double(x + y))
            case "from:subtract:": return Numbers.make(nil, .double(x - y))
            case "multiply:by:": return Numbers.make(nil, .double(x * y))
            case "divide:by:": return Numbers.make(nil, .double(x / y))
            default: return nil
            }
        }
        let x = a.int64, y = b.int64
        switch name {
        case "add:to:": return Numbers.make(nil, .signed(x &+ y))
        case "from:subtract:": return Numbers.make(nil, .signed(x &- y))
        case "multiply:by:": return Numbers.make(nil, .signed(x &* y))
        case "divide:by:": return y == 0 ? nil : Numbers.make(nil, .signed(x / y))
        default: return nil
        }
    }
}

/// NSPredicateOperatorType and the other enums, as Darwin numbers them.
enum PredicateOperator {
    static let lessThan: UInt = 0, lessThanOrEqualTo: UInt = 1, greaterThan: UInt = 2, greaterThanOrEqualTo: UInt = 3
    static let equalTo: UInt = 4, notEqualTo: UInt = 5, matches: UInt = 6, like: UInt = 7, beginsWith: UInt = 8
    static let endsWith: UInt = 9, `in`: UInt = 10, customSelector: UInt = 11, contains: UInt = 99, between: UInt = 100

    static let names: [UInt: String] = [
        lessThan: "<", lessThanOrEqualTo: "<=", greaterThan: ">", greaterThanOrEqualTo: ">=", equalTo: "==",
        notEqualTo: "!=", matches: "MATCHES", like: "LIKE", beginsWith: "BEGINSWITH", endsWith: "ENDSWITH",
        `in`: "IN", contains: "CONTAINS", between: "BETWEEN",
    ]
}

enum PredicateModifier { static let direct: UInt = 0, all: UInt = 1, any: UInt = 2 }
enum PredicateOptions { static let caseInsensitive: UInt = 1, diacriticInsensitive: UInt = 2, normalized: UInt = 4 }
enum CompoundType { static let not: UInt = 0, and: UInt = 1, or: UInt = 2 }

// MARK: - Printing

enum PredicateFormat {
    static func expression(_ node: ExpressionNode) -> String {
        switch node {
        case .keyPath(let path): return path
        case .evaluatedObject: return "SELF"
        case .aggregate(let elements): return "{" + elements.map(expression).joined(separator: ", ") + "}"
        case .constant(let value): return constant(value?.objcObject)
        case .variable(let name): return "$" + name
        case .method(let operand, PredicateEvaluation.keyPathSelector, let arguments) where arguments.count == 1:
            return expression(operand) + "." + expression(arguments[0])
        case .method(let operand, let name, let arguments):
            return "FUNCTION(" + ([expression(operand), "\"" + name + "\""] + arguments.map(expression)).joined(separator: ", ") + ")"
        case .conditional(let predicate, let whenTrue, let whenFalse):
            return "TERNARY(" + PredicateFormat.predicate(predicate) + ", " + expression(whenTrue) + ", " + expression(whenFalse) + ")"
        case .subquery(let collection, let variable, let predicate):
            return "SUBQUERY(" + expression(collection) + ", $" + variable + ", " + PredicateFormat.predicate(predicate) + ")"
        case .function(let name, let arguments):
            if let symbol = PredicateArithmetic.symbols[name], arguments.count == 2 {
                return "(" + expression(arguments[0]) + " \(symbol) " + expression(arguments[1]) + ")"
            }
            if name.hasPrefix("@send:"), arguments.count == 2 {
                return expression(arguments[0]) + " " + String(name.dropFirst(6)) + " " + expression(arguments[1])
            }
            if name == PredicateEvaluation.subscriptFunction, arguments.count == 2 {
                return expression(arguments[0]) + "[" + expression(arguments[1]) + "]"
            }
            return String(name.prefix { $0 != ":" }) + "(" + arguments.map(expression).joined(separator: ", ") + ")"
        case .anyKey:
            return "ANYKEY"
        case .setOperation(let type, let left, let right):
            let name = type == 5 ? "UNION" : type == 6 ? "INTERSECT" : "MINUS"
            return expression(left) + " " + name + " " + expression(right)
        case .block(let reference, let arguments):
            return "BLOCK(\(reference.block), "
                + Describe.list(arguments.map(Predicates.expression), open: "(", close: ")", indent: 0) + ")"
        case .placeholder:
            return ""
        case .symbolic(let name):
            return name
        }
    }

    static func constant(_ object: id?) -> String {
        guard let object, object != Nulls.null else { return "nil" }
        if let string = Strings.value(of: object) {
            return "\"" + string.replacingAll("\\", "\\\\").replacingAll("\"", "\\\"") + "\""
        }
        if ObjC.isKind(object, of: Arrays.arrayClass) || ObjC.isKind(object, of: Sets.setClass) {
            let elements = ObjC.isKind(object, of: Arrays.arrayClass) ? Arrays.elements(object) : Sets.elements(object)
            return "{" + elements.map(constant).joined(separator: ", ") + "}"
        }
        return Format.describe(object)
    }

    static func predicate(_ node: PredicateNode) -> String {
        switch node {
        case .truth(let value):
            return value ? "TRUEPREDICATE" : "FALSEPREDICATE"
        case .comparison(let c):
            let modifier = c.modifier == PredicateModifier.any ? "ANY " : c.modifier == PredicateModifier.all ? "ALL " : ""
            var flags = ""
            if c.options & PredicateOptions.caseInsensitive != 0 { flags += "c" }
            if c.options & PredicateOptions.diacriticInsensitive != 0 { flags += "d" }
            if c.options & PredicateOptions.normalized != 0 { flags += "n" }
            if c.operation == PredicateOperator.customSelector {
                return "\(modifier)\(expression(c.left)) \(c.selector ?? "") \(expression(c.right))"
            }
            let operation = (PredicateOperator.names[c.operation] ?? "?") + (flags.isEmpty ? "" : "[\(flags)]")
            return "\(modifier)\(expression(c.left)) \(operation) \(expression(c.right))"
        case .compound(let type, let subpredicates):
            // Compound subpredicates are parenthesized.
            let parts = subpredicates.map { sub -> String in
                if case .compound = sub { return "(" + predicate(sub) + ")" }
                return predicate(sub)
            }
            if type == CompoundType.not { return "NOT " + (parts.first ?? "") }
            return parts.joined(separator: type == CompoundType.and ? " AND " : " OR ")
        case .block(let reference):
            return "BLOCKPREDICATE(\(reference.block))"
        }
    }
}

private extension String {
    func replacingAll(_ target: String, _ replacement: String) -> String {
        var result = "", rest = Substring(self)
        while let range = rest.firstRange(of: target) {
            result += rest[..<range.lowerBound] + replacement
            rest = rest[range.upperBound...]
        }
        return result + rest
    }
}

// MARK: - Parsing

/// Where a format's substitutions come from: Darwin's variadic arguments or
/// an argument array.
enum PredicateArguments {
    case variadic(DarwinArguments)
    case array([id])

    mutating func object() -> id? {
        switch self {
        case .variadic(var arguments):
            let value = arguments.nextPointer()
            self = .variadic(arguments)
            return value
        case .array(var values):
            guard !values.isEmpty else { foundationFatal("Insufficient arguments for conversion characters specified in format string.") }
            let value = values.removeFirst()
            self = .array(values)
            return value
        }
    }

    /// A double argument, as its bits.
    mutating func double() -> UInt64 {
        switch self {
        case .variadic(var arguments):
            let value = arguments.nextDouble()
            self = .variadic(arguments)
            return value
        case .array:
            return word(wide: true)
        }
    }

    /// An int, long or pointer argument; `wide` for a long long.
    mutating func word(wide: Bool = false) -> UInt64 {
        switch self {
        case .variadic(var arguments):
            let value = wide ? arguments.next64() : arguments.next()
            self = .variadic(arguments)
            return value
        case .array:
            // An argument array holds objects: numbers in NSNumbers.
            let number = object()
            return UInt64(bitPattern: Numbers.storage(number).int64)
        }
    }
}

struct PredicateParser {
    enum Token: Equatable {
        case word(String)       // identifiers, key paths and keywords
        case string(String)
        case number(String)
        case symbol(String)
        case format(String)     // %@, %K, %d…
        case end
    }

    let format: String
    private var tokens: [Token] = []
    private var position = 0
    var arguments: PredicateArguments

    init(_ format: String, arguments: PredicateArguments) {
        self.format = format
        self.arguments = arguments
        tokens = Self.tokenize(format)
    }

    static func tokenize(_ format: String) -> [Token] {
        var tokens: [Token] = []
        let characters = Array(format)
        var i = 0
        func peek(_ offset: Int = 0) -> Character? { i + offset < characters.count ? characters[i + offset] : nil }
        while let c = peek() {
            if c.isWhitespace { i += 1; continue }
            if c == "\"" || c == "'" {
                var text = ""
                i += 1
                while let d = peek(), d != c {
                    if d == "\\", let escaped = peek(1) {
                        text.append(escaped == "n" ? "\n" : escaped == "t" ? "\t" : escaped)
                        i += 2
                    } else {
                        text.append(d)
                        i += 1
                    }
                }
                i += 1
                tokens.append(.string(text))
            } else if c == "%" {
                var spec = "%"
                i += 1
                while let d = peek(), "lqhLzjt".contains(d) { spec.append(d); i += 1 }
                if let d = peek() { spec.append(d); i += 1 }
                tokens.append(.format(spec))
            } else if c.isNumber || (c == "-" && (peek(1)?.isNumber ?? false) && Self.expectsValue(tokens)) {
                var text = String(c)
                i += 1
                while let d = peek(), d.isNumber || d == "." || d == "e" || d == "E" || d == "x" || d.isHexDigit { text.append(d); i += 1 }
                tokens.append(.number(text))
            } else if c.isLetter || c == "_" || c == "$" || c == "@" || c == "#" {
                var text = ""
                while let d = peek(), d.isLetter || d.isNumber || d == "_" || d == "$" || d == "@" || d == "." || d == "#" {
                    text.append(d)
                    i += 1
                }
                // A name that ends in a dot goes on with what follows it.
                if text.count > 1, text.last == "." {
                    tokens += [.word(String(text.dropLast())), .symbol(".")]
                } else {
                    tokens.append(.word(text))
                }
            } else {
                let two = peek(1).map { String(c) + String($0) } ?? ""
                if ["==", "!=", "<>", "<=", "=<", ">=", "=>", "&&", "||"].contains(two) {
                    tokens.append(.symbol(two))
                    i += 2
                } else {
                    tokens.append(.symbol(String(c)))
                    i += 1
                }
            }
        }
        tokens.append(.end)
        return tokens
    }

    /// Whether a minus sign here starts a number rather than an operator.
    private static func expectsValue(_ tokens: [Token]) -> Bool {
        guard let last = tokens.last else { return true }
        switch last {
        case .symbol(let s): return s != ")" && s != "}"
        case .word(let w): return Self.keyword(w) != nil && !["SELF"].contains(w.uppercased())
        default: return false
        }
    }

    static func keyword(_ word: String) -> String? {
        let upper = word.uppercased()
        let keywords: Set<String> = ["AND", "OR", "NOT", "ANY", "ALL", "SOME", "NONE", "IN", "LIKE", "MATCHES", "BEGINSWITH",
                                     "ENDSWITH", "CONTAINS", "BETWEEN", "TRUEPREDICATE", "FALSEPREDICATE", "YES", "NO",
                                     "TRUE", "FALSE", "NIL", "NULL", "SELF"]
        return keywords.contains(upper) ? upper : nil
    }

    private var current: Token { tokens[position] }

    private mutating func advance() { if position < tokens.count - 1 { position += 1 } }

    private func fail(_ reason: String) -> Never {
        foundationFatal("Unable to parse the format string \"\(format)\": \(reason)")
    }

    private func isKeyword(_ name: String) -> Bool {
        if case .word(let w) = current { return Self.keyword(w) == name }
        return false
    }

    private func isSymbol(_ symbols: String...) -> Bool {
        if case .symbol(let s) = current { return symbols.contains(s) }
        return false
    }

    /// A format that is an expression alone.
    mutating func parseStandaloneExpression() -> ExpressionNode {
        let node = parseExpression()
        guard current == .end else { fail("unexpected \(current)") }
        return node
    }

    mutating func parse() -> PredicateNode {
        let node = parseOr()
        guard current == .end else { fail("unexpected \(current)") }
        return node
    }

    private mutating func parseOr() -> PredicateNode {
        var parts = [parseAnd()]
        while isKeyword("OR") || isSymbol("||") {
            advance()
            parts.append(parseAnd())
        }
        return parts.count == 1 ? parts[0] : .compound(CompoundType.or, parts)
    }

    private mutating func parseAnd() -> PredicateNode {
        var parts = [parseNot()]
        while isKeyword("AND") || isSymbol("&&") {
            advance()
            parts.append(parseNot())
        }
        return parts.count == 1 ? parts[0] : .compound(CompoundType.and, parts)
    }

    private mutating func parseNot() -> PredicateNode {
        if isKeyword("NOT") || isSymbol("!") {
            advance()
            return .compound(CompoundType.not, [parseNot()])
        }
        return parsePrimary()
    }

    /// Whether the parenthesis the parser is at opens an expression, which a
    /// comparison follows ("(a & 1) = 0"), rather than a predicate.
    private func groupIsExpression() -> Bool {
        var depth = 0, index = position
        while index < tokens.count {
            if case .symbol(let s) = tokens[index] {
                if s == "(" { depth += 1 }
                if s == ")" {
                    depth -= 1
                    if depth == 0 { break }
                }
            }
            index += 1
        }
        guard index + 1 < tokens.count else { return false }
        switch tokens[index + 1] {
        case .symbol(let s):
            return ["=", "==", "!=", "<>", "<", "<=", "=<", ">", ">=", "=>", "&", "|", "+", "-", "*", "/"].contains(s)
        case .word(let w):
            return ["IN", "LIKE", "MATCHES", "BEGINSWITH", "ENDSWITH", "CONTAINS", "BETWEEN"].contains(w.uppercased())
        default:
            return false
        }
    }

    private mutating func parsePrimary() -> PredicateNode {
        if isSymbol("("), !groupIsExpression() {
            advance()
            let node = parseOr()
            guard isSymbol(")") else { fail("missing )") }
            advance()
            return node
        }
        if isKeyword("TRUEPREDICATE") { advance(); return .truth(true) }
        if isKeyword("FALSEPREDICATE") { advance(); return .truth(false) }
        return parseComparison()
    }

    private mutating func parseComparison() -> PredicateNode {
        var modifier = PredicateModifier.direct
        var negate = false
        if isKeyword("ANY") || isKeyword("SOME") { modifier = PredicateModifier.any; advance() }
        else if isKeyword("ALL") { modifier = PredicateModifier.all; advance() }
        else if isKeyword("NONE") { modifier = PredicateModifier.any; negate = true; advance() }
        let left = parseExpression()
        // "self isKindOfClass: %@": a message to the left value with one
        // argument, which holds when it answers yes.
        if case .word(let selector) = current, Self.keyword(selector) == nil, case .symbol(":") = tokens[min(position + 1, tokens.count - 1)] {
            advance()
            advance()
            let argument = parseExpression()
            let call = PredicateNode.comparison(.init(left: .function("@send:" + selector + ":", [left, argument]),
                                                      right: .constant(ObjCObject(perry_foundation_boolean(1))),
                                                      operation: PredicateOperator.equalTo, modifier: modifier, options: 0))
            return negate ? .compound(CompoundType.not, [call]) : call
        }
        let operation: UInt
        switch current {
        case .symbol("=="), .symbol("="): operation = PredicateOperator.equalTo
        case .symbol("!="), .symbol("<>"): operation = PredicateOperator.notEqualTo
        case .symbol("<"): operation = PredicateOperator.lessThan
        case .symbol("<="), .symbol("=<"): operation = PredicateOperator.lessThanOrEqualTo
        case .symbol(">"): operation = PredicateOperator.greaterThan
        case .symbol(">="), .symbol("=>"): operation = PredicateOperator.greaterThanOrEqualTo
        case .word(let w):
            switch Self.keyword(w) {
            case "IN": operation = PredicateOperator.in
            case "LIKE": operation = PredicateOperator.like
            case "MATCHES": operation = PredicateOperator.matches
            case "BEGINSWITH": operation = PredicateOperator.beginsWith
            case "ENDSWITH": operation = PredicateOperator.endsWith
            case "CONTAINS": operation = PredicateOperator.contains
            case "BETWEEN": operation = PredicateOperator.between
            default: fail("expected an operator, found \(w)")
            }
        default: fail("expected an operator")
        }
        advance()
        var options: UInt = 0
        if isSymbol("[") {
            advance()
            if case .word(let flags) = current {
                for flag in flags.lowercased() {
                    switch flag {
                    case "c": options |= PredicateOptions.caseInsensitive
                    case "d": options |= PredicateOptions.diacriticInsensitive
                    case "n": options |= PredicateOptions.normalized
                    default: fail("unknown option \(flag)")
                    }
                }
                advance()
            }
            guard isSymbol("]") else { fail("missing ]") }
            advance()
        }
        let right = parseExpression()
        let comparison = PredicateNode.comparison(.init(left: left, right: right, operation: operation,
                                                        modifier: modifier, options: options))
        return negate ? .compound(CompoundType.not, [comparison]) : comparison
    }

    /// An expression with its infix operators, the tighter binding first.
    private mutating func parseExpression(level: Int = 0) -> ExpressionNode {
        var left = level == 3 ? parseOperand() : parseExpression(level: level + 1)
        while case .symbol(let s) = current, let found = PredicateArithmetic.operators[s], found.level == level {
            advance()
            let right = level == 3 ? parseOperand() : parseExpression(level: level + 1)
            left = .function(found.function, [left, right])
        }
        return left
    }

    /// An operand and any subscripts or keys after it: "versions['app']",
    /// "items[0]", "items[LAST]", each Darwin's objectFrom:withIndex:
    /// function; and "self.%@" or "%@.name", each -valueForKeyPath: sent to
    /// what comes before the dot, unless both sides are names ("a.%K").
    private mutating func parseOperand() -> ExpressionNode {
        var operand = parseUnsubscriptedOperand()
        while isSymbol("[") || isSymbol(".") {
            if isSymbol(".") {
                advance()
                let key = parseUnsubscriptedOperand()
                switch (operand, key) {
                case (.evaluatedObject, .keyPath): operand = key
                case (.keyPath(let path), .keyPath(let name)): operand = .keyPath(path + "." + name)
                case (_, .keyPath), (_, .constant): operand = .method(operand, PredicateEvaluation.keyPathSelector, [key])
                default: fail("expected a key after .")
                }
                continue
            }
            advance()
            let index: ExpressionNode
            if case .word(let word) = current, ["FIRST", "LAST", "SIZE"].contains(word.uppercased()),
               case .symbol("]") = tokens[min(position + 1, tokens.count - 1)] {
                advance()
                index = .symbolic(word.uppercased())
            } else {
                index = parseExpression()
            }
            guard isSymbol("]") else { fail("missing ]") }
            advance()
            operand = .function(PredicateEvaluation.subscriptFunction, [operand, index])
        }
        return operand
    }

    private mutating func parseUnsubscriptedOperand() -> ExpressionNode {
        let token = current
        advance()
        switch token {
        case .symbol("("):
            let inner = parseExpression()
            guard isSymbol(")") else { fail("missing )") }
            advance()
            return inner
        case .string(let text):
            return .constant(ObjCObject(Strings.autoreleased(text)))
        case .number(let text):
            return .constant(ObjCObject(Self.number(text)))
        case .word(let word):
            switch Self.keyword(word) {
            case "YES", "TRUE": return .constant(ObjCObject(perry_foundation_boolean(1)))
            case "NO", "FALSE": return .constant(ObjCObject(perry_foundation_boolean(0)))
            case "NIL", "NULL": return .constant(nil)
            case "SELF": return .evaluatedObject
            default:
                if word.uppercased() == "SUBQUERY", isSymbol("(") { return subquery() }
                if word.hasPrefix("$"), word.count > 1 { return .variable(String(word.dropFirst())) }
                if word == "FUNCTION", isSymbol("(") {
                    advance()
                    var arguments: [ExpressionNode] = []
                    while !isSymbol(")") {
                        arguments.append(parseExpression())
                        if isSymbol(",") { advance() } else if !isSymbol(")") { fail("missing )") }
                    }
                    advance()
                    guard arguments.count >= 2, case .constant(let selector) = arguments[1],
                          let name = Strings.value(of: selector?.objcObject) else { fail("FUNCTION needs an operand and a selector") }
                    return .method(arguments[0], name, Array(arguments.dropFirst(2)))
                }
                // A selector of several parts then its arguments: "mgl_step:from:stops:(a, b, c)".
                if isSymbol(":") {
                    var index = position, name = word
                    while case .symbol(":") = tokens[index] {
                        name += ":"
                        index += 1
                        if case .word(let part) = tokens[index], case .symbol(":") = tokens[index + 1] {
                            name += part
                            index += 1
                        } else {
                            break
                        }
                    }
                    if case .symbol("(") = tokens[index] {
                        position = index + 1
                        var arguments: [ExpressionNode] = []
                        while !isSymbol(")") {
                            arguments.append(parseExpression())
                            if isSymbol(",") { advance() } else if !isSymbol(")") { fail("missing )") }
                        }
                        advance()
                        return .method(.evaluatedObject, name, arguments)
                    }
                }
                // A function by name: Foundation's own are listed; any other is the selector
                // of that name with its arguments, as Mapbox's "mgl_coalesce(%@)".
                if isSymbol("(") {
                    let function = Self.functionSelectors[word.lowercased()] ?? word + ":"
                    advance()
                    var arguments: [ExpressionNode] = []
                    while !isSymbol(")") {
                        arguments.append(parseExpression())
                        if isSymbol(",") { advance() } else if !isSymbol(")") { fail("missing )") }
                    }
                    advance()
                    return .function(function, arguments)
                }
                return .keyPath(word.hasPrefix("#") ? String(word.dropFirst()) : word)
            }
        case .symbol("{"):
            var elements: [ExpressionNode] = []
            while !isSymbol("}") {
                elements.append(parseExpression())
                if isSymbol(",") { advance() } else if !isSymbol("}") { fail("missing }") }
            }
            advance()
            return .aggregate(elements)
        case .format(let spec):
            return substitution(spec)
        default:
            fail("unexpected \(token)")
        }
    }

    /// SUBQUERY(collection, $variable, predicate), and an aggregate key after
    /// it (".@count").
    private mutating func subquery() -> ExpressionNode {
        advance()
        let collection = parseExpression()
        guard isSymbol(",") else { fail("missing ,") }
        advance()
        guard case .word(let variable) = current, variable.hasPrefix("$") else { fail("SUBQUERY needs a variable") }
        advance()
        guard isSymbol(",") else { fail("missing ,") }
        advance()
        let predicate = parseOr()
        guard isSymbol(")") else { fail("missing )") }
        advance()
        var node = ExpressionNode.subquery(collection, String(variable.dropFirst()), predicate)
        if isSymbol("."), case .word(let key) = tokens[min(position + 1, tokens.count - 1)], key.hasPrefix("@") {
            let functions = ["@count": "count:", "@sum": "sum:", "@avg": "average:", "@max": "max:", "@min": "min:"]
            guard let function = functions[key] else { fail("unknown operator \(key)") }
            advance()
            advance()
            node = .function(function, [node])
        }
        return node
    }

    private mutating func substitution(_ spec: String) -> ExpressionNode {
        switch spec {
        case "%@":
            return .constant(arguments.object().map(ObjCObject.init))
        case "%K":
            guard let path = Strings.value(of: arguments.object()) else { fail("%K needs a key path string") }
            return .keyPath(path)
        case "%f", "%lf", "%g", "%e", "%F", "%Lf":
            return .constant(ObjCObject(Numbers.make(nil, .double(Double(bitPattern: arguments.double())))!))
        case "%u", "%lu", "%llu", "%qu", "%zu", "%x", "%lx", "%llx":
            let raw = arguments.word(wide: ["%llu", "%qu", "%llx"].contains(spec))
            let value = spec == "%u" || spec == "%x" ? UInt64(UInt32(truncatingIfNeeded: raw)) : raw
            return .constant(ObjCObject(Numbers.make(nil, .unsigned(value))!))
        case "%d", "%i", "%hd", "%hhd", "%c":
            return .constant(ObjCObject(Numbers.make(nil, .signed(Int64(Int32(truncatingIfNeeded: arguments.word()))))!))
        case "%lld", "%lli", "%qd":
            return .constant(ObjCObject(Numbers.make(nil, .signed(Int64(bitPattern: arguments.word(wide: true))))!))
        case "%ld", "%li", "%zd":
            return .constant(ObjCObject(Numbers.make(nil, .signed(Int64(Int(truncatingIfNeeded: arguments.word()))))!))
        case "%s":
            let pointer = arguments.object()
            return .constant(ObjCObject(Strings.autoreleased(pointer.map { String(cString: $0.assumingMemoryBound(to: CChar.self)) } ?? "")))
        default:
            fail("unsupported conversion \(spec)")
        }
    }

    /// The selector of each function a format calls by name, "sum({1, 2})".
    private static let functionSelectors: [String: String] = {
        var found = ["add": "add:to:", "subtract": "from:subtract:", "multiply": "multiply:by:", "divide": "divide:by:",
                     "modulus": "modulus:by:", "power": "raise:toPower:", "bitwiseand": "bitwiseAnd:with:",
                     "bitwiseor": "bitwiseOr:with:", "bitwisexor": "bitwiseXor:with:", "randomn": "randomn:", "cast": "castObject:toType:",
                     "now": "now", "random": "random"]
        for name in ["sum", "count", "min", "max", "average", "median", "mode", "stddev", "sqrt", "log", "ln", "exp",
                     "floor", "ceiling", "abs", "trunc", "lowercase", "uppercase", "canonical", "distinct"] {
            found[name] = name + ":"
        }
        return found
    }()

    static func number(_ text: String) -> id {
        if text.lowercased().hasPrefix("0x"), let value = Int64(text.dropFirst(2), radix: 16) {
            return Numbers.make(nil, .signed(value))!
        }
        if let value = Int64(text) { return Numbers.make(nil, .signed(value))! }
        return Numbers.make(nil, .double(Double(text) ?? 0))!
    }
}

// MARK: - Evaluation

enum PredicateEvaluation {
    /// A key path's value through key-value coding: -valueForKey: for each
    /// key, when the object responds to it.
    static func value(of path: String, in object: id?) -> id? {
        var current = object
        // "SELF.name" is the evaluated object's name.
        let keys = path.split(separator: ".")
        for key in keys.first?.uppercased() == "SELF" ? keys.dropFirst() : keys[...] {
            guard let target = current else { return nil }
            let keyObject = Strings.autoreleased(String(key))
            if ObjC.isKind(target, of: Dictionaries.dictionaryClass) {
                current = Dictionaries.value(target, for: keyObject)
            } else {
                current = ObjC.send(target, ObjC.selector("valueForKey:"), keyObject)
            }
        }
        return current
    }

    static func value(_ node: ExpressionNode, _ object: id?) -> id? {
        switch node {
        case .keyPath(let path): return value(of: path, in: object)
        case .constant(let value): return value?.objcObject
        case .evaluatedObject: return object
        case .aggregate(let elements): return Arrays.autoreleased(elements.compactMap { value($0, object) })
        case .function(subscriptFunction, let arguments) where arguments.count == 2:
            if case .symbolic(let name) = arguments[1] { return element(value(arguments[0], object), symbol: name) }
            return element(value(arguments[0], object), index: value(arguments[1], object))
        case .function(let name, let arguments): return function(name, arguments.map { value($0, object) })
        case .variable(let name): return variables[name]
        case .symbolic(let name): return Strings.autoreleased(name)
        case .conditional(let predicate, let whenTrue, let whenFalse):
            return value(evaluate(predicate, object) ? whenTrue : whenFalse, object)
        case .method(let operand, keyPathSelector, let arguments) where arguments.count == 1:
            let target = value(operand, object)
            if case .keyPath(let path) = arguments[0] { return value(of: path, in: target) }
            return Strings.value(of: value(arguments[0], object)).flatMap { value(of: $0, in: target) }
        case .method(let operand, let name, let arguments):
            guard let target = value(operand, object) else { return nil }
            let selector = ObjC.selector(name)
            switch arguments.count {
            case 0: return ObjC.send(target, selector)
            case 1: return ObjC.send(target, selector, value(arguments[0], object))
            default: return ObjC.send(target, selector, value(arguments[0], object), value(arguments[1], object))
            }
        case .subquery(let collection, let name, let predicate):
            let items = elements(value(collection, object)) ?? []
            let saved = variables[name]
            defer { variables[name] = saved }
            return Arrays.autoreleased(items.filter { item in
                variables[name] = item
                return evaluate(predicate, object)
            })
        case .anyKey, .placeholder:
            // Darwin raises: ANYKEY is for Spotlight's queries only.
            return nil
        case .setOperation(let type, let left, let right):
            // A mutable set, as Darwin's, of the members of either collection.
            let mine = elements(value(left, object)) ?? [], theirs = elements(value(right, object)) ?? []
            let others = Set(theirs.map { ObjectKey(object: $0) })
            let members: [id]
            switch type {
            case 5: members = mine + theirs
            case 6: members = mine.filter { others.contains(ObjectKey(object: $0)) }
            default: members = mine.filter { !others.contains(ObjectKey(object: $0)) }
            }
            return Sets.autoreleased(members, cls: UnsafeMutableRawPointer(Sets.mutableClass))
        case .block(let reference, let arguments):
            // The block gets the arguments' values, NSNull for nil, and the context.
            let values = Arrays.autoreleased(arguments.map { value($0, object) ?? Nulls.null })
            typealias Invoke = @convention(c) (id, id?, id?, id?) -> id?
            return Blocks.invoke(reference.block, as: Invoke.self)(reference.block, object, values, context)
        }
    }

    /// The function a subscript calls: "versions['app']".
    static let subscriptFunction = "objectFrom:withIndex:"
    /// The selector a key after a dot stands for, when it isn't part of a name.
    static let keyPathSelector = "valueForKeyPath:"

    /// A dictionary's value for a key, or a collection's member at an
    /// index; nil out of range, where Darwin raises.
    static func element(_ collection: id?, index: id?) -> id? {
        guard let collection, let index else { return nil }
        if ObjC.isKind(collection, of: Dictionaries.dictionaryClass) { return Dictionaries.value(collection, for: index) }
        guard let items = elements(collection), ObjC.isKind(index, of: Numbers.numberClass) else { return nil }
        typealias IntegerValue = @convention(c) (id?, SEL) -> Int
        let position = unsafeBitCast(ObjC.msgSend, to: IntegerValue.self)(index, ObjC.selector("integerValue"))
        return items.indices.contains(position) ? items[position] : nil
    }

    /// A collection's FIRST or LAST member, or its SIZE.
    static func element(_ collection: id?, symbol: String) -> id? {
        guard let items = elements(collection) else { return nil }
        switch symbol {
        case "FIRST": return items.first
        case "LAST": return items.last
        default: return Numbers.make(nil, .signed(Int64(items.count)))
        }
    }

    /// The variables subqueries have bound, while they evaluate.
    nonisolated(unsafe) static var variables: [String: id] = [:]

    /// The context expressionValueWithObject:context: was given, for block
    /// expressions, while it evaluates.
    nonisolated(unsafe) static var context: id?

    /// The aggregate functions over an argument's collection, and the case
    /// changes over a string.
    static func function(_ name: String, _ arguments: [id?]) -> id? {
        if name.hasPrefix("@send:") {
            guard arguments.count == 2, let target = arguments[0] else { return perry_foundation_boolean(0) }
            return perry_foundation_boolean(ObjC.sendBool(target, ObjC.selector(String(name.dropFirst(6))), arguments[1]) ? 1 : 0)
        }
        // CAST(value, 'Type'): the value, which is not converted here.
        if name == "castObject:toType:" { return arguments.first ?? nil }
        let items = arguments.first.flatMap { elements($0) } ?? []
        typealias DoubleValue = @convention(c) (id?, SEL) -> Double.ObjCResultType
        let doubleValue = unsafeBitCast(ObjC.msgSend, to: DoubleValue.self)
        let numbers = items.map { darwinResult(doubleValue($0, ObjC.selector("doubleValue")), as: Double.self) }
        switch name {
        case "count:": return Numbers.make(nil, .signed(Int64(items.count)))
        case "sum:": return Numbers.make(nil, .double(numbers.reduce(0, +)))
        case "average:": return Numbers.make(nil, .double(numbers.isEmpty ? 0 : numbers.reduce(0, +) / Double(numbers.count)))
        case "max:": return items.max { ObjC.sendInt($0, ObjC.selector("compare:"), $1) < 0 }
        case "min:": return items.min { ObjC.sendInt($0, ObjC.selector("compare:"), $1) < 0 }
        case "add:to:", "from:subtract:", "multiply:by:", "divide:by:", "bitwiseAnd:with:", "bitwiseOr:with:":
            return arguments.count == 2 ? PredicateArithmetic.apply(name, arguments[0], arguments[1]) : nil
        case "lowercase:", "uppercase:":
            guard let text = arguments.first.flatMap({ Strings.value(of: $0) }) else { return nil }
            return Strings.autoreleased(name == "lowercase:" ? text.lowercased() : text.uppercased())
        default: return nil
        }
    }

    static func elements(_ value: id?) -> [id]? {
        guard let value else { return nil }
        if ObjC.isKind(value, of: Arrays.arrayClass) { return Arrays.elements(value) }
        if ObjC.isKind(value, of: Sets.setClass) { return Sets.elements(value) }
        if ObjC.isKind(value, of: OrderedSets.setClass) { return OrderedSets.storage(value).members }
        return nil
    }

    static func evaluate(_ node: PredicateNode, _ object: id?, bindings: id? = nil) -> Bool {
        switch node {
        case .truth(let value): return value
        case .block(let reference): return reference.evaluate(object, bindings)
        case .compound(let type, let parts):
            if type == CompoundType.not { return !evaluate(parts[0], object) }
            if type == CompoundType.and { return parts.allSatisfy { evaluate($0, object) } }
            return parts.contains { evaluate($0, object) }
        case .comparison(let c):
            let left = value(c.left, object), right = value(c.right, object)
            if c.modifier != PredicateModifier.direct {
                let items = elements(left) ?? []
                let test: (id?) -> Bool = { compare($0, right, c) }
                return c.modifier == PredicateModifier.any ? items.contains(where: test) : items.allSatisfy(test)
            }
            return compare(left, right, c)
        }
    }

    private static func text(_ value: id?, _ options: UInt) -> String? {
        guard var string = Strings.value(of: value) else { return nil }
        if options & PredicateOptions.caseInsensitive != 0 { string = string.lowercased() }
        return string
    }

    /// -compare: order of two values, when they can be ordered.
    private static func order(_ a: id?, _ b: id?) -> Int? {
        guard let a, let b else { return nil }
        return ObjC.sendInt(a, ObjC.selector("compare:"), b)
    }

    static func compare(_ left: id?, _ right: id?, _ c: PredicateNode.Comparison) -> Bool {
        let nullish: (id?) -> Bool = { $0 == nil || $0 == Nulls.null }
        switch c.operation {
        case PredicateOperator.equalTo, PredicateOperator.notEqualTo:
            var equal: Bool
            if nullish(left) || nullish(right) {
                equal = nullish(left) && nullish(right)
            } else if let l = text(left, c.options), let r = text(right, c.options) {
                equal = l == r
            } else {
                equal = ObjC.sendBool(left, Selectors.isEqual, right)
            }
            return c.operation == PredicateOperator.equalTo ? equal : !equal
        case PredicateOperator.lessThan: return (order(left, right) ?? 0) < 0 && !nullish(left) && !nullish(right)
        case PredicateOperator.lessThanOrEqualTo: return order(left, right).map { $0 <= 0 } ?? false
        case PredicateOperator.greaterThan: return (order(left, right) ?? 0) > 0
        case PredicateOperator.greaterThanOrEqualTo: return order(left, right).map { $0 >= 0 } ?? false
        case PredicateOperator.beginsWith:
            guard let l = text(left, c.options), let r = text(right, c.options) else { return false }
            return l.hasPrefix(r)
        case PredicateOperator.endsWith:
            guard let l = text(left, c.options), let r = text(right, c.options) else { return false }
            return l.hasSuffix(r)
        case PredicateOperator.contains:
            if let items = elements(left) { return items.contains { compare($0, right, .init(left: c.left, right: c.right, operation: PredicateOperator.equalTo, modifier: 0, options: c.options)) } }
            guard let l = text(left, c.options), let r = text(right, c.options) else { return false }
            return r.isEmpty || l.firstRange(of: r) != nil
        case PredicateOperator.in:
            if let items = elements(right) {
                return items.contains { compare(left, $0, .init(left: c.left, right: c.right, operation: PredicateOperator.equalTo, modifier: 0, options: c.options)) }
            }
            guard let l = text(left, c.options), let r = text(right, c.options) else { return false }
            return l.isEmpty || r.firstRange(of: l) != nil
        case PredicateOperator.between:
            guard let bounds = elements(right), bounds.count == 2 else { return false }
            return (order(left, bounds[0]) ?? -1) >= 0 && (order(left, bounds[1]) ?? 1) <= 0
        case PredicateOperator.like:
            guard let l = text(left, c.options), let r = text(right, c.options) else { return false }
            return wildcard(Array(l), Array(r))
        case PredicateOperator.customSelector:
            guard let left, let selector = c.selector else { return false }
            return ObjC.sendBool(left, ObjC.selector(selector), right)
        case PredicateOperator.matches:
            guard let l = text(left, c.options), let r = text(right, c.options) else { return false }
            // The whole string, by ICU's regular expressions as Foundation's:
            // patterns use what POSIX's lack, lookaheads among it.
            guard let expression = RegexStorage(pattern: "(?:" + r + ")\\z", options: 0) else { return false }
            let units = Array(l.utf16)
            var matched = false
            expression.matches(in: units, range: NSRange(location: 0, length: UInt(units.count)), options: 4) { _ in
                matched = true
                return false
            }
            return matched
        default:
            return false
        }
    }

    /// LIKE: * matches any run of characters, ? any one.
    static func wildcard(_ text: [Character], _ pattern: [Character]) -> Bool {
        guard let first = pattern.first else { return text.isEmpty }
        if first == "*" {
            for index in 0...text.count where wildcard(Array(text[index...]), Array(pattern.dropFirst())) { return true }
            return false
        }
        guard let c = text.first, first == "?" || first == c else { return false }
        return wildcard(Array(text.dropFirst()), Array(pattern.dropFirst()))
    }
}

// MARK: - Classes

/// A predicate object's tree.
final class PredicateStorage {
    let node: PredicateNode
    init(_ node: PredicateNode) { self.node = node }
}

final class ExpressionStorage {
    let node: ExpressionNode
    init(_ node: ExpressionNode) { self.node = node }
}

enum Predicates {
    nonisolated(unsafe) static var predicateClass: Class!
    nonisolated(unsafe) static var comparisonClass: Class!
    nonisolated(unsafe) static var compoundClass: Class!
    nonisolated(unsafe) static var trueClass: Class!
    nonisolated(unsafe) static var falseClass: Class!
    nonisolated(unsafe) static var blockClass: Class!
    nonisolated(unsafe) static var expressionClass: Class!

    static func node(_ object: id?) -> PredicateNode {
        Storage.get(object, as: PredicateStorage.self)?.node ?? .truth(true)
    }

    static func expressionNode(_ object: id?) -> ExpressionNode {
        Storage.get(object, as: ExpressionStorage.self)?.node ?? .constant(nil)
    }

    /// An autoreleased object for a tree, of the class Darwin uses for it.
    static func object(_ node: PredicateNode) -> id {
        let cls: Class
        switch node {
        case .truth(let value): cls = value ? trueClass : falseClass
        case .comparison: cls = comparisonClass
        case .compound: cls = compoundClass
        case .block: cls = blockClass
        }
        let object = Storage.allocate(UnsafeMutableRawPointer(cls))!
        Storage.set(object, PredicateStorage(node))
        return ObjC.autorelease(object)!
    }

    /// PERRY_NSEXPRESSION_TRACE: every expression made, as it prints.
    static let tracing = getenv("PERRY_NSEXPRESSION_TRACE") != nil

    static func trace(_ message: @autoclosure () -> String) {
        guard tracing else { return }
        let line = "perry: NSExpression: \(message())\n"
        _ = line.withCString { write(2, $0, strlen($0)) }
    }

    static func expression(_ node: ExpressionNode) -> id {
        if tracing {
            let line = "perry: NSExpression: \(PredicateFormat.expression(node))\n"
            _ = line.withCString { write(2, $0, strlen($0)) }
        }
        let object = Storage.allocate(UnsafeMutableRawPointer(expressionClass))!
        Storage.set(object, ExpressionStorage(node))
        return ObjC.autorelease(object)!
    }

    static func parse(_ format: String, _ arguments: PredicateArguments) -> id {
        var parser = PredicateParser(format, arguments: arguments)
        return object(parser.parse())
    }

    static func parseExpression(_ format: String, _ arguments: PredicateArguments) -> id {
        var parser = PredicateParser(format, arguments: arguments)
        return expression(parser.parseStandaloneExpression())
    }
}

/// NSPredicate.
@ObjCClass("NSPredicate")
public class NSPredicate: NSObject {
    /// Set-up after the class is defined.
    override public class func didDefineObjCClass(_ cls: ObjCClass) {
        NSObject.registerObjCCategoryStorageAllocated(cls)
        Predicates.predicateClass = cls.storage
        cls.addMethod("predicateWithFormat:", types: "@24@0:8@16",
                      implementation: variadicEntry(perry_imp_predicateWithFormat), isClassMethod: true)
    }

    var node: PredicateNode { Predicates.node(objcObject) }

    @ObjCClassMethod("predicateWithFormat:argumentArray:")
    static func predicate(format: String, argumentArray: ObjCObject?) -> ObjCObject {
        ObjCObject(Predicates.parse(format, .array(argumentArray.map { Arrays.elements($0.objcObject) } ?? [])))
    }

    /// A Darwin va_list is a pointer to the argument slots.
    @ObjCClassMethod("predicateWithFormat:arguments:", types: "@32@0:8@16*24")
    static func predicate(format: String, arguments: UnsafeRawPointer?) -> ObjCObject {
        guard let arguments else { return ObjCObject(Predicates.parse(format, .array([]))) }
        return ObjCObject(Predicates.parse(format, .variadic(DarwinArguments(arguments))))
    }

    @ObjCClassMethod("predicateWithValue:")
    static func predicate(value: Bool) -> ObjCObject { ObjCObject(Predicates.object(.truth(value))) }

    @ObjCClassMethod("predicateWithBlock:")
    static func predicate(block: ObjCObject?) -> ObjCObject? {
        guard let reference = BlockReference(block?.objcObject) else { return nil }
        return ObjCObject(Predicates.object(.block(reference)))
    }

    @ObjCMethod("dealloc")
    func dealloc() {
        Storage.set(objcObject, nil)
        ObjC.superDealloc(objcObject, from: Predicates.predicateClass)
    }

    @ObjCMethod("predicateFormat") func predicateFormat() -> String { PredicateFormat.predicate(node) }
    @ObjCMethod("description") func description() -> String { PredicateFormat.predicate(node) }

    @ObjCMethod("evaluateWithObject:")
    func evaluate(with object: ObjCObject?) -> Bool { PredicateEvaluation.evaluate(node, object?.objcObject) }

    @ObjCMethod("evaluateWithObject:substitutionVariables:")
    func evaluate(with object: ObjCObject?, substitutionVariables: ObjCObject?) -> Bool {
        PredicateEvaluation.evaluate(node, object?.objcObject, bindings: substitutionVariables?.objcObject)
    }

    /// A copy with each $variable the dictionary has replaced by its value.
    @ObjCMethod("predicateWithSubstitutionVariables:")
    func substituting(_ variables: ObjCObject?) -> ObjCObject {
        ObjCObject(Predicates.object(Substitution.predicate(node, variables?.objcObject, shadowed: [])))
    }

    @ObjCMethod("copyWithZone:") func copy(zone: UnsafeMutableRawPointer?) -> NSPredicate { self }

    /// For a securely decoded predicate, which Darwin keeps from evaluating
    /// until this is sent; any predicate evaluates here.
    @ObjCMethod("allowEvaluation") func allowEvaluation() {}

    /// iOS 26.4's: walks the tree as Darwin does, offering the validator each
    /// predicate, operator, expression and key path key it implements a visit
    /// for, and allows evaluation unless a visit answers NO with an error.
    @ObjCMethod("allowEvaluationWithValidator:error:")
    func allowEvaluation(validator: ObjCObject?, error: UnsafeMutablePointer<id?>?) -> Bool {
        guard let validator else { return true }
        var visitor = PredicateValidation(validator: validator.objcObject)
        if visitor.visit(node) { return true }
        error?.pointee = visitor.error
        return false
    }

    @ObjCMethod("isEqual:")
    func isEqual(_ other: ObjCObject?) -> Bool {
        guard let other else { return false }
        return other.objcObject == objcObject
            || (other.is(NSPredicate.self) && Strings.value(of: ObjC.send(other.objcObject, ObjC.selector("predicateFormat"))) == predicateFormat())
    }

    @ObjCMethod("hash") func hash() -> UInt { Strings.hash(predicateFormat()) }

    @ObjCClassMethod("supportsSecureCoding") static func supportsSecureCoding() -> Bool { true }

    /// Archived as its format, under a key of Perry's own, and parsed
    /// again: not the fields Darwin archives a predicate as.
    @ObjCMethod("encodeWithCoder:")
    func encode(coder: UnsafeMutableRawPointer?) {
        _ = ObjC.send(coder, ObjC.selector("encodeObject:forKey:"), Strings.autoreleased(predicateFormat()), Strings.autoreleased("PerryFormat"))
    }

    @ObjCMethod("initWithCoder:")
    func initialize(coder: UnsafeMutableRawPointer?) -> Self {
        typealias Decode = @convention(c) (id?, SEL, id?, id?) -> id?
        let string = "NSString".withCString { ObjC.getClass($0) }.map { UnsafeMutableRawPointer($0) }
        let format = unsafeBitCast(ObjC.msgSend, to: Decode.self)(coder, ObjC.selector("decodeObjectOfClass:forKey:"), string, Strings.autoreleased("PerryFormat"))
        var parser = PredicateParser(format.map { String(objCArgument: $0) } ?? "", arguments: .array([]))
        Storage.set(objcObject, PredicateStorage(parser.parse()))
        return self
    }
}

@ObjCClass("NSTruePredicate")
public class NSTruePredicate: NSPredicate {
    // The concrete class carries the value, with no additional fields.
    @ObjCMethod("encodeWithCoder:") func encode(coder: ObjCObject) {}
    @ObjCMethod("initWithCoder:")
    func initialize(coder: ObjCObject) -> Self {
        Storage.set(objcObject, PredicateStorage(.truth(true)))
        return self
    }

    override public class func didDefineObjCClass(_ cls: ObjCClass) { Predicates.trueClass = cls.storage }
}

/// predicateWithBlock:'s predicates.
@ObjCClass("NSBlockPredicate")
public class NSBlockPredicate: NSPredicate {
    override public class func didDefineObjCClass(_ cls: ObjCClass) { Predicates.blockClass = cls.storage }
}

@ObjCClass("NSFalsePredicate")
public class NSFalsePredicate: NSPredicate {
    // The concrete class carries the value, with no additional fields.
    @ObjCMethod("encodeWithCoder:") func encode(coder: ObjCObject) {}
    @ObjCMethod("initWithCoder:")
    func initialize(coder: ObjCObject) -> Self {
        Storage.set(objcObject, PredicateStorage(.truth(false)))
        return self
    }

    override public class func didDefineObjCClass(_ cls: ObjCClass) { Predicates.falseClass = cls.storage }
}

/// NSComparisonPredicate.
@ObjCClass("NSComparisonPredicate")
public class NSComparisonPredicate: NSPredicate {
    override public class func didDefineObjCClass(_ cls: ObjCClass) { Predicates.comparisonClass = cls.storage }

    private var comparison: PredicateNode.Comparison? {
        if case .comparison(let c) = node { return c }
        return nil
    }

    // Keyed filters with data operands. Keep types explicit so reading a
    // saved filter never parses a format string or installs a selector.
    @ObjCMethod("encodeWithCoder:")
    func encode(coder: ObjCObject) {
        guard let comparison, PredicateOperator.names[comparison.operation] != nil else {
            Coders.fail(coder.id, "Unsupported comparison operator")
            return
        }
        func encodeOperand(_ value: ExpressionNode, _ key: String) {
            let object: id?
            switch value {
            case .constant(let constant): object = constant?.id
            case .keyPath(let path), .variable(let path): object = Strings.autoreleased(path)
            case .evaluatedObject: object = nil
            default:
                Coders.fail(coder.id, "Unsupported comparison operand")
                return
            }
            Coders.encodeInt64(coder.id, Int64(value.type), Strings.autoreleased(key + "Type"))
            typealias Encode = @convention(c) (id, SEL, id?, id?) -> Void
            unsafeBitCast(ObjC.msgSend, to: Encode.self)(coder.id, ObjC.selector("encodeObject:forKey:"),
                                                       object, Strings.autoreleased(key))
        }
        encodeOperand(comparison.left, "NSLeftExpression")
        encodeOperand(comparison.right, "NSRightExpression")
        Coders.encodeInt64(coder.id, Int64(comparison.operation), Strings.autoreleased("NSOperatorType"))
        Coders.encodeInt64(coder.id, Int64(comparison.modifier), Strings.autoreleased("NSModifier"))
        Coders.encodeInt64(coder.id, Int64(bitPattern: UInt64(comparison.options)), Strings.autoreleased("NSOptions"))
    }

    @ObjCMethod("initWithCoder:")
    func initialize(coder: ObjCObject) -> Self? {
        func integer(_ key: String) -> Int64 { Coders.decodeInt64(coder.id, Strings.autoreleased(key)) }
        func operand(_ key: String) -> ExpressionNode? {
            let value = ObjC.send(coder.id, ObjC.selector("decodeObjectForKey:"), Strings.autoreleased(key))
            switch integer(key + "Type") {
            case 0: return .constant(value.map { ObjCObject($0) })
            case 1: return .evaluatedObject
            case 2: return Strings.value(of: value).map(ExpressionNode.variable)
            case 3: return Strings.value(of: value).map(ExpressionNode.keyPath)
            default: return nil
            }
        }
        guard let operation = UInt(exactly: integer("NSOperatorType")), PredicateOperator.names[operation] != nil,
              let modifier = UInt(exactly: integer("NSModifier")), modifier <= PredicateModifier.any,
              let options = UInt(exactly: integer("NSOptions")),
              let left = operand("NSLeftExpression"), let right = operand("NSRightExpression") else { return nil }
        let comparison = PredicateNode.Comparison(left: left, right: right, operation: operation, modifier: modifier, options: options)
        Storage.set(objcObject, PredicateStorage(.comparison(comparison)))
        return self
    }

    @ObjCClassMethod("predicateWithLeftExpression:rightExpression:modifier:type:options:")
    static func predicate(left: ObjCObject, right: ObjCObject, modifier: UInt, type: UInt, options: UInt) -> ObjCObject {
        ObjCObject(Predicates.object(.comparison(.init(left: Predicates.expressionNode(left.objcObject),
                                                        right: Predicates.expressionNode(right.objcObject),
                                                        operation: type, modifier: modifier, options: options))))
    }

    /// NSCustomSelectorPredicateOperatorType (11): the left value is sent
    /// the selector with the right value, and the predicate holds when it
    /// answers YES.
    @ObjCClassMethod("predicateWithLeftExpression:rightExpression:customSelector:")
    static func predicate(left: ObjCObject, right: ObjCObject, customSelector: ObjCSelector) -> ObjCObject {
        ObjCObject(Predicates.object(.comparison(.init(left: Predicates.expressionNode(left.objcObject),
                                                        right: Predicates.expressionNode(right.objcObject),
                                                        operation: PredicateOperator.customSelector, modifier: PredicateModifier.direct,
                                                        options: 0, selector: customSelector.name))))
    }

    @ObjCMethod("initWithLeftExpression:rightExpression:customSelector:")
    func initialize(left: ObjCObject, right: ObjCObject, customSelector: ObjCSelector) -> Self {
        Storage.set(objcObject, PredicateStorage(.comparison(.init(left: Predicates.expressionNode(left.objcObject),
                                                                   right: Predicates.expressionNode(right.objcObject),
                                                                   operation: PredicateOperator.customSelector,
                                                                   modifier: PredicateModifier.direct, options: 0,
                                                                   selector: customSelector.name))))
        return self
    }

    @ObjCMethod("initWithLeftExpression:rightExpression:modifier:type:options:")
    func initialize(left: ObjCObject, right: ObjCObject, modifier: UInt, type: UInt, options: UInt) -> Self {
        Storage.set(objcObject, PredicateStorage(.comparison(.init(left: Predicates.expressionNode(left.objcObject),
                                                                   right: Predicates.expressionNode(right.objcObject),
                                                                   operation: type, modifier: modifier, options: options))))
        return self
    }

    /// The custom selector; NULL for the other operators here, where Darwin
    /// answers isEqual: for ==.
    @ObjCMethod("customSelector")
    func customSelector() -> ObjCSelector? { comparison?.selector.map { ObjCSelector($0) } }

    @ObjCMethod("leftExpression")
    func leftExpression() -> ObjCObject? { comparison.map { ObjCObject(Predicates.expression($0.left)) } }
    @ObjCMethod("rightExpression")
    func rightExpression() -> ObjCObject? { comparison.map { ObjCObject(Predicates.expression($0.right)) } }
    @ObjCMethod("predicateOperatorType") func predicateOperatorType() -> UInt { comparison?.operation ?? 0 }
    @ObjCMethod("comparisonPredicateModifier") func comparisonPredicateModifier() -> UInt { comparison?.modifier ?? 0 }
    @ObjCMethod("options") func options() -> UInt { comparison?.options ?? 0 }
}

/// NSCompoundPredicate.
@ObjCClass("NSCompoundPredicate")
public class NSCompoundPredicate: NSPredicate {
    override public class func didDefineObjCClass(_ cls: ObjCClass) { Predicates.compoundClass = cls.storage }

    private static func make(_ type: UInt, _ subpredicates: ObjCObject?) -> ObjCObject {
        let nodes = (subpredicates.map { Arrays.elements($0.objcObject) } ?? []).map(Predicates.node)
        return ObjCObject(Predicates.object(.compound(type, nodes)))
    }

    @ObjCClassMethod("andPredicateWithSubpredicates:")
    static func and(_ subpredicates: ObjCObject?) -> ObjCObject { make(CompoundType.and, subpredicates) }
    @ObjCClassMethod("orPredicateWithSubpredicates:")
    static func or(_ subpredicates: ObjCObject?) -> ObjCObject { make(CompoundType.or, subpredicates) }

    @ObjCClassMethod("notPredicateWithSubpredicate:")
    static func not(_ subpredicate: ObjCObject) -> ObjCObject {
        ObjCObject(Predicates.object(.compound(CompoundType.not, [Predicates.node(subpredicate.objcObject)])))
    }

    /// NSNotPredicateType (0) takes the first subpredicate.
    @ObjCMethod("initWithType:subpredicates:")
    func initialize(type: UInt, subpredicates: ObjCObject?) -> Self {
        var nodes = (subpredicates.map { Arrays.elements($0.objcObject) } ?? []).map(Predicates.node)
        if type == CompoundType.not { nodes = Array(nodes.prefix(1)) }
        Storage.set(objcObject, PredicateStorage(.compound(type, nodes)))
        return self
    }

    // Preserve the predicate tree, including the distinction between an
    // empty conjunction and an empty disjunction.
    @ObjCMethod("encodeWithCoder:")
    func encode(coder: ObjCObject) {
        Coders.encodeInt64(coder.id, Int64(truncatingIfNeeded: compoundPredicateType()), Strings.autoreleased("NSCompoundPredicateType"))
        typealias Encode = @convention(c) (id, SEL, id?, id?) -> Void
        unsafeBitCast(ObjC.msgSend, to: Encode.self)(coder.id, ObjC.selector("encodeObject:forKey:"),
                                                   subpredicates().id, Strings.autoreleased("NSSubpredicates"))
    }

    @ObjCMethod("initWithCoder:")
    func initialize(coder: ObjCObject) -> Self? {
        let type = Coders.decodeInt64(coder.id, Strings.autoreleased("NSCompoundPredicateType"))
        guard (0...2).contains(type),
              let array = ObjC.send(coder.id, ObjC.selector("decodeObjectForKey:"), Strings.autoreleased("NSSubpredicates")),
              ObjC.isKind(array, of: Arrays.arrayClass) else { return nil }
        let children = Arrays.elements(array)
        guard type != 0 || children.count == 1,
              children.allSatisfy({ Storage.get($0, as: PredicateStorage.self) != nil }) else { return nil }
        Storage.set(objcObject, PredicateStorage(.compound(UInt(type), children.map(Predicates.node))))
        return self
    }

    @ObjCMethod("compoundPredicateType")
    func compoundPredicateType() -> UInt {
        if case .compound(let type, _) = node { return type }
        return 0
    }

    @ObjCMethod("subpredicates")
    func subpredicates() -> ObjCObject {
        guard case .compound(_, let parts) = node else { return ObjCObject(Arrays.autoreleased([])) }
        return ObjCObject(Arrays.autoreleased(parts.map(Predicates.object)))
    }
}

/// NSExpression.
@ObjCClass("NSExpression")
public class NSExpression: NSObject {
    private var node: ExpressionNode { Predicates.expressionNode(objcObject) }

    /// Set-up after the class is defined.
    override public class func didDefineObjCClass(_ cls: ObjCClass) {
        NSObject.registerObjCCategoryStorageAllocated(cls)
        Predicates.expressionClass = cls.storage
        cls.addMethod("expressionWithFormat:", types: "@24@0:8@16",
                      implementation: variadicEntry(perry_imp_expressionWithFormat), isClassMethod: true)
    }

    @ObjCClassMethod("expressionWithFormat:argumentArray:")
    static func expression(format: String, argumentArray: ObjCObject?) -> ObjCObject {
        ObjCObject(Predicates.parseExpression(format, .array(argumentArray.map { Arrays.elements($0.objcObject) } ?? [])))
    }

    @ObjCClassMethod("expressionWithFormat:arguments:", types: "@32@0:8@16*24")
    static func expression(format: String, arguments: UnsafeRawPointer?) -> ObjCObject {
        guard let arguments else { return ObjCObject(Predicates.parseExpression(format, .array([]))) }
        return ObjCObject(Predicates.parseExpression(format, .variadic(DarwinArguments(arguments))))
    }

    @ObjCClassMethod("expressionForKeyPath:")
    static func keyPath(_ path: String) -> ObjCObject { ObjCObject(Predicates.expression(.keyPath(path))) }

    @ObjCClassMethod("expressionForConstantValue:")
    static func constant(_ value: ObjCObject?) -> ObjCObject { ObjCObject(Predicates.expression(.constant(value))) }

    @ObjCClassMethod("expressionForFunction:arguments:")
    static func function(_ name: String, arguments: ObjCObject?) -> ObjCObject {
        let nodes = (arguments.map { Arrays.elements($0.objcObject) } ?? []).map(Predicates.expressionNode)
        return ObjCObject(Predicates.expression(.function(name, nodes)))
    }

    /// A function on a target, "sum:" of an operand: the target is not kept; a named function
    /// has the evaluated object for its operand.
    @ObjCClassMethod("expressionForFunction:selectorName:arguments:")
    static func function(_ target: ObjCObject?, selectorName: String, arguments: ObjCObject?) -> ObjCObject {
        let nodes = (arguments.map { Arrays.elements($0.objcObject) } ?? []).map(Predicates.expressionNode)
        let operand = target.map { Predicates.expressionNode($0.objcObject) } ?? .evaluatedObject
        return ObjCObject(Predicates.expression(.method(operand, selectorName, nodes)))
    }

    @ObjCMethod("operand")
    func operand() -> ObjCObject? {
        Predicates.trace(".operand of \(PredicateFormat.expression(node))")
        if case .method(let operand, _, _) = node { return ObjCObject(Predicates.expression(operand)) }
        guard case .function = node else { return nil }
        return ObjCObject(Predicates.expression(.evaluatedObject))
    }

    @ObjCMethod("function")
    func function() -> String? {
        Predicates.trace(".function of \(PredicateFormat.expression(node))")
        if case .function(let name, _) = node { return name }
        if case .method(_, let name, _) = node { return name }
        return nil
    }

    @ObjCMethod("arguments")
    func arguments() -> ObjCObject? {
        Predicates.trace(".arguments of \(PredicateFormat.expression(node))")
        if case .block(_, let arguments) = node { return ObjCObject(Arrays.autoreleased(arguments.map(Predicates.expression))) }
        if case .method(_, _, let arguments) = node { return ObjCObject(Arrays.autoreleased(arguments.map(Predicates.expression))) }
        guard case .function(_, let arguments) = node else { return nil }
        return ObjCObject(Arrays.autoreleased(arguments.map(Predicates.expression)))
    }

    @ObjCClassMethod("expressionForEvaluatedObject")
    static func evaluatedObject() -> ObjCObject { ObjCObject(Predicates.expression(.evaluatedObject)) }

    /// ANYKEY, for Spotlight's queries: Darwin raises when one is evaluated
    /// in memory; here its value is nil.
    @ObjCClassMethod("expressionForAnyKey")
    static func anyKey() -> ObjCObject { ObjCObject(Predicates.expression(.anyKey)) }

    /// The block is copied; it gets the evaluated object, the arguments'
    /// values (as Darwin passes them, not the expressions) and the context.
    @ObjCClassMethod("expressionForBlock:arguments:")
    static func block(_ block: ObjCObject?, arguments: ObjCObject?) -> ObjCObject? {
        guard let reference = BlockReference(block?.objcObject) else { return nil }
        let nodes = (arguments.map { Arrays.elements($0.objcObject) } ?? []).map(Predicates.expressionNode)
        return ObjCObject(Predicates.expression(.block(reference, nodes)))
    }

    /// The members of either collection, as a mutable set when evaluated.
    @ObjCClassMethod("expressionForUnionSet:with:")
    static func union(_ left: ObjCObject, with right: ObjCObject) -> ObjCObject { setOperation(5, left, right) }

    /// The left collection's members the right one has.
    @ObjCClassMethod("expressionForIntersectSet:with:")
    static func intersect(_ left: ObjCObject, with right: ObjCObject) -> ObjCObject { setOperation(6, left, right) }

    /// The left collection's members the right one lacks.
    @ObjCClassMethod("expressionForMinusSet:with:")
    static func minus(_ left: ObjCObject, with right: ObjCObject) -> ObjCObject { setOperation(7, left, right) }

    private static func setOperation(_ type: UInt, _ left: ObjCObject, _ right: ObjCObject) -> ObjCObject {
        ObjCObject(Predicates.expression(.setOperation(type, Predicates.expressionNode(left.objcObject),
                                                       Predicates.expressionNode(right.objcObject))))
    }

    /// SUBQUERY(collection, $variable, predicate): the members the predicate
    /// holds for with the variable bound to each.
    @ObjCClassMethod("expressionForSubquery:usingIteratorVariable:predicate:")
    static func subquery(_ collection: ObjCObject, variable: String, predicate: ObjCObject) -> ObjCObject {
        ObjCObject(Predicates.expression(.subquery(Predicates.expressionNode(collection.objcObject), variable,
                                                   Predicates.node(predicate.objcObject))))
    }

    /// An expression of a type with nothing more to it: the evaluated
    /// object's and ANYKEY's are whole; any other has no value here, where
    /// Darwin raises when it is asked for one.
    @ObjCMethod("initWithExpressionType:")
    func initialize(type: UInt) -> Self {
        let made: ExpressionNode
        switch type {
        case 1: made = .evaluatedObject
        case 15: made = .anyKey
        default: made = .placeholder(type)
        }
        Storage.set(objcObject, ExpressionStorage(made))
        return self
    }

    /// For a securely decoded expression, which Darwin keeps from
    /// evaluating until this is sent; any expression evaluates here.
    @ObjCMethod("allowEvaluation") func allowEvaluation() {}

    /// A set expression's sides; nil for other expressions, where Darwin raises.
    @ObjCMethod("leftExpression")
    func leftExpression() -> ObjCObject? {
        guard case .setOperation(_, let left, _) = node else { return nil }
        return ObjCObject(Predicates.expression(left))
    }

    @ObjCMethod("rightExpression")
    func rightExpression() -> ObjCObject? {
        guard case .setOperation(_, _, let right) = node else { return nil }
        return ObjCObject(Predicates.expression(right))
    }

    /// A block expression's block.
    @ObjCMethod("expressionBlock")
    func expressionBlock() -> UnsafeMutableRawPointer? {
        guard case .block(let reference, _) = node else { return nil }
        return reference.block
    }

    @ObjCClassMethod("expressionForAggregate:")
    static func aggregate(_ expressions: ObjCObject?) -> ObjCObject {
        let nodes = (expressions.map { Arrays.elements($0.objcObject) } ?? []).map(Predicates.expressionNode)
        return ObjCObject(Predicates.expression(.aggregate(nodes)))
    }

    @ObjCMethod("dealloc")
    func dealloc() {
        Storage.set(objcObject, nil)
        ObjC.superDealloc(objcObject, from: Predicates.expressionClass)
    }

    @ObjCMethod("expressionType") func expressionType() -> UInt { Predicates.trace(".expressionType of \(PredicateFormat.expression(node)) = \(node.type)"); return node.type }

    @ObjCMethod("keyPath")
    func keyPath() -> String? {
        if case .keyPath(let path) = node { return path }
        return nil
    }

    @ObjCClassMethod("expressionForConditional:trueExpression:falseExpression:")
    static func conditional(_ predicate: ObjCObject, trueExpression: ObjCObject, falseExpression: ObjCObject) -> ObjCObject {
        ObjCObject(Predicates.expression(.conditional(Predicates.node(predicate.objcObject),
                                                     Predicates.expressionNode(trueExpression.objcObject),
                                                     Predicates.expressionNode(falseExpression.objcObject))))
    }

    /// A conditional's or a subquery's predicate.
    @ObjCMethod("predicate")
    func conditionalPredicate() -> ObjCObject? {
        if case .subquery(_, _, let predicate) = node { return ObjCObject(Predicates.object(predicate)) }
        guard case .conditional(let predicate, _, _) = node else { return nil }
        return ObjCObject(Predicates.object(predicate))
    }

    @ObjCMethod("trueExpression")
    func trueExpression() -> ObjCObject? {
        guard case .conditional(_, let whenTrue, _) = node else { return nil }
        return ObjCObject(Predicates.expression(whenTrue))
    }

    @ObjCMethod("falseExpression")
    func falseExpression() -> ObjCObject? {
        guard case .conditional(_, _, let whenFalse) = node else { return nil }
        return ObjCObject(Predicates.expression(whenFalse))
    }

    @ObjCClassMethod("expressionForVariable:")
    static func variable(_ name: String) -> ObjCObject { ObjCObject(Predicates.expression(.variable(name))) }

    /// A variable's name, or a subquery's iterator variable.
    @ObjCMethod("variable")
    func variable() -> String? {
        if case .variable(let name) = node { return name }
        if case .subquery(_, let name, _) = node { return name }
        return nil
    }

    @ObjCMethod("constantValue")
    func constantValue() -> ObjCObject? {
        Predicates.trace(".constantValue of \(PredicateFormat.expression(node))")
        if case .constant(let value) = node { return value }
        // An aggregate's value is its expressions, as Darwin answers: Mapbox reads
        // mgl_coalesce's arguments so.
        if case .aggregate(let elements) = node { return ObjCObject(Arrays.autoreleased(elements.map(Predicates.expression))) }
        return nil
    }

    /// An aggregate's expressions; a subquery's collection expression.
    @ObjCMethod("collection")
    func collection() -> ObjCObject? {
        Predicates.trace(".collection of \(PredicateFormat.expression(node))")
        if case .subquery(let collection, _, _) = node { return ObjCObject(Predicates.expression(collection)) }
        guard case .aggregate(let elements) = node else { return nil }
        return ObjCObject(Arrays.autoreleased(elements.map(Predicates.expression)))
    }

    @ObjCMethod("expressionValueWithObject:context:")
    func value(with object: ObjCObject?, context: ObjCObject?) -> ObjCObject? {
        let saved = PredicateEvaluation.context
        PredicateEvaluation.context = context?.objcObject
        defer { PredicateEvaluation.context = saved }
        return PredicateEvaluation.value(node, object?.objcObject).map(ObjCObject.init)
    }

    @ObjCMethod("description") func description() -> String { PredicateFormat.expression(node) }
    @ObjCMethod("copyWithZone:") func copy(zone: UnsafeMutableRawPointer?) -> NSExpression { self }

    /// Expressions that read the same are equal, as two predicates are.
    @ObjCMethod("isEqual:")
    func isEqual(_ other: ObjCObject?) -> Bool {
        guard let other else { return false }
        return other.objcObject == objcObject
            || (other.is(NSExpression.self) && Strings.value(of: ObjC.send(other.objcObject, ObjC.selector("description"))) == description())
    }

    @ObjCMethod("hash") func hash() -> UInt { Strings.hash(description()) }

    @ObjCClassMethod("supportsSecureCoding") static func supportsSecureCoding() -> Bool { true }

    /// Archived as its format, under a key of Perry's own, and parsed
    /// again: not the fields Darwin archives an expression as.
    @ObjCMethod("encodeWithCoder:")
    func encode(coder: UnsafeMutableRawPointer?) {
        _ = ObjC.send(coder, ObjC.selector("encodeObject:forKey:"), Strings.autoreleased(description()), Strings.autoreleased("PerryFormat"))
    }

    @ObjCMethod("initWithCoder:")
    func initialize(coder: UnsafeMutableRawPointer?) -> Self {
        typealias Decode = @convention(c) (id?, SEL, id?, id?) -> id?
        let string = "NSString".withCString { ObjC.getClass($0) }.map { UnsafeMutableRawPointer($0) }
        let format = unsafeBitCast(ObjC.msgSend, to: Decode.self)(coder, ObjC.selector("decodeObjectOfClass:forKey:"), string, Strings.autoreleased("PerryFormat"))
        var parser = PredicateParser(format.map { String(objCArgument: $0) } ?? "", arguments: .array([]))
        Storage.set(objcObject, ExpressionStorage(parser.parseStandaloneExpression()))
        return self
    }
}

// MARK: - Validation

/// allowEvaluationWithValidator:error:'s walk, in Darwin's order: a
/// predicate, then a comparison's operator and expressions or a compound's
/// subpredicates; an expression, then what it is made of, a key path's
/// operand (the evaluated object) and each key with the keys before it as
/// its scope. A visit that answers NO with an error ends the walk.
struct PredicateValidation {
    let validator: id
    var error: id?

    init(validator: id) { self.validator = validator }

    private func responds(_ selector: SEL) -> Bool {
        ObjC.sendBool(validator, ObjC.selector("respondsToSelector:"), UnsafeMutableRawPointer(mutating: selector))
    }

    /// Whether the walk goes on after a visit's answer.
    private mutating func goesOn(_ answer: Bool, _ found: id?) -> Bool {
        if answer || found == nil { return true }
        error = found
        return false
    }

    private mutating func visit(object: id, _ name: String) -> Bool {
        let selector = ObjC.selector(name)
        guard responds(selector) else { return true }
        var found: id?
        typealias Visit = @convention(c) (id, SEL, id?, UnsafeMutablePointer<id?>?) -> Bool
        let answer = unsafeBitCast(ObjC.msgSend, to: Visit.self)(validator, selector, object, &found)
        return goesOn(answer, found)
    }

    mutating func visit(_ node: PredicateNode) -> Bool {
        guard visit(object: Predicates.object(node), "visitPredicate:error:") else { return false }
        switch node {
        case .truth, .block:
            return true
        case .compound(_, let parts):
            for part in parts { if !visit(part) { return false } }
            return true
        case .comparison(let c):
            let selector = ObjC.selector("visitOperatorType:error:")
            if responds(selector) {
                var found: id?
                typealias Visit = @convention(c) (id, SEL, UInt, UnsafeMutablePointer<id?>?) -> Bool
                let answer = unsafeBitCast(ObjC.msgSend, to: Visit.self)(validator, selector, c.operation, &found)
                guard goesOn(answer, found) else { return false }
            }
            guard visit(c.left) else { return false }
            return visit(c.right)
        }
    }

    mutating func visit(_ node: ExpressionNode) -> Bool {
        let object = Predicates.expression(node)
        guard visit(object: object, "visitExpression:error:") else { return false }
        switch node {
        case .keyPath(let path):
            guard visit(.evaluatedObject) else { return false }
            let selector = ObjC.selector("visitExpressionKeyPath:scope:key:error:")
            guard responds(selector) else { return true }
            let keys = path.split(separator: ".").map(String.init)
            typealias Visit = @convention(c) (id, SEL, id?, id?, id?, UnsafeMutablePointer<id?>?) -> Bool
            for (index, key) in keys.enumerated() {
                var found: id?
                let scope = Strings.autoreleased(keys.prefix(index).joined(separator: "."))
                let answer = unsafeBitCast(ObjC.msgSend, to: Visit.self)(validator, selector, object, scope, Strings.autoreleased(key), &found)
                guard goesOn(answer, found) else { return false }
            }
            return true
        case .constant, .evaluatedObject, .variable, .anyKey, .placeholder, .symbolic:
            return true
        case .aggregate(let members), .function(_, let members), .block(_, let members):
            for member in members { if !visit(member) { return false } }
            return true
        case .method(let operand, _, let arguments):
            guard visit(operand) else { return false }
            for argument in arguments { if !visit(argument) { return false } }
            return true
        case .subquery(let collection, let variable, let predicate):
            guard visit(collection), visit(.variable(variable)) else { return false }
            return visit(predicate)
        case .conditional(let predicate, let whenTrue, let whenFalse):
            guard visit(predicate), visit(whenTrue) else { return false }
            return visit(whenFalse)
        case .setOperation(_, let left, let right):
            guard visit(left) else { return false }
            return visit(right)
        }
    }
}

// MARK: - Variadic methods

@c
public func perry_foundation_predicateWithFormat(_ cls: id?, _ cmd: SEL?, _ format: id?,
                                                 _ arguments: UnsafeRawPointer?) -> id? {
    guard let arguments else { return nil }
    return Predicates.parse(Strings.value(of: format) ?? "", .variadic(DarwinArguments(arguments)))
}

@c
public func perry_foundation_expressionWithFormat(_ cls: id?, _ cmd: SEL?, _ format: id?,
                                                  _ arguments: UnsafeRawPointer?) -> id? {
    guard let arguments else { return nil }
    return Predicates.parseExpression(Strings.value(of: format) ?? "", .variadic(DarwinArguments(arguments)))
}

/// Filtering collections with predicates.
@ObjCCategory("PredicateFiltering")
extension NSArray {
    @ObjCMethod("filteredArrayUsingPredicate:")
    func filtered(using predicate: NSPredicate) -> ObjCObject {
        ObjCObject(Arrays.autoreleased(Arrays.elements(objcObject).filter { predicate.evaluate(with: ObjCObject($0)) }))
    }

    /// For NSMutableArray: keeps the elements the predicate accepts.
    @ObjCMethod("filterUsingPredicate:")
    func filter(using predicate: NSPredicate) {
        let kept = Arrays.elements(objcObject).filter { predicate.evaluate(with: ObjCObject($0)) }
        // The array may hold the only reference: keep the elements across the removal.
        for element in kept { ObjC.retain(element) }
        defer { for element in kept { ObjC.release(element) } }
        _ = ObjC.send(objcObject, ObjC.selector("removeAllObjects"))
        for element in kept { _ = ObjC.send(objcObject, ObjC.selector("addObject:"), element) }
    }
}

@ObjCCategory("SetPredicateFiltering")
extension NSSet {
    @ObjCMethod("filteredSetUsingPredicate:")
    func filtered(using predicate: NSPredicate) -> ObjCObject {
        ObjCObject(Sets.autoreleased(Sets.elements(objcObject).filter { predicate.evaluate(with: ObjCObject($0)) }))
    }
}

/// Substitution variables replaced by their values.
enum Substitution {
    static func predicate(_ node: PredicateNode, _ variables: id?, shadowed: Set<String>) -> PredicateNode {
        switch node {
        case .truth, .block: return node
        case .comparison(var comparison):
            comparison.left = expression(comparison.left, variables, shadowed: shadowed)
            comparison.right = expression(comparison.right, variables, shadowed: shadowed)
            return .comparison(comparison)
        case .compound(let type, let subpredicates):
            return .compound(type, subpredicates.map { predicate($0, variables, shadowed: shadowed) })
        }
    }

    static func expression(_ node: ExpressionNode, _ variables: id?, shadowed: Set<String>) -> ExpressionNode {
        switch node {
        case .keyPath, .constant, .evaluatedObject, .anyKey, .placeholder, .symbolic: return node
        case .setOperation(let type, let left, let right):
            return .setOperation(type, expression(left, variables, shadowed: shadowed), expression(right, variables, shadowed: shadowed))
        case .block(let reference, let arguments):
            return .block(reference, arguments.map { expression($0, variables, shadowed: shadowed) })
        case .variable(let name):
            guard !shadowed.contains(name), let variables else { return node }
            let key = Strings.make(name)
            defer { ObjC.release(key) }
            guard let value = Dictionaries.value(variables, for: key) else { return node }
            return .constant(ObjCObject(value))
        case .aggregate(let members): return .aggregate(members.map { expression($0, variables, shadowed: shadowed) })
        case .function(let name, let arguments):
            return .function(name, arguments.map { expression($0, variables, shadowed: shadowed) })
        case .subquery(let collection, let variable, let inner):
            return .subquery(expression(collection, variables, shadowed: shadowed), variable,
                             predicate(inner, variables, shadowed: shadowed.union([variable])))
        case .conditional(let condition, let then, let otherwise):
            return .conditional(predicate(condition, variables, shadowed: shadowed), expression(then, variables, shadowed: shadowed),
                                expression(otherwise, variables, shadowed: shadowed))
        case .method(let target, let name, let arguments):
            return .method(expression(target, variables, shadowed: shadowed), name,
                           arguments.map { expression($0, variables, shadowed: shadowed) })
        }
    }
}

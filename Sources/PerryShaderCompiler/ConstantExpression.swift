// The value of an integer expression over a source's constants, for the
// attributes whose index is one: [[color(remap_0)]], where
// `constant const uint remap_0 = (remap_mask >> 0) & 0xF;`, or
// [[color(remap[0])]], where `constexpr constant uint remap[] = {0, 1};`.

struct ConstantExpression {
    typealias Token = SourceRewriter.Token

    private let tokens: [Token], constants: [String: [Token]], depth: Int
    private var at = 0

    /// nil where it isn't such an expression.
    static func value(of tokens: [Token], with constants: [String: [Token]], depth: Int = 0) -> Int? {
        guard depth < 16 else { return nil }
        var expression = ConstantExpression(tokens: tokens, constants: constants, depth: depth)
        guard let value = expression.conditional(), expression.at == tokens.count else { return nil }
        return value
    }

    private init(tokens: [Token], constants: [String: [Token]], depth: Int) {
        self.tokens = tokens
        self.constants = constants
        self.depth = depth
    }

    /// Operators from the loosest. The tokenizer keeps && whole and no other.
    private static let operators = [["||"], ["&&"], ["|"], ["^"], ["&"], ["==", "!="], ["<=", ">=", "<", ">"], ["<<", ">>"], ["+", "-"], ["*", "/", "%"]]

    private func text(_ offset: Int = 0) -> String? { at + offset < tokens.count ? tokens[at + offset].text : nil }

    private mutating func take(_ symbol: String) -> Bool {
        guard at < tokens.count else { return false }
        if tokens[at].text == symbol { at += 1; return true }
        let marks = symbol.map(String.init)
        guard marks.count == 2, text() == marks[0], text(1) == marks[1], tokens[at + 1].space.isEmpty else { return false }
        at += 2
        return true
    }

    private mutating func conditional() -> Int? {
        guard let condition = binary(0) else { return nil }
        guard take("?") else { return condition }
        guard let yes = conditional(), take(":"), let no = conditional() else { return nil }
        return condition != 0 ? yes : no
    }

    private mutating func binary(_ level: Int) -> Int? {
        guard level < Self.operators.count else { return unary() }
        guard var left = binary(level + 1) else { return nil }
        while let symbol = operatorHere(level) {
            guard let right = binary(level + 1), let value = Self.apply(symbol, left, right) else { return nil }
            left = value
        }
        return left
    }

    private mutating func operatorHere(_ level: Int) -> String? {
        // | and < are also the starts of || and <<, which bind otherwise.
        if let first = text(), first == text(1), ["|", "<", ">"].contains(first), tokens[at + 1].space.isEmpty,
           !Self.operators[level].contains(first + first) { return nil }
        return Self.operators[level].first { take($0) }
    }

    private static func apply(_ symbol: String, _ a: Int, _ b: Int) -> Int? {
        switch symbol {
        case "||": a != 0 || b != 0 ? 1 : 0
        case "&&": a != 0 && b != 0 ? 1 : 0
        case "|": a | b
        case "^": a ^ b
        case "&": a & b
        case "==": a == b ? 1 : 0
        case "!=": a != b ? 1 : 0
        case "<=": a <= b ? 1 : 0
        case ">=": a >= b ? 1 : 0
        case "<": a < b ? 1 : 0
        case ">": a > b ? 1 : 0
        case "<<": (0..<64).contains(b) ? a << b : nil
        case ">>": (0..<64).contains(b) ? a >> b : nil
        case "+": a &+ b
        case "-": a &- b
        case "*": a &* b
        case "/": b == 0 ? nil : a / b
        case "%": b == 0 ? nil : a % b
        default: nil
        }
    }

    private mutating func unary() -> Int? {
        if take("-") { return unary().map { 0 &- $0 } }
        if take("+") { return unary() }
        if take("!") { return unary().map { $0 == 0 ? 1 : 0 } }
        if take("~") { return unary().map { ~$0 } }
        if take("(") {
            guard let value = conditional(), take(")") else { return nil }
            return value
        }
        guard at < tokens.count else { return nil }
        let token = tokens[at]
        at += 1
        switch token.kind {
        case .number:
            var digits = token.text.lowercased()
            while let last = digits.last, last == "u" || last == "l" { digits.removeLast() }
            return digits.hasPrefix("0x") ? Int(digits.dropFirst(2), radix: 16) : Int(digits)
        case .word:
            if token.text == "true" { return 1 }
            if token.text == "false" { return 0 }
            // A conversion: uint(x).
            if text() == "(", MetalHeader.scalars.contains(token.text) || token.text.hasSuffix("_t") { return unary() }
            guard var value = constants[token.text] else { return nil }
            if value.first?.text == "{" {
                guard take("["), let index = conditional(), take("]"), let element = Self.element(index, of: value) else { return nil }
                value = element
            }
            return Self.value(of: value, with: constants, depth: depth + 1)
        default:
            return nil
        }
    }

    /// The element of `{a, b, …}` at an index.
    private static func element(_ index: Int, of list: [Token]) -> [Token]? {
        guard list.last?.text == "}" else { return nil }
        var elements: [[Token]] = [[]], depth = 0
        for token in list.dropFirst().dropLast() {
            if ["(", "[", "{"].contains(token.text) { depth += 1 } else if [")", "]", "}"].contains(token.text) { depth -= 1 }
            if depth == 0, token.text == "," { elements.append([]) } else { elements[elements.count - 1].append(token) }
        }
        return elements.indices.contains(index) && !elements[index].isEmpty ? elements[index] : nil
    }
}

// Compares a replacement framework with the SDK declarations for one target.
import Foundation

/// A TAPI target, derived from the compiler's deployment triple.
public struct ExportTarget: Equatable, Sendable {
    public let architecture: String
    public let platform: String

    public init(triple: String) throws {
        let components = triple.split(separator: "-")
        guard components.count >= 3 else { throw ScanError("invalid target: \(triple)") }
        architecture = String(components[0])
        let system = components[2].prefix { !$0.isNumber }
        switch (system, components.last) {
        case ("ios", "macabi"): platform = "maccatalyst"
        case ("ios", "simulator"): platform = "ios-simulator"
        case ("macos", _), ("macosx", _): platform = "macos"
        case ("ios", _): platform = "ios"
        default: throw ScanError("unsupported coverage target: \(triple)")
        }
    }

    private func supportsPlatform(_ target: String) -> Bool {
        target.hasSuffix("-" + platform) || !target.contains("-")
    }

    private func targetArchitecture(_ target: String) -> String {
        if supportsPlatform(target), target.contains("-") {
            return String(target.dropLast(platform.count + 1))
        }
        return target
    }

    /// Selects exact architecture exports first. The modern macOS SDK uses
    /// arm64e TAPI sections for arm64 as well, so accept those if no arm64
    /// section is available for this platform.
    public func sections(in library: Library) -> [ExportSection] {
        let matching = library.exports.filter { section in
            section.targets.isEmpty || section.targets.contains { supportsPlatform($0) }
        }
        let exact = matching.filter { section in
            section.targets.contains { supportsPlatform($0) && targetArchitecture($0) == architecture }
        }
        if architecture == "arm64", exact.isEmpty {
            return matching.filter { section in
                section.targets.contains { supportsPlatform($0) && targetArchitecture($0) == "arm64e" }
            }
        }
        return exact + matching.filter { $0.targets.isEmpty && !exact.contains($0) }
    }

    /// The Mach-O symbol names reachable on this target.
    public func names(in libraries: [Library]) -> Set<String> {
        var names: Set<String> = []
        for library in libraries {
            for section in sections(in: library) {
                for kind in ExportKind.allCases {
                    for name in section[kind] {
                        switch kind {
                        case .objcClass:
                            names.insert("_OBJC_CLASS_$_" + name)
                            names.insert("_OBJC_METACLASS_$_" + name)
                        case .objcIvar: names.insert("_OBJC_IVAR_$_" + name)
                        case .objcEHType: names.insert("_OBJC_EHTYPE_$_" + name)
                        default: names.insert(name)
                        }
                    }
                }
            }
        }
        return names
    }
}

/// One documented declaration whose ABI differs in the replacement.
public struct DeclarationMismatch: Codable, Equatable, Sendable {
    public var usr: String
    public var name: String
    public var differences: [String]
}

/// Coverage of a replacement on a single SDK target. Deferred symbols are
/// reference exports for which this manifest supplies no documented declaration.
public struct CoverageReport: Codable, Equatable, Sendable {
    public var framework: String
    public var target: String
    public var expectedDeclarations: Int
    public var missingDeclarations: [String]
    public var mismatchedDeclarations: [DeclarationMismatch]
    public var documentedExports: [String]
    public var missingDocumentedExports: [String]
    public var otherReferenceExports: [String]
    public var referenceSkippedHeaders: [String]
    public var candidateSkippedHeaders: [String]
    public var missingSwiftDeclarations: [String]

    /// A skipped header makes the report incomplete even when the observed
    /// declarations match. The same applies to unavailable Swift inventory.
    public var complete: Bool {
        missingDeclarations.isEmpty && mismatchedDeclarations.isEmpty
            && missingDocumentedExports.isEmpty && referenceSkippedHeaders.isEmpty
            && candidateSkippedHeaders.isEmpty && missingSwiftDeclarations.isEmpty
    }

    public init(reference: FrameworkManifest, candidate: FrameworkManifest,
                actualSymbols: Set<String>) throws {
        guard reference.framework == candidate.framework, reference.target == candidate.target else {
            throw ScanError("reference and candidate must name the same framework and target")
        }
        let target = try ExportTarget(triple: reference.target)
        framework = reference.framework
        self.target = reference.target

        func available(_ availability: [Availability]?) -> Bool {
            !(availability ?? []).contains {
                ($0.domain.lowercased() == target.platform || $0.domain.lowercased() == "ios" && target.platform == "ios-simulator")
                    && $0.unavailable == true
            }
        }

        let expected = reference.declarations.filter { available($0.availability) }
        let actual = Dictionary(candidate.declarations.map { ($0.usr, $0) }, uniquingKeysWith: { first, _ in first })
        // Clang includes the file name (and for macros the source offset) in
        // USRs for typedefs and macros outside a system header. Compare these
        // global declarations by their public name, kind and header instead
        // when their compiler-generated identifiers differ.
        let headerDeclarations = Dictionary(grouping: candidate.declarations.filter {
            $0.kind == "typealias" || $0.kind == "macro"
        }, by: Self.headerDeclarationKey)
        func replacement(for declaration: Declaration) -> Declaration? {
            if let exact = actual[declaration.usr] { return exact }
            guard declaration.kind == "typealias" || declaration.kind == "macro",
                  let matches = headerDeclarations[Self.headerDeclarationKey(declaration)],
                  matches.count == 1 else { return nil }
            return matches[0]
        }
        expectedDeclarations = expected.count
        missingDeclarations = expected.filter { replacement(for: $0) == nil }.map(Self.label).sorted()
        mismatchedDeclarations = expected.compactMap { declaration in
            guard let replacement = replacement(for: declaration) else { return nil }
            let differences = Self.differences(declaration, replacement)
            return differences.isEmpty ? nil : DeclarationMismatch(usr: declaration.usr, name: Self.label(declaration), differences: differences)
        }.sorted { $0.usr < $1.usr }

        let swiftExpected = reference.swiftDeclarations.filter { available($0.availability) }
        let swiftActual = Dictionary(candidate.swiftDeclarations.map { ($0.usr, $0) }, uniquingKeysWith: { first, _ in first })
        missingSwiftDeclarations = swiftExpected.filter {
            guard let found = swiftActual[$0.usr] else { return true }
            return Self.normalized($0.declaration) != Self.normalized(found.declaration)
        }.map(\.path).sorted()

        let exports = target.names(in: reference.libraries)
        let declarationSymbols = expected.reduce(into: Set<String>()) { symbols, declaration in
            switch declaration.kind {
            case "class":
                symbols.insert("_OBJC_CLASS_$_" + declaration.name)
                symbols.insert("_OBJC_METACLASS_$_" + declaration.name)
                symbols.insert("_OBJC_EHTYPE_$_" + declaration.name)
            case "protocol": symbols.insert("_OBJC_PROTOCOL_$_" + declaration.name)
            case "ivar":
                if let owner = declaration.container { symbols.insert("_OBJC_IVAR_$_" + owner + "." + declaration.name) }
            case "func", "var": symbols.insert("_" + declaration.name)
            default: break
            }
        }

        // Swift USRs already carry the mangled declaration's identity.
        // Swift property/type accessors use a small set of known ABI suffixes.
        var swiftSymbols: Set<String> = []
        for declaration in swiftExpected where declaration.usr.hasPrefix("s:") {
            let symbol = "_$s" + declaration.usr.dropFirst(2)
            swiftSymbols.insert(symbol)
            if ["property", "var", "type.property", "subscript"].contains(declaration.kind) {
                for suffix in ["g", "s", "M", "p"] { swiftSymbols.insert(symbol + suffix) }
            }
            if ["class", "struct", "enum", "protocol"].contains(declaration.kind) {
                for suffix in ["Ma", "Mn", "N", "Mp", "Mc"] { swiftSymbols.insert(symbol + suffix) }
            }
        }

        let documented = exports.intersection(declarationSymbols.union(swiftSymbols))
        documentedExports = documented.sorted()
        missingDocumentedExports = documented.subtracting(actualSymbols).sorted()
        otherReferenceExports = exports.subtracting(documented).sorted()
        referenceSkippedHeaders = reference.skippedHeaders.sorted()
        candidateSkippedHeaders = candidate.skippedHeaders.sorted()
    }

    private static func headerDeclarationKey(_ declaration: Declaration) -> String {
        [URL(fileURLWithPath: declaration.header).lastPathComponent, declaration.kind, declaration.name].joined(separator: "\u{1F}")
    }

    private static func label(_ declaration: Declaration) -> String {
        [declaration.container, declaration.name].compactMap { $0 }.joined(separator: ".")
            + " (" + declaration.kind + ")"
    }

    private static func normalized(_ value: String) -> String {
        value.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static func differences(_ expected: Declaration, _ actual: Declaration) -> [String] {
        var values: [String] = []
        if expected.kind != actual.kind { values.append("kind") }
        if expected.availability != actual.availability { values.append("availability") }
        if expected.protocolRequirement != actual.protocolRequirement { values.append("protocol requirement") }
        if expected.superclass != actual.superclass { values.append("superclass") }
        if Set(expected.protocols ?? []) != Set(actual.protocols ?? []) { values.append("protocols") }
        if expected.returns.map(normalized) != actual.returns.map(normalized) { values.append("return type") }
        if expected.parameters?.map({ normalized($0.type) }) != actual.parameters?.map({ normalized($0.type) }) {
            values.append("parameter types")
        }
        if expected.getter != actual.getter || expected.setter != actual.setter { values.append("accessors") }
        if Set(expected.attributes ?? []) != Set(actual.attributes ?? []) { values.append("attributes") }
        // For declarations without structured type fields, compare the
        // declaration itself, preserving enum values, types and field names.
        if ["property", "type.property", "ivar", "var", "enum", "enum.case", "struct", "union", "typealias", "macro"].contains(expected.kind),
           normalized(expected.declaration) != normalized(actual.declaration) {
            values.append("declaration")
        }
        return values
    }
}

#if os(Android)

// The property values the managers read from BlueZ's objects, as Android has them: D-Bus's, without
// D-Bus. The cases are the ones the provider uses; the names are those of the D-Bus ones it reads
// on Linux, so one provider serves both.

enum PropertyValue: Equatable, Sendable {
    case boolean(Bool)
    case integer(Int)
    case string(String)
    case data([UInt8])
    case strings([String])
    case dictionary([Entry])

    struct Entry: Equatable, Sendable {
        let key: PropertyValue
        let value: PropertyValue
    }

    static func int16(_ value: Int16) -> PropertyValue { .integer(Int(value)) }
    static func uint16(_ value: UInt16) -> PropertyValue { .integer(Int(value)) }
    static func byteArray(_ bytes: [UInt8]) -> PropertyValue { .data(bytes) }

    /// A call's options, as BlueZ's a{sv}.
    static func options(_ entries: [String: PropertyValue] = [:]) -> PropertyValue {
        .dictionary(entries.sorted { $0.key < $1.key }.map { Entry(key: .string($0.key), value: $0.value) })
    }

    var stringValue: String? { if case .string(let value) = self { value } else { nil } }
    /// An object's path is its text.
    var pathValue: String? { stringValue }
    var boolValue: Bool? { if case .boolean(let value) = self { value } else { nil } }
    var intValue: Int? { if case .integer(let value) = self { value } else { nil } }
    var bytes: [UInt8]? { if case .data(let value) = self { value } else { nil } }
    var stringArray: [String] { if case .strings(let value) = self { value } else { [] } }
}

typealias DBusValue = PropertyValue

#endif

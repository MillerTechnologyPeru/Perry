import Foundation

extension AttributedString {
    /// The horizontal alignment stored by CoreText in attributed text.
    public enum TextAlignment: Codable, Hashable, CaseIterable, Sendable {
        case left
        case center
        case right
    }
}

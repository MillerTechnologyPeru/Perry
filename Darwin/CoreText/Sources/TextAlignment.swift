import Foundation

extension AttributedString {
    /// The horizontal alignment stored by CoreText in attributed text.
    public enum TextAlignment: Equatable, Sendable {
        case left
        case center
        case right
    }
}

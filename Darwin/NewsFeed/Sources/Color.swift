import UIKit

extension UIColor {
    /// Initializes a color from RGB or RGBA hexadecimal components.
    public convenience init(hex: String) {
        var digits = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if digits.hasPrefix("#") {
            digits.removeFirst()
        } else if digits.hasPrefix("0x") || digits.hasPrefix("0X") {
            digits.removeFirst(2)
        }
        if digits.count == 3 || digits.count == 4 {
            digits = digits.map { String(repeating: String($0), count: 2) }.joined()
        }
        if digits.count == 6 {
            digits += "FF"
        }
        guard digits.count == 8, let rgba = UInt32(digits, radix: 16) else {
            self.init(white: 0, alpha: 0)
            return
        }
        self.init(
            red: CGFloat((rgba >> 24) & 0xFF) / 255,
            green: CGFloat((rgba >> 16) & 0xFF) / 255,
            blue: CGFloat((rgba >> 8) & 0xFF) / 255,
            alpha: CGFloat(rgba & 0xFF) / 255
        )
    }
}

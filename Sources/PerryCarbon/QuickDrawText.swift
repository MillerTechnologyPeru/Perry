import Graphite2D
import GraphiteCore
import GraphiteText

// QuickDraw's text in the current port, over GraphiteText: DrawString, DrawText
// and DrawChar at the pen, and their measures. Every font family draws in
// Graphite's built-in system font, which has printable ASCII and draws other
// characters as "?". Bytes are MacRoman.

private let fonts = FontRegistry()

/// `port` with the current port's text settings and pen.
private func takingText(_ port: Graphite2D.Port) -> Graphite2D.Port {
    let record = carbon_current_port().pointee
    port.text = TextSettings(font: record.textFont, face: UInt8(truncatingIfNeeded: record.textFace),
                             size: record.textSize, mode: TransferMode(rawValue: record.textMode))
    port.pen.location = GraphiteCore.Point(v: record.pen.v, h: record.pen.h)
    return port
}

/// A port to measure with.
private func measure() -> Graphite2D.Port {
    takingText(Graphite2D.Port(portRect: .zero))
}

/// Draws at the pen and moves it past, in a port with pixels to draw in or not.
private func draw(_ bytes: UnsafeBufferPointer<UInt8>) {
    let port = takingText(drawingPort() ?? Graphite2D.Port(portRect: .zero))
    port.drawText(macRoman: bytes, fonts: fonts)
    carbon_current_port().pointee.pen = Point(v: port.pen.location.v, h: port.pen.location.h)
}

private func width(_ bytes: UnsafeBufferPointer<UInt8>) -> Int16 {
    Int16(clamping: measure().textWidth(macRoman: bytes, fonts: fonts))
}

/// A Pascal string's characters.
private func characters(_ string: UnsafePointer<UInt8>) -> UnsafeBufferPointer<UInt8> {
    UnsafeBufferPointer(start: string + 1, count: Int(string.pointee))
}

/// The `count` characters from `first` bytes into a buffer.
private func characters(_ text: UnsafeRawPointer, _ first: Int16, _ count: Int16) -> UnsafeBufferPointer<UInt8> {
    UnsafeBufferPointer(start: text.assumingMemoryBound(to: UInt8.self) + Int(first), count: max(0, Int(count)))
}

/// A CharParameter's character.
private func withCharacter<Result>(_ character: Int16, _ body: (UnsafeBufferPointer<UInt8>) -> Result) -> Result {
    withUnsafeBytes(of: UInt8(truncatingIfNeeded: character)) { body($0.assumingMemoryBound(to: UInt8.self)) }
}

// MARK: - Drawing

@c(_DrawString)
public func DrawString(_ string: UnsafePointer<UInt8>?) {
    if let string { draw(characters(string)) }
}

@c(_DrawText)
public func DrawText(_ text: UnsafeRawPointer?, _ first: Int16, _ count: Int16) {
    if let text { draw(characters(text, first, count)) }
}

@c(_DrawChar)
public func DrawChar(_ character: Int16) {
    withCharacter(character, draw)
}

// MARK: - Measuring

@c(_StringWidth)
public func StringWidth(_ string: UnsafePointer<UInt8>?) -> Int16 {
    string.map { width(characters($0)) } ?? 0
}

@c(_TextWidth)
public func TextWidth(_ text: UnsafeRawPointer?, _ first: Int16, _ count: Int16) -> Int16 {
    text.map { width(characters($0, first, count)) } ?? 0
}

@c(_CharWidth)
public func CharWidth(_ character: Int16) -> Int16 {
    withCharacter(character, width)
}

/// MeasureText: where each of `count` characters starts, and where the last ends.
@c(_MeasureText)
public func MeasureText(_ count: Int16, _ text: UnsafeRawPointer?, _ locations: UnsafeMutablePointer<Int16>?) {
    guard let text, let locations, count >= 0 else { return }
    let decoded = MacRoman.decode(characters(text, 0, count))
    for (index, x) in measure().measureText(decoded.unicodeScalars, fonts: fonts).enumerated() {
        locations[index] = Int16(clamping: x)
    }
}

@c(_GetFontInfo)
public func GetFontInfo(_ info: UnsafeMutablePointer<FontInfo>?) {
    guard let info else { return }
    let metrics = measure().fontInfo(fonts: fonts)
    info.pointee = FontInfo(ascent: metrics.ascent, descent: metrics.descent, widMax: metrics.widMax, leading: metrics.leading)
}

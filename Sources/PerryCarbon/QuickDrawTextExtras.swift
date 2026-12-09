import CPerryCarbon

// The rest of QuickDraw's text: the extra space between characters and words,
// measuring and drawing a line of text with its spaces opened by a slop, where
// a line breaks, and cutting a string short to fit.

private func width(_ text: UnsafeRawPointer, _ from: Int, _ count: Int) -> Int {
    count > 0 ? Int(TextWidth(text, Int16(from), Int16(count))) : 0
}

private func isSpace(_ text: UnsafeRawPointer, _ index: Int) -> Bool { text.load(fromByteOffset: index, as: UInt8.self) == 0x20 }

/// The slop each space gets, in Fixed, and what a prefix of the text measures
/// with it, in pixels.
private func measured(_ text: UnsafeRawPointer, _ length: Int, slop: Int32) -> (prefix: (Int) -> Int32, total: Int32) {
    var spaces = 0
    for index in 0..<length where isSpace(text, index) { spaces += 1 }
    let share: Int32 = spaces > 0 ? slop / Int32(spaces) : 0
    func prefix(_ count: Int) -> Int32 {
        var spacesBefore: Int32 = 0
        for index in 0..<count where isSpace(text, index) { spacesBefore += 1 }
        return Int32(width(text, 0, count)) << 16 + spacesBefore * share
    }
    return (prefix, prefix(length))
}

/// void SpaceExtra(Fixed extra) and CharExtra: extra width, kept for the port.
@c(_SpaceExtra)
public func SpaceExtra(_ extra: Int32) { carbon_current_port().pointee.spExtra = extra }

@c(_CharExtra)
public func CharExtra(_ extra: Int32) { carbon_current_port().pointee.chExtra = Int16(truncatingIfNeeded: extra >> 16) }

/// short CharToPixel(Ptr textBuf, long textLength, Fixed slop, long offset, short direction,
/// JustStyleCode styleRunPosition, Point numer, Point denom): where in the line the offset is.
@c(_CharToPixel)
public func CharToPixel(_ text: UnsafeRawPointer?, _ length: Int32, _ slop: Int32, _ offset: Int32, _ direction: Int16,
                        _ position: Int16, _ numerator: Point, _ denominator: Point) -> Int16 {
    guard let text, length > 0 else { return 0 }
    let at = Int(max(0, min(offset, length)))
    return Int16(truncatingIfNeeded: (measured(text, Int(length), slop: slop).prefix(at) + 0x8000) >> 16)
}

/// short PixelToChar(Ptr textBuf, long textLength, Fixed slop, Fixed pixelWidth, Boolean *leadingEdge,
/// Fixed *widthRemaining, JustStyleCode styleRunPosition, Point numer, Point denom): the character at a pixel.
@c(_PixelToChar)
public func PixelToChar(_ text: UnsafeRawPointer?, _ length: Int32, _ slop: Int32, _ pixel: Int32, _ leading: UnsafeMutablePointer<UInt8>?,
                        _ remaining: UnsafeMutablePointer<Int32>?, _ position: Int16, _ numerator: Point, _ denominator: Point) -> Int16 {
    guard let text, length > 0 else { leading?.pointee = 1; remaining?.pointee = pixel; return 0 }
    let line = measured(text, Int(length), slop: slop)
    guard pixel >= 0 else { leading?.pointee = 1; remaining?.pointee = pixel; return 0 }
    guard pixel < line.total else { leading?.pointee = 0; remaining?.pointee = pixel - line.total; return Int16(length) }
    var index = 0
    while index < Int(length) - 1, line.prefix(index + 1) <= pixel { index += 1 }
    let start = line.prefix(index), end = line.prefix(index + 1)
    leading?.pointee = pixel - start < end - pixel ? 1 : 0
    remaining?.pointee = 0
    return Int16(index)
}

/// void MeasureJustified(Ptr textPtr, long textLength, Fixed slop, Ptr charLocs, JustStyleCode,
/// Point numer, Point denom): the position of each character's left edge, and of the end.
@c(_MeasureJustified)
public func MeasureJustified(_ text: UnsafeRawPointer?, _ length: Int32, _ slop: Int32, _ locations: UnsafeMutablePointer<Int16>?,
                             _ position: Int16, _ numerator: Point, _ denominator: Point) {
    guard let text, let locations, length >= 0 else { return }
    let line = measured(text, Int(length), slop: slop)
    for index in 0...Int(length) { locations[index] = Int16(truncatingIfNeeded: (line.prefix(index) + 0x8000) >> 16) }
}

/// void DrawJustified(Ptr textPtr, long textLength, Fixed slop, JustStyleCode, Point numer, Point denom):
/// each word where it falls with its spaces opened.
@c(_DrawJustified)
public func DrawJustified(_ text: UnsafeRawPointer?, _ length: Int32, _ slop: Int32, _ position: Int16, _ numerator: Point, _ denominator: Point) {
    guard let text, length > 0 else { return }
    let line = measured(text, Int(length), slop: slop)
    let port = carbon_current_port()!
    let start = port.pointee.pen
    var wordStart = 0
    for index in 0...Int(length) where index == Int(length) || isSpace(text, index) {
        if index > wordStart {
            carbon_current_port().pointee.pen = Point(v: start.v, h: start.h &+ Int16(truncatingIfNeeded: (line.prefix(wordStart) + 0x8000) >> 16))
            DrawText(text, Int16(wordStart), Int16(index - wordStart))
        }
        wordStart = index + 1
    }
    carbon_current_port().pointee.pen = Point(v: start.v, h: start.h &+ Int16(truncatingIfNeeded: (line.total + 0x8000) >> 16))
}

/// Fixed PortionLine(Ptr textPtr, long textLen, JustStyleCode, Point numer, Point denom): all of the line's slop goes to a single run.
@c(_PortionLine)
public func PortionLine(_ text: UnsafeRawPointer?, _ length: Int32, _ position: Int16, _ numerator: Point, _ denominator: Point) -> Int32 { 0x0001_0000 }

/// void HiliteText(Ptr textPtr, short textLength, short firstOffset, short secondOffset, OffsetTable offsets):
/// the one range, in order.
@c(_HiliteText)
public func HiliteText(_ text: UnsafeRawPointer?, _ length: Int16, _ first: Int16, _ second: Int16, _ offsets: UnsafeMutablePointer<Int16>?) {
    guard let offsets else { return }
    offsets[0] = min(first, second)
    offsets[1] = max(first, second)
    offsets[2] = max(first, second)
}

/// long VisibleLength(Ptr textPtr, long textLength): without the spaces at its end.
@c(_VisibleLength)
public func VisibleLength(_ text: UnsafeRawPointer?, _ length: Int32) -> Int32 {
    guard let text else { return 0 }
    var count = Int(length)
    while count > 0, isSpace(text, count - 1) { count -= 1 }
    return Int32(count)
}

/// void GetFormatOrder(FormatOrderPtr ordering, short firstFormat, short lastFormat, Boolean lineRight,
/// StyleRunDirectionUPP rlDirProc, Ptr dirParam): the runs in order, or the other way for a line to the left.
@c(_GetFormatOrder)
public func GetFormatOrder(_ ordering: UnsafeMutablePointer<Int16>?, _ first: Int16, _ last: Int16, _ lineRight: UInt8,
                           _ direction: UnsafeRawPointer?, _ parameter: UnsafeMutableRawPointer?) {
    guard let ordering, last >= first else { return }
    let count = Int(last) - Int(first) + 1
    for index in 0..<count { ordering[index] = lineRight != 0 ? first + Int16(index) : last - Int16(index) }
}

/// StyledLineBreakCode StyledLineBreak(Ptr textPtr, SInt32 textLen, SInt32 textStart, SInt32 textEnd,
/// SInt32 flags, Fixed *textWidth, SInt32 *textOffset): the last space that fits, else the last character.
@c(_StyledLineBreak)
public func StyledLineBreak(_ text: UnsafeRawPointer?, _ length: Int32, _ start: Int32, _ end: Int32, _ flags: Int32,
                            _ textWidth: UnsafeMutablePointer<Int32>?, _ offset: UnsafeMutablePointer<Int32>?) -> Int16 {
    guard let text, let textWidth, let offset, start >= 0, start <= length else { return 2 }
    let available = textWidth.pointee
    var fit = Int(start)
    while fit < Int(length), Int32(width(text, Int(start), fit + 1 - Int(start))) << 16 <= available { fit += 1 }
    if fit >= Int(length) { offset.pointee = length; textWidth.pointee = Int32(width(text, Int(start), Int(length - start))) << 16; return 0 }
    var space = fit
    while space > Int(start), !isSpace(text, space) { space -= 1 }
    if space > Int(start) {
        offset.pointee = Int32(space + 1)
        textWidth.pointee = Int32(width(text, Int(start), space - Int(start))) << 16
        return 0   // smBreakWord
    }
    if fit == Int(start) { offset.pointee = start; textWidth.pointee = 0; return 2 }   // smBreakOverflow
    offset.pointee = Int32(fit)
    textWidth.pointee = Int32(width(text, Int(start), fit - Int(start))) << 16
    return 1   // smBreakChar
}

/// Shortens the bytes to fit in `limit` pixels with an ellipsis (0xC9 in MacRoman), at the end or in the middle.
private func truncated(_ bytes: [UInt8], to limit: Int, middle: Bool) -> [UInt8]? {
    func measure(_ candidate: [UInt8]) -> Int { candidate.withUnsafeBytes { width($0.baseAddress ?? UnsafeRawPointer(bitPattern: 1)!, 0, candidate.count) } }
    if measure(bytes) <= limit { return nil }
    var keep = bytes.count
    while keep > 0 {
        keep -= 1
        let candidate: [UInt8]
        if middle {
            let head = (keep + 1) / 2, tail = keep / 2
            candidate = Array(bytes[..<head]) + [0xC9] + Array(bytes[(bytes.count - tail)...])
        } else {
            candidate = Array(bytes[..<keep]) + [0xC9]
        }
        if measure(candidate) <= limit { return candidate }
    }
    return [0xC9]
}

/// short TruncString(short width, Str255 theString, TruncCode truncWhere): 0 for a string that fit, 1 for one cut, -1 for one that can't.
@c(_TruncString)
public func TruncString(_ limit: Int16, _ string: UnsafeMutablePointer<UInt8>?, _ where: Int16) -> Int16 {
    guard let string else { return -1 }
    let bytes = Array(UnsafeBufferPointer(start: string + 1, count: Int(string[0])))
    guard let cut = truncated(bytes, to: Int(limit), middle: `where` & 0x4000 != 0) else { return 0 }
    guard cut.count <= 255 else { return -1 }
    string[0] = UInt8(cut.count)
    for (index, byte) in cut.enumerated() { string[1 + index] = byte }
    return 1
}

/// short TruncText(short width, Ptr textPtr, short *length, TruncCode truncWhere).
@c(_TruncText)
public func TruncText(_ limit: Int16, _ text: UnsafeMutablePointer<UInt8>?, _ length: UnsafeMutablePointer<Int16>?, _ where: Int16) -> Int16 {
    guard let text, let length else { return -1 }
    let bytes = Array(UnsafeBufferPointer(start: text, count: Int(length.pointee)))
    guard let cut = truncated(bytes, to: Int(limit), middle: `where` & 0x4000 != 0) else { return 0 }
    guard cut.count <= bytes.count else { return -1 }
    for (index, byte) in cut.enumerated() { text[index] = byte }
    length.pointee = Int16(cut.count)
    return 1
}

/// void stdtext(short count, const void *textAddr, const Point *numer, const Point *denom).
@c(_stdtext)
public func stdtext(_ count: Int16, _ text: UnsafeRawPointer?, _ numerator: UnsafePointer<Point>?, _ denominator: UnsafePointer<Point>?) {
    DrawText(text, 0, count)
}

/// UInt32 SwapQDTextFlags(UInt32 newFlags).
@c(_SwapQDTextFlags)
public func SwapQDTextFlags(_ flags: UInt32) -> UInt32 { QDSwapTextFlags(flags) }

/// OSStatus StandardGlyphs(void *dataStream, ByteCount size): glyphs are drawn by the text calls.
@c(_StandardGlyphs)
public func StandardGlyphs(_ stream: UnsafeMutableRawPointer?, _ size: UInt32) -> Int32 { -4 }

// MARK: - PictUtils and the Color Picker

/// OSErr GetPixMapInfo and the PictInfo calls: a picture's colors and its
/// parts are counted by walking it, which nothing here does.
@c(_GetPixMapInfo)
public func GetPixMapInfo(_ map: UnsafeMutableRawPointer?, _ info: UnsafeMutableRawPointer?, _ verb: Int16, _ colors: Int16, _ method: Int16, _ version: Int16) -> Int16 { -4 }

@c(_NewPictInfo)
public func NewPictInfo(_ id: UnsafeMutablePointer<UnsafeMutableRawPointer?>?, _ verb: Int16, _ colors: Int16, _ method: Int16, _ version: Int16) -> Int16 {
    id?.pointee = nil
    return -4
}

@c(_RecordPictInfo)
public func RecordPictInfo(_ id: UnsafeMutableRawPointer?, _ picture: UnsafeMutableRawPointer?) -> Int16 { -4 }

@c(_RecordPixMapInfo)
public func RecordPixMapInfo(_ id: UnsafeMutableRawPointer?, _ map: UnsafeMutableRawPointer?) -> Int16 { -4 }

@c(_RetrievePictInfo)
public func RetrievePictInfo(_ id: UnsafeMutableRawPointer?, _ info: UnsafeMutableRawPointer?, _ colors: Int16) -> Int16 { -4 }

@c(_DisposePictInfo)
public func DisposePictInfo(_ id: UnsafeMutableRawPointer?) -> Int16 { -4 }

/// Boolean GetColor(Point where, ConstStr255Param prompt, const RGBColor *inColor, RGBColor *outColor):
/// there is no picker to ask, so the answer is as if the user cancelled.
@c(_GetColor)
public func GetColor(_ at: Point, _ prompt: UnsafeRawPointer?, _ input: UnsafePointer<CPerryCarbon.RGBColor>?, _ output: UnsafeMutablePointer<CPerryCarbon.RGBColor>?) -> UInt8 {
    if let input, let output { output.pointee = input.pointee }
    return 0
}

/// OSErr PickColor(ColorPickerInfo *theColorInfo) and NPickColor: userCanceledErr.
@c(_PickColor)
public func PickColor(_ info: UnsafeMutableRawPointer?) -> Int16 { -128 }

@c(_NPickColor)
public func NPickColor(_ info: UnsafeMutableRawPointer?) -> Int16 { -128 }

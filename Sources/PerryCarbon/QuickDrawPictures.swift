import CPerryCarbon
import Graphite2D
import GraphiteCore

// Recording a picture: OpenPicture and ClosePicture, with the drawing calls
// made between them written as a version 2 picture's opcodes instead of drawn.
// The pen, colors, text and clip are written when they differ from what the
// picture has last been given, so a picture draws as the calls did.

/// What a picture has been told so far, and the bytes of it.
final class PictureRecorder {

    let handle: UnsafeMutableRawPointer
    let frame: Rect
    let extended: (hRes: Int32, vRes: Int32)?
    private var bytes = [UInt8]()

    // What the picture's port has when it is played: QuickDraw's defaults.
    private var penSize = Point(v: 1, h: 1)
    private var penMode: Int16 = 8
    private var penPattern = [UInt8](repeating: 0xFF, count: 8)
    private var foreground = CPerryCarbon.RGBColor(red: 0, green: 0, blue: 0)
    private var background = CPerryCarbon.RGBColor(red: 0xFFFF, green: 0xFFFF, blue: 0xFFFF)
    private var textFont: Int16 = 0, textSize: Int16 = 12, textFace: Int16 = 0, textMode: Int16 = 1
    private var clip: [UInt8]
    private var fillPattern: [UInt8]?

    init(handle: UnsafeMutableRawPointer, frame: Rect, extended: (hRes: Int32, vRes: Int32)?) {
        self.handle = handle
        self.frame = frame
        self.extended = extended
        clip = Graphite2D.Region(rect: GraphiteCore.Rect(top: -32767, left: -32767, bottom: 32767, right: 32767)).record
    }

    // MARK: Writing

    private func word(_ value: Int) { bytes += [UInt8(truncatingIfNeeded: value >> 8), UInt8(truncatingIfNeeded: value)] }
    private func long(_ value: Int32) { word(Int(value >> 16)); word(Int(value & 0xFFFF)) }
    private func point(_ p: Point) { word(Int(p.v)); word(Int(p.h)) }
    private func rect(_ r: Rect) { word(Int(r.top)); word(Int(r.left)); word(Int(r.bottom)); word(Int(r.right)) }
    private func color(_ c: CPerryCarbon.RGBColor) { word(Int(c.red)); word(Int(c.green)); word(Int(c.blue)) }
    private func pad() { if bytes.count % 2 != 0 { bytes.append(0) } }

    /// The picture's start: the version, the header, and the clip a picture begins with.
    func begin() {
        word(0x0011); word(0x02FF)
        word(0x0C00)
        if let extended {
            word(-2); word(0)
            long(extended.hRes); long(extended.vRes)
            rect(frame)
            long(0)
        } else {
            word(-1); word(-1)
            for edge in [frame.top, frame.left, frame.bottom, frame.right] { long(Int32(edge) << 16) }
            long(0)
        }
        word(0x0001)
        bytes += clip
        pad()
    }

    /// The whole picture, as a handle's bytes: its size, its frame, what was recorded and the end.
    func finish() -> [UInt8] {
        word(0x00FF)
        let body = bytes
        bytes = []
        word(body.count + 10)
        rect(frame)
        return bytes + body
    }

    // MARK: State

    /// Writes what has changed of the current port since the last call.
    private func synchronize() {
        let port = carbon_current_port()!
        let record = port.pointee
        let ownClip = Regions.load(record.clip).record
        if ownClip != clip { clip = ownClip; word(0x0001); bytes += ownClip; pad() }
        if record.penSize.v != penSize.v || record.penSize.h != penSize.h { penSize = record.penSize; word(0x0007); point(penSize) }
        if record.penMode != penMode { penMode = record.penMode; word(0x0008); word(Int(penMode)) }
        let pattern = withUnsafeBytes(of: record.penPattern) { Array($0) }
        if pattern != penPattern { penPattern = pattern; word(0x0009); bytes += pattern }
        func differs(_ a: CPerryCarbon.RGBColor, _ b: CPerryCarbon.RGBColor) -> Bool { a.red != b.red || a.green != b.green || a.blue != b.blue }
        if differs(record.foreground, foreground) { foreground = record.foreground; word(0x001A); color(foreground) }
        if differs(record.background, background) { background = record.background; word(0x001B); color(background) }
        if record.textFont != textFont { textFont = record.textFont; word(0x0003); word(Int(textFont)) }
        if record.textFace != textFace { textFace = record.textFace; word(0x0004); bytes += [UInt8(truncatingIfNeeded: textFace), 0] }
        if record.textMode != textMode { textMode = record.textMode; word(0x0005); word(Int(textMode)) }
        if record.textSize != textSize { textSize = record.textSize; word(0x000D); word(Int(textSize)) }
    }

    private func verb(_ operation: ShapeOperation) -> Int {
        switch operation {
        case .frame: return 0
        case .paint: return 1
        case .erase: return 2
        case .invert: return 3
        case .fill(let pattern):
            if fillPattern != pattern.rows { fillPattern = pattern.rows; word(0x000A); bytes += pattern.rows }
            return 4
        }
    }

    // MARK: Drawing

    func rectangle(_ operation: ShapeOperation, _ r: Rect) { synchronize(); let v = verb(operation); word(0x0030 + v); rect(r) }

    func roundRect(_ operation: ShapeOperation, _ r: Rect, _ width: Int16, _ height: Int16) {
        synchronize()
        word(0x000B); point(Point(v: height, h: width))
        let v = verb(operation)
        word(0x0040 + v); rect(r)
    }

    func oval(_ operation: ShapeOperation, _ r: Rect) { synchronize(); let v = verb(operation); word(0x0050 + v); rect(r) }

    func arc(_ operation: ShapeOperation, _ r: Rect, _ start: Int16, _ angle: Int16) {
        synchronize()
        let v = verb(operation)
        word(0x0060 + v); rect(r); word(Int(start)); word(Int(angle))
    }

    func polygon(_ operation: ShapeOperation, _ polygon: Graphite2D.Polygon) {
        synchronize()
        let v = verb(operation)
        word(0x0070 + v); bytes += polygon.record; pad()
    }

    func region(_ operation: ShapeOperation, _ region: Graphite2D.Region) {
        synchronize()
        let v = verb(operation)
        word(0x0080 + v); bytes += region.record; pad()
    }

    func line(from: Point, to: Point) { synchronize(); word(0x0020); point(from); point(to) }

    func text(_ characters: [UInt8], at: Point) {
        synchronize()
        let shown = Array(characters.prefix(255))
        word(0x0028); point(at); bytes.append(UInt8(shown.count)); bytes += shown; pad()
    }

    func comment(kind: Int16, data: [UInt8]) {
        if data.isEmpty { word(0x00A0); word(Int(kind)); return }
        word(0x00A1); word(Int(kind)); word(data.count); bytes += data; pad()
    }
}

extension PictureRecorder {

    /// The recorder of the current port, if a picture is open in it.
    static var current: PictureRecorder? {
        guard let port = carbon_current_port(), let slot = port.pointee.picSaveHandle else { return nil }
        return Unmanaged<PictureRecorder>.fromOpaque(slot).takeUnretainedValue()
    }
}

// MARK: - Opening and closing

private func open(frame: Rect, extended: (hRes: Int32, vRes: Int32)?) -> UnsafeMutableRawPointer? {
    guard let port = carbon_current_port(), port.pointee.picSaveHandle == nil,
          let handle = Handles.make([UInt8](repeating: 0, count: 10)) else { return nil }
    let recorder = PictureRecorder(handle: handle, frame: frame, extended: extended)
    recorder.begin()
    port.pointee.picSaveHandle = Unmanaged.passRetained(recorder).toOpaque()
    HidePen()
    return handle
}

/// PicHandle OpenPicture(const Rect *picFrame).
@c(_OpenPicture)
public func OpenPicture(_ frame: UnsafePointer<Rect>?) -> UnsafeMutableRawPointer? {
    guard let frame else { return nil }
    return open(frame: frame.pointee, extended: nil)
}

/// PicHandle OpenCPicture(const OpenCPicParams *newHeader): the frame, the
/// resolutions and a version of 2 or -2. The parameters are a Rect, two Fixed,
/// a version word and two reserved longs.
@c(_OpenCPicture)
public func OpenCPicture(_ parameters: UnsafeRawPointer?) -> UnsafeMutableRawPointer? {
    guard let parameters else { return nil }
    let frame = parameters.loadUnaligned(as: Rect.self)
    let hRes = parameters.loadUnaligned(fromByteOffset: 8, as: Int32.self)
    let vRes = parameters.loadUnaligned(fromByteOffset: 12, as: Int32.self)
    return open(frame: frame, extended: (hRes, vRes))
}

/// void ClosePicture(void): the picture's handle has its bytes.
@c(_ClosePicture)
public func ClosePicture() {
    guard let port = carbon_current_port(), let slot = port.pointee.picSaveHandle else { return }
    let recorder = Unmanaged<PictureRecorder>.fromOpaque(slot).takeRetainedValue()
    port.pointee.picSaveHandle = nil
    ShowPen()
    _ = Handles.set(recorder.handle, to: recorder.finish())
}

/// void PicComment(short kind, short dataSize, Handle dataHandle).
@c(_PicComment)
public func PicComment(_ kind: Int16, _ size: Int16, _ data: UnsafeMutableRawPointer?) {
    guard let recorder = PictureRecorder.current else { return }
    let bytes = data.map { Array(Handles.bytes($0).prefix(Int(max(0, size)))) } ?? []
    recorder.comment(kind: kind, data: bytes)
}

// MARK: - Playing

/// DrawPicture's way for a picture of shapes, lines and text, over Graphite.
@c @implementation
public func carbon_picture_play(_ bytes: UnsafeRawPointer?, _ length: Int, _ frame: UnsafePointer<Rect>?) -> Bool {
    guard PictureRecorder.current == nil, let bytes, let frame, length > 10,
          let picture = try? Picture(bytes: UnsafeRawBufferPointer(start: bytes, count: length)) else { return false }
    let destination = GraphiteCore.Rect(frame.pointee)
    withDrawingPort { picture.draw(in: $0, destination: destination) }
    return true
}

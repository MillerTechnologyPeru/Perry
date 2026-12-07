import Graphite2D
import GraphiteCore

// QuickDraw's pen, lines and shapes in the current port, over Graphite2D. The
// port is CPerryCarbon's: each call makes a Graphite2D port from it, over the
// same pixels, and keeps what the call moved.

// MARK: - The port

/// The current port as Graphite2D's; nil if it has no pixels of 16 or 32 bits.
private func drawingPort() -> Graphite2D.Port? {
    guard let port = carbon_current_port(), let pixmap = port.pointee.pixmap?.pointee, let base = pixmap.pointee.baseAddr,
          let format = PixelFormat(depth: Int(pixmap.pointee.pixelSize)), !format.isIndexed else { return nil }
    let bounds = GraphiteCore.Rect(pixmap.pointee.bounds)
    guard !bounds.isEmpty else { return nil }
    let pixels = PixelBuffer(wrapping: base, rowBytes: Int(pixmap.pointee.rowBytes & 0x3fff), bounds: bounds, format: format)
    let drawing = Graphite2D.Port(pixels: pixels)
    let record = port.pointee
    drawing.portRect = GraphiteCore.Rect(record.portRect)
    // CPerryCarbon's regions are rectangles.
    if let clip = record.clip?.pointee { drawing.clipRegion = Graphite2D.Region(rect: GraphiteCore.Rect(clip.pointee.bounds)) }
    if let visible = record.visible?.pointee {
        drawing.visibleRegion = Graphite2D.Region(rect: GraphiteCore.Rect(visible.pointee.bounds))
    }
    drawing.foreColor = Graphite2D.RGBColor(record.foreground)
    drawing.backColor = Graphite2D.RGBColor(record.background)
    drawing.pen.location = GraphiteCore.Point(v: record.pen.v, h: record.pen.h)
    drawing.pen.size = GraphiteCore.Point(v: record.penSize.v, h: record.penSize.h)
    drawing.pen.mode = TransferMode(rawValue: record.penMode)
    drawing.pen.pattern = withUnsafeBytes(of: record.penPattern) { Graphite2D.Pattern($0) }
    drawing.pen.visibility = record.penVisibility
    return drawing
}

private extension GraphiteCore.Rect {
    init(_ rect: Rect) {
        self.init(top: rect.top, left: rect.left, bottom: rect.bottom, right: rect.right)
    }
}

private extension Graphite2D.RGBColor {
    init(_ color: CPerryCarbon.RGBColor) {
        self.init(red: color.red, green: color.green, blue: color.blue)
    }
}

/// The eight bytes at a Pattern's address.
private func pattern(at address: UnsafeRawPointer) -> Graphite2D.Pattern {
    Graphite2D.Pattern(UnsafeRawBufferPointer(start: address, count: 8))
}

private func draw(_ operation: ShapeOperation, _ rect: UnsafePointer<Rect>?,
                  _ shape: (Graphite2D.Port, ShapeOperation, GraphiteCore.Rect) -> Void) {
    guard let rect, let port = drawingPort() else { return }
    shape(port, operation, GraphiteCore.Rect(rect.pointee))
}

private func rectangle(_ operation: ShapeOperation, _ rect: UnsafePointer<Rect>?) {
    draw(operation, rect) { $0.perform($1, rect: $2) }
}

private func oval(_ operation: ShapeOperation, _ rect: UnsafePointer<Rect>?) {
    draw(operation, rect) { $0.perform($1, oval: $2) }
}

private func roundRect(_ operation: ShapeOperation, _ rect: UnsafePointer<Rect>?, _ width: Int16, _ height: Int16) {
    draw(operation, rect) { $0.perform($1, roundRect: $2, ovalWidth: width, ovalHeight: height) }
}

private func arc(_ operation: ShapeOperation, _ rect: UnsafePointer<Rect>?, _ start: Int16, _ angle: Int16) {
    draw(operation, rect) { $0.perform($1, arc: $2, startAngle: start, arcAngle: angle) }
}

// MARK: - The pen

@c(_MoveTo)
public func MoveTo(_ h: Int16, _ v: Int16) {
    carbon_current_port().pointee.pen = Point(v: v, h: h)
}

@c(_Move)
public func Move(_ dh: Int16, _ dv: Int16) {
    let port = carbon_current_port()!
    port.pointee.pen = Point(v: port.pointee.pen.v &+ dv, h: port.pointee.pen.h &+ dh)
}

@c(_LineTo)
public func LineTo(_ h: Int16, _ v: Int16) {
    drawingPort()?.line(to: GraphiteCore.Point(v: v, h: h))
    carbon_current_port().pointee.pen = Point(v: v, h: h)
}

@c(_Line)
public func Line(_ dh: Int16, _ dv: Int16) {
    let pen = carbon_current_port().pointee.pen
    LineTo(pen.h &+ dh, pen.v &+ dv)
}

@c(_GetPen)
public func GetPen(_ point: UnsafeMutablePointer<Point>?) {
    point?.pointee = carbon_current_port().pointee.pen
}

@c(_PenSize)
public func PenSize(_ width: Int16, _ height: Int16) {
    carbon_current_port().pointee.penSize = Point(v: height, h: width)
}

@c(_PenMode)
public func PenMode(_ mode: Int16) {
    carbon_current_port().pointee.penMode = mode
}

@c(_PenPat)
public func PenPat(_ address: UnsafeRawPointer?) {
    guard let address else { return }
    withUnsafeMutableBytes(of: &carbon_current_port().pointee.penPattern) {
        $0.copyMemory(from: UnsafeRawBufferPointer(start: address, count: 8))
    }
}

@c(_PenNormal)
public func PenNormal() {
    let port = carbon_current_port()!
    port.pointee.penSize = Point(v: 1, h: 1)
    port.pointee.penMode = TransferMode.patCopy.rawValue
    withUnsafeMutableBytes(of: &port.pointee.penPattern) { $0.initializeMemory(as: UInt8.self, repeating: 0xFF) }
}

@c(_HidePen)
public func HidePen() {
    carbon_current_port().pointee.penVisibility &-= 1
}

@c(_ShowPen)
public func ShowPen() {
    carbon_current_port().pointee.penVisibility &+= 1
}

@c(_GetPenState)
public func GetPenState(_ state: UnsafeMutablePointer<CPerryCarbon.PenState>?) {
    guard let state else { return }
    let record = carbon_current_port().pointee
    state.pointee.pnLoc = record.pen
    state.pointee.pnSize = record.penSize
    state.pointee.pnMode = record.penMode
    withUnsafeMutableBytes(of: &state.pointee.pnPat) { to in
        withUnsafeBytes(of: record.penPattern) { to.copyMemory(from: $0) }
    }
}

@c(_SetPenState)
public func SetPenState(_ state: UnsafePointer<CPerryCarbon.PenState>?) {
    guard let state else { return }
    let port = carbon_current_port()!
    port.pointee.pen = state.pointee.pnLoc
    port.pointee.penSize = state.pointee.pnSize
    port.pointee.penMode = state.pointee.pnMode
    withUnsafeMutableBytes(of: &port.pointee.penPattern) { to in
        withUnsafeBytes(of: state.pointee.pnPat) { to.copyMemory(from: $0) }
    }
}

// MARK: - Rectangles

@c(_FrameRect)
public func FrameRect(_ rect: UnsafePointer<Rect>?) { rectangle(.frame, rect) }

@c(_PaintRect)
public func PaintRect(_ rect: UnsafePointer<Rect>?) { rectangle(.paint, rect) }

@c(_EraseRect)
public func EraseRect(_ rect: UnsafePointer<Rect>?) { rectangle(.erase, rect) }

@c(_InvertRect)
public func InvertRect(_ rect: UnsafePointer<Rect>?) { rectangle(.invert, rect) }

@c(_FillRect)
public func FillRect(_ rect: UnsafePointer<Rect>?, _ address: UnsafeRawPointer?) {
    guard let address else { return }
    rectangle(.fill(pattern(at: address)), rect)
}

// MARK: - Ovals

@c(_FrameOval)
public func FrameOval(_ rect: UnsafePointer<Rect>?) { oval(.frame, rect) }

@c(_PaintOval)
public func PaintOval(_ rect: UnsafePointer<Rect>?) { oval(.paint, rect) }

@c(_EraseOval)
public func EraseOval(_ rect: UnsafePointer<Rect>?) { oval(.erase, rect) }

@c(_InvertOval)
public func InvertOval(_ rect: UnsafePointer<Rect>?) { oval(.invert, rect) }

@c(_FillOval)
public func FillOval(_ rect: UnsafePointer<Rect>?, _ address: UnsafeRawPointer?) {
    guard let address else { return }
    oval(.fill(pattern(at: address)), rect)
}

// MARK: - Round rectangles

@c(_FrameRoundRect)
public func FrameRoundRect(_ rect: UnsafePointer<Rect>?, _ width: Int16, _ height: Int16) {
    roundRect(.frame, rect, width, height)
}

@c(_PaintRoundRect)
public func PaintRoundRect(_ rect: UnsafePointer<Rect>?, _ width: Int16, _ height: Int16) {
    roundRect(.paint, rect, width, height)
}

@c(_EraseRoundRect)
public func EraseRoundRect(_ rect: UnsafePointer<Rect>?, _ width: Int16, _ height: Int16) {
    roundRect(.erase, rect, width, height)
}

@c(_InvertRoundRect)
public func InvertRoundRect(_ rect: UnsafePointer<Rect>?, _ width: Int16, _ height: Int16) {
    roundRect(.invert, rect, width, height)
}

@c(_FillRoundRect)
public func FillRoundRect(_ rect: UnsafePointer<Rect>?, _ width: Int16, _ height: Int16, _ address: UnsafeRawPointer?) {
    guard let address else { return }
    roundRect(.fill(pattern(at: address)), rect, width, height)
}

// MARK: - Arcs

@c(_FrameArc)
public func FrameArc(_ rect: UnsafePointer<Rect>?, _ start: Int16, _ angle: Int16) { arc(.frame, rect, start, angle) }

@c(_PaintArc)
public func PaintArc(_ rect: UnsafePointer<Rect>?, _ start: Int16, _ angle: Int16) { arc(.paint, rect, start, angle) }

@c(_EraseArc)
public func EraseArc(_ rect: UnsafePointer<Rect>?, _ start: Int16, _ angle: Int16) { arc(.erase, rect, start, angle) }

@c(_InvertArc)
public func InvertArc(_ rect: UnsafePointer<Rect>?, _ start: Int16, _ angle: Int16) { arc(.invert, rect, start, angle) }

@c(_FillArc)
public func FillArc(_ rect: UnsafePointer<Rect>?, _ start: Int16, _ angle: Int16, _ address: UnsafeRawPointer?) {
    guard let address else { return }
    arc(.fill(pattern(at: address)), rect, start, angle)
}

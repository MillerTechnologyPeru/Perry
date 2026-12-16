import CPerryGeometry
import PerryObjCInterop

// UITextPosition, UITextRange and UITextSelectionRect: the abstract classes
// of UITextInput, which a text view of an app's own subclasses to say where
// its text is. The built-in field indexes its text by UTF-16 offset.

@ObjCClass("UITextPosition")
open class UITextPosition: NSObject {
    var offset = 0
    static func at(_ offset: Int) -> UITextPosition {
        let position = UITextPosition()
        position.offset = offset
        return position
    }
    @ObjCMethod("init") public required override init() { super.init() }
}

@ObjCClass("UITextRange")
open class UITextRange: NSObject {
    var lower: UITextPosition?
    var upper: UITextPosition?
    @ObjCMethod("init") public required override init() { super.init() }

    @ObjCMethod("isEmpty") func isEmpty() -> Bool { lower?.offset == upper?.offset }
    @ObjCMethod("start") func start() -> NSObject? { lower }
    @ObjCMethod("end") func end() -> NSObject? { upper }
}

@ObjCClass("UITextSelectionRect")
open class UITextSelectionRect: NSObject {
    @ObjCMethod("init") public required override init() { super.init() }

    @ObjCMethod("rect") func rect() -> CGRect { .zero }
    /// NSWritingDirectionLeftToRight.
    @ObjCMethod("writingDirection") func writingDirection() -> Int { 0 }
    @ObjCMethod("containsStart") func containsStart() -> Bool { false }
    @ObjCMethod("containsEnd") func containsEnd() -> Bool { false }
    @ObjCMethod("isVertical") func isVertical() -> Bool { false }
}

@ObjCCategory("TextPositions")
extension UITextField {
    @ObjCMethod("beginningOfDocument") func beginning() -> UITextPosition { .at(0) }
    @ObjCMethod("endOfDocument") func endPosition() -> UITextPosition { .at(field.text?.utf16.count ?? 0) }

    @ObjCMethod("positionFromPosition:offset:")
    func position(_ from: UITextPosition?, offset: Int) -> UITextPosition? {
        guard let from else { return nil }
        let (index, overflow) = from.offset.addingReportingOverflow(offset)
        guard !overflow, index >= 0, index <= (field.text?.utf16.count ?? 0) else { return nil }
        return .at(index)
    }

    @ObjCMethod("textRangeFromPosition:toPosition:")
    func range(_ start: UITextPosition?, _ end: UITextPosition?) -> UITextRange? {
        guard let start, let end else { return nil }
        let range = UITextRange()
        range.lower = start.offset <= end.offset ? start : end
        range.upper = start.offset <= end.offset ? end : start
        return range
    }

    @ObjCMethod("firstRectForRange:")
    func firstRect(_ range: UITextRange?) -> CGRect {
        guard let start = range?.lower, let end = range?.upper else { return .zero }
        let text = field.text ?? ""
        let area = textRect(forBounds: state.bounds)
        let width = Text.width(text, font: font).rounded(.up)
        let height = Text.lineHeight(font)
        let origin = field.textAlignment == 1 ? area.midX - width / 2 : field.textAlignment == 2 ? area.maxX - width : area.minX
        func advance(_ position: UITextPosition) -> CGFloat {
            Text.width(String(decoding: text.utf16.prefix(position.offset), as: UTF16.self), font: font)
        }
        let x = advance(start)
        return CGRect(x: origin + x, y: area.midY - height / 2, width: advance(end) - x, height: height)
    }
}

import PerryObjCInterop

// A calendar view's decoration for a date: an image or a dot of a color, at
// a size (UICalendarViewDecorationSize: small 0, medium 1, large 2), or a
// view a block makes. Kept for the calendar view that asks for it; the
// default is a medium dot of the default color.

@ObjCClass("UICalendarViewDecoration")
open class UICalendarViewDecoration: NSObject {
    var image: NSObject?
    var color: NSObject?
    var size = 1
    var viewProvider: ObjCBlock?

    @ObjCMethod("init") public required override init() { super.init() }

    @ObjCMethod("initWithImage:color:size:")
    public required init(image: NSObject?, color: NSObject?, size: Int) {
        super.init()
        (self.image, self.color, self.size) = (image, color, size)
    }

    @ObjCMethod("initWithCustomViewProvider:")
    public required init(customViewProvider: ObjCBlock?) {
        super.init()
        viewProvider = customViewProvider
    }

    @ObjCClassMethod("decorationWithColor:size:")
    static func decoration(color: NSObject?, size: Int) -> UICalendarViewDecoration {
        UICalendarViewDecoration(image: nil, color: color, size: size)
    }

    @ObjCClassMethod("decorationWithImage:")
    static func decoration(image: NSObject?) -> UICalendarViewDecoration { UICalendarViewDecoration(image: image, color: nil, size: 1) }

    @ObjCClassMethod("decorationWithImage:color:size:")
    static func decoration(image: NSObject?, color: NSObject?, size: Int) -> UICalendarViewDecoration {
        UICalendarViewDecoration(image: image, color: color, size: size)
    }

    @ObjCClassMethod("decorationWithCustomViewProvider:")
    static func decoration(customViewProvider: ObjCBlock?) -> UICalendarViewDecoration {
        UICalendarViewDecoration(customViewProvider: customViewProvider)
    }

    /// The view the custom view provider makes, for a calendar view to show.
    func customView() -> NSObject? {
        guard let viewProvider else { return nil }
        typealias Invoke = @convention(c) (UnsafeMutableRawPointer) -> UnsafeMutableRawPointer?
        return viewProvider.function(as: Invoke.self)(viewProvider.object).map { NSObject($0) }
    }
}

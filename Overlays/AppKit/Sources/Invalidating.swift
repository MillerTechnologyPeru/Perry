// Swift view properties notify AppKit after the new value has been stored.
@available(macOS 12, *)
public protocol NSViewInvalidating {
    @MainActor func invalidate(view: NSView)
}

@available(macOS 12, *)
extension NSView {
    public enum Invalidations {
        public struct Display: NSViewInvalidating {
            public init() {}
            public func invalidate(view: NSView) { view.needsDisplay = true }
        }

        public struct IntrinsicContentSize: NSViewInvalidating {
            public init() {}
            public func invalidate(view: NSView) { view.invalidateIntrinsicContentSize() }
        }

        public struct Tuple<First: NSViewInvalidating, Second: NSViewInvalidating>: NSViewInvalidating {
            let first: First
            let second: Second

            public func invalidate(view: NSView) {
                first.invalidate(view: view)
                second.invalidate(view: view)
            }
        }
    }

    @propertyWrapper
    public struct Invalidating<Value: Equatable, Change: NSViewInvalidating> {
        private var stored: Value
        private let change: Change

        public init(wrappedValue: Value, _ change: Change) {
            stored = wrappedValue
            self.change = change
        }

        public init<A, B>(wrappedValue: Value, _ first: A, _ second: B)
            where Change == Invalidations.Tuple<A, B> {
            self.init(wrappedValue: wrappedValue, Change(first: first, second: second))
        }

        @available(*, unavailable, message: "Invalidating requires an NSView subclass")
        public var wrappedValue: Value {
            get { stored }
            set { stored = newValue }
        }

        @MainActor @preconcurrency
        public static subscript<View: NSView>(
            _enclosingInstance view: View,
            wrapped property: ReferenceWritableKeyPath<View, Value>,
            storage storage: ReferenceWritableKeyPath<View, Self>
        ) -> Value {
            get { view[keyPath: storage].stored }
            set {
                let old = view[keyPath: storage].stored
                view[keyPath: storage].stored = newValue
                if old != newValue {
                    view[keyPath: storage].change.invalidate(view: view)
                }
            }
        }
    }
}

@available(macOS 12, *)
extension NSViewInvalidating where Self == NSView.Invalidations.Display {
    public static var display: Self { Self() }
}

@available(macOS 12, *)
extension NSViewInvalidating where Self == NSView.Invalidations.IntrinsicContentSize {
    public static var intrinsicContentSize: Self { Self() }
}

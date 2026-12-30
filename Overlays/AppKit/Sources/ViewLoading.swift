// The provider supplies -loadViewIfNeeded. The enclosing-instance
// subscript lets Swift callers read the outlet populated by that load.
extension NSViewController {
    @available(macOS 13.3, *)
    @propertyWrapper
    public struct ViewLoading<Value> {
        private var stored: Value?

        public init() { stored = nil }
        public init(wrappedValue: Value) { stored = wrappedValue }

        @available(*, unavailable, message: "ViewLoading requires an NSViewController subclass")
        public var wrappedValue: Value {
            get { fatalError("ViewLoading requires an enclosing controller") }
            set { fatalError("ViewLoading requires an enclosing controller") }
        }

        @MainActor @preconcurrency
        public static subscript<Controller: NSViewController>(
            _enclosingInstance controller: Controller,
            wrapped property: ReferenceWritableKeyPath<Controller, Value>,
            storage storage: ReferenceWritableKeyPath<Controller, Self>
        ) -> Value {
            get {
                // Loading can write this same property. Only access the
                // backing storage once loadViewIfNeeded has returned.
                controller.loadViewIfNeeded()
                guard let value = controller[keyPath: storage].stored else {
                    fatalError("\(property) has no value after the view loaded")
                }
                return value
            }
            set { controller[keyPath: storage].stored = newValue }
        }
    }
}

internal import CacaoWayland

/// Places windows under the app's status items with the Cacao desktop's
/// status item protocol (`zcacao_status_item_manager_v1`), where the
/// compositor offers it: a window made a status item's opens under the
/// item's rectangle in the menu bar, in front of other windows, and hears
/// when the user clicks somewhere else. Other compositors put windows where
/// they like. The tie between windows and items is all here and in
/// CacaoWayland.
///
/// Used on the thread that reads the Wayland display's events: SDL's.
public final class DesktopStatusItemWindows {
    private let manager: OpaquePointer

    /// Binds the compositor's status item manager on a Wayland display (a
    /// `struct wl_display *`), or is nil if it doesn't offer one.
    public init?(display: UnsafeMutableRawPointer) {
        guard let manager = cacao_wayland_status_item_manager_create(display) else { return nil }
        self.manager = manager
    }

    deinit { cacao_wayland_status_item_manager_destroy(manager) }

    /// A window's place under a status item, until it's destroyed.
    public final class Window {
        private var window: OpaquePointer?
        private let onDismiss: () -> Void

        fileprivate init?(manager: OpaquePointer, surface: UnsafeMutableRawPointer,
                          x: Int32, y: Int32, width: Int32, height: Int32, onDismiss: @escaping () -> Void) {
            self.onDismiss = onDismiss
            // Unretained: `destroy` comes before this object goes.
            let context = Unmanaged.passUnretained(self).toOpaque()
            window = cacao_wayland_status_item_window_create(manager, surface, x, y, width, height, { context in
                guard let context else { return }
                Unmanaged<Window>.fromOpaque(context).takeUnretainedValue().onDismiss()
            }, context)
            if window == nil { return nil }
        }

        /// Moves the window under another rectangle.
        public func setAnchor(x: Int32, y: Int32, width: Int32, height: Int32) {
            cacao_wayland_status_item_window_set_anchor(window, x, y, width, height)
        }

        /// Makes the window ordinary again, before its surface is destroyed.
        public func destroy() {
            cacao_wayland_status_item_window_destroy(window)
            window = nil
        }

        deinit { destroy() }
    }

    /// Makes a window, by its surface (a `struct wl_surface *`), the one
    /// under a status item whose rectangle on the screen is given, in
    /// points from the top left. `onDismiss` hears a click somewhere else,
    /// on the thread that reads the display's events.
    public func place(surface: UnsafeMutableRawPointer, x: Int32, y: Int32, width: Int32, height: Int32,
                      onDismiss: @escaping () -> Void) -> Window? {
        Window(manager: manager, surface: surface, x: x, y: y, width: width, height: height, onDismiss: onDismiss)
    }
}

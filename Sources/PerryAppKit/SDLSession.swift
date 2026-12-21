import CPerryGeometry
import CSDL3
import Glibc
import SDL3Swift

// SDL3's display and start-up, as AppKit's windows, events, cursor and
// screens need them. SDL's video starts when the first window or screen is
// asked for, so nothing needs a display before. SDL's window coordinates
// are AppKit's points: a window's pixels per coordinate is its backing
// scale.

enum SDLSession {
    /// Before SDL starts: its renderer makes its GL contexts through EGL.
    /// The video driver the environment names (PortMaster sets
    /// SDL_VIDEODRIVER=wayland) is taken out of the environment, as UIKit
    /// does, and reaches Perry's SDL as a hint: an app's own SDL reads the
    /// environment too.
    static func prepareEnvironment() {
        setenv("SDL_VIDEO_FORCE_EGL", "1", 0)
        _ = videoDriver
    }

    nonisolated(unsafe) static let videoDriver: String? = {
        var driver: String?
        for name in ["SDL_VIDEO_DRIVER", "SDL_VIDEODRIVER"] {
            if let value = getenv(name) {
                driver = driver ?? String(cString: value)
                unsetenv(name)
            }
        }
        return driver
    }()

    /// Whether there is a display to open windows on: DISPLAY or
    /// WAYLAND_DISPLAY, unless PERRY_APPKIT_DISPLAY is 0. An Android app
    /// always has one: its activity's.
    static var wanted: Bool {
        #if !os(Android)
        guard getenv("DISPLAY") != nil || getenv("WAYLAND_DISPLAY") != nil else { return false }
        #endif
        if let setting = getenv("PERRY_APPKIT_DISPLAY"), String(cString: setting) == "0" { return false }
        return true
    }

    /// Whether SDL's video started, once it was asked to.
    nonisolated(unsafe) private(set) static var started: Bool?

    /// The windows' Wayland app ID and X11 class: the app's bundle
    /// identifier, keeping the characters a desktop file's name may have,
    /// so the desktop's menu bar finds the app's menu by it; nil without one.
    static let appID: String? = {
        guard let identifier = NSBundle.main().infoObject(forKey: "CFBundleIdentifier")?.stringValue else { return nil }
        let kept = String(identifier.map { $0.isASCII && ($0.isLetter || $0.isNumber || "._-".contains($0)) ? $0 : "_" })
        return kept.isEmpty ? nil : kept
    }()

    /// SDL's video started, once; false without a display. The main menu
    /// is served to the desktop's menu bar from then.
    static func start() -> Bool {
        if let started { return started }
        prepareEnvironment()
        var result = false
        if wanted {
            if let videoDriver { SDL.setHint("SDL_VIDEO_DRIVER", videoDriver) }
            if let appID { SDL.setHint("SDL_APP_ID", appID) }
            // An app the dock goes on showing isn't ended by its last
            // window closing; its delegate may still ask for that.
            if DockTile.keepsRunning { SDL.setHint("SDL_QUIT_ON_LAST_WINDOW_CLOSE", "0") }
            do {
                try SDL.initialize(subSystems: [.video])
                result = true
            } catch {
                appKitWarning("no SDL3 video (\(error)); windows are not shown")
            }
        }
        started = result
        if result { DesktopMenus.start() }
        return result
    }

    /// The primary display's bounds and usable bounds, in window
    /// coordinates, top-left origin; and its pixels per coordinate and
    /// refresh rate.
    struct Display {
        var bounds: CGRect
        var usable: CGRect
        var density: CGFloat
        var refreshRate: Double

        /// What apps are told the density is: no Mac's is over 2, and an
        /// app that picks its images by it may have none for more.
        var backingScale: CGFloat { min(density, 2) }
    }

    private static func rect(_ rect: SDLRect) -> CGRect {
        CGRect(x: CGFloat(rect.x), y: CGFloat(rect.y), width: CGFloat(rect.width), height: CGFloat(rect.height))
    }

    /// Whether SDL gives windows in pixels, at density 1, and the screen's
    /// scale as the display's content scale: Android's SDL, and X11's, whose
    /// scale is the desktop's (Xft.dpi, as GNOME sets it for Xwayland). A
    /// Mac's, and a Wayland window's with high pixel density, are points.
    static var pixelCoordinates: Bool {
        #if os(Android)
        true
        #else
        if let pixelCoordinatesFound { return pixelCoordinatesFound }
        guard start() else { return false }
        let found = SDL_GetCurrentVideoDriver().map { String(cString: $0) } == "x11"
        pixelCoordinatesFound = found
        return found
        #endif
    }
    nonisolated(unsafe) private static var pixelCoordinatesFound: Bool?

    /// SDL's coordinates per point: the screen's scale where SDL's
    /// coordinates are pixels.
    static var coordinateScale: CGFloat {
        pixelCoordinates ? max(Screens.display.density, 1) : 1
    }

    static func primary() -> Display? {
        guard start() else { return nil }
        let display = SDLVideoDisplay.primary
        guard display.rawValue != 0, let bounds = try? display.bounds else { return nil }
        let usable = (try? display.usableBounds) ?? bounds
        var density: CGFloat = 1, rate = 60.0
        if let mode = try? SDLDisplayMode(display: display) {
            if mode.pixelDensity > 0 { density = CGFloat(mode.pixelDensity) }
            if mode.refreshRate > 0 { rate = mode.refreshRate }
        }
        if pixelCoordinates {
            // Points are SDL's pixels over the screen's scale.
            let scale = CGFloat(max(display.contentScale, 1))
            func points(_ rect: CGRect) -> CGRect {
                CGRect(x: rect.minX / scale, y: rect.minY / scale, width: rect.width / scale, height: rect.height / scale)
            }
            return Display(bounds: points(rect(bounds)), usable: points(rect(usable)), density: scale, refreshRate: rate)
        }
        return Display(bounds: rect(bounds), usable: rect(usable), density: density, refreshRate: rate)
    }
}

//
//  AppKitColors.swift
//  OpenSwiftUI
//
//  Status: Perry's implementation
//
//  The AppKit color conversions Mac apps call: `Color.init(_: NSColor)`,
//  `Color.init(nsColor:)` and `NSColor.init(_: Color)`. Perry's SwiftUI for
//  x86_64 is built for Mac Catalyst, where AppKit can't be imported, so
//  these are defined under the names macOS's SwiftUI exports them by and
//  reach Perry's NSColor through the Objective-C runtime.
//
//  A color made from an NSColor keeps the NSColor and asks it for its
//  CGColor each time it is resolved, in the appearance of the environment's
//  color scheme, so a dynamic or system color follows light and dark as it
//  does on a Mac. An NSColor made from a color is that NSColor again when the
//  color came from one, a constant color when the color has a static
//  CGColor, and otherwise a dynamic color that resolves the color in each
//  appearance it is drawn in.

#if targetEnvironment(macCatalyst)
public import Foundation
public import OpenSwiftUICore
import Darwin

// MARK: - Color from NSColor

/// A color from an AppKit color, which it resolves in each environment.
struct PerryAppKitColor: ColorProvider {
    let object: AnyObject

    static func == (lhs: PerryAppKitColor, rhs: PerryAppKitColor) -> Bool {
        lhs.object === rhs.object
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(ObjectIdentifier(object))
    }

    func resolve(in environment: EnvironmentValues) -> Color.Resolved {
        var resolved = Color.Resolved.clear
        AppKitColors.withAppearance(dark: environment.colorScheme == .dark) {
            if let cgColor = AppKitColors.cgColor(of: object) {
                resolved = Color.Resolved(cgColor)
            }
        }
        return resolved
    }

    var colorDescription: String { "NSColor" }
}

private func perryColor(_ color: AnyObject) -> Color {
    Color(provider: PerryAppKitColor(object: color))
}

/// `Color.init(_: NSColor)`.
@_silgen_name("$s7SwiftUI5ColorVyACSo7NSColorCcfC")
public func _perryColorFromNSColor(_ color: __owned AnyObject) -> Color {
    perryColor(color)
}

/// `Color.init(_: NSColor)`, as an extension of SwiftUICore's Color.
@_silgen_name("$s7SwiftUI5ColorVAAEyACSo7NSColorCcfC")
public func _perryColorFromNSColorExtension(_ color: __owned AnyObject) -> Color {
    perryColor(color)
}

/// `Color.init(nsColor:)`.
@_silgen_name("$s7SwiftUI5ColorV02nsC0ACSo7NSColorC_tcfC")
public func _perryColorFromNSColorLabeled(nsColor color: __owned AnyObject) -> Color {
    perryColor(color)
}

/// `Color.init(nsColor:)`, as an extension of SwiftUICore's Color.
@_silgen_name("$s7SwiftUI5ColorVAAE02nsC0ACSo7NSColorC_tcfC")
public func _perryColorFromNSColorLabeledExtension(nsColor color: __owned AnyObject) -> Color {
    perryColor(color)
}

// MARK: - NSColor from Color

/// `NSColor.init(_: Color)`. The initializer's NSColor metatype, passed as
/// `self`, isn't needed: the color is always an NSColor.
@_silgen_name("$sSo7NSColorC7SwiftUIEyAbC5ColorVcfC")
public func _perryNSColorFromColor(_ color: __owned Color) -> AnyObject {
    if let appKit = color.provider.as(PerryAppKitColor.self) {
        return appKit.object
    }
    if let cgColor = color.provider.staticColor, let made = AppKitColors.color(cgColor: cgColor) {
        return made
    }
    let provider: @convention(block) (AnyObject?) -> AnyObject? = { appearance in
        var environment = EnvironmentValues()
        environment.colorScheme = appearance.map(AppKitColors.isDark) == true ? .dark : .light
        return AppKitColors.color(cgColor: color.resolve(in: environment).cgColor)
    }
    if let made = AppKitColors.dynamicColor(provider) {
        return made
    }
    preconditionFailure("NSColor is not available")
}

// MARK: - Messages to AppKit

private enum AppKitColors {
    static let messenger = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "objc_msgSend")!

    static func send<T>(as type: T.Type) -> T {
        unsafeBitCast(messenger, to: type)
    }

    static var colorClass: AnyObject? { NSClassFromString("NSColor").map { $0 as AnyObject } }

    /// The color's CGColor, resolved in the current appearance.
    static func cgColor(of color: AnyObject) -> CGColor? {
        typealias Get = @convention(c) (AnyObject, Selector) -> Unmanaged<CGColor>?
        return send(as: Get.self)(color, NSSelectorFromString("CGColor"))?.takeUnretainedValue()
    }

    /// `+[NSColor colorWithCGColor:]`.
    static func color(cgColor: CGColor) -> AnyObject? {
        typealias Make = @convention(c) (AnyObject, Selector, CGColor) -> Unmanaged<AnyObject>?
        guard let colorClass else { return nil }
        return send(as: Make.self)(colorClass, NSSelectorFromString("colorWithCGColor:"), cgColor)?.takeUnretainedValue()
    }

    /// `+[NSColor colorWithName:dynamicProvider:]`.
    static func dynamicColor(_ provider: @escaping @convention(block) (AnyObject?) -> AnyObject?) -> AnyObject? {
        typealias Make = @convention(c) (AnyObject, Selector, AnyObject?, AnyObject) -> Unmanaged<AnyObject>?
        guard let colorClass else { return nil }
        let block = unsafeBitCast(provider, to: AnyObject.self)
        return send(as: Make.self)(colorClass, NSSelectorFromString("colorWithName:dynamicProvider:"), nil, block)?.takeUnretainedValue()
    }

    /// Whether an NSAppearance is a dark one, by its name.
    static func isDark(_ appearance: AnyObject) -> Bool {
        typealias Get = @convention(c) (AnyObject, Selector) -> Unmanaged<AnyObject>?
        typealias UTF8 = @convention(c) (AnyObject, Selector) -> UnsafePointer<CChar>?
        guard let name = send(as: Get.self)(appearance, NSSelectorFromString("name"))?.takeUnretainedValue(),
              let utf8 = send(as: UTF8.self)(name, NSSelectorFromString("UTF8String")) else { return false }
        return String(cString: utf8).contains("Dark")
    }

    /// Runs `body` with the light or dark Aqua appearance current, as
    /// drawing in it does.
    static func withAppearance(dark: Bool, _ body: @escaping () -> Void) {
        typealias Named = @convention(c) (AnyObject, Selector, AnyObject) -> Unmanaged<AnyObject>?
        typealias Perform = @convention(c) (AnyObject, Selector, AnyObject) -> Void
        guard let appearanceClass = NSClassFromString("NSAppearance") else { return body() }
        let name = (dark ? "NSAppearanceNameDarkAqua" : "NSAppearanceNameAqua") as NSString
        guard let appearance = send(as: Named.self)(appearanceClass as AnyObject, NSSelectorFromString("appearanceNamed:"), name)?.takeUnretainedValue() else {
            return body()
        }
        let block: @convention(block) () -> Void = body
        send(as: Perform.self)(appearance, NSSelectorFromString("performAsCurrentDrawingAppearance:"), unsafeBitCast(block, to: AnyObject.self))
    }
}
#endif

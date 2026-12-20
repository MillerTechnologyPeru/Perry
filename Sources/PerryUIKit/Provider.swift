import CPerryGeometry
import Glibc
import PerryCoreTextShared
import PerryInterface
import PerryObjCInterop

// libPerryUIKit: the provider for UIKit.framework. PerryProviderPlugin
// generates its perry_provider_startup and perry_provider_symbol from the
// module's Objective-C declarations; this file adds the provider's own
// steps. UIKit is a client of libobjc's C API and of Foundation's classes,
// which the loader starts first, and draws with CoreGraphics' C API. Its
// views are backed by QuartzCore's layers, which start before it.

private let libobjc = "/usr/lib/libobjc.A.dylib"

/// Before the generated startup defines UIKit's classes: binds libobjc's C
/// API and checks Foundation is running.
func providerWillStart(_ info: perry_startup_info) -> Bool {
    guard info.version >= 2, let lookup = info.lookup_symbol else { return false }
    MainProgram.platform = info.version >= 4 && info.main_platform != 0 ? info.main_platform : nil
    #if arch(x86_64)
    AppTextAlignment.intelMac = MainProgram.isMac
    #endif
    // Before the app's code runs.
    SDLSetup.prepareEnvironment()
    func symbol(_ library: String, _ name: String) -> UnsafeMutableRawPointer? {
        library.withCString { library in name.withCString { lookup(library, $0) } }
    }
    let loaded = ObjCRuntime.load { symbol(libobjc, $0) }
    guard loaded, Classes.named("NSString") != nil else {
        uikitFatal("UIKit needs libPerryobjc and libPerryFoundation, which are missing or incomplete")
    }
    Methods.implementation = symbol(libobjc, "_class_getMethodImplementation").map { unsafeBitCast($0, to: Methods.Implementation.self) }
    CoreTextEngine.host = UIKitCoreTextHost(lookup: symbol)
    guard Methods.implementation != nil, CG.load(symbol) else {
        uikitFatal("UIKit needs libPerryCoreGraphics, which is missing or incomplete")
    }
    guard Updates.load(symbol) else { uikitFatal("UIKit needs libdispatch's main queue") }
    if let create = symbol("/usr/lib/system/libdispatch.dylib", "_os_log_create") {
        MobileTimerLog.create = unsafeBitCast(create, to: MobileTimerLog.Create.self)
    }
    Display.load(symbol)
    guard QuartzCore.load(symbol) else { uikitFatal("UIKit needs libPerryQuartzCore, which is missing or incomplete") }
    Accessibility.load { symbol(libobjc, $0) }
    AssetCatalog.load(symbol)
    #if !arch(arm)
    // A Mac app's WebKit, Auto Layout, paragraph styles and MetalKit view
    // are AppKit's; UIKit, there for its CoreText and the rest of MetalKit,
    // keeps its own classes of those under names of its own. So does a Mac
    // Catalyst app with an AppKit bridge, where AppKit's provider has
    // defined them already. armv7 runs only iOS apps.
    if MainProgram.platform == 1 || Classes.named("NSLayoutAnchor") != nil {
        let appKitClasses = ["WKContentWorld", "WKHTTPCookieStore", "WKNavigation", "WKPreferences", "WKProcessPool",
                             "WKUserContentController", "WKUserScript", "WKWebView", "WKWebViewConfiguration", "WKScriptMessage",
                             "WKWebpagePreferences", "WKWebsiteDataStore",
                             "NSLayoutConstraint", "NSLayoutAnchor", "NSLayoutXAxisAnchor", "NSLayoutYAxisAnchor", "NSLayoutDimension",
                             "NSParagraphStyle", "NSMutableParagraphStyle", "NSTextTab", "MTKView"]
        for name in appKitClasses { ObjCRuntime.privateClassNames[name] = "PerryUIKit" + name }
        // A Mac Catalyst app's code is UIKit code: by name, these are UIKit's.
        if MainProgram.platform == 6 {
            for name in appKitClasses { ObjCRuntime.setClassAlias(name, to: "PerryUIKit" + name) }
        }
    }
    #endif
    return true
}

/// The app's main executable.
enum MainProgram {
    /// Its platform, the loader's reading of its load commands, when it has one.
    nonisolated(unsafe) static var platform: UInt32?
    /// A Mac program: a macOS one (PLATFORM_MACOS, 1) or a Mac Catalyst one
    /// (PLATFORM_MACCATALYST, 6).
    static var isMac: Bool { platform == 1 || platform == 6 }
    /// UIUserInterfaceIdiom: phone 0 for an iOS app. A Mac Catalyst app is
    /// mac 5 when it is made for the Mac's own look (device family 6), and
    /// pad 1 when it is an iPad app scaled for the Mac.
    static let idiom: Int = {
        guard isMac else { return 0 }
        let families = NSBundle.main().infoObject(forKey: "UIDeviceFamily")?.as(NSArray.self)?.elements.map { $0.sendIntegerValue() } ?? []
        return families.contains(6) ? 5 : 1
    }()
}

/// UIKit's numeric and structure constants, which the loader asks for
/// while binding images, before the provider starts.
func providerSymbol(_ name: String) -> UnsafeMutableRawPointer? {
    if name == "_UIApp" { return UnsafeMutableRawPointer(Application.slot) }
    return Constants.values[name] ?? UpdateSequence.constants[name] ?? GLES.symbol(name) ?? CoreTextEngine.constant(name)
}

// MobileTimer supplies numeric categories. The dispatch provider interns
// logs by subsystem and category for the lifetime of the process.
private enum MobileTimerLog {
    typealias Create = @convention(c) (UnsafePointer<CChar>, UnsafePointer<CChar>) -> UnsafeMutableRawPointer?
    nonisolated(unsafe) static var create: Create?
}

@c(_MTLogForCategory)
public func MTLogForCategory(_ category: Int32) -> UnsafeMutableRawPointer? {
    MobileTimerLog.create?("com.apple.mobiletimer", String(category))
}

@c(_MTUIIsPhoneIdiom) public func MTUIIsPhoneIdiom() -> Bool { MainProgram.idiom == 0 }
@c(_MTUIIsPadIdiom) public func MTUIIsPadIdiom() -> Bool { MainProgram.idiom == 1 }
@c(_MTIdiomIpad) public func MTIdiomIpad() -> Bool { MTUIIsPadIdiom() }
@c(_MTUIMainScreenScale) public func MTUIMainScreenScale() -> CGFloat { Screen.scale }
@c(_MTUIRoundToPixel) public func MTUIRoundToPixel(_ points: CGFloat) -> CGFloat {
    (points * Screen.scale).rounded() / Screen.scale
}

@c(_MTUILocationCoordinate2DMake)
public func MTUILocationCoordinate2DMake(_ latitude: Double, _ longitude: Double) -> CLLocationCoordinate2D {
    CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
}

@c(__UITableViewDefaultSectionCornerRadiusForTraitCollection)
public func tableSectionCornerRadius(_ traits: UnsafeMutableRawPointer?) -> CGFloat { ListMetrics.cornerRadius }

enum Constants {
    /// Storage for each constant, made once.
    nonisolated(unsafe) static let values: [String: UnsafeMutableRawPointer] = {
        func value<T>(_ value: T) -> UnsafeMutableRawPointer {
            let storage = UnsafeMutablePointer<T>.allocate(capacity: 1)
            storage.initialize(to: value)
            return UnsafeMutableRawPointer(storage)
        }
        return [
            "_kMTAlarmDefaultSnoozeDuration": value(MTAlarm.defaultSnoozeDuration),
            "_UIScrollViewDecelerationRateNormal": value(CGFloat(0.998)),
            "_UIScrollViewDecelerationRateFast": value(CGFloat(0.99)),
            "_UITableViewAutomaticDimension": value(CGFloat(-1)),
            "_UIViewNoIntrinsicMetric": value(CGFloat(-1)),
            "_UIEdgeInsetsZero": value(UIEdgeInsets.zero),
            // Four CGFloats, as UIEdgeInsets (top, leading, bottom, trailing).
            "_NSDirectionalEdgeInsetsZero": value(UIEdgeInsets.zero),
            // A sheet's detent value when the detent is inactive: CGFLOAT_MAX.
            "_UISheetPresentationControllerDetentInactive": value(CGFloat.greatestFiniteMagnitude),
            // A display corner radius trait no display has set.
            "__UITraitCollectionDisplayCornerRadiusUnspecified": value(CGFloat(-1)),
            "_UIOffsetZero": value(CGSize.zero),
            "_UIWindowLevelNormal": value(CGFloat(0)),
            "_UIWindowLevelStatusBar": value(CGFloat(1000)),
            "_UIWindowLevelAlert": value(CGFloat(2000)),
            "_UIBackgroundTaskInvalid": value(UInt(0)),
            // UIAccessibilityNotifications.
            "_GEOAlmanacAltitudeSunset": value(Double(-0.833)),
            "_UIAccessibilityScreenChangedNotification": value(UInt32(1000)),
            "_UIAccessibilityLayoutChangedNotification": value(UInt32(1001)),
            "_UIAccessibilityAnnouncementNotification": value(UInt32(1008)),
            "_UILayoutFittingCompressedSize": value(CGSize.zero),
            "_UILayoutFittingExpandedSize": value(CGSize(width: 1e7, height: 1e7)),
            "_UIFontWeightUltraLight": value(CGFloat(-0.8)),
            "_UIFontWeightThin": value(CGFloat(-0.6)),
            "_UIFontWeightLight": value(CGFloat(-0.4)),
            "_UIFontWeightRegular": value(CGFloat(0)),
            "_UIFontWeightMedium": value(CGFloat(0.23)),
            "_UIFontWeightSemibold": value(CGFloat(0.3)),
            "_UIFontWeightBold": value(CGFloat(0.4)),
            "_UIFontWeightHeavy": value(CGFloat(0.56)),
            "_UIFontWeightBlack": value(CGFloat(0.62)),
            // UIAccessibilityTraits.
            "_UIAccessibilityTraitToggleButton": value(UInt64(1 << 53)),
            "_UIAccessibilityTraitNone": value(UInt64(0)),
            "_UIAccessibilityTraitButton": value(UInt64(1 << 0)),
            "_UIAccessibilityTraitLink": value(UInt64(1 << 1)),
            "_UIAccessibilityTraitImage": value(UInt64(1 << 2)),
            "_UIAccessibilityTraitSelected": value(UInt64(1 << 3)),
            "_UIAccessibilityTraitPlaysSound": value(UInt64(1 << 4)),
            "_UIAccessibilityTraitKeyboardKey": value(UInt64(1 << 5)),
            "_UIAccessibilityTraitStaticText": value(UInt64(1 << 6)),
            "_UIAccessibilityTraitSummaryElement": value(UInt64(1 << 7)),
            "_UIAccessibilityTraitNotEnabled": value(UInt64(1 << 8)),
            "_UIAccessibilityTraitUpdatesFrequently": value(UInt64(1 << 9)),
            "_UIAccessibilityTraitSearchField": value(UInt64(1 << 10)),
            "_UIAccessibilityTraitStartsMediaSession": value(UInt64(1 << 11)),
            "_UIAccessibilityTraitAdjustable": value(UInt64(1 << 12)),
            "_UIAccessibilityTraitAllowsDirectInteraction": value(UInt64(1 << 13)),
            "_UIAccessibilityTraitCausesPageTurn": value(UInt64(1 << 14)),
            "_UIAccessibilityTraitTabBar": value(UInt64(1 << 15)),
            "_UIAccessibilityTraitHeader": value(UInt64(1 << 16)),
            "_UICollectionViewFlowLayoutAutomaticSize": value(CGSize(width: CGFloat.greatestFiniteMagnitude,
                                                                     height: CGFloat.greatestFiniteMagnitude)),
            "_GLKMatrix4Identity": value(GLKMath.identity4),
            "_GLKMatrix3Identity": value(GLKMath.identity3),
            "_GLKQuaternionIdentity": value(GLKQuaternion(q: (0, 0, 0, 1))),
        ]
    }()
}

/// Reports a fatal error the way UIKit's assertions do, and aborts.
func uikitFatal(_ message: String) -> Never {
    let line = "perry: UIKit: *** \(message)\n"
    line.withCString { _ = write(2, $0, strlen($0)) }
    abort()
}

enum Classes {
    /// The class named `name`, if one is registered.
    static func named(_ name: String) -> ObjCClass? {
        name.withCString { ObjCRuntime.functions.getClass($0) }.map(ObjCClass.init)
    }
}

/// No assistive settings are on.
/// The element VoiceOver has focused: none.
@c(_UIAccessibilityFocusedElement) public func UIAccessibilityFocusedElement(_ assistiveTechnologyIdentifier: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? { nil }
/// Guided Access cannot be started: the request fails.
@c(_UIAccessibilityRequestGuidedAccessSession)
public func UIAccessibilityRequestGuidedAccessSession(_ enable: Bool, _ completion: UnsafeMutableRawPointer?) {
    guard let completion else { return }
    // A block's invoke function follows its isa, flags and reserved words.
    let invoke = completion.load(fromByteOffset: MemoryLayout<Int>.size + 8, as: UnsafeRawPointer.self)
    unsafeBitCast(invoke, to: (@convention(c) (UnsafeMutableRawPointer, Bool) -> Void).self)(completion, false)
}

/// A frame and a path in screen coordinates: the screen is the window's, so
/// they are the view's own.
@DarwinC("_UIAccessibilityConvertFrameToScreenCoordinates")
public func UIAccessibilityConvertFrameToScreenCoordinates(_ rect: CGRect, _ view: UnsafeMutableRawPointer?) -> CGRect { rect }
@c(_UIAccessibilityConvertPathToScreenCoordinates)
public func UIAccessibilityConvertPathToScreenCoordinates(_ path: UnsafeMutableRawPointer?, _ view: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? { path }
/// Accessibility's: the text cursor blinks.
@c(_AXPrefersNonBlinkingTextInsertionIndicator) public func AXPrefersNonBlinkingTextInsertionIndicator() -> Bool { false }
@c(_UIAccessibilityIsBoldTextEnabled) public func UIAccessibilityIsBoldTextEnabled() -> Bool { false }
@c(_UIAccessibilityIsGuidedAccessEnabled) public func UIAccessibilityIsGuidedAccessEnabled() -> Bool { false }
@c(_UIAccessibilityIsVoiceOverRunning) public func UIAccessibilityIsVoiceOverRunning() -> Bool { false }
@c(_UIAccessibilityIsSwitchControlRunning) public func UIAccessibilityIsSwitchControlRunning() -> Bool { false }
@c(_UIAccessibilityIsReduceMotionEnabled) public func UIAccessibilityIsReduceMotionEnabled() -> Bool { false }
@c(_UIAccessibilityIsReduceTransparencyEnabled) public func UIAccessibilityIsReduceTransparencyEnabled() -> Bool { false }
@c(_UIAccessibilityIsInvertColorsEnabled) public func UIAccessibilityIsInvertColorsEnabled() -> Bool { false }
@c(_UIAccessibilityButtonShapesEnabled) public func UIAccessibilityButtonShapesEnabled() -> Bool { false }
@c(_UIAccessibilityPrefersCrossFadeTransitions) public func UIAccessibilityPrefersCrossFadeTransitions() -> Bool { false }
@c(_UIAccessibilityIsAssistiveTouchRunning) public func UIAccessibilityIsAssistiveTouchRunning() -> Bool { false }
@c(_UIAccessibilityIsClosedCaptioningEnabled) public func UIAccessibilityIsClosedCaptioningEnabled() -> Bool { false }
@c(_UIAccessibilityIsGrayscaleEnabled) public func UIAccessibilityIsGrayscaleEnabled() -> Bool { false }
@c(_UIAccessibilityIsMonoAudioEnabled) public func UIAccessibilityIsMonoAudioEnabled() -> Bool { false }
@c(_UIAccessibilityIsShakeToUndoEnabled) public func UIAccessibilityIsShakeToUndoEnabled() -> Bool { false }
@c(_UIAccessibilityIsSpeakScreenEnabled) public func UIAccessibilityIsSpeakScreenEnabled() -> Bool { false }
@c(_UIAccessibilityIsSpeakSelectionEnabled) public func UIAccessibilityIsSpeakSelectionEnabled() -> Bool { false }
@c(_UIAccessibilityDarkerSystemColorsEnabled) public func UIAccessibilityDarkerSystemColorsEnabled() -> Bool { false }
@c(_UIAccessibilityIsOnOffSwitchLabelsEnabled) public func UIAccessibilityIsOnOffSwitchLabelsEnabled() -> Bool { false }
/// Videos play by themselves, as they do unless the setting is turned off.
@c(_UIAccessibilityIsVideoAutoplayEnabled) public func UIAccessibilityIsVideoAutoplayEnabled() -> Bool { true }
/// UIAccessibilityHearingDeviceEar: no hearing device is paired.
@c(_UIAccessibilityHearingDevicePairedEar) public func UIAccessibilityHearingDevicePairedEar() -> UInt { 0 }
@c(_UIAccessibilityShouldDifferentiateWithoutColor)
public func UIAccessibilityShouldDifferentiateWithoutColor() -> Bool { false }

/// libAccessibility's settings, which UIKit and SwiftUI read: all off.
@c(__AXSCommandAndControlEnabled) public func _AXSCommandAndControlEnabled() -> UInt8 { 0 }
@c(__AXSFullKeyboardAccessEnabled) public func _AXSFullKeyboardAccessEnabled() -> UInt8 { 0 }
@c(__AXSEnhanceTextLegibilityEnabled)
public func AXSEnhanceTextLegibilityEnabled() -> UInt8 { UIAccessibilityIsBoldTextEnabled() ? 1 : 0 }
@c(__AXDarkenSystemColors)
public func AXDarkenSystemColors() -> UInt8 { UIAccessibilityDarkerSystemColorsEnabled() ? 1 : 0 }
@c(__AXSInvertColorsEnabled)
public func AXSInvertColorsEnabled() -> UInt8 { UIAccessibilityIsInvertColorsEnabled() ? 1 : 0 }
@c(__AXSDifferentiateWithoutColorEnabled)
public func AXSDifferentiateWithoutColorEnabled() -> UInt8 { UIAccessibilityShouldDifferentiateWithoutColor() ? 1 : 0 }
@c(__AXSEnhanceBackgroundContrastEnabled)
public func AXSEnhanceBackgroundContrastEnabled() -> UInt8 { UIAccessibilityIsReduceTransparencyEnabled() ? 1 : 0 }
@c(__AXSReduceMotionEnabled)
public func AXSReduceMotionEnabled() -> UInt8 { UIAccessibilityIsReduceMotionEnabled() ? 1 : 0 }
@c(__AXSReduceMotionReduceSlideTransitionsEnabled)
public func AXSReduceMotionReduceSlideTransitionsEnabled() -> UInt8 { UIAccessibilityPrefersCrossFadeTransitions() ? 1 : 0 }
@c(__AXSButtonShapesEnabled)
public func AXSButtonShapesEnabled() -> UInt8 { UIAccessibilityButtonShapesEnabled() ? 1 : 0 }
@c(__AXSVoiceOverTouchEnabled)
public func AXSVoiceOverTouchEnabled() -> UInt8 { UIAccessibilityIsVoiceOverRunning() ? 1 : 0 }
@c(__AXSAssistiveTouchScannerEnabled)
public func AXSAssistiveTouchScannerEnabled() -> UInt8 { UIAccessibilityIsSwitchControlRunning() ? 1 : 0 }
@c(_AXReduceHighlightingEffectsEnabled)
public func AXReduceHighlightingEffectsEnabled() -> Bool { false }
@c(__AXSHoverTextEnabled) public func _AXSHoverTextEnabled() -> UInt8 { 0 }
@c(__AXSIncreaseButtonLegibility) public func _AXSIncreaseButtonLegibility() -> UInt8 { 0 }
@c(__AXSUseSingleSystemColor) public func _AXSUseSingleSystemColor() -> UInt8 { 0 }
@c(__AXSPrefersHorizontalTextLayout) public func _AXSPrefersHorizontalTextLayout() -> UInt8 { 0 }
@c(__AXSPhotosensitiveMitigationEnabled) public func _AXSPhotosensitiveMitigationEnabled() -> UInt8 { 0 }

/// The default content size category used by UIApplication and its traits.
@c(__AXSCopyPreferredContentSizeCategoryName)
public func AXSCopyPreferredContentSizeCategoryName() -> UnsafeMutableRawPointer? {
    ObjCRuntime.retain(ContentSizeCategories.UIContentSizeCategoryLarge.objCArgument())
}

/// Accessibility.framework's Assistive Access, the simplified interface: off.
@c(_AXAssistiveAccessEnabled) public func AXAssistiveAccessEnabled() -> Bool { false }

/// Accessibility's Swift AccessibilitySettings.animatedImagesEnabled: images
/// animate, as they do unless the setting turns them off.
@_silgen_name("_$sSo21AccessibilitySettingsV0A0E21animatedImagesEnabledSbvgZ")
public func AccessibilitySettingsAnimatedImagesEnabled() -> Bool { true }

/// void UIAccessibilityPostNotification(UIAccessibilityNotifications, id):
/// there is no assistive technology to tell.
@c(_UIAccessibilityPostNotification)
public func UIAccessibilityPostNotification(_ notification: UInt32, _ argument: UnsafeMutableRawPointer?) {}

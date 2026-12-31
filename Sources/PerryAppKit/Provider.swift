#if canImport(AndroidLogging)
import AndroidLogging
#endif
import CPerryGeometry
import Glibc
import PerryCoreTextShared
import PerryInterface
import PerryObjCInterop

// libPerryAppKit: the provider for AppKit.framework, for macOS apps. Its
// application runs the app's event loop over an SDL3 window per NSWindow,
// whose events become NSEvents; its views are backed by QuartzCore's
// layers, which QuartzCore composites into the window as it does UIKit's.
// PerryProviderPlugin generates the entry points from the module's
// Objective-C declarations; this file binds libobjc, libdispatch,
// CoreFoundation's run loop and QuartzCore first.

private let libobjc = "/usr/lib/libobjc.A.dylib"
private let libdispatch = "/usr/lib/system/libdispatch.dylib"
private let coreFoundation = "/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation"
private let foundation = "/System/Library/Frameworks/Foundation.framework/Versions/C/Foundation"
let quartzCore = "/System/Library/Frameworks/QuartzCore.framework/QuartzCore"

func providerWillStart(_ info: perry_startup_info) -> Bool {
    guard info.version >= 2, let lookup = info.lookup_symbol else { return false }
    func symbol(_ library: String, _ name: String) -> UnsafeMutableRawPointer? {
        library.withCString { library in name.withCString { lookup(library, $0) } }
    }
    // Before the app's code runs, as an app's own SDL reads the environment.
    SDLSession.prepareEnvironment()
    // Foundation's classes, which a Carbon app that links neither Cocoa
    // nor Foundation has no other reason to load.
    _ = symbol(foundation, "_NSLog")
    guard ObjCRuntime.load({ symbol(libobjc, $0) }), ObjCRuntime.functions.getClass("NSString") != nil else {
        appKitFatal("AppKit needs libPerryobjc and libPerryFoundation, which are missing or incomplete")
    }
    Methods.implementation = symbol(libobjc, "_class_getMethodImplementation").map { unsafeBitCast($0, to: Methods.Implementation.self) }
    Symbols.lookup = symbol
    CoreTextEngine.host = AppKitCoreTextHost()
    guard Methods.implementation != nil, Dispatch.load({ symbol(libdispatch, $0) }) else {
        appKitFatal("AppKit needs libdispatch's main queue")
    }
    guard RunLoop.load({ symbol(coreFoundation, $0) }) else { appKitFatal("AppKit needs CoreFoundation's run loop") }
    BlockingRelease.load { symbol("/usr/lib/libSystem.B.dylib", $0) }
    guard QuartzCore.load({ symbol(quartzCore, $0) }) else {
        appKitFatal("AppKit needs libPerryQuartzCore, which is missing or incomplete")
    }
    return true
}

/// A Mac Catalyst app has an application before its code runs: UIKit's, an
/// NSApplication its AppKit bridge reads through NSApp (WhatsApp's asks it
/// whether the app is active). The app is UIKit's to run, so this one is
/// only made, and is active as the app is.
func providerDidStart(_ info: perry_startup_info) {
    // Zed registers its window and input view dynamically and looks up
    // their protocols by name before creating either class.
    for name in ["NSDraggingSource", "NSTextInputClient"] where ObjCRuntime.protocolObject(name) == nil {
        ObjCRuntime.defineProtocol(named: name, adopting: [], methods: [])
    }
    // Menu delegates can be created at runtime, before a menu exists.
    let flag = Bool.objCTypeEncoding
    let index = Int.objCTypeEncoding
    ObjCRuntime.defineProtocol(named: "NSMenuDelegate", adopting: ["NSObject"], methods: [
        .init("menuNeedsUpdate:", types: "v@:@", isRequired: false),
        .init("menuHasKeyEquivalent:forEvent:target:action:", types: flag + "@:@@^@^:", isRequired: false),
        .init("numberOfItemsInMenu:", types: index + "@:@", isRequired: false),
        .init("menu:updateItem:atIndex:shouldCancel:", types: flag + "@:@@" + index + flag, isRequired: false),
        .init("menuWillOpen:", types: "v@:@", isRequired: false),
        .init("menuDidClose:", types: "v@:@", isRequired: false),
        .init("menu:willHighlightItem:", types: "v@:@@", isRequired: false),
        .init("confinementRectForMenu:onScreen:", types: CGRect.objCTypeEncoding + "@:@@", isRequired: false),
    ])
    NSAlert.registerLegacyConstructor()
    NSGradient.registerColorsAndLocations()
    StandInClasses.register()
    // The desktop's appearance, read in the background from here.
    Appearances.follow()
    // PLATFORM_MACCATALYST.
    guard info.version >= 4, info.main_platform == 6, let cls = Classes.named("NSApplication") else { return }
    _ = Send.object(cls.pointer, "sharedApplication")
    App.shared?.active = true
    Dispatch.onMain { DockTile.loadPlugIn() }
}

/// AppKit's structure constants, which the loader asks for while binding
/// images.
func providerSymbol(_ name: String) -> UnsafeMutableRawPointer? {
    StructureConstants.values[name] ?? StandInClasses.symbol(name) ?? CoreTextEngine.constant(name)
}

enum StructureConstants {
    nonisolated(unsafe) static let values: [String: UnsafeMutableRawPointer] = {
        func value<T>(_ value: T) -> UnsafeMutableRawPointer {
            let storage = UnsafeMutablePointer<T>.allocate(capacity: 1)
            storage.initialize(to: value)
            return UnsafeMutableRawPointer(storage)
        }
        return [
            // NSAppKitVersionNumber: macOS 14's.
            "_NSAppKitVersionNumber": value(Double(2487)),
        ]
    }()
}

/// The application, as the NSApp global holds it; and the string constants
/// apps read.
@ObjCConstants
enum Constants {
    /// Set when the shared application is made.
    nonisolated(unsafe) static let NSApp: UnsafeMutableRawPointer? = nil
    /// Interface Builder's identifier for Cocoa documents' target runtime.
    static let IBCocoaFramework = "IBCocoaFramework"
    static let kISImageDescriptorHomeScreen = "com.apple.IconServices.ImageDescriptor.HomeScreen"
    static let kISImageDescriptorTableUIName = "com.apple.IconServices.ImageDescriptor.TableUIName"
    static let kISImageDescriptorSpotlight = "com.apple.IconServices.ImageDescriptor.Spotlight"
    /// The keys of -[NSBundle loadNibFile:externalNameTable:withZone:]'s table.
    static let NSNibOwner = "NSOwner"
    static let NSNibTopLevelObjects = "NSTopLevelObjects"
    /// The names a nib gives its main, font, help, services, windows and
    /// recent documents menus.
    static let NSAppleMenuName = "_NSAppleMenu"
    static let NSMainMenuName = "_NSMainMenu"
    static let NSFontMenuName = "_NSFontMenu"
    static let NSHelpMenuName = "_NSHelpMenu"
    static let NSServicesMenuName = "_NSServicesMenu"
    static let NSWindowsMenuName = "_NSWindowsMenu"
    static let NSRecentDocumentsMenuName = "_NSRecentDocumentsMenu"
    static let _NSMainMenuName = "_NSMainMenu"
    static let _NSFontMenuName = "_NSFontMenu"
    static let _NSHelpMenuName = "_NSHelpMenu"
    static let _NSServicesMenuName = "_NSServicesMenu"
    static let _NSWindowsMenuName = "_NSWindowsMenu"
    static let _NSRecentDocumentsMenuName = "_NSRecentDocumentsMenu"
    /// NSViewAnimation's dictionary keys and effects.
    static let NSViewAnimationTargetKey = "NSViewAnimationTargetKey"
    static let NSViewAnimationStartFrameKey = "NSViewAnimationStartFrameKey"
    static let NSViewAnimationEndFrameKey = "NSViewAnimationEndFrameKey"
    static let NSViewAnimationEffectKey = "NSViewAnimationEffectKey"
    static let NSViewAnimationFadeInEffect = "NSViewAnimationFadeInEffect"
    static let NSViewAnimationFadeOutEffect = "NSViewAnimationFadeOutEffect"
    static let NSApplicationDidFinishLaunchingNotification = "NSApplicationDidFinishLaunchingNotification"
    static let NSApplicationWillFinishLaunchingNotification = "NSApplicationWillFinishLaunchingNotification"
    static let NSApplicationDidBecomeActiveNotification = "NSApplicationDidBecomeActiveNotification"
    static let NSApplicationWillBecomeActiveNotification = "NSApplicationWillBecomeActiveNotification"
    static let NSApplicationDidResignActiveNotification = "NSApplicationDidResignActiveNotification"
    static let NSApplicationWillResignActiveNotification = "NSApplicationWillResignActiveNotification"
    static let NSApplicationWillTerminateNotification = "NSApplicationWillTerminateNotification"
    static let NSApplicationDidHideNotification = "NSApplicationDidHideNotification"
    static let NSApplicationDidUnhideNotification = "NSApplicationDidUnhideNotification"
    static let NSApplicationDidChangeOcclusionStateNotification = "NSApplicationDidChangeOcclusionStateNotification"
    static let NSApplicationDidChangeScreenParametersNotification = "NSApplicationDidChangeScreenParametersNotification"
    static let NSApplicationLaunchUserNotificationKey = "NSApplicationLaunchUserNotificationKey"
    static let NSApplicationLaunchIsDefaultLaunchKey = "NSApplicationLaunchIsDefaultLaunchKey"
    static let NSFullScreenModeAllScreens = "NSFullScreenModeAllScreens"
    static let NSWindowDidBecomeKeyNotification = "NSWindowDidBecomeKeyNotification"
    // Toolbar items AppKit provides, by identifier: Apple's values.
    static let NSToolbarFlexibleSpaceItemIdentifier = "NSToolbarFlexibleSpaceItem"
    static let NSToolbarSpaceItemIdentifier = "NSToolbarSpaceItem"
    static let NSToolbarSeparatorItemIdentifier = "NSToolbarSeparatorItem"
    static let NSToolbarShowColorsItemIdentifier = "NSToolbarShowColorsItem"
    static let NSToolbarShowFontsItemIdentifier = "NSToolbarShowFontsItem"
    static let NSToolbarPrintItemIdentifier = "NSToolbarPrintItem"
    static let NSToolbarCustomizeToolbarItemIdentifier = "NSToolbarCustomizeToolbarItem"
    static let NSToolbarToggleSidebarItemIdentifier = "NSToolbarToggleSidebarItemIdentifier"
    static let NSToolbarSidebarTrackingSeparatorItemIdentifier = "NSToolbarSidebarTrackingSeparatorItemIdentifier"
    static let NSToolbarToggleInspectorItemIdentifier = "NSToolbarToggleInspectorItemIdentifier"
    static let NSToolbarInspectorTrackingSeparatorItemIdentifier = "NSToolbarInspectorTrackingSeparatorItemIdentifier"
    static let NSToolbarCloudSharingItemIdentifier = "NSToolbarCloudSharingItemIdentifier"
    static let NSWindowDidResignKeyNotification = "NSWindowDidResignKeyNotification"
    static let NSWindowDidBecomeMainNotification = "NSWindowDidBecomeMainNotification"
    static let NSWindowDidResignMainNotification = "NSWindowDidResignMainNotification"
    static let NSWindowDidResizeNotification = "NSWindowDidResizeNotification"
    static let NSWindowDidMoveNotification = "NSWindowDidMoveNotification"
    static let NSWindowWillCloseNotification = "NSWindowWillCloseNotification"
    static let NSWindowDidChangeScreenNotification = "NSWindowDidChangeScreenNotification"
    static let NSWindowDidOrderOnScreenNotification = "NSWindowDidOrderOnScreenNotification"
    static let _NSWindowDidBecomeVisible = "_NSWindowDidBecomeVisible"
    static let _NSToolbarItemDragType = "_NSToolbarItemDragType"
    static let _NSWindowDidChangeWindowNumber = "_NSWindowDidChangeWindowNumber"
    static let NSWindowDidChangeBackingPropertiesNotification = "NSWindowDidChangeBackingPropertiesNotification"
    static let NSWindowDidEnterFullScreenNotification = "NSWindowDidEnterFullScreenNotification"
    static let NSWindowDidExitFullScreenNotification = "NSWindowDidExitFullScreenNotification"
    static let NSWindowWillEnterFullScreenNotification = "NSWindowWillEnterFullScreenNotification"
    static let NSWindowWillExitFullScreenNotification = "NSWindowWillExitFullScreenNotification"
    static let NSWindowDidMiniaturizeNotification = "NSWindowDidMiniaturizeNotification"
    static let NSWindowDidDeminiaturizeNotification = "NSWindowDidDeminiaturizeNotification"
    static let NSWindowDidChangeOcclusionStateNotification = "NSWindowDidChangeOcclusionStateNotification"
    static let NSViewFrameDidChangeNotification = "NSViewFrameDidChangeNotification"
    static let NSViewBoundsDidChangeNotification = "NSViewBoundsDidChangeNotification"
    static let NSModalPanelRunLoopMode = "NSModalPanelRunLoopMode"
    static let NSEventTrackingRunLoopMode = "NSEventTrackingRunLoopMode"
    static let NSPasteboardTypeString = "public.utf8-plain-text"
    static let NSPasteboardTypeURL = "public.url"
    static let NSPasteboardTypeFileURL = "public.file-url"
    static let NSPasteboardTypePNG = "public.png"
    static let NSPasteboardTypeTIFF = "public.tiff"
    static let NSPasteboardTypeRTF = "public.rtf"
    static let NSPasteboardTypeHTML = "public.html"
    static let NSPasteboardTypeTabularText = "public.utf8-tab-separated-values-text"
    static let NSPasteboardTypeColor = "com.apple.cocoa.pasteboard.color"
    static let NSPasteboardNameGeneral = "Apple CFPasteboard general"
    static let NSPasteboardNameFind = "Apple CFPasteboard find"
    static let NSPasteboardNameDrag = "Apple CFPasteboard drag"
    static let NSGeneralPboard = "Apple CFPasteboard general"
    static let NSFindPboard = "Apple CFPasteboard find"
    static let NSDragPboard = "Apple CFPasteboard drag"
    static let NSStringPboardType = "NSStringPboardType"
    static let NSFilenamesPboardType = "NSFilenamesPboardType"
    static let NSURLPboardType = "Apple URL pasteboard type"
    static let NSTableViewSelectionDidChangeNotification = "NSTableViewSelectionDidChangeNotification"
    static let NSTableViewCurrentRowSizeStyleDidChange = "_NSTableViewCurrentRowSizeStyleDidChange"
    static let NSTableViewSelectionIsChangingNotification = "NSTableViewSelectionIsChangingNotification"
    static let NSTableViewColumnDidResizeNotification = "NSTableViewColumnDidResizeNotification"
    static let NSTableViewColumnDidMoveNotification = "NSTableViewColumnDidMoveNotification"
    static let NSOutlineViewSelectionDidChangeNotification = "NSOutlineViewSelectionDidChangeNotification"
    static let NSOutlineViewItemDidExpandNotification = "NSOutlineViewItemDidExpandNotification"
    static let NSOutlineViewItemDidCollapseNotification = "NSOutlineViewItemDidCollapseNotification"
    static let NSOutlineViewItemWillExpandNotification = "NSOutlineViewItemWillExpandNotification"
    static let NSOutlineViewItemWillCollapseNotification = "NSOutlineViewItemWillCollapseNotification"
    static let NSControlTextDidChangeNotification = "NSControlTextDidChangeNotification"
    static let NSControlTextDidBeginEditingNotification = "NSControlTextDidBeginEditingNotification"
    static let NSControlTextDidEndEditingNotification = "NSControlTextDidEndEditingNotification"
    static let NSUnderlineStyleAttributeName = "NSUnderline"
    static let NSStrikethroughStyleAttributeName = "NSStrikethrough"
    static let NSKernAttributeName = "NSKern"
    static let NSBaselineOffsetAttributeName = "NSBaselineOffset"
    static let NSShadowAttributeName = "NSShadow"
    static let NSToolTipAttributeName = "NSToolTip"
    static let NSCursorAttributeName = "NSCursor"
    static let NSObliquenessAttributeName = "NSObliqueness"
    static let NSAttachmentAttributeName = "NSAttachment"
    static let NSStrokeColorAttributeName = "NSStrokeColor"
    static let NSStrokeWidthAttributeName = "NSStrokeWidth"
    static let NSUnderlineColorAttributeName = "NSUnderlineColor"
    static let NSSuperscriptAttributeName = "NSSuperScript"
    static let NSLigatureAttributeName = "NSLigature"
    static let NSFontAttributeNameAlias = "NSFont"
    static let NSFontWeightTrait = "NSCTFontWeightTrait"
    // NSFontWeight values, CoreText's.
    static let NSFontWeightUltraLight: CGFloat = -0.8
    static let NSFontWeightThin: CGFloat = -0.6
    static let NSFontWeightLight: CGFloat = -0.4
    static let NSFontWeightRegular: CGFloat = 0
    static let NSFontWeightMedium: CGFloat = 0.23
    static let NSFontWeightSemibold: CGFloat = 0.3
    static let NSFontWeightBold: CGFloat = 0.4
    static let NSFontWeightHeavy: CGFloat = 0.56
    static let NSFontWeightBlack: CGFloat = 0.62
    /// A view's intrinsic size in a dimension it has none in.
    static let NSViewNoIntrinsicMetric: CGFloat = -1
    // The gray levels of NSColor's white component.
    static let NSBlack: CGFloat = 0
    static let NSDarkGray: CGFloat = 1.0 / 3
    static let NSLightGray: CGFloat = 2.0 / 3
    static let NSWhite: CGFloat = 1
    static let NSFontSymbolicTrait = "NSCTFontSymbolicTrait"
    static let NSFontTraitsAttribute = "NSCTFontTraitsAttribute"
    static let NSFontFamilyAttribute = "NSFontFamilyAttribute"
    static let NSFontDescriptorSystemDesignDefault = "NSCTFontUIFontDesignDefault"
    static let NSFontDescriptorSystemDesignMonospaced = "NSCTFontUIFontDesignMonospaced"
    static let NSFontDescriptorSystemDesignSerif = "NSCTFontUIFontDesignSerif"
    static let NSFontDescriptorSystemDesignRounded = "NSCTFontUIFontDesignRounded"
    static let NSFontNameAttribute = "NSFontNameAttribute"
    static let NSFontSizeAttribute = "NSFontSizeAttribute"
    static let NSViewControllerDidChangeNotification = "NSViewControllerDidChangeNotification"
    static let NSWindowWillMoveNotification = "NSWindowWillMoveNotification"
    static let NSWindowWillMiniaturizeNotification = "NSWindowWillMiniaturizeNotification"
    static let NSWindowDidExposeNotification = "NSWindowDidExposeNotification"
    static let NSWindowDidUpdateNotification = "NSWindowDidUpdateNotification"
    static let NSApplicationWillHideNotification = "NSApplicationWillHideNotification"
    static let NSApplicationWillUnhideNotification = "NSApplicationWillUnhideNotification"
    static let NSApplicationWillUpdateNotification = "NSApplicationWillUpdateNotification"
    static let NSApplicationDidUpdateNotification = "NSApplicationDidUpdateNotification"
    static let NSSplitViewDidResizeSubviewsNotification = "NSSplitViewDidResizeSubviewsNotification"
    static let NSSplitViewWillResizeSubviewsNotification = "NSSplitViewWillResizeSubviewsNotification"
    static let NSTextDidChangeNotification = "NSTextDidChangeNotification"
    static let NSTextDidBeginEditingNotification = "NSTextDidBeginEditingNotification"
    static let NSTextDidEndEditingNotification = "NSTextDidEndEditingNotification"
    static let NSPopUpButtonWillPopUpNotification = "NSPopUpButtonWillPopUpNotification"
    static let NSPopUpButtonCellWillPopUpNotification = "NSPopUpButtonCellWillPopUpNotification"
    static let NSMenuDidChangeItemNotification = "NSMenuDidChangeItemNotification"
    static let NSMenuWillSendActionNotification = "NSMenuWillSendActionNotification"
    static let NSMenuDidSendActionNotification = "NSMenuDidSendActionNotification"
    static let NSMenuDidBeginTrackingNotification = "NSMenuDidBeginTrackingNotification"
    static let NSMenuDidEndTrackingNotification = "NSMenuDidEndTrackingNotification"
    static let NSSystemColorsDidChangeNotification = "NSSystemColorsDidChangeNotification"
    static let NSPreferredScrollerStyleDidChangeNotification = "NSPreferredScrollerStyleDidChangeNotification"
    static let NSAppearanceNameAqua = "NSAppearanceNameAqua"
    static let NSAppearanceNameDarkAqua = "NSAppearanceNameDarkAqua"
    static let NSAppearanceNameLightContent = "NSAppearanceNameLightContent"
    static let NSAppearanceNameVibrantLight = "NSAppearanceNameVibrantLight"
    static let NSAppearanceNameVibrantDark = "NSAppearanceNameVibrantDark"
    static let NSAppearanceNameTouchBar = "NSAppearanceNameFunctionRow"
    static let NSAppearanceNameAccessibilityHighContrastAqua = "NSAppearanceNameAccessibilityAqua"
    static let NSAppearanceNameAccessibilityHighContrastDarkAqua = "NSAppearanceNameAccessibilityDarkAqua"
    static let NSAppearanceNameAccessibilityHighContrastVibrantLight = "NSAppearanceNameAccessibilityVibrantLight"
    static let NSAppearanceNameAccessibilityHighContrastVibrantDark = "NSAppearanceNameAccessibilityVibrantDark"
    static let NSFontTextStyleLargeTitle = "UICTFontTextStyleTitle0"
    static let NSFontTextStyleTitle1 = "UICTFontTextStyleTitle1"
    static let NSFontTextStyleTitle2 = "UICTFontTextStyleTitle2"
    static let NSFontTextStyleTitle3 = "UICTFontTextStyleTitle3"
    static let NSFontTextStyleHeadline = "UICTFontTextStyleHeadline"
    static let NSFontTextStyleSubheadline = "UICTFontTextStyleSubhead"
    static let NSFontTextStyleBody = "UICTFontTextStyleBody"
    static let NSFontTextStyleCallout = "UICTFontTextStyleCallout"
    static let NSFontTextStyleFootnote = "UICTFontTextStyleFootnote"
    static let NSFontTextStyleCaption1 = "UICTFontTextStyleCaption1"
    static let NSFontTextStyleCaption2 = "UICTFontTextStyleCaption2"
    static let NSImageNameActionTemplate = "NSActionTemplate"
    static let NSImageNameIconViewTemplate = "NSIconViewTemplate"
    static let NSImageNameListViewTemplate = "NSListViewTemplate"
    static let NSImageNameAddTemplate = "NSAddTemplate"
    static let NSImageNameRemoveTemplate = "NSRemoveTemplate"
    static let NSImageNameRefreshTemplate = "NSRefreshTemplate"
    static let NSImageNameStopProgressTemplate = "NSStopProgressTemplate"
    static let NSImageNameQuickLookTemplate = "NSQuickLookTemplate"
    static let NSImageNameStopProgressFreestandingTemplate = "NSStopProgressFreestandingTemplate"
    static let NSImageNameGoLeftTemplate = "NSGoLeftTemplate"
    static let NSImageNameGoRightTemplate = "NSGoRightTemplate"
    static let NSImageNameMultipleDocuments = "NSMultipleDocuments"
    static let NSImageNameNetwork = "NSNetwork"
    static let NSImageNameComputer = "NSComputer"
    static let NSImageNameInfo = "NSInfo"
    static let NSImageNameFolder = "NSFolder"
    static let NSImageNameStatusAvailable = "NSStatusAvailable"
    static let NSImageNameStatusNone = "NSStatusNone"
    static let NSImageNameStatusUnavailable = "NSStatusUnavailable"
    static let NSImageNameStatusPartiallyAvailable = "NSStatusPartiallyAvailable"
    static let NSImageNameMenuOnStateTemplate = "NSMenuOnStateTemplate"
    static let NSImageNameShareTemplate = "NSShareTemplate"
    static let NSImageNameGoForwardTemplate = "NSGoForwardTemplate"
    static let NSImageNameGoBackTemplate = "NSGoBackTemplate"
    static let NSImageNameLockLockedTemplate = "NSLockLockedTemplate"
    static let NSImageNameLockUnlockedTemplate = "NSLockUnlockedTemplate"
    static let NSImageNameFollowLinkFreestandingTemplate = "NSFollowLinkFreestandingTemplate"
    static let NSImageNameRevealFreestandingTemplate = "NSRevealFreestandingTemplate"
    static let NSAuthorDocumentAttribute = "NSAuthorDocumentAttribute"
    static let NSBottomMarginDocumentAttribute = "BottomMargin"
    static let NSCommentDocumentAttribute = "NSCommentDocumentAttribute"
    static let NSCompanyDocumentAttribute = "NSCompanyDocumentAttribute"
    static let NSConvertedDocumentAttribute = "Converted"
    static let NSCopyrightDocumentAttribute = "NSCopyrightDocumentAttribute"
    static let NSDocFormatTextDocumentType = "NSDocFormat"
    static let NSEditorDocumentAttribute = "NSEditorDocumentAttribute"
    static let NSExcludedElementsDocumentAttribute = "ExcludedElements"
    static let NSKeywordsDocumentAttribute = "NSKeywordsDocumentAttribute"
    static let NSLeftMarginDocumentAttribute = "LeftMargin"
    static let NSOfficeOpenXMLTextDocumentType = "NSOfficeOpenXML"
    static let NSOpenDocumentTextDocumentType = "NSOpenDocument"
    static let NSPaperSizeDocumentAttribute = "PaperSize"
    static let NSPasteboardNameFont = "Apple CFPasteboard font"
    static let NSPasteboardNameRuler = "Apple CFPasteboard ruler"
    static let NSPrefixSpacesDocumentAttribute = "PrefixSpaces"
    static let NSReadOnlyDocumentAttribute = "ReadOnly"
    static let NSRightMarginDocumentAttribute = "RightMargin"
    static let NSScrollViewDidLiveScrollNotification = "NSScrollViewDidLiveScrollNotification"
    static let NSSubjectDocumentAttribute = "NSSubjectDocumentAttribute"
    static let NSTextViewDidChangeTypingAttributesNotification = "NSTextViewDidChangeTypingAttributesNotification"
    static let NSTitleDocumentAttribute = "NSTitleDocumentAttribute"
    static let NSTopMarginDocumentAttribute = "TopMargin"
    static let NSViewModeDocumentAttribute = "ViewMode"
    static let NSViewSizeDocumentAttribute = "ViewSize"
    static let NSViewZoomDocumentAttribute = "ViewZoom"
    static let NSWebArchiveTextDocumentType = "NSWebArchive"
    static let NSWordMLTextDocumentType = "NSWordML"
    static let NSDocumentTypeDocumentAttribute = "DocumentType"
    static let NSHTMLTextDocumentType = "NSHTML"
    static let NSPlainTextDocumentType = "NSPlainText"
    static let NSRTFTextDocumentType = "NSRTF"
    static let NSCharacterEncodingDocumentAttribute = "CharacterEncoding"
    static let NSFontAttributeName = "NSFont"
    static let NSForegroundColorAttributeName = "NSColor"
    static let NSBackgroundColorAttributeName = "NSBackgroundColor"
    static let NSParagraphStyleAttributeName = "NSParagraphStyle"
    static let NSLinkAttributeName = "NSLink"
    static let NSImageNameTouchBarGoBackTemplate = "NSTouchBarGoBackTemplate"
    static let NSImageNameTouchBarGoForwardTemplate = "NSTouchBarGoForwardTemplate"
    static let NSImageNameTouchBarPlayTemplate = "NSTouchBarPlayTemplate"
    static let NSImageNameTouchBarPauseTemplate = "NSTouchBarPauseTemplate"
    static let NSImageNameCaution = "NSCaution"
    static let NSImageNameApplicationIcon = "NSApplicationIcon"
    static let NSTouchBarItemIdentifierFixedSpaceSmall = "NSTouchBarItemIdentifierFixedSpaceSmall"
    static let NSTouchBarItemIdentifierFixedSpaceLarge = "NSTouchBarItemIdentifierFixedSpaceLarge"
    static let NSTouchBarItemIdentifierFlexibleSpace = "NSTouchBarItemIdentifierFlexibleSpace"
    static let NSTouchBarItemIdentifierOtherItemsProxy = "NSTouchBarItemIdentifierOtherItemsProxy"
    static let NSWorkspaceDidActivateApplicationNotification = "NSWorkspaceDidActivateApplicationNotification"
    static let NSWorkspaceDidWakeNotification = "NSWorkspaceDidWakeNotification"
    static let NSWorkspaceWillSleepNotification = "NSWorkspaceWillSleepNotification"
    static let NSDeviceResolution = "NSDeviceResolution"
    static let NSDeviceSize = "NSDeviceSize"
    static let NSDeviceIsScreen = "NSDeviceIsScreen"
    static let NSDeviceColorSpaceName = "NSDeviceColorSpaceName"
    static let NSCalibratedRGBColorSpace = "NSCalibratedRGBColorSpace"
    static let NSDeviceRGBColorSpace = "NSDeviceRGBColorSpace"
    static let NSDeviceBlackColorSpace = "NSDeviceBlackColorSpace"
    static let NSCalibratedBlackColorSpace = "NSCalibratedBlackColorSpace"
    static let NSCustomColorSpace = "NSCustomColorSpace"
    static let NSPatternColorSpace = "NSPatternColorSpace"
    static let NSNamedColorSpace = "NSNamedColorSpace"
    static let NSDeviceCMYKColorSpace = "NSDeviceCMYKColorSpace"
    static let NSDeviceWhiteColorSpace = "NSDeviceWhiteColorSpace"
    static let NSCalibratedWhiteColorSpace = "NSCalibratedWhiteColorSpace"
}

/// The application object, also kept in NSApp.
enum App {
    nonisolated(unsafe) static var shared: NSApplication? {
        didSet { ObjCConstantExports.shared.slot("NSApp")?.pointee = shared?.objcObject }
    }
}

func appKitFatal(_ message: String) -> Never {
    let line = "perry: AppKit: *** \(message)\n"
    line.withCString { _ = write(2, $0, strlen($0)) }
    abort()
}

func appKitWarning(_ message: String) {
    #if canImport(AndroidLogging)
    try? AndroidLogger(tag: "Perry", priority: .warning).log("perry: AppKit: \(message)")
    #else
    let line = "perry: AppKit: \(message)\n"
    line.withCString { _ = write(2, $0, strlen($0)) }
    #endif
}

/// PERRY_APPKIT_TRACE: events and window changes, as they happen.
enum Trace {
    nonisolated(unsafe) static let enabled = getenv("PERRY_APPKIT_TRACE") != nil
    static func log(_ message: @autoclosure () -> String) {
        if enabled { appKitWarning(message()) }
    }

    /// A view tree, a line a view: its class, frame, and whether it is
    /// hidden, layer-backed and drawing.
    static func describe(_ view: NSView, depth: Int = 0) -> String {
        let flags = (view.hidden ? " hidden" : "") + (view.layer == nil ? " no-layer" : "") + (view.draws ? " draws" : "")
            + (view.autoresizingMask != 0 ? " mask \(view.autoresizingMask)" : "") + (view.autoresizesSubviews ? "" : " fixed-subviews")
        let frame = view.frame
        // A text view's storage, and how much text it shows.
        let text = view.as(NSTextView.self).map { textView in
            let storageClass = textView.storage.flatMap { Send.object(Send.object($0.objcObject, "class"), "description") }
                .map { String(objCArgument: $0) } ?? "none"
            return " text \(storageClass) \(textView.string.utf16.count) chars"
        } ?? ""
        var line = String(repeating: "  ", count: depth + 1)
            + "\(view.describedByObject() ?? "?") (\(frame.minX), \(frame.minY), \(frame.width), \(frame.height))\(flags)\(text)\n"
        for subview in view.subviews { line += describe(subview, depth: depth + 1) }
        return line
    }
}

// MARK: - libdispatch and CoreFoundation's run loop

/// Symbols of other libraries, by install name, for what AppKit binds
/// when it first needs it.
enum Symbols {
    nonisolated(unsafe) static var lookup: ((String, String) -> UnsafeMutableRawPointer?)?

    static func symbol(_ library: String, _ name: String) -> UnsafeMutableRawPointer? { lookup?(library, name) }
}

enum Dispatch {
    typealias Function = @convention(c) (UnsafeMutableRawPointer?) -> Void
    typealias Async = @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, Function) -> Void
    typealias After = @convention(c) (UInt64, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, Function) -> Void
    typealias Time = @convention(c) (UInt64, Int64) -> UInt64
    nonisolated(unsafe) static var async: Async!
    nonisolated(unsafe) static var main: UnsafeMutableRawPointer!
    nonisolated(unsafe) static var afterFunction: After?
    nonisolated(unsafe) static var sync: Async?
    /// The main thread, which loads AppKit before the app's code runs.
    nonisolated(unsafe) static var mainThread = pthread_self()
    nonisolated(unsafe) static var time: Time?
    /// Global blocks' isa, _NSConcreteGlobalBlock.
    nonisolated(unsafe) static var globalBlockClass: UnsafeMutableRawPointer?
    /// libdispatch's _dispatch_get_main_queue_port_4CF: the descriptor that
    /// becomes readable when the main queue has work.
    nonisolated(unsafe) static var mainQueuePort: (@convention(c) () -> Int32)?

    static func load(_ lookup: (String) -> UnsafeMutableRawPointer?) -> Bool {
        guard let async = lookup("_dispatch_async_f"), let main = lookup("__dispatch_main_q") else { return false }
        self.async = unsafeBitCast(async, to: Async.self)
        self.main = main
        afterFunction = lookup("perry_native_dispatch_after_f").map { unsafeBitCast($0, to: After.self) }
        sync = lookup("_dispatch_sync_f").map { unsafeBitCast($0, to: Async.self) }
        mainThread = pthread_self()
        time = lookup("perry_native_dispatch_time").map { unsafeBitCast($0, to: Time.self) }
        globalBlockClass = lookup("__NSConcreteGlobalBlock")
        mainQueuePort = lookup("__dispatch_get_main_queue_port_4CF").map { unsafeBitCast($0, to: (@convention(c) () -> Int32).self) }
        return true
    }

    /// Waits up to `seconds` for the main queue to have work, or sleeps
    /// that long without its port: so that a block another thread waits
    /// for with dispatch_sync runs as soon as it's queued.
    static func waitForMainQueue(_ seconds: Double) {
        guard let port = mainQueuePort?(), port >= 0 else {
            usleep(UInt32(seconds * 1_000_000))
            return
        }
        var poller = pollfd(fd: port, events: Int16(POLLIN), revents: 0)
        _ = poll(&poller, 1, Int32(max(1, (seconds * 1000).rounded())))
    }

    /// Runs `body` on the main queue `nanoseconds` from now; at once, on
    /// the main queue's next turn, without dispatch_after.
    static func after(nanoseconds: Int64, _ body: @escaping () -> Void) {
        guard let afterFunction, let time else { return onMain(body) }
        afterFunction(time(0, nanoseconds), main, Unmanaged.passRetained(Work(body)).toOpaque(), run)
    }

    private final class Work {
        let body: () -> Void
        init(_ body: @escaping () -> Void) { self.body = body }
    }

    private static let run: Function = { context in
        guard let context else { return }
        ObjCRuntime.autoreleasepool { Unmanaged<Work>.fromOpaque(context).takeRetainedValue().body() }
    }

    static func onMain(_ body: @escaping () -> Void) { async(main, Unmanaged.passRetained(Work(body)).toOpaque(), run) }

    /// Whether this is the process's main thread.
    static var isMainThread: Bool { pthread_equal(pthread_self(), mainThread) != 0 }

    /// Runs `body` on the main thread and waits for it: at once on the
    /// main thread, else on the main queue.
    static func onMainAndWait(_ body: @escaping () -> Void) {
        guard !isMainThread, let sync else { return body() }
        sync(main, Unmanaged.passRetained(Work(body)).toOpaque(), run)
    }
}

/// The main run loop, which AppKit runs between events: timers, the main
/// queue and performs.
enum RunLoop {
    /// Foundation's CFRunLoopRunInMode as providers call it, with Swift's
    /// types (perry_native_, which @DarwinC exports beside Darwin's entry).
    typealias RunInMode = @convention(c) (UnsafeMutableRawPointer?, Double, Bool) -> Int32
    nonisolated(unsafe) static var runInMode: RunInMode!
    /// kCFRunLoopDefaultMode's slot, read when the loop runs: Foundation
    /// fills it at its start.
    nonisolated(unsafe) static var defaultModeSlot: UnsafeMutableRawPointer?
    private typealias Main = @convention(c) () -> UnsafeMutableRawPointer?
    private typealias AddCommonMode = @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> Void
    nonisolated(unsafe) private static var main: Main?
    nonisolated(unsafe) private static var addCommonMode: AddCommonMode?

    static func load(_ lookup: (String) -> UnsafeMutableRawPointer?) -> Bool {
        guard let run = lookup("perry_native_CFRunLoopRunInMode") else { return false }
        runInMode = unsafeBitCast(run, to: RunInMode.self)
        defaultModeSlot = lookup("_kCFRunLoopDefaultMode")
        main = lookup("_CFRunLoopGetMain").map { unsafeBitCast($0, to: Main.self) }
        addCommonMode = lookup("_CFRunLoopAddCommonMode").map { unsafeBitCast($0, to: AddCommonMode.self) }
        return true
    }

    static func prepareApplicationModes() {
        guard let loop = main?() else { return }
        for name in [Constants.NSModalPanelRunLoopMode, Constants.NSEventTrackingRunLoopMode] {
            let mode = NSObject.string(name)
            addCommonMode?(loop, mode.objcObject)
        }
    }

    /// kCFRunLoopRunFinished: nothing to run.
    static let finished: Int32 = 1

    /// Runs the run loop for up to `seconds`, returning after one source;
    /// whether anything was there to run.
    @discardableResult
    static func run(for seconds: Double, mode: NSObject? = nil) -> Bool {
        let name = mode?.objcObject ?? defaultModeSlot?.load(as: UnsafeMutableRawPointer?.self)
        return runInMode(name, max(seconds, 0), true) != finished
    }
}

/// Method lookups, to tell whether a class overrides a method.
enum Methods {
    typealias Implementation = @convention(c) (UnsafeMutableRawPointer?, UnsafeRawPointer?) -> UnsafeRawPointer?
    nonisolated(unsafe) static var implementation: Implementation!

    /// Whether `object`'s class implements `selector` other than as `base`
    /// does.
    static func overrides(_ object: UnsafeMutableRawPointer, _ selector: String, of base: UnsafeMutableRawPointer) -> Bool {
        let sel = ObjCRuntime.selector(selector)
        return implementation(ObjCRuntime.objectClass(object), sel) != implementation(base, sel)
    }
}

/// Monotonic seconds, and the time since boot an NSEvent's timestamp is.
enum Clock {
    static var now: Double {
        var time = timespec()
        clock_gettime(CLOCK_MONOTONIC, &time)
        return Double(time.tv_sec) + Double(time.tv_nsec) / 1e9
    }

    /// CFAbsoluteTime: seconds since 2001.
    static var absolute: Double {
        var time = timespec()
        clock_gettime(CLOCK_REALTIME, &time)
        return Double(time.tv_sec) + Double(time.tv_nsec) / 1e9 - 978_307_200
    }
}

/// Calling blocks AppKit is handed, and making the ones it hands out.
enum Blocks {
    /// A block of one integer argument, and an object after it, that runs
    /// `body` the first time it is called: a global block (Block_copy
    /// leaves it as it is) with `body` in the words after its descriptor.
    /// Its memory stays, as the code given it may keep it.
    static func make(_ body: @escaping (Int, UnsafeMutableRawPointer?) -> Void) -> UnsafeMutableRawPointer {
        final class Body {
            var run: ((Int, UnsafeMutableRawPointer?) -> Void)?
            init(_ run: @escaping (Int, UnsafeMutableRawPointer?) -> Void) { self.run = run }
        }
        let invoke: @convention(c) (UnsafeMutableRawPointer, Int, UnsafeMutableRawPointer?) -> Void = { block, value, object in
            let body = Unmanaged<Body>.fromOpaque(block.load(fromByteOffset: 32, as: UnsafeRawPointer.self)).takeUnretainedValue()
            guard let run = body.run else { return }
            body.run = nil
            run(value, object)
        }
        let descriptor = UnsafeMutableRawPointer.allocate(byteCount: 16, alignment: 8)
        descriptor.storeBytes(of: 0, as: UInt.self)
        descriptor.storeBytes(of: 40, toByteOffset: 8, as: UInt.self)
        let block = UnsafeMutableRawPointer.allocate(byteCount: 40, alignment: 8)
        block.storeBytes(of: Dispatch.globalBlockClass, as: UnsafeMutableRawPointer?.self)
        block.storeBytes(of: Int32(1 << 28), toByteOffset: 8, as: Int32.self)   // BLOCK_IS_GLOBAL
        block.storeBytes(of: Int32(0), toByteOffset: 12, as: Int32.self)
        block.storeBytes(of: unsafeBitCast(invoke, to: UnsafeRawPointer.self), toByteOffset: 16, as: UnsafeRawPointer.self)
        block.storeBytes(of: UnsafeRawPointer(descriptor), toByteOffset: 24, as: UnsafeRawPointer.self)
        block.storeBytes(of: UnsafeRawPointer(Unmanaged.passRetained(Body(body)).toOpaque()), toByteOffset: 32, as: UnsafeRawPointer.self)
        return block
    }

    static func call(_ block: ObjCBlock) {
        typealias Invoke = @convention(c) (UnsafeMutableRawPointer) -> Void
        block.function(as: Invoke.self)(block.object)
    }

    static func call(_ block: ObjCBlock, _ argument: Int) {
        typealias Invoke = @convention(c) (UnsafeMutableRawPointer, Int) -> Void
        block.function(as: Invoke.self)(block.object, argument)
    }

    static func call(_ block: ObjCBlock, _ argument: UnsafeMutableRawPointer?) {
        typealias Invoke = @convention(c) (UnsafeMutableRawPointer, UnsafeMutableRawPointer?) -> Void
        block.function(as: Invoke.self)(block.object, argument)
    }

    static func call(_ block: ObjCBlock, _ first: UnsafeMutableRawPointer?, _ second: UnsafeMutableRawPointer?) {
        typealias Invoke = @convention(c) (UnsafeMutableRawPointer, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> Void
        block.function(as: Invoke.self)(block.object, first, second)
    }
}

// MARK: - Foundation, as this provider calls it

#if _pointerBitWidth(_32)
public typealias CGFloat = Float
#else
public typealias CGFloat = Double
#endif

extension NSObject {
    @ObjCMethod("new") func newInstance() -> NSObject
    @ObjCMethod("alloc") func allocated() -> NSObject
    @ObjCMethod("init") func initialized() -> NSObject
    @ObjCMethod("description") func describedByObject() -> String?
    @ObjCMethod("timeIntervalSinceReferenceDate") func sendTimeIntervalSinceReferenceDate() -> Double
    var stringValue: String { String(objCArgument: objcObject) }
}

extension ObjCClass {
    var object: NSObject { NSObject(pointer) }
}

enum Classes {
    /// The class named `name`, if one is registered.
    static func named(_ name: String) -> ObjCClass? {
        name.withCString { ObjCRuntime.functions.getClass($0) }.map(ObjCClass.init)
    }
}

@ObjCWrapper("NSArray")
class NSArray: NSObject {
    @ObjCMethod("count") func count() -> UInt
    @ObjCMethod("objectAtIndex:") func object(at index: UInt) -> NSObject
    @ObjCMethod("objectEnumerator") func objectEnumerator() -> NSObject

    var elements: [NSObject] { (0..<count()).map { object(at: $0) } }
}

@ObjCWrapper("NSMutableArray")
class NSMutableArray: NSArray {
    @ObjCClassMethod("array") static func empty() -> NSMutableArray
    @ObjCMethod("addObject:") func add(_ object: NSObject)

    static func of(_ objects: [NSObject]) -> NSMutableArray {
        let array = empty()
        objects.forEach(array.add)
        return array
    }
}

@ObjCWrapper("NSDictionary")
class NSDictionary: NSObject {
    @ObjCMethod("objectForKey:") func object(forKey key: String) -> NSObject?
}

@ObjCWrapper("NSMutableDictionary")
class NSMutableDictionary: NSDictionary {
    @ObjCClassMethod("dictionary") static func empty() -> NSMutableDictionary
    @ObjCMethod("setObject:forKey:") func set(_ object: NSObject, forKey key: String)
}

@ObjCWrapper("NSNumber")
class NSNumber: NSObject {
    @ObjCClassMethod("numberWithDouble:") static func make(double: Double) -> NSNumber
    @ObjCClassMethod("numberWithUnsignedInt:") static func make(unsignedInt: UInt32) -> NSNumber
    @ObjCClassMethod("numberWithBool:") static func make(bool: Bool) -> NSNumber
    @ObjCMethod("doubleValue") func doubleValue() -> Double
}

@ObjCWrapper("NSValue")
class NSValue: NSObject {
    @ObjCClassMethod("valueWithBytes:objCType:") static func make(bytes: UnsafeRawPointer, objCType: UnsafePointer<CChar>) -> NSValue

    static func boxing<T: ObjCScalar>(_ value: T) -> NSValue {
        var value = value
        return T.objCTypeEncoding.withCString { type in withUnsafeBytes(of: &value) { make(bytes: $0.baseAddress!, objCType: type) } }
    }
}

@ObjCWrapper("NSBundle")
class NSBundle: NSObject {
    @ObjCClassMethod("mainBundle") static func main() -> NSBundle
    @ObjCClassMethod("bundleForClass:") static func bundle(forClass cls: UnsafeMutableRawPointer?) -> NSBundle?
    @ObjCMethod("objectForInfoDictionaryKey:") func infoObject(forKey key: String) -> NSObject?
    @ObjCMethod("bundlePath") func bundlePath() -> String
    @ObjCMethod("bundleIdentifier") func bundleIdentifier() -> String?
}

@ObjCWrapper("NSNotification")
class NSNotification: NSObject {
    @ObjCClassMethod("notificationWithName:object:userInfo:")
    static func make(name: String, object: NSObject?, userInfo: NSObject?) -> NSNotification

    static func make(name: String, object: NSObject?) -> NSNotification { make(name: name, object: object, userInfo: nil) }
}

@ObjCWrapper("NSNotificationCenter")
class NSNotificationCenter: NSObject {
    @ObjCClassMethod("defaultCenter") static func defaultCenter() -> NSNotificationCenter
    @ObjCMethod("addObserver:selector:name:object:")
    func addObserver(_ observer: NSObject, selector: ObjCSelector, name: String, object: NSObject)
    @ObjCMethod("removeObserver:name:object:")
    func removeObserver(_ observer: NSObject, name: String, object: NSObject)
    @ObjCMethod("postNotification:") func post(_ notification: NSNotification)
    @ObjCMethod("postNotificationName:object:") func post(name: String, object: NSObject?)
    @ObjCMethod("postNotificationName:object:userInfo:") func post(name: String, object: NSObject?, userInfo: NSObject?)
}

@ObjCWrapper("NSDate")
class NSDate: NSObject {
    @ObjCClassMethod("distantFuture") static func distantFuture() -> NSDate
    @ObjCClassMethod("dateWithTimeIntervalSinceReferenceDate:") static func make(timeIntervalSinceReferenceDate: Double) -> NSDate
}

@ObjCWrapper("NSURL")
class NSURL: NSObject {
    @ObjCClassMethod("fileURLWithPath:") static func make(fileURLWithPath path: String) -> NSURL?
    @ObjCMethod("absoluteString") func absoluteString() -> String?
    @ObjCMethod("path") func path() -> String?
}

/// Posts a notification from the default center.
func post(_ name: String, object: NSObject?, userInfo: NSObject? = nil) {
    if let userInfo {
        NSNotificationCenter.defaultCenter().post(name: name, object: object, userInfo: userInfo)
    } else {
        NSNotificationCenter.defaultCenter().post(name: name, object: object)
    }
}

// MARK: - Geometry, as Objective-C values

// On ppc a CGFloat is a float, which the encodings say: the loader moves
// these structures' words by them (ppc_abi.c). And ppc returns every
// structure through memory, so their sends are objc_msgSend_stret's.

extension CGPoint: ObjCScalar {
    #if arch(powerpc)
    public static var objCTypeEncoding: String { "{CGPoint=ff}" }
    public static var objCReturnsIndirectly: Bool { true }
    #else
    public static var objCTypeEncoding: String { "{CGPoint=dd}" }
    #endif
    static let zero = CGPoint(x: 0, y: 0)
}

extension CGSize: ObjCScalar {
    #if arch(powerpc)
    public static var objCTypeEncoding: String { "{CGSize=ff}" }
    public static var objCReturnsIndirectly: Bool { true }
    #else
    public static var objCTypeEncoding: String { "{CGSize=dd}" }
    #endif
    static let zero = CGSize(width: 0, height: 0)
}

extension CGRect: ObjCScalar {
    #if arch(powerpc)
    public static var objCTypeEncoding: String { "{CGRect={CGPoint=ff}{CGSize=ff}}" }
    #else
    public static var objCTypeEncoding: String { "{CGRect={CGPoint=dd}{CGSize=dd}}" }
    #endif
    #if arch(i386) || arch(powerpc)
    /// 32-bit Intel and ppc return a rectangle through memory, so its sends
    /// are objc_msgSend_stret's.
    public static var objCReturnsIndirectly: Bool { true }
    #endif
    static let zero = CGRect(origin: .zero, size: .zero)

    init(x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat) {
        self.init(origin: CGPoint(x: x, y: y), size: CGSize(width: width, height: height))
    }

    var minX: CGFloat { origin.x }
    var minY: CGFloat { origin.y }
    var maxX: CGFloat { origin.x + size.width }
    var maxY: CGFloat { origin.y + size.height }
    var width: CGFloat { size.width }
    var height: CGFloat { size.height }

    func contains(_ point: CGPoint) -> Bool {
        point.x >= minX && point.x < maxX && point.y >= minY && point.y < maxY
    }
}

extension CGPoint: Equatable {
    public static func == (a: CGPoint, b: CGPoint) -> Bool { a.x == b.x && a.y == b.y }
}

extension CGSize: Equatable {
    public static func == (a: CGSize, b: CGSize) -> Bool { a.width == b.width && a.height == b.height }
}

extension CGRect: Equatable {
    public static func == (a: CGRect, b: CGRect) -> Bool { a.origin == b.origin && a.size == b.size }
}

import PerryObjCInterop

/// Notification names.
@ObjCConstants
enum Notifications {
    static let MobileTimerFrameworkPreferencesChanged = "MobileTimerFrameworkPreferencesChanged"
    static let TLToneIdentifierNone = "none"
    static let UIScreenDidConnectNotification = "UIScreenDidConnectNotification"
    static let UIScreenDidDisconnectNotification = "UIScreenDidDisconnectNotification"
    /// The run loop mode of a scroll view's tracking.
    static let UITrackingRunLoopMode = "UITrackingRunLoopMode"
    static let UIApplicationDidFinishLaunchingNotification = "UIApplicationDidFinishLaunchingNotification"
    static let UIApplicationDidBecomeActiveNotification = "UIApplicationDidBecomeActiveNotification"
    static let UIApplicationWillResignActiveNotification = "UIApplicationWillResignActiveNotification"
    static let UIApplicationDidEnterBackgroundNotification = "UIApplicationDidEnterBackgroundNotification"
    static let UIApplicationWillEnterForegroundNotification = "UIApplicationWillEnterForegroundNotification"
    static let UIApplicationWillTerminateNotification = "UIApplicationWillTerminateNotification"
    static let UIApplicationDidReceiveMemoryWarningNotification = "UIApplicationDidReceiveMemoryWarningNotification"
    static let UIApplicationSignificantTimeChangeNotification = "UIApplicationSignificantTimeChangeNotification"
    static let UIApplicationUserDidTakeScreenshotNotification = "UIApplicationUserDidTakeScreenshotNotification"
    static let UIApplicationProtectedDataWillBecomeUnavailable = "UIApplicationProtectedDataWillBecomeUnavailable"
    static let UIApplicationProtectedDataDidBecomeAvailable = "UIApplicationProtectedDataDidBecomeAvailable"
    static let UIApplicationDidChangeStatusBarOrientationNotification = "UIApplicationDidChangeStatusBarOrientationNotification"
    static let UIApplicationWillChangeStatusBarOrientationNotification = "UIApplicationWillChangeStatusBarOrientationNotification"
    static let UIApplicationDidChangeStatusBarFrameNotification = "UIApplicationDidChangeStatusBarFrameNotification"
    static let UIApplicationLaunchOptionsURLKey = "UIApplicationLaunchOptionsURLKey"
    static let UIApplicationLaunchOptionsSourceApplicationKey = "UIApplicationLaunchOptionsSourceApplicationKey"
    static let UIApplicationLaunchOptionsRemoteNotificationKey = "UIApplicationLaunchOptionsRemoteNotificationKey"
    static let UIApplicationLaunchOptionsLocalNotificationKey = "UIApplicationLaunchOptionsLocalNotificationKey"
    static let UIApplicationLaunchOptionsAnnotationKey = "UIApplicationLaunchOptionsAnnotationKey"
    static let UIKeyboardAnimationCurveUserInfoKey = "UIKeyboardAnimationCurveUserInfoKey"
    static let UISceneWillConnectNotification = "UISceneWillConnectNotification"
    static let UISceneWillEnterForegroundNotification = "UISceneWillEnterForegroundNotification"
    static let UISceneDidActivateNotification = "UISceneDidActivateNotification"
    static let UISceneWillDeactivateNotification = "UISceneWillDeactivateNotification"
    static let UISceneDidEnterBackgroundNotification = "UISceneDidEnterBackgroundNotification"
    static let UISceneDidDisconnectNotification = "UISceneDidDisconnectNotification"
    static let UIScreenCapturedDidChangeNotification = "UIScreenCapturedDidChangeNotification"
    static let UITextViewTextDidBeginEditingNotification = "UITextViewTextDidBeginEditingNotification"
    static let UITextViewTextDidEndEditingNotification = "UITextViewTextDidEndEditingNotification"
    static let UIApplicationOpenURLOptionsAnnotationKey = "UIApplicationOpenURLOptionsAnnotationKey"
    static let UIApplicationOpenURLOptionsSourceApplicationKey = "UIApplicationOpenURLOptionsSourceApplicationKey"
    static let UIApplicationOpenURLOptionUniversalLinksOnly = "UIApplicationOpenURLOptionUniversalLinksOnly"
    static let UIWindowDidBecomeVisibleNotification = "UIWindowDidBecomeVisibleNotification"
    static let UIWindowDidBecomeHiddenNotification = "UIWindowDidBecomeHiddenNotification"
    static let UIWindowDidBecomeKeyNotification = "UIWindowDidBecomeKeyNotification"
    static let UIWindowDidResignKeyNotification = "UIWindowDidResignKeyNotification"
    static let UITransitionContextFromViewKey = "UITransitionContextFromViewKey"
    static let UITransitionContextToViewKey = "UITransitionContextToViewKey"
    static let UIApplicationOpenSettingsURLString = "app-settings:"
    static let UITransitionContextFromViewControllerKey = "UITransitionContextFromViewControllerKey"
    static let UITransitionContextToViewControllerKey = "UITransitionContextToViewControllerKey"
    static let UICollectionElementKindSectionHeader = "UICollectionElementKindSectionHeader"
    static let UICollectionElementKindSectionFooter = "UICollectionElementKindSectionFooter"
    static let UIImagePickerControllerOriginalImage = "UIImagePickerControllerOriginalImage"
    static let UIImagePickerControllerEditedImage = "UIImagePickerControllerEditedImage"
    static let UIActivityTypeSaveToCameraRoll = "com.apple.UIKit.activity.SaveToCameraRoll"
    static let UIPasteboardNameGeneral = "com.apple.UIKit.pboard.general"
    static let NSDocumentTypeDocumentOption = "DocumentType"
    static let NSHTMLTextDocumentType = "NSHTML"
}

/// Content size categories, as UIKit names them.
@ObjCConstants
enum ContentSizeCategories {
    static let UIContentSizeCategoryUnspecified = "_UICTContentSizeCategoryUnspecified"
    static let UIContentSizeCategoryExtraSmall = "UICTContentSizeCategoryXS"
    static let UIContentSizeCategorySmall = "UICTContentSizeCategoryS"
    static let UIContentSizeCategoryMedium = "UICTContentSizeCategoryM"
    static let UIContentSizeCategoryLarge = "UICTContentSizeCategoryL"
    static let UIContentSizeCategoryExtraLarge = "UICTContentSizeCategoryXL"
    static let UIContentSizeCategoryExtraExtraLarge = "UICTContentSizeCategoryXXL"
    static let UIContentSizeCategoryExtraExtraExtraLarge = "UICTContentSizeCategoryXXXL"
    static let UIContentSizeCategoryAccessibilityMedium = "UICTContentSizeCategoryAccessibilityM"
    static let UIContentSizeCategoryAccessibilityLarge = "UICTContentSizeCategoryAccessibilityL"
    static let UIContentSizeCategoryAccessibilityExtraLarge = "UICTContentSizeCategoryAccessibilityXL"
    static let UIContentSizeCategoryAccessibilityExtraExtraLarge = "UICTContentSizeCategoryAccessibilityXXL"
    static let UIContentSizeCategoryAccessibilityExtraExtraExtraLarge = "UICTContentSizeCategoryAccessibilityXXXL"
}

/// Font descriptor attributes and traits.
@ObjCConstants
enum FontDescriptorKeys {
    static let UIFontDescriptorFamilyAttribute = "NSFontFamilyAttribute"
    static let UIFontDescriptorNameAttribute = "NSFontNameAttribute"
    static let UIFontDescriptorFaceAttribute = "NSFontFaceAttribute"
    static let UIFontDescriptorSizeAttribute = "NSFontSizeAttribute"
    static let UIFontDescriptorTraitsAttribute = "NSCTFontTraitsAttribute"
    static let UIFontDescriptorCharacterSetAttribute = "NSCTFontCharacterSetAttribute"
    // The system font's designs, as -fontDescriptorWithDesign: takes them.
    static let UIFontDescriptorSystemDesignDefault = "NSCTFontUIFontDesignDefault"
    static let UIFontDescriptorSystemDesignRounded = "NSCTFontUIFontDesignRounded"
    static let UIFontDescriptorSystemDesignSerif = "NSCTFontUIFontDesignSerif"
    static let UIFontDescriptorSystemDesignMonospaced = "NSCTFontUIFontDesignMonospaced"
    static let UIFontDescriptorCascadeListAttribute = "NSCTFontCascadeListAttribute"
    static let UIFontSymbolicTrait = "NSCTFontSymbolicTrait"
    static let UIFontWeightTrait = "NSCTFontWeightTrait"
    static let UIFontWidthTrait = "NSCTFontProportionTrait"
    static let UIFontSlantTrait = "NSCTFontSlantTrait"
}

/// Text content types, the autofill hints.
@ObjCConstants
enum TextContentTypes {
    static let UITextContentTypeGivenName = "given-name"
    static let UITextContentTypeFamilyName = "family-name"
    static let UITextContentTypeEmailAddress = "email"
    static let UITextContentTypeTelephoneNumber = "tel"
    static let UITextContentTypeStreetAddressLine1 = "address-line1"
    static let UITextContentTypeAddressCity = "address-level2"
    static let UITextContentTypeAddressState = "address-level1"
    static let UITextContentTypePostalCode = "postal-code"
    static let UITextContentTypeOneTimeCode = "one-time-code"
    static let UITextContentTypeDateTime = "date-time"
    static let UITextContentTypeBirthdateDay = "bday-day"
    static let UITextContentTypeBirthdateMonth = "bday-month"
    static let UITextContentTypeBirthdateYear = "bday-year"
    static let UITextContentTypeBirthdate = "bday"
    static let UITextContentTypeName = "name"
    static let UITextContentTypeNamePrefix = "honorific-prefix"
    static let UITextContentTypeMiddleName = "additional-name"
    static let UITextContentTypeNameSuffix = "honorific-suffix"
    static let UITextContentTypeNickname = "nickname"
    static let UITextContentTypeJobTitle = "organization-title"
    static let UITextContentTypeOrganizationName = "organization"
    static let UITextContentTypeLocation = "location"
    static let UITextContentTypeFullStreetAddress = "street-address"
    static let UITextContentTypeStreetAddressLine2 = "address-line2"
    static let UITextContentTypeAddressCityAndState = "address-level1+2"
    static let UITextContentTypeSublocality = "address-level3"
    static let UITextContentTypeCountryName = "country-name"
    static let UITextContentTypeURL = "url"
    static let UITextContentTypeCreditCardNumber = "cc-number"
    static let UITextContentTypeUsername = "username"
    static let UITextContentTypePassword = "password"
    static let UITextContentTypeNewPassword = "new-password"
    static let UITextContentTypeFlightNumber = "flight-number"
    static let UITextContentTypeShipmentTrackingNumber = "shipment-tracking-number"
}

/// Content size categories in order, for comparing them.
private let sizeCategoryOrder = [
    "UICTContentSizeCategoryXS", "UICTContentSizeCategoryS", "UICTContentSizeCategoryM", "UICTContentSizeCategoryL",
    "UICTContentSizeCategoryXL", "UICTContentSizeCategoryXXL", "UICTContentSizeCategoryXXXL",
    "UICTContentSizeCategoryAccessibilityM", "UICTContentSizeCategoryAccessibilityL",
    "UICTContentSizeCategoryAccessibilityXL", "UICTContentSizeCategoryAccessibilityXXL",
    "UICTContentSizeCategoryAccessibilityXXXL",
]

/// NSComparisonResult of two content size categories.
@c(_UIContentSizeCategoryCompareToCategory)
public func UIContentSizeCategoryCompareToCategory(_ lhs: UnsafeMutableRawPointer?, _ rhs: UnsafeMutableRawPointer?) -> Int {
    func rank(_ category: UnsafeMutableRawPointer?) -> Int {
        category.flatMap { sizeCategoryOrder.firstIndex(of: NSObject($0).stringValue) } ?? 3
    }
    let (a, b) = (rank(lhs), rank(rhs))
    return a < b ? -1 : a > b ? 1 : 0
}

@c(_UIContentSizeCategoryIsAccessibilityCategory)
public func UIContentSizeCategoryIsAccessibilityCategory(_ category: UnsafeMutableRawPointer?) -> Bool {
    category.map { NSObject($0).stringValue.hasPrefix("UICTContentSizeCategoryAccessibility") } ?? false
}

/// Scene session roles.
@ObjCConstants
enum SessionRoles {
    static let UIWindowSceneSessionRoleApplication = "UIWindowSceneSessionRoleApplication"
    static let UIWindowSceneSessionRoleExternalDisplay = "UIWindowSceneSessionRoleExternalDisplay"
    static let UIWindowSceneSessionRoleExternalDisplayNonInteractive = "UIWindowSceneSessionRoleExternalDisplayNonInteractive"
}

/// Font text styles.
@ObjCConstants
enum TextStyles {
    static let UIFontTextStyleExtraLargeTitle = "UICTFontTextStyleExtraLargeTitle"
    static let UIFontTextStyleExtraLargeTitle2 = "UICTFontTextStyleExtraLargeTitle2"
    static let UIFontTextStyleLargeTitle = "UICTFontTextStyleTitle0"
    static let UIFontTextStyleTitle1 = "UICTFontTextStyleTitle1"
    static let UIFontTextStyleTitle2 = "UICTFontTextStyleTitle2"
    static let UIFontTextStyleTitle3 = "UICTFontTextStyleTitle3"
    static let UIFontTextStyleHeadline = "UICTFontTextStyleHeadline"
    static let UIFontTextStyleSubheadline = "UICTFontTextStyleSubhead"
    static let UIFontTextStyleBody = "UICTFontTextStyleBody"
    static let UIFontTextStyleCallout = "UICTFontTextStyleCallout"
    static let UIFontTextStyleFootnote = "UICTFontTextStyleFootnote"
    static let UIFontTextStyleCaption1 = "UICTFontTextStyleCaption1"
    static let UIFontTextStyleCaption2 = "UICTFontTextStyleCaption2"
}

/// More notification names, and Core Animation's transition action key.
@ObjCConstants
enum MoreNotifications {
    static let UIMenuControllerWillShowMenuNotification = "UIMenuControllerWillShowMenuNotification"
    static let UIMenuControllerDidShowMenuNotification = "UIMenuControllerDidShowMenuNotification"
    static let UIMenuControllerWillHideMenuNotification = "UIMenuControllerWillHideMenuNotification"
    static let UIMenuControllerDidHideMenuNotification = "UIMenuControllerDidHideMenuNotification"
    static let UIContentSizeCategoryDidChangeNotification = "UIContentSizeCategoryDidChangeNotification"
    static let UIKeyboardWillShowNotification = "UIKeyboardWillShowNotification"
    static let UIKeyboardWillChangeFrameNotification = "UIKeyboardWillChangeFrameNotification"
    static let UIKeyboardDidChangeFrameNotification = "UIKeyboardDidChangeFrameNotification"
    static let UILocalNotificationDefaultSoundName = "UILocalNotificationDefaultSoundName"
    static let UIKeyboardDidShowNotification = "UIKeyboardDidShowNotification"
    static let UIKeyboardWillHideNotification = "UIKeyboardWillHideNotification"
    static let UIKeyboardDidHideNotification = "UIKeyboardDidHideNotification"
    static let UIKeyboardFrameEndUserInfoKey = "UIKeyboardFrameEndUserInfoKey"
    static let UIKeyboardFrameBeginUserInfoKey = "UIKeyboardFrameBeginUserInfoKey"
    static let UIKeyboardAnimationDurationUserInfoKey = "UIKeyboardAnimationDurationUserInfoKey"
    static let UIDeviceOrientationDidChangeNotification = "UIDeviceOrientationDidChangeNotification"
    static let UIDeviceBatteryLevelDidChangeNotification = "UIDeviceBatteryLevelDidChangeNotification"
    static let UIDeviceBatteryStateDidChangeNotification = "UIDeviceBatteryStateDidChangeNotification"
    static let UIWindowDidResignKeyNotification = "UIWindowDidResignKeyNotification"
    static let UITextViewTextDidChangeNotification = "UITextViewTextDidChangeNotification"
    static let UITextFieldTextDidChangeNotification = "UITextFieldTextDidChangeNotification"
    static let UITextFieldTextDidBeginEditingNotification = "UITextFieldTextDidBeginEditingNotification"
    static let UITextFieldTextDidEndEditingNotification = "UITextFieldTextDidEndEditingNotification"
}

/// NSAttributedString's attribute names, as UIKit adds them.
@ObjCConstants
enum AttributeNames {
    static let NSFontAttributeName = "NSFont"
    static let NSForegroundColorAttributeName = "NSColor"
    static let NSBackgroundColorAttributeName = "NSBackgroundColor"
    static let NSParagraphStyleAttributeName = "NSParagraphStyle"
    static let NSLinkAttributeName = "NSLink"
    static let NSKernAttributeName = "NSKern"
    static let NSUnderlineStyleAttributeName = "NSUnderline"
    static let NSStrikethroughStyleAttributeName = "NSStrikethrough"
    static let NSUnderlineColorAttributeName = "NSUnderlineColor"
    static let NSStrikethroughColorAttributeName = "NSStrikethroughColor"
    static let NSStrokeColorAttributeName = "NSStrokeColor"
    static let NSStrokeWidthAttributeName = "NSStrokeWidth"
    static let NSShadowAttributeName = "NSShadow"
    static let NSLigatureAttributeName = "NSLigature"
    static let NSBaselineOffsetAttributeName = "NSBaselineOffset"
    static let NSObliquenessAttributeName = "NSObliqueness"
    static let NSExpansionAttributeName = "NSExpansion"
    static let NSWritingDirectionAttributeName = "NSWritingDirection"
    static let NSVerticalGlyphFormAttributeName = "CTVerticalForms"
    static let NSTextEffectAttributeName = "NSTextEffect"
    static let NSTrackingAttributeName = "CTTracking"
}

/// Activity types, and the services and text attributes of frameworks
/// UIKit stands in for: Social's, and CoreText's.
@ObjCConstants
enum ActivityConstants {
    static let UIActivityTypeAirDrop = "com.apple.UIKit.activity.AirDrop"
    static let UIActivityTypeAssignToContact = "com.apple.UIKit.activity.AssignToContact"
    static let UIActivityTypePostToFacebook = "com.apple.UIKit.activity.PostToFacebook"
    static let UIActivityTypePostToTwitter = "com.apple.UIKit.activity.PostToTwitter"
    static let UIActivityTypePostToWeibo = "com.apple.UIKit.activity.PostToWeibo"
    static let UIActivityTypePostToTencentWeibo = "com.apple.UIKit.activity.TencentWeibo"
    static let UIActivityTypeMail = "com.apple.UIKit.activity.Mail"
    static let UIActivityTypeMessage = "com.apple.UIKit.activity.Message"
    static let UIActivityTypeCopyToPasteboard = "com.apple.UIKit.activity.CopyToPasteboard"
    static let UIActivityTypePrint = "com.apple.UIKit.activity.Print"
    static let UIActivityTypeAddToReadingList = "com.apple.UIKit.activity.AddToReadingList"
    static let UIActivityTypeMarkupAsPDF = "com.apple.UIKit.activity.MarkupAsPDF"
    static let UIActivityTypeOpenInIBooks = "com.apple.UIKit.activity.OpenInIBooks"
    static let UIActivityTypePostToFlickr = "com.apple.UIKit.activity.PostToFlickr"
    static let UIActivityTypePostToVimeo = "com.apple.UIKit.activity.PostToVimeo"
    static let SLServiceTypeFacebook = "com.apple.social.facebook"
    static let SLServiceTypeTwitter = "com.apple.social.twitter"
    static let SLServiceTypeSinaWeibo = "com.apple.social.sinaweibo"
    static let SLServiceTypeTencentWeibo = "com.apple.social.tencentweibo"
    static let kCTForegroundColorAttributeName = "CTForegroundColor"
    static let kCTFontAttributeName = "NSFont"
}

/// CoreText's font attributes, traits, text styles and size categories,
/// with Darwin's values; the text styles and size categories are UIKit's.
@ObjCConstants
enum CoreTextFontKeys {
    static let kCTFontLegibilityWeightAttribute = "NSCTFontLegibilityWeightAttribute"
    static let kCTFontLanguageAwareLineHeightRatioAttribute = "NSCTFontLanguageAwareLineHeightRatioAttribute"
    static let kCTFontGradeTrait = "NSCTFontGradeTrait"
    static let kCTFontUIFontDesignTrait = "NSCTFontUIFontDesignTrait"
    static let kCTFontUIFontDesignDefault = "NSCTFontUIFontDesignDefault"
    static let kCTFontUIFontDesignRounded = "NSCTFontUIFontDesignRounded"
    static let kCTFontUIFontDesignSerif = "NSCTFontUIFontDesignSerif"
    static let kCTFontUIFontDesignMonospaced = "NSCTFontUIFontDesignMonospaced"
    static let kCTFontUIFontDesignSoft = "NSCTFontUIFontDesignSoft"
    static let kCTFontUIFontDesignCompact = "NSCTFontUIFontDesignCompact"
    static let kCTFontUIFontDesignCompactRounded = "NSCTFontUIFontDesignCompactRounded"
    static let kCTFontUIFontDesignCompactSoft = "NSCTFontUIFontDesignCompactSoft"
    static let kCTTextScaleRatioAttributeName = "CTTextScaleRatio"

    static let kCTFontWeightRegular: CGFloat = 0.0
    static let kCTFontWeightHeavy: CGFloat = 0.56
    static let kCTFontWidthStandard: CGFloat = 0.0
    static let kCTFontWidthCondensed: CGFloat = -0.2
    static let kCTFontWidthCompressed: CGFloat = -0.4
    static let kCTFontWidthExpanded: CGFloat = 0.2

    static let kCTUIFontTextStyleTitle0 = "UICTFontTextStyleTitle0"
    static let kCTUIFontTextStyleTitle1 = "UICTFontTextStyleTitle1"
    static let kCTUIFontTextStyleTitle2 = "UICTFontTextStyleTitle2"
    static let kCTUIFontTextStyleTitle3 = "UICTFontTextStyleTitle3"
    static let kCTUIFontTextStyleExtraLargeTitle = "UICTFontTextStyleExtraLargeTitle"
    static let kCTUIFontTextStyleExtraLargeTitle2 = "UICTFontTextStyleExtraLargeTitle2"
    static let kCTUIFontTextStyleHeadline = "UICTFontTextStyleHeadline"
    static let kCTUIFontTextStyleSubhead = "UICTFontTextStyleSubhead"
    static let kCTUIFontTextStyleBody = "UICTFontTextStyleBody"
    static let kCTUIFontTextStyleCallout = "UICTFontTextStyleCallout"
    static let kCTUIFontTextStyleFootnote = "UICTFontTextStyleFootnote"
    static let kCTUIFontTextStyleFootnote2 = "UICTFontTextStyleFootnote2"
    static let kCTUIFontTextStyleCaption1 = "UICTFontTextStyleCaption1"
    static let kCTUIFontTextStyleCaption2 = "UICTFontTextStyleCaption2"
    static let kCTUIFontTextStyleCaption3 = "UICTFontTextStyleCaption3"

    static let kCTFontContentSizeCategoryXS = "UICTContentSizeCategoryXS"
    static let kCTFontContentSizeCategoryS = "UICTContentSizeCategoryS"
    static let kCTFontContentSizeCategoryM = "UICTContentSizeCategoryM"
    static let kCTFontContentSizeCategoryL = "UICTContentSizeCategoryL"
    static let kCTFontContentSizeCategoryXL = "UICTContentSizeCategoryXL"
    static let kCTFontContentSizeCategoryXXL = "UICTContentSizeCategoryXXL"
    static let kCTFontContentSizeCategoryXXXL = "UICTContentSizeCategoryXXXL"
    static let kCTFontContentSizeCategoryAccessibilityM = "UICTContentSizeCategoryAccessibilityM"
    static let kCTFontContentSizeCategoryAccessibilityL = "UICTContentSizeCategoryAccessibilityL"
    static let kCTFontContentSizeCategoryAccessibilityXL = "UICTContentSizeCategoryAccessibilityXL"
    static let kCTFontContentSizeCategoryAccessibilityXXL = "UICTContentSizeCategoryAccessibilityXXL"
    static let kCTFontContentSizeCategoryAccessibilityXXXL = "UICTContentSizeCategoryAccessibilityXXXL"
}

/// StoreKit's SKAdNetwork coarse conversion values, which ad SDKs look up
/// by name (dlsym), StoreKit having no provider of its own.
@ObjCConstants
enum StoreKitConstants {
    static let SKAdNetworkCoarseConversionValueHigh = "high"
    static let SKAdNetworkCoarseConversionValueMedium = "medium"
    static let SKAdNetworkCoarseConversionValueLow = "low"
}

/// UIAccessibility's notification names and the keys and attributes for
/// announcements.
@ObjCConstants
enum AccessibilityConstants {
    static let AXPrefersNonBlinkingTextInsertionIndicatorDidChangeNotification = "AXPrefersNonBlinkingTextInsertionIndicatorDidChangeNotification"
    static let UIAccessibilityVoiceOverStatusDidChangeNotification = "UIAccessibilityVoiceOverStatusDidChangeNotification"
    static let UIAccessibilityVoiceOverStatusChanged = "UIAccessibilityVoiceOverStatusDidChangeNotification"
    static let UIAccessibilityBoldTextStatusDidChangeNotification = "UIAccessibilityBoldTextStatusDidChangeNotification"
    static let UIAccessibilityDarkerSystemColorsStatusDidChangeNotification = "UIAccessibilityDarkerSystemColorsStatusDidChangeNotification"
    static let UIAccessibilityInvertColorsStatusDidChangeNotification = "UIAccessibilityInvertColorsStatusDidChangeNotification"
    static let UIAccessibilityReduceMotionStatusDidChangeNotification = "UIAccessibilityReduceMotionStatusDidChangeNotification"
    static let UIAccessibilityReduceTransparencyStatusDidChangeNotification = "UIAccessibilityReduceTransparencyStatusDidChangeNotification"
    static let UIAccessibilitySwitchControlStatusDidChangeNotification = "UIAccessibilitySwitchControlStatusDidChangeNotification"
    static let UIAccessibilityElementFocusedNotification = "UIAccessibilityElementFocusedNotification"
    static let UIAccessibilityAnnouncementDidFinishNotification = "UIAccessibilityAnnouncementDidFinishNotification"
    static let UIAccessibilityAnnouncementKeyStringValue = "UIAccessibilityAnnouncementKeyStringValue"
    static let UIAccessibilityNotificationVoiceOverIdentifier = "UIAccessibilityNotificationVoiceOverIdentifier"
    static let UIAccessibilityPageScrolledNotification = "UIAccessibilityPageScrolledNotification"
    static let UIAccessibilityPriorityHigh = "UIAccessibilityPriorityHigh"
    static let UIAccessibilityPriorityLow = "UIAccessibilityPriorityLow"
    static let UIAccessibilitySpeechAttributeAnnouncementPriority = "UIAccessibilitySpeechAttributeAnnouncementPriority"
    static let UIAccessibilitySpeechAttributeLanguage = "UIAccessibilitySpeechAttributeLanguage"
    static let UIAccessibilitySpeechAttributeQueueAnnouncement = "UIAccessibilitySpeechAttributeQueueAnnouncement"
}

/// UIMenuIdentifier: the system menus a menu builder edits, which apps
/// name when they add to or remove from them. There is no menu bar here;
/// the names are UIKit's.
@ObjCConstants
enum MenuIdentifiers {
    static let UIMenuApplication = "com.apple.menu.application"
    static let UIMenuFile = "com.apple.menu.file"
    static let UIMenuEdit = "com.apple.menu.edit"
    static let UIMenuView = "com.apple.menu.view"
    static let UIMenuWindow = "com.apple.menu.window"
    static let UIMenuHelp = "com.apple.menu.help"
    static let UIMenuAbout = "com.apple.menu.about"
    static let UIMenuPreferences = "com.apple.menu.preferences"
    static let UIMenuServices = "com.apple.menu.services"
    static let UIMenuHide = "com.apple.menu.hide"
    static let UIMenuQuit = "com.apple.menu.quit"
    static let UIMenuNewScene = "com.apple.menu.new-scene"
    static let UIMenuNewItem = "com.apple.menu.new-item"
    static let UIMenuOpenRecent = "com.apple.menu.open-recent"
    static let UIMenuClose = "com.apple.menu.close"
    static let UIMenuDocument = "com.apple.menu.document"
    static let UIMenuPrint = "com.apple.menu.print"
    static let UIMenuUndoRedo = "com.apple.menu.undo-redo"
    static let UIMenuStandardEdit = "com.apple.menu.standard-edit"
    static let UIMenuFind = "com.apple.menu.find"
    static let UIMenuReplace = "com.apple.menu.replace"
    static let UIMenuShare = "com.apple.menu.share"
    static let UIMenuTextStyle = "com.apple.menu.text-style"
    static let UIMenuSpelling = "com.apple.menu.spelling"
    static let UIMenuSpellingPanel = "com.apple.menu.spelling-panel"
    static let UIMenuSpellingOptions = "com.apple.menu.spelling-options"
    static let UIMenuSubstitutions = "com.apple.menu.substitutions"
    static let UIMenuSubstitutionsPanel = "com.apple.menu.substitutions-panel"
    static let UIMenuSubstitutionOptions = "com.apple.menu.substitution-options"
    static let UIMenuTransformations = "com.apple.menu.transformations"
    static let UIMenuSpeech = "com.apple.menu.speech"
    static let UIMenuLookup = "com.apple.menu.lookup"
    static let UIMenuLearn = "com.apple.menu.learn"
    static let UIMenuFormat = "com.apple.menu.format"
    static let UIMenuAutoFill = "com.apple.menu.autofill"
    static let UIMenuFont = "com.apple.menu.font"
    static let UIMenuTextSize = "com.apple.menu.text-size"
    static let UIMenuTextColor = "com.apple.menu.text-color"
    static let UIMenuTextStylePasteboard = "com.apple.menu.text-style-pasteboard"
    static let UIMenuText = "com.apple.menu.text"
    static let UIMenuWritingDirection = "com.apple.menu.writing-direction"
    static let UIMenuAlignment = "com.apple.menu.alignment"
    static let UIMenuToolbar = "com.apple.menu.toolbar"
    static let UIMenuSidebar = "com.apple.menu.sidebar"
    static let UIMenuFullscreen = "com.apple.menu.fullscreen"
    static let UIMenuMinimizeAndZoom = "com.apple.menu.minimize-and-zoom"
    static let UIMenuBringAllToFront = "com.apple.menu.bring-all-to-front"
    static let UIMenuRoot = "com.apple.menu.root"
}

/// String constants whose names give no hint that they are strings, which
/// the loader can't make up for when they are missing.
@ObjCConstants
enum OtherStringConstants {
    static let UIApplicationOpenNotificationSettingsURLString = "app-settings:notifications"
    static let UIImagePickerControllerMediaType = "UIImagePickerControllerMediaType"
    static let UIImagePickerControllerMediaURL = "UIImagePickerControllerMediaURL"
    static let UIImagePickerControllerImageURL = "UIImagePickerControllerImageURL"
    static let UIPasteboardOptionExpirationDate = "UIPasteboardOptionExpirationDate"
    static let UIPasteboardOptionLocalOnly = "UIPasteboardOptionLocalOnly"
    static let UISheetPresentationControllerDetentIdentifierLarge = "com.apple.UIKit.large"
    static let UISheetPresentationControllerDetentIdentifierMedium = "com.apple.UIKit.medium"
    /// The search icon's title in a table view's section index.
    static let UITableViewIndexSearch = "{search}"
    static let UIAccessibilitySpeechAttributeSpellOut = "UIAccessibilitySpeechAttributeSpellOut"
    static let UIAccessibilityAnnouncementKeyWasSuccessful = "UIAccessibilityAnnouncementKeyWasSuccessful"
    static let NSTextListMarkerCircle = "{circle}"
    static let NSTextListMarkerDecimal = "{decimal}"
    static let NSTextListMarkerDisc = "{disc}"
    static let NSTextListMarkerLowercaseAlpha = "{lower-alpha}"
    static let NSTextListMarkerLowercaseRoman = "{lower-roman}"
    static let NSRTFTextDocumentType = "NSRTF"
    static let NSCharacterEncodingDocumentOption = "CharacterEncoding"
}

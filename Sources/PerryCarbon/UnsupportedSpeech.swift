// Speech recognition and the Web Services, FontSync, HTML Rendering, Image Capture, Ink, Network Services Location and URL Access calls, none of which has anything under it here: each fails as unimplemented.

import CPerryCarbon

@c(_SROpenRecognitionSystem) public func SROpenRecognitionSystem() -> Int32 { -4 }
@c(_SRCloseRecognitionSystem) public func SRCloseRecognitionSystem() -> Int32 { -4 }
@c(_SRSetProperty) public func SRSetProperty() -> Int32 { -4 }
@c(_SRGetProperty) public func SRGetProperty() -> Int32 { -4 }
@c(_SRReleaseObject) public func SRReleaseObject() -> Int32 { -4 }
@c(_SRGetReference) public func SRGetReference() -> Int32 { -4 }
@c(_SRNewRecognizer) public func SRNewRecognizer() -> Int32 { -4 }
@c(_SRStartListening) public func SRStartListening() -> Int32 { -4 }
@c(_SRStopListening) public func SRStopListening() -> Int32 { -4 }
@c(_SRSetLanguageModel) public func SRSetLanguageModel() -> Int32 { -4 }
@c(_SRGetLanguageModel) public func SRGetLanguageModel() -> Int32 { -4 }
@c(_SRContinueRecognition) public func SRContinueRecognition() -> Int32 { -4 }
@c(_SRCancelRecognition) public func SRCancelRecognition() -> Int32 { -4 }
@c(_SRIdle) public func SRIdle() -> Int32 { -4 }
@c(_SRNewLanguageModel) public func SRNewLanguageModel() -> Int32 { -4 }
@c(_SRNewPath) public func SRNewPath() -> Int32 { -4 }
@c(_SRNewPhrase) public func SRNewPhrase() -> Int32 { -4 }
@c(_SRNewWord) public func SRNewWord() -> Int32 { -4 }
@c(_SRPutLanguageObjectIntoHandle) public func SRPutLanguageObjectIntoHandle() -> Int32 { -4 }
@c(_SRPutLanguageObjectIntoDataFile) public func SRPutLanguageObjectIntoDataFile() -> Int32 { -4 }
@c(_SRNewLanguageObjectFromHandle) public func SRNewLanguageObjectFromHandle() -> Int32 { -4 }
@c(_SRNewLanguageObjectFromDataFile) public func SRNewLanguageObjectFromDataFile() -> Int32 { -4 }
@c(_SREmptyLanguageObject) public func SREmptyLanguageObject() -> Int32 { -4 }
@c(_SRChangeLanguageObject) public func SRChangeLanguageObject() -> Int32 { -4 }
@c(_SRAddLanguageObject) public func SRAddLanguageObject() -> Int32 { -4 }
@c(_SRAddText) public func SRAddText() -> Int32 { -4 }
@c(_SRRemoveLanguageObject) public func SRRemoveLanguageObject() -> Int32 { -4 }
@c(_SRCountItems) public func SRCountItems() -> Int32 { -4 }
@c(_SRGetIndexedItem) public func SRGetIndexedItem() -> Int32 { -4 }
@c(_SRSetIndexedItem) public func SRSetIndexedItem() -> Int32 { -4 }
@c(_SRRemoveIndexedItem) public func SRRemoveIndexedItem() -> Int32 { -4 }
@c(_SRDrawText) public func SRDrawText() -> Int32 { -4 }
@c(_SRDrawRecognizedText) public func SRDrawRecognizedText() -> Int32 { -4 }
@c(_SRSpeakText) public func SRSpeakText() -> Int32 { -4 }
@c(_SRSpeakAndDrawText) public func SRSpeakAndDrawText() -> Int32 { -4 }
@c(_SRStopSpeech) public func SRStopSpeech() -> Int32 { -4 }
@c(_SRSpeechBusy) public func SRSpeechBusy() -> UInt8 { 0 }
@c(_SRProcessBegin) public func SRProcessBegin() -> Int32 { -4 }
@c(_SRProcessEnd) public func SRProcessEnd() -> Int32 { -4 }
@c(_FNSMatchDefaultsGet) public func FNSMatchDefaultsGet() -> Int32 { 0 }
@c(_FNSSysInfoGet) public func FNSSysInfoGet() {}
@c(_FNSReferenceGetVersion) public func FNSReferenceGetVersion() -> Int32 { -4 }
@c(_FNSReferenceDispose) public func FNSReferenceDispose() -> Int32 { -4 }
@c(_FNSReferenceMatch) public func FNSReferenceMatch() -> Int32 { -4 }
@c(_FNSReferenceFlattenedSize) public func FNSReferenceFlattenedSize() -> Int32 { -4 }
@c(_FNSReferenceFlatten) public func FNSReferenceFlatten() -> Int32 { -4 }
@c(_FNSReferenceUnflatten) public func FNSReferenceUnflatten() -> Int32 { -4 }
@c(_FNSProfileCreate) public func FNSProfileCreate() -> Int32 { -4 }
@c(_FNSProfileOpen) public func FNSProfileOpen() -> Int32 { -4 }
@c(_FNSProfileCreateWithFSRef) public func FNSProfileCreateWithFSRef() -> Int32 { -4 }
@c(_FNSProfileOpenWithFSRef) public func FNSProfileOpenWithFSRef() -> Int32 { -4 }
@c(_FNSProfileGetVersion) public func FNSProfileGetVersion() -> Int32 { -4 }
@c(_FNSProfileCompact) public func FNSProfileCompact() -> Int32 { -4 }
@c(_FNSProfileClose) public func FNSProfileClose() -> Int32 { -4 }
@c(_FNSProfileAddReference) public func FNSProfileAddReference() -> Int32 { -4 }
@c(_FNSProfileRemoveReference) public func FNSProfileRemoveReference() -> Int32 { -4 }
@c(_FNSProfileRemoveIndReference) public func FNSProfileRemoveIndReference() -> Int32 { -4 }
@c(_FNSProfileClear) public func FNSProfileClear() -> Int32 { -4 }
@c(_FNSProfileCountReferences) public func FNSProfileCountReferences() -> Int32 { -4 }
@c(_FNSProfileGetIndReference) public func FNSProfileGetIndReference() -> Int32 { -4 }
@c(_FNSProfileMatchReference) public func FNSProfileMatchReference() -> Int32 { -4 }
@c(_FNSReferenceCreate) public func FNSReferenceCreate() -> Int32 { -4 }
@c(_FNSReferenceMatchFonts) public func FNSReferenceMatchFonts() -> Int32 { -4 }
@c(_FNSReferenceCreateFromFamily) public func FNSReferenceCreateFromFamily() -> Int32 { -4 }
@c(_FNSReferenceMatchFamilies) public func FNSReferenceMatchFamilies() -> Int32 { -4 }
@c(_FNSReferenceGetFamilyInfo) public func FNSReferenceGetFamilyInfo() -> Int32 { -4 }
@c(_FNSReferenceCountNames) public func FNSReferenceCountNames() -> Int32 { -4 }
@c(_FNSReferenceGetIndName) public func FNSReferenceGetIndName() -> Int32 { -4 }
@c(_FNSReferenceFindName) public func FNSReferenceFindName() -> Int32 { -4 }
@c(_FNSEnabled) public func FNSEnabled() -> UInt8 { 0 }
@c(_HRGetHTMLRenderingLibVersion) public func HRGetHTMLRenderingLibVersion() -> Int32 { -4 }
@c(_HRNewReference) public func HRNewReference() -> Int32 { -4 }
@c(_HRNewReferenceInWindow) public func HRNewReferenceInWindow() -> Int32 { -4 }
@c(_HRDisposeReference) public func HRDisposeReference() -> Int32 { -4 }
@c(_HRFreeMemory) public func HRFreeMemory() -> Int32 { 0 }
@c(_HRScreenConfigurationChanged) public func HRScreenConfigurationChanged() {}
@c(_HRIsHREvent) public func HRIsHREvent() -> UInt8 { 0 }
@c(_HRSetGrafPtr) public func HRSetGrafPtr() -> Int32 { -4 }
@c(_HRSetWindowRef) public func HRSetWindowRef() -> Int32 { -4 }
@c(_HRSetEmbeddingControl) public func HRSetEmbeddingControl() -> Int32 { -4 }
@c(_HRActivate) public func HRActivate() -> Int32 { -4 }
@c(_HRDeactivate) public func HRDeactivate() -> Int32 { -4 }
@c(_HRDraw) public func HRDraw() -> Int32 { -4 }
@c(_HRDrawInPort) public func HRDrawInPort() -> Int32 { -4 }
@c(_HRSetRenderingRect) public func HRSetRenderingRect() -> Int32 { -4 }
@c(_HRGetRenderedImageSize) public func HRGetRenderedImageSize() -> Int32 { -4 }
@c(_HRGetRenderedImageSize32) public func HRGetRenderedImageSize32() -> Int32 { -4 }
@c(_HRScrollToLocation) public func HRScrollToLocation() -> Int32 { -4 }
@c(_HRScrollToImageLocation32) public func HRScrollToImageLocation32() -> Int32 { -4 }
@c(_HRForceQuickdraw) public func HRForceQuickdraw() -> Int32 { -4 }
@c(_HRSetScrollbarState) public func HRSetScrollbarState() -> Int32 { -4 }
@c(_HRSetDrawBorder) public func HRSetDrawBorder() -> Int32 { -4 }
@c(_HRSetGrowboxCutout) public func HRSetGrowboxCutout() -> Int32 { -4 }
@c(_HRGoToFile) public func HRGoToFile() -> Int32 { -4 }
@c(_HRGoToURL) public func HRGoToURL() -> Int32 { -4 }
@c(_HRGoToAnchor) public func HRGoToAnchor() -> Int32 { -4 }
@c(_HRGoToPtr) public func HRGoToPtr() -> Int32 { -4 }
@c(_HRGoToFSRef) public func HRGoToFSRef() -> Int32 { -4 }
@c(_HRGoToCFURL) public func HRGoToCFURL() -> Int32 { -4 }
@c(_HRGoToAnchorCFString) public func HRGoToAnchorCFString() -> Int32 { -4 }
@c(_HRGoToData) public func HRGoToData() -> Int32 { -4 }
@c(_HRGetRootURL) public func HRGetRootURL() -> Int32 { -4 }
@c(_HRGetBaseURL) public func HRGetBaseURL() -> Int32 { -4 }
@c(_HRGetHTMLURL) public func HRGetHTMLURL() -> Int32 { -4 }
@c(_HRGetTitle) public func HRGetTitle() -> Int32 { -4 }
@c(_HRGetHTMLFile) public func HRGetHTMLFile() -> Int32 { -4 }
@c(_HRGetRootURLAsCFString) public func HRGetRootURLAsCFString() -> Int32 { -4 }
@c(_HRGetBaseURLAsCFString) public func HRGetBaseURLAsCFString() -> Int32 { -4 }
@c(_HRGetHTMLURLAsCFURL) public func HRGetHTMLURLAsCFURL() -> Int32 { -4 }
@c(_HRGetTitleAsCFString) public func HRGetTitleAsCFString() -> Int32 { -4 }
@c(_HRGetHTMLFileAsFSRef) public func HRGetHTMLFileAsFSRef() -> Int32 { -4 }
@c(_HRUtilCreateFullURL) public func HRUtilCreateFullURL() -> Int32 { -4 }
@c(_HRUtilGetFSSpecFromURL) public func HRUtilGetFSSpecFromURL() -> Int32 { -4 }
@c(_HRUtilGetURLFromFSSpec) public func HRUtilGetURLFromFSSpec() -> Int32 { -4 }
@c(_HRUtilCreateFullCFURL) public func HRUtilCreateFullCFURL() -> Int32 { -4 }
@c(_HRUtilGetFSRefFromURL) public func HRUtilGetFSRefFromURL() -> Int32 { -4 }
@c(_HRUtilGetURLFromFSRef) public func HRUtilGetURLFromFSRef() -> Int32 { -4 }
@c(_HRRegisterWasURLVisitedUPP) public func HRRegisterWasURLVisitedUPP() {}
@c(_HRUnregisterWasURLVisitedUPP) public func HRUnregisterWasURLVisitedUPP() {}
@c(_HRRegisterWasCFURLVisitedUPP) public func HRRegisterWasCFURLVisitedUPP() {}
@c(_HRUnregisterWasCFURLVisitedUPP) public func HRUnregisterWasCFURLVisitedUPP() {}
@c(_HRRegisterNewURLUPP) public func HRRegisterNewURLUPP() {}
@c(_HRUnregisterNewURLUPP) public func HRUnregisterNewURLUPP() {}
@c(_HRRegisterNewCFURLUPP) public func HRRegisterNewCFURLUPP() {}
@c(_HRUnregisterNewCFURLUPP) public func HRUnregisterNewCFURLUPP() {}
@c(_HRRegisterURLToFSSpecUPP) public func HRRegisterURLToFSSpecUPP() {}
@c(_HRUnregisterURLToFSSpecUPP) public func HRUnregisterURLToFSSpecUPP() {}
@c(_HRRegisterURLToFSRefUPP) public func HRRegisterURLToFSRefUPP() {}
@c(_HRUnregisterURLToFSRefUPP) public func HRUnregisterURLToFSRefUPP() {}
@c(_ICAImportImage) public func ICAImportImage() -> Int32 { -4 }
@c(_ICAShowDeviceBrowser) public func ICAShowDeviceBrowser() -> Int32 { -4 }
@c(_ICARegisterForEventNotification) public func ICARegisterForEventNotification() -> Int32 { -4 }
@c(_ICASendNotification) public func ICASendNotification() -> Int32 { -4 }
@c(_ICASendNotificationAndWaitForReply) public func ICASendNotificationAndWaitForReply() -> Int32 { -4 }
@c(_ICACopyObjectPropertyDictionary) public func ICACopyObjectPropertyDictionary() -> Int32 { -4 }
@c(_ICACopyObjectThumbnail) public func ICACopyObjectThumbnail() -> Int32 { -4 }
@c(_ICACopyObjectData) public func ICACopyObjectData() -> Int32 { -4 }
@c(_ICAObjectSendMessage) public func ICAObjectSendMessage() -> Int32 { -4 }
@c(_ICADownloadFile) public func ICADownloadFile() -> Int32 { -4 }
@c(_ICAUploadFile) public func ICAUploadFile() -> Int32 { -4 }
@c(_ICALoadDeviceModule) public func ICALoadDeviceModule() -> Int32 { -4 }
@c(_ICAUnloadDeviceModule) public func ICAUnloadDeviceModule() -> Int32 { -4 }
@c(_ICAOpenSession) public func ICAOpenSession() -> Int32 { -4 }
@c(_ICACloseSession) public func ICACloseSession() -> Int32 { -4 }
@c(_ICAScannerOpenSession) public func ICAScannerOpenSession() -> Int32 { -4 }
@c(_ICAScannerCloseSession) public func ICAScannerCloseSession() -> Int32 { -4 }
@c(_ICAScannerInitialize) public func ICAScannerInitialize() -> Int32 { -4 }
@c(_ICAScannerGetParameters) public func ICAScannerGetParameters() -> Int32 { -4 }
@c(_ICAScannerSetParameters) public func ICAScannerSetParameters() -> Int32 { -4 }
@c(_ICAScannerStatus) public func ICAScannerStatus() -> Int32 { -4 }
@c(_ICAScannerStart) public func ICAScannerStart() -> Int32 { -4 }
@c(_InkUserWritingMode) public func InkUserWritingMode() -> Int32 { 0 }
@c(_InkSetApplicationWritingMode) public func InkSetApplicationWritingMode() {}
@c(_InkSetApplicationRecognitionMode) public func InkSetApplicationRecognitionMode() {}
@c(_InkSetPhraseTerminationMode) public func InkSetPhraseTerminationMode() {}
@c(_InkIsPhraseInProgress) public func InkIsPhraseInProgress() -> UInt8 { 0 }
@c(_InkSetDrawingMode) public func InkSetDrawingMode() {}
@c(_InkAddStrokeToCurrentPhrase) public func InkAddStrokeToCurrentPhrase() {}
@c(_InkTerminateCurrentPhrase) public func InkTerminateCurrentPhrase() {}
@c(_InkTextAlternatesCount) public func InkTextAlternatesCount() -> Int32 { 0 }
@c(_InkTextCreateCFString) public func InkTextCreateCFString() -> Int32 { 0 }
@c(_InkTextInsertAlternatesInMenu) public func InkTextInsertAlternatesInMenu() -> Int32 { 0 }
@c(_InkTextKeyModifiers) public func InkTextKeyModifiers() -> UInt32 { 0 }
@c(_InkTextCopy) public func InkTextCopy() -> Int32 { 0 }
@c(_InkTextBounds) public func InkTextBounds() -> Int32 { 0 }
@c(_InkTextDraw) public func InkTextDraw() {}
@c(_InkTextFlatten) public func InkTextFlatten() -> Int32 { 0 }
@c(_InkTextCreateFromCFData) public func InkTextCreateFromCFData() -> Int32 { 0 }
@c(_InkTextGetTypeID) public func InkTextGetTypeID() -> Int32 { 0 }
@c(_InkTextGetStrokeCount) public func InkTextGetStrokeCount() -> Int32 { 0 }
@c(_InkTextGetStroke) public func InkTextGetStroke() -> Int32 { 0 }
@c(_InkStrokeGetPointCount) public func InkStrokeGetPointCount() -> Int32 { 0 }
@c(_InkStrokeGetPoints) public func InkStrokeGetPoints() -> UnsafeMutableRawPointer? { nil }
@c(_InkStrokeGetTypeID) public func InkStrokeGetTypeID() -> Int32 { 0 }
@c(_NSLLibraryVersion) public func NSLLibraryVersion() -> UInt32 { 0 }
@c(_NSLStandardRegisterURL) public func NSLStandardRegisterURL() -> Int32 { -4 }
@c(_NSLStandardDeregisterURL) public func NSLStandardDeregisterURL() -> Int32 { -4 }
@c(_NSLHexEncodeText) public func NSLHexEncodeText() -> Int32 { -4 }
@c(_NSLHexDecodeText) public func NSLHexDecodeText() -> Int32 { -4 }
@c(_NSLMakeNewServicesList) public func NSLMakeNewServicesList() -> Int32 { 0 }
@c(_NSLAddServiceToServicesList) public func NSLAddServiceToServicesList() -> Int32 { -4 }
@c(_NSLDisposeServicesList) public func NSLDisposeServicesList() {}
@c(_NSLMakeNewNeighborhood) public func NSLMakeNewNeighborhood() -> Int32 { 0 }
@c(_NSLCopyNeighborhood) public func NSLCopyNeighborhood() -> Int32 { 0 }
@c(_NSLFreeNeighborhood) public func NSLFreeNeighborhood() -> Int32 { 0 }
@c(_NSLGetNameFromNeighborhood) public func NSLGetNameFromNeighborhood() {}
@c(_NSLMakeServicesRequestPB) public func NSLMakeServicesRequestPB() -> Int32 { -4 }
@c(_NSLFreeTypedDataPtr) public func NSLFreeTypedDataPtr() -> Int32 { 0 }
@c(_NSLGetNextUrl) public func NSLGetNextUrl() -> UInt8 { 0 }
@c(_NSLGetNextNeighborhood) public func NSLGetNextNeighborhood() -> UInt8 { 0 }
@c(_NSLErrorToString) public func NSLErrorToString() -> Int32 { -4 }
@c(_NSLOpenNavigationAPI) public func NSLOpenNavigationAPI() -> Int32 { -4 }
@c(_NSLCloseNavigationAPI) public func NSLCloseNavigationAPI() {}
@c(_NSLPrepareRequest) public func NSLPrepareRequest() -> Int32 { -4 }
@c(_NSLStartNeighborhoodLookup) public func NSLStartNeighborhoodLookup() -> Int32 { -4 }
@c(_NSLStartServicesLookup) public func NSLStartServicesLookup() -> Int32 { -4 }
@c(_NSLContinueLookup) public func NSLContinueLookup() -> Int32 { -4 }
@c(_NSLCancelRequest) public func NSLCancelRequest() -> Int32 { -4 }
@c(_NSLDeleteRequest) public func NSLDeleteRequest() -> Int32 { -4 }
@c(_NSLParseServicesRequestPB) public func NSLParseServicesRequestPB() -> Int32 { -4 }
@c(_NSLParseServiceRegistrationPB) public func NSLParseServiceRegistrationPB() -> Int32 { -4 }
@c(_NSLGetErrorStringsFromResource) public func NSLGetErrorStringsFromResource() -> Int32 { -4 }
@c(_NSLServiceIsInServiceList) public func NSLServiceIsInServiceList() -> UInt8 { 0 }
@c(_NSLGetServiceFromURL) public func NSLGetServiceFromURL() -> Int32 { -4 }
@c(_NSLGetNeighborhoodLength) public func NSLGetNeighborhoodLength() -> Int32 { 0 }
@c(_NSLNewThread) public func NSLNewThread() -> Int32 { -4 }
@c(_NSLDisposeThread) public func NSLDisposeThread() -> Int32 { -4 }
@c(_URLGetURLAccessVersion) public func URLGetURLAccessVersion() -> Int32 { -4 }
@c(_URLSimpleDownload) public func URLSimpleDownload() -> Int32 { -4 }
@c(_URLDownload) public func URLDownload() -> Int32 { -4 }
@c(_URLSimpleUpload) public func URLSimpleUpload() -> Int32 { -4 }
@c(_URLUpload) public func URLUpload() -> Int32 { -4 }
@c(_URLNewReference) public func URLNewReference() -> Int32 { -4 }
@c(_URLDisposeReference) public func URLDisposeReference() -> Int32 { -4 }
@c(_URLOpen) public func URLOpen() -> Int32 { -4 }
@c(_URLAbort) public func URLAbort() -> Int32 { -4 }
@c(_URLGetDataAvailable) public func URLGetDataAvailable() -> Int32 { -4 }
@c(_URLGetBuffer) public func URLGetBuffer() -> Int32 { -4 }
@c(_URLReleaseBuffer) public func URLReleaseBuffer() -> Int32 { -4 }
@c(_URLGetProperty) public func URLGetProperty() -> Int32 { -4 }
@c(_URLGetPropertySize) public func URLGetPropertySize() -> Int32 { -4 }
@c(_URLSetProperty) public func URLSetProperty() -> Int32 { -4 }
@c(_URLGetCurrentState) public func URLGetCurrentState() -> Int32 { -4 }
@c(_URLGetError) public func URLGetError() -> Int32 { -4 }
@c(_URLIdle) public func URLIdle() -> Int32 { -4 }
@c(_URLGetFileInfo) public func URLGetFileInfo() -> Int32 { -4 }

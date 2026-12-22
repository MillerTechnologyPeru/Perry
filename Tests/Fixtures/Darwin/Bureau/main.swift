// AppKit's documents, printing, the pasteboard, file panels and promises,
// the workspace, sounds and speech, sharing, services, the Dock tile,
// alerts, gradients, shadows and color lists, and class and reference
// declarations, built on a Mac with Xcode. Each check prints its name and
// whether it held; the run on Apple's AppKit is the reference.
import AppKit

// The checks' colors are the light appearance's.
NSApplication.shared.appearance = NSAppearance(named: .aqua)
runGroups([
    "runGradientTests": runGradientTests,
    "runShadowTests": runShadowTests,
    "runColorListTests": runColorListTests,
    "runWindowDepthTests": runWindowDepthTests,
    "runImageFileTests": runImageFileTests,
    "runColorCodingTests": runColorCodingTests,
    "runColorListFileTests": runColorListFileTests,
    "runPasteboardTests": runPasteboardTests,
    "runDocumentTests": runDocumentTests,
    "runPrintingTests": runPrintingTests,
    "runFilePanelTests": runFilePanelTests,
    "runWorkspaceTests": runWorkspaceTests,
    "runSoundTests": runSoundTests,
    "runDockTileTests": runDockTileTests,
    "runSharingTests": runSharingTests,
    "runReferenceABITests": runReferenceABITests,
    "runAlertTests": runAlertTests,
    "runWorkspaceAdditionTests": runWorkspaceAdditionTests,
    "runPrintingAdditionTests": runPrintingAdditionTests,
    "runDocumentAdditionTests": runDocumentAdditionTests,
    "runFilePromiseTests": runFilePromiseTests,
    "runPasteboardFunctionTests": runPasteboardFunctionTests,
    "runClassAdditionTests": runClassAdditionTests,
    "runDeprecatedServicesTests": runDeprecatedServicesTests,
    "runSharingServicesTests": runSharingServicesTests,
    "runDocumentServicesTests": runDocumentServicesTests,
    "runPrintingServicesTests": runPrintingServicesTests,
    "runPasteboardServicesTests": runPasteboardServicesTests,
    "runSpeechTests": runSpeechTests,
    "runPersistentDocumentTests": runPersistentDocumentTests,
])

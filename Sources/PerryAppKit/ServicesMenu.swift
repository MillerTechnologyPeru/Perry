import PerryObjCInterop

// The private classes behind the Services menu. There are no services to
// offer here, so an entry has no bundle and the updater adds nothing, but
// programs ask the classes for these methods before they use them:
// Chromium checks that both have them, as it starts, and replaces the
// updater's.

@ObjCClass("_NSServiceEntry")
open class _NSServiceEntry: NSObject {
    public required override init() { super.init() }

    @ObjCMethod("bundleIdentifier") func bundleIdentifier() -> String? { nil }
}

@ObjCClass("_NSServicesMenuUpdater")
open class _NSServicesMenuUpdater: NSObject {
    public required override init() { super.init() }

    @ObjCMethod("populateMenu:withServiceEntries:forDisplay:")
    func populateMenu(_ menu: NSObject?, withServiceEntries entries: NSObject?, forDisplay display: Bool) {}
}

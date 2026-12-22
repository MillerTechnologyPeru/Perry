import Testing
@testable import AppKitPrivate

// The order a bar looks for items in was read back from the system's
// NSTouchBar on macOS 27.0.1: template items, then items made before, then
// the bar's own spaces, then the delegate.
@Suite("Touch bar") struct TouchBarTests {
    @Test func templatesComeFirst() {
        #expect(touchBarItemSource(for: "a", inTemplates: true, alreadyMade: true) == .template)
        #expect(touchBarItemSource(for: TouchBarStandardIdentifier.flexibleSpace, inTemplates: true, alreadyMade: false) == .template)
    }

    @Test func madeItemsAreKept() {
        #expect(touchBarItemSource(for: "a", inTemplates: false, alreadyMade: true) == .made)
    }

    @Test func spacesNeedNoDelegate() {
        for identifier in [TouchBarStandardIdentifier.fixedSpaceSmall, TouchBarStandardIdentifier.fixedSpaceLarge,
                           TouchBarStandardIdentifier.flexibleSpace, TouchBarStandardIdentifier.otherItemsProxy] {
            #expect(TouchBarStandardIdentifier.isStandard(identifier))
            #expect(touchBarItemSource(for: identifier, inTemplates: false, alreadyMade: false) == .standard)
        }
    }

    @Test func otherItemsAskTheDelegate() {
        #expect(!TouchBarStandardIdentifier.isStandard("a"))
        #expect(touchBarItemSource(for: "a", inTemplates: false, alreadyMade: false) == .delegate)
    }

    @Test func silentSinkShowsNothing() {
        #expect(!TouchBarSinks.current.isShowing(SilentTouchBarSink()))
    }
}

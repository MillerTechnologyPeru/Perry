import Foundation
import Testing
@testable import AppKitPrivate

@Suite("Sharing services") struct SharingServiceTests {
    @Test func namedServices() {
        #expect(SharingServiceCatalog.entry(named: "com.apple.share.Mail.compose")?.title == "Mail")
        #expect(SharingServiceCatalog.entry(named: "com.apple.share.System.add-to-aperture") == nil)
        #expect(SharingServiceCatalog.entry(named: "bogus") == nil)
    }

    @Test func whatEachTakes() throws {
        let mail = try #require(SharingServiceCatalog.entry(named: "com.apple.share.Mail.compose"))
        let airDrop = try #require(SharingServiceCatalog.entry(named: "com.apple.share.AirDrop.send"))
        let readingList = try #require(SharingServiceCatalog.entry(named: "com.apple.share.System.add-to-safari-reading-list"))
        let desktop = try #require(SharingServiceCatalog.entry(named: "com.apple.share.System.set-desktop-image"))
        #expect(mail.canShare([.text]) && mail.canShare([.webURL]) && !mail.canShare([]))
        #expect(!airDrop.canShare([.text]) && airDrop.canShare([.webURL]))
        #expect(readingList.canShare([.webURL]) && !readingList.canShare([.text, .webURL]))
        #expect(desktop.canShare([.file(pathExtension: "PNG")]) && !desktop.canShare([.file(pathExtension: "txt")]) && !desktop.canShare([.webURL]))
    }

    @Test func mailto() {
        #expect(SharingServiceCatalog.mailtoURL(recipients: ["a@b.c", "d@e.f"], subject: "Hi there", body: nil)?.absoluteString
                == "mailto:a@b.c,d@e.f?subject=Hi%20there")
        #expect(SharingServiceCatalog.mailtoURL(recipients: [], subject: nil, body: "x&y")?.absoluteString == "mailto:?body=x%26y")
    }
}

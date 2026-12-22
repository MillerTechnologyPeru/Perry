import Testing
@testable import AppKitPrivate

@Suite("System images") struct SystemImageTests {
    @Test func sizesAndKinds() {
        #expect(SystemImages.image(named: "NSAddTemplate") == SystemImage(width: 18, height: 17, isTemplate: true))
        #expect(SystemImages.image(named: "NSCaution") == SystemImage(width: 32, height: 32, isTemplate: false))
        #expect(SystemImages.image(named: "NSApplicationIcon") == SystemImage(width: 128, height: 128, isTemplate: false))
        #expect(SystemImages.image(named: "NSStatusAvailable") == SystemImage(width: 16, height: 16, isTemplate: false))
    }

    @Test func unknownNames() {
        #expect(SystemImages.image(named: "NSBogusThing") == nil)
        #expect(SystemImages.image(named: "") == nil)
        #expect(SystemImages.names.count == 139)
    }

    @Test func everyTemplateIsNamedSo() {
        for name in SystemImages.names where SystemImages.image(named: name)?.isTemplate == true {
            #expect(name.hasSuffix("Template") || name.hasPrefix("NSTouchBar"), "\(name)")
        }
    }
}

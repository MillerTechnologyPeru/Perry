import Foundation
import Testing
@testable import AppKitPrivate

@Suite struct PrinterDescriptionTests {
    let table = PrinterDescription(text: """
    *PPD-Adobe: "4.3"
    *% A comment: not an entry
    *ModelName: "Example Printer"
    *ColorDevice: True
    *LanguageLevel: "3"
    *DefaultResolution: 300x300dpi
    *DefaultPageSize: Letter
    *PageSize Letter/US Letter: "<</PageSize[612 792]>>setpagedevice"
    *PageSize A4/A4: "<</PageSize[595 842]
    /ImagingBBox null>>setpagedevice"
    *PageSize Letter/Again: "x"
    *PaperSize: "612 792"
    *Area: "1 2 3 4"
    *Ratio: 0.5
    """)

    @Test func plainEntries() {
        #expect(table.string(for: "ModelName") == "Example Printer")
        #expect(table.string(for: "DefaultPageSize") == "Letter")
        #expect(table.string(for: "PageSize") == nil)
        #expect(table.string(for: "Missing") == nil)
        #expect(table.contains("PageSize") && !table.contains("Missing"))
    }

    @Test func listsAreOptionsOrValues() {
        #expect(table.strings(for: "PageSize") == ["Letter", "A4"])
        #expect(table.strings(for: "DefaultPageSize") == ["Letter"])
        #expect(table.strings(for: "Missing") == nil)
    }

    @Test func numbersAndFlags() {
        #expect(table.flag(for: "ColorDevice"))
        #expect(table.flag(for: "LanguageLevel"))
        #expect(table.flag(for: "DefaultResolution"))
        #expect(!table.flag(for: "DefaultPageSize"))
        #expect(table.number(for: "DefaultResolution") == 300)
        #expect(table.number(for: "Ratio") == 0.5)
        #expect(table.number(for: "ColorDevice") == 0)
        #expect(table.numbers(for: "PaperSize") == [612, 792])
        #expect(table.numbers(for: "Area") == [1, 2, 3, 4])
        #expect(table.numbers(for: "ModelName") == [])
    }

    @Test func multilineValuesAreJoined() {
        #expect(table.entries.first { $0.option == "A4" }?.value.contains("ImagingBBox") == true)
    }

    @Test func encapsulatedPostScript() {
        let data = EncapsulatedPostScript.file(width: 10, height: 5, pixelsWide: 2, pixelsHigh: 1, rgb: [255, 0, 0, 0, 0, 255])
        let text = String(decoding: data, as: UTF8.self)
        #expect(text.hasPrefix("%!PS-Adobe-3.0 EPSF-3.0\n%%BoundingBox: 0 0 10 5\n"))
        #expect(text.contains("ff00000000ff\n"))
        #expect(text.contains("2 1 8 [2 0 0 -1 0 1]"))
        #expect(text.hasSuffix("showpage\n%%EOF\n"))
    }
}

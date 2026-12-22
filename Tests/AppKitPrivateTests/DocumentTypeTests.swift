import Testing
import Foundation
@testable import AppKitPrivate

private let info: [String: Any] = ["CFBundleDocumentTypes": [
    ["CFBundleTypeName": "Text", "LSItemContentTypes": ["public.plain-text"], "CFBundleTypeExtensions": ["txt", "TEXT"],
     "NSDocumentClass": "TextDocument", "CFBundleTypeRole": "Editor"],
    ["CFBundleTypeName": "Picture", "CFBundleTypeExtensions": ["pic"], "NSDocumentClass": "PictureDocument", "CFBundleTypeRole": "Viewer"],
    ["CFBundleTypeName": "Bundle", "CFBundleTypeExtensions": ["pic"], "NSDocumentClass": "PictureDocument", "LSTypeIsPackage": true],
    ["CFBundleTypeExtensions": ["nothing"]],
    ["CFBundleTypeName": "Anything", "CFBundleTypeExtensions": ["*"], "CFBundleTypeRole": "Viewer"],
]]

@Test func documentTypesComeFromTheInfoDictionary() {
    let list = DocumentTypeList(infoDictionary: info)
    #expect(list.types.map(\.name) == ["Text", "Picture", "Bundle", "Anything"])
    #expect(list.types[0].identifier == "public.plain-text" && list.types[1].identifier == "Picture")
    #expect(list.types[2].isPackage && list.types[2].role == "Editor")
    #expect(DocumentTypeList(infoDictionary: nil).types.isEmpty)
}

@Test func documentTypesByClass() {
    let list = DocumentTypeList(infoDictionary: info)
    #expect(list.readableTypes(ofClass: "PictureDocument") == ["Picture", "Bundle"])
    #expect(list.writableTypes(ofClass: "PictureDocument") == ["Bundle"])
    #expect(list.writableTypes(ofClass: "TextDocument") == ["public.plain-text"])
    #expect(list.classNames == ["TextDocument", "PictureDocument"])
    #expect(list.defaultType == "public.plain-text")
}

@Test func documentTypesByNameAndExtension() {
    let list = DocumentTypeList(infoDictionary: info)
    #expect(list.type(named: "Text")?.name == "Text" && list.type(named: "public.plain-text")?.name == "Text")
    #expect(list.type(forExtension: "TXT")?.name == "Text")
    #expect(list.type(forExtension: "pic")?.name == "Picture")
    #expect(list.type(forExtension: "pic", isDirectory: true)?.name == "Bundle")
    #expect(list.type(forExtension: "zzz")?.name == "Anything")
    #expect(list.extensions(forType: "public.plain-text") == ["txt", "TEXT"])
    #expect(list.extensions(forType: "none").isEmpty)
}

@Test func changeCountCountsUndoneChangesBack() {
    var count = DocumentChangeCount()
    var edited: [Bool] = []
    for change: UInt in [0, 1, 1, 2, 5] {
        count.apply(change)
        edited.append(count.isEdited)
    }
    #expect(edited == [true, false, true, false, true])
    count.apply(4)
    #expect(count.isEdited && !count.hasUnautosavedChanges)
    count.apply(256)
    #expect(count.hasUnautosavedChanges)
    count.apply(2)
    count.apply(3)
    #expect(count.isEdited && !count.hasUnautosavedChanges)
    count.apply(99)
    #expect(count.isEdited)
}

@Test func recentDocumentsAreNewestFirstAndCapped() {
    var list = RecentDocumentList<String>(maximumCount: 3)
    for name in ["a", "b", "c", "d"] { list.note(name) }
    #expect(list.items == ["d", "c", "b"])
    list.note("c")
    #expect(list.items == ["c", "d", "b"])
    list.clear()
    #expect(list.items.isEmpty)
}

@Test func paperSizesByNameAndSize() {
    #expect(PaperSizes.paper(named: "na-letter")?.width == 612)
    #expect(PaperSizes.paper(width: 842, height: 595)?.name == "iso-a4")
    #expect(PaperSizes.paper(width: 595.2, height: 841.68)?.name == "iso-a4")
    #expect(PaperSizes.paper(width: 100, height: 100) == nil)
    #expect(PaperSizes.oriented(width: 612, height: 792, landscape: true) == (792, 612))
    #expect(PaperSizes.oriented(width: 792, height: 612, landscape: false) == (612, 792))
    let bounds = PaperSizes.imageableBounds(width: 612, height: 792)
    #expect(bounds == (18, 40, 576, 734))
}

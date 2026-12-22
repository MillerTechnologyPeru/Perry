import AppKit
import Foundation

// Sharing services. The values were read back from the system's own
// AppKit on macOS 27.0.1 with the same calls; nothing is shared through
// the system's services here.

private final class ShareListener: NSObject, NSSharingServiceDelegate, NSSharingServicePickerDelegate {
    var log: [String] = []
    func sharingService(_ sharingService: NSSharingService, willShareItems items: [Any]) { log.append("will \(items.count)") }
    func sharingService(_ sharingService: NSSharingService, didShareItems items: [Any]) { log.append("did \(items.count)") }
    func sharingService(_ sharingService: NSSharingService, didFailToShareItems items: [Any], error: Error) { log.append("failed") }
}

func runSharingTests() {
    let named: [(NSSharingService.Name, String)] = [
        (.composeEmail, "Mail"), (.composeMessage, "Messages"), (.sendViaAirDrop, "AirDrop"),
        (.addToSafariReadingList, "Add to Reading List"), (.addToIPhoto, "Add to Photos"),
        (.useAsDesktopPicture, "Set Desktop Picture"), (.cloudSharing, "Share File"),
    ]
    for (name, title) in named {
        let service = NSSharingService(named: name)
        check(service?.title == title && service?.menuItemTitle == title, "the service \(name.rawValue) is \(title)")
        check(service?.canPerform(withItems: nil) == false, "\(title) shares nothing without items")
    }
    check(NSSharingService(named: .addToAperture) == nil && NSSharingService(named: NSSharingService.Name("bogus")) == nil,
          "services that are gone")
    let web = URL(string: "https://example.com")!
    let mail = NSSharingService(named: .composeEmail)
    check(mail?.canPerform(withItems: ["x"]) == true && mail?.canPerform(withItems: [web]) == true && mail?.canPerform(withItems: []) == false,
          "Mail shares text and links")
    let airDrop = NSSharingService(named: .sendViaAirDrop)
    check(airDrop?.canPerform(withItems: ["x"]) == false && airDrop?.canPerform(withItems: [web]) == true, "AirDrop shares links, not text")
    let readingList = NSSharingService(named: .addToSafariReadingList)
    check(readingList?.canPerform(withItems: ["x"]) == false && readingList?.canPerform(withItems: [web]) == true, "the reading list takes links")
    let desktop = NSSharingService(named: .useAsDesktopPicture)
    check(desktop?.canPerform(withItems: ["x"]) == false && desktop?.canPerform(withItems: [web]) == false, "the desktop takes pictures")

    let image = NSImage(size: NSSize(width: 16, height: 16))
    var ran = 0
    let custom = NSSharingService(title: "Mine", image: image, alternateImage: nil) { ran += 1 }
    check(custom.title == "Mine" && custom.menuItemTitle == "Mine" && custom.image === image, "a block service")
    check(custom.alternateImage === image, "the picture stands in for the alternate one")
    check(!custom.canPerform(withItems: nil) && custom.canPerform(withItems: []) && custom.canPerform(withItems: ["x"]), "a block service shares any list")
    check(custom.recipients == nil && custom.subject == nil && custom.messageBody == nil && custom.permanentLink == nil
          && custom.accountName == nil && custom.attachmentFileURLs == nil, "a service's message")
    custom.menuItemTitle = "M"
    check(custom.menuItemTitle == "M" && custom.title == "Mine", "the menu title is apart from the title")
    let listener = ShareListener()
    custom.delegate = listener
    custom.perform(withItems: ["a", "b"])
    check(ran == 1 && listener.log == ["will 2", "did 2"], "the block runs between the delegate's calls: \(listener.log)")
    custom.perform(withItems: [])
    check(ran == 2, "an empty list runs the block too")

    let picker = NSSharingServicePicker(items: ["x"])
    check(picker.delegate == nil, "a picker has no delegate")
    let item = picker.standardShareMenuItem
    check(item.title == "Share\u{2026}" && item.submenu == nil && item.action == NSSelectorFromString("_performStandardShareMenuItem:"),
          "the Share menu item")
    check(picker.standardShareMenuItem !== item, "a new menu item each time")
}

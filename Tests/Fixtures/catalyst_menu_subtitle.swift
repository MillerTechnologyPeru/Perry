// Compile against Perry's UIKit overlay for Intel Mac Catalyst.
import UIKit

@available(macCatalyst 15.0, *)
@MainActor
func checkMenuSubtitle() {
    // Name the initializer explicitly to exercise the entry point without
    // preferredElementSize even on a newer SDK.
    let make = UIMenu.init(title:subtitle:image:identifier:options:children:)
    let child = make("Open", nil, nil, nil, [], [])
    let menu = make("File", "Documents", nil, nil, [.displayInline], [child])
    precondition(menu.title == "File" && menu.subtitle == "Documents")
    precondition(menu.options.contains(.displayInline))
    precondition(menu.children.count == 1 && menu.children.first === child)
    precondition(child.subtitle == nil)
}

if #available(macCatalyst 15.0, *) {
    checkMenuSubtitle()
}

# _SpriteKit_SwiftUI

Perry's `_SpriteKit_SwiftUI.framework`: SpriteKit's SwiftUI API, the framework
Apple's `SpriteView` is in (SpriteKit's cross-import overlay with SwiftUI).
`SpriteView` presents its scene in Perry's `SKView`, setting the view's
options, debug options, pause and frame rate at each update.
`Scripts/build-spritekit-swiftui.sh` builds it on a Mac, after
`Scripts/build-swiftui.sh`, against Perry's SwiftUI; it is installed as
`_SpriteKit_SwiftUI.framework/_SpriteKit_SwiftUI` in the Swift runtime's
directory.

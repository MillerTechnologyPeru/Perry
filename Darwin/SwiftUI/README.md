# SwiftUI

Perry builds OpenSwiftUI as SwiftUI.framework with library evolution and
SwiftUI's ABI names so apps built against Apple's SwiftUI can bind to it.
`Scripts/build-swiftui.sh` builds it on a Mac into the Swift runtime directory
(`PERRY_SWIFT_RUNTIME`).

## App platforms

| App | Architectures | SwiftUI backend |
| --- | --- | --- |
| macOS | arm64 and x86_64 | OpenSwiftUI's AppKit hosting and renderer |
| iOS | arm64 | UIKit |
| Mac Catalyst | arm64 and x86_64 | UIKit |

Perry selects the runtime from the main executable's Mach-O platform
before loading its dependencies. In installations with platform directories,
each app finds SwiftUI under `platforms/ios`, `platforms/macos`, or
`platforms/maccatalyst` inside `PERRY_SWIFT_RUNTIME`. Catalyst shares the
macOS standard library and common overlays. Older flat runtimes continue to
use their existing lookup rules.

Native macOS uses upstream OpenSwiftUI's `NSHostingView` and
`NSHostingController` with Perry's AppKit provider. The older Catalyst
framework used an AppKit wrapper that presented a UIKit hosting window's
layer for native macOS apps.

## Sources

The build script fetches OpenSwiftUI from the Perry fork at the commit pinned
in the script (currently `6c0ba6bd6e2f613fccb56807a5df07b46b182413`). It
stages the package next to its local dependencies and applies
`OpenSwiftUI-Perry.patch`, which carries Perry's edits from the former source
copy. The Git objects are cached under `.build/perry-swiftui/upstream`.

The other packages keep their MIT-licensed sources here:

- `OpenAttributeGraph`: https://github.com/OpenSwiftUIProject/OpenAttributeGraph at d4d2376.
- `Compute`: https://github.com/OpenSwiftUIProject/Compute at 41ecaef. This is the
  attribute graph the build uses.
- `OpenRenderBox`: https://github.com/OpenSwiftUIProject/OpenRenderBox at 905042e.
- `OpenCoreGraphics`: https://github.com/OpenSwiftUIProject/OpenCoreGraphics at 74786b9.

The build script fetches what these packages use under other licenses from
the same commits, into paths `.gitignore` lists:

- The Swift corelibs headers (`SwiftCorelibs`), `TargetConditionals.h`,
  `CFRuntime.h`, `SwiftBridging.h` and `CFCGTypes.h` copies, Apache 2.0.
- Swift's runtime headers, which upstream keeps as git submodules.

Swift Numerics, Swift Syntax (for macros), SymbolLocator and
DarwinPrivateFrameworks remain package dependencies.

`Stubs/libswiftDemangle.tbd` lists the exports of Swift's
`libswiftDemangle.dylib` that Compute calls. The iOS SDK does not ship this
library, but the Swift runtime directory does.

## Changes for Apple's ABI

The `perry` branch adds `OPENSWIFTUI_AS_SWIFTUI`, which the build script sets:

- Protocol descriptors and interposed symbols take the module's ABI name,
  `SwiftUI`.
- Xcode Preview hooks, preview shims and `DeveloperToolsSupport` are left
  out, since the iOS SDK's are Apple's SwiftUI.
- `SceneBuilder` is a struct, as SwiftUI declares it.
- `WindowGroup` has `init(id:title:lazyContent:)`, which SwiftUI's inlinable
  initializers call.

Perry uses the upstream toolbar content types with its navigation bar
renderer. The patch keeps Perry's UIKit implementations of Canvas and
ImageRenderer, which draw without Apple's RenderBox.

The build also compiles against a copy of the SDK's UIKit interface without
`import SwiftUICore`, which would otherwise bring in Apple's SwiftUI types
next to these, and against Perry's DeveloperToolsSupport
(`Scripts/build-framework.sh DeveloperToolsSupport`, built first if
missing) in place of the SDK's, whose resources' names and bundles SwiftUI
reads through Perry's SPI; SwiftUI links that framework by path.
`_MapKit_SwiftUI` (`Scripts/build-mapkit-swiftui.sh`) compiles against this
build's modules, so it is rebuilt after SwiftUI.

Observation is Swift's own, not OpenObservation, so views track the
`@Observable` types of apps built against Apple's SDK. SwiftUI records and
installs tracking through Observation's SPI (`ObservationTracking._AccessList`,
`_installTracking`, `init(_:)`, `changed`), which `libswiftObservation`
exports but the SDK's interface leaves out; the build compiles against a copy
of that interface declaring it. The access list Observation records into is
the thread-specific value of Darwin's reserved key 106, which
`ObservationThreadLocal.swift` reads and writes.

Compare the exported Swift symbols with an app's imports to find what is
still missing:

```sh
dyld_info -imports App.app/App | grep -o '_$s7SwiftUI[^ ]*' | sort -u \
  | comm -23 - <(nm -gU SwiftUI.framework/SwiftUI | awk '{print $3}' | sort -u)
```

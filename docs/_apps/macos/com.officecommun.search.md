---
name: Search
bundle_id: "com.officecommun.search"
platform: macos
kind: app
developer: Office Commun
reports:
  - pr: 1158
    date: 2026-12-30
    perry: "f2ac2210"
    platform: macos
    cpu: x86_64
    app_version: "1.0.31"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1680x1050"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "PERRY_BITMAP_RENDERER=cairo"
      - "PERRY_APPKIT_TRACE=1"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "LIBGL_ALWAYS_SOFTWARE=1"
    level: 1
    source: body
    notes: Aborts before a window opens while resolving SearchApp.Body. Browsing was not tested.
---

### Intel startup and window style

I tested [Search for Intel Mac](https://searchbrowser.app/download/intel)
build 202612281226 twice with separate home directories and networking
disabled. Both launches exited with status 134. Swift failed to demangle
the associated type witness for `Body` in `Search.SearchApp: App`.
Perry reported 354 unresolved imports and 143 missing weak imports
in the main executable.

The installed SwiftUI framework lacked all nine imports for Window,
HiddenTitleBarWindowStyle and Scene.windowStyle. Run
`Scripts/test-search-windows.sh Search.app SwiftUI.framework/SwiftUI`
to compare a new framework with the executable.

An isolated Intel Mach-O object built with test interfaces exported all
nine symbols. A host test applied the hidden title bar preference to two
scene items. The full SwiftUI build needs the macOS SDK. Startup with
the new framework and the appearance of the title bar remain unverified.

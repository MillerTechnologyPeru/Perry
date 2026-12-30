---
name: Craft
bundle_id: "com.lukilabs.lukiapp"
platform: macos
kind: app
developer: Craft Docs Limited
tags: [Swift, ObjC]
reports:
  - pr: 1054
    date: 2026-12-30
    perry: "4d9b6cfd"
    platform: macos
    cpu: x86_64
    app_version: "3.7.4 (2859)"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=15.6"
      - "PERRY_BITMAP_RENDERER=cairo"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 1
    source: body
    notes: Craft reaches window presentation after scene role, view mask and interaction fixes. An unavailable Core Image linear gradient filter stops startup before a usable window appears.
---

Launched the x86_64 Mac Catalyst slice of [Craft](https://www.craft.do/download)
in a fresh offline profile with default error handling. The initial launch
crashed in scene configuration when Craft read the missing external display
role as a string. After resolving that role, the app loaded AppKitGlue and
stopped at `-[UIView setMaskView:]`.

With view masks implemented, Craft reached window creation. Swift then
rejected a UIContextMenuInteraction in an array of UIInteraction objects.
The Intel fixtures cover scene role lookup, mask attachment and replacement,
and Objective-C interaction protocol conformance.

With UIInteraction registered, Craft reached `makeKeyAndVisible` and
aborted on the unrecognized `+[CIFilter linearGradientFilter]` selector.
No usable window appeared. Sign-in and document editing remain untested.

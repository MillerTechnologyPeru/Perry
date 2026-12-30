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
  - pr: 1055
    date: 2026-12-30
    perry: "12af03f1"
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
    notes: Craft passes the linear gradient call and aborts at the Swift UIMenu initializer with a subtitle and no preferred element size. No usable editor appears.
  - pr: 1056
    date: 2026-12-30
    perry: "8641b2c0"
    platform: macos
    cpu: x86_64
    app_version: "3.7.4 (2859)"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64 with local UIKit subtitle overlay>"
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
    notes: The local overlay passes menu setup and the UIKit build handles glyph locations and text view layout managers. Craft traps during startup before the editor is usable.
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


## Linear gradient retest in #1055

Retested the same Intel build offline in a fresh profile. The typed
linear gradient factory now uses the existing Core Image renderer.
A separate x86_64 Mac Catalyst fixture changed the endpoints through
both the typed and key-value APIs and verified three RGBA8 samples
from a red-to-blue gradient.

Craft passed gradient setup and stopped at the Swift initializer
`UIMenu.init(title:subtitle:image:identifier:options:children:)`.
The installed UIKit overlay exports a version without a subtitle
and another with a preferred element size. Neither matches this call.
The editor still did not appear.


## Menu and text layout retest in #1056

Launched the Intel Mac Catalyst build offline with default error handling.
The installed Swift runtime lacks the menu initializer from #1055.
For this test, a local Mach-O library re-exported its UIKit overlay and
added the subtitle overload. It used Swift IR retargeted on Linux with
minimal Objective-C declarations and the existing menu initializer.
The full Xcode overlay build remains unverified.

Craft then stopped at `locationForGlyphAtIndex:` and, after that was
implemented, at `layoutManager` on a text view. The Intel fixtures
checked line breaks, padding, wrapping, and edits through both the text
view and its storage with the Core Text engine off and on.

With those changes, Craft created a window and started compositing.
Two fresh launches ended with signal 4 at `Craft+0x4f4d54` after
warnings about inserting nil subviews. The cause is still unknown.
No usable document window appeared.

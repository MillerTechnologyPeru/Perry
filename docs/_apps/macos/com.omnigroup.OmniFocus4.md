---
name: OmniFocus
bundle_id: "com.omnigroup.OmniFocus4"
platform: macos
kind: app
developer: The Omni Group
tags: [Swift, ObjC]
reports:
  - pr: 648
    date: 2026-12-11
    perry: "347bbc71"
    platform: macos
    cpu: x86_64
    app_version: "4.10.2"
    hardware: Dell OptiPlex 7020
    os: Debian 13
    level: 2
    source: body
    notes: Shows its SwiftUI welcome window in Dark Aqua, and Continue steps through its three pages to Set Up. The welcome pictures are missing and each page's text is cut off at the end.
  - pr: 957
    date: 2026-12-29
    perry: "abf78b65"
    platform: macos
    cpu: x86_64
    app_version: "4.9.3"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OBJC_UNRECOGNIZED=continue"
      - "PERRY_OS_VERSION=15.6"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
    level: 1
    source: body
    notes: Resolves framework colors but aborts while resolving WelcomeView.Body in macOS SwiftUI. With the alternate SwiftUI library the File menu opens over a blank window.
  - pr: 1008
    date: 2026-12-29
    perry: "ecf973d4"
    platform: macos
    cpu: x86_64
    app_version: "4.9.3"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_SWIFT_RUNTIME=/workspace/omflat"
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OBJC_UNRECOGNIZED=continue"
      - "PERRY_OS_VERSION=15.6"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
      - "LP_NUM_THREADS=2"
      - "VK_DRIVER_FILES=/workspace/apt/root/usr/share/vulkan/icd.d/lvp_icd.json"
    level: 2
    source: body
    notes: With the flat runtime and both continuation flags, Continue advances through three welcome pages to Set Up. Artwork is missing. Default error handling stops at WidgetKit.
---

### 4.9.3

The Intel build passes the lookup of named colors in OmniFocusUI.framework.
The macOS SwiftUI library from [run 52414700259](https://github.com/MillerTechnologyPeru/Perry/actions/runs/52414700259)
lacks the `TabView` type descriptor and selection initializer.

A second test used the same x86_64 Mac executable and a flat runtime
directory containing the files from `platforms/maccatalyst` and the
remaining files from `platforms/macos` in that artifact. This resolved
both imports. The File menu opened, but the welcome area remained empty
even after resizing. Setup was not reached.

### 4.9.3 retest in #1008

With the SwiftUI hosting fix from #1007 and the flat runtime above,
the welcome window now shows text and a working Continue button. The
first two pages lack artwork, and some text sits against the page control.
The third page describes sync and licensing and offers Set Up. Account
setup, trials and task management were not tested.

With default error handling, launch now passes the launch data calls
and stops at WidgetCenter metadata. With only
`PERRY_UNIMPLEMENTED=continue`, the second Continue click stops at
`-[RBAnimation addBezierDuration:controlPoint1:controlPoint2:]`.
Both continuation flags were needed to reach the third page.

### 4.10.2

OmniFocus's first-run window is a SwiftUI `WelcomeView` in an
`NSHostingView`, inside a window controller whose nib comes from
`-windowNibPath` (#635). Perry's SwiftUI draws the hosting view's content
inside AppKit (#637), in the view's appearance, so the window is dark as
OmniFocus asks (#639), and updates it after the first frame (#648).

The welcome pictures, such as `Welcome/hero`, are in an asset catalog
compressed with CoreUI's deepmap2, which Perry can't decode; extracting
them on a Mac with `Scripts/extract-assets.sh` gives Perry PNGs to use
instead. Tested with the x86_64 SwiftUI runtime from CI.

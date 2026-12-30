---
name: OmniGraffle
bundle_id: "com.omnigroup.OmniGraffle7"
platform: macos
kind: app
developer: The Omni Group
tags: [ObjC, Swift]
reports:
  - pr: 1040
    date: 2026-12-29
    perry: "52de1898"
    platform: macos
    cpu: x86_64
    app_version: "7.26.1"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "PERRY_SWIFT_RUNTIME=<flat runtime with local WidgetCenter test build>"
      - "PERRY_OS_VERSION=15.6"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
    level: 1
    source: body
    notes: Loads the main nib and creates a 100 by 20 window, then aborts in OGGraphicTool while loading tool presets. No usable editor appeared.
---

### 7.26.1

Tested the Intel slice of the [vendor download](https://downloads.omnigroup.com/software/macOS/14/OmniGraffle-7.26.1.dmg)
offline in a fresh profile with the local Swift runtime described in #1030.
Neither continuation flag was set. The initial launch stopped at
`gclRegisterBlockKernelMap` before reaching the main interface.

With #1040 the main nib loads 430 objects. The process opens
`ToolPresets_MaciOS.graffle`, then aborts in OGGraphicTool.m at line 155
because `sharedToolPresetsPortfolio.models.count > 1` fails. The compressed
property list contains five sheets. The cause of the missing models
remains unknown. Document editing and export were unreachable.

A separate x86_64 test of 7.18.6 stopped earlier at the Swift
`URLResourceValues.isUbiquitousItem` getter. With
`PERRY_UNIMPLEMENTED=continue` it reached the same preset assertion.

---
name: Pacifist
bundle_id: "com.charlessoft.pacifist"
platform: macos
kind: app
developer: CharlesSoft
tags: [Swift, ObjC]
reports:
  - pr: 962
    date: 2026-12-29
    perry: "647fb923"
    platform: macos
    cpu: x86_64
    app_version: "4.1.6"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OBJC_UNRECOGNIZED=continue"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
    level: 1
    source: body
    notes: Loads the main nib and shows an error that /usr/bin/hdiutil is missing. Package browsing and extraction remain untested.
---

The Intel slice of the universal disk image ran under Xvfb with the macOS
Swift runtime from [run 52414700259](https://github.com/MillerTechnologyPeru/Perry/actions/runs/52414700259).
Drawing the gradient buttons during startup needs a bitmap graphics
context, a Core Image linear gradient and a copy of the button shadow.
With these in place the app reaches its command-line tool check.
Dismissing the alert closes the window.

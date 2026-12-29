---
name: Swinsian
bundle_id: "com.swinsian.Swinsian"
platform: macos
kind: app
developer: Swinsian
tags: [Swift, ObjC]
reports:
  - pr: 963
    date: 2026-12-29
    perry: "0f0e8ab7"
    platform: macos
    cpu: x86_64
    app_version: "3.0.8"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OBJC_UNRECOGNIZED=continue"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
    level: 3
    source: body
    notes: Opens the welcome window and empty music library. The inspector text is clipped and folder selection fails with no supported SDL dialog driver.
---

Tested the Intel slice of the [3.0.8 archive](https://www.swinsian.com/sparkle/Swinsian_3.0.8.zip)
offline in Xvfb with a fresh profile and the macOS Swift runtime from
[run 52414700259](https://github.com/MillerTechnologyPeru/Perry/actions/runs/52414700259).

Choosing Do Not Move brings up the library, sidebar and track table.
Choose a folder to import reaches the file panel, which logs an unsupported
dialog driver. Import and playback remain untested.

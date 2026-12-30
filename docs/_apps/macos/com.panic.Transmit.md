---
name: Transmit
bundle_id: "com.panic.Transmit"
platform: macos
kind: app
developer: Panic
reports:
  - pr: 1004
    date: 2026-12-29
    perry: "d1e66d97"
    platform: macos
    cpu: x86_64
    app_version: "5.9.2"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
    level: 1
    source: body
    notes: Startup reaches SMLoginItemSetEnabled and aborts before a window appears. Diagnostic continuation reaches a nil dictionary value during document setup.
---

Tested the Intel slice of [Transmit 5.9.2](https://download.panic.com/transmit/Transmit%205.9.2.zip) (502866) offline with a fresh profile and the [x86_64 Swift runtime](https://github.com/MillerTechnologyPeru/Perry/actions/runs/52414700259).

With both `PERRY_UNIMPLEMENTED=continue` and `PERRY_OBJC_UNRECOGNIZED=continue`, AppKit creates two windows. Neither appears before NSDictionary rejects a nil object at index zero. File browsing and transfers remain unverified.

---
name: Telegram
bundle_id: "ru.keepcoder.Telegram"
platform: macos
kind: app
developer: Telegram Messenger LLP
reports:
  - pr: 953
    date: 2026-12-29
    perry: "ba2d1fad"
    platform: macos
    cpu: x86_64
    app_version: "13.5.0"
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
    level: 1
    source: body
    notes: Opens a blank window with a menu bar and crashes before sign-in on a background thread.
---

The Intel slice of the native macOS download from telegram.org (build
283726) ran offline under Xvfb with a fresh profile. The macOS Swift
runtime came from [run 52414700259](https://github.com/MillerTechnologyPeru/Perry/actions/runs/52414700259).

The app gets past IOSurface creation and concurrent bundle lookups. The
log reports an unresolved Swift NSSet initializer. A worker then calls
address zero with Telegram+0x5989 on the stack. No login prompt appeared.

---
name: foobar2000
bundle_id: "com.foobar2000.mac"
platform: macos
kind: app
developer: Peter Pawlowski
reports:
  - pr: 964
    date: 2026-12-29
    perry: "06511038"
    platform: macos
    cpu: x86_64
    app_version: "2.26.5"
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
    notes: Waits at startup without opening a window. No library or playback.
---

Tested the Intel slice of the [official Mac download](https://www.foobar2000.org/mac)
with a fresh profile offline under Xvfb and the macOS Swift runtime from
[run 52414700259](https://github.com/MillerTechnologyPeru/Perry/actions/runs/52414700259).

The app now resolves initstate and setstate. With the NSRunLoop change,
startup alternates polling with short sleeps. In a three-second sample
the process used 5.3% of one core, down from 98.5% with only the random
state change. No player window appeared during the first minute.

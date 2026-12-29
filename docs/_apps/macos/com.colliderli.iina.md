---
name: IINA
bundle_id: "com.colliderli.iina"
platform: macos
kind: app
developer: IINA
reports:
  - pr: 951
    date: 2026-12-29
    perry: "521b9217"
    platform: macos
    cpu: x86_64
    app_version: "1.5.1"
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
    notes: Opens the welcome window, File menu and Open URL dialog. The window is too narrow and opening a local FLAC crashes before playback.
---

The Intel slice of the official 1.5.1 DMG ran under Xvfb with PerryCFNetwork
and PerryJavaScriptCore. The macOS Swift runtime came from the
`perry-swift-runtime-x86_64` artifact of
[run 52414700259](https://github.com/MillerTechnologyPeru/Perry/actions/runs/52414700259)
at commit `2880e7e5`. Without JavaScriptCore the bundled user script plugin
stopped startup.

A fresh profile displayed the Highlights window with an offline error and
the welcome window with overlapping controls. Open URL accepted a test
address and Cancel closed the dialog. A separate launch with a local silent
FLAC file crashed in Swift Foundation from PlayerCore.openURLs. The bundled
`iina-cli --help` printed its usage and exited successfully.

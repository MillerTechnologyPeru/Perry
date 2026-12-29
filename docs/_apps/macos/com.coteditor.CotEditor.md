---
name: CotEditor
bundle_id: "com.coteditor.CotEditor"
platform: macos
kind: app
developer: CotEditor Project
reports:
  - pr: 952
    date: 2026-12-29
    perry: "5203cc0a"
    platform: macos
    cpu: x86_64
    app_version: "2.5.7"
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
    args: ["sample.txt"]
    level: 3
    source: body
    notes: Opens an Untitled window with menus and status fields. Neither the supplied text nor typed characters appear.
  - pr: 952
    date: 2026-12-29
    perry: "5203cc0a"
    platform: macos
    cpu: x86_64
    app_version: "7.1.2"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OBJC_UNRECOGNIZED=continue"
      - "PERRY_OS_VERSION=26.0"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
    level: 1
    source: body
    notes: Crashes in libswiftCore after an unresolved Foundation NotificationCenter.ObservationToken metadata request.
---

The Intel builds from the official GitHub releases ran under Xvfb with the
macOS Swift runtime from
[run 52414700259](https://github.com/MillerTechnologyPeru/Perry/actions/runs/52414700259).
On 2.5.7 the document nib now sets the split view divider color without
raising an exception. The window receives key events but the editor stays
blank. Versions 3.9.7 and 4.2.0 also pass the divider setup and then trap
inside CotEditor. Version 7.1.2 fails before opening a window.

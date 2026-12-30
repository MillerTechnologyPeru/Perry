---
name: RustDesk
bundle_id: "com.carriez.rustdesk"
platform: macos
kind: app
developer: RustDesk
reports:
  - pr: 1021
    date: 2026-12-29
    perry: "c4a954e9"
    platform: macos
    cpu: x86_64
    app_version: "1.5.3"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_METAL_TRACE=1"
      - "PERRY_UIKIT_TOUCH_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "VK_DRIVER_FILES=<Mesa lvp_icd.json>"
      - "LP_NUM_THREADS=2"
    level: 1
    source: body
    notes: The native application menu opens. The Flutter content area stays black and the connection controls never appear.
  - pr: 1178
    date: 2026-12-30
    perry: "6382699b"
    platform: macos
    cpu: x86_64
    app_version: "1.5.3"
    hardware: x86_64 cloud VM
    os: Debian 13
    graphics: Metal
    resolution: "1600x1000"
    env:
      - "PERRY_SWIFT_RUNTIME=<perry-swift-runtime-x86_64>"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_BITMAP_RENDERER=cairo"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "PERRY_CRASH_REPORT=1"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
      - "VK_DRIVER_FILES=<Mesa lvp_icd.json>"
      - "LP_NUM_THREADS=2"
    level: 3
    source: body
    notes: The connection panel renders. Switching between recent sessions and favorites works, and the remote ID field accepts typing and deletion. Startup and redraws are slow. Remote sessions remain untested.
---

Tested the Intel 1.5.3 release in an isolated network namespace with a
fresh home. Focused the window and resized it to 900 × 680. The first
frame took about 100 seconds on software graphics. Switching to favorites
also took several seconds and multiple resizes. Returning to recent
sessions worked without resizing.

The remote ID field displayed the test digits 123 and cleared after three
backspaces. The status bar stayed at “Connecting to the RustDesk network…”
while offline. No connection was attempted through the Connect button.

### Earlier test

Tested the [Intel release](https://github.com/rustdesk/rustdesk/releases/tag/1.5.3)
in Xvfb with an isolated home and network namespace. No remote session
was attempted.

AppKit created an 800 × 600 Flutter view and its display link view.
Metal created a device and command queue. The native RustDesk menu
responded to a click, but the content area stayed black even with
corrected CoreVideo timestamp flags. The test ended after 90 seconds.

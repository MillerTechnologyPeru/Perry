---
name: VSCodium
bundle_id: "com.vscodium"
platform: macos
kind: app
developer: VSCodium contributors
reports:
  - pr: 946
    date: 2026-12-29
    perry: "dd8f0e65"
    platform: macos
    cpu: x86_64
    app_version: "1.143.17232"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1600x1000"
    env:
      - "PERRY_UNIMPLEMENTED=continue"
      - "PERRY_OBJC_UNRECOGNIZED=continue"
      - "PERRY_OS_VERSION=14.5"
      - "PERRY_URL_BLOCK_WRITES=https://,http://"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
    args:
      - "--disable-extensions"
      - "--disable-gpu"
      - "--disable-remote-core-animation"
      - "--no-sandbox"
      - "--user-data-dir=<temporary profile>"
      - "--skip-welcome"
      - "--skip-release-notes"
      - "sample.txt"
    level: 3
    source: body
    notes: Opens the workbench and selects the requested text file. Its content stays blank during loading and saving was not verified.
---

Electron previously stopped during window initialization when it looked up swipeWithEvent: on the parent of the content view. With a frame view in place, the menu bar, Restricted Mode banner, file tab, breadcrumbs and status bar appeared. Typing and pressing Command-S while the tab was loading left the test file unchanged. A separate run without --disable-gpu showed an unresponsive window alert.

This run used a fresh profile under Xvfb in a network-isolated container. Electron’s own sandbox was disabled for this test. Updates, telemetry and automatic extension checks were turned off in the profile. Online services and third-party extensions were not tested.

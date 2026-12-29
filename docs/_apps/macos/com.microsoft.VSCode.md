---
name: Visual Studio Code
bundle_id: "com.microsoft.VSCode"
platform: macos
kind: app
developer: Microsoft
reports:
  - pr: 947
    date: 2026-12-29
    perry: "dd8f0e65"
    platform: macos
    cpu: x86_64
    app_version: "1.150.0"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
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
    notes: Opens the workbench and accepts typing in an untitled editor after a delay. The requested file remained on a loading indicator. Saving was not verified.
---

The x86_64 macOS build previously stopped during Electron window initialization. With the AppKit changes from #946, the requested sample.txt tab, breadcrumbs, status bar and side panel appeared. Command-N opened an untitled tab and the typed text appeared on line one. The same text also appeared in the side panel. Command-S did not produce a confirmed save.

This run used a fresh profile under Xvfb in a network-isolated container. Electron’s own sandbox was disabled for this test. Updates, telemetry and automatic extension checks were turned off in the profile. Online services and third-party extensions were not tested.

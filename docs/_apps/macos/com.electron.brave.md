---
name: Brave
bundle_id: "com.electron.brave"
platform: macos
kind: app
developer: Brave Software
reports:
  - pr: 1047
    date: 2026-12-30
    perry: "14df5805"
    platform: macos
    cpu: x86_64
    app_version: "0.20.42"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "PERRY_OS_VERSION=15.6"
      - "PERRY_BITMAP_RENDERER=cairo"
      - "SDL_VIDEO_DRIVER=x11"
      - "SDL_RENDER_DRIVER=software"
    level: 2
    source: body
    notes: The main window opens and the File menu responds. The content area stays blank while Brave Helper repeatedly aborts at CGSShutdownServerConnections.
---

## Offline launch

Used the Intel [0.20.42 dev release](https://github.com/brave/browser-laptop/releases/tag/v0.20.42dev)
with a fresh home directory, networking isolated and a local HTML file.
The launch options were `--disable-gpu --disable-remote-core-animation --no-first-run`.
The application loaded its bundled framework and opened a window. The local
page never appeared. Browsing and interaction with page content remain unverified.

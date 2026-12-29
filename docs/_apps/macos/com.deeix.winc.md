---
name: Winc
bundle_id: "com.deeix.winc"
platform: macos
kind: app
reports:
  - pr: 944
    date: 2026-12-29
    perry: "387526a9"
    platform: macos
    cpu: x86_64
    app_version: "0.3.1030"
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
      - "PERRY_METAL=1"
      - "LP_NUM_THREADS=2"
    level: 4
    source: body
    notes: Opens, edits, saves and searches local text with substitute fonts and automatic updates disabled. Use File → Save or Super+S. Ctrl+S leaves the file unsaved.
---

The x86_64 macOS editor ran under Xvfb. Its font search uses fixed system paths. The test session mapped DejaVu Sans and DejaVu Sans Mono to `/System/Library/Fonts/SFNS.ttf` and `/System/Library/Fonts/SFNSMono.ttf` respectively inside bubblewrap. Without those fonts Winc exited before drawing.

This build lacked the CFNetwork provider. The default update check exited when it could not find NSURLSession. The test profile used `{"update":{"autoCheck":false}}` in `~/Library/Application Support/winc/config.json`.

File → Save wrote the two-line document. A fresh profile reopened a copy of that file, Super+S saved another edit and Super+F found both occurrences of the search term. Repainting was slow. File watching and the integrated terminal were not tested.

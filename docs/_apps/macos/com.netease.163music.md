---
name: NetEase Cloud Music
bundle_id: "com.netease.163music"
platform: macos
kind: app
developer: NetEase
reports:
  - pr: 950
    date: 2026-12-29
    perry: "521b9217"
    platform: macos
    cpu: x86_64
    app_version: "3.1.14"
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
      - "--disable-gpu"
      - "--disable-remote-core-animation"
      - "--disable-background-networking"
    level: 2
    source: body
    notes: Reaches a client verification failure alert. Its text renders incorrectly and the GPU helper crashes. No library or playback.
---

Build 3459 ran offline under Xvfb with PerryCFNetwork. The DMG matched
Homebrew's SHA-256 for 3.1.14. The extractor reported an unexpected end
of the HFS archive, so the extracted bundle may be incomplete.

The app previously aborted while inserting a missing Touch Bar item's
identifier into a dictionary. With NSPopoverTouchBarItem available it
reached a dialog logged as 客户端验证不通过 (client verification failed).
Perry also logged a public key import error. The cause of the failed
verification was not established.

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
  - pr: 989
    date: 2026-12-29
    perry: "a173b99d"
    platform: macos
    cpu: x86_64
    app_version: "3.1.14"
    hardware: x86_64 cloud VM
    os: Debian 13
    resolution: "1100x720"
    env:
      - "FONTCONFIG_FILE=/etc/fonts/fonts.conf"
      - "VK_DRIVER_FILES=/workspace/apt/root/usr/share/vulkan/icd.d/lvp_icd.json"
      - "LP_NUM_THREADS=2"
      - "PERRY_APPKIT_TRACE=1"
      - "PERRY_CRASH_REPORT=1"
      - "PERRY_KEEP_CRASH_HANDLERS=1"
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
    notes: With default error handling the Intel app reaches a readable client verification failure alert. Acknowledging it ends the process before the library opens.
---

Build 3459 ran offline under Xvfb with PerryCFNetwork. The DMG matched
Homebrew's SHA-256 for 3.1.14. The extractor reported an unexpected end
of the HFS archive, so the extracted bundle may be incomplete.

The app previously aborted while inserting a missing Touch Bar item's
identifier into a dictionary. With NSPopoverTouchBarItem available it
reached a dialog logged as 客户端验证不通过 (client verification failed).
Perry also logged a public key import error. The cause of the failed
verification was not established.

## Cookie archiving retest in #989

In a fresh offline profile with both continuation flags unset, startup
previously aborted on `-[NSHTTPCookie encodeWithCoder:]`. With keyed
cookie coding the verification alert opens. The original SDL dialog
shows Chinese text when Xvfb includes the X11 bitmap fonts from
`xfonts-base`, `xfonts-intl-chinese` and `xfonts-unifont` in its font
path. Clicking 知道了 dismisses the dialog and the process exits with
status 0.

The log still reports a public key import error and a GPU helper
initialization failure. Client verification still fails. The test
did not reach the library or playback.

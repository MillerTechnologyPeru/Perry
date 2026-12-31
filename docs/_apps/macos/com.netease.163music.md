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
  - pr: 1279
    date: 2026-12-31
    perry: "cc48ade1"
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
    level: 2
    source: body
    notes: With no Chromium flags the OpenGL helper stays up during the verification alert. The client still exits before the library opens.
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

## Default graphics startup in #1279

I ran the x86_64 slice of 3.1.14 build 3459 offline with a fresh profile
and no Chromium arguments. The GPU helper created an OpenGL context.
Its X11 window stayed present while the verification alert was open.
Pressing Return dismissed the alert and the parent exited with status 0.

The earlier `--disable-gpu` option made the helper try SwANGLE. The log
reported missing Vulkan surface extensions, including `VK_EXT_metal_surface`,
and the helper exited during initialization. Forcing `--use-angle=metal`
also failed EGL initialization. Leaving graphics selection at its default
worked here, as did an explicit `--use-angle=gl` in a separate run.

Run `Scripts/test-netease.py` under Xvfb with the bitmap fonts from #989.
It checks for the OpenGL trace, the helper window and the verification
alert, then checks the same windows five seconds later before dismissal.
Both fresh profiles passed. A control run with `--disable-gpu` detected the helper failure.

The public key import still reports `incorrectParameterSize` and the
client still rejects verification. The cause remains unconfirmed. This
test covers graphics startup only. The library and playback remain
untested, so the rating stays at level 2.
